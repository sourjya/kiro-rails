# Install and customize

[Back to the README](../../README.md)

Every install path, what an upgrade touches, and how to adapt the template to your project.

## Quick Start

**Linux / macOS / [Git Bash](https://gitforwindows.org/) / [WSL](https://learn.microsoft.com/en-us/windows/wsl/install):**

```bash
cd your-project
curl -fsSL https://raw.githubusercontent.com/sourjya/kiro-rails/main/install.sh | bash
```

**[PowerShell](https://learn.microsoft.com/en-us/powershell/) (Windows):**

```powershell
cd your-project
curl.exe -fsSL https://raw.githubusercontent.com/sourjya/kiro-rails/main/install.ps1 -o install.ps1; powershell -ExecutionPolicy Bypass -File install.ps1
```

> If `curl.exe` is blocked by corporate policy, use: `Invoke-WebRequest -Uri "https://raw.githubusercontent.com/sourjya/kiro-rails/main/install.ps1" -OutFile install.ps1; powershell -ExecutionPolicy Bypass -File install.ps1`

This downloads all steering files, hooks, prompts, templates, and creates the `docs/` taxonomy - without cloning the repo. On fresh install, the installer prompts for your tech stack, ports, and database engine. Safe to re-run: on upgrade, all managed files are updated automatically while `user-project-overrides.md` (your only customization file) is never touched. Stale files from previous versions are cleaned up.

**Customization:** All steering files are managed and overwritten on upgrade. Your project-specific settings go in one file:

- `.kiro/steering/user-project-overrides.md` - tech stack, ports, database engine, code style, domain constants

> Alternatively, fork the full repo: `git clone https://github.com/sourjya/kiro-rails.git your-project && cd your-project && rm -rf .git && git init`

## Customizing for Your Project

1. Edit `user-project-overrides.md` - set your tech stack, ports, and database engine
2. Adjust directory structures if your project differs from the default layout
3. Add project-specific rules to `user-project-overrides.md`
4. Create your first ADR in `docs/decisions/ADR-001-tech-stack.md`
5. Build your roadmap in `docs/roadmap/roadmap.md`

---

Next: [Running reviews](reviews.md)
