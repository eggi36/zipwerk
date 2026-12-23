# Zipwerk — rules for AI agents

Zipwerk (called 7-Zip for macOS up to 1.3.2) is upstream 7-Zip 26.06 (`C/`, `CPP/`, `Asm/`, `DOC/`)
plus a native macOS app under `Mac/`. The product name is `SevenZipBundle.productName`; the Xcode
project, targets and schemes keep their old internal names (`7-Zip.xcodeproj`, scheme `7-Zip`). The default branch is `macos`; `main` mirrors upstream `ip7z/7zip` and is never
changed here.

Where to read:

- `docs/` — contributor docs: `building.md`, `architecture.md`, `testing.md`, `upstream.md`,
  `parity.md`. Start there. The maintainer's rules and decisions: `PRINCIPLES.md` (code),
  `DECISIONS.md` (what was decided and why, open questions), `WORKFLOW.md` (reviews, tests,
  pushes, language).
- `ai/` — how the port was built with Claude Code: the orchestration contract
  (`ai/00-orchestration.md`), cross-scope requests and spec corrections (`ai/requests.md`), the
  inventories of the Windows app (`ai/01-fm-feature-inventory.md`, `ai/01b-fm-dialogs-settings.md`,
  `ai/03-shell-integration-inventory.md`), the engine and toolchain notes (`ai/02-engine-api.md`,
  `ai/04-toolchain.md`), the per-scope public APIs (`ai/api/`) and reports (`ai/reports/`).
  `ai/README.md` explains the folder; `ai/HANDOFF.md` lists what a fresh machine needs.

## Hard rules

- `export DEVELOPER_DIR=/Applications/Xcode.app` for every build/test command. Never run
  `xcode-select -s`.
- An `osascript` call that drives another app can raise a consent dialog that an unattended agent
  hangs on instead of failing. Drive the app through XCUITest, and take screenshots as XCUITest
  attachments or in-process renders (app-hosted tests), not with `screencapture`.
- Do not edit `C/`, `CPP/`, `Asm/`, `DOC/` except for a patch that is unavoidable; it must be
  guarded by `#ifdef _WIN32` / `__APPLE__` and recorded in `Mac/docs/upstream-patches.md`.
- Warnings are errors in `Mac/` code (`SWIFT_TREAT_WARNINGS_AS_ERRORS`,
  `GCC_TREAT_WARNINGS_AS_ERRORS`). Upstream warnings are tolerated.
- No third-party dependencies. Swift + AppKit only, no SwiftUI, no storyboards/xibs.
- Zipwerk is a Mac app of its own (`docs/PRINCIPLES.md`): the maintainer's decisions and Mac
  conventions come first for the interface, usage and security; 7-Zip is the measure for
  archives (formats, options, command line, exchange with Windows); where nothing else is
  decided, Windows 7zFM is the default. A difference from Windows needs no justification and is
  not a defect in a review, only an entry in `docs/parity.md`. No existing function is dropped
  unless the maintainer decides it. Where code follows Windows, cite the inventory section (e.g.
  `01 §3.7`, `01b §4.19`) and keep the Windows resource ID in a comment next to the menu item or
  dialog control.
- Tests write screenshots to `Mac/build/screenshots/` (git-ignored). Images for the docs live in
  `docs/images/` as AVIF: real window screenshots (main window 870x500 pt) that
  `Mac/scripts/showcase.sh` takes with XCUITest in the neutral demo folder (`ShowcaseUITests`), or
  taken by hand. Check every image for a user name or machine detail before committing it.

## Principles and decisions

Details and reasons in `docs/PRINCIPLES.md`; decisions in `docs/DECISIONS.md`, not to be reopened
unasked.

- A layout or behaviour the maintainer decided outranks Windows, reviews and conventions; a review
  finding against one is reported, not changed.
- Mac-only texts use Apple's own terms per language (`Mac/Resources/LangMac`, `.lproj`); the 7-Zip
  `Mac/Resources/Lang/*.txt` stay as upstream ships them.
- Tests must not depend on the Mac they run on (language, time zone, screen, files); UI tests start
  the app in English.

## Working with the maintainer

Details in `docs/WORKFLOW.md`.

- Answer in German; code, comments, commits and repository files in English.
- Review every commit (fresh reviewer, diff + CLAUDE.md only) and fix every finding without asking.
- Ask before `test.sh -H`/`-u`/`--all`/`-s`, `-o`/`-t` on an app-hosted or UI class, or
  `showcase.sh` (they take over the screen); say how long.
- Push, tag or release only on the maintainer's explicit word. Never push to
  yrambler2001/7zip-macos.
- New rules and decisions go straight into `docs/` (never anything private: the repository is
  public); local agent memory only points there.

## Build, run, test

```sh
export DEVELOPER_DIR=/Applications/Xcode.app
Mac/scripts/build.sh     # xcodegen + xcodebuild Debug, ad-hoc signed, output in Mac/build
Mac/scripts/run.sh       # build then open Mac/build/Debug/Zipwerk.app
Mac/scripts/test.sh      # unit tests; -H app-hosted, -u XCUITest (local GUI session only)
```

`Mac/project.yml` globs whole directories, so new source files under `Mac/App`, `Mac/Core`,
`Mac/FinderSync` and `Mac/Tests` are picked up without editing it.

## Commits

One scope per branch (`mac/<scope>`, usually in a worktree under `.worktrees/`), commit early and
often, message prefix `mac(<scope>): `. End every commit message with the `Co-Authored-By` and
`Claude-Session` attribution lines your own session gives you, not the ones from an earlier session.

Never merge, rebase, or switch branches; the orchestrator (or the maintainer) integrates.
