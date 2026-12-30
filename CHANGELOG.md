# Changelog

All notable changes to Zipwerk (called 7-Zip for macOS up to 1.3.2) are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the port uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html) for its own version; the engine version
is upstream 7-Zip's (for example *Zipwerk 2.0.0, based on 7-Zip 26.06*).

## [Unreleased]

## [2.3.0] — 2026-12-30

Zipwerk 2.3.0, based on 7-Zip 26.07.

**This is a security release; updating is recommended for everyone.** 7-Zip 26.07 fixes bugs and
vulnerabilities in the engine; upstream does not say which vulnerabilities.

### Changed

- Updated the engine to 7-Zip 26.07: better support for ISO, CRAMFS and CPIO archives, and the fixes
  above. The language files, the help and the modules for self-extracting archives are from 26.07 too.
- ISO images with both kinds of long names now show the Rock Ridge ones, as 7-Zip 26.07 does, but not for
  images made by macOS itself: those hold their full names only as Joliet, and 26.07 shows them as
  `HELLO.TXT`.
- The warning about file names that hide their real extension behind spaces now also counts the other
  characters that show as blank or as nothing, as 7-Zip 26.07 does.
- Two or more slashes in a row inside a typed path of files to add, to hash or to open count as one.
- Names in archives are still compared with case. 7-Zip 26.07 no longer does that on macOS, but `Foo` and
  `foo` are two items, and deleting one must not delete the other.

### Fixed

- A window whose folder was on a disk that is no longer connected, or was deleted, opened with the error
  "Path not found". It starts in the home folder now, without a message.

## [2.2.1] — 2026-12-25

Zipwerk 2.2.1, based on 7-Zip 26.06.

### Fixed

- Items dragged from an open archive onto the other panel, or onto a panel of another window, were not
  accepted. They are extracted into the folder shown there, or added when it shows an archive.
- Copying or moving one file or folder under a new name: the name typed behind the folder in the Copy or
  Move dialog was taken as a folder, so a file gave an error and a folder ended up inside a new one.
- A symbolic link copied or moved onto the file it leads to replaced that file, after a question, and the
  content was gone. The link is left out now, with a message.
- Copying a file that cannot be read, or moving a locked one within the volume, over an existing file
  deleted the existing one after the question, and nothing took its place. The item is left out now, with
  a message.
- Moving a folder to another volume, or into a folder of its name, stopped at a subfolder that cannot be
  read. The rest is moved now, and that one stays.
- The text of a symbolic link that is not UTF-8 is copied unchanged, except to exFAT and FAT32, which do
  not take it.
- Several dialogs, such as the password question when an archive is opened, blocked other work of the
  app while they were open, and in rare cases could have made it hang.
- *Eliminate duplication of root folder* in the Extract dialog had no effect when the box was already
  checked as the dialog opened, which it is after an extraction with the box checked.

## [2.2.0] — 2026-12-23

Zipwerk 2.2.0, based on 7-Zip 26.06.

**This is a security release; updating is recommended for everyone.** In certain cases an archive
extracted from the Finder menu or a Service could write into a protected folder such as `~/Library`,
files added to an encrypted archive could be stored without encryption, and some extracted items did
not carry the quarantine mark that Gatekeeper checks.

### Security

- Extract commands from Finder, a Service or a link that give each archive its own folder are
  refused when a symbolic link beside those folders leads into a protected folder such as
  `~/Library`, and the Services no longer extract into the home folder when an archive comes from
  elsewhere.
- The same commands also check while they extract: nothing is written through a symbolic link in the
  output folder that leads into a protected folder, nor into a protected folder whose name comes
  from inside the archive (the partition of a disk image). An error is shown instead. Links to other
  folders work as before.
- A file edited in, or added to, an open archive whose password is known was stored unencrypted
  (zip, and 7z without encrypted file names). It is now encrypted with that password. A password an
  item could not be read with is no longer remembered.
- Add to Archive: changing the format after typing a password cleared it; with *Show Password* on
  the archive was then created without encryption.
- Folders extracted from a downloaded archive, and everything in a folder opened from one, carry the
  quarantine mark, so Gatekeeper checks apps too.
- Extracted files without write permission did not get the archive's quarantine mark.
- An archive opened through a symbolic link passes its quarantine on to the files opened from it.
- Quick Look says when a `.tar.gz` is damaged or incomplete, and no longer crashes on crafted
  archives.
- The progress window and the status bar could crash on absurd sizes from a damaged archive.
- Crafted disc images no longer hang the app.
- Opening an item with a wrong password or damaged data shows the error and opens nothing, and an
  item of unknown size (`.bz2`, `.zst`, `.lzma`) no longer fills the memory.
- The Finder extension no longer writes the names of selected files readably into the system log.

### Changed

- **New document icons.** Archives in Finder show a sheet with a zipper and a band in the colour of
  their kind (7z blue, ZIP amber, RAR purple, tar and compressors green, disc and disk images teal,
  packages and older archivers brown, everything else grey) with the type in white, from 64 pixels
  up; the icon the remaining types share has no text. They are drawn for Zipwerk; the old ones were
  based on macOS's own archive icon.

### Fixed

- An edited item goes back into the item it was opened from. After another change to the archive its
  old position was used, which could overwrite a different file. If the item is gone, the edited
  file is kept and the message says where.
- Editing an item and then moving to another folder of the same archive could crash the app when the
  edit was written back.
- Moving items from one open archive to another deleted the originals even when some of them could
  not be extracted (a wrong password, damaged data, two items of one name in the flat view). The
  move now stops and deletes nothing.
- An archive open in two panels or windows, or changed by another program, lost those changes when
  it was updated from the first one. The update is now refused until the archive is opened again,
  also when the change came while it ran, and so is a move from an archive into itself.
- Delete, Move, Rename and Comment could work on a neighbouring item when the list was being loaded
  again at that moment, for example after pressing Delete twice in a large folder. They now find
  the items shown by name.
- A list that reloads while a name is being edited no longer applies the new name to another file.
- The second panel, switched on in a window already on screen, was too narrow and its list empty. It
  now fills its half.
- In the flat view, sorting or refreshing selected every item with the same name as a selected one.
- Copying or moving a file into its own folder reached through a symbolic link deleted the file.
  It is now refused, as is copying a folder into itself that way.
- Cancelling while an updated archive was being moved into place from another disk left only a
  temporary file. The move is now finished, and when it fails the message names that file.
- Files in sub-folders can be opened from the flat view of an archive; it said "was not extracted".
- Extracting to a folder, or an archive, with `*` in its name no longer writes to a different
  folder, and folders and archives with `?` or `*` in their name open from Back, Favorites, the
  history and at launch.
- CRC in the flat view of an archive computes the selected items; Link, Split and Combine use the
  item's real folder.
- Dragging an item out of an archive never overwrites an existing file. Items whose names begin with
  `._` can be dragged out and copied to another archive.
- Dropping on a folder inside an open archive adds to the open folder, the one the question names.
- Every save of a file opened from an archive is noticed, also with editors that replace the file. A
  folder opened from an archive no longer offers an update that cannot work; if you changed it, it
  is kept in Recovered Edits.
- Extracting several archives stops when the disk is full.
- Copying or deleting a locked or hidden symbolic link no longer changes the file it points to.
- Link no longer deletes what is at *Link from* when the new link cannot be made, and no longer
  replaces a link by one that leads back to itself.
- Add to Archive: names such as `.env`, `~name` and, from Finder, `Project v1.2` are proposed
  correctly; changing the dictionary size or memory use keeps the chosen threads and *Non-solid* or
  *Solid*; a dictionary of 2 or 3 GB is remembered; choosing an earlier archive also chooses its
  format.
- The Add to Archive dialog opened from Finder while Zipwerk was not running works fully, and
  *Compress and email* waits for the mail app.
- Checksum files keep their entries when more files are added. Checksum results count an unreadable
  file once, and Cancel works while a checksum file is verified.
- Options: a file type can be given back to the app that opened it before, and *Reset All Settings*
  is refused while an operation runs. On the System page, `+`, `-`, Space and Return change nothing
  when nothing is selected; they changed every file type.
- Delete Temporary Files: the context menu works on the item you right-clicked.
- Elapsed time, speed and remaining time leave pauses out.
- Ending a rename without a change no longer strips spaces from the name, and Option with a digit
  types its character while you edit a path or a name.
- A viewer or editor that is no longer installed is reported.
- Command line: more switches take effect, and unsupported ones report an error.
- Disc images: Video CD movies behind a pregap and later CloneCD sessions are read from the right
  place, and cue sheets with a byte order mark or with gaps in the previous file open. Incomplete or
  damaged images are reported instead of being filled with zeros, and one damaged part of a CHD no
  longer stops the other tracks.
- Link: clearing "Link to" removes a link to a file too, instead of reporting "Incorrect link type".
- Add to Archive: the memory-limit error says what each number is.
- Options: a page with an invalid value stays open until it is corrected, and its error appears
  once.
- Options > System: clicking several types quickly no longer asks for the same type twice, the last
  click counts, and extensions of one type (gz and gzip) change together.
- Options: switching the Finder menu or Quick Look on and off quickly ends at the last click.
- Esc closes the progress window after an operation has ended with messages.
- Delete Temporary Files: double-clicking a column header no longer opens the selected item, "Open
  Outside : Zipwerk" does not follow links, and Properties shows the same time zone as the list.
- Memory usage request: the arrows continue from the typed value.
- Copy: the folder name field stays reachable with Tab after switching "Into new folder" off and on.
- Benchmark: restarting just as a run ends no longer freezes the window.
- Options > Editor: quoted arguments with spaces work.
- A window that was zoomed at quit is zoomed again at the next start.
- Finder's Services for extracting and testing are offered for disc images too (cue, ccd, gdi, mds,
  mdf, nrg, cdi, chd, cso, ciso, zso, isz, ecm, gcm).
- Dropping more than 16 items on the Dock icon works with names that end in a space or contain a
  line break.
- A Finder Quick Action that cannot read one of the selected items says so instead of leaving the
  item out.
- Command line: `@listfile` works as a plain argument for every command, and is an ordinary name
  after `--`.
- Back and Forward keep their order when pressed quickly or when a folder cannot be opened.
- When a folder or archive can no longer be read, the panel stays at its place with its columns and
  shows no items.
- The columns are right when going directly from one archive to another of the same type, and their
  widths, order and visibility are kept.
- In the icon views, a right click on a selected item makes it the item that Rename, Comment, View
  and Edit act on.
- Paste after Cut: what was not moved stays on the clipboard for another Paste, and something copied
  meanwhile is not lost.
- Opening the focused folder in the other panel works in the flat view of an archive.
- While an item is dragged out of an archive, other operations on that archive wait or are refused,
  and its window does not close.
- Fixed a possible hang when a window is closed right after leaving a changed nested archive.
- Version control: committing an unchanged file no longer fails with "different timestamps".
- Quick Look: folder sizes are no longer partial sums when an archive is damaged, cut off, one
  volume of a RAR or CAB set, or has more items than are listed.
- Disc images: a cue sheet with an unsupported track type no longer damages the tracks next to it; a
  damaged descriptor is reported; GameCube and dual-layer Wii CISO images have the right size;
  padded ZSO and CSO v2 images open without a data error; Test checks the checksums in CHD (v3/v4)
  and ECM files; CD-audio files of an XA disc no longer appear as files full of zeros.
- Copying or moving a folder with a named pipe, socket or device no longer hangs: the item is
  reported and stays where it is, and everything else is copied or moved.
- Write errors that a network volume reports only when a file is closed are no longer ignored when
  copying, splitting and combining.
- Renaming only the case of a name works on exFAT and FAT volumes, also for letters such as ü.
- "Repeat selected action for current operation" in the memory dialog now works across several
  archives.
- File names in old archives: a single unreadable byte no longer garbles the whole name; English
  regions such as the UK, Australia and Canada use code page 850.
- Checksum files: names with leading spaces or "*" and method names in any case are read correctly;
  "data and names" sums in flat view include the sub-folder; an incomplete checksum file ends with a
  warning.
- Archives whose name has no known extension can be changed (command line); one that contains
  another archive, such as a .deb, is refused.
- Command line: `x`, `e` and `t` honour item names, `-i` and `-x`; before, everything was extracted
  or tested.
- View > Refresh opens an archive again that could not be opened after an update, also when it is
  the archive around the one shown.
- Testing a checksum file that contains no checksums reports an error instead of success.
- Test on several checksum files verifies all of them; before, only the first was checked.
- Creating a checksum file for a folder that contains no files reports an error, and no empty
  checksum file is written any more.
- Adding a file to an open archive that holds its name twice ended the app. It is now an error that
  names the item.

## [2.1.2] — 2026-12-20

Zipwerk 2.1.2, based on 7-Zip 26.06.

### Added

- **Extract from an open archive into a sub-folder.** When the toolbar Extract or Copy (F5) takes
  items out of an open archive into a folder, the Copy dialog has the Extract dialog's *Into new
  folder* row: checked by default and named after the archive, so the items land in
  `<folder>/<archive name>/`. Uncheck it to extract into the folder as typed. The path history
  keeps the folder. Taken over from the original port, yrambler2001/7zip-macos 1.3.0.

### Fixed

- Extracting from an open archive with one panel proposed the archive's own path
  (`…/archive.zip/`) as the destination. It now proposes the archive's folder, as Windows does.
- A destination running through a file, such as `…/archive.zip/`, failed with "Cannot open output
  file : errno=20 : Not a directory". It is now refused with "Cannot create folder", and a
  destination naming the open archive itself (`…/archive.zip`) with "Cannot copy files onto
  itself" instead of overwriting the archive.
- The progress window's details no longer leave an empty strip on the right: the values of the
  right column end where the bar and Cancel end, at any window width, and Background is as wide as
  the bar.

## [2.1.1] — 2026-12-13

Zipwerk 2.1.1, based on 7-Zip 26.06.

### Fixed

- Finder's sidebar shows an external disk with the usual disk symbol again. Since 1.3.2 it had the
  Zipwerk icon there, because Finder marks every volume the Finder extension registers for its menu
  with the app's icon. Network shares and disk images in the sidebar get the disk symbol too. The
  Zipwerk menu still works on all of them.

## [2.1.0] — 2026-12-07

Zipwerk 2.1.0, based on 7-Zip 26.06.

### Added

- Options ▸ Settings has two checkboxes for the files macOS writes next to your own (`.DS_Store`,
  AppleDouble `._*`, Finder's `__MACOSX` folder):
  - *Leave out Mac files when compressing* applies to every way of compressing, not only to
    the Add to Archive dialog. That includes Add to "name.7z", the Finder menu, Quick Actions and
    Services. It is off by default. It also applies when you add files to an archive open in a
    window (drop, paste, Copy into it). Items you pick yourself are always added whole; only the Mac
    files inside them are left out, in every path mode, next to wildcards, and with `-r` for every
    item of a name you gave. Moving files into an archive removes the source folders it empties,
    including a `.DS_Store` that is all that is left in one; `._` files are never deleted, because
    on SMB, exFAT or FAT drives they hold the file's resource fork, tags and comments.
  - *Leave out Mac files when extracting* is on by default. A zip made with Finder then extracts
    without a `__MACOSX` folder. "Eliminate duplication of root folder" also works for such zips
    now, so `Foo.zip` no longer lands in `Foo/Foo/`. It also applies when you copy, extract or drag
    items out of an archive; items you pick, a folder inside `__MACOSX`, and archives named like
    `._notes.gz` are still extracted.
- Names in old archives are read as on Windows. A zip from a DOS or Windows zipper without the
  UTF-8 mark now shows "Bücher.txt" instead of "Bcher.txt", and Chinese, Japanese, Korean or
  Cyrillic names are no longer garbled. Zipwerk uses the code page that goes with the first
  preferred language; Options ▸ Settings ▸ "File names in old archives" picks another one, for an
  archive from another country. Names that are valid UTF-8 are not affected. A code page you give
  explicitly (`-mcp`, the zip `cp` property) is used for every name. The automatic choice follows
  script and region too: Serbian and Bosnian in Cyrillic 855, in Latin 852, Azerbaijani and Uzbek
  in Latin 857, other Cyrillic 866, Simplified Chinese in Taiwan 936.
- File ▸ Open Recent lists the last ten archives you opened, newest first, and opens one in a
  window of its own. They also appear in the Dock menu and under Apple menu ▸ Recent Items. Each
  archive is listed once; one that is missing stays hidden and comes back when its volume is
  mounted. Network, automount and user-space (FSKit) volumes are listed without being looked at,
  so the menu never waits for a server.

### Changed

- The Zipwerk entry in Finder's context menu shows the Zipwerk zipper as a one-colour symbol,
  like the symbols on Finder's own items, in light and dark mode. With *Icons in context menu*
  (Options ▸ Zipwerk) every command shows it, in place of the full-colour app icon.
- The status bar under each list is one sentence in its middle, as in Finder: "13 items ·
  104 GB available", "1 of 13 selected · 296 bytes", and inside an archive the number of files
  and folders with the unpacked and packed size. Its tooltip shows the full counts and sizes, as
  7-Zip's four status fields do, and the free space is read again whenever the folder's contents
  change, at most every two seconds. The sentence is translated into the 35 languages with Mac
  texts, with each language's plural forms; the others keep their own "object(s) selected" text
  with the same sizes and their "Free Space" text.
- The progress window is compact: what is being done, the file, the bar, "done / total · remaining
  time" and Pause / Cancel. Elapsed time, speed, files, sizes, ratio, errors and Background are
  under "Details", which stays open once opened.
- The Extract dialog is laid out like a Mac dialog: labels on the left, the destination with a
  folder icon and "Choose…", the password without a box, a round help button, and the confirming
  button named "Extract". The path history and every option stay.
- Add to Archive shows the basics (name, place, format, level, password, encrypt names, Mac
  resource forks) and keeps method, dictionary, word size, solid block, threads, memory, volumes,
  parameters, update and path mode, encryption method, SFX, shared and delete files and the
  Options button under "More Options", which stays open once opened. The confirming button is
  named "Create", or "Add" when the archive already exists.
- The other dialogs are laid out the Mac way too: Copy / Move, Rename, Create Folder / File,
  Split, Combine, Link, Password, the overwrite question, the memory warning, Delete Temporary
  Files, the lists and messages, Benchmark, Compression Options and every page of Settings. Labels
  sit left of their control, "Choose…" replaces "...", there are no group boxes, the "?" is at the
  bottom left, and the confirming button says what it does (Copy, Move, Split, Replace). The
  overwrite question asks "An item named … already exists" with Replace, Skip and Keep Both, and the
  tri-state time options of Compression Options are pop-ups ("Default (Yes)", Yes, No). Every
  setting stays where it can be reached.
- The Benchmark window shows its log under the results, as on Windows.
- Keep Both in the overwrite question has a tooltip saying it applies to every later conflict
  of the same operation.
- A disc image's only data track is named after the image: opening `Game.cue` lists `Game.iso`
  (and a Video CD's folder `Game/`) instead of `Track01.iso`. Audio tracks stay `TrackNN.wav`;
  a disc with several data tracks keeps the `TrackNN` names.

### Fixed

- The texts the 7-Zip language files do not have now follow the chosen language in 35 languages:
  34 that macOS itself offers (German, French, Spanish, Japanese, Chinese …) and Kazakh.
  Before, they were English. That covers:
  - the standard items of the app, File, Edit, Go and Window menus (Hide, Quit, Services, New
    Window, Back, Undo, Minimize …) and the Back and Forward buttons, in Apple's own wording;
  - Open With, Show in Finder and Quick Look in the context menu;
  - Theme, Reset All Settings and Quick Look in Options ▸ Settings, and the Quick Look preview's
    notes;
  - the messages of the Finder menu and of Compress and email.

  The new texts of this release are translated too: the Mac labels of Extract and Add to Archive
  (Destination, Save As, Where, Level, Create …), the overwrite question (Replace, Skip, Keep
  Both) and the new settings.

  With macOS itself in one of these languages, so are the Services and Quick Action names in
  Finder, the archive kinds Finder shows, the permission prompts and macOS's own texts (Open and
  Save panels). Those follow the system language, not Options ▸ Language. The other 7-Zip
  languages keep their translation of the Windows names; a language is added as
  `LangMac/<code>.txt` next to the official files.
- Add to Archive ▸ Options no longer has an empty upper third for 7z. The rows move up and the
  sheet is shorter.
- A running extraction, compression or other operation blocks only the window it was started in.
  Other windows stay usable, as with a second 7-Zip window on Windows. The window of the operation
  does not close, and Quit waits until the operation has ended.
- An app extracted from a zip starts again. Links inside its frameworks that point through other
  links (`Headers -> Versions/Current/Headers`) were refused as "dangerous" and left as plain
  files. That broke the signature, and macOS reported the app as damaged. A link is now accepted
  when it stays inside the destination folder.
- Zipwerk no longer crashes on quitting after an extraction started from the command line or
  from Finder.
- While an operation runs in one window, a dialog opened in another window no longer freezes the
  progress window, and a click on another tab of the busy window switches tabs.
- A window stays busy until its operation has fully finished: it no longer accepts dropped files
  meanwhile, and another panel or tab showing that opened archive (or an archive inside it) refuses
  a second operation on it (Copy, Move, Delete, Rename, Create, Comment, Extract) until the first is
  done. Overlapping operations can no longer hang the app.
- Quit during an operation waits for it and then quits. Starting another operation yourself
  meanwhile cancels the quit. A logout or shutdown is refused while an operation runs, without
  quitting later on its own. Quitting also waits while a question about an edited item is open,
  and brings that question to the front.
- An item opened from an archive and edited is no longer lost when its changes cannot go back
  into the archive. While another operation uses the archive, the "update it in the archive?"
  question waits until it is free. If the archive is read-only, the update fails or is cancelled,
  or the app quits, the edited file is moved to ~/Library/Application Support/Zipwerk/Recovered
  Edits (with the next free number, never replacing a file there) and the message names that path.
  A save made while the update runs is offered afterwards. Only one question or message at a time
  is shown per edited item, and a read-only archive says once that it cannot take an edit. Files
  opened for Diff are never offered for update.
- Extracting archives with links is safer: a link whose target does not exist yet is checked
  through the links it would follow, and when extraction ends every link it set is checked once
  more, so a link set early cannot lead out of the destination through a link set later. Such a
  link is removed and reported.
- Dialogs fit on the screen, and Tab moves through their controls in reading order.
- Many quick operations while Zipwerk is in the background (Finder Services, Quick Actions,
  progress windows while you work in another app) no longer make it stall. Its windows open and
  close without animation while another app is active, and animate as before when it is in front.

## [2.0.1] — 2026-11-29

Zipwerk 2.0.1, based on 7-Zip 26.06.

### Added

- `.mdf` (the Alcohol 120% data file) is one of the file types Zipwerk can open by default and
  preview in Quick Look: a raw image opens as one data track, a 2048-byte one as ISO. Open the
  `.mds` for the full track list.

### Changed

- Options > System lists the file types alphabetically.

### Fixed

- A text file from an archive in a non-UTF-8 encoding (GBK, Shift-JIS, Windows-1252, ...) showed
  as garbled characters in Quick Look and TextEdit. Zipwerk now records the detected encoding on
  the temporary copy (`com.apple.TextEncoding`).

## [2.0.0] — 2026-11-29

Zipwerk 2.0.0, based on 7-Zip 26.06: 7-Zip for macOS is now **Zipwerk**, a native archive manager
for macOS, powered by 7-Zip.

### Changed

- The app is called **Zipwerk** (`Zipwerk.app`, bundle identifier `io.github.eggi36.zipwerk`).
  Menus, window and dialog titles, the Finder menu, the Quick Actions ("Extract with Zipwerk",
  "Compress with Zipwerk") and the Services say Zipwerk; where a text means the engine it still
  says 7-Zip. About shows "Zipwerk 2.0.0" and "Based on 7-Zip 26.06 by Igor Pavlov".
- The command URL scheme is `zipwerk://` (was `sevenzip://`).
- The disk image is `Zipwerk-2.0.0.dmg`; the project lives at
  [github.com/eggi36/zipwerk](https://github.com/eggi36/zipwerk).

### Moving from 7-Zip for macOS 1.x

macOS treats Zipwerk as a new app. On its first launch Zipwerk:

- takes over your settings from 7-Zip for macOS (the old ones are left untouched);
- switches on its own Finder menu, Quick Actions and Quick Look preview, unless you had switched
  them off in 7-Zip for macOS, and switches the old app's extensions off, so Finder shows one menu;
- opens the archive types that 7-Zip for macOS opened by default;
- offers to move the old app to the Trash.

### Fixed

- The Finder menu also appears on network shares that macOS mounts on its own (automounted shares
  under `/net` or `/Network/Servers`, which Finder hides), and on a share connected after Finder
  started, which a mount event from the system now picks up as well as the workspace notice.

## [1.3.2] — 2026-11-19

7-Zip 26.06 for macOS 1.3.2: the Finder menu on network volumes.

### Fixed

- The 7-Zip items in the Finder context menu and toolbar menu now also appear for files on network
  volumes (SMB, AFP, NFS). Finder only asks the extension about a network volume when the volume
  itself is registered, so every mounted volume is now registered, and the list follows volumes
  being mounted, unmounted and renamed.

## [1.3.1] — 2026-11-14

7-Zip 26.06 for macOS 1.3.1: fixes from a full review of the port.

### Changed

- View (F3) and Edit (F4) with an external viewer or editor set in Options ▸ Editor start that
  program directly, never through a shell: nothing in the setting is run as a command.
- The release workflow no longer updates a Homebrew tap.

### Fixed

- Disc images:
  - a CUE, GDI or CCD sheet can only name track files in its own folder; an absolute path, a
    drive letter or `..` is reduced to the file name;
  - an Xbox (XDVDFS) image whose directory tables point back at each other is refused instead of
    being walked without end, and its tables are capped in size;
  - an ISZ image with an impossible stored size is refused;
  - a CHD file whose metadata entry is skipped no longer stops the walk of the remaining entries;
  - opening a large GCM or Xbox image reports progress and can be cancelled.
- Link: a relative target is resolved against the link's folder, and an existing file or folder
  is only replaced when it is a link, an empty file or an empty folder; otherwise the error says
  it exists.
- Overwrite: *Auto Rename* leaves the new name to the engine's own rule ("name (2).ext") again
  instead of passing on a name the dialog worked out itself.
- Add to Archive and Extract: a path starting with `~` means the home folder.
- Extract: a path chosen from the history and then edited is used as edited, and the entry it
  came from stays in the history.
- Add to Archive: a memory-usage limit given in percent of the RAM no longer overflows.
- Quick Look of a file inside an archive: the temporary copies are removed when the panel closes
  or changes folder, and a file opened from an archive is written under a valid file name.

## [1.3.0] — 2026-11-14

7-Zip 26.06 for macOS 1.3.0: the engine updated to
[7-Zip 26.06](https://github.com/ip7z/7zip/releases/tag/26.06) (2026-11-06), which includes 26.05
(2026-10-21).

### Added

- **A Mac look replaces the Windows look.** The same window, panels, menus, keys and commands,
  drawn with macOS's own chrome: the toolbar in the title bar with SF Symbols and Back /
  Forward / Up next to the title, the folder's
  name as the window title with a proxy icon, a Finder-style list (system font,
  24 pt striped rows, the system selection and column header, overlay scroll bars, the system's
  file icons), a rounded address field and a quiet status bar. The theme follows the system's
  Light / Dark until one is chosen (Options ▸ Settings ▸ Theme); this applies to everyone who kept the
  Light default of 1.1.2–1.2.x, while an explicit choice of Light is kept. The pixel-exact copy of the Windows window ("Classic") and
  its switch in Options ▸ macOS are gone.
  - The dialogs look like Mac dialogs: the system font at its regular size, AppKit's own pop-up
    menus, combo boxes and text fields, groups as titled rounded boxes, a macOS progress bar,
    Cancel left of OK and Help as the round "?" button at the left. Every control stays where
    the Windows layout puts it, so nothing moves out of reach.
  - Dialogs about a window's content open as sheets of that window, as the HIG asks: Add to
    Archive, Extract, Copy, Move, Rename, Create Folder, Split, Link, the password and overwrite
    questions and every message box -- while a progress window, the benchmark or a 7zG command
    owns them, or another dialog is open, they stay windows of their own, in front. Each still answers the code that asked, so nothing
    else changes. The one-field dialog (Rename, Create Folder, Comment, Select) shows its caption
    as a bold heading, since a sheet has no title bar.
  - The menus use the Mac's names and shortcuts: *Settings…* (Cmd+,) and *About* in the 7-Zip
    menu; *New Window* Cmd+N, *New Folder* Shift+Cmd+N, *New File*
    Option+Cmd+N, *Open* Cmd+O, *Move to Trash* with *Delete Immediately…* under Option, *Get
    Info* Cmd+I, *Close Window*; Cut, Copy and Paste first in Edit; a *Sort By* submenu with
    Finder's Control+Option+Cmd+1-5, *Show Toolbar* and *Customize Toolbar…* in View; Finder's
    **Go** menu with Back, Forward, *Enclosing Folder*, Open Root Folder and Folders History;
    *7-Zip Help* with Cmd+?. Comment moves to Option+Cmd+K so Cmd+Z is left for Undo. 7-Zip's
    Windows keys (F1, F7, Alt+Enter, Cmd+F3 ...) keep working. The new names exist in English and
    German; other languages keep their translation of the Windows name.
  - *Edit ▸ Undo Move to Trash* (Cmd+Z) puts trashed files and folders back where they were, and
    *Redo* (Shift+Cmd+Z) trashes them again, as in the Finder.
  - Windows can be tabs: *File ▸ New Tab* (Cmd+T), the tab bar's **+** and the Window menu's tab
    commands (*Merge All Windows*, *Move Tab to New Window* ...); a new tab starts from the saved
    settings like a new window. System Settings' "Prefer tabs" is followed.
  - A Finder path bar under each panel's list (*View ▸ Show / Hide Path Bar*, Option+Cmd+P): the
    folder's chain from its volume down with icons, archive folders included; a click opens that
    folder with the one you came from selected. The editable address field stays above.
  - Form labels are right-aligned against the control they name ("Archive format:", "Update
    mode:" ...), in every dialog and settings pane; labels above their field and label/value
    pairs keep their place.
  - Options is a Mac Settings window: a toolbar of panes with symbols, the pane's name as the
    window title, the window fitting each pane's height, and every change taking effect at once
    -- no OK, Cancel or Apply (a text field commits when you leave it; an invalid value keeps the
    window on its pane with the message). Help is the "?" at the bottom right.
  - Messages and questions are Mac alerts laid out like NSAlert: no title bar, the app icon at the
    top (a caution sign badged with it for errors and warnings), the first line as the bold
    message and the rest as the informative text, equal-width buttons -- side by side with the
    default rightmost, or stacked with the default on top when there are three -- centred over
    their window. The answers, keys and Esc behaviour are unchanged.
  - View ▸ Large Icons shows Finder's 64 pt icons with names on up to two lines and Finder's
    selection; Small Icons and List get the Mac row height. The address bar's history list opens
    as a macOS menu. About 7-Zip shows the app icon with the version and credits centred.
  - Space opens Quick Look for the selected files and folders, as in Finder, and an open
    preview follows the selection -- the arrow keys move through the list while it is open -- (F3 still calculates a folder's size).
  - The Quick Look preview of an archive in Finder matches: its list has the system font, striped rows, the native header and selection and the system's file
    icons.
- **Disc images, as the Iso7z plugin adds them to 7-Zip on Windows**: CUE/BIN, CCD/IMG
  (CloneCD), MDS/MDF (Alcohol 120%), NRG (Nero), CDI (DiscJuggler), GDI (Dreamcast), CHD v3 / v4
  (MAME), CSO / ZSO and CISO (compressed ISO, PSP and Wii), ISZ (UltraISO), ECM and zisofs. A disc
  opens as its tracks -- a data track as *TrackNN.iso*, which opens in turn as ISO 9660 / UDF, an
  audio track as *TrackNN.wav* -- and a compressed image straight into the files it holds. A
  multi-session disc also shows *SessionN.iso*, the disc up to the end of each session, so every
  session's file system opens as it was burnt. A CD-ROM XA disc (Video CD, PlayStation) also
  shows a *TrackNN* folder with its files decoded; a Form 2 file (a Video CD's .DAT, a .STR
  movie) comes out as Windows shows it, a RIFF CDXA file of its raw sectors that players open. The
  sector data is read in place (the 2048 bytes of a raw Mode 1 / Mode 2 Form 1 sector; ECM
  rebuilds each sector's EDC / ECC), nothing is unpacked to disk first. An ISZ split into .i01,
  .i02 ... segments opens from its first file. The descriptor extensions can be associated with
  7-Zip in Settings > System. Quick Look previews the one-file images (NRG, CDI, CHD, CSO, CISO,
  ZSO, ISZ, ECM); CUE, CCD, MDS and GDI keep their data in files next to them, which the
  sandboxed preview cannot read. Not supported: encrypted MDS 2.x and ISZ, CHD v5 and diff CHDs.
- **New app and document icons in the macOS style.** Archives in Finder show macOS's own
  archive icon -- the grey sheet with the zipper -- with their type written under the zipper the
  way macOS labels a ZIP file (7Z, RAR, TAR, ISO, ...). The app icon is a light tile in the style
  of Apple's utilities with the same grey zipper, its pull in 7-Zip blue, and no lettering (as the
  HIG asks of app icons). `Mac/scripts/make-mac-icons.sh` regenerates them from the Mac it runs on.
  - A click anywhere on a row selects it, as in Finder.
  - A fresh install shows the toolbar's symbols without labels, as Mac apps do (the toolbar's
    right-click menu adds them).
  - The toolbar is customizable (right-click ▸ *Customize Toolbar…*), with Up, Refresh, Create
    Folder, Rename, Split, Combine, Flat View, 2 Panels, Folders History and Benchmark to add; the
    arrangement is saved. Up One Level can go next to Back / Forward. A Finder-style view switcher (Large Icons, Small Icons, List,
    Details) can be added too; it shows and sets the focused panel's view. The View ▸ Toolbars submenu is
    gone: Customize Toolbar… adds and removes buttons, Large Buttons has no Mac counterpart, and
    the toolbar's right-click menu (Icon and Text / Icon Only) replaces Show Buttons Text.

### Changed

- **The app icon has a Dark-mode look** (and the tinted and clear looks of macOS 26): the same
  zipper on a dark tile when the system is dark. macOS 14 and 15 show the light icon as before.
- **The update check is removed**, until further notice: no Check for Updates… menu item, no
  "Check for updates at startup" option, and the app makes no network request at all.
- Options has no macOS tab any more: the theme, "Quick Look preview for archives" and Reset All
  Settings… are on the Settings page, under its Windows controls; "Show grid lines" is there once.
- The About box shows the build: its number, when it was built and from which commit
  ("Build 402 (2026-11-13 21:50:07 1faab4b0c2)", "+" for uncommitted changes), so every compile
  can be told apart.
- Opening a file in the file manager (double-click, Enter) opens it inside whenever 7-Zip can read
  it -- an .epub, .docx or .jar too, which 7-Zip on Windows hands to their applications -- and only
  otherwise with the system's default application. Open Outside (Shift-Enter) still starts any file.
- View ▸ Show Buttons Text is gone; the toolbar's right-click menu switches the labels.
- **Quick Look inside archives**: Space on files inside an archive previews them, as Finder does;
  they are extracted to a temporary folder, which is removed when you leave the archive or quit.
- An open Quick Look panel follows the selection in every view: in Large Icons, Small Icons and
  List it kept showing the first file, and after switching the view, the panel or the window
  (Mission Control, Cmd-Tab) it could stay on the previous one.
- **A raw .bin opens without its .cue**: its data track as Track01.iso (the cue sheet stays the way
  to see the separate tracks).
- **GameCube disc images** (.gcm, and GameCube .iso files) open: the files of the disc under
  files/, its system data (boot.bin, bi2.bin, apploader.img, main.dol, fst.bin) under sys/, as
  Dolphin extracts a disc. Wii discs are encrypted and are not opened.
- **Xbox and Xbox 360 disc images** open: an XISO (.iso / .xiso, the game partition alone) and a
  whole disc image (Redump), whose game partition follows a DVD-video partition -- 7-Zip opens
  the game's file system (XDVDFS), not the video partition.
- The address field has no Up button of its own any more: Up One Level is in the toolbar next to
  Back / Forward (Backspace and Go ▸ Enclosing Folder still work).
- The sorted column's header shows the sort direction, as in Finder (7-Zip on Windows shows none).
- The leftovers of the Windows look are gone: the old 7-Zip logo, the Windows toolbar bitmaps, the
  `.ico` document icons and the scripts that converted them. The address bar's history list now
  shows the system icon for an archive and highlights in the accent colour, and the selection
  rectangle dragged over the file list is drawn as in Finder.
- Updated the engine to 7-Zip 26.06. Upstream's summary: improved support for split files created
  by the Linux `split` utility (`file.aa`, `file.ab`, …), improved unpacking of Z archives and
  Mach-O files, and "some bugs and vulnerabilities were fixed" — among others the CAB, MSLZ, MUB,
  Split, PE, UDF and Z handlers and the Quantum, Shrink and Z decoders were reworked or hardened
  against malformed archives. No extension, menu item or dialog control was added or removed.
- **Combine files** recognises the parts the Linux/macOS `split` tool makes (`file.aa`,
  `file.ab`, …, including the longer names GNU split uses after `yz`, and `split -d`'s
  `file.00`, `file.01`, …), as 7-Zip File Manager 26.06 does. The dialog now names the file it
  will create above the list of parts. A first part named `….000` is accepted too; a name ending in
  digits without a dot before them (`data001`) is no longer taken for a split file, and only one
  trailing dot is removed from the proposed name.
- **Split file** refuses more than 536 870 911 parts, as 7-Zip 26.06 does.
- The bundled assets come from the official 7-Zip 26.06 Windows release (`7z2606-x64.exe`): new
  `7z.sfx` and `7zCon.sfx` self-extracting modules and the 26.06 help pages.

### Changed in upstream sources

- Upstream moved `GetNumberOfVolumes` from `SplitUtils.cpp` into `PanelSplitFile.cpp`; the
  `SplitUtils.cpp` patch now only guards the Win32 combo-box code. All other guarded macOS patches
  carry over unchanged ([Mac/docs/upstream-patches.md](Mac/docs/upstream-patches.md)).

## [1.2.1] — 2026-10-08

7-Zip 26.04 for macOS 1.2.1: Quick Look preview fix.

### Fixed

- **Quick Look preview:** the summary at the top showed as an empty grey block in Finder's Quick
  Look window (the list below was fine). A one-point divider line drew its colour over the area
  macOS asked it to repaint, which in Quick Look was the whole summary.
- After replacing 7-Zip in place and launching it right away, its Finder menu, Quick Actions and
  Quick Look preview could stay unregistered until the next launch; 7-Zip now checks again a few
  seconds after launch.

### Changed

- **Quick Look preview:** the file name, icon and *Open in 7-Zip* button are gone — Quick Look's
  own title bar already shows the name and *Open with 7-Zip*. The summary is one line on the
  list's background ("7z · LZMA2:12 · Solid · Files: 2 · 209 829 → 172 759 bytes (82%)"), with
  any note (encrypted, too many items, part of a multi-volume set) on the line below.

## [1.2.0] — 2026-10-08

7-Zip 26.04 for macOS 1.2.0: Quick Look preview for archives.

### Added

- **Quick Look preview for archives.** Selecting an archive in Finder (the preview pane, or the
  space bar) shows its type, method, file and folder counts, sizes and compression ratio, and its
  contents as a tree with 7-Zip's Name, Size, Packed Size and Modified columns, icons and font,
  folders first. **Open in 7-Zip** opens it in the app. Every archive type 7-Zip registers is
  covered, compressed tarballs (`.tar.gz`, `.tar.bz2`, `.tar.xz`, `.tar.zst`, …) included.
  The preview never asks for a password (an archive with encrypted file names says so), stops
  after about 2 seconds or 10 000 entries ("…and N more — open in 7-Zip"), and never writes
  anything. Options ▸ macOS ▸ **Quick Look preview for archives** turns it off and on; it is on
  by default and Reset All Settings turns it back on. The document icons Finder shows are
  unchanged.

### Fixed

- After an update that replaces 7-Zip in place (`brew upgrade`, dragging a new copy over the old
  one), the Finder menu, the two Quick Actions and the Quick Look preview could disappear until
  they were switched on again. 7-Zip now registers its missing extensions at launch. It never
  switches one on that you turned off.

## [1.1.3] — 2026-10-07

7-Zip 26.04 for macOS 1.1.3: security hardening of the Finder integration.

### Security

- Commands that the Finder extension and the Quick Actions hand to 7-Zip are now authenticated:
  each carries a secret that only 7-Zip and its own extensions can read, created on first launch
  and renewed by Options ▸ macOS ▸ Reset All Settings. Other applications and web pages can no
  longer start 7-Zip commands through the `sevenzip:` / `x-7zip:` link schemes.
- 7-Zip also checks every such command against the commands its Finder menu actually offers:
  extract into the archive's own folder, test, add next to the selected items, compress and email,
  checksums and open. Anything else, including targets inside `~/Library` (other than iCloud Drive
  and cloud storage folders) or system folders and symbolic links that lead there, is refused with
  a message. The Services menu items apply the same target checks. The full command line
  (`7-Zip.app/Contents/MacOS/7-Zip a …`) is unchanged.
- The update check's **Download** button opens only this project's release pages on GitHub.

### Changed

- **Propagate Zone.Id** (Options ▸ 7-Zip) is **Yes** by default, on a fresh install and after
  Reset All Settings: files extracted from a downloaded (quarantined) archive keep the quarantine
  flag, as with Archive Utility. A value you chose is kept; *No* is now stored when you pick it.
- If you choose a Finder or Quick Action command before 7-Zip has ever been opened, 7-Zip opens,
  finishes setting up and asks you to choose the command again.

## [1.1.2] — 2026-10-07

7-Zip 26.04 for macOS 1.1.2.

### Fixed

- Clicking a column header did not sort when **Show ".." item** (Options ▸ Settings) was on. The
  click was saved as the new sort, but the list kept its order, in every folder and inside every
  archive: the ".." row was counted as an item of the folder, so the sort looked stale and was
  dropped. Sorting from the header, View ▸ Arrange By and Ctrl+F3…F7 work with ".." shown.
- A column layout saved by another version, or damaged, is cleaned up when it is read: unknown,
  duplicate or missing columns, a sort on a column the folder does not have, out-of-range widths
  and values of the wrong type no longer lose the layout or affect sorting.

### Added

- **Options ▸ macOS ▸ Reset All Settings…** asks for confirmation, then puts every 7-Zip setting
  back to its default — options, window and panel layout, column layouts and sorts, histories,
  favorites — and restarts the app. Your files, archives and the Finder extension's on/off state
  are not touched.

### Changed

- The theme is **Light** by default, on a fresh install and after Reset All Settings. A theme you
  chose (Light or Dark) is kept. Before 1.1.2 *System* was the default and was not stored, so
  *System* chosen explicitly cannot be told apart from never chosen: pick *System* again in
  Options ▸ macOS if you want it; it is stored from now on.
- The Homebrew cask removes the quarantine flag after installing or upgrading, so a Homebrew
  install opens without *Open Anyway*. The disk image still needs it.

## [1.1.1] — 2026-10-07

7-Zip 26.04 for macOS 1.1.1: fixes for problems reported against 1.0.0.

### Fixed

- Opening an application bundle or another package as a folder (for example a Chrome web-app
  shim in `~/Applications/Chrome Apps.localized/`) showed "E_FAIL Unspecified error". Enter on any
  folder now opens it, as 7-Zip File Manager does; Open Outside (Shift+Return) still launches an
  app. A directory tried as an archive is reported as "not an archive" instead of failing.
- File names with an emoji or any other character outside the Basic Multilingual Plane showed
  as empty rows, both in folders and inside archives.
- A name with a control character, such as the Finder's `Icon\r` file, was drawn higher than
  the other rows. Every row now draws its text on the same baseline whatever characters the name
  holds (emoji, Arabic, Thai, Tibetan, combining marks), and the name column draws nothing for a
  control character, as the Windows list does. Other columns show line breaks as spaces.
- The status bar's first text no longer runs into the window's rounded bottom-left corner: it
  moves in by the corner's reach (8 pt on macOS 26, 4 pt on earlier versions), so it clears the
  frame as 7-Zip File Manager's does. The other parts keep the Windows inset of 2 px.
- View > Arrange By checks Name when the list is sorted by a column that has no item of its own
  (Created, Packed Size, ...), as 7-Zip File Manager does; it used to check nothing.

## [1.1.0] — 2026-10-07

7-Zip 26.04 for macOS 1.1.0: the engine updated to
[7-Zip 26.04](https://github.com/ip7z/7zip/releases/tag/26.04) (2026-10-05).

### Changed

- Updated the engine to 7-Zip 26.04. Upstream's summary is "some bugs and vulnerabilities were
  fixed": the NTFS, VHD and WIM handlers were largely rewritten, and the ISO, NSIS, Zip, APM, Cab,
  DMG, Ext and other readers were hardened against malformed archives. Auxiliary items that a
  handler marks as such are now left out of extraction and of checksum calculation. No format,
  extension, command-line switch, menu item or dialog control was added or removed.
- The bundled assets come from the official 7-Zip 26.04 Windows release (`7z2604-x64.exe`): new
  `7z.sfx` and `7zCon.sfx` self-extracting modules, an updated Slovak translation, and the 26.04
  help pages.

### Fixed

- **CRC SHA** on items inside an archive now counts the folders and includes their names in
  "checksum for data and names", as 7-Zip File Manager 26.04 does, so the sum equals the one for the
  same tree on disk (earlier versions skipped folders). Extracting with checksums
  (`-scrc`) gets the matching fix from the 26.04 engine.

### Changed in upstream sources

- The guarded macOS patches carry over to 26.04 unchanged and are all still needed
  ([Mac/docs/upstream-patches.md](Mac/docs/upstream-patches.md)).

## [1.0.0] — 2026-10-07

First public release: a native macOS port of the 7-Zip File Manager on the 7-Zip 26.03 engine.

### Added

- The 7-Zip File Manager in AppKit: two panels, large icons / small icons / list / details views,
  sortable columns, flat view, folder history, favorites, Back / Forward, and the 7zFM keyboard map.
- Archives browsed and edited like folders, including nested archives with write-back, for every
  format the engine supports.
- Extract, Add to archive (all compression options, AES-256 encryption, multi-volume archives,
  Windows self-extracting archives), Test, checksums with every hash method, Benchmark, Split,
  Combine, Link, Properties and comments.
- Options with the seven Windows pages plus a macOS page (theme: System / Light / Dark, grid lines).
- The 93 official 7-Zip translations, switchable live; the 7-Zip help pages, bundled.
- Finder integration: a Finder Sync extension with the 7-Zip submenu, two Quick Actions, five
  Services, document icons for 40 archive types, the `sevenzip://` URL scheme and the 7zG
  command-line grammar.
- Quarantine propagation on extraction (the macOS counterpart of Zone.Identifier), Dock-tile
  progress, drag and drop with Finder and between panels.
- A universal app (Apple Silicon and Intel): the arm64 slice keeps upstream's ARM64 assembler
  LZMA decoder, the x86_64 slice uses 7-Zip's C code paths, as upstream's clang builds do.
- Distribution as an ad-hoc signed disk image, `7-Zip-26.03-macOS-1.0.0.dmg`, and a Homebrew cask
  (`brew install --cask yrambler2001/tap/7zip-macos`).
- An update check against GitHub Releases: at File Manager startup at most once a day (off in
  Options ▸ macOS ▸ Check for updates at startup) and from Help ▸ Check for Updates…, with
  Download / Later / Skip This Version. Nothing is downloaded or installed automatically.
- Versioning: one source of truth, `Mac/VERSION`; the build number is the commit count;
  `Mac/scripts/bump-version.sh` raises the version and opens a changelog section.
- GitHub Actions: CI on every push and pull request (hygiene checks, universal build and disk image,
  unit tests on Apple silicon and under Rosetta), and a release workflow that turns
  a `v<version>` tag into a tested GitHub Release with the disk image and its SHA-256, ready to sign
  and notarize once a Developer ID exists, and updates the Homebrew cask
  ([docs/releasing.md](docs/releasing.md)).

### Changed in upstream sources

- A small set of guarded patches to the engine sources so the file-manager layer builds and
  behaves correctly on macOS; Windows behaviour is unchanged. See
  [Mac/docs/upstream-patches.md](Mac/docs/upstream-patches.md).

[2.3.0]: https://github.com/eggi36/zipwerk/releases/tag/v2.3.0
[2.2.1]: https://github.com/eggi36/zipwerk/releases/tag/v2.2.1
[2.2.0]: https://github.com/eggi36/zipwerk/releases/tag/v2.2.0
[2.1.2]: https://github.com/eggi36/zipwerk/releases/tag/v2.1.2
[2.1.1]: https://github.com/eggi36/zipwerk/releases/tag/v2.1.1
[2.1.0]: https://github.com/eggi36/zipwerk/releases/tag/v2.1.0
[2.0.1]: https://github.com/eggi36/zipwerk/releases/tag/v2.0.1
[2.0.0]: https://github.com/eggi36/zipwerk/releases/tag/v2.0.0
[1.3.2]: https://github.com/eggi36/zipwerk/releases/tag/v1.3.2
[1.3.1]: https://github.com/eggi36/zipwerk/releases/tag/v1.3.1
[1.3.0]: https://github.com/eggi36/zipwerk/releases/tag/v1.3.0
[1.2.1]: https://github.com/yrambler2001/7zip-macos/releases/tag/v1.2.1
[1.2.0]: https://github.com/yrambler2001/7zip-macos/releases/tag/v1.2.0
[1.1.3]: https://github.com/yrambler2001/7zip-macos/releases/tag/v1.1.3
[1.1.2]: https://github.com/yrambler2001/7zip-macos/releases/tag/v1.1.2
[1.1.1]: https://github.com/yrambler2001/7zip-macos/releases/tag/v1.1.1
[1.1.0]: https://github.com/yrambler2001/7zip-macos/releases/tag/v1.1.0
[1.0.0]: https://github.com/yrambler2001/7zip-macos/releases/tag/v1.0.0
