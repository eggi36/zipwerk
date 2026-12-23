# Principles

Rules that hold whenever code in `Mac/` is written or changed. [CLAUDE.md](../CLAUDE.md) repeats
them in one line each; this file gives the reasons. The maintainer's own words are quoted in German
where they were recorded. How we work together (tests, reviews, pushes) is in
[WORKFLOW.md](WORKFLOW.md); single decisions are in [DECISIONS.md](DECISIONS.md).

The hard rules in [CLAUDE.md](../CLAUDE.md#hard-rules) (toolchain, no edits to upstream sources,
warnings are errors, Swift + AppKit only, no third-party dependencies) are not repeated here.

## A Mac app of its own, with 7-Zip as the measure for archives

Zipwerk began as a port whose specification was the Windows 7-Zip File Manager. Since 2026-12-23
these four rules apply instead ([DECISIONS.md](DECISIONS.md#direction)):

1. **Zipwerk is a Mac app of its own.** For the interface, the way it is used and security, the
   maintainer's decisions and Mac conventions count, not what Windows does.
2. **7-Zip is the measure for archives.** Formats, compression options, the command line and the
   exchange of archives with Windows work as in 7-Zip.
3. **Windows is the default.** Where nothing else is decided, the app does what the Windows File
   Manager does, as written down in the inventories under [`ai/`](../ai/README.md) (`01`, `01b`,
   `03`). A difference needs no justification, only a short entry in [parity.md](parity.md).
4. **Nothing is dropped in passing.** A function the app has goes only when the maintainer decides it.

Where code follows Windows, comments and reports cite the section (`01 §3.7`, `01b §4.19`) and keep
the Windows resource ID next to the menu item or dialog control. In a review, a difference from
Windows alone is not a defect; a missing entry in [parity.md](parity.md), an archive that Windows
cannot read or a lost function is. Large additions (for example a format 7-Zip itself cannot open)
are still a decision for the maintainer, not something to build on the side
([DECISIONS.md](DECISIONS.md#open-questions)).

## The maintainer's decisions outrank the rule book

A layout or behaviour the maintainer asked for stays, even when a review, the Windows app or a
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
