// ToolCommandLineTests.swift -- the command line of a configured viewer, editor or diff tool.

import XCTest

final class ToolCommandLineTests: XCTestCase {

    private func assertSplit(_ command: String, _ program: String, _ arguments: [String],
                             file: StaticString = #filePath, line: UInt = #line) {
        let result = ToolCommandLine.split(command)
        XCTAssertEqual(result.program, program, file: file, line: line)
        XCTAssertEqual(result.arguments, arguments, file: file, line: line)
    }

    func testQuotedArgumentsStayWhole() {
        assertSplit("\"/no/such/tool\" --title \"My Diff\"", "/no/such/tool", ["--title", "My Diff"])
        assertSplit("/no/such/tool --title=\"My Diff\" -w", "/no/such/tool", ["--title=My Diff", "-w"])
        assertSplit("/no/such/tool \"\" x", "/no/such/tool", ["", "x"])
        assertSplit("/no/such/tool \"left open", "/no/such/tool", ["left open"])
    }

    func testProgramWithAndWithoutQuotes() {
        assertSplit("  \"/no such/tool\"  -a   -b ", "/no such/tool", ["-a", "-b"])
        assertSplit("/no/such/tool -a", "/no/such/tool", ["-a"])
        assertSplit("BBEdit", "BBEdit", [])
        assertSplit("", "", [])
    }

    /// An existing path with spaces needs no quotes.
    func testAnExistingPathIsTheProgram() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sz tool \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        assertSplit(folder.path, folder.path, [])
    }
}
