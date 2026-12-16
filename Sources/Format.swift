import SwiftUI
import AppKit

/// How list lines are laid out, on screen and on paper.
enum ListStyle {
    static let tab: CGFloat = 28

    /// The same paragraph with its wrapped lines starting where the item's text does.
    static func paragraph(_ base: NSParagraphStyle, prefix: String, font: NSFont) -> NSParagraphStyle {
        let p = (base.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
        p.tabStops = []
        p.defaultTabInterval = tab
        var x: CGFloat = 0
        var run = ""
        func flush() { x += (run as NSString).size(withAttributes: [.font: font]).width; run = "" }
        for c in prefix {
            if c == "\t" { flush(); x = (floor(x / tab) + 1) * tab } else { run.append(c) }
        }
        flush()
        p.headIndent = x
        return p
    }
}

/// The editor's text size, the same in every window. Printing isn't affected.
enum TextSize {
    static let key = "textScale"
    static let steps: [Double] = [0.8, 0.9, 1, 1.15, 1.3, 1.5, 1.75, 2]
    static func larger(_ s: Double) -> Double { steps.first { $0 > s + 0.001 } ?? s }
    static func smaller(_ s: Double) -> Double { steps.last { $0 < s - 0.001 } ?? s }
}

/// The Format menu (lists) and text size in the View menu.
struct FormatCommands: Commands {
    @AppStorage(TextSize.key) private var scale = 1.0

    var body: some Commands {
        CommandMenu("Format") {
            Button("Numbered List") { EditorFind.use()?.toggleList(.numbered) }
                .keyboardShortcut("7", modifiers: [.command, .shift])
            Button("Bulleted List") { EditorFind.use()?.toggleList(.bullet) }
                .keyboardShortcut("8", modifiers: [.command, .shift])
            Divider()
            Button("Indent List Item") { EditorFind.use()?.changeListIndent(outward: false) }
                .keyboardShortcut("]", modifiers: .command)
            Button("Outdent List Item") { EditorFind.use()?.changeListIndent(outward: true) }
                .keyboardShortcut("[", modifiers: .command)
        }
        CommandGroup(before: .toolbar) {
            Button("Larger Text") { scale = TextSize.larger(scale) }
                .keyboardShortcut("+", modifiers: .command)
            Button("Smaller Text") { scale = TextSize.smaller(scale) }
                .keyboardShortcut("-", modifiers: .command)
            Button("Actual Size") { scale = 1 }
                .keyboardShortcut("0", modifiers: .command)
            Divider()
        }
    }
}
