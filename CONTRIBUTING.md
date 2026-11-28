# Contributing to Fleet

## Development Workflow
1. Fork or branch from `main` (use isolated Git worktrees for parallel agent tasks).
2. Keep `Sources/FleetCore` pure, testable, and independent of SwiftUI/AppKit.
3. Never use `Dictionary(uniqueKeysWithValues:)` or `try!` on runtime/persisted inputs.
4. Add deterministic unit tests in `Tests/FleetCoreTests/` for every new engine or bug fix.

## Verification Checklist
```bash
git diff --check
swift test --build-system native
./scripts/bundle.sh
```

## Pull Request Rules
- Separate implementation from independent verification.
- Include test evidence and update `CHANGELOG.md` / `docs/RELEASE_NOTES.md` when user-facing behavior changes.
