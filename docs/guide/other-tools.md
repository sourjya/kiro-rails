# Other tools: Claude Code, Cursor, Copilot, Codex, Cline

[Back to the README](../../README.md)

What each tool receives, how it is generated, and what does not translate.

## Multi-Tool Export

While kiro-rails is designed for Kiro, the engineering standards are valuable in any AI coding tool. The export script generates equivalent config files for other assistants:

```bash
./scripts/export-to-tools.sh --all
```

This generates:
- `.cursorrules` - for [Cursor](https://cursor.com)
- `.github/copilot-instructions.md` - for [GitHub Copilot](https://github.com/features/copilot)
- `AGENTS.md` - for [Codex](https://openai.com/codex), [Cline](https://github.com/cline/cline), and other AGENTS.md-compatible tools
- the full `.claude/` tree - delegated to `export-to-claude.sh` (see [below](#bonus-native-claude-code-support)); Claude gets the native layer, not a flat `CLAUDE.md`

You can also export to a single tool: `--cursor`, `--claude`, `--copilot`, or `--codex`.

`.cursorrules` and the Copilot file concatenate all steering files (with `user-project-overrides.md` first). `AGENTS.md` is size-aware: Codex reads only the first 32 KB of project instructions (`project_doc_max_bytes`) and cuts the rest, so the Codex export starts with a rule index of every steering file, then puts the core rules first (overrides, agent boundaries, testing, session isolation, git discipline), keeps `manual`/`fileMatch` files in the index only, and warns which files fall past the limit. Set `CODEX_PROJECT_DOC_MAX_BYTES` if you raised the limit in Codex. In a Kiro workspace, do not commit a generated `AGENTS.md` at the root: Kiro always loads it too, which duplicates the steering. Regenerate after any steering file change.

`--claude` is a thin delegation: `scripts/export-to-claude.sh` is the **single owner** of `.claude/`. Nothing else writes to that tree, because it is a committed artifact gated by `check-claude-fresh.sh`.

## BONUS: Native Claude Code Support

kiro-rails is built for [Kiro](https://kiro.dev), but it ships a **native [Claude Code](https://claude.com/claude-code) layer** so the same discipline works there too - not just a flat `CLAUDE.md`, but real Claude-native hooks, subagents, slash commands, and skills.

```bash
./scripts/export-to-claude.sh
```

generates a complete `.claude/` tree from your Kiro files (the single source of truth):

| Generated | From | Notes |
|---|---|---|
| `.claude/CLAUDE.md` | `.kiro/steering/*.md` | always-on rules |
| `.claude/settings.json` | `.kiro/hooks/*.json` | hooks remapped to Claude events: `UserPromptSubmit`, `PostToolUse` (file hooks, with their path matcher), `Stop`, and `PreToolUse` (shell-tool hooks, including the commit-time ones) **plus a Claude-only `PreToolUse` guard** |
| `.claude/hooks/guard-bash.sh` | `scripts/claude-guard-bash.sh` | **blocks cross-repo git** (`git -C` / destructive git outside the project root) - enforcement Kiro's hook model can't express |
| `.claude/hooks/prompts/*.txt` | `then.type: askAgent` hooks | Claude has no "ask the agent" hook; the prompt is emitted as a file and `cat`-ed, since Claude surfaces hook stdout to the model |
| `.claude/agents/*.md` | `.kiro/agents/*.json` | subagents (tools + prompt body). **Fails closed**: an agent whose tools don't map gets `tools: Read`, never an empty `tools:` line (which would grant *every* tool) |
| `.claude/commands/*.md` | `.kiro/prompts/*.md` | review prompts as slash commands; `description` comes from each prompt's frontmatter, which is how Claude routes them |
| `.claude/skills/` | `.kiro/skills/` | copied as-is (format compatible) |
| `.claude/skills/kiro-rails/` | every command, skill, agent + steering | **generated index skill** - one discoverable entry point that lists the whole toolbox with a *when-to-use* line for each, so an agent finds the right capability instead of memorizing slash-commands |
| `.mcp.json` (project root) | `.kiro/settings/mcp.json` | enabled servers only (disabled omitted); `autoApprove` tools become `settings.json` `permissions.allow` entries (`mcp__server__tool`) |
| `docs/references/kiro-claude-sync-ledger.md` | every `.kiro/` source | **sync ledger** - a content-hashed source→target map with a fidelity grade (`verbatim`/`adapted`/`lossy`/`dropped`) per row; `git diff` it to see exactly which capabilities moved when you upgrade a prompt, and `git log -p` it for the history |

The generated `.claude/` tree is **committed** so Claude Code works the moment you clone - no extra step - and **the installer runs this export at the end**, so a fresh install lands a working `.claude/` layer automatically (needs `jq`; it prints the one command to run if absent). Because it is generated, Kiro stays the single source of truth; `scripts/check-claude-fresh.sh` verifies the committed copy *and the sync ledger* are in sync (run before any release - see the `versioning.md` checklist), and the `claude-export-freshness` hook reminds you to regenerate after editing `.kiro/`.

See [docs/references/kiro-to-claude-compatibility-2026-06-05.md](../references/kiro-to-claude-compatibility-2026-06-05.md) for the full Kiro→Claude mapping, what translates cleanly, and known limitations. Requires `jq`.

---

Next: [Catalog of steering files and hooks](../references/catalog.md)
