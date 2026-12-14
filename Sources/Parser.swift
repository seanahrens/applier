import Foundation

/// A markdown heading line found in the document.
struct Heading {
    let level: Int
    let title: String
    /// Range of the heading line in UTF-16 units, without its line terminator.
    let lineRange: NSRange
}

/// One counted section: a question-level heading plus everything under it
/// (minus deeper subheadings) up to the next heading of the same or higher level.
struct Section: Identifiable, Equatable {
    let id: Int
    let title: String
    let headingRange: NSRange
    /// From the heading's start to wherever the section ends.
    let span: NSRange
    /// Position just after the last line of answer text (or the heading if empty).
    let answerEnd: Int
    let body: String
    let chars: Int
    let words: Int
    let charLimit: Int?
    let wordLimit: Int?
    /// Draft state: final if the answer has any non-draft text; otherwise !! = work in progress, ?? = needs review.
    let draft: Draft
    /// Every draft marker in the answer, for coloring.
    let markers: [Marker]
    /// Draft text left out of the count because the answer also has final text (shown dimmed).
    let excludedRanges: [NSRange]
    var markerRanges: [NSRange] { markers.map(\.range) }

    struct Marker: Equatable { let range: NSRange; let kind: Draft }
    /// The nearest shallower heading above this question (e.g. "# About you"), if any.
    let groupID: Int?
    let groupTitle: String?

    enum Draft { case final, review, wip }

    enum Progress { case empty, wip, review, overLimit, done }

    /// What the circle in the sidebar shows.
    var progress: Progress {
        switch draft {
        case .wip: return .wip
        case .review: return .review
        case .final:
            if chars == 0 { return .empty }
            return status == .over ? .overLimit : .done
        }
    }

    enum Status { case empty, ok, near, over }

    /// Fraction of the tightest limit used, if the heading names a limit.
    var ratio: Double? {
        var r: Double?
        if let l = charLimit, l > 0 { r = max(r ?? 0, Double(chars) / Double(l)) }
        if let l = wordLimit, l > 0 { r = max(r ?? 0, Double(words) / Double(l)) }
        return r
    }

    var status: Status {
        if chars == 0 { return .empty }
        guard let r = ratio else { return .ok }
        if r > 1 { return .over }
        if r >= 0.9 { return .near }
        return .ok
    }

    var charText: String {
        if let l = charLimit { return "\(chars) / \(l) chars" }
        return "\(chars) chars"
    }

    var wordText: String {
        if let l = wordLimit { return "\(words) / \(l) words" }
        return "\(words) words"
    }

    /// The heading without its limit, e.g. "Why us? (500 chars)" -> "Why us?".
    var sidebarTitle: String {
        var t = title
        if let r = t.range(of: #"\s*[\(\[]?\s*(?:max\.?\s*|up to\s*)?\d[\d,]*\s*(?:characters?|chars?|words?)\s*(?:max\.?)?\s*[\)\]]?"#,
                           options: [.regularExpression, .caseInsensitive]) {
            t.removeSubrange(r)
        }
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// "141 / 1,400 C" (characters) or "54 / 150 W" (words), shown next to the progress bar.
    var shortCount: String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        func n(_ v: Int) -> String { f.string(from: NSNumber(value: v)) ?? "\(v)" }
        var parts: [String] = []
        if let l = charLimit { parts.append("\(n(chars)) / \(n(l)) C") }
        if let l = wordLimit { parts.append("\(n(words)) / \(n(l)) W") }
        return parts.joined(separator: " · ")
    }

    /// Counts are only shown for sections whose heading names a limit.
    var hasLimit: Bool { charLimit != nil || wordLimit != nil }

    /// Short label drawn next to the heading in the editor.
    var badgeText: String { shortCount }
}

struct ParsedDocument {
    var headings: [Heading] = []
    var sections: [Section] = []
    var questionLevel: Int?

    func section(containing location: Int) -> Section? {
        sections.last { $0.span.location <= location && location <= NSMaxRange($0.span) }
    }
}

enum Parser {
    /// The application's name: its first line of text (skipping blank lines and the
    /// template marker), with any leading #s removed. Documents are named after it.
    static func documentTitle(_ text: String) -> String? {
        var inFrontmatter = false, seenText = false
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false).prefix(60) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            // A "---" block at the top holds the template's links (name, application, info…).
            if line == "---", inFrontmatter || !seenText { inFrontmatter.toggle(); seenText = true; continue }
            if inFrontmatter || line.isEmpty || line.hasPrefix("<!--") { continue }
            let isHeading = line.hasPrefix("#")
            var title = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
            // Safe as a file name: no slashes, no colons (Finder shows them as slashes), no leading dot.
            title = title.replacingOccurrences(of: "/", with: "-")
                .replacingOccurrences(of: ": ", with: " - ")
                .replacingOccurrences(of: ":", with: "-")
            while title.hasPrefix(".") { title.removeFirst() }
            title = title.trimmingCharacters(in: .whitespaces)
            // A long first paragraph isn't a title.
            guard !title.isEmpty, isHeading || title.count <= 80 else { return nil }
            return title.count > 80 ? String(title.prefix(80)).trimmingCharacters(in: .whitespaces) + "…" : title
        }
        return nil
    }

    /// The "---" header at the top of a template (after any template marker):
    /// name, application, info and generated, as written.
    static func frontmatter(_ text: String) -> [String: String] {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).prefix(30)
            .map { $0.trimmingCharacters(in: .whitespaces) }.drop { $0.isEmpty || $0.hasPrefix("<!--") }
        guard lines.first == "---" else { return [:] }
        lines = lines.dropFirst()
        var out: [String: String] = [:]
        for l in lines {
            if l == "---" { return out }
            guard let c = l.firstIndex(of: ":") else { continue }
            out[l[..<c].trimmingCharacters(in: .whitespaces).lowercased()] = l[l.index(after: c)...].trimmingCharacters(in: .whitespaces)
        }
        return [:]
    }

    /// Returns (level, title) if the line is an ATX markdown heading.
    static func headingInfo(_ line: String) -> (Int, String)? {
        var rest = Substring(line)
        var spaces = 0
        while rest.first == " " { rest = rest.dropFirst(); spaces += 1 }
        if spaces > 3 { return nil }
        var level = 0
        while rest.first == "#" { level += 1; rest = rest.dropFirst() }
        guard (1...6).contains(level) else { return nil }
        if let c = rest.first, c != " ", c != "\t" { return nil }
        var title = rest.trimmingCharacters(in: .whitespaces)
        if title.allSatisfy({ $0 == "#" }) {
            title = ""
        } else if let r = title.range(of: #"\s+#+$"#, options: .regularExpression) {
            title.removeSubrange(r)
        }
        return (level, title)
    }

    /// mode 0 = auto; 1...6 = that heading level marks a question.
    static func questionLevel(_ headings: [Heading], mode: Int, text: NSString? = nil) -> Int? {
        if mode > 0 { return mode }
        guard var minLevel = headings.map(\.level).min() else { return nil }
        // Group headings: if every heading at the top level is immediately followed
        // (only blank lines between) by a heading exactly one level deeper, they are
        // containers like "# About you" and the questions live one level down.
        if let text {
            while true {
                let idx = headings.indices.filter { headings[$0].level == minLevel }
                func isContainer(_ i: Int) -> Bool {
                    // Deeper "### help" headings may sit between a group and its first question.
                    guard let j = headings.indices.first(where: { $0 > i && headings[$0].level <= minLevel + 1 }),
                          headings[j].level == minLevel + 1 else { return false }
                    let from = NSMaxRange(headings[i].lineRange)
                    let between = text.substring(with: NSRange(location: from,
                                                               length: headings[j].lineRange.location - from))
                    return between.split(separator: "\n").allSatisfy {
                        let l = $0.trimmingCharacters(in: .whitespaces)
                        return l.isEmpty || headingInfo(l).map { $0.0 > minLevel + 1 } == true
                    }
                }
                // A title heading at the very top (e.g. "# My Application" plus some notes)
                // doesn't stop the rest from being treated as containers.
                let others = idx.filter { !isContainer($0) }
                let containers = idx.count - others.count
                // Real groups hold several questions. If every one holds a single heading,
                // these are questions each with a "### help" line, not groups.
                func children(_ i: Int) -> Int {
                    headings[(i + 1)...].prefix { $0.level > minLevel }.filter { $0.level == minLevel + 1 }.count
                }
                let grouping = idx.contains { isContainer($0) && children($0) >= 2 }
                if containers > 0, grouping, others.isEmpty || others == [0] { minLevel += 1 } else { break }
            }
        }
        // A single top heading at the very start followed by deeper headings is
        // treated as a document title; the next level down holds the questions.
        let atMin = headings.filter { $0.level == minLevel }.count
        if atMin == 1, headings.first?.level == minLevel,
           let next = headings.dropFirst().map(\.level).min(), next > minLevel {
            return next
        }
        return minLevel
    }

    static let draftMarkers: [(String, Section.Draft)] = [("!!", .wip), ("??", .review)]

    private static let charRegex = try! NSRegularExpression(
        pattern: #"(\d[\d,]*)\s*(?:characters?|chars?)\b"#, options: .caseInsensitive)
    private static let wordRegex = try! NSRegularExpression(
        pattern: #"(\d[\d,]*)\s*words?\b"#, options: .caseInsensitive)

    private static func number(_ re: NSRegularExpression, in s: String) -> Int? {
        guard let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let r = Range(m.range(at: 1), in: s) else { return nil }
        return Int(s[r].replacingOccurrences(of: ",", with: ""))
    }

    static func parse(_ text: String, mode: Int) -> ParsedDocument {
        let ns = text as NSString

        struct Line { let range: NSRange; let content: String; let heading: (Int, String)? }
        var lines: [Line] = []
        var i = 0
        var inFence = false
        var fenceMarker = ""
        while i < ns.length {
            let full = ns.lineRange(for: NSRange(location: i, length: 0))
            var end = NSMaxRange(full)
            while end > full.location {
                let c = ns.character(at: end - 1)
                if c == 10 || c == 13 { end -= 1 } else { break }
            }
            let range = NSRange(location: full.location, length: end - full.location)
            let content = ns.substring(with: range)
            let trimmed = content.trimmingCharacters(in: .whitespaces)
            var heading: (Int, String)?
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let marker = String(trimmed.prefix(3))
                if !inFence { inFence = true; fenceMarker = marker }
                else if marker == fenceMarker { inFence = false }
            } else if !inFence {
                heading = headingInfo(content)
            }
            lines.append(Line(range: range, content: content, heading: heading))
            i = max(NSMaxRange(full), i + 1)
        }

        var doc = ParsedDocument()
        doc.headings = lines.compactMap { l in
            l.heading.map { Heading(level: $0.0, title: $0.1, lineRange: l.range) }
        }
        guard let q = questionLevel(doc.headings, mode: mode, text: ns) else { return doc }
        doc.questionLevel = q

        struct Builder {
            let heading: Heading
            var bodyLines: [String] = []
            var lineRanges: [NSRange] = []
            var answerEnd: Int
            let group: (id: Int, title: String)?
        }
        var group: (id: Int, title: String)?
        var groupCounter = 0
        var current: Builder?
        var nextID = 0

        func finish(_ b: Builder, endLocation: Int) {
            // Draft text: a line starting with !! or ?? opens a draft block, which runs until a
            // line ends with the same marker (or to the end of the answer). If the answer has any
            // text outside draft blocks, only that final text is counted; otherwise the draft is.
            var finalLines: [String] = []
            var draftLines: [String] = []
            var draftLineRanges: [NSRange] = []
            var markers: [Section.Marker] = []
            var open: (marker: String, kind: Section.Draft)?
            var sawWIP = false, sawReview = false

            for (raw, range) in zip(b.bodyLines, b.lineRanges) {
                var line = raw
                let lead = (raw.prefix { $0 == " " || $0 == "\t" } as Substring).utf16.count
                var contentStart = range.location + lead
                if open == nil {
                    let trimmed = raw.drop { $0 == " " || $0 == "\t" }
                    if let (m, kind) = draftMarkers.first(where: { trimmed.hasPrefix($0.0) }) {
                        open = (m, kind)
                        if kind == .wip { sawWIP = true } else { sawReview = true }
                        let mLen = (m as NSString).length
                        markers.append(.init(range: NSRange(location: contentStart, length: mLen), kind: kind))
                        line = String(trimmed.dropFirst(m.count))
                        contentStart += mLen
                    } else {
                        finalLines.append(raw)
                        continue
                    }
                }
                guard let (m, kind) = open else { continue }
                // Closing marker at the end of this line?
                let tail = line.reversed().prefix { $0 == " " || $0 == "\t" }.count
                let body = line.dropLast(tail)
                let mLen = (m as NSString).length
                let closeLoc = NSMaxRange(range) - tail - mLen
                if body.hasSuffix(m), closeLoc >= contentStart {
                    markers.append(.init(range: NSRange(location: closeLoc, length: mLen), kind: kind))
                    line = String(body.dropLast(m.count))
                    open = nil
                }
                draftLines.append(line)
                draftLineRanges.append(range)
            }

            func clean(_ ls: [String]) -> String {
                ls.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let finalText = clean(finalLines)
            let draftText = clean(draftLines)
            let body = finalText.isEmpty ? draftText : finalText
            let excluded = finalText.isEmpty ? [] : draftLineRanges.filter { $0.length > 0 }
            // Any final text makes the answer final (green); otherwise the draft markers decide.
            let draft: Section.Draft = !finalText.isEmpty ? .final : (sawWIP ? .wip : (sawReview ? .review : .final))

            let start = b.heading.lineRange.location
            doc.sections.append(Section(
                id: nextID,
                title: b.heading.title,
                headingRange: b.heading.lineRange,
                span: NSRange(location: start, length: max(0, endLocation - start)),
                answerEnd: b.answerEnd,
                body: body,
                chars: body.count,
                words: body.split(whereSeparator: { $0.isWhitespace }).count,
                charLimit: number(charRegex, in: b.heading.title),
                wordLimit: number(wordRegex, in: b.heading.title),
                draft: draft,
                markers: markers,
                excludedRanges: excluded,
                groupID: b.group?.id,
                groupTitle: b.group?.title))
            nextID += 1
        }

        for line in lines {
            if let (level, title) = line.heading {
                if level <= q {
                    if let b = current { finish(b, endLocation: line.range.location) }
                    if level < q {
                        group = (groupCounter, title)
                        groupCounter += 1
                    }
                    current = level == q
                        ? Builder(heading: Heading(level: level, title: title, lineRange: line.range),
                                  answerEnd: NSMaxRange(line.range), group: group)
                        : nil
                }
                // Deeper headings are subheadings: never counted.
                continue
            }
            if current != nil {
                current!.bodyLines.append(line.content)
                current!.lineRanges.append(line.range)
                if !line.content.trimmingCharacters(in: .whitespaces).isEmpty {
                    current!.answerEnd = NSMaxRange(line.range)
                }
            }
        }
        if let b = current { finish(b, endLocation: ns.length) }
        return doc
    }
}

// MARK: - Text for printing

extension Parser {
    /// The document without the template marker line or the template's "---" header at the top.
    static func printable(_ text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        if TemplateMarker.find(in: text) != nil, !lines.isEmpty { lines.removeFirst() }
        if let start = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }),
           lines[start].trimmingCharacters(in: .whitespaces) == "---",
           let end = lines[(start + 1)...].firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
            lines.removeSubrange(start...end)
        }
        while let f = lines.first, f.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeFirst() }
        return lines.joined(separator: "\n")
    }

    /// Removes draft text (?? … ?? and !! … !!), the same blocks the counter treats as drafts:
    /// a line in an answer starting with the marker begins one, and it runs to a line ending
    /// with the same marker, or to the end of the answer. Counts then cover only what's printed.
    static func withoutDrafts(_ text: String, mode: Int) -> String {
        let parsed = parse(text, mode: mode)
        let ns = text as NSString
        var drop: [NSRange] = []
        for s in parsed.sections {
            var open: String?
            var location = NSMaxRange(ns.lineRange(for: NSRange(location: s.headingRange.location, length: 0)))
            let end = NSMaxRange(s.span)
            while location < end {
                let full = ns.lineRange(for: NSRange(location: location, length: 0))
                location = NSMaxRange(full)
                // Subheadings aren't part of the answer: kept, and they don't end a draft.
                if parsed.headings.contains(where: { $0.lineRange.location == full.location }) { continue }
                let line = ns.substring(with: full).trimmingCharacters(in: .whitespacesAndNewlines)
                var rest = Substring(line)
                if open == nil {
                    guard let (m, _) = draftMarkers.first(where: { line.hasPrefix($0.0) }) else { continue }
                    open = m
                    rest = rest.dropFirst(m.count)
                }
                drop.append(full)
                if let m = open, rest.hasSuffix(m) { open = nil }
            }
        }
        let out = NSMutableString(string: text)
        for r in drop.reversed() { out.replaceCharacters(in: r, with: "") }
        // Don't leave tall gaps where drafts were.
        var result = out as String
        while result.contains("\n\n\n") { result = result.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        return result
    }
}
