//
//  VisionBasicFormatTests.swift
//  C64IDE
//

import XCTest
@testable import C64IDE

final class VisionBasicFormatTests: XCTestCase {

    private let header: [UInt8] = [0x01, 0x08, 0, 0, 0, 0, 0, 0, 0, 0]

    /// A whole file holding the given records.
    private func file(_ records: [(Int, [UInt8])]) -> Data {
        var bytes = header
        for (number, content) in records {
            bytes += [UInt8(number & 0xFF), UInt8(number >> 8), UInt8(content.count)]
            bytes += content
            bytes.append(0)
        }
        return Data(bytes + [0, 0, 0])
    }

    /// The tokenized content of one line.
    private func tokens(_ line: String) throws -> [UInt8] {
        let bytes = [UInt8](try VisionBasicFormat.encode("10 " + line))
        return Array(bytes[13..<(bytes.count - 4)])
    }

    private func ascii(_ text: String) -> [UInt8] { [UInt8](text.utf8) }

    // MARK: - Dialect

    func testOpeningSwitchesToTheVisionBasicDialect() throws {
        let manager = BasicDialectManager.shared
        let previous = manager.activeDialect
        defer { manager.setActiveDialect(previous) }
        manager.loadDefaultPlugins()
        manager.setActiveDialect(nil as BasicDialect?)

        let source = """
        2906 INCCNTR:CNTR=CNTR AND7
        2908 GOSUB2920:COMP EOL,0:[BEQ2920
        2910 SIDCLR:VOL15:PAUSE2
        2917 ;   ** PLAYER 1 BONUS POINTS **
        2920 DEC HAIRB1:PAUSE0,30:GOTO2906
        """
        let standard = BasicSyntaxChecker(dialect: manager.activeDialect).check(source)
        XCTAssertFalse(standard.isEmpty)

        XCTAssertTrue(manager.activateVisionBasicDialect())
        XCTAssertFalse(manager.activateVisionBasicDialect(), "already active")
        let vision = BasicSyntaxChecker(dialect: manager.activeDialect).check(source)
        XCTAssertEqual(vision.map(\.message), [])

        // An older copy of the plugin in Application Support must not hide
        // the bundled keywords.
        C64BasicSyntax.invalidateKeywordMatcher()
        let words = C64BasicSyntax.tokenize("10 SIDCLR:PAUSE2:COMP")
            .filter { $0.type == .keyword }.map(\.text)
        XCTAssertEqual(words, ["SIDCLR", "PAUSE", "COMP"])
    }

    func testHoverFindsKeywordsWithoutDelimiters() {
        let manager = BasicDialectManager.shared
        let previous = manager.activeDialect
        defer {
            manager.setActiveDialect(previous)
            C64BasicSyntax.invalidateKeywordMatcher()
        }
        manager.loadDefaultPlugins()
        manager.activateVisionBasicDialect()
        C64BasicSyntax.invalidateKeywordMatcher()

        let text = "10 END\n20 PAUSE2:SIDCLR:FORF=1TO8:PRINTTAB(3)" as NSString
        func word(at fragment: String, offset: Int = 0) -> String {
            TooltipProvider.basicWord(in: text, at: text.range(of: fragment).location + offset)
        }
        XCTAssertEqual(word(at: "PAUSE2", offset: 4), "PAUSE")
        XCTAssertEqual(word(at: "SIDCLR"), "SIDCLR")
        XCTAssertEqual(word(at: "FORF", offset: 2), "FOR")
        XCTAssertEqual(word(at: "TO8"), "TO")
        XCTAssertEqual(word(at: "TAB(", offset: 1), "TAB")
        XCTAssertEqual(word(at: "END", offset: 2), "END")
    }

    // MARK: - Framing

    func testFraming() throws {
        let data = try VisionBasicFormat.encode("10 END\n300 END")
        XCTAssertEqual([UInt8](data), header + [
            10, 0, 1, 0x80, 0,
            0x2C, 0x01, 1, 0x80, 0,
            0, 0, 0,
        ])
    }

    func testLinesAreWrittenInNumberOrderAndBlankLinesIgnored() throws {
        let data = try VisionBasicFormat.encode("20 END\r\n\r\n  10 STOP\r\n")
        XCTAssertEqual(data, file([(10, [0x90]), (20, [0x80])]))
    }

    func testOnlyOneSpaceAfterTheLineNumberIsDropped() throws {
        let data = try VisionBasicFormat.encode("10   END")
        XCTAssertEqual(data, file([(10, [0x20, 0x20, 0x80])]))
        XCTAssertEqual(VisionBasicFormat.decode(data), "10   END")
    }

    func testDetection() {
        let good = file([(10, [0x80])])
        XCTAssertTrue(VisionBasicFormat.isVisionBasic(good))
        XCTAssertFalse(BasicTokenizer.isTokenizedBASIC(good))

        XCTAssertFalse(VisionBasicFormat.isVisionBasic(Data()))
        XCTAssertFalse(VisionBasicFormat.isVisionBasic(file([])))
        XCTAssertFalse(VisionBasicFormat.isVisionBasic(good.dropLast()))
        XCTAssertFalse(VisionBasicFormat.isVisionBasic(good + Data([0])))
        XCTAssertFalse(VisionBasicFormat.isVisionBasic(BasicTokenizer.tokenize("10 END", startAddress: 0x0801)))
        XCTAssertNil(VisionBasicFormat.decode(good.dropLast()))
    }

    func testDataSliceWithNonZeroStartIndex() {
        let padded = Data([0xFF]) + file([(10, [0x80])])
        XCTAssertEqual(VisionBasicFormat.decode(padded.dropFirst()), "10 END")
    }

    // MARK: - Tokens

    func testTokenEncodings() throws {
        XCTAssertEqual(try tokens("PRINT"), [0x99])
        XCTAssertEqual(try tokens("BANK"), [0xFC, 0x80])
        XCTAssertEqual(try tokens("OLD"), [0xFF, 0x80])
        XCTAssertEqual(try tokens("[LDA"), [0x5B, 0xFE, 0x80 + 29])
        XCTAssertEqual(try tokens("[ADC"), [0x5B, 0xFE, 0x80])
    }

    func testKeywordsMatchInsideNamesAndLongestWins() throws {
        XCTAssertEqual(try tokens("XTOY"), ascii("X") + [0xA4] + ascii("Y"))
        XCTAssertEqual(try tokens("PRINT#1"), [0x98] + ascii("1"))
        XCTAssertEqual(try tokens("; TO"), ascii("; ") + [0xA4])
    }

    func testMnemonicsApplyOnlyInsideAssembly() throws {
        XCTAssertEqual(try tokens("LDA"), ascii("LDA"))
        XCTAssertEqual(try tokens("AND"), [0xAF])
        let assembly = try tokens("[AND]AND")
        XCTAssertEqual(assembly, [0x5B, 0xFE, 0x81, 0x5D, 0xAF])
    }

    func testQuotesAndRemAreLiteral() throws {
        XCTAssertEqual(try tokens("\"END\""), ascii("\"END\""))
        XCTAssertEqual(try tokens("REM END"), [0x8F] + ascii(" END"))
        XCTAssertEqual(try tokens("REMAIN"), [0x8F] + ascii("AIN"))
    }

    func testAutoAndPrevHaveNoTokenOfTheirOwn() throws {
        // As in the sample files, where the TO inside AUTO still tokenizes.
        XCTAssertEqual(try tokens("AUTO PREV"), ascii("AU") + [0xA4] + ascii(" PREV"))
    }

    func testLowerCaseIsFolded() throws {
        XCTAssertEqual(try tokens("print \"hi\""), try tokens("PRINT \"HI\""))
    }

    // MARK: - Round trip

    func testTextRoundTrip() throws {
        let source = """
            10 REM VISION BASIC {clr}
            20 MOB0:BANKX:PRINT#1,"A{down}B{$C1}"
            30 FORD=0TO7:GOSUB9200:NEXT
            40 [LDA#$01:STA$D020:BNE9270
            50   IFA>=1THENX=Y*2^3-4/5+6<7 ; COMMENT
            63999 OLD
            """
        let data = try VisionBasicFormat.encode(source)
        XCTAssertEqual(VisionBasicFormat.decode(data), source)
    }

    func testEveryLiteralByteSurvives() throws {
        for (prefix, name) in [([UInt8]([0x22]), "quoted"), ([0x8F], "after REM")] {
            let content = prefix + (1...255).filter { $0 != 0x22 }.prefix(254).map { UInt8($0) }
            let data = file([(10, content)])
            let text = try XCTUnwrap(VisionBasicFormat.decode(data), name)
            XCTAssertEqual(try VisionBasicFormat.encode(text), data, name)
        }
    }

    func testUnknownTokenBytesSurvive() throws {
        // A reserved slot, a prefix with nothing after it, and plain $FD.
        let data = file([(10, [0xCF, 0xFD, 0x41, 0xFE])])
        let text = try XCTUnwrap(VisionBasicFormat.decode(data))
        XCTAssertEqual(text, "10 {$CF}{$FD}A{$FE}")
        XCTAssertEqual(try VisionBasicFormat.encode(text), data)
    }

    // MARK: - Errors

    func testEncodeRefusesToDropOrAlterText() {
        func assertError(_ source: String, _ expected: VisionBasicFormat.FormatError,
                         file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertThrowsError(try VisionBasicFormat.encode(source), file: file, line: line) {
                XCTAssertEqual($0 as? VisionBasicFormat.FormatError, expected, file: file, line: line)
            }
        }
        assertError("\n \n", .noLines)
        assertError("10 END\nPRINT", .missingLineNumber(textLine: 2))
        assertError("64000 END", .missingLineNumber(textLine: 1))
        assertError("10 END\n10 STOP", .duplicateLineNumber(10))
        assertError("10", .emptyLine(10))
        assertError("10 " + String(repeating: "A", count: 256), .lineTooLong(10))
        assertError("10 PRINT\"😀\"", .unmappableCharacter("😀", line: 10))
    }

    func testLongestLineFits() throws {
        let source = "10 " + String(repeating: "A", count: 255)
        XCTAssertEqual(VisionBasicFormat.decode(try VisionBasicFormat.encode(source)), source)
    }
}
