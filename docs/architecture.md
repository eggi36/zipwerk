# Architecture

```
upstream engine (C/, CPP/, Asm/)          unchanged apart from a few guarded patches
        │  static library SevenZipCore
        ▼
SevenZipKit bridge (Mac/Core/)            Objective-C++; pure Objective-C headers, no C++ in Swift
        │  framework
        ▼
Zipwerk.app (Mac/App/)                      Swift + AppKit: windows, panels, dialogs, menus, settings
        ├── FinderSync.appex              Finder context menu and toolbar button
        ├── QuickActionExtract.appex      Finder Quick Actions
        ├── QuickActionCompress.appex
        └── QuickLook.appex               Quick Look preview of archives (links the app's SevenZipKit)
```

## Engine

The 7-Zip engine is compiled in place from the upstream source tree (the `7zz` source set without
the console front end, plus the file-manager `UI/Agent` layer that browses archives as folders).
Edits to upstream files are kept to a minimum, guarded by `#ifdef _WIN32` / `__APPLE__`, and listed
in [`Mac/docs/upstream-patches.md`](../Mac/docs/upstream-patches.md). Platform pieces the engine
expects from Windows (string resources, settings, volume type) are implemented in
`Mac/Core/Platform/`.

## Bridge: SevenZipKit

`Mac/Core/include/` is the whole API Swift sees, prefixed `SZ`:

- `SZCodecs` (formats), `SZFolder` / `SZArchiveOpener` / `SZFileSystemFolder` / `SZRootFolder`
  (the folders a panel shows: archives, the file system, the volume list),
  `SZFolderOperations` (copy, move, delete, rename),
- `SZExtractor`, `SZUpdater` (add / update / delete), `SZHasher`, `SZBenchmark`, `SZSplitFile`,
- `SZLang` (the official `Lang/*.txt` files, plus `LangMac/<code>.txt` for the macOS additions), `SZSettings` (settings under the Windows registry
  value names, stored in `UserDefaults`),
- `SZProgressDelegate` (progress, overwrite and password questions, messages).

Long operations run off the main thread. Their callbacks arrive on that worker thread and must not
touch AppKit; the app's `OperationRunner` brings them to the main thread. Errors are `NSError`s
carrying the engine's HRESULT and message.

## App

`Mac/App/` mirrors the Windows file manager's structure:

| Folder | Contents |
|---|---|
| `MainMenu.swift`, `AppDelegate.swift` | the menu bar (every item keeps its Windows `IDM_*` ID in a comment), launch, open events |
| `MainWindow/` | the window, toolbar, two-panel split view |
| `Panel/` | one file-manager panel: list and icon views, address bar, navigation, selection, drag and drop, context menu |
| `Commands/` | one file per command family (extract, compress, tools, options) |
| `Dialogs/` | one file per Windows dialog (`IDD_*`) |
| `Support/` | settings, language, formatting, icons, the operation runner, temp files, theme |
| `Integration/` | Finder integration, the `zipwerk://` URL commands, the 7zG-style command line |

The app is not sandboxed (it is a file manager); the extensions are, and forward commands to the
app through the `zipwerk://` URL scheme — all but the Quick Look extension, which only reads.

### Threading

- Engine calls that open, read or write run off the main thread: operations on a worker of
  `OperationRunner`, folder loads on the serial `queue` of their panel. The table of formats
  (`SZCodecs`) is loaded early on a worker and may be used from the main thread.
- **Never start a modal session from a block on the main dispatch queue.** That queue is serial:
  while the block runs, a worker's `DispatchQueue.main.sync` is never delivered, and both wait for
  ever. Anything that may show a dialog goes to the main thread through `MainRunLoop`
  (`perform`, or `performAndWait` for an answer), which uses the main run loop instead.
- One `SZFolder` is never used by two threads: a command that works on a panel's folder first parks
  every panel that shows the archive (`parkPanels(showing:)`).

### Quick Look preview

`Mac/QuickLook/` is a view-based `com.apple.quicklook.preview` extension for 48 of the types the app
declares: not for the sheet files CUE, CCD, GDI and MDS, nor for the generic "Archive (Zipwerk)" type
of the extensions without a type of their own. It links the app's `SevenZipKit.framework` through
`@executable_path/../../../../Frameworks`, so there is one engine in the bundle. On a background
queue `ArchivePreviewBuilder` opens the archive with `SZArchiveOpener` (no password delegate: an
archive with encrypted headers is reported, not unlocked), reads every item in flat mode into a
tree, and stops after 2 s or 10 000 entries; a `.tar.gz` / `.tar.bz2` / `.tar.xz` / `.tar.zst` is
listed from its decompressed stream (`SZStreamTar`: the outer handler writes into an in-memory
pipe that the tar handler reads sequentially), so nothing is ever extracted. `ArchivePreviewView`
draws it with the panel's own code (`Formatting`, `Icons`, `ListFontChoice`). The extension's only entitlement is the sandbox; the app pushes the language, theme
and time format into its container (`QuickLookPreferences`). Options ▸ Settings switches it through
PlugInKit (`QuickLookExtensionControl`), like the Finder extension. The preview has no title or
button of its own: Quick Look's title bar names the file and opens it with Zipwerk. Every custom
`draw(_:)` fills its bounds, never the dirty rect — with the macOS 14 SDK views do not clip to their
bounds, and in the Quick Look host a 1 pt line asked to draw 820 x 560 painted over the 1.2.0
summary. Debug builds can snapshot the preview inside the real host (`PreviewDebugSnapshot`).

### Command URLs

Any process can open a URL, so the app accepts `zipwerk:///run` (and `x-zipwerk:`) only when both
hold:

- **The URL carries the app's secret** (`&token=`). The app creates 256 random bits on its first
  launch and stores them under `Integration.URLToken` in its settings domain. The Finder extension
  and the Quick Actions read it from the settings snapshot the app writes into their containers at
  every launch, or from the app's domain (read-only shared-preference entitlement). The comparison
  is constant-time. **Reset All Settings** discards it and the relaunched app makes a new one. An
  extension that finds none (the app has never been opened) does not send its command: it launches
  the app, which creates the secret and asks the user to choose the command again.
- **The command is one the extensions build** (`URLCommandPolicy`): the argv must equal what the
  Finder menu model produces for the items it names (extract into the archive's folder, test, add
  next to the items, compress and email, checksums, open), with list files only from the
  temporary folders of the extensions and the app, and no target in `~/Library` (except iCloud Drive and
  `CloudStorage`) or a system folder once symbolic links are resolved. Services apply the same
  target checks.

What an archive holds is only known while it is extracted, so for these commands and the Services
the engine asks the policy again as it writes (`SZExtractOptions.protectedPathTest`,
`URLCommandPolicy.refusesWriting`): an item whose folder is reached through a symbolic link that
leads into a protected folder is an error and is not written, and neither is a folder item that
leads through such a link to the protected folder itself (its mode and date stay). An output folder
that the archive itself names (the partition of a disk image) may not be a protected folder or lie
above one. Links to other folders are followed. With *Absolute pathnames* an item for a protected
folder outside the output folder is refused as well. **Extract Here** in the home folder still writes a `Library` folder
that the archive holds, and a protected folder the user chooses in the Extract dialog is accepted.
The app's own commands and its command line are not checked.

A refused URL runs nothing, is logged (`log stream --predicate 'subsystem == "io.github.eggi36.zipwerk"'`)
and shows one error box. `zipwerk:///settings` and `zipwerk:///error?code=` need no secret: they
only push settings, show the Options window or show one of a few fixed messages. The full 7zG
grammar remains available to the command line (`Zipwerk.app/Contents/MacOS/Zipwerk a …`).

## Resources

`Mac/Resources/`: `Lang/`, `SFX/`, `Help/` (from the official release, see
[building.md](building.md#bundled-assets)), `Icons/` (the document icons) and `AppIcon.icon` (the app
icon, an Icon Composer icon with a Dark-mode look), both drawn by `Mac/scripts/make-mac-icons.sh`,
`LangMac/` (below) and `App.entitlements`. Each target's `Info.plist`, and the entitlements of the
extensions, are in the target's own folder.

### Language files

`Lang/*.txt` and `LangMac/*.txt` are not `key = value` files but lists of strings with a running
number, read by `CLang` (`CPP/Common/Lang.cpp`):

- UTF-8, an optional BOM, then the exact line `;!@Lang2@!UTF-8!`. Carriage returns are dropped.
- A line of digits only sets the current ID, which may not go back. Any other line is the string of
  the current ID, stored as it is, and the ID goes up by one.
- An empty line and a comment (`;` first) also use up one ID and store nothing: the string is then
  missing and the built-in English is shown.
- `\n`, `\t` and `\\` are escapes. `&` marks the Windows access key, `{0}` and `{1}` are filled in
  by the caller.
- String 0 must be `7-Zip`, or the file is refused.

## Component APIs

What each part offers to the others is described in [`ai/api/`](../ai/api/).
