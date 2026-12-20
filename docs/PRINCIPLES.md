# Principles

Rules that hold whenever code in `Mac/` is written or changed. [CLAUDE.md](../CLAUDE.md) repeats
them in one line each; this file gives the reasons. The maintainer's own words are quoted in German
where they were recorded. How we work together (tests, reviews, pushes) is in
[WORKFLOW.md](WORKFLOW.md); single decisions are in [DECISIONS.md](DECISIONS.md).

The hard rules in [CLAUDE.md](../CLAUDE.md#hard-rules) (toolchain, no edits to upstream sources,
warnings are errors, Swift + AppKit only, no third-party dependencies) are not repeated here.

## Windows 7zFM is the specification

Parity with the Windows 7-Zip File Manager decides what the app does, as written down in the
inventories under [`ai/`](../ai/README.md) (`01`, `01b`, `03`). Code comments and reports cite the
section (`01 §3.7`, `01b §4.19`) and keep the Windows resource ID next to each menu item and dialog
control. Where Windows behaves a certain way and the Mac port does the same, that is parity, not a
bug; going beyond it (for example a format 7-Zip itself cannot open) is a decision for the
maintainer, not something to build on the side ([DECISIONS.md](DECISIONS.md#open-questions)).

## The maintainer's decisions outrank the rule book

A layout or behaviour the maintainer asked for stays, even when a review, a parity check or a
generic macOS convention points the other way. Such places carry a comment that names the decision
(for example `OptionsMacSettings.swift`: each pop-up sits right after its own label, "as asked
for", so the two pop-ups do not line up). A review finding that contradicts one is reported, not
"fixed" (2026-12-06). The decisions are listed in [DECISIONS.md](DECISIONS.md).

## Texts that 7-Zip lacks use Apple's words

Menus and messages that exist only on the Mac (standard menus, Finder, Services, Quick Actions,
permission prompts) take Apple's own terms in each language, from AppKit, Finder and the system
apps, so they read like the rest of macOS (current Finder German: "Schnellansicht", "Benutzte
Dokumente"). They live in `Mac/Resources/LangMac/<code>.txt` and the `.lproj` folders; the 7-Zip
`Mac/Resources/Lang/*.txt` files stay as upstream ships them (2026-12-07; the maintainer chose
"Apple + Übersetzung" for the texts Apple has no table for).

## Tests do not depend on the Mac they run on

A test that passes only in the developer's language, time zone, screen size or with their files
present is a broken test. UI tests start the app in English (`SevenZipApp.englishArguments`,
2026-12-07) because the `.lproj` folders make AppKit follow the Mac's own language; time-zone and
screen-size traps are described in [testing.md](testing.md). Tests never touch the maintainer's own
preferences, files or installed app beyond what `test.sh` hands back.
