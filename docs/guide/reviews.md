# Running reviews

[Back to the README](../../README.md)

How to pick a review, when each tier runs, and where the reports go.

## Getting Started with Reviews

kiro-rails ships 17 review prompts - but you don't need to memorize them. The system guides you automatically.

### Just ask

Type any of these in chat and the agent will help you pick the right review:

```
"What reviews should I run?"
"Which prompt do I use for security?"
"How do I audit my UI?"
```

The `/review-guide` skill activates automatically on these questions and recommends 1-3 reviews based on what you're actually working on - not a wall of options.

### Or just keep working - it suggests for you

The `review-suggest` hook watches your branch in the background. When you've built up enough work (5+ commits with frontend changes, auth code, or API routes), it nudges you with one line:

> 💡 Your branch has 8 commits. Consider running: `/review-ux-live` (UI changes detected). Type `/review-guide` for help choosing.

It never blocks you. It never repeats. It just suggests at the right moment.

### The cheat sheet

If you already know what you need:

| You just... | Run this |
|---|---|
| Finished UI work | `/review-ux-live` |
| Completed a feature | `/review-code-security` + `/review-code-maintainability` |
| Changed auth/API code | `/review-code-security` + `/review-api-contracts` |
| Added dependencies | `/review-dependency-risk` |
| End of sprint | `/review-code-security` (Tier 3) + `/review-test-quality` |
| Shipping AI features | `/review-ai-agent-surface` |

### The three tiers (how depth scales)

| When | What happens | You do |
|------|-------------|--------|
| Every commit | Tier 1 fires automatically | Nothing - secrets and unsafe code are caught for you |
| Feature complete | Tier 2 is available | Run 2-3 relevant reviews from the cheat sheet |
| Sprint end | Tier 3 full sweep | Run the full suite once before release |

That's it. Start with `/review-guide` and let the system teach you the rest as you work.

### Security Reviews

Security reviews follow a three-tier model that matches review depth to development context:

- **Tier 1 (pre-commit):** Blocks secrets, unsafe execution, and auth bypass in staged files. Runs automatically on every commit.
- **Tier 2 (feature complete):** Full OWASP S1-S13 audit plus BOLA/IDOR, cryptographic quality, and file upload security. Run manually when a feature is ready.
- **Tier 3 (sprint end):** Full codebase scan including supply chain (D1-D5), secure headers/CORS, logging security, and rate limiting. Run manually at sprint boundaries.

Reports go in `docs/security/` as `SRR-{###}-{YYYY-MM-DD}-T{tier}.md`. See `review-policy.md` for trigger rules and sequencing.

---

Next: [Daily workflow](workflow.md)
