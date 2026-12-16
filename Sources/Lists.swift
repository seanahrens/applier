import Foundation

/// Markdown lists, kept as plain text. The file holds ordinary "- item" and "1. item" lines
/// (nested with a tab), and the editor adds what you'd expect while writing: Return starts the
/// next item, Tab nests it, numbers stay in order, and wrapped lines line up under the text.
enum MarkdownList {
    enum Style { case bullet, numbered }

    /// The parts of one list line: "\t" + "2." + " " + "the text"
    struct Item {
        var indent: String
        var marker: String
        var gap: String
        var content: String
        /// nil for a bullet
        var number: Int? { Int(marker.dropLast()) }
        var delimiter: Character { marker.last ?? "." }
        var prefix: String { indent + marker + gap }
        var line: String { prefix + content }
        var depth: Int { MarkdownList.columns(indent) }
    }

    /// One change to make in the editor, with the selection to leave behind.
    struct Edit: Equatable {
        var range: NSRange
        var replacement: String
        var selection: NSRange
    }

    static let pattern = try! NSRegularExpression(
        pattern: #"^([ \t]*)([-*+•]|[0-9]{1,3}[.)])([ \t]+)"#, options: [.anchorsMatchLines])

    static func item(_ line: String) -> Item? {
        let ns = line as NSString
        guard let m = pattern.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return Item(indent: ns.substring(with: m.range(at: 1)), marker: ns.substring(with: m.range(at: 2)),
                    gap: ns.substring(with: m.range(at: 3)), content: ns.substring(from: NSMaxRange(m.range)))
    }

    /// Width of leading space, with a tab counting as four like Markdown does.
    static func columns(_ s: String) -> Int {
        s.reduce(0) { $1 == "\t" ? ($0 / 4 + 1) * 4 : $0 + 1 }
    }

    // MARK: Editing

    /// Return inside a list item: continues the list, or ends it when the item is empty.
    /// nil when Return should do what it normally does.
    static func newline(in text: String, selection: NSRange) -> Edit? {
        guard var b = Block(text, selection), b.first == b.last, let item = item(b.lines[b.first]) else { return nil }
        let line = b.lines[b.first] as NSString
        let prefix = (item.prefix as NSString).length
        guard b.start >= prefix else { return nil }

        if item.content.trimmingCharacters(in: .whitespaces).isEmpty {
            // Return on an empty item steps out a level, then leaves the list.
            b.lines[b.first] = item.indent.isEmpty ? "" : outdented(item).prefix
            b.caret(line: b.first, fromEnd: 0)
            return b.edit()
        }
        let head = line.substring(to: b.start)
        let tail = String(line.substring(from: b.end).drop { $0 == " " || $0 == "\t" })
        var next = item
        if let n = item.number { next.marker = "\(n + 1)\(item.delimiter)" }
        next.content = tail
        b.lines[b.first] = head
        b.lines.insert(next.line, at: b.first + 1)
        b.caret(line: b.first + 1, fromEnd: (tail as NSString).length)
        return b.edit()
    }

    /// Tab and Shift-Tab: nests the selected items, or brings them back out.
    /// nil when the selection holds no list items.
    static func indent(in text: String, selection: NSRange, outward: Bool) -> Edit? {
        guard var b = Block(text, selection) else { return nil }
        var found = false
        for i in b.first...b.last {
            guard var it = item(b.lines[i]) else { continue }
            found = true
            if outward { it = outdented(it) } else { it.indent = "\t" + it.indent }
            b.lines[i] = it.line
        }
        return found ? b.edit() : nil
    }

    /// Turns the selected lines into a list, changes the kind of list, or (when they're all
    /// that kind already) turns them back into plain lines.
    static func toggle(_ style: Style, in text: String, selection: NSRange) -> Edit? {
        guard var b = Block(text, selection) else { return nil }
        let range = (b.first...b.last).filter {
            b.first == b.last || !b.lines[$0].trimmingCharacters(in: .whitespaces).isEmpty
        }.filter { !b.lines[$0].hasPrefix("#") }
        guard !range.isEmpty else { return nil }
        let matches = { (i: Item?) in i.map { ($0.number == nil) == (style == .bullet) } ?? false }
        let remove = range.allSatisfy { matches(item(b.lines[$0])) }
        var count = 0
        for i in range {
            let line = b.lines[i]
            if remove {
                if let it = item(line) { b.lines[i] = it.content }
                continue
            }
            count += 1
            let marker = style == .bullet ? "-" : "\(count)."
            if var it = item(line) {
                if !matches(it) { it.marker = marker }
                b.lines[i] = it.line
            } else {
                let space = String(line.prefix { $0 == " " || $0 == "\t" })
                b.lines[i] = space + marker + " " + line.dropFirst(space.count)
            }
        }
        return b.edit()
    }

    private static func outdented(_ item: Item) -> Item {
        var it = item
        if it.indent.hasPrefix("\t") {
            it.indent.removeFirst()
        } else {
            var left = 4
            while left > 0, it.indent.hasPrefix(" ") { it.indent.removeFirst(); left -= 1 }
            if left > 0, it.indent.hasPrefix("\t") { it.indent.removeFirst() }
        }
        return it
    }

    /// Puts numbered items back in order. The first item of an outer list keeps its number, so a
    /// list can start anywhere; a nested list starts at 1. Plain text between items ends a list.
    static func renumbered(_ lines: [String]) -> [String] {
        var levels: [(depth: Int, number: Int?, delimiter: Character)] = []
        return lines.map { line in
            guard var it = item(line) else {
                if line.first != " ", line.first != "\t" { levels = [] }
                return line
            }
            while let last = levels.last, last.depth > it.depth { levels.removeLast() }
            if let n = it.number {
                var number = n
                if let last = levels.last, last.depth == it.depth {
                    if let previous = last.number, last.delimiter == it.delimiter { number = previous + 1 }
                } else if !levels.isEmpty {
                    number = 1
                }
                it.marker = "\(number)\(it.delimiter)"
            }
            if levels.last?.depth == it.depth { levels.removeLast() }
            levels.append((it.depth, it.number, it.delimiter))
            return it.line
        }
    }

    /// The lines around the selection, up to the nearest blank line or heading, and where the
    /// selection sits in them. Positions are kept as distances from the end of a line, because
    /// only the start of a line (its indent and marker) ever changes.
    private struct Block {
        var lines: [String]
        let first: Int, last: Int      // lines the selection touches
        let start: Int, end: Int       // selection offsets within those lines
        private let original: String
        private let range: NSRange
        private var from: (line: Int, fromEnd: Int)
        private var to: (line: Int, fromEnd: Int)
        private let wholeLines: Bool

        init?(_ text: String, _ selection: NSRange) {
            let ns = text as NSString
            guard selection.location != NSNotFound, NSMaxRange(selection) <= ns.length else { return nil }
            func line(at location: Int) -> NSRange { // without its line break
                var s = 0, e = 0
                ns.getLineStart(&s, end: nil, contentsEnd: &e, for: NSRange(location: location, length: 0))
                return NSRange(location: s, length: e - s)
            }
            func open(_ r: NSRange) -> Bool {
                let l = ns.substring(with: r)
                return !l.hasPrefix("#") && !l.trimmingCharacters(in: .whitespaces).isEmpty
            }
            let top = line(at: selection.location)
            // A selection ending at the very start of a line doesn't include that line.
            var endLocation = NSMaxRange(selection)
            if selection.length > 0, endLocation > top.location, line(at: endLocation).location == endLocation { endLocation -= 1 }
            let bottom = line(at: endLocation)

            var ranges = [top]
            while ranges[0].location > 0 {
                let r = line(at: ranges[0].location - 1)
                guard open(r) else { break }
                ranges.insert(r, at: 0)
            }
            first = ranges.count - 1
            func after(_ r: NSRange) -> NSRange? {
                var e = 0
                ns.getLineStart(nil, end: &e, contentsEnd: nil, for: NSRange(location: r.location, length: 0))
                return e > NSMaxRange(r) ? line(at: e) : nil
            }
            while ranges[ranges.count - 1].location < bottom.location, let r = after(ranges[ranges.count - 1]) { ranges.append(r) }
            last = ranges.count - 1
            while let r = after(ranges[ranges.count - 1]), open(r) { ranges.append(r) }

            let all = ranges
            range = NSRange(location: all[0].location, length: NSMaxRange(all[all.count - 1]) - all[0].location)
            original = ns.substring(with: range)
            // Anything but plain line breaks (or an odd one inside a line) is left alone.
            lines = all.map { ns.substring(with: $0) }
            guard lines.joined(separator: "\n") == original else { return nil }
            start = selection.location - top.location
            end = min(endLocation, NSMaxRange(bottom)) - bottom.location
            from = (first, top.length - start)
            to = (last, bottom.length - end)
            wholeLines = selection.length > 0 && start == 0
        }

        mutating func caret(line: Int, fromEnd: Int) { from = (line, fromEnd); to = from }

        func edit() -> Edit {
            let new = MarkdownList.renumbered(lines)
            func location(_ p: (line: Int, fromEnd: Int)) -> Int {
                let before = new[..<p.line].reduce(0) { $0 + ($1 as NSString).length + 1 }
                return range.location + before + max(0, (new[p.line] as NSString).length - p.fromEnd)
            }
            var a = location(from)
            if wholeLines { a = location((from.line, (new[from.line] as NSString).length)) }
            let b = max(a, location(to))

            // Replace only what differs, so undo and the cursor stay local.
            let old = original as NSString, text = new.joined(separator: "\n"), now = text as NSString
            var head = 0
            while head < min(old.length, now.length), old.character(at: head) == now.character(at: head) { head += 1 }
            var tail = 0
            while tail < min(old.length, now.length) - head,
                  old.character(at: old.length - 1 - tail) == now.character(at: now.length - 1 - tail) { tail += 1 }
            // Never split a character made of two halves (emoji).
            if head > 0, UTF16.isLeadSurrogate(old.character(at: head - 1)) { head -= 1 }
            if tail > 0, UTF16.isTrailSurrogate(old.character(at: old.length - tail)) { tail -= 1 }
            return Edit(range: NSRange(location: range.location + head, length: old.length - head - tail),
                        replacement: now.substring(with: NSRange(location: head, length: now.length - head - tail)),
                        selection: NSRange(location: a, length: b - a))
        }
    }
}
