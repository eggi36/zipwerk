// ToolCommandLine.swift -- the command line of a configured viewer, editor or diff tool
// (Options > Editor), split into the program and its arguments: SplitCmdLineSmart
// (PanelItemOpen.cpp:675), then the rest at the spaces outside double quotes. A backslash is an
// ordinary character: `\"` does not escape the quote.
// Foundation only: also compiled into the unit tests.

import Foundation

enum ToolCommandLine {

    /// The program and its leading arguments. A path with spaces needs quotes, unless the whole
    /// command is the path of an existing file ("/Applications/My App.app").
    static func split(_ command: String) -> (program: String, arguments: [String]) {
        let trimmed = command.trimmingCharacters(in: .whitespaces)
        if FileManager.default.fileExists(atPath: trimmed) { return (trimmed, []) }
        var words = words(trimmed)
        guard !words.isEmpty else { return (trimmed, []) }
        let program = words.removeFirst()
        return (program, words)
    }

    /// The words of `text`: separated by spaces, except between double quotes, which are dropped
    /// (`--title="My Diff"` is one word, `""` an empty one). A quote left open reaches to the end.
    static func words(_ text: String) -> [String] {
        var words: [String] = []
        var word: String?
        var isQuoted = false
        for character in text {
            if character == "\"" {
                isQuoted.toggle()
                word = word ?? ""
            } else if character == " " && !isQuoted {
                if let done = word { words.append(done) }
                word = nil
            } else {
                word = (word ?? "") + String(character)
            }
        }
        if let word { words.append(word) }
        return words
    }
}
