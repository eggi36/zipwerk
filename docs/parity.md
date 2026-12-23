# How Zipwerk differs from 7-Zip on Windows

Zipwerk is a Mac app of its own that began as a port of the Windows 7-Zip File Manager (`7zFM.exe`),
its `7zG` launcher and its Explorer menu. Formats, options and the command line work as in 7-Zip;
where nothing else is decided, the app does what the Windows one does
([PRINCIPLES.md](PRINCIPLES.md#a-mac-app-of-its-own-with-7-zip-as-the-measure-for-archives)). This page
lists what is different, so a new difference gets an entry here. The audit made for the port, item by
item, is [`ai/history/parity.md`](../ai/history/parity.md).

## The same

Browsing archives as folders (including archives inside archives), two panels and four view modes,
Extract and Add to Archive with every option, Test, checksums (all hash methods), Benchmark, Split,
Combine, Link, Properties, comments, self-extracting archives (Windows SFX stubs), multi-volume
archives, encryption, the Options pages, the 93 official translations switched live, and the help
pages.

## Deliberately different

| Windows | macOS |
|---|---|
| The name 7-Zip in titles, menus and messages | **Zipwerk**, the product's own name (`SevenZipBundle.productName`, substituted in the lang texts by `SZLang.productName`); texts that name the engine (About: "7-Zip is free software", "Based on 7-Zip 26.06 by Igor Pavlov") keep 7-Zip |
| Explorer context menu (shell DLL) | a Finder Sync extension (the Zipwerk submenu), two Quick Actions and five Services |
| `7zG.exe`, a separate process | the same app in command mode (`Zipwerk.app/Contents/MacOS/Zipwerk a archive.7z files…`) |
| Registry `HKCU\Software\7-Zip` | `UserDefaults`, under the same value names |
| Recycle Bin | the Trash; Shift-Command-Backspace deletes permanently |
| `Zone.Identifier` stream ("Propagate Zone.Id"), default No | the `com.apple.quarantine` attribute; default **Yes** (1.1.3), so files extracted from a downloaded archive stay quarantined as with Archive Utility. A value you chose is kept |
| Any program can start `7zG.exe` with any command | the Finder extension and Quick Actions hand commands to the app through a URL that carries a secret and must be one of the menu's own commands; the full command line is the app's executable |
| Ctrl shortcuts, Insert key | Command shortcuts; Space selects; Option-Space toggles the selection |
| Drive letters, network neighbourhood | mounted volumes |
| Alternate data streams, NT security | hidden; POSIX mode, owner, group and link target shown instead |
| One `7zFM.exe` per window | one app, one window per launch; File ▸ New Window; a Dock click shows the open windows |
| Names in archives compared without case | compared with case, so `Foo` and `foo` are two items ([DECISIONS.md](DECISIONS.md#names)) |
| Language applied on OK | applied live; Cancel restores |

## Added on macOS

- **Theme**: Options ▸ Settings ▸ Theme — System, Light or Dark, independent of the system setting.
- **Options ▸ Settings**: under the Windows page's controls the theme, the code page for old
  archives, the Quick Look preview, *Leave out Mac files* and Reset All Settings; the other pages are
  the Windows ones.
- **Finder integration**: the Zipwerk submenu on Finder's right-click menu (configurable like the
  Windows one), Quick Actions, Services, document icons for 53 archive
  and disc-image types.
- **Mac window and dialogs**: a customizable toolbar in the title bar, a path bar and a one-line status
  bar, window tabs, dialogs as sheets, *More Options* in Add to Archive, a compact progress window.
- **Open Recent**: the last ten archives, in the File menu and the Dock menu.
- **Quick Look in the file manager**: Space previews the selected files, also inside an archive.
- **Leave out Mac files** (`._*`, `.DS_Store`, `__MACOSX`) when compressing (off by default) and when
  extracting (on by default).
- **Disc images** as the Iso7z plugin adds them on Windows, and GameCube and Xbox images; no plugin is
  needed.
- **Protected folders**: commands from Finder, Services and URLs never write into `~/Library` or a
  system folder through a link or a folder name from the archive
  (the exceptions: [architecture.md](architecture.md#command-urls)).
- **Nothing copied over what is still needed**: Copy and Move leave out a symbolic link that would
  replace the file it leads to. They also leave out an item that would replace something but cannot be
  read, or in a move within the volume, which reads no file, cannot be taken from its folder (locked, no
  write permission). They refuse a typed path that is an archive open in a window.
- **Back / Forward** (Command-[ / Command-]) over each panel's folder history.
- **Quick Look preview** (no Windows counterpart; 7-Zip has no Explorer preview handler): Finder's
  preview pane and the space-bar panel show an archive's summary (the Properties block: type,
  method, solid, counts, sizes, ratio) and its contents with the Details list's columns, icons and
  font, folders first; a tree instead of folder navigation. Read-only, no password prompt, capped
  at about 2 s / 10 000 entries. Options ▸ Settings ▸ *Quick Look preview for archives* (on by default).
- **Extract from an open archive into a sub-folder**: when the toolbar Extract or Copy (F5) takes
  items out of an archive into a folder, the Copy dialog has the Extract dialog's *Into new folder*
  row under the path: a checkbox, on by default, and the folder name made from the archive's name
  as *Extract to "name/"* would make it. Unchecked, the items go into the path as typed, as on
  Windows. Move, Combine and copies between folders keep the plain dialog
  ([DECISIONS.md](DECISIONS.md#extracting)).

## Known limitations

- Right-to-left languages are translated but not mirrored.
- About a quarter of the upstream translations are incomplete and fall back to English.
- Finder's own context menu, a drag into Finder and a drop on the Dock icon are tested up to the
  macOS boundary but have not been checked by hand on a signed build.
- The Windows-only parts — NTFS streams, drive imaging, the 32-bit limits, `.chm` help (replaced by
  the bundled HTML pages) — are not ported.
