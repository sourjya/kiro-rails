# Research and acknowledgments

[Back to the README](../../README.md)

The research and projects that shaped Kiro Rails.

## Research

The steering rules in this template were informed by cross-tool research into AI coding agent conventions. See [docs/references/steering-research-2026-04-11.md](../references/steering-research-2026-04-11.md) for sources, methodology, and gap analysis.

The security review system (v0.9.0+) was significantly influenced by Anthropic's ["Using LLMs to Secure Source Code"](https://claude.com/blog/using-llms-to-secure-source-code) (May 2026), which describes a 6-step find-and-fix loop: Threat Model, Sandbox, Discovery, Verification, Triage, and Patching. Their key insight - that discovery is now trivially parallelizable but the bottleneck has shifted to verification and triage - directly shaped our adversarial verification model. We adopted their two-agent approach (discovery agent + independent verifier that assumes findings are false positives), their severity calibration rubric (reachability, preconditions, blast radius), their deduplication-by-root-cause rules, and their variant analysis requirement after patching. Their finding that teams with an adversarial verifier roughly halved false positive rates validated our decision to ship a dedicated `security-verifier` agent alongside the `code-security-reviewer`. See [docs/security/gap-analysis-anthropic-llm-security-2026-05-31.md](../security/gap-analysis-anthropic-llm-security-2026-05-31.md) for the full gap analysis.

Key sources:
- [Anthropic - "Using LLMs to Secure Source Code"](https://claude.com/blog/using-llms-to-secure-source-code) - 6-step security loop, adversarial verification, severity calibration
- [MSR 2026 - "Beyond the Prompt: An Empirical Study of Cursor Rules"](https://arxiv.org/html/2512.18925v2) - taxonomy of 401 repos
- [ETH Zurich - Context file effectiveness study](https://arxiv.org/abs/2602.11988) - human-curated vs auto-generated rules
- [AGENTS.md Standard](https://github.com/agentsmd/agents.md) - Linux Foundation cross-tool specification
- [Augment Code - How to Build Your AGENTS.md](https://www.augmentcode.com/guides/how-to-build-agents-md) - patterns from 2,500+ repos

## Acknowledgments

The spec workflow skills and multi-tool export features were inspired by [OpenSpec](https://github.com/Fission-AI/OpenSpec) by [Fission AI](https://fission.ai). Their work on schema-driven spec workflows, multi-tool adapter generation, and the propose/apply/archive lifecycle informed our approach to structured planning within kiro-rails. We adapted these ideas to work with Kiro's native skill system and always-on enforcement model rather than opt-in CLI commands.

The AI/agentic surface review prompt (`review-ai-agent-surface.md`) was informed by [Claude-BugHunter](https://github.com/elementalsouls/Claude-BugHunter) by [Sachin Sharma](https://www.linkedin.com/in/sachinsharma8080/). Their per-vulnerability-class skill architecture, 7-Question validation gate, and the `hunt-llm-ai` skill covering ASI01-10 from the attacker's perspective directly shaped our defensive counterpart - a structured audit prompt for AI-powered features aligned to OWASP Top 10 for Agentic Applications, LLM Applications, and MCP Top 10. We adapted the offensive hunting patterns into a defensive review framework that integrates with our tiered security model and adversarial verifier workflow.

The security review prompt enhancements (v0.10.0+) - supply chain integrity checks, cloud hardening baseline, GraphQL security, NIST/ATT&CK compliance tagging, and the incident-response skill - were informed by [Anthropic-Cybersecurity-Skills](https://github.com/mukul975/Anthropic-Cybersecurity-Skills) by [Mahipal Jangra](https://github.com/mukul975). Their 817-skill library across 29 security domains, structured with the [agentskills.io](https://agentskills.io/) standard and mapped to 6 compliance frameworks (MITRE ATT&CK, NIST CSF 2.0, ATLAS, D3FEND, NIST AI RMF, MITRE F3), demonstrated the value of compliance framework tagging per finding and highlighted gaps in our cloud, supply chain, and API security review coverage. We adapted their operational knowledge patterns into defensive review checklists integrated with our tiered audit model.

The Bug Scribe hook system (v0.19.0+) - automated bug documentation from inline markers - was inspired by [Auto-COE](https://github.com/yogeshselvarajan/kiro-auto-coe-hook) by [Yogesh Selvarajan](https://github.com/yogeshselvarajan). Their key insight: a deterministic shell command (not an LLM call) can trigger bug documentation at the moment of the fix, making postmortems a side effect of the normal workflow rather than a ceremony nobody does for small bugs. We adapted the pattern to separate discovery from resolution (two triggers instead of one), produce self-contained importable tickets, and converge with kiro-rails' existing bug workflow (TDD regression tests, variant search, chokepoint promotion). The "comment marker as automation trigger" concept and the proof that this works at zero LLM cost on the primary path are directly from Auto-COE.
