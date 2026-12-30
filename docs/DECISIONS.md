# Decisions

What the maintainer decided, when, and why, grouped by topic. Do not reopen a decision here
without being asked; propose a change only with a new reason. Code rules are in
[PRINCIPLES.md](PRINCIPLES.md), the way we work in [WORKFLOW.md](WORKFLOW.md). The ones
from the time the port was built are under [From the original port](#from-the-original-port);
corrections to the inventories are in [`ai/requests.md`](../ai/requests.md).

## Direction

- **Zipwerk is a Mac app of its own; parity with Windows is no longer the goal** (2026-12-23). 7-Zip
  stays the measure for formats, options, the command line and exchange with Windows; the Windows
  File Manager is the default where nothing else is decided; no existing function is dropped without
  a decision. Why: interface, Finder integration, Quick Look, disc images and security had long gone
  their own way, while the rule still made reviews treat every difference as a defect. The rules:
  [PRINCIPLES.md](PRINCIPLES.md#a-mac-app-of-its-own-with-7-zip-as-the-measure-for-archives). "Parity"
  in older entries and in `ai/` refers to the earlier goal.

## Main window

- **The path may show twice** (2026-11-13). The editable address field and the path bar under the
  list both show the current folder. That is fine: the address field can be hidden. Do not propose
  removing either.
- **Title without a path subtitle, icon-only toolbar, Quick Look follows the selection**
  (2026-11-13, from the review of 1.3.0; checked in `NativeLookTests` and
  `UIProbe2/LaunchStateTests`). Done.

- **Starting the app again opens a new window; a click on the Dock icon shows the ones there are**
  (2026-10-03; the Dock click since 2026-10-04). The sender of the reopen event tells the two apart (`ReopenSender`).
- **An archive opened from Finder always gets a window of its own** (2026-10-03).
- **List and dialogs use SF Pro at 12.2 pt** (October 2026), measured against Segoe UI 9 on Windows
  ([`ai/reports/sffont.md`](../ai/reports/sffont.md)). `FM.ListFont` overrides it.
- **Option-Space toggles the selection of the focused item**, because Ctrl-Space belongs to macOS.

- **A window whose folder is gone starts in the home folder, without a message** (2026-12-30), for
  example when the folder was on a USB stick that was unplugged since (`NewWindowTests`). It is where a
  window with no remembered folder starts too. The request was about the stick; a deleted folder is
  treated the same. A path typed or opened by the user still gives the error.

## Dialogs and settings

- **Options ▸ Settings: each pop-up sits right after its own label** (2026-11-13, `FeedbackTests`),
  so the pop-ups do not line up. Asked for that way; not a layout bug.
- **Options ▸ System: with nothing selected, `+`, `-`, Space and Return change nothing**
  (2026-12-22, `OptGapsTests`). Windows takes every type then, but there *Apply* still has to be
  pressed. `*` selects all types.
- **Compress: with `-ad`, the dialog's volume field replaces `-v`**, as Windows does. Kept.
- **A folder opened from an archive opens nothing when one of its links is refused** (2026-12-22),
  as Windows does for any message.
- **Compress Options marks the default value as `* %1`** (the Windows form). Kept on purpose.
- **Recovered Edits** stay in `~/Library/Application Support/Zipwerk/Recovered Edits`. Could move
  somewhere more visible if the maintainer asks; not planned.

## Icons

- **The document icons are drawn by us: variant B** (2026-12-22). They used to be macOS's own
  archive icon with a label added, which is Apple's artwork and not ours to redistribute. Of two
  drafts the maintainer chose the one with a coloured band per format group and the extension in
  white on it, over the plain sheet with a grey label. `Mac/scripts/make-mac-icons.sh` draws them;
  never build an icon from a system icon or an SF Symbol.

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

## Extracting

- **Copy / toolbar Extract out of an open archive gets the Extract dialog's sub-folder row**
  (2026-12-20, from yrambler2001/7zip-macos 1.3.0; beyond parity): a checkbox, on by default, and
  the folder name made from the archive's name, so the items land in `<folder>/<archive name>/`.
  Unchecked, the items go into the path as typed, as on Windows. The maintainer chose it after
  comparing that release with Zipwerk ("Korrekturen + Unterordner"); the two fixes that came with
  it (the archive's folder as the proposal, a path through a file refused) are parity fixes.
- **Commands from Finder, Services and URLs never write into a protected folder through a link or a
  folder name from the archive** (2026-12-23, `ProtectedTargetTests`); it is an error. Links to other
  folders are still followed, and **Extract Here** directly in the home folder still writes a
  `Library` folder the archive holds. How it works:
  [architecture.md](architecture.md#command-urls).

## Names

- **Names in archives are compared with case, unlike Windows** (2026-12-22). `g_CaseSensitive` is
  true in our build. Up to 7-Zip 26.06 that was upstream's value for macOS, by a mistake in its test
  for iOS; 26.07 corrected the test and compares without case, so the port sets the value itself
  (`Mac/Core/Platform/SevenZipCoreMac.cpp`, `EngineNamesTests`). Comparing without case was tried and
  dropped: with folders such as `Foo` and `foo`, *delete files after compression* deleted a file that
  was not chosen, and Delete and Rename in a panel changed both. Masks typed in a panel ignore case,
  except in a file-system folder on a case-sensitive volume.

## Original port

- **yrambler2001/7zip-macos is compared feature by feature, not merged** (2026-12-20). Its history
  shares only the upstream 7-Zip commits with Zipwerk, and its version numbers are not comparable
  (Zipwerk renamed itself after its own 1.3.2). Compared up to its 1.3.0 (2026-12-19): the 26.06
  engine and assets, the Split/Combine changes and the benchmark race fix were already in Zipwerk;
  the extract-from-an-open-archive changes above were taken over.

## From the original port

Made before 2026-12, still in force:

- Swift and AppKit, with an Objective-C++ bridge (`SevenZipKit`) to the engine; `Mac/project.yml` is
  the project, the `.xcodeproj` is generated.
- macOS 14 is the oldest system.
- Ad-hoc signed by default; a Developer ID only through build settings.
- The official language files and the Windows self-extracting stubs stay. NTFS alternate streams and
  Windows security information are hidden.

## Localization

- **35 languages get the Mac-only texts** (2026-12-07): 34 that macOS itself offers, and Kazakh
  (`Mac/Resources/LangMac`). Apple's terms where Apple has them, translations otherwise ("Apple +
  Übersetzung"). The translations were made by agents; no native speaker has checked them.

## Open questions

Parked by the maintainer "für später"; nothing decided yet.

- **`.exe` files that are Inno Setup installers do not open** (reported 2026-12-11). Upstream 7-Zip
  26.06 fails the same way ("Cannot open the file as archive"; `-tpe` lists only the stub's
  resources, `-t#` splits stub and data), because 7-Zip has no Inno Setup handler. So it is parity.
  Options: accept it and point to Open Inside # or innoextract; a clearer message for PE files with
  appended data; or an Inno Setup reader (beyond parity, a large piece of work).
