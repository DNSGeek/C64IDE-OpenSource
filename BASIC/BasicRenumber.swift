import Cocoa

// MARK: - BasicLine

/// Represents a single line of BASIC source code with its metadata.
public struct BasicLine {
    /// The line number (e.g., 10, 20).
    public let lineNumber: Int
    /// The content of the line (everything after the line number).
    public let content: String
    /// The original raw text of the line.
    public let rawText: String
    /// The range of this line in the original source text.
    public let range: NSRange
}

// MARK: - Inline-Assembly Line References

/// Finds line-number references in dialects with inline assembly
/// (Vision BASIC). Its source is usually written crunched (`GOSUB9200`,
/// `THEN10100`, `BNE9270`), so nothing here needs a space or word boundary.
enum InlineAssemblyReferences {

    struct Reference {
        /// Character offsets within the line content.
        let range: Range<Int>
        let line: Int
        /// The keyword or mnemonic that takes the number; "POINT" for `POINT x=n`.
        let keyword: String
    }

    static let branches = ["BCC", "BCS", "BEQ", "BMI", "BNE", "BPL", "BVC", "BVS"]

    /// Which arguments are line numbers: nil for all of them, else only the Nth.
    private static let keywords: [(name: String, argument: Int?)] =
        ["GOTO", "GOSUB", "THEN", "ELSE", "RESTORE", "RUN", "LIST"].map { ($0, nil) }
        + ["DESC", "TRAP", "DO", "JMP", "JSR"].map { ($0, 1) }
        + branches.map { ($0, 1) }
        + [("INTERRUPT", 2)]

    /// The line content with strings and comments blanked, one element per
    /// character so offsets still match. `;` is a comment only at the start of
    /// a statement or inside `[...]`; elsewhere it separates PRINT items.
    /// Letters are upper-cased.
    static func mask(_ content: String) -> [Character] {
        var out: [Character] = content.map { ch in
            if let a = ch.asciiValue, a >= 0x61, a <= 0x7A {
                return Character(UnicodeScalar(a - 0x20))
            }
            return ch
        }
        var quoted = false
        var inAssembly = false
        var previous: Character?
        var i = 0
        func blank(from start: Int) {
            for j in start..<out.count { out[j] = " " }
        }
        while i < out.count {
            let c = out[i]
            if quoted || c == "\"" {
                if c == "\"" { quoted.toggle() }
                out[i] = " "
                previous = "\""
            } else if c == ";" && (inAssembly || previous == nil || previous == ":") {
                blank(from: i)
                break
            } else if out[i...].starts(with: "REM") {
                blank(from: i + 3)
                break
            } else {
                if c == "[" { inAssembly = true }
                if c == "]" { inAssembly = false }
                if c != " " && c != "\t" { previous = c }
            }
            i += 1
        }
        return out
    }

    /// Every line-number reference in a line's content, in position order.
    static func find(in content: String) -> [Reference] {
        let code = mask(content)
        var found: [Reference] = []

        func skipSpaces(_ pos: inout Int) {
            while pos < code.count && code[pos] == " " { pos += 1 }
        }
        func number(_ pos: inout Int) -> (Range<Int>, Int)? {
            let start = pos
            while pos < code.count && code[pos].isASCII && code[pos].isNumber { pos += 1 }
            guard let value = Int(String(code[start..<pos])) else { return nil }
            return (start..<pos, value)
        }

        for (name, argument) in keywords {
            for at in code.indices where code[at...].starts(with: name) {
                var pos = at + name.count
                var index = 0
                while true {
                    skipSpaces(&pos)
                    guard let (range, value) = number(&pos) else { break }
                    index += 1
                    if argument == nil || argument == index {
                        found.append(Reference(range: range, line: value, keyword: name))
                    }
                    skipSpaces(&pos)
                    guard pos < code.count, code[pos] == "," else { break }
                    pos += 1
                }
            }
        }

        // POINT var=line  /  POINT TAG a=line,TAG b=line
        for at in code.indices where code[at...].starts(with: "POINT") {
            var pos = at
            while pos < code.count && code[pos] != ":" {
                if code[pos] == "=" {
                    pos += 1
                    skipSpaces(&pos)
                    if let (range, value) = number(&pos) {
                        found.append(Reference(range: range, line: value, keyword: "POINT"))
                    }
                } else {
                    pos += 1
                }
            }
        }

        return found.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// `content` with every reference that appears in `mapping` rewritten.
    static func renumber(_ content: String, mapping: [Int: Int]) -> String {
        var chars = Array(content)
        // Right to left so earlier offsets stay valid.
        for reference in find(in: content).reversed() {
            if let new = mapping[reference.line] {
                chars.replaceSubrange(reference.range, with: Array(String(new)))
            }
        }
        return String(chars)
    }
}

// MARK: - Renumber Engine

/// Provides functionality to renumber BASIC lines and update their references.
public class BasicRenumber {

    /// Keywords in C64 BASIC that are typically followed by a line number target.
    /// Note: This list is heuristic. `THEN` can be followed by a statement, not just a number.
    private static let lineRefKeywords = ["GOTO", "GOSUB", "THEN", "RUN", "RESTORE", "LIST"]

    // MARK: - Parse Lines

    /// Parses raw source text into an array of `BasicLine` structs.
    ///
    /// - Parameter source: The full BASIC source code string.
    /// - Returns: An array of parsed lines, preserving their original order.
    public static func parseLines(_ source: String) -> [BasicLine] {
        var lines: [BasicLine] = []
        _ = source as NSString
        var searchStart = 0

        for rawLine in source.components(separatedBy: "\n") {
            let lineRange = NSRange(location: searchStart, length: (rawLine as NSString).length)
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if !trimmed.isEmpty {
                // Extract line number
                var numStr = ""
                var idx = trimmed.startIndex
                while idx < trimmed.endIndex && trimmed[idx].isNumber {
                    numStr.append(trimmed[idx])
                    idx = trimmed.index(after: idx)
                }

                if let lineNum = Int(numStr) {
                    // Skip whitespace after number
                    while idx < trimmed.endIndex && trimmed[idx] == " " {
                        idx = trimmed.index(after: idx)
                    }
                    let content = String(trimmed[idx...])
                    lines.append(BasicLine(lineNumber: lineNum, content: content, rawText: rawLine, range: lineRange))
                }
            }

            searchStart += (rawLine as NSString).length + 1  // +1 for newline
        }

        return lines
    }

    // MARK: - Full Renumber

    /// Renumbers all lines in the source code.
    ///
    /// - Parameters:
    ///   - source: The full BASIC source code.
    ///   - startLine: The starting line number for the renumbering sequence.
    ///   - step: The increment between line numbers.
    /// - Returns: A `RenumberResult` containing the new source and any errors.
    static func renumberAll(source: String, startLine: Int = 10, step: Int = 10,
                            dialect: BasicDialect? = BasicDialectManager.shared.activeDialect) -> RenumberResult {
        let lines = parseLines(source)
        guard !lines.isEmpty else { return RenumberResult(newSource: source, changeCount: 0, errors: []) }

        // Build old→new line number mapping
        var mapping: [Int: Int] = [:]
        var newNum = startLine
        for line in lines {
            mapping[line.lineNumber] = newNum
            newNum += step
        }

        return applyRenumber(source: source, lines: lines, mapping: mapping, dialect: dialect)
    }

    // MARK: - Selection Renumber

    /// Renumbers only the lines that overlap with a specific text selection.
    ///
    /// - Parameters:
    ///   - source: The full BASIC source code.
    ///   - selectedRange: The range of text selected by the user.
    ///   - startLine: The starting line number for the renumbering sequence.
    ///   - step: The increment between line numbers.
    /// - Returns: A `RenumberResult` containing the new source and any errors.
    static func renumberSelection(
        source: String,
        selectedRange: NSRange,
        startLine: Int = 10,
        step: Int = 10,
        dialect: BasicDialect? = BasicDialectManager.shared.activeDialect
    ) -> RenumberResult {
        let allLines = parseLines(source)
        guard !allLines.isEmpty else { return RenumberResult(newSource: source, changeCount: 0, errors: []) }

        // Find lines that overlap the selection
        var selectedIndices: [Int] = []
        for (i, line) in allLines.enumerated() {
            if NSIntersectionRange(line.range, selectedRange).length > 0 {
                selectedIndices.append(i)
            }
        }

        guard !selectedIndices.isEmpty else {
            return RenumberResult(newSource: source, changeCount: 0, errors: ["No BASIC lines in selection"])
        }

        let firstIdx = selectedIndices.first!
        let lastIdx = selectedIndices.last!

        // Boundary check: what line numbers are before and after the selection?
        let lowerBound = firstIdx > 0 ? allLines[firstIdx - 1].lineNumber : 0
        let upperBound = lastIdx < allLines.count - 1 ? allLines[lastIdx + 1].lineNumber : 64000

        // Check if the new numbering fits
        let needed = selectedIndices.count
        let lastNewNum = startLine + (needed - 1) * step

        var errors: [String] = []
        if startLine <= lowerBound {
            errors.append("Start line \(startLine) must be greater than preceding line \(lowerBound)")
        }
        if lastNewNum >= upperBound {
            errors.append("Last renumbered line \(lastNewNum) would overlap with following line \(upperBound)")
        }

        if !errors.isEmpty {
            return RenumberResult(newSource: source, changeCount: 0, errors: errors)
        }

        // Build mapping for selected lines only
        var mapping: [Int: Int] = [:]
        var newNum = startLine
        for i in selectedIndices {
            mapping[allLines[i].lineNumber] = newNum
            newNum += step
        }

        return applyRenumber(source: source, lines: allLines, mapping: mapping, dialect: dialect)
    }

    // MARK: - Apply Renumber

    /// Applies a line number mapping to the source, updating all references.
    /// Walks the ORIGINAL source lines: blank lines and unnumbered text are
    /// preserved verbatim - rebuilding from the parsed lines alone silently
    /// deleted them from the user's document.
    private static func applyRenumber(source: String, lines: [BasicLine], mapping: [Int: Int],
                                      dialect: BasicDialect?) -> RenumberResult {
        let inlineAssembly = dialect?.usesInlineAssembly ?? false
        var changeCount = 0
        var newLines: [String] = []
        var k = 0   // next parsed (numbered) line, in source order

        for rawLine in source.components(separatedBy: "\n") {
            guard k < lines.count, rawLine == lines[k].rawText else {
                newLines.append(rawLine)
                continue
            }
            let line = lines[k]
            k += 1

            let newNum = mapping[line.lineNumber] ?? line.lineNumber

            // Update line references in the content
            let updatedContent = inlineAssembly
                ? InlineAssemblyReferences.renumber(line.content, mapping: mapping)
                : updateLineReferences(in: line.content, mapping: mapping)

            if newNum != line.lineNumber || updatedContent != line.content {
                changeCount += 1
            }

            newLines.append("\(newNum) \(updatedContent)")
        }

        let newSource = newLines.joined(separator: "\n")
        return RenumberResult(newSource: newSource, changeCount: changeCount, errors: [])
    }

    /// Updates line number references in a line's content based on the mapping.
    ///
    /// This method uses a heuristic approach: it scans for keywords known to be
    /// followed by line numbers (e.g., `GOTO`, `THEN`) and replaces any integer
    /// found immediately after them, including comma-separated lists
    /// (ON...GOTO / ON...GOSUB).
    ///
    /// Implementation notes:
    ///   - Works on a single [Character] array with integer offsets. The old
    ///     version derived String.Index values from an uppercased copy of the
    ///     content and used them to subscript the ORIGINAL string; indices are
    ///     only valid for the string that produced them, and uppercasing can
    ///     change the layout (e.g. "\u{00DF}" uppercases to "SS"), so that was
    ///     corruption waiting to happen.
    ///   - Replacements are applied in descending position order. The old code
    ///     applied them in reversed COLLECTION order, which is grouped by
    ///     keyword rather than sorted by position: on "GOSUB 900:GOTO 20" the
    ///     GOSUB replacement (collected second, positioned first) was applied
    ///     before the GOTO replacement, and if the new GOSUB target had a
    ///     different digit count the GOTO offsets went stale and the line was
    ///     mangled.
    ///   - Keyword matches inside string literals are ignored, so
    ///     PRINT "GOTO 10" is no longer rewritten.
    ///
    /// **Limitations:**
    /// - `THEN` handling assumes a number immediately following it is a line target.
    private static func updateLineReferences(in content: String, mapping: [Int: Int]) -> String {
        let chars = Array(content)
        // ASCII-only uppercase: per-character and length-preserving, so the
        // same integer offset is valid in both arrays.
        let upper: [Character] = chars.map { ch in
            if let a = ch.asciiValue, a >= 0x61, a <= 0x7A {
                return Character(UnicodeScalar(a - 0x20))
            }
            return ch
        }

        // Mark positions inside string literals (quotes included) as
        // off-limits for keyword matching.
        var inString = [Bool](repeating: false, count: chars.count)
        var quoted = false
        for (i, ch) in chars.enumerated() {
            if ch == "\"" {
                inString[i] = true          // the quote itself is protected
                quoted.toggle()
            } else {
                inString[i] = quoted
            }
        }

        var replacements: [(start: Int, length: Int, replacement: String)] = []

        for keyword in lineRefKeywords {
            let kw = Array(keyword)
            guard kw.count <= upper.count else { continue }
            var search = 0

            while search + kw.count <= upper.count {
                guard !inString[search],
                      upper[search..<(search + kw.count)].elementsEqual(kw) else {
                    search += 1
                    continue
                }

                var pos = search + kw.count
                while pos < upper.count && upper[pos] == " " { pos += 1 }

                let numbersStart = pos
                var numbersEnd = pos            // end of the LAST digit run
                var newNumbers: [String] = []
                var foundNumber = false

                while pos < upper.count {
                    while pos < upper.count && upper[pos] == " " { pos += 1 }
                    let numStart = pos
                    while pos < upper.count && upper[pos].isNumber { pos += 1 }
                    guard pos > numStart else { break }

                    let numStr = String(upper[numStart..<pos])
                    if let oldNum = Int(numStr), let newNum = mapping[oldNum] {
                        newNumbers.append(String(newNum))
                    } else {
                        newNumbers.append(numStr)
                    }
                    foundNumber = true
                    numbersEnd = pos

                    // A comma continues an ON...GOTO / ON...GOSUB list.
                    var look = pos
                    while look < upper.count && upper[look] == " " { look += 1 }
                    if look < upper.count && upper[look] == "," {
                        pos = look + 1
                    } else {
                        break
                    }
                }

                if foundNumber {
                    replacements.append((start: numbersStart,
                                         length: numbersEnd - numbersStart,
                                         replacement: newNumbers.joined(separator: ",")))
                }

                search += kw.count
            }
        }

        guard !replacements.isEmpty else { return content }

        // Apply strictly right-to-left so earlier replacements can never
        // invalidate the offsets of later ones.
        var out = chars
        for r in replacements.sorted(by: { $0.start > $1.start }) {
            out.replaceSubrange(r.start..<(r.start + r.length),
                                with: Array(r.replacement))
        }
        return String(out)
    }

    // MARK: - Auto-Number

    /// Calculates the next logical line number after a given line.
    ///
    /// - Parameters:
    ///   - currentLine: The line number of the current line.
    ///   - nextLine: The line number of the next line in the source (optional).
    ///   - defaultStep: The default step to use if `nextLine` is not provided or too close.
    /// - Returns: The suggested next line number, or `nil` if no space exists.
    public static func nextLineNumber(after currentLine: Int, beforeLine nextLine: Int?, defaultStep: Int = 10) -> Int? {
        let proposed = currentLine + defaultStep

        if let next = nextLine {
            if proposed < next {
                return proposed
            }
            // Try to fit between current and next
            let gap = next - currentLine
            if gap > 1 {
                return currentLine + gap / 2
            }
            return nil  // No room
        }

        return proposed
    }

    // MARK: - Auto-Arrange

    /// Describes what (if anything) should happen to a just-committed line
    /// to keep the source in line-number order.
    public enum AutoArrangeAction: Equatable {
        /// Line is unique and already in sorted position.
        case none
        /// Line is out of order. `targetOffset` is the character offset (in
        /// the source as passed in) at which the line, trailing newline
        /// included, should be re-inserted. Always a line boundary, except
        /// the append-after-last-line case, where it may point one past a
        /// final line that has no trailing newline. Callers must clamp to
        /// the text length and re-adjust after deleting the original line.
        case move(targetOffset: Int)
        /// Another line already has this number. `existingLineStart` is that
        /// line's `range.location`.
        case duplicate(existingLineStart: Int)
    }

    /// Classifies the numbered line starting at `lineStart`.
    ///
    /// Assumes the rest of the file is sorted, which holds when this runs on
    /// every line commit: only the just-committed line can be out of place.
    /// For a globally unsorted file the move target is a best-effort
    /// heuristic (the first line with a greater number); a full Renumber
    /// remains the real fix in that situation.
    ///
    /// - Parameters:
    ///   - source: The full BASIC source text.
    ///   - lineStart: Character offset of the start of the committed line.
    /// - Returns: The action to take, or `nil` if no numbered line starts at
    ///   `lineStart` (blank and unnumbered lines are never arranged).
    public static func autoArrangeAction(source: String, lineStart: Int) -> AutoArrangeAction? {
        let lines = parseLines(source)
        guard let idx = lines.firstIndex(where: { $0.range.location == lineStart }) else {
            return nil
        }
        let line = lines[idx]

        // Duplicate beats out-of-order: the collision has to be resolved
        // before a "sorted position" even means anything.
        if let dup = lines.first(where: {
            $0.lineNumber == line.lineNumber && $0.range.location != lineStart
        }) {
            return .duplicate(existingLineStart: dup.range.location)
        }

        let prevOK = idx == 0 || lines[idx - 1].lineNumber < line.lineNumber
        let nextOK = idx == lines.count - 1 || lines[idx + 1].lineNumber > line.lineNumber
        // Qualified: the return type is Optional, so a bare `.none` would
        // infer as Optional.none (nil), not the enum case we mean.
        if prevOK && nextOK { return AutoArrangeAction.none }

        // Insert before the first line carrying a greater number...
        if let target = lines.first(where: {
            $0.lineNumber > line.lineNumber && $0.range.location != lineStart
        }) {
            return .move(targetOffset: target.range.location)
        }

        // ...or after the last other line when every other number is smaller.
        guard let last = lines.last(where: { $0.range.location != lineStart }) else {
            return AutoArrangeAction.none  // Only line in the file: trivially in order.
        }
        // +1 steps past that line's trailing newline; the caller clamps when
        // the file ends without one.
        return .move(targetOffset: NSMaxRange(last.range) + 1)
    }

    /// Gets the line number at a given character position in the source.
    ///
    /// - Parameters:
    ///   - position: The character index in the source string.
    ///   - source: The full source string.
    /// - Returns: A tuple containing the line number and a boolean indicating if the position is at the end of the line.
    public static func lineNumberAt(position: Int, in source: String) -> (lineNumber: Int, isEndOfLine: Bool)? {
        let lines = parseLines(source)
        for line in lines {
            let lineEnd = line.range.location + line.range.length
            if position >= line.range.location && position <= lineEnd {
                return (line.lineNumber, position >= lineEnd - 1)
            }
        }
        return nil
    }
}

// MARK: - Renumber Result

/// The result of a renumbering operation.
public struct RenumberResult {
    /// The new source code with renumbered lines.
    public let newSource: String
    /// The number of lines that were modified.
    public let changeCount: Int
    /// Any errors that occurred during the operation.
    public let errors: [String]

    /// Returns true if the operation was successful and made changes.
    public var success: Bool { errors.isEmpty && changeCount > 0 }
}

// MARK: - Renumber Dialog

/// A macOS UI helper to display the renumbering dialog.
///
/// Note: This class is tightly coupled to `NSTextView` and `NSAlert`.
/// For a library, it is recommended to extract the logic into a separate
/// service or use a more generic configuration struct.
public class RenumberDialog {

    /// Shows the renumber dialog and applies the result to the text view.
    ///
    /// - Parameters:
    ///   - textView: The `NSTextView` containing the BASIC code.
    ///   - hasSelection: Whether the user has a text selection.
    ///   - completion: A closure called with the `RenumberResult` (or `nil` if cancelled).
    public static func show(for textView: NSTextView, hasSelection: Bool, completion: @escaping (RenumberResult?) -> Void) {
        let alert = NSAlert()
        alert.messageText = hasSelection ? "Renumber Selected Lines" : "Renumber All Lines"
        alert.informativeText = "Enter the starting line number and step increment.\nAll GOTO, GOSUB, THEN, etc. references will be updated."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Renumber")
        alert.addButton(withTitle: "Cancel")

        // Accessory view with start/step fields. NSAlert sizes its accessory view
        // from the view's frame, so lay it out with explicit frames rather than
        // an unsized auto-layout stack (which collapses to zero size).
        let rowHeight: CGFloat = 24
        let rowSpacing: CGFloat = 8
        let labelWidth: CGFloat = 50
        let fieldWidth: CGFloat = 100
        let width: CGFloat = 240
        let noteHeight: CGFloat = hasSelection ? 18 : 0
        let height = rowHeight * 2 + rowSpacing + (hasSelection ? rowSpacing + noteHeight : 0)

        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))

        func makeRow(_ title: String, y: CGFloat) -> NSTextField {
            let label = NSTextField(labelWithString: title)
            label.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
            label.alignment = .right
            label.frame = NSRect(x: 0, y: y + 3, width: labelWidth, height: 17)
            accessory.addSubview(label)

            let field = NSTextField(string: "10")
            field.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
            field.isBezeled = true
            field.bezelStyle = .roundedBezel
            field.frame = NSRect(x: labelWidth + 8, y: y, width: fieldWidth, height: rowHeight - 2)
            accessory.addSubview(field)
            return field
        }

        let startField = makeRow("Start:", y: height - rowHeight)
        let stepField = makeRow("Step:", y: height - rowHeight * 2 - rowSpacing)
        startField.nextKeyView = stepField

        if hasSelection {
            let note = NSTextField(labelWithString: "Only selected lines will be renumbered.")
            note.font = NSFont.systemFont(ofSize: 11)
            note.textColor = .secondaryLabelColor
            note.frame = NSRect(x: 0, y: 0, width: width, height: noteHeight)
            accessory.addSubview(note)
        }

        alert.accessoryView = accessory
        alert.window.initialFirstResponder = startField

        guard let window = textView.window else {
            completion(nil)
            return
        }

        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn else {
                completion(nil)
                return
            }

            let start = Int(startField.stringValue) ?? 10
            let step = Int(stepField.stringValue) ?? 10

            guard start > 0, start <= 63999, step > 0 else {
                let errAlert = NSAlert()
                errAlert.messageText = "Invalid Values"
                errAlert.informativeText = "Start must be 1-63999 and step must be positive."
                errAlert.runModal()
                completion(nil)
                return
            }

            let source = textView.string
            let result: RenumberResult

            if hasSelection {
                result = BasicRenumber.renumberSelection(
                    source: source,
                    selectedRange: textView.selectedRange(),
                    startLine: start,
                    step: step
                )
            } else {
                result = BasicRenumber.renumberAll(
                    source: source,
                    startLine: start,
                    step: step
                )
            }

            if !result.errors.isEmpty {
                let errAlert = NSAlert()
                errAlert.messageText = "Cannot Renumber"
                errAlert.informativeText = result.errors.joined(separator: "\n")
                errAlert.alertStyle = .warning
                errAlert.runModal()
                completion(nil)
                return
            }

            completion(result)
        }
    }
}

