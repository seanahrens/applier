import SwiftUI
import AppKit

/// Edit › Find: opens and drives the editor's built-in find bar (find, find all, replace, replace all).
/// SwiftUI doesn't add these menu items itself, so without them ⌘F does nothing.
/// The items stay enabled and look for the editor when used: SwiftUI's focused values, which
/// would grey them out with no document open, don't always update when a document opens.
struct FindCommands: Commands {
    var body: some Commands {
        CommandGroup(after: .pasteboard) {
            Menu("Find") {
                item("Find…", .showFindInterface, "f")
                item("Find and Replace…", .showReplaceInterface, "f", [.command, .option])
                item("Find All", .selectAll, "f", [.command, .shift])
                Divider()
                item("Find Next", .nextMatch, "g")
                item("Find Previous", .previousMatch, "g", [.command, .shift])
                item("Use Selection for Find", .setSearchString, "e")
            }
        }
    }

    private func item(_ title: String, _ action: NSTextFinder.Action,
                      _ key: KeyEquivalent, _ modifiers: EventModifiers = .command) -> some View {
        Button(title) { EditorFind.perform(action) }
            .keyboardShortcut(key, modifiers: modifiers)
    }
}

enum EditorFind {
    /// Posted with the window when a menu command is about to use its editor, so an old version
    /// being previewed gets out of the way.
    static let willUseEditor = Notification.Name("ApplierWillUseEditor")

    /// Sent straight to the front document's editor, so it works wherever the focus is
    /// (the side panel, the find bar itself).
    @MainActor
    static func perform(_ action: NSTextFinder.Action) {
        guard let editor = use() else { return }
        // With nothing searched for yet, ask what to find.
        let sender = item(action)
        let ready = editor.validateUserInterfaceItem(sender)
        editor.performTextFinderAction(ready ? sender : item(.showFindInterface))
    }

    /// The editor in the window you're working in.
    @MainActor
    static var front: CountingTextView? {
        (NSApp.keyWindow ?? NSApp.mainWindow)?.contentView.flatMap { editor(in: $0) }
    }

    /// The front editor, uncovered and ready for a menu command. Beeps if there isn't one.
    @MainActor
    static func use() -> CountingTextView? {
        guard let editor = front else { NSSound.beep(); return nil }
        NotificationCenter.default.post(name: willUseEditor, object: editor.window)
        return editor
    }

    private static func item(_ action: NSTextFinder.Action) -> NSMenuItem {
        let i = NSMenuItem(title: "", action: #selector(NSTextView.performTextFinderAction(_:)), keyEquivalent: "")
        i.tag = action.rawValue
        return i
    }

    static func editor(in view: NSView) -> CountingTextView? {
        if let tv = view as? CountingTextView { return tv }
        for sub in view.subviews { if let tv = editor(in: sub) { return tv } }
        return nil
    }
}

extension CountingTextView {
    /// ⌃F does the same as ⌘F, for hands used to Windows.
    static func isControlF(_ event: NSEvent) -> Bool {
        event.type == .keyDown && event.charactersIgnoringModifiers?.lowercased() == "f"
            && event.modifierFlags.intersection([.command, .control, .option, .shift]) == .control
    }
}
