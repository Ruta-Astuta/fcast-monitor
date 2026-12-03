---
name: scoped-blind-review-workflow
description: >-
  Enforces TDD (failing tests first), bounded review slices (300-400 LOC target, 800 LOC ceiling),
  and dual independent blind-diff audits (code-reviewer + red-team) with PR titles,
  commit messages, and intent framing redacted. Use before committing non-trivial SwiftPM
  transport, process-control, or state-machine changes.
---

# Scoped Blind-Diff Review & Hardening Workflow (SwiftPM)

1. **Tests First:** Write `@Test` cases for framing boundaries, ring buffers, backoff, `launchctl` argument construction, and golden fixture decoding before implementing production code.
2. **Redacted Slices (`300–400` LOC target, `800` LOC ceiling):** Pass raw `git diff` only — strip commit titles and plan prose.
3. **Parallel Blind Review (`code-reviewer` + `red-team`):** Audit UDS `fd` lifecycle/leaks, partial UTF-8/NDJSON frames, >1 MiB line DoS, `Process` injection, Swift 6 actor reentrancy, and `MenuBarExtra` traps.
4. **Fresh Verification:** Run `swift build`, `swift test`, and `./scripts/bundle.sh` after the final fix before committing.
