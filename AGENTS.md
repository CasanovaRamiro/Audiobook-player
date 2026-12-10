# Project workflow

- On a fresh chat, read `docs/handoff.md`, inspect `git status`, and follow its links before continuing implementation.
- Use Pstack `poteto-mode` for substantial engineering work. Read its `SKILL.md` and Codex mapping, then follow the relevant playbook. Preserve these project rules when updating Pstack.
- Clarify the problem, users, journeys, and acceptance criteria before implementation. Keep confirmed requirements, assumptions, and unresolved decisions separate in `docs/project-brief.md`.
- Investigate technical questions. Ask the user about product choices. Do not infer the product from this folder's name or reuse another project's stack.
- Compare suitable technology and architecture options after requirements are clear. Recommend the simplest sufficient option. Obtain explicit user approval of the initial stack and implementation plan before creating application files or installing application dependencies.
- Build a minimal end-to-end working slice first. Continue in small increments, each with observable verification before the next increment.
- Record exact development, test, lint, build, and user-journey verification commands here when they exist. Do not invent passing checks.
- Use pnpm if JavaScript or TypeScript is approved. Other technologies remain open.
- Keep project customizations outside the installed plugin. See `docs/pstack-setup.md` for release, checks, limitations, and updates.

## Pstack model configuration

These project rows override Pstack's Claude defaults and any user sheet in this directory. Recheck the current tool schema before dispatch. These are setup defaults selected under the user's authorization to configure Pstack.

feature, refactoring: gpt-6.2-sol
bug-fix: gpt-6.2-sol
perf-issue: gpt-6.2-sol
hillclimb: gpt-6.2-sol
judgment and prose: gpt-6.2-sol
strongest judgment: gpt-6.2-astra
arena runners: gpt-6.2-sol, gpt-6.2-astra, gpt-6.1-terra
arena cross-judge pool: gpt-6.2-astra, gpt-6.2-sol, gpt-6.1-terra
swarm workers: gpt-6.2-sol
interrogate reviewers: gpt-6.2-sol, gpt-6.2-astra, gpt-6.1-terra
thermos reviewers: gpt-6.2-sol
no-comments reviewer: gpt-6.2-sol

default effort: high
panel vendors: any

All listed models are advertised by this session's `spawn_agent` schema. They have not all been exercised. Only OpenAI models are available. Label reduced panel diversity. A cross-family judge is unavailable if the workflow's family rule excludes this entire pool. Do not claim that gate passed.

The session has four agent slots including the parent. Use at most three children at once. Fresh-context model overrides require `fork_turns: "none"`. A full-history fork inherits the parent's model and effort and rejects overrides. There is no `close_agent` tool. Follow the Codex lifecycle mapping and never infer that interruption released a slot. Required independent review remains blocked when no reviewer can run.

## Verification commands

Setup checks are in `docs/pstack-setup.md`. See `docs/verification.md` for core tests, build checks, and user-journey acceptance checks. Use full Xcode 27.2 at `/Applications/Xcode.app/Contents/Developer`.

These commands passed on 2026-12-10. Core tests need local file-coordination access. The `--disable-sandbox` flag disables SwiftPM's package-manifest sandbox; it does not change Codex permissions.

```sh
swift test --disable-sandbox --scratch-path .build/xcode
xcodebuild -quiet -project AudiobookPlayer.xcodeproj -scheme AudiobookPlayer -destination 'generic/platform=iOS Simulator' -derivedDataPath DerivedData CODE_SIGNING_ALLOWED=NO build
xcodebuild -quiet -project AudiobookPlayer.xcodeproj -scheme AudiobookPlayer -destination 'generic/platform=iOS' -derivedDataPath .build/device CODE_SIGNING_ALLOWED=NO build
```

Both builds above are unsigned compilation checks. They do not prove playback, lock-screen behavior, signing, or refresh preservation on an iPhone.

These project and source checks pass with the Command Line Tools.

```sh
plutil -lint AudiobookPlayer.xcodeproj/project.pbxproj AudiobookPlayer/Info.plist
DEVELOPER_DIR=/Library/Developer/CommandLineTools xmllint --noout AudiobookPlayer.xcodeproj/xcshareddata/xcschemes/AudiobookPlayer.xcscheme
DEVELOPER_DIR=/Library/Developer/CommandLineTools swiftc -frontend -parse AudiobookPlayer/*.swift
```
