// HashResultsDialog.swift -- the checksum results window.
//
// 7zG has no dialog resource of its own here: ShowHashResults (GUI/HashGUI.cpp:310-335)
// fills the generic CListViewDialog (IDD_LISTVIEW 99, 01b-fm-dialogs-settings.md 4.11) with
// Title = IDS_CHECKSUM_INFORMATION 7501 "Checksum information", two columns, rows that Del
// removes and Ctrl+C copies as "<name>: <value>", and SelectFirst = false.

import AppKit
import SevenZipKit

/// ShowHashResults (GUI/HashGUI.cpp:310-335): the generic CListViewDialog (IDD_LISTVIEW 99) with
/// two columns, OK and Cancel, Del removing rows and Ctrl+C copying "<name>: <value>" -- the
/// port's ListViewDialog, laid out like every IDD_LISTVIEW (dlgfeel: no extra Copy button).
enum HashResultsDialog {

    /// Shows the results modally over `parent`. `title` defaults to
    /// IDS_CHECKSUM_INFORMATION 7501 "Checksum information".
    static func show(results: SZHashResults,
                     title: String = Lang.text(7501, "Checksum information"),
                     parent: NSWindow? = nil) {
        var options = ListViewDialogOptions()
        options.title = title
        options.strings = results.rows.map { $0.name }
        options.values = results.rows.map { $0.value }
        options.numColumns = 2
        options.selectFirst = false                            // SelectFirst = false
        options.deleteIsAllowed = true                         // DeleteIsAllowed = true
        _ = ListViewDialog.run(options, parent: parent)
    }
}
