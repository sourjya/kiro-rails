# Kiro Rails and Lacuna

[Back to the README](../../README.md)

How the two tools fit together. Each works alone; together they cover both sides of the same problem.

## What each does on its own

- **Kiro Rails** works *before* the defect. Steering files tell the agent how to write tests and gates. Hooks check the work on save, on commit and when the agent stops.
- **[Lacuna](https://github.com/sourjya/lacuna-mcp-server)** works *after* the defect. It scans an existing codebase for test gaps (missing, weak, brittle, slow or redundant tests) and for broken local gates. Its `lacuna scan` CLI calls no model and writes `.lacuna/findings.json`.

## Where they overlap

Both care about the same thing: a test or gate that looks green but proves nothing. Kiro Rails tries to stop the agent from writing one. Lacuna finds the ones that got in anyway, including code written before Kiro Rails was installed or by someone not using it.

## How they reinforce each other

- **On save:** the `test-quality-hint` hook runs `lacuna scan` on the saved test file and shows up to 3 hints. `agent-boundaries.md` tells the agent to apply each hint, and never to weaken, skip or delete a test to silence it.
- **In review:** `/review-test-quality` reads `.lacuna/findings.json` first, cites each finding by fingerprint, and builds on it instead of starting over.
- **Over time:** a Lacuna finding that keeps coming back is a sign a rule is missing. Log it in the chokepoint log; three of a kind become a steering rule.

## Rule map

Lacuna's local gate rules, and what in Kiro Rails tries to prevent each defect. "Partial" means Kiro Rails covers part of it; "none" means only Lacuna catches it today.

| Lacuna rule | Defect it detects | Kiro Rails prevention | Cover |
|---|---|---|---|
| LG-01 | Test or check command piped with no `pipefail` | `project-conventions.md`: scripts use `set -uo pipefail` and fail loudly | Rule |
| LG-02 | Gate ends in `\|\| true` or sends output to `/dev/null` | `error-handling-performance.md`: never silently ignore errors | Rule |
| LG-03 | Fixture calls `pytest.skip` when a connection fails | `agent-boundaries.md`: never skip a test to go green; `error-handling-performance.md`: no silent fallbacks | Rule |
| LG-04 | Test-count baseline below 80% of tests found | `agent-boundaries.md`: never delete a test to go green | Partial |
| LG-05 | Function-scoped fixture rebuilds the whole schema | - | None |
| LG-06 | App tsconfig has no `strict` setting | `type-check-on-stop` hook runs `tsc --noEmit`, but does not require `strict` | Partial |

Test gaps map the same way:

| Lacuna gap | Kiro Rails prevention |
|---|---|
| Missing | `testing-standards.md` (TDD, RED first) and the `test-file-scaffold` hook |
| Weak | `testing-standards.md` (positive and negative cases), the `test-quality-hint` hook, `/review-test-quality` |
| Brittle, slow, redundant | `testing-standards.md` (unit tests with no I/O), `/review-test-quality` |

## Setup

Install order does not matter, and neither tool needs the other.

- Without Lacuna, Kiro Rails runs as usual; the `test-quality-hint` hook stays silent and `/review-test-quality` does its own analysis.
- Without Kiro Rails, Lacuna scans any repo.
- To use both, install Kiro Rails ([Install](install.md)) and Lacuna ([setup steps](../references/catalog.md#test-quality-hints-with-lacuna)), in either order. Run `lacuna scan .` once to give `/review-test-quality` its findings file.
