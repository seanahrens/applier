import SwiftUI
import AppKit

/// File › Print…: the application typeset for paper, not a picture of the editor.
/// Headings are set as headings, the hidden template marker and the template's "---" header
/// are left out, and each question with a limit shows its count, so a printout (or a PDF
/// from the print panel) can be read over and checked away from the screen.
/// The print panel has a "Leave out draft text" box, on unless you turn it off.
struct PrintMenuItem: View {
    @FocusedValue(\.documentText) private var text
    @AppStorage("questionLevel") private var levelMode = 0

    var body: some View {
        Button("Print…") { if let t = text?.wrappedValue { PrintLayout.print(t, mode: levelMode) } }
            .keyboardShortcut("p", modifiers: .command)
            .disabled(text == nil)
    }
}

enum PrintLayout {
    @MainActor
    static func print(_ text: String, mode: Int) {
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        for edge in [\NSPrintInfo.leftMargin, \.rightMargin] { info[keyPath: edge] = 54 }
        for edge in [\NSPrintInfo.topMargin, \.bottomMargin] { info[keyPath: edge] = 54 }

        let width = info.paperSize.width - info.leftMargin - info.rightMargin
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100))
        view.isEditable = false
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        let options = PrintOptions(text: text, mode: mode, view: view)
        options.layout()

        let op = NSPrintOperation(view: view, printInfo: info)
        op.printPanel.addAccessoryController(options)
        op.jobTitle = Parser.documentTitle(text) ?? "Application"
        op.showsPrintPanel = true
        op.showsProgressPanel = true
        op.printPanel.options.formUnion([.showsPaperSize, .showsOrientation, .showsScaling])
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            op.run()
        }
    }

    /// The printable text: black on white whatever the app's appearance.
    static func attributed(_ text: String, mode: Int, omitDrafts: Bool) -> NSAttributedString {
        var clean = Parser.printable(text)
        if omitDrafts { clean = Parser.withoutDrafts(clean, mode: mode) }
        let parsed = Parser.parse(clean, mode: mode)
        let ns = clean as NSString
        let q = parsed.questionLevel
        let countsByHeading = Dictionary(parsed.sections.map { ($0.headingRange.location, $0) },
                                         uniquingKeysWith: { a, _ in a })
        let headingsByLine = Dictionary(parsed.headings.map { ($0.lineRange.location, $0) },
                                        uniquingKeysWith: { a, _ in a })

        let body = paragraph(spacingBefore: 0, spacingAfter: 4, lineHeight: 1.35)
        let bodyAttrs: [NSAttributedString.Key: Any] = [
            .font: AppFont.ns(10.5), .foregroundColor: NSColor.black, .paragraphStyle: body,
        ]
        let out = NSMutableAttributedString()
        var location = 0
        var first = true
        while location < ns.length {
            let lineRange = ns.lineRange(for: NSRange(location: location, length: 0))
            let line = ns.substring(with: lineRange)
            location = NSMaxRange(lineRange)

            guard let h = headingsByLine[lineRange.location] else {
                var attrs = bodyAttrs
                if let item = MarkdownList.item(line) {
                    attrs[.paragraphStyle] = ListStyle.paragraph(body, prefix: item.prefix, font: AppFont.ns(10.5))
                }
                out.append(NSAttributedString(string: line, attributes: attrs))
                first = false
                continue
            }
            // The application's own title, any group heading above the questions, the question
            // itself, and its subheadings each get their own size.
            let isQuestion = h.level == q
            let size: CGFloat, weight: NSFont.Weight, before: CGFloat
            switch q.map({ h.level - $0 }) ?? h.level - 1 {
            case ..<0: (size, weight, before) = (h.level == 1 ? 18 : 15, .bold, 18)
            case 0:    (size, weight, before) = (12.5, .bold, 14)
            default:   (size, weight, before) = (10.5, .bold, 6)
            }
            let style = paragraph(spacingBefore: first ? 0 : before, spacingAfter: 4, lineHeight: 1.2)
            let color = isQuestion || h.level < (q ?? 2) ? NSColor.black : NSColor.darkGray
            let newline = line.hasSuffix("\n") ? "\n" : ""
            out.append(NSAttributedString(string: h.title, attributes: [
                .font: AppFont.ns(size, weight), .foregroundColor: color, .paragraphStyle: style,
            ]))
            if isQuestion, let s = countsByHeading[lineRange.location], s.hasLimit {
                let mark = s.status == .over ? "  (over the limit)" : ""
                var parts: [String] = []
                if s.charLimit != nil { parts.append(s.charText) }
                if s.wordLimit != nil { parts.append(s.wordText) }
                out.append(NSAttributedString(string: "\u{2028}" + parts.joined(separator: " · ") + mark, attributes: [
                    .font: AppFont.ns(8.5), .foregroundColor: s.status == .over ? NSColor.systemRed : NSColor.gray,
                    .paragraphStyle: style,
                ]))
            }
            out.append(NSAttributedString(string: newline, attributes: [.paragraphStyle: style]))
            first = false
        }
        return out
    }

    private static func paragraph(spacingBefore: CGFloat, spacingAfter: CGFloat, lineHeight: CGFloat) -> NSMutableParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.paragraphSpacingBefore = spacingBefore
        p.paragraphSpacing = spacingAfter
        p.lineHeightMultiple = lineHeight
        return p
    }
}

/// The print panel's extra settings. Changing one relays out the pages, and the preview follows.
final class PrintOptions: NSViewController, NSPrintPanelAccessorizing {
    private static let omitDraftsKey = "PrintOmitDrafts"
    private let text: String
    private let mode: Int
    private weak var textView: NSTextView?

    @objc dynamic var omitDrafts: Bool {
        didSet {
            UserDefaults.standard.set(omitDrafts, forKey: Self.omitDraftsKey)
            layout()
        }
    }

    init(text: String, mode: Int, view: NSTextView) {
        self.text = text
        self.mode = mode
        self.textView = view
        omitDrafts = UserDefaults.standard.object(forKey: Self.omitDraftsKey) as? Bool ?? true
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func layout() {
        guard let textView else { return }
        textView.textStorage?.setAttributedString(PrintLayout.attributed(text, mode: mode, omitDrafts: omitDrafts))
        textView.sizeToFit()
    }

    override func loadView() {
        let box = NSButton(checkboxWithTitle: "Leave out draft text (?? and !!)", target: self, action: #selector(toggle(_:)))
        box.state = omitDrafts ? .on : .off
        box.toolTip = "Skip text wrapped in ?? or !!, so only your final answers are printed."
        let stack = NSStackView(views: [box])
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 20, bottom: 8, right: 20)
        stack.alignment = .leading
        view = stack
    }

    @objc private func toggle(_ sender: NSButton) { omitDrafts = sender.state == .on }

    func localizedSummaryItems() -> [[NSPrintPanel.AccessorySummaryKey: String]] {
        [[.itemName: "Draft text", .itemDescription: omitDrafts ? "Left out" : "Included"]]
    }

    func keyPathsForValuesAffectingPreview() -> Set<String> { ["omitDrafts"] }
}
