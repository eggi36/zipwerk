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
archives, encryption, the Options pages, the 93 official languages switched live, and the help
pages.

## Deliberately different

| Windows | macOS |
|---|---|
| The name 7-Zip in titles, menus and messages | **Zipwerk**, the product's own name (`SevenZipBundle.productName`, substituted in the lang texts by `SZLang.productName`); texts that name the engine (About: "7-Zip is free software", "Based on 7-Zip 26.07 by Igor Pavlov") keep 7-Zip |
| Explorer context menu (shell DLL) | a Finder Sync extension (the Zipwerk submenu), two Quick Actions and five Services |
| `7zG.exe`, a separate process | the same app in command mode (`Zipwerk.app/Contents/MacOS/Zipwerk a archive.7z files…`) |
| Registry `HKCU\Software\7-Zip` | `UserDefaults`, under the same value names |
| Recycle Bin | the Trash; Shift-Command-Backspace deletes permanently |
| `Zone.Identifier` stream ("Propagate Zone.Id"), default No | the `com.apple.quarantine` attribute; default **Yes** (1.1.3), so files extracted from a downloaded archive stay quarantined as with Archive Utility. A value you chose is kept |
| Any program can start `7zG.exe` with any command | the Finder extension and Quick Actions hand commands to the app through a URL that carries a secret and must be one of the menu's own commands; the full command line is the app's executable |
| Ctrl shortcuts, Insert key | Command shortcuts; Option-Space toggles the selection of the focused item; Space is Quick Look, and Insert only in alternative selection mode |
| Drive letters, network neighbourhood | mounted volumes |
| Alternate data streams, NT security | hidden; POSIX mode, owner, group and link target shown instead |
| One `7zFM.exe` per window | one app, one window per launch; File ▸ New Window; a Dock click shows the open windows |
| Names in archives compared without case | compared with case, so `Foo` and `foo` are two items ([DECISIONS.md](DECISIONS.md#names)) |
| An ISO image made by macOS shows its short names (`HELLO.TXT`), since 7-Zip 26.07 | shows its full names |
| A window whose folder is gone starts in the nearest folder above it that is still there, without its drive in the root folder | starts in the home folder ([DECISIONS.md](DECISIONS.md#main-window)) |
| Options: OK, Cancel and Apply | a Settings window without them: every change, the language too, applies at once |

## Smaller differences, not decided

Found in December 2026, when the inventory of the Windows app was checked against 7-Zip 26.06 again. Most
come from a mistake in the first inventory; none of them is a decision of the maintainer yet.

| Windows | macOS |
|---|---|
| Files dropped from Explorer on a folder open Add to Archive; copying and moving are only in the menu of a right-button drag | files dropped from Finder on a folder are moved, or copied from another volume, as in Finder; Option copies, Command moves, Control asks |
| Dragging items onto a folder of the same panel does nothing | moves them into that folder |
| Unsorted keeps folders before files | Unsorted is the order of the archive or folder itself, folders and files mixed |
| Shift+F5 and Shift+F6 propose the item's own name, to be changed | they propose the folder shown; accepted as it is, the answer is an error: "Cannot copy files onto itself", in an archive "Cannot create folder" |
| Copy or Move of one item of a folder to a path without a separator at the end: the last part is always the new name, and only the folder before it is created | when that path is an existing folder, the item goes into it; when the folder before the last part is missing, the whole path is created as a folder |
| Copying a symbolic link copies the file or folder it leads to | the link itself is copied |
| Alt+Left and Alt+Right show the focused folder in the other panel, on `..` the folder above; on a file nothing happens | on an archive they open it in the other panel, on any other file of a folder they show that folder there; on `..` nothing happens |
| A wildcard in a typed path opens the first match when that is a folder, otherwise the folder it is in | opens the folder and selects the matches |
| Five or more spaces in a row are shortened in a name in the list | four or more |
| Edit in a read-only archive: the message that the file cannot be written back comes after the file was changed | it comes before the editor starts |
| Diff compares files in folders only | also two files of an archive |
| An archive open in a panel is locked: it cannot be deleted, renamed or replaced | it can, like any open file on a Mac (only Copy and Move refuse its path typed as the target); once it was replaced, that panel refuses changes until the archive is opened again; once it was deleted or renamed, a change there writes it again under its old name |
| Items cannot be moved from one archive into another | they are copied, and deleted from the first archive when all of them have arrived |
| Open Outside on a folder of an archive hands the shell a path that it cannot open | extracts the folder and shows it in Finder |

## Added on macOS

- **Theme**: Options ▸ Settings ▸ Theme — System, Light or Dark, independent of the system setting.
- **Options ▸ Settings**: under the Windows page's controls the theme, the code page for old
  archives, the Quick Look preview, *Leave out Mac files* and Reset All Settings; the other pages are
  the Windows ones.
- **Finder integration**: the Zipwerk submenu on Finder's right-click menu (configurable like the
  Windows one), Quick Actions, Services, document icons for 53 archive
  and disc-image types.
- **Mac window and dialogs**: a customizable toolbar in the title bar (at first without labels), a path
  bar and a one-line status bar, window tabs, dialogs as sheets, *More Options* in Add to Archive, a
  compact progress window.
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
- Only 28 of the 92 upstream translations are complete, and 44 lack more than a hundred of the 444
  texts; what is missing falls back to English.
- A drag into Finder, a drop from Finder and a drop on the Dock icon are tested up to the macOS boundary
  at most, a key held down during such a drop not at all: only drags between and within the panels are
  made with the mouse in a test.
- The Windows-only parts — NTFS streams, drive imaging, the 32-bit limits, `.chm` help (replaced by
  the bundled HTML pages) — are not ported.
