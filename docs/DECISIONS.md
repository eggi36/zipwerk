# Decisions

What the maintainer decided, when, and why, grouped by topic. Do not reopen a decision here
without being asked; propose a change only with a new reason. Code rules are in
[PRINCIPLES.md](PRINCIPLES.md), the way we work in [WORKFLOW.md](WORKFLOW.md). Older decisions
made while the port was built are in
[`ai/00-orchestration.md`](../ai/00-orchestration.md#locked-decisions) (its "Verification" row is
superseded by the hard rules in [CLAUDE.md](../CLAUDE.md#hard-rules): no `osascript` driving other
apps, no `screencapture`) and the spec corrections in [`ai/requests.md`](../ai/requests.md).

## Main window

- **The path may show twice** (2026-11-13). The editable address field and the path bar under the
  list both show the current folder. That is fine: the address field can be hidden. Do not propose
  removing either.
- **Title without a path subtitle, icon-only toolbar, Quick Look follows the selection**
  (2026-11-13, from the review of 1.3.0; checked in `NativeLookTests` and
  `UIProbe2/LaunchStateTests`). Done.

## Dialogs and settings

- **Options ▸ Settings: each pop-up sits right after its own label** (2026-11-13, `FeedbackTests`),
  so the pop-ups do not line up. Asked for that way; not a layout bug.
- **Compress Options marks the default value as `* %1`** (the Windows form). Kept on purpose.
- **Recovered Edits** stay in `~/Library/Application Support/Zipwerk/Recovered Edits`. Could move
  somewhere more visible if the maintainer asks; not planned.

## Formats

- **No RawSplitter pack filter** (Iso7z's) (2026-11-13): not needed.

## Finder integration

- **Every mounted volume stays registered with the Finder extension, and the app's Info.plist sets
  `CFBundleSymbolName` = `externaldrive`** (2026-12-13, released in 2.1.1). Finder shows the
  context menu on another volume only if that volume's own mount point is registered, and it marks
  every registered folder in the sidebar with the app's icon, or with that symbol when the app has
  one. Registering only network volumes gave external disks their disk icon back but lost the
  Zipwerk menu on them, which the maintainer checked by hand ("Symbol stimmt. Zipwerk Menü erscheint
  nicht mehr"). Side effect accepted: network shares and disk images get the disk symbol too.
  Details: [`ai/03-shell-integration-inventory.md`](../ai/03-shell-integration-inventory.md) §6.3,
  [`ai/requests.md`](../ai/requests.md).

## Localization

- **All 35 languages macOS offers get the Mac-only texts** (2026-12-07): Apple's terms where Apple
  has them, translations otherwise ("Apple + Übersetzung"). The translations were made by agents;
  no native speaker has checked them.

## Open questions

Parked by the maintainer "für später"; nothing decided yet.

- **`.exe` files that are Inno Setup installers do not open** (reported 2026-12-11). Upstream 7-Zip
  26.06 fails the same way ("Cannot open the file as archive"; `-tpe` lists only the stub's
  resources, `-t#` splits stub and data), because 7-Zip has no Inno Setup handler. So it is parity.
  Options: accept it and point to Open Inside # or innoextract; a clearer message for PE files with
  appended data; or an Inno Setup reader (beyond parity, a large piece of work).
- **The original port, [yrambler2001/7zip-macos](https://github.com/yrambler2001/7zip-macos),
  released 1.3.0 on 2026-12-19** (noted 2026-12-20). Its history shares only the upstream 7-Zip
  commits with Zipwerk, so it cannot be merged; compare feature by feature and port what Zipwerk
  lacks. New there: 7-Zip 26.06 with Split/Combine changes, extracting out of an open archive
  (archive's folder proposed, paths through a file refused, a sub-folder row in the Copy dialog),
  a benchmark `isRunning` race fix; earlier, a Quick Look extension (1.2.x) and command-URL secrets
  (1.1.3). Version numbers are not comparable: Zipwerk renamed itself after its own 1.3.2.
