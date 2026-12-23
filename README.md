# Zipwerk

**Native Archive Manager for macOS, powered by 7-Zip.**

Zipwerk is an archive manager made for the Mac: the 7-Zip 26.06 engine under a native AppKit
interface, with Finder integration, Quick Look and disc images. It opens and makes the same archives
as 7-Zip on Windows and has the functions of its File Manager — two panels, every compression option,
checksums, benchmark, 93 languages — and goes its own way where a Mac app should.

> **Unofficial.** Zipwerk is not affiliated with or endorsed by Igor Pavlov or the 7-Zip
> project. 7-Zip is Igor Pavlov's work ([7-zip.org](https://www.7-zip.org)). Zipwerk grew out of
> [yrambler2001/7zip-macos](https://github.com/yrambler2001/7zip-macos), the macOS app built on
> [ip7z/7zip](https://github.com/ip7z/7zip), and was called *7-Zip for macOS* up to version 1.3.2.
> Please report problems with Zipwerk here, not to 7-Zip.

Current version: **Zipwerk 2.2.0**, based on 7-Zip 26.06.

<p align="center">
  <img src="docs/images/window-main-light.avif" width="870" alt="The main window, light theme"><br>
  <img src="docs/images/window-main-dark.avif" width="870" alt="The main window, dark theme">
</p>

## Features

- **Browse and edit archives like folders** — 7z, ZIP, RAR, TAR, GZip, BZip2, XZ, Zstandard, CAB,
  ISO, DMG, WIM, MSI, RPM, DEB, APFS, VHD and the rest of 7-Zip's formats, including archives
  inside archives. Double-click or Enter opens any file 7-Zip can read inside the file manager —
  an `.epub`, `.docx` or `.jar` too — and hands everything else to its default application.
- **Disc images** — CUE/BIN (a `.bin` also on its own), CCD/IMG (CloneCD), MDS/MDF (Alcohol 120%),
  NRG (Nero), CDI (DiscJuggler), GDI (Dreamcast), CHD (MAME), CSO / ZSO / CISO, ISZ (UltraISO), ECM
  and zisofs, as the Iso7z plugin adds them to 7-Zip on Windows: data tracks open as ISO, audio
  tracks come out as WAV, multi-session discs show each session. **GameCube** (`.gcm`, GameCube
  `.iso`) and **Xbox / Xbox 360** images (XISO and whole disc images) open with the game's own
  file system.
- **Two panels**, four view modes, sortable columns with the sort direction shown, flat view,
  folder history, favorites and 7-Zip's keyboard map.
- **A Mac look**: the toolbar in the title bar with SF Symbols, Back / Forward / Up next to the
  folder's name, a Finder-style list with a one-line status bar ("13 items · 104 GB available"), a
  path bar, tabs, sheets for dialogs, Undo for Move to Trash. Dialogs are laid out the Mac way and
  keep every option: Add to Archive shows the basics and the rest under "More Options", and the
  progress window is compact, with the details one click away. The toolbar is customizable
  (right-click ▸ *Customize Toolbar…*): more commands and a Finder-style view switcher can be
  added.
- **Quick Look in the file manager** — Space previews the selected files, also files inside an
  archive (extracted to a temporary folder for the preview), and the preview follows the
  selection.
- **Extract** with every path and overwrite mode, from an open archive also into a new folder named
  after it; **Add to Archive** with the full set of
  compression options, AES-256 encryption (including file names), multi-volume and
  self-extracting archives.
- **Leave out Mac files** — two settings for the files macOS writes next to your own (`._*`
  AppleDouble files, `.DS_Store`, `__MACOSX` folders), and a checkbox in Add to Archive. *When
  compressing* (off by default) keeps them out of every archive you make, so archives shared with
  Windows and Linux users contain only your files; *when extracting* (on by default) leaves them
  out too, so a zip made with Finder unpacks without its `__MACOSX` folder.
- **Names in old archives read as on Windows** — zips from DOS and Windows zippers without the
  UTF-8 mark show "Bücher.txt", Chinese, Japanese or Cyrillic names correctly, with the code page
  of your language or one you pick in Options ▸ Settings.
- **Open Recent** — the last ten archives in File ▸ Open Recent and in the Dock menu.
- **Test**, **checksums** (CRC32, CRC64, SHA-1, SHA-256, SHA-512, BLAKE2sp, XXH64 and more),
  **Benchmark**, **Split**, **Combine**, **Link**, Properties and comments.
- **Finder integration** — a Zipwerk submenu on Finder's right-click menu, Quick Actions, Services,
  and document icons for 53 archive and disc-image types.
- **Quick Look preview in Finder** — select an archive (or a one-file disc image) in Finder or
  press Space to see its summary and contents as 7-Zip lists them, without opening the app.
- **93 languages** — the official 7-Zip translations, switchable while the app runs. In 35 of
  them (the languages macOS offers, and Kazakh) the Mac additions are translated too: the standard
  menus, the new dialog labels, the status bar and the Finder texts.
- **Light and Dark** — the app follows the system by default (Options ▸ Settings ▸ Theme fixes it
  to Light or Dark), and its icon has a Dark-mode look too.
- **Native and offline**: Swift and AppKit on top of 7-Zip's own C/C++ engine, with a few small patches
  that are [listed](Mac/docs/upstream-patches.md). No emulation, no other third-party code, no network access — the app does not check for updates.
- The About box shows the exact build (number, time and commit), so every build can be told apart.

**Add to Archive**

<p align="center"><img src="docs/images/window-add-to-archive.avif" width="560" alt="Add to Archive"></p>

**Extract**

<p align="center"><img src="docs/images/window-extract.avif" width="608" alt="Extract"></p>

**Properties of an item inside an archive**

<p align="center"><img src="docs/images/window-properties.avif" width="680" alt="Properties of an item inside an archive"></p>

**Options ▸ Settings** (with the theme, the code page for old archives, Quick Look, the Mac-file
options and Reset All Settings below them)

<p align="center"><img src="docs/images/window-options-settings.avif" width="590" alt="Options ▸ Settings"></p>

**The right-click menu with the Zipwerk submenu** (Finder shows the same submenu)

<p align="center"><img src="docs/images/window-context-menu.avif" width="1200" alt="The right-click menu with the Zipwerk submenu"></p>

## Install

Requires **macOS 14 (Sonoma) or newer**, on Apple Silicon or Intel (the release is a universal app).

### Disk image

Download `Zipwerk-2.2.0.dmg` (the version in the name changes with each release) from
[Releases](https://github.com/eggi36/zipwerk/releases), open it and drag **Zipwerk** onto
**Applications**. The app is universal: one download for Apple Silicon and Intel Macs.

### From source

See [docs/building.md](docs/building.md). In short, with Xcode 26 and
[XcodeGen](https://github.com/yonaskolb/XcodeGen):

```sh
Mac/scripts/build.sh --release      # or Mac/scripts/run.sh to build and launch a Debug build
Mac/scripts/package.sh              # the universal Release app as a disk image in Mac/build
```

## First launch: Gatekeeper

The app is **ad-hoc signed, not notarized** — there is no paid Apple Developer ID behind this
project. A copy installed from the disk image is therefore blocked the first time ("Apple could
not verify "Zipwerk" is free of malware"). To allow it:

1. Open Zipwerk once and dismiss the warning.
2. Open **System Settings ▸ Privacy & Security**, scroll to **Security**, and click
   **Open Anyway** next to the message about Zipwerk.
3. Confirm with Touch ID or your password. Later launches open normally.

On macOS 15 and later the old right-click ▸ Open shortcut no longer bypasses this; use the steps
above. If you prefer the terminal, removing the quarantine attribute does the same:

```sh
xattr -dr com.apple.quarantine /Applications/Zipwerk.app
```

Builds you make yourself are not quarantined and open directly.

## Moving from 7-Zip for macOS 1.x

Zipwerk is the same app under a new name, but macOS treats it as a new app. On its first launch
from `/Applications`, Zipwerk takes over your settings from 7-Zip for macOS (they stay untouched
there), switches on its own Finder menu, Quick Actions and Quick Look preview unless you had
switched them off, switches the old app's extensions off so Finder shows one menu, opens the
archive types 7-Zip for macOS opened by default, and offers to move the old app to the Trash.

## Finder integration

On the first launch from `/Applications`, Zipwerk switches its Finder menu and Quick Actions on.
They can be switched with **Options ▸ Zipwerk ▸ Integrate Zipwerk to shell context menu**, or in
**System Settings ▸ General ▸ Login Items & Extensions**:

- under **File Providers** (Finder Sync), **Zipwerk** — the Zipwerk submenu on Finder's
  right-click menu and a toolbar button;
- under **Finder**, **Extract with Zipwerk** and **Compress with Zipwerk** — the Quick
  Actions.

The five **Zipwerk: …** Services need nothing; they are in every app's Services menu. Options ▸
Zipwerk chooses which of the eleven menu entries Finder shows, as on Windows. If the menu never
appears, `pluginkit -m -p com.apple.FinderSync -v` shows whether the extension is enabled (`+`) and
which copy of Zipwerk it belongs to — with several copies of the app on the Mac (a build folder, an
old disk image), Finder may use the extension of another copy.

The **Quick Look preview** is on from the first launch: select an archive in Finder and look at the
preview pane, or press Space. Options ▸ Settings ▸ **Quick Look preview for archives** switches it
off (it is the same switch as System Settings ▸ General ▸ Login Items & Extensions ▸ Quick Look).
If Finder still shows the plain icon right after installing, run `qlmanage -r` or log out and back in.

The app itself is not sandboxed (it is a file manager), so macOS asks once for access to Desktop,
Documents, Downloads, removable and network volumes as you open them. The Finder extensions are
sandboxed and only see the files you selected.

## File associations

macOS keeps Apple's own apps as the default for many archive types (Archive Utility for `.zip`,
`.gz`, `.tar`, `.xz`, `.bz2`; DiskImageMounter for `.iso` and `.dmg`), so installing Zipwerk does not
change what a double-click opens in Finder. To open archives with Zipwerk — and to see its archive
icons in Finder — choose the types in **Zipwerk ▸ Settings ▸ System**: click a type in the column
with your user name to associate it (or `+` to associate every type). macOS asks you to confirm each
change of default application. A single type can also be switched in Finder with **Get Info ▸ Open
with ▸ Zipwerk ▸ Change All…**.

## Updates

The app does not check for updates and makes no network request. New versions are on the
[releases page](https://github.com/eggi36/zipwerk/releases).

## Differences from 7-Zip on Windows

Archives, compression options and the command line work as in 7-Zip. The app around them is a Mac app
of its own: it began as a port of the Windows File Manager, still has its functions, and differs where
the Mac calls for it — Finder instead of Explorer, the Trash, Command shortcuts, the quarantine
attribute instead of Zone.Identifier, and the macOS additions. The differences are summarised in [docs/parity.md](docs/parity.md). Known
limitations: right-to-left languages are not mirrored, about a quarter of the upstream translations
are incomplete, and in the languages without Mac texts the Mac additions stay English.

## Contributing

Bug reports and pull requests are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md), and
[SECURITY.md](SECURITY.md) for vulnerabilities. Developer documentation:

- [docs/building.md](docs/building.md) — requirements, scripts, signing
- [docs/architecture.md](docs/architecture.md) — engine, bridge, app, extensions
- [docs/testing.md](docs/testing.md) — unit, app-hosted and UI tests
- [docs/upstream.md](docs/upstream.md) — following upstream 7-Zip and the patches to it
- [docs/releasing.md](docs/releasing.md) — CI, cutting a release, signing secrets

Problems in the archive engine itself (a format, compression, the command-line `7zz`) belong
upstream at [7-zip.org](https://www.7-zip.org).

## How this was built

Most of the port was written by AI agents (Claude Code) directed by the maintainers, one scoped
agent per feature, each checked against the Windows app. The plans, specifications and per-feature
reports are kept in [`ai/`](ai/README.md); commits written by an agent carry a
`Co-Authored-By` trailer.

## License

7-Zip is Copyright (C) 1999-2026 Igor Pavlov; the macOS port is Copyright (C) 2026 Yurii Synyshyn
(yrambler2001); Zipwerk's changes are Copyright (C) 2026 eggi36. All are under the
**GNU LGPL 2.1 or later**, with parts under the BSD 3-clause and 2-clause licences and the RAR code
under the unRAR license restriction — see [LICENSE](LICENSE), [DOC/License.txt](DOC/License.txt)
and [NOTICE](NOTICE) (bundled assets, trademarks, upstream patches). Upstream's own readme is
[DOC/readme.txt](DOC/readme.txt).
