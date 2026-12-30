# Kiro Rails

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![GitHub tag](https://img.shields.io/github/v/tag/sourjya/kiro-rails?label=version)](https://github.com/sourjya/kiro-rails/releases)
[![GitHub last commit](https://img.shields.io/github/last-commit/sourjya/kiro-rails)](https://github.com/sourjya/kiro-rails/commits/main)

AI coding agents forget your engineering standards between sessions. Kiro Rails makes them stick: steering files, automated hooks and review prompts that give [Kiro](https://kiro.dev), and other coding agents, lasting discipline from the first commit.

[22 steering files](docs/references/catalog.md#steering-files) · [33 hooks](docs/references/catalog.md#automated-hooks) · [17 review prompts](docs/guide/reviews.md) · [4 agents](.kiro/agents/) · [7 skills](.kiro/skills/) · [native Claude Code layer](docs/guide/other-tools.md#bonus-native-claude-code-support)

## Why

Without persistent guardrails, agents drift. They skip tests, inline secrets, refactor code nobody asked about, and fix the same bug three different ways. Kiro Rails writes your standards down where the agent reads them, then checks the work with hooks.

| Without Kiro Rails | With Kiro Rails |
|---|---|
| Tests get written sometimes | TDD every time: RED, GREEN, REFACTOR |
| Secrets slip into code | Pre-commit hook blocks credentials |
| Agent refactors unrelated code | Scope discipline: only touch what was asked |
| Fix-on-fix spirals, 7+ commits deep | Stop after 2 failed fixes and map every path |
| Bug fixes ship with no record | Type `# bug:` and get a full bug doc |
| A parallel session corrupts another repo's git | Sessions stay inside their own project root |

[Why Kiro Rails](docs/guide/why.md) has all 25 before/after comparisons and everything the template adds.

## Install

**Linux, macOS, Git Bash or WSL:**

```bash
cd your-project
curl -fsSL https://raw.githubusercontent.com/sourjya/kiro-rails/main/install.sh | bash
```

**Windows PowerShell:**

```powershell
cd your-project
curl.exe -fsSL https://raw.githubusercontent.com/sourjya/kiro-rails/main/install.ps1 -o install.ps1; powershell -ExecutionPolicy Bypass -File install.ps1
```

The installer asks for your tech stack, ports and database engine. It is safe to re-run: upgrades refresh the managed files and never touch `.kiro/steering/user-project-overrides.md`, the one file you customize.

[Install and customize](docs/guide/install.md) covers each install path (the one-line installer or a fork), what an upgrade touches, and the settings you can change in the overrides file.

## Your first 10 minutes

1. **Edit a source file.** On save, hooks look for hardcoded values, empty `catch` blocks, deep relative imports and deprecated patterns.
2. **Commit on a feature branch.** Hooks scan for secrets and unsafe code, check docstrings, and draft a changelog entry.
3. **Type `/review-guide`.** It recommends one to three reviews based on what you are working on.
4. **Start a feature with `spec-propose`.** You get a proposal, requirements, design and tasks before any code.

[Daily workflow](docs/guide/workflow.md) walks through specs, TDD, git and bugs, plus branch and session rules and the docs hooks write for you.

## How it works

- **Steering files** tell the agent how to work. Most load every time; the rest load when relevant.
- **Hooks** check that work on save, on commit, on each prompt and when the agent stops.
- **Review prompts** audit what built up in between: security, maintainability, UX, dependencies and more.

Security reviews scale with the moment: a quick check on every commit, a deeper audit per feature, and a full sweep per sprint.

[Running reviews](docs/guide/reviews.md) shows how to ask for a review, a cheat sheet of which one to run when, and how the three security tiers differ.

**Pairs well with [Lacuna](https://github.com/sourjya/lacuna-mcp-server).** Lacuna scans your tests for the gaps that Kiro Rails' hooks and steering aim to prevent, so the two reinforce each other. Neither requires the other. [Kiro Rails and Lacuna](docs/guide/lacuna-integration.md) maps which hooks and rules match which Lacuna scan rules, and how to set up both.

## Works with your tool

| Tool | What you get |
|---|---|
| Kiro | Everything, natively |
| Claude Code | Native `.claude/` layer: hooks, subagents, slash commands, skills |
| Cursor, GitHub Copilot, Codex, Cline | Exported rules files via `./scripts/export-to-tools.sh --all` |

[Other tools](docs/guide/other-tools.md) shows what each export contains, what does not carry over, and how the native Claude Code layer stays in sync.

## Documentation

| I want to... | Go to | What you will find |
|---|---|---|
| See the full case for it | [Why Kiro Rails](docs/guide/why.md) | The problem, 25 before/after comparisons, and the full feature list |
| Install, upgrade or customize | [Install and customize](docs/guide/install.md) | Install commands for each platform, upgrades, and the one file you edit |
| Pick and run a review | [Running reviews](docs/guide/reviews.md) | Which of the 17 review prompts to run when, and the three security tiers |
| Learn the day-to-day flow | [Daily workflow](docs/guide/workflow.md) | Specs, TDD, git and bug flow, and branch and session rules |
| Use Claude Code, Cursor, Copilot or Codex | [Other tools](docs/guide/other-tools.md) | The rules export for each tool, and the native Claude Code layer |
| Pair it with the Lacuna test-gap scanner | [Kiro Rails and Lacuna](docs/guide/lacuna-integration.md) | Which rules match which Lacuna checks, and setup |
| Look up a steering file or hook | [Catalog](docs/references/catalog.md) | Every steering file and hook, when each loads or fires, and what it does |
| Find a file in the tree | [Project structure](docs/references/project-structure.md) | The full file tree, with a one-line note on each file |
| See what changed, or what is next | [Changelog](docs/changelogs/CHANGELOG.md) · [Future features](docs/roadmap/future-features.md) | Changes by release, and ideas not yet built |

## Credits

Built on ideas from Anthropic's security research, [OpenSpec](https://github.com/Fission-AI/OpenSpec), [Claude-BugHunter](https://github.com/elementalsouls/Claude-BugHunter), [Anthropic-Cybersecurity-Skills](https://github.com/mukul975/Anthropic-Cybersecurity-Skills) and [Auto-COE](https://github.com/yogeshselvarajan/kiro-auto-coe-hook). [Credits](docs/guide/credits.md) lists the research papers and projects behind each part, and what was taken from each.

## License

[MIT](LICENSE)
