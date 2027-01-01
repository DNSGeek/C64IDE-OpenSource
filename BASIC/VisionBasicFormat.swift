import Foundation

/// Reads and writes the source file format of Vision BASIC 1.1 (C64).
///
/// The file is a PRG, but not a CBM BASIC program:
///   - `01 08`: load address $0801
///   - 8 zero bytes (purpose unknown)
///   - one record per line: line number (2 bytes, little-endian),
///     content length `n` (1 byte), `n` bytes of tokenized content, `00`
///   - `00 00 00`: end of file
///
/// The layout and tokenizing rules were inferred from the sample programs on
/// the Vision BASIC 1.1 disk, not from documentation. Loading a file written
/// here in Vision BASIC itself has not been tested.
///
/// The token table is Vision BASIC's own and does not depend on the dialect
/// selected in the IDE.
enum VisionBasicFormat {

    enum FormatError: Error, LocalizedError, Equatable {
        case noLines
        case missingLineNumber(textLine: Int)
        case duplicateLineNumber(Int)
        case emptyLine(Int)
        case lineTooLong(Int)
        case unmappableCharacter(Character, line: Int)

        var errorDescription: String? {
            switch self {
            case .noLines:
                return "There are no numbered lines to export."
            case .missingLineNumber(let textLine):
                return "Line \(textLine) of the text needs a line number from 0 to 63999."
            case .duplicateLineNumber(let number):
                return "Line number \(number) is used more than once."
            case .emptyLine(let number):
                return "Line \(number) has nothing after its number."
            case .lineTooLong(let number):
                return "Line \(number) is longer than 255 bytes once tokenized."
            case .unmappableCharacter(let character, let number):
                return "Line \(number) contains \"\(character)\", which has no PETSCII equivalent."
            }
        }
    }

    private static let header: [UInt8] = [0x01, 0x08, 0, 0, 0, 0, 0, 0, 0, 0]

    // MARK: - Reading

    /// Whether `data` is a complete Vision BASIC source file.
    static func isVisionBasic(_ data: Data) -> Bool {
        records(in: data) != nil
    }

    /// The file's source text, or `nil` if `data` is not a Vision BASIC file.
    /// Bytes with no plain-text form come out as `{$XX}` or `{name}` escapes.
    static func decode(_ data: Data) -> String? {
        records(in: data)?
            .map { "\($0.number) \(decodeLine($0.content))" }
            .joined(separator: "\n")
    }

    /// Splits the file into line records. `nil` unless the header, every
    /// record and the terminator account for the whole file.
    private static func records(in data: Data) -> [(number: Int, content: [UInt8])]? {
        let bytes = [UInt8](data)
        guard bytes.starts(with: header) else { return nil }

        var offset = header.count
        var result: [(number: Int, content: [UInt8])] = []
        while offset + 3 <= bytes.count {
            let number = Int(bytes[offset]) | Int(bytes[offset + 1]) << 8
            let length = Int(bytes[offset + 2])
            if number == 0, length == 0 {
                return offset + 3 == bytes.count && !result.isEmpty ? result : nil
            }
            let end = offset + 3 + length
            guard end < bytes.count, bytes[end] == 0 else { return nil }
            result.append((number, Array(bytes[(offset + 3)..<end])))
            offset = end + 1
        }
        return nil
    }

    private static func decodeLine(_ bytes: [UInt8]) -> String {
        var text = ""
        var inQuotes = false
        var literal = false      // after REM
        var i = 0

        while i < bytes.count {
            let byte = bytes[i]

            if byte >= 0x80, !inQuotes, !literal {
                if let (keyword, length) = token(in: bytes, at: i) {
                    text += keyword
                    if keyword == "REM" { literal = true }
                    i += length
                    continue
                }
            }

            if byte == 0x22, !literal { inQuotes.toggle() }

            // $60 and up would not survive re-encoding as typed text
            // (lower case folds to upper), and "{" starts an escape.
            if byte >= 0x20, byte < 0x60 {
                text.append(Character(UnicodeScalar(byte)))
            } else {
                text += PetsciiMnemonics.escape(byte)
            }
            i += 1
        }
        return text
    }

    /// The keyword starting at `index`, and how many bytes it takes.
    private static func token(in bytes: [UInt8], at index: Int) -> (String, Int)? {
        let byte = bytes[index]
        let base: Int?
        switch byte {
        case 0xFC: base = extensionStart
        case 0xFF: base = editorStart
        case 0xFE: base = mnemonicStart
        default:   base = nil
        }

        let tableIndex: Int
        let length: Int
        if let base {
            guard index + 1 < bytes.count, bytes[index + 1] >= 0x80 else { return nil }
            tableIndex = base + Int(bytes[index + 1]) - 0x80
            length = 2
        } else {
            tableIndex = Int(byte)
            length = 1
            guard tableIndex < extensionStart else { return nil }
        }

        let position = tableIndex - 0x80
        guard keywords.indices.contains(position), keywords[position] != reserved else { return nil }
        return (keywords[position], length)
    }

    // MARK: - Writing

    /// Builds a Vision BASIC file from source text. Every non-blank line must
    /// start with a line number. Lines are written in line-number order.
    static func encode(_ source: String) throws -> Data {
        var lines: [Int: [UInt8]] = [:]

        let rawLines = source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        for (index, rawLine) in rawLines.enumerated() {
            var rest = rawLine.drop(while: \.isWhitespace)
            if rest.isEmpty { continue }

            let digits = rest.prefix { $0.isASCII && $0.isNumber }
            guard let number = Int(digits), number <= 63999 else {
                throw FormatError.missingLineNumber(textLine: index + 1)
            }
            rest = rest.dropFirst(digits.count)
            // One space separates the number from the content and is not
            // stored. Any further spaces are indentation and are.
            if rest.first == " " { rest = rest.dropFirst() }

            guard lines[number] == nil else { throw FormatError.duplicateLineNumber(number) }
            let content = try encodeLine(Array(rest), number: number)
            guard !content.isEmpty else { throw FormatError.emptyLine(number) }
            guard content.count <= 255 else { throw FormatError.lineTooLong(number) }
            lines[number] = content
        }

        guard !lines.isEmpty else { throw FormatError.noLines }

        var output = header
        for (number, content) in lines.sorted(by: { $0.key < $1.key }) {
            output += [UInt8(number & 0xFF), UInt8(number >> 8), UInt8(content.count)]
            output += content
            output.append(0)
        }
        output += [0, 0, 0]
        return Data(output)
    }

    private static func encodeLine(_ characters: [Character], number: Int) throws -> [UInt8] {
        // Same length as `characters`, so indices line up. Only ASCII is
        // folded: `uppercased()` would turn π into Π.
        let upper = characters.map { $0.isASCII ? Character($0.uppercased()) : $0 }

        var result: [UInt8] = []
        var inQuotes = false
        var literal = false      // after REM
        var inAssembly = false   // after "["
        var i = 0

        while i < characters.count {
            let character = characters[i]

            if character == "{", let (bytes, length) = escape(in: characters, at: i) {
                result += bytes
                i += length
                continue
            }

            if character == "\"", !literal { inQuotes.toggle() }

            if !inQuotes, !literal {
                if character == "[" { inAssembly = true }
                if character == "]" { inAssembly = false }

                if let match = match(upper, at: i, inAssembly: inAssembly) {
                    result += match.bytes
                    i += match.length
                    if match.keyword == "REM" { literal = true }
                    continue
                }
            }

            let byte: UInt8 = character == "\t" ? 0x20 : BasicTokenizer.asciiToPetscii(character)
            if byte == 0x20, character != " ", character != "\t" {
                throw FormatError.unmappableCharacter(character, line: number)
            }
            result.append(byte)
            i += 1
        }
        return result
    }

    /// A `{$XX}` or `{name}` escape starting at `index`.
    private static func escape(in characters: [Character], at index: Int) -> ([UInt8], Int)? {
        let body = characters[(index + 1)...].prefix(PetsciiMnemonics.maxBodyLength + 1)
        guard let close = body.firstIndex(of: "}"),
              let bytes = PetsciiMnemonics.decode(String(characters[(index + 1)..<close])) else { return nil }
        return (bytes, close - index + 1)
    }

    private struct Entry {
        let keyword: String
        let characters: [Character]
        let bytes: [UInt8]
    }

    private static func match(_ text: [Character], at index: Int,
                              inAssembly: Bool) -> (keyword: String, bytes: [UInt8], length: Int)? {
        func fits(_ entry: Entry) -> Bool {
            text[index...].starts(with: entry.characters)
        }
        // Inside assembly, mnemonics beat keywords of any length.
        guard let entry = (inAssembly ? mnemonicEntries.first(where: fits) : nil)
                ?? keywordEntries.first(where: fits) else { return nil }
        return (entry.keyword, entry.bytes, entry.characters.count)
    }

    private static func entries(_ indices: Range<Int>) -> [Entry] {
        indices.compactMap { tableIndex -> Entry? in
            let keyword = keywords[tableIndex - 0x80]
            // AUTO and PREV are never tokenized in the sample files.
            guard keyword != reserved, keyword != "AUTO", keyword != "PREV" else { return nil }

            let bytes: [UInt8]
            switch tableIndex {
            case ..<extensionStart: bytes = [UInt8(tableIndex)]
            case ..<editorStart:    bytes = [0xFC, UInt8(0x80 + tableIndex - extensionStart)]
            case ..<mnemonicStart:  bytes = [0xFF, UInt8(0x80 + tableIndex - editorStart)]
            default:                bytes = [0xFE, UInt8(0x80 + tableIndex - mnemonicStart)]
            }
            return Entry(keyword: keyword, characters: Array(keyword), bytes: bytes)
        }
        // Longest first, so the first hit is the longest match.
        .sorted { $0.characters.count > $1.characters.count }
    }

    private static let keywordEntries = entries(0x80..<mnemonicStart)
    private static let mnemonicEntries = entries(mnemonicStart..<(0x80 + keywords.count))

    // MARK: - Token table

    private static let extensionStart = 0xFC
    private static let editorStart = 0x13F
    private static let mnemonicStart = 0x155
    private static let reserved = "RSV"

    /// Vision BASIC's keyword table ($AC31 in `VISION BASIC.VEX`), in order.
    /// The first entry has index $80.
    private static let keywords: [String] = """
        END FOR NEXT DATA INPUT# INPUT DIM READ LET GOTO RUN IF RESTORE GOSUB RETURN REM
        STOP ON WAIT LOAD SAVE VERIFY DEF POKE PRINT# PRINT CONT LIST CLR CMD SYS OPEN
        CLOSE GET NEW TAB( TO FN SPC( THEN NOT STEP + - * /
        ^ AND OR > = < SGN INT ABS USR FRE POS SQR RND LOG EXP
        COS SIN TAN ATN PEEK LEN STR$ VAL ASC CHR$ LEFT$ RIGHT$ MID$ STATUS ERROR CLOCK
        VERSION RSV WHOLE FRAC FAST SLOW ADD SUBTRACT COMPARE DECIMAL PASS SEND ELSE LOC CLS INC
        DEC EOR DUP$ DISK JOY BUTTON PLOT LINE HLINE VLINE COLORS CODE VOL SIDCLR VOICE FREQ
        PULSE WAVE ADSR MOB MOBCOL MOBPAT MOBSET MOBXY SHAPE TAG PROC GLOBAL LOCAL POINT BANK RANDOM
        SPLIT JOIN PADDLE PADBUT BLANK NORMAL POLL PANX PANY CUTOFF FILTER COLLISION DETECT VIDLOC CHARSET UPPERCASE
        LOWERCASE EXTENDED MULTI FILL COPY SWITCH STASH FETCH SWAP CHARPAT COPYSET BITMAP BMP BMPCOL LIMITS INTERRUPT
        CATCH HALT RASTER DEVICE REU LONG DETEXT HALF DOUBLE KEYPRESS PAUSE TRAP TREND FILE START DO
        MODULE RESUME DEBUG BYTES STRINGS VARIABLES SUB DUBL LABEL INTEGER ALLMOBS RSV RSV RSV RSV RSV
        RSV OLD PLIST VLIST COMP DESC LISTER DIR ASSEM BASIC RENUM DELETE QUIT EXEC LLIST FIND
        LITE GSAVE AUTO PREV RSV RSV RSV ADC AND ASL BCC BCS BEQ BIT BMI BNE
        BPL BRK BVC BVS CLC CLD CLI CLV CMP CPX CPY DEC DEX DEY EOR INC
        INX INY JMP JSR LDA LDX LDY LSR NOP ORA PHA PHP PLA PLP ROL ROR
        RTI RTS SBC SEC SED SEI STA STX STY TAX TAY TSX TXA TXS TYA RSV
        """.split(whereSeparator: \.isWhitespace).map(String.init)
}
