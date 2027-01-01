// MARK: - BasicFixRegressionTests.swift
//
// Regression tests for the 2026-07 fix batch:
//   1. Lexer no longer uppercases string literals / DATA items
//   2. Renumber applies reference replacements in position order
//   3. Renumber no longer mixes String.Index between two strings
//      (covered implicitly by 2's tests; the rewrite removed the pattern)
//   4. BasicKeywordMatcher letter-boundary guard only fires for siblings
//      that continue with a letter
//   5. isTokenizedBASIC accepts PET ($0401) load addresses
//   6. TI/ST pseudo-keywords no longer split identifiers at their start;
//      TI$ lexes as a string variable instead of eating the '$'
//   -  scanNumber exponent lookahead: 5END lexes as 5 + END
//   -  Tokenizer dedupes duplicate line numbers, last definition wins
//
// (Fixes 7 and 8 are pure performance changes with unchanged behavior;
// the existing shortcut-expander and tokenizer suites cover them.)

import XCTest
@testable import C64IDE

final class BasicFixRegressionTests: XCTestCase {

    // MARK: Inline-assembly (Vision BASIC) renumbering

    private func renumberInlineAssembly(_ content: String) -> String {
        let mapping = [10: 100, 20: 200]
        return InlineAssemblyReferences.renumber(content, mapping: mapping)
    }

    func test_inline_assembly_renumber_follows_crunched_references() {
        XCTAssertEqual(renumberInlineAssembly("GOSUB10,20:IFA=1THEN20"),
                       "GOSUB100,200:IFA=1THEN200")
        XCTAssertEqual(renumberInlineAssembly("[BNE10:BEQ#3:JMP20"), "[BNE100:BEQ#3:JMP200")
        XCTAssertEqual(renumberInlineAssembly("DO10,20:TRAP20,E:INTERRUPT10,20"),
                       "DO100,20:TRAP200,E:INTERRUPT10,200")
        XCTAssertEqual(renumberInlineAssembly("POINTTAG A=10,TAG B=20"),
                       "POINTTAG A=100,TAG B=200")
    }

    func test_inline_assembly_renumber_leaves_strings_and_comments() {
        XCTAssertEqual(renumberInlineAssembly("PRINT\"GOTO10\";A:GOTO10:; GOTO20"),
                       "PRINT\"GOTO10\";A:GOTO100:; GOTO20")
        XCTAssertEqual(renumberInlineAssembly("[BEQ10; THEN20"), "[BEQ100; THEN20")
        XCTAssertEqual(renumberInlineAssembly("REM GOTO10"), "REM GOTO10")
    }

    // Helper: strips the trailing .eof token
    private func tok(_ line: String) -> [BasicToken] {
        var result = tokenize(line)
        if result.last == .eof { result.removeLast() }
        return result
    }

    // ═══════════════════════════════════════════════════════
    // MARK: 1. Lexer case preservation
    // ═══════════════════════════════════════════════════════

    func test_string_literal_preserves_case() {
        XCTAssertEqual(tok("\"Hello, World\""), [.stringLiteral("Hello, World")])
    }

    func test_print_string_preserves_case_keywords_still_match() {
        XCTAssertEqual(tok("print \"MiXeD case\""),
                       [.keyword("PRINT"), .stringLiteral("MiXeD case")])
    }

    func test_data_unquoted_items_preserve_case() {
        XCTAssertEqual(tok("DATA Hello,World"), [
            .keyword("DATA"), .stringLiteral("Hello"),
            .comma, .stringLiteral("World")
        ])
    }

    func test_lowercase_identifiers_normalised_uppercase() {
        XCTAssertEqual(tok("px=1"), [.identifier("PX"), .op("="), .integer(1)])
    }

    func test_lowercase_scientific_exponent() {
        XCTAssertEqual(tok("1e3"), [.float(1000.0)])
    }

    // ═══════════════════════════════════════════════════════
    // MARK: Lexer exponent lookahead
    // ═══════════════════════════════════════════════════════

    func test_5END_is_number_then_keyword() {
        // The E only starts an exponent when digits follow; otherwise the
        // keyword cruncher gets it, as on real hardware.
        XCTAssertEqual(tok("5END"), [.integer(5), .keyword("END")])
    }

    func test_5EXP_is_number_then_keyword() {
        XCTAssertEqual(tok("5EXP(2)"), [
            .integer(5), .keyword("EXP"), .lparen, .integer(2), .rparen
        ])
    }

    func test_real_exponents_still_work() {
        XCTAssertEqual(tok("1E3"),    [.float(1000.0)])
        XCTAssertEqual(tok("2.5E-2"), [.float(0.025)])
        XCTAssertEqual(tok("1E+6"),   [.float(1_000_000.0)])
    }

    // ═══════════════════════════════════════════════════════
    // MARK: 6. TI/ST boundary guard
    // ═══════════════════════════════════════════════════════

    func test_identifier_starting_with_ST_not_split() {
        XCTAssertEqual(tok("STAR=5"),
                       [.identifier("STAR"), .op("="), .integer(5)])
    }

    func test_identifier_starting_with_TI_not_split() {
        XCTAssertEqual(tok("TIP=1"),
                       [.identifier("TIP"), .op("="), .integer(1)])
    }

    func test_TI_dollar_lexes_as_string_variable() {
        // Previously: keyword TI followed by a silently discarded '$'.
        XCTAssertEqual(tok("TI$"), [.identifierStr("TI$")])
    }

    func test_bare_TI_and_ST_still_keywords() {
        XCTAssertEqual(tok("TI"), [.keyword("TI")])
        XCTAssertEqual(tok("ST"), [.keyword("ST")])
    }

    // ═══════════════════════════════════════════════════════
    // MARK: 2. Renumber replacement ordering
    // ═══════════════════════════════════════════════════════

    func test_multi_keyword_line_renumbers_correctly() {
        // The motivating corruption case: GOSUB replacement is collected
        // AFTER the GOTO one but sits EARLIER in the line, and the new
        // target has a different digit count.
        let src = "10 GOSUB 900:GOTO 20\n20 X=1\n900 Y=1"
        let result = BasicRenumber.renumberAll(source: src, startLine: 100, step: 100)
        XCTAssertEqual(result.newSource,
                       "100 GOSUB 300:GOTO 200\n200 X=1\n300 Y=1")
    }

    func test_shrinking_target_multi_keyword() {
        let src = "10 GOSUB 900:GOTO 20\n20 X=1\n900 Y=1"
        let result = BasicRenumber.renumberAll(source: src, startLine: 1, step: 1)
        XCTAssertEqual(result.newSource,
                       "1 GOSUB 3:GOTO 2\n2 X=1\n3 Y=1")
    }

    func test_on_goto_list_renumbers() {
        let src = "10 ON X GOTO 20,30,40\n20 A=1\n30 A=2\n40 A=3"
        let result = BasicRenumber.renumberAll(source: src, startLine: 100, step: 100)
        XCTAssertEqual(result.newSource,
                       "100 ON X GOTO 200,300,400\n200 A=1\n300 A=2\n400 A=3")
    }

    func test_string_literal_references_untouched() {
        let src = "10 PRINT \"GOTO 10\"\n20 GOTO 10"
        let result = BasicRenumber.renumberAll(source: src, startLine: 100, step: 100)
        XCTAssertEqual(result.newSource,
                       "100 PRINT \"GOTO 10\"\n200 GOTO 100")
    }

    func test_spacing_after_target_preserved() {
        let src = "10 GOTO 20 :X=1\n20 REM"
        let result = BasicRenumber.renumberAll(source: src, startLine: 100, step: 100)
        XCTAssertEqual(result.newSource, "100 GOTO 200 :X=1\n200 REM")
    }

    // ═══════════════════════════════════════════════════════
    // MARK: 4. Keyword matcher letter-boundary guard
    // ═══════════════════════════════════════════════════════

    func test_PRINT_matches_before_letter_despite_PRINT_hash() {
        // PRINT# shares the prefix but continues with '#', which can never
        // match when a letter follows, so PRINT must not be suppressed.
        let m = BasicKeywordMatcher(keywords: BasicKeywordMatcher.basicV2Keywords)
        let src = "PRINTA"
        let match = m.match(in: src, at: src.startIndex)
        XCTAssertEqual(match?.keyword, "PRINT")
    }

    func test_INPUT_matches_before_letter_despite_INPUT_hash() {
        let m = BasicKeywordMatcher(keywords: BasicKeywordMatcher.basicV2Keywords)
        let src = "INPUTX"
        let match = m.match(in: src, at: src.startIndex)
        XCTAssertEqual(match?.keyword, "INPUT")
    }

    func test_guard_still_fires_for_letter_continuing_sibling() {
        // Dialect-style case: PRINTUSING extends PRINT with a letter, so
        // PRINT is correctly skipped when a letter follows.
        let m = BasicKeywordMatcher(keywords: ["PRINT", "PRINTUSING"])
        let src = "PRINTUP"
        XCTAssertNil(m.match(in: src, at: src.startIndex))
    }

    // ═══════════════════════════════════════════════════════
    // MARK: 5. isTokenizedBASIC accepts PET PRGs
    // ═══════════════════════════════════════════════════════

    func test_pet_prg_recognised() {
        let prg = BasicTokenizer.tokenize("10 PRINT",
                                          startAddress: BasicTokenizer.petStartAddress)
        XCTAssertTrue(BasicTokenizer.isTokenizedBASIC(prg))
    }

    func test_c64_prg_still_recognised() {
        let prg = BasicTokenizer.tokenize("10 PRINT")
        XCTAssertTrue(BasicTokenizer.isTokenizedBASIC(prg))
    }

    // ═══════════════════════════════════════════════════════
    // MARK: Tokenizer duplicate-line dedup
    // ═══════════════════════════════════════════════════════

    func test_duplicate_line_number_last_definition_wins() {
        let prg = BasicTokenizer.tokenize("10 A=1\n10 B=2")
        let listing = BasicTokenizer.detokenize(prg)
        XCTAssertEqual(listing, "10 B=2")
    }

    // ═══════════════════════════════════════════════════════
    // MARK: DATA literal mode (ROM $A57C data flag)
    // ═══════════════════════════════════════════════════════

    func test_data_minus_stays_literal() {
        let bytes = [UInt8](BasicTokenizer.tokenize("20 DATA 24,6,-1"))
        XCTAssertFalse(bytes.contains(0xAB), "minus in DATA must be $2D, not token $AB")
        XCTAssertTrue(bytes.contains(0x2D))
    }

    func test_data_keywords_not_crunched() {
        let bytes = [UInt8](BasicTokenizer.tokenize("10 DATA TO,AND,PRINT"))
        XCTAssertEqual(bytes.filter { $0 >= 0x80 }, [0x83], "only DATA itself is tokenized")
    }

    func test_colon_ends_data_mode() {
        let bytes = [UInt8](BasicTokenizer.tokenize("10 DATA 1,2:PRINT X"))
        XCTAssertTrue(bytes.contains(0x99), "PRINT after the colon must still crunch")
    }

    func test_quoted_colon_does_not_end_data_mode() {
        let bytes = [UInt8](BasicTokenizer.tokenize("10 DATA \"A:B\",-1"))
        XCTAssertFalse(bytes.contains(0xAB))
    }

    func test_data_roundtrip() {
        let prg = BasicTokenizer.tokenize("20 DATA 24,6,-1")
        XCTAssertEqual(BasicTokenizer.detokenize(prg), "20 DATA 24,6,-1")
    }

    // ═══════════════════════════════════════════════════════
    // MARK: PETSCII brace mnemonics
    // ═══════════════════════════════════════════════════════

    /// Bytes of the first line's content: skips the load address, link
    /// pointer and line number, stops at the line's $00 terminator.
    private func lineBytes(_ source: String) -> [UInt8] {
        let bytes = [UInt8](BasicTokenizer.tokenize(source))
        return Array(bytes[6...].prefix { $0 != 0 })
    }

    func test_named_control_code_in_string() {
        XCTAssertEqual(lineBytes("10 PRINT \"{CLR}HI\""), [0x99, 0x20, 0x22, 0x93, 0x48, 0x49, 0x22])
    }

    func test_named_codes_ignore_case_spaces_and_hyphens() {
        let expected: [UInt8] = [0x99, 0x22, 0x12, 0x12, 0x12, 0x92, 0x22]
        XCTAssertEqual(lineBytes("10 PRINT\"{rvs on}{RVSON}{Rvs-On}{rvs off}\""), expected)
    }

    func test_color_aliases_agree() {
        XCTAssertEqual(lineBytes("10 PRINT\"{RED}{LRED}{PINK}{GRY2}{GREY}\""),
                       [0x99, 0x22, 0x1C, 0x96, 0x96, 0x98, 0x98, 0x22])
    }

    func test_repeat_counts() {
        XCTAssertEqual(lineBytes("10 PRINT\"{DOWN*3}{2 RIGHT}{$20*2}\""),
                       [0x99, 0x22, 0x11, 0x11, 0x11, 0x1D, 0x1D, 0x20, 0x20, 0x22])
    }

    func test_unknown_brace_stays_literal() {
        let bytes = lineBytes("10 PRINT\"{HELLO}\"")
        XCTAssertEqual(bytes.count, 2 + 7 + 1, "unknown name must pass through as seven characters")
        XCTAssertFalse(lineBytes("10 PRINT\"{DOWN*0}\"").contains(0x11))
        XCTAssertFalse(lineBytes("10 PRINT\"{DOWN*999}\"").contains(0x11))
    }

    func test_hex_escape_still_works() {
        XCTAssertEqual(lineBytes("10 PRINT\"{$93}\""), [0x99, 0x22, 0x93, 0x22])
    }

    func test_named_code_in_data() {
        XCTAssertEqual(lineBytes("10 DATA {CLR}"), [0x83, 0x20, 0x93])
    }

    func test_detokenize_writes_names() {
        let prg = BasicTokenizer.tokenize("10 PRINT \"{$93}{$1C}A{$A6}\"")
        XCTAssertEqual(BasicTokenizer.detokenize(prg), "10 PRINT \"{clr}{red}A{$A6}\"")
    }

    func test_mnemonic_roundtrip() {
        let source = "10 PRINT \"{clr}{down}{rvs on}X{rvs off}{f1}{lblu}\""
        let once = BasicTokenizer.tokenize(source)
        let listing = BasicTokenizer.detokenize(once) ?? ""
        XCTAssertEqual(BasicTokenizer.tokenize(listing), once)
    }

    func test_every_canonical_name_roundtrips() {
        for (byte, _) in PetsciiMnemonics.table {
            let text = PetsciiMnemonics.escape(byte)
            XCTAssertEqual(PetsciiMnemonics.decode(String(text.dropFirst().dropLast())), [byte], text)
        }
    }

    func test_no_alias_names_two_codes() {
        var seen: [String: UInt8] = [:]
        for (byte, names) in PetsciiMnemonics.table {
            for name in names {
                let key = name.uppercased().filter { $0 != " " && $0 != "-" }
                if let other = seen[key], other != byte { XCTFail("\(name) maps to both $\(String(other, radix: 16)) and $\(String(byte, radix: 16))") }
                seen[key] = byte
            }
        }
    }
}

// MARK: - Long Branches

final class BranchRelaxationTests: XCTestCase {

    func test_short_branch_is_left_alone() {
        let code = ["    beq skip", "    inc $D020", "skip:"]
        XCTAssertEqual(BasicCodeGen.relaxBranches(code), code)
    }

    func test_far_forward_branch_becomes_a_jump() {
        let filler = Array(repeating: "    jsr $FFD2", count: 50)
        let result = BasicCodeGen.relaxBranches(["    bne skip"] + filler + ["skip:"])
        XCTAssertEqual(result, ["    beq *+5", "    jmp skip"] + filler + ["skip:"])
    }

    func test_far_backward_branch_becomes_a_jump() {
        let filler = Array(repeating: "    jsr $FFD2", count: 50)
        let result = BasicCodeGen.relaxBranches(["loop:"] + filler + ["    bcc loop"])
        XCTAssertEqual(result.suffix(2), ["    bcs *+5", "    jmp loop"])
    }

    func test_range_limits_are_exact() {
        // 127 one-byte instructions is the furthest a forward branch reaches.
        let reach = ["    beq skip"] + Array(repeating: "    nop", count: 127) + ["skip:"]
        XCTAssertEqual(BasicCodeGen.relaxBranches(reach), reach)
        let past = ["    beq skip"] + Array(repeating: "    nop", count: 128) + ["skip:"]
        XCTAssertNotEqual(BasicCodeGen.relaxBranches(past), past)
    }

    func test_widening_one_branch_can_widen_another() {
        // `beq a` just reaches until `bne b`, inside its span, grows by three.
        let code = ["    beq a", "    bne b"] + Array(repeating: "    nop", count: 125)
            + ["a:"] + Array(repeating: "    nop", count: 10) + ["b:"]
        let result = BasicCodeGen.relaxBranches(code)
        XCTAssertEqual(Array(result.prefix(4)),
                       ["    bne *+5", "    jmp a", "    beq *+5", "    jmp b"])
    }

    func test_long_then_body_compiles_to_a_jump() {
        let body = Array(repeating: "PRINT \"HI\"", count: 20).joined(separator: ":")
        let result = BasicCompilerV2.compile("10 A=5\n20 IF A=5 THEN \(body)")
        XCTAssertTrue(result.success)
        XCTAssertTrue(result.assembly?.contains("*+5") ?? false)
    }
}

// MARK: - Emoji in Source

/// NSString hands out half of a surrogate pair at a time, and
/// `Unicode.Scalar(half)!` crashed the editor on any emoji.
final class EmojiSourceTests: XCTestCase {

    private let emoji = "\u{1F600}"

    /// Token ranges must advance, never overlap, and stay inside the line.
    private func assertInOrder(_ ranges: [NSRange], in line: String) {
        var end = 0
        for range in ranges {
            XCTAssertGreaterThanOrEqual(range.location, end, line)
            XCTAssertGreaterThan(range.length, 0, line)
            end = NSMaxRange(range)
        }
        XCTAssertLessThanOrEqual(end, (line as NSString).length, line)
    }

    func test_basic_highlighter_accepts_emoji_anywhere() {
        for line in ["\(emoji) HI", "10 PRINT \(emoji)", "10 A\(emoji)=1", "10 A=1\(emoji)",
                     "10 REM \(emoji)", "10 PRINT\"\(emoji)\"", "10 AE\u{301}=1"] {
            assertInOrder(C64BasicSyntax.tokenize(line).map(\.range), in: line)
        }
    }

    func test_assembly_highlighter_accepts_emoji_anywhere() {
        for line in ["\(emoji)", "lbl\(emoji): rts", "  lda $D0\(emoji)", "  lda 12\(emoji)",
                     "  .byte\(emoji)", "  rts ; \(emoji)"] {
            assertInOrder(C64AssemblySyntax.tokenize(line).map(\.range), in: line)
        }
    }
}

// MARK: - Saving Documents

final class DocumentSaveTests: XCTestCase {

    func test_save_to_new_url_drops_the_placeholder_title() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).bas")
        defer { try? FileManager.default.removeItem(at: url) }

        let doc = C64Document(fileType: .basic, content: "10 END")
        doc.customTitle = "game.bas"
        doc.isModified = true
        XCTAssertEqual(doc.displayTitle, "game.bas")

        try doc.save(to: url)
        XCTAssertEqual(doc.fileURL, url)
        XCTAssertEqual(doc.displayTitle, url.lastPathComponent)
        XCTAssertFalse(doc.isModified)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "10 END")
    }

    func test_failed_save_leaves_the_document_untitled_and_modified() {
        let doc = C64Document(fileType: .basic, content: "10 END")
        doc.isModified = true
        let bad = URL(fileURLWithPath: "/no-such-folder-\(UUID().uuidString)/x.bas")
        XCTAssertThrowsError(try doc.save(to: bad))
        XCTAssertNil(doc.fileURL)
        XCTAssertTrue(doc.isModified)
    }
}

// MARK: - Project Settings

final class DiskEntryTests: XCTestCase {

    func test_editing_a_disk_keeps_its_manifest() {
        let disk = ProjectDisk(label: "Boot", filename: "build/game.d81",
                               assetFolders: ["assets"],
                               explicitFiles: [DiskManifestEntry(sourcePath: "a.bin", cbmName: "A", fileType: 0x81)],
                               excludes: ["*.tmp"])
        let entry = DiskEntry(from: disk)
        entry.label = "Renamed"
        let saved = entry.toProjectDisk()

        XCTAssertEqual(saved.id, disk.id)
        XCTAssertEqual(saved.label, "Renamed")
        XCTAssertEqual(saved.assetFolders, ["assets"])
        XCTAssertEqual(saved.explicitFiles.map(\.sourcePath), ["a.bin"])
        XCTAssertEqual(saved.explicitFiles.first?.fileType, 0x81)
        XCTAssertEqual(saved.excludes, ["*.tmp"])
    }
}

// MARK: - Plus/4 and Commander X16 Targets

final class RunTargetRoutingTests: XCTestCase {

    func test_every_machine_routes_to_its_own_emulator() {
        let expected: [(BasicMachine, RunTarget)] = [
            (.c64, .viceX64sc), (.c128, .viceX128), (.vic20, .viceXvic), (.pet, .viceXpet),
            (.plus4, .viceXplus4), (.mega65, .xemu), (.x16, .x16emu),
        ]
        for (machine, target) in expected {
            XCTAssertEqual(RunTarget.preferred(forLoadAddress: 0x0801, machine: machine,
                                               c64Preference: .viceX64sc), target)
        }
    }

    func test_plugin_machine_names_are_recognised() {
        XCTAssertEqual(BasicMachine(rawValue: "plus4"), .plus4)
        XCTAssertEqual(BasicMachine(rawValue: "x16"), .x16)
    }

    func test_x16emu_has_no_debugger_but_xplus4_does() {
        XCTAssertFalse(RunTarget.x16emu.isDebuggable)
        XCTAssertTrue(RunTarget.viceXplus4.isDebuggable)
    }
}

final class EmulatorPathTests: XCTestCase {

    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let binary = folder.appendingPathComponent("x16emu")
        try Data().write(to: binary)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
    }

    private func x16Errors(_ path: String) -> [String] {
        let config = BuildConfiguration()
        config.x16emuPath = path
        return config.validatePaths(for: .x16emu).filter { $0.contains("x16emu") }
    }

    func test_x16emu_path_may_be_the_binary_or_its_folder() {
        XCTAssertEqual(x16Errors(folder.path), [])
        XCTAssertEqual(x16Errors(folder.appendingPathComponent("x16emu").path), [])
    }

    func test_missing_x16emu_is_reported() {
        XCTAssertEqual(x16Errors("").count, 1)
        XCTAssertEqual(x16Errors("/nowhere/x16emu").count, 1)
    }

    func test_new_paths_survive_saving_and_old_files_still_load() throws {
        let config = BuildConfiguration()
        config.x16emuPath = "/a b/x16emu"
        config.xplus4Path = "/c/xplus4"
        let copy = try JSONDecoder().decode(BuildConfiguration.self, from: JSONEncoder().encode(config))
        XCTAssertEqual(copy.x16emuPath, "/a b/x16emu")
        XCTAssertEqual(copy.xplus4Path, "/c/xplus4")

        let old = try JSONDecoder().decode(BuildConfiguration.self, from: Data(#"{"xpetPath":"/p"}"#.utf8))
        XCTAssertEqual(old.xpetPath, "/p")
        XCTAssertEqual(old.xplus4Path, BuildConfiguration().xplus4Path)
    }
}

final class X16ArgumentTests: XCTestCase {

    /// x16emu splits the -prg value at the first comma.
    func test_folder_with_a_comma_stays_out_of_the_prg_argument() {
        let prg = URL(fileURLWithPath: "/tmp/a, b/game.prg")
        XCTAssertEqual(X16RunTarget.arguments(prgURL: prg, autoRun: true), ["-prg", "./game.prg", "-run"])
        XCTAssertEqual(X16RunTarget.arguments(prgURL: prg, autoRun: false, extraArgs: ["-scale", "2"]),
                       ["-prg", "./game.prg", "-scale", "2"])
    }
}

// MARK: - Project Defaults and Sessions (issues 18 and 19)

final class ProjectOverrideTests: XCTestCase {

    private func globalConfig() -> BuildConfiguration {
        let config = BuildConfiguration()
        config.viceKernalROM     = "/roms/kernal"
        config.viceVideoStandard = "ntsc"
        config.includePaths      = ["shared"]
        return config
    }

    func test_project_without_rom_paths_uses_the_global_ones() {
        let config = globalConfig()
        config.applyProject(ProjectBuildOptions())
        XCTAssertEqual(config.viceKernalROM, "/roms/kernal")
        XCTAssertEqual(config.viceVideoStandard, "pal")
    }

    func test_project_with_its_own_rom_keeps_it() {
        let config = globalConfig()
        var options = ProjectBuildOptions()
        options.viceKernalROM = "/project/kernal"
        config.applyProject(options)
        XCTAssertEqual(config.viceKernalROM, "/project/kernal")

        config.captureProject(into: &options)
        XCTAssertEqual(options.viceKernalROM, "/project/kernal")
        XCTAssertEqual(try config.persistedCopy().viceKernalROM, "/roms/kernal")
    }

    func test_rom_entered_inside_a_project_becomes_the_default() throws {
        let config = BuildConfiguration()
        var first = ProjectBuildOptions()
        config.applyProject(first)
        config.viceKernalROM = "/roms/kernal"
        config.captureProject(into: &first)

        XCTAssertEqual(first.viceKernalROM, "")
        XCTAssertEqual(try config.persistedCopy().viceKernalROM, "/roms/kernal")

        config.applyProject(config.optionsForNewProject())
        XCTAssertEqual(config.viceKernalROM, "/roms/kernal")
    }

    func test_clearing_a_project_rom_falls_back_to_the_global_one() {
        let config = globalConfig()
        var options = ProjectBuildOptions()
        options.viceKernalROM = "/project/kernal"
        config.applyProject(options)
        config.viceKernalROM = ""
        config.captureProject(into: &options)
        XCTAssertEqual(options.viceKernalROM, "")
        XCTAssertEqual(config.viceKernalROM, "/roms/kernal")
    }

    func test_project_options_never_reach_the_global_settings() throws {
        let config = globalConfig()
        var options = ProjectBuildOptions()
        options.includePaths    = ["project-only"]
        options.outputDirectory = "out"
        config.applyProject(options)
        config.x16emuPath = "/x16emu"

        let saved = try config.persistedCopy()
        XCTAssertEqual(saved.includePaths, ["shared"])
        XCTAssertEqual(saved.outputDirectory, "build")
        XCTAssertEqual(saved.x16emuPath, "/x16emu")
    }

    func test_closing_restores_the_global_settings_after_switching_projects() {
        let config = globalConfig()
        var a = ProjectBuildOptions(), b = ProjectBuildOptions()
        a.outputDirectory = "a"
        a.viceKernalROM   = "/a/kernal"
        b.outputDirectory = "b"
        config.applyProject(a)
        config.applyProject(b)
        XCTAssertEqual(config.viceKernalROM, "/roms/kernal")

        config.removeProject()
        XCTAssertNil(config.globalOptions)
        XCTAssertEqual(config.outputDirectory, "build")
        XCTAssertEqual(config.viceVideoStandard, "ntsc")
    }

    func test_capture_keeps_settings_the_preferences_window_does_not_show() {
        let config = globalConfig()
        var options = ProjectBuildOptions()
        options.preferredC64Emulator = .viceX64sc
        options.includePaths = ["inc"]
        config.applyProject(options)
        config.captureProject(into: &options)
        XCTAssertEqual(options.preferredC64Emulator, .viceX64sc)
        XCTAssertEqual(options.includePaths, ["inc"])
    }

    func test_new_project_starts_from_the_global_options() {
        let config = globalConfig()
        var open = ProjectBuildOptions()
        open.viceVideoStandard = "pal"
        config.applyProject(open)

        let options = config.optionsForNewProject()
        XCTAssertEqual(options.viceVideoStandard, "ntsc")
        XCTAssertEqual(options.viceKernalROM, "")
        XCTAssertEqual(options.includePaths, [])
    }

    func test_every_setting_survives_saving() throws {
        let data = try JSONEncoder().encode(BuildConfiguration())
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let stored = Mirror(reflecting: BuildConfiguration()).children.compactMap(\.label)
        for name in stored where !["globalOptions", "customLinkerConfig"].contains(name) {
            XCTAssertNotNil(json[name], "\(name) is missing from CodingKeys")
        }
        XCTAssertNil(json["globalOptions"])
    }
}

final class ProjectSessionTests: XCTestCase {

    func test_session_is_saved_without_the_other_project_changes() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("c64proj")
        defer { try? FileManager.default.removeItem(at: url) }
        try C64Project(name: "Game").save(to: url)

        var session = ProjectSession()
        session.openFiles   = ["game.asm", "music.asm"]
        session.selectedTab = 1
        session.breakpoints = ["game.asm": [3, 9]]
        try C64Project.updateSession(session, at: url)

        let project = try C64Project.load(from: url)
        XCTAssertEqual(project.name, "Game")
        XCTAssertEqual(project.session, session)
    }

    func test_unchanged_session_does_not_touch_the_file() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("c64proj")
        defer { try? FileManager.default.removeItem(at: url) }
        try C64Project(name: "Game").save(to: url)
        let marked = try Data(contentsOf: url) + Data("\n".utf8)
        try marked.write(to: url)

        try C64Project.updateSession(ProjectSession(), at: url)
        XCTAssertEqual(try Data(contentsOf: url), marked)
    }
}
