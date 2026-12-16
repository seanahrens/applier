import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Font

/// Merriweather, bundled in Contents/Resources/Fonts (see ATSApplicationFontsPath in Info.plist).
enum AppFont {
    static let family = "Merriweather"

    static func ns(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        let descriptor = NSFontDescriptor(fontAttributes: [
            .family: family,
            .traits: [NSFontDescriptor.TraitKey.weight: weight],
        ])
        if let font = NSFont(descriptor: descriptor, size: size), font.familyName == family { return font }
        return .systemFont(ofSize: size, weight: weight)
    }

    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom(family, size: size).weight(weight)
    }
}

// MARK: - Document

extension UTType {
    static let markdownDoc = UTType(importedAs: "net.daringfireball.markdown", conformingTo: .plainText)
}

struct MarkdownDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.markdownDoc, .plainText] }
    static var writableContentTypes: [UTType] { [.markdownDoc] }

    var text: String

    init(text: String = "") { self.text = text }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        text = String(decoding: data, as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

// MARK: - App

/// Saves edited documents when the app goes to the background or quits,
/// on top of the save that runs shortly after each edit.
final class AppDelegate: NSObject, NSApplicationDelegate {
    static func save(_ doc: NSDocument) {
        // Untitled documents have nowhere to go yet; File > Save asks for a place.
        guard doc.fileURL != nil else { return }
        DebugLog.shared.add("autosave \(doc.fileURL?.lastPathComponent ?? "-")")
        doc.save(nil)
        rememberFolder(of: doc.fileURL)
    }

    /// Posted when the app goes to the background or quits: editors with unsaved typing save right away.
    static let flushNotification = Notification.Name("ApplierFlushSaves")

    // MARK: Open/Save panels start in the folder of the last file you worked on.
    private static let lastFolderKey = "LastDocumentFolder"

    static func rememberFolder(of url: URL?) {
        guard let url, url.isFileURL else { return }
        let dir = url.deletingLastPathComponent().path
        UserDefaults.standard.set(dir, forKey: lastFolderKey)
        // The key AppKit's open and save panels read for their starting folder.
        UserDefaults.standard.set((dir as NSString).abbreviatingWithTildeInPath, forKey: "NSNavLastRootDirectory")
    }

    /// The welcome window replaces the launch-time Open panel and blank window.
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // applier://add-pack?source=… links (handled here so SwiftUI doesn't open a window for them).
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleURLEvent(_:reply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
        UserDefaults.standard.set(false, forKey: "NSShowAppCentricOpenPanelInsteadOfUntitledFile")
        DebugLog.installClickMonitor()
        if let dir = UserDefaults.standard.string(forKey: Self.lastFolderKey),
           FileManager.default.fileExists(atPath: dir) {
            UserDefaults.standard.set((dir as NSString).abbreviatingWithTildeInPath, forKey: "NSNavLastRootDirectory")
        }
        // Whenever a document window comes to the front, remember its folder.
        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { note in
            guard let window = note.object as? NSWindow,
                  let doc = NSDocumentController.shared.document(for: window) else { return }
            Self.rememberFolder(of: doc.fileURL)
            History.snapshotFile(at: doc.fileURL) // the file as it was when you opened it
        }
    }

    @objc func handleURLEvent(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let s = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: s) else { return }
        if TemplateLibrary.linkSchemes.contains(url.scheme?.lowercased() ?? ""), url.host == "update-ready" {
            Task { @MainActor in self.askToRestartForUpdate() }
            return
        }
        Task { @MainActor in TemplateLibrary.shared.handle(link: url) }
    }

    // MARK: Updates installed by install.sh

    /// install.sh leaves this file when you choose Restart Now, so it reopens Applier after updating.
    static var restartFlag: URL { History.supportFolder.appendingPathComponent("restart-requested") }
    private var askingToRestart = false

    /// A newer build is waiting: ask instead of quitting mid-sentence.
    @MainActor func askToRestartForUpdate() {
        guard !askingToRestart else { return }
        askingToRestart = true
        defer { askingToRestart = false }
        NSApp.requestUserAttention(.informationalRequest)
        let a = NSAlert()
        a.messageText = "A new version of Applier is ready"
        a.informativeText = "Restart now to start using it. Your writing is saved first, then Applier reopens.\n\nOr choose Later: the update installs the next time you quit Applier."
        a.addButton(withTitle: "Later")        // default, so a stray Return while typing is harmless
        a.addButton(withTitle: "Restart Now")
        guard a.runModal() == .alertSecondButtonReturn else { return }
        try? FileManager.default.createDirectory(at: History.supportFolder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: Self.restartFlag.path, contents: nil)
        NSApp.terminate(nil)
    }

    private var updateTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            let lib = TemplateLibrary.shared
            lib.seedEdition()
            // Right after an app update, check packs now rather than waiting out the interval.
            await lib.checkForUpdates(force: TemplateLibrary.isFirstRunOfThisVersion)
        }
        // Closing the last window brings back the welcome window, so the app is never
        // left running with nothing on screen. (Quitting exits before the delay ends.)
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            guard let closing = note.object as? NSWindow,
                  NSDocumentController.shared.document(for: closing) != nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                let open = NSApp.windows.contains { $0 !== closing && $0.isVisible && !($0 is NSPanel) && $0.canBecomeMain }
                if !open { TemplateLibrary.showWelcome() }
            }
        }
        updateTimer = Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { _ in
            Task { @MainActor in await TemplateLibrary.shared.checkForUpdates() }
        }
        MainActor.assumeIsolated { Updater.shared.start() }
    }

    func applicationWillResignActive(_ notification: Notification) {
        NotificationCenter.default.post(name: Self.flushNotification, object: nil)
    }
    func applicationWillTerminate(_ notification: Notification) {
        NotificationCenter.default.post(name: Self.flushNotification, object: nil)
        MainActor.assumeIsolated { Updater.shared.installStaged() } // an update you chose to install later
        Updater.renameOldBundle()
    }
}

@main
struct ApplierApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        DocumentGroup(newDocument: MarkdownDocument()) { file in
            ContentView(document: file.$document, fileURL: file.fileURL)
        }
        .defaultSize(width: 1000, height: 720)
        .commands {
            HistoryCommands()
            FindCommands()
            FormatCommands()
            CommandGroup(after: .saveItem) { SaveAsTemplateMenuItem() }
            CommandGroup(replacing: .printItem) { PrintMenuItem() }
            CommandGroup(after: .appInfo) { CheckForUpdatesMenuItem() }
            CommandGroup(replacing: .help) {
                HelpMenuItem()
            }
            CommandGroup(after: .help) {
                Button("Report Cursor Bug") { DebugLog.reportBug() }
                    .keyboardShortcut("b", modifiers: [.command, .shift])
            }
        }

        Window("Applier Help", id: "help") {
            HelpView()
        }
        .defaultSize(width: 860, height: 600)

        // Shown at launch instead of an Open panel (documents must stay the first scene).
        Window("Welcome to Applier", id: "welcome") {
            WelcomeView()
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .defaultPosition(.center)
        .defaultLaunchBehavior(.presented)
        .commands {
            CommandGroup(after: .newItem) {
                WelcomeMenuItem()
            }
        }
    }
}

// MARK: - Main view

struct ContentView: View {
    @Binding var document: MarkdownDocument
    let fileURL: URL?
    @AppStorage("questionLevel") private var levelMode = 0
    @AppStorage("showSections") private var showInspector = true
    @AppStorage(TextSize.key) private var textScale = 1.0
    @State private var jumpTo: Int?
    @State private var cursor = 0
    /// The question you're on: the one under the editor's reading line while you scroll,
    /// or the one holding the cursor while you type. The side panel highlights and follows it.
    @State private var focusSection: Int?
    @State private var panelMode: PanelMode = .sections
    @StateObject private var history = HistoryStore()
    @State private var preview: Snapshot?
    @State private var restoreText: String?
    @ObservedObject private var library = TemplateLibrary.shared
    @State private var showTemplateChanges = false
    @State private var window: NSWindow?
    @State private var lastTitle: String?
    @State private var copied = false
    @State private var renameWork: DispatchWorkItem?
    @Environment(\.openWindow) private var openWindow

    private let placeholder = """
    # Why do you want this role? (1000 chars)
    ### Subheadings like this one aren't counted
    Write your answer here. Everything until the next heading is counted live.

    # Next question (150 words)
    """

    var body: some View {
        let parsed = Parser.parse(document.text, mode: levelMode)
        let templateUpdate = newerTemplate()
        EditorView(text: $document.text, levelMode: levelMode, scale: textScale, jumpTo: $jumpTo, cursor: $cursor,
                   focusSection: $focusSection, restoreText: $restoreText)
            .safeAreaInset(edge: .top, spacing: 0) {
                if let (marker, item) = templateUpdate, preview == nil {
                    TemplateUpdateBanner(item: item, onShow: { showTemplateChanges = true },
                                         onReviewed: { markReviewed(marker, item) })
                }
            }
            .sheet(isPresented: $showTemplateChanges) {
                if let (marker, item) = templateUpdate {
                    TemplateChangesSheet(document: document.text, item: item,
                                         onReviewed: { markReviewed(marker, item); showTemplateChanges = false },
                                         onClose: { showTemplateChanges = false })
                }
            }
            .focusedSceneValue(\.documentText, $document.text)
            .overlay {
                if let snap = preview {
                    VersionPreview(snapshot: snap, text: history.text(of: snap),
                                   onRestore: { restore(snap) },
                                   onClose: { preview = nil })
                }
            }
            .overlay(alignment: .topLeading) {
                if document.text.isEmpty && preview == nil {
                    Text(placeholder)
                        .font(AppFont.ui(15 * textScale))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, EditorView.inset.width + 5)
                        .padding(.top, EditorView.inset.height)
                        .allowsHitTesting(false)
                }
            }
            .frame(minWidth: 420, minHeight: 300)
            .font(AppFont.ui(13))
            .inspector(isPresented: $showInspector) {
                VStack(spacing: 0) {
                    Picker("Panel", selection: $panelMode) {
                        Text("Sections").tag(PanelMode.sections)
                        Text("History").tag(PanelMode.history)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    Divider()
                    // The content always fills the rest of the panel, so the switch above stays
                    // pinned at the top even when there's nothing to show yet.
                    Group {
                        switch panelMode {
                        case .sections:
                            SectionListView(parsed: parsed, cursor: cursor, focusSection: focusSection, jumpTo: $jumpTo, fileURL: fileURL)
                        case .history:
                            HistoryPanel(store: history, preview: $preview,
                                         currentLength: document.text.count, hasFile: fileURL != nil)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .inspectorColumnWidth(min: 220, ideal: 290, max: 440)
            }
            .focusedSceneValue(\.panelMode, $panelMode)
            .onReceive(NotificationCenter.default.publisher(for: EditorFind.willUseEditor)) { note in
                if let w = note.object as? NSWindow, w === window { preview = nil }
            }
            .background(WindowAccessor(window: $window))
            .onAppear { history.documentURL = fileURL }
            .onChange(of: document.text) { _, _ in nameFromTitle(); scheduleRename() }
            .onChange(of: window) { _, _ in nameFromTitle() }
            .onChange(of: fileURL) { _, url in history.documentURL = url }
            .onChange(of: panelMode) { _, mode in
                if mode == .history { showInspector = true; history.reload() } else { preview = nil }
            }
            .onChange(of: showInspector) { _, shown in if !shown { preview = nil } }
            .toolbar {
                if #available(macOS 26, *) {
                    ToolbarItem(placement: .navigation) { BrandPliers() }
                        .sharedBackgroundVisibility(.hidden)   // a mark, not a button: no glass capsule
                } else {
                    ToolbarItem(placement: .navigation) { BrandPliers() }
                }
                ToolbarItem {
                    Picker("Questions", selection: $levelMode) {
                        Text("Questions: Auto").tag(0)
                        ForEach(1...6, id: \.self) { n in
                            Text("Questions: " + String(repeating: "#", count: n)).tag(n)
                        }
                    }
                    .help("Which heading level marks a question. Deeper headings are subheadings and aren't counted.")
                }
                ToolbarItem {
                    Button { copyAll() } label: {
                        Label(copied ? "Copied" : "Copy All",
                              systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .help("Copy the whole application, ready to paste anywhere")
                }
                ToolbarItem {
                    Button { openWindow(id: "help") } label: {
                        Label("Help", systemImage: "questionmark.circle")
                    }
                    .help("How Applier works")
                }
                ToolbarItem {
                    Button { showInspector.toggle() } label: {
                        Label("Sections", systemImage: "sidebar.right")
                    }
                    .help("Show or hide the section counts")
                }
            }
    }
}

/// The horizontal pliers from the APPLIER wordmark, shown at the left of each document's toolbar.
struct BrandPliers: View {
    static let image: NSImage? = Bundle.main.url(forResource: "pliers", withExtension: "svg")
        .flatMap(NSImage.init(contentsOf:))
    var body: some View {
        if let image = Self.image {
            Image(nsImage: image).resizable().scaledToFit()
                .frame(height: 13)
                .padding(.horizontal, 6)
                .accessibilityLabel("Applier")
                .allowsHitTesting(false)
        }
    }
}

extension ContentView {
    /// The template this document came from, if a newer version has been installed since.
    func newerTemplate() -> (TemplateMarker, TemplateItem)? {
        guard let (m, _) = TemplateMarker.find(in: document.text),
              let item = library.current(for: m), let v = item.entry?.version, v > m.version else { return nil }
        return (m, item)
    }

    /// Records that you've seen the new version: bumps the version in the document's first line.
    /// A saved file is renamed to match its title line, a couple of seconds after you stop
    /// typing, so the name doesn't churn mid-word. Skipped if another file already has that name.
    func scheduleRename() {
        renameWork?.cancel()
        let work = DispatchWorkItem { renameToTitle() }
        renameWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    func renameToTitle() {
        guard let window, let doc = NSDocumentController.shared.document(for: window),
              let old = doc.fileURL, old.isFileURL,
              let title = Parser.documentTitle(document.text) else { return }
        let ext = old.pathExtension.isEmpty ? "md" : old.pathExtension
        let new = old.deletingLastPathComponent().appendingPathComponent(title).appendingPathExtension(ext)
        guard new.lastPathComponent != old.lastPathComponent else { return }
        let fm = FileManager.default
        if fm.fileExists(atPath: new.path) {
            // Allowed only when it's this same file (a change of capitals on a case-insensitive disk).
            let a = try? old.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
            let b = try? new.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
            guard let a, let b, a.isEqual(b) else { return }
        }
        Self.carryOver(from: old, to: new)
        doc.move(to: new) { error in
            DebugLog.shared.add("rename \(old.lastPathComponent) -> \(new.lastPathComponent): \(error.map { "\($0)" } ?? "ok")")
            guard error != nil else { return }
            DispatchQueue.main.async { Self.carryOver(from: new, to: old) } // undo
        }
    }

    /// Keeps a renamed file's save history and collapsed sections.
    static func carryOver(from old: URL, to new: URL) {
        let fm = FileManager.default
        let oldHistory = History.folder(for: old), newHistory = History.folder(for: new)
        if fm.fileExists(atPath: oldHistory.path), !fm.fileExists(atPath: newHistory.path) {
            try? fm.moveItem(at: oldHistory, to: newHistory)
        }
        let key = "CollapsedSections"
        if var all = UserDefaults.standard.dictionary(forKey: key) as? [String: [String]],
           let v = all.removeValue(forKey: old.resolvingSymlinksInPath().path) {
            all[new.resolvingSymlinksInPath().path] = v
            UserDefaults.standard.set(all, forKey: key)
        }
    }

    /// Copies the whole document, minus the hidden template marker line.
    func copyAll() {
        var text = document.text
        if let (_, range) = TemplateMarker.find(in: text) {
            let ns = text as NSString
            text = ns.replacingCharacters(in: ns.lineRange(for: range), with: "")
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        withAnimation { copied = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { withAnimation { copied = false } }
    }

    /// Until it's saved, a document is named after its title line, and the name follows edits.
    /// That name is also what the Save dialog suggests. Saved files are renamed instead (below).
    func nameFromTitle() {
        guard fileURL == nil, let window,
              let doc = NSDocumentController.shared.document(for: window), doc.fileURL == nil else { return }
        let title = Parser.documentTitle(document.text)
        guard title != lastTitle else { return }
        lastTitle = title
        doc.displayName = title
        doc.windowControllers.forEach { $0.synchronizeWindowTitleWithDocumentName() }
    }

    func markReviewed(_ marker: TemplateMarker, _ item: TemplateItem) {
        guard let (_, r) = TemplateMarker.find(in: document.text), let v = item.entry?.version else { return }
        let line = TemplateMarker(pack: marker.pack, template: marker.template, version: v).line
        restoreText = (document.text as NSString).replacingCharacters(in: r, with: line)
    }

    /// Puts an old version back. The current text goes into history first,
    /// and the change is a normal edit, so ⌘Z undoes it.
    func restore(_ snap: Snapshot) {
        History.snapshot(document.text, for: fileURL, force: true)
        restoreText = history.text(of: snap)
        preview = nil
        panelMode = .sections
    }
}

// MARK: - Sidebar

struct SectionListView: View {
    let parsed: ParsedDocument
    let cursor: Int
    /// The question you're on (see ContentView); highlighted, and kept in view.
    let focusSection: Int?
    @Binding var jumpTo: Int?
    let fileURL: URL?
    /// Groups the user has collapsed; everything starts expanded. Saved per file.
    @State private var collapsed: Set<String> = []
    /// Where each row and the list sit on screen, to tell whether a row is comfortably in view.
    /// A plain object so recording positions while scrolling doesn't redraw the list.
    @State private var frames = RowFrames()
    /// While the pointer is over the list, it holds still so it never moves under you.
    @State private var hovering = false

    final class RowFrames { var rows: [Int: CGRect] = [:]; var list: CGRect = .zero }

    /// Scrolls the list only if the focused row is outside the comfortable middle band,
    /// and then places it a third of the way down, clear of the pinned group header.
    private func follow(_ id: Int?, _ proxy: ScrollViewProxy) {
        guard let id, !hovering, !inBand(id) else { return }
        if frames.rows[id] == nil {
            proxy.scrollTo(id, anchor: UnitPoint(x: 0.5, y: 0.33))  // far away: go straight there
        } else {
            withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(id, anchor: UnitPoint(x: 0.5, y: 0.33)) }
        }
        settle(id, proxy, tries: 4)
    }

    /// The list guesses the height of rows it hasn't drawn yet, so a long jump can land
    /// short. Each pass draws more of them; a few quick passes put the row exactly in place
    /// (or the list at its end, for the last questions).
    private func settle(_ id: Int, _ proxy: ScrollViewProxy, tries: Int) {
        guard tries > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + (tries == 4 ? 0.3 : 0.1)) {
            guard !hovering, !inBand(id) else { return }
            let before = frames.rows[id]
            proxy.scrollTo(id, anchor: UnitPoint(x: 0.5, y: 0.33))
            DispatchQueue.main.async {
                if frames.rows[id] == nil || frames.rows[id] != before { settle(id, proxy, tries: tries - 1) } // stop once it no longer moves
            }
        }
    }

    private func inBand(_ id: Int) -> Bool {
        let list = frames.list
        guard let row = frames.rows[id], list.height > 0 else { return false }
        return row.minY >= list.minY + list.height * 0.15 && row.maxY <= list.minY + list.height * 0.8
    }

    private static let collapsedKey = "CollapsedSections"
    private var storageKey: String? { fileURL?.resolvingSymlinksInPath().path }

    private func loadCollapsed() {
        guard let k = storageKey,
              let all = UserDefaults.standard.dictionary(forKey: Self.collapsedKey) as? [String: [String]] else { return }
        collapsed = Set(all[k] ?? [])
    }

    private func saveCollapsed() {
        guard let k = storageKey else { return }
        var all = UserDefaults.standard.dictionary(forKey: Self.collapsedKey) as? [String: [String]] ?? [:]
        all[k] = collapsed.isEmpty ? nil : collapsed.sorted()
        UserDefaults.standard.set(all, forKey: Self.collapsedKey)
    }

    private struct Group { let key: String; let title: String?; var sections: [Section] }

    /// Consecutive questions under the same group heading, in document order.
    private func groups(_ sections: [Section]) -> [Group] {
        var out: [Group] = []
        var seen: [String: Int] = [:]
        for s in sections {
            let base = s.groupTitle.map { "g:" + $0 } ?? "none"
            if let last = out.last, s.groupID == last.sections.first?.groupID {
                out[out.count - 1].sections.append(s)
            } else {
                let n = seen[base, default: 0]
                seen[base] = n + 1
                out.append(Group(key: n == 0 ? base : "\(base)#\(n)", title: s.groupTitle, sections: [s]))
            }
        }
        return out
    }

    private func expandedBinding(_ key: String) -> Binding<Bool> {
        Binding(get: { !collapsed.contains(key) },
                set: {
                    if $0 { collapsed.remove(key) } else { collapsed.insert(key) }
                    saveCollapsed()
                })
    }

    @ViewBuilder
    private func rows(_ sections: [Section], current: Int?) -> some View {
        ForEach(sections) { s in
            Button {
                jumpTo = s.answerEnd
            } label: {
                SectionRow(section: s, isCurrent: s.id == current)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .id(s.id)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames.rows[s.id] = $0 }
            .listRowBackground(
                    s.id == current
                        ? RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.12))
                        : nil)
        }
    }

    var body: some View {
        let current = focusSection ?? parsed.section(containing: cursor)?.id
        VStack(spacing: 0) {
            if !parsed.sections.isEmpty {
                ProgressHeader(sections: parsed.sections)
                Divider()
            }
            if parsed.sections.isEmpty {
                ContentUnavailableView(
                    "No headings yet",
                    systemImage: "number",
                    description: Text("Start a line with # to add a question. Text below it is counted until the next heading. Put a limit in the heading, like (500 chars) or (150 words). Wrap an answer in ?? … ?? if it needs review, or !! … !! if it's a work in progress."))
                    .frame(maxHeight: .infinity) // keeps the footer at the bottom
            } else {
                ScrollViewReader { proxy in
                List {
                    ForEach(groups(parsed.sections), id: \.key) { g in
                        if let title = g.title {
                            SwiftUI.Section(isExpanded: expandedBinding(g.key)) {
                                rows(g.sections, current: current)
                            } header: {
                                VStack(alignment: .leading, spacing: 8) {
                                    Divider()
                                    HStack(alignment: .firstTextBaseline) {
                                        Text(title.isEmpty ? "Untitled" : title)
                                            .font(AppFont.ui(15, .heavy))
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        Text("\(g.sections.filter { $0.progress == .done }.count)/\(g.sections.count)")
                                            .font(AppFont.ui(12, .semibold).monospacedDigit())
                                            .foregroundStyle(.secondary)
                                            .padding(.trailing, 10)
                                    }
                                }
                                .padding(.top, 6)
                                .padding(.bottom, 8)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    withAnimation { expandedBinding(g.key).wrappedValue.toggle() }
                                }
                                .help("Click to collapse or expand")
                            }
                        } else {
                            rows(g.sections, current: current)
                        }
                    }
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
                // Follow the editor: as you scroll the document, the questions you're
                // looking at stay in view here.
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames.list = $0 }
                .onHover { inside in
                    hovering = inside
                    if !inside { follow(focusSection, proxy) } // catch up once you move away
                }
                .onChange(of: focusSection) { _, id in follow(id, proxy) }
                }
            }
            Divider()
            HStack {
                Text("\(parsed.sections.count) section\(parsed.sections.count == 1 ? "" : "s")")
                Spacer()
                let limited = parsed.sections.filter(\.hasLimit)
                let over = limited.filter { $0.status == .over }.count
                if !limited.isEmpty {
                    Text(over > 0 ? "\(over) over limit" : "\(limited.count) with limits")
                        .foregroundStyle(over > 0 ? .red : .secondary)
                }
            }
            .font(AppFont.ui(11))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .onAppear(perform: loadCollapsed)
        .onChange(of: fileURL) { _, _ in loadCollapsed() }
    }
}

struct ProgressHeader: View {
    let sections: [Section]

    var body: some View {
        let total = sections.count
        let count = { (p: Section.Progress) in sections.filter { $0.progress == p }.count }
        let done = count(.done)
        let fraction = total == 0 ? 0 : Double(done) / Double(total)
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text("Progress").font(AppFont.ui(14, .bold))
                Spacer()
                Text("\(Int((fraction * 100).rounded()))%")
                    .font(AppFont.ui(20, .bold).monospacedDigit())
            }
            ProgressView(value: fraction).tint(.green)
            HStack(spacing: 10) {
                legend(.done, "\(done) done")
                legend(.review, "\(count(.review)) review")
                legend(.wip, "\(count(.wip)) WIP")
                legend(.empty, "\(count(.empty)) empty")
                if count(.overLimit) > 0 { legend(.overLimit, "\(count(.overLimit)) over") }
            }
            .font(AppFont.ui(11))
            .foregroundStyle(.secondary)
        }
        .padding(12)
        .help("""
        Checked = answered, not over its limit, and not wrapped.
        Wrap an answer in ?? … ?? if it needs a final review (orange).
        Wrap it in !! … !! if it's a work in progress (red).
        """)
    }

    private func legend(_ p: Section.Progress, _ label: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: p.symbol)
                .fontWeight(p == .empty ? .regular : .bold)
                .foregroundStyle(p.color)
            Text(label).monospacedDigit()
        }
    }
}

extension Section.Progress {
    var symbol: String {
        switch self {
        case .empty: return "circle"
        case .wip, .review: return "circle"
        case .overLimit: return "exclamationmark.circle"
        case .done: return "checkmark.circle.fill"
        }
    }
    var color: Color {
        switch self {
        case .empty: return .secondary
        case .wip, .overLimit: return .red
        case .review: return .orange
        case .done: return .green
        }
    }
    var label: String {
        switch self {
        case .empty: return "No answer yet"
        case .wip: return "Work in progress"
        case .review: return "Needs final review"
        case .overLimit: return "Over the limit"
        case .done: return "Final"
        }
    }
}

extension Section.Status {
    var color: Color {
        switch self {
        case .empty: return .secondary
        case .ok: return .primary
        case .near: return .orange
        case .over: return .red
        }
    }
    var nsColor: NSColor {
        switch self {
        case .empty: return .tertiaryLabelColor
        case .ok: return .secondaryLabelColor
        case .near: return .systemOrange
        case .over: return .systemRed
        }
    }
}

struct SectionRow: View {
    let section: Section
    let isCurrent: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: section.progress.symbol)
                .font(.system(size: 15, weight: section.progress == .empty ? .regular : .bold))
                .foregroundStyle(section.progress.color)
                .help(section.progress.label)
                .padding(.top, 1)
            details
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                // The bold version is laid out (invisibly) in every row, so highlighting a
                // row can never make its title wrap differently and shift the list.
                let title = section.sidebarTitle.isEmpty ? "Untitled" : section.sidebarTitle
                Text(title)
                    .font(AppFont.ui(12, .semibold))
                    .lineLimit(3)
                    .hidden()
                    .overlay(alignment: .topLeading) {
                        Text(title)
                            .font(AppFont.ui(12, isCurrent ? .semibold : .regular))
                            .lineLimit(3)
                    }
                Spacer(minLength: 4)
            }
            if let r = section.ratio {
                HStack(spacing: 8) {
                    ProgressView(value: min(r, 1))
                        .tint(section.status == .ok || section.status == .empty ? .accentColor : section.status.color)
                    Text(section.shortCount)
                        .font(AppFont.ui(12).monospacedDigit())
                        .foregroundStyle(.primary)
                        .fixedSize()
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Editor

/// Plain-text NSTextView that draws a live count badge after each question heading.
final class CountingTextView: NSTextView {
    var sections: [Section] = [] {
        didSet { if sections != oldValue { needsDisplay = true } }
    }
    /// Group headings ("# About you") that get a divider line above them.
    var dividerRanges: [NSRange] = [] {
        didSet { if dividerRanges != oldValue { needsDisplay = true } }
    }
    static let dividerSpace: CGFloat = 28
    var textScale: CGFloat = 1

    // MARK: Debug logging for the sporadic "click doesn't move the cursor" bug.
    private(set) var isTrackingMouse = false
    private var keyPresses = 0

    override func keyDown(with event: NSEvent) {
        keyPresses += 1
        super.keyDown(with: event)
    }

    /// Reaches the editor wherever the focus is in its window; passed on as ⌘F so the menu handles it.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if Self.isControlF(event),
           let commandF = NSEvent.keyEvent(with: .keyDown, location: event.locationInWindow, modifierFlags: .command,
                                           timestamp: event.timestamp, windowNumber: event.windowNumber, context: nil,
                                           characters: "f", charactersIgnoringModifiers: "f",
                                           isARepeat: false, keyCode: event.keyCode),
           NSApp.mainMenu?.performKeyEquivalent(with: commandF) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    // MARK: Lists

    override func insertNewline(_ sender: Any?) {
        if !hasMarkedText(), let edit = MarkdownList.newline(in: string, selection: selectedRange()) { apply(edit) }
        else { super.insertNewline(sender) }
    }
    override func insertTab(_ sender: Any?) {
        if !changeListIndent(outward: false) { super.insertTab(sender) }
    }
    override func insertBacktab(_ sender: Any?) {
        if !changeListIndent(outward: true) { super.insertBacktab(sender) }
    }

    /// False when the selection isn't in a list.
    @discardableResult
    func changeListIndent(outward: Bool) -> Bool {
        guard !hasMarkedText(),
              let edit = MarkdownList.indent(in: string, selection: selectedRange(), outward: outward) else { return false }
        apply(edit)
        return true
    }

    func toggleList(_ style: MarkdownList.Style) {
        guard !hasMarkedText() else { return }
        if let edit = MarkdownList.toggle(style, in: string, selection: selectedRange()) { apply(edit) } else { NSSound.beep() }
    }

    /// Makes a list change as one undo step, through the same path as typing.
    private func apply(_ edit: MarkdownList.Edit) {
        if edit.range.length > 0 || !edit.replacement.isEmpty {
            breakUndoCoalescing()
            // Undo runs this after it has put the text back, so the cursor returns to where it was.
            let before = selectedRange()
            undoManager?.registerUndo(withTarget: self) { tv in
                if NSMaxRange(before) <= (tv.string as NSString).length { tv.setSelectedRange(before) }
            }
            guard shouldChangeText(in: edit.range, replacementString: edit.replacement) else { return }
            textStorage?.replaceCharacters(in: edit.range, with: edit.replacement)
            didChangeText()
            breakUndoCoalescing()
        }
        setSelectedRange(edit.selection)
        scrollRangeToVisible(edit.selection)
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        DebugLog.shared.add("marked text (macOS composing) length=\((string as? NSAttributedString)?.length ?? (string as? String)?.utf16.count ?? 0)")
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    }

    override func becomeFirstResponder() -> Bool {
        DebugLog.shared.activeTextView = self
        return super.becomeFirstResponder()
    }

    override func mouseDown(with event: NSEvent) {
        DebugLog.shared.activeTextView = self
        let before = selectedRange()
        let local = convert(event.locationInWindow, from: nil)
        var expected = -1
        if let lm = layoutManager, let tc = textContainer {
            let p = NSPoint(x: local.x - textContainerOrigin.x, y: local.y - textContainerOrigin.y)
            var fraction: CGFloat = 0
            let idx = lm.characterIndex(for: p, in: tc, fractionOfDistanceBetweenInsertionPoints: &fraction)
            let ns = string as NSString
            // Clicking past the end of a line puts the cursor at the line's end.
            let lineEnd = idx < ns.length ? NSMaxRange(ns.lineRange(for: NSRange(location: idx, length: 0))) : ns.length
            expected = min(fraction > 0.5 ? idx + 1 : idx, lineEnd)
            if expected > 0, expected == lineEnd, expected <= ns.length,
               expected - 1 < ns.length, ns.character(at: expected - 1) == 10 { expected -= 1 }
        }
        let keysAtClick = keyPresses
        DebugLog.shared.add("editor click clicks=\(event.clickCount) point=(\(Int(local.x)),\(Int(local.y))) expectedIndex=\(expected) selectionBefore=\(NSStringFromRange(before)) firstResponder=\(window?.firstResponder === self)")
        isTrackingMouse = true
        super.mouseDown(with: event) // returns after the mouse is released
        isTrackingMouse = false
        let after = selectedRange()
        let single = event.clickCount == 1 && after.length == 0
        let mismatch = single && expected >= 0 && after.location != expected
        DebugLog.shared.add("editor click done selectionAfter=\(NSStringFromRange(after))\(mismatch ? " ⚠️ MISMATCH: cursor not where clicked" : "")")
        // Catch anything that moves the cursor shortly after the click.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            let later = self.selectedRange()
            if later != after, self.keyPresses == keysAtClick {
                DebugLog.shared.add("⚠️ cursor moved after click without new input: \(NSStringFromRange(after)) -> \(NSStringFromRange(later))")
            }
        }
    }

    /// Scrolls so the heading sits at the top of the editor, then pulses a soft highlight on it.
    func reveal(heading r: NSRange) {
        guard let lm = layoutManager, let tc = textContainer, let storage = textStorage,
              r.length > 0, NSMaxRange(r) <= storage.length,
              let clip = enclosingScrollView?.contentView else { return }
        let glyphs = lm.glyphRange(forCharacterRange: r, actualCharacterRange: nil)
        var rect = lm.boundingRect(forGlyphRange: glyphs, in: tc)
        rect.origin.x += textContainerOrigin.x
        rect.origin.y += textContainerOrigin.y

        // Convert from text-view coordinates into the scroll area's own, then keep it in range.
        let p = convert(NSPoint(x: 0, y: rect.minY - 16), to: clip)
        let want = NSRect(origin: NSPoint(x: clip.bounds.origin.x, y: p.y), size: clip.bounds.size)
        let target = clip.constrainBoundsRect(want).origin
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.35
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            clip.animator().setBoundsOrigin(target)
        } completionHandler: { [weak self] in
            self?.enclosingScrollView?.reflectScrolledClipView(clip)
        }

        // Highlight across the full line width behind the heading text.
        let inset = textContainerInset.width
        let box = NSRect(x: inset - 8, y: rect.minY - 4,
                         width: bounds.width - (inset - 8) * 2, height: rect.height + 8)
        let flash = NSView(frame: box)
        flash.wantsLayer = true
        flash.layer?.cornerRadius = 8
        flash.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.18).cgColor
        flash.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.55).cgColor
        flash.layer?.borderWidth = 1.5
        flash.alphaValue = 0
        addSubview(flash)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.3
            flash.animator().alphaValue = 1
        } completionHandler: {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.8
                    flash.animator().alphaValue = 0
                } completionHandler: { flash.removeFromSuperview() }
            }
        }
    }

    private func drawDividers() {
        guard let lm = layoutManager, let storage = textStorage else { return }
        let origin = textContainerOrigin
        NSColor.separatorColor.setFill()
        for r in dividerRanges where r.length > 0 && NSMaxRange(r) <= storage.length {
            let glyphs = lm.glyphRange(forCharacterRange: r, actualCharacterRange: nil)
            guard glyphs.length > 0 else { continue }
            let frag = lm.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
            let y = origin.y + frag.minY + Self.dividerSpace / 2
            guard y > origin.y + 4 else { continue } // no line above the very first line
            let inset = textContainerInset.width
            NSRect(x: inset, y: y, width: bounds.width - inset * 2, height: 1.5).fill()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawDividers()
        guard let lm = layoutManager, let storage = textStorage else { return }
        let length = storage.length
        let origin = textContainerOrigin
        let badgeFont = AppFont.ns(11 * textScale, .bold)

        for s in sections where s.hasLimit {
            let r = s.headingRange
            guard r.length > 0, NSMaxRange(r) <= length else { continue }
            let glyphs = lm.glyphRange(forCharacterRange: r, actualCharacterRange: nil)
            guard glyphs.length > 0 else { continue }
            let last = NSMaxRange(glyphs) - 1
            let used = lm.lineFragmentUsedRect(forGlyphAt: last, effectiveRange: nil)
            let frag = lm.lineFragmentRect(forGlyphAt: last, effectiveRange: nil)
            let baseline = frag.minY + lm.location(forGlyphAt: last).y
            let headingFont = (storage.attribute(.font, at: r.location, effectiveRange: nil) as? NSFont) ?? badgeFont

            let fg = s.status.nsColor
            let attrs: [NSAttributedString.Key: Any] = [.font: badgeFont, .foregroundColor: fg]
            let label = s.badgeText as NSString
            let size = label.size(withAttributes: attrs)
            let pill = NSSize(width: ceil(size.width) + 14, height: ceil(size.height) + 4)
            let centerY = origin.y + baseline - headingFont.capHeight / 2
            var x = origin.x + used.maxX + 12
            x = min(x, bounds.width - pill.width - 8)
            let rect = NSRect(x: x, y: centerY - pill.height / 2, width: pill.width, height: pill.height)

            let fill = (s.status == .ok || s.status == .empty)
                ? NSColor.secondaryLabelColor.withAlphaComponent(0.12)
                : fg.withAlphaComponent(0.16)
            fill.setFill()
            NSBezierPath(roundedRect: rect, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
            label.draw(at: NSPoint(x: rect.minX + 7, y: rect.minY + 2), withAttributes: attrs)
        }
    }
}

/// Gives a SwiftUI view its window.
struct WindowAccessor: NSViewRepresentable {
    @Binding var window: NSWindow?
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { window = v.window }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {
        if v.window !== window { DispatchQueue.main.async { window = v.window } }
    }
}

struct EditorView: NSViewRepresentable {
    @Binding var text: String
    var levelMode: Int
    var scale: CGFloat = 1
    @Binding var jumpTo: Int?
    @Binding var cursor: Int
    @Binding var focusSection: Int?
    @Binding var restoreText: String?

    static let inset = NSSize(width: 28, height: 22)

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        // Explicit TextKit 1 stack so the badge drawing can use NSLayoutManager.
        let storage = NSTextStorage()
        let lm = NSLayoutManager()
        storage.addLayoutManager(lm)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        lm.addTextContainer(container)

        let tv = CountingTextView(frame: .zero, textContainer: container)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.minSize = .zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.inlinePredictionType = .no
        tv.isContinuousSpellCheckingEnabled = true
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.textContainerInset = Self.inset
        tv.font = AppFont.ns(15 * scale)
        tv.linkTextAttributes = [
            .foregroundColor: NSColor.linkColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand,
        ]
        tv.drawsBackground = true
        tv.backgroundColor = .textBackgroundColor
        tv.string = text
        tv.delegate = context.coordinator

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        scroll.documentView = tv

        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.didScroll),
                                               name: NSView.boundsDidChangeNotification, object: scroll.contentView)

        context.coordinator.textView = tv
        context.coordinator.remember(text)
        context.coordinator.restyle()
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let c = context.coordinator
        c.parent = self
        guard let tv = c.textView else { return }
        // Replace the editor's text only when the document changed from outside
        // (e.g. File > Revert). A lagging copy of our own typing, or temporary
        // text macOS is composing in the editor, must never overwrite it.
        if !c.recentlyPushed(text), text != tv.string, !tv.hasMarkedText() {
            DebugLog.shared.add("editor text replaced from document (external change): view=\((tv.string as NSString).length) doc=\((text as NSString).length)")
            tv.string = text
            c.remember(text)
        }
        if c.styledText != text || c.styledMode != levelMode || c.styledScale != scale {
            c.restyle()
        }
        if let t = restoreText {
            if tv.string != t {
                let full = NSRange(location: 0, length: (tv.string as NSString).length)
                if tv.shouldChangeText(in: full, replacementString: t) {
                    tv.textStorage?.replaceCharacters(in: full, with: t)
                    tv.didChangeText() // registers undo, updates the document, autosaves
                    tv.setSelectedRange(NSRange(location: 0, length: 0))
                    tv.scrollRangeToVisible(NSRange(location: 0, length: 0))
                    DebugLog.shared.add("restored a saved version length=\((t as NSString).length)")
                }
            }
            DispatchQueue.main.async { restoreText = nil }
        }
        if let loc = jumpTo {
            // Apply each sidebar jump once, so later redraws can't pull the cursor back.
            if c.handledJump != loc {
                c.handledJump = loc
                DebugLog.shared.add("sidebar jump to \(loc)")
                let l = min(loc, (tv.string as NSString).length)
                tv.window?.makeFirstResponder(tv)
                tv.setSelectedRange(NSRange(location: l, length: 0))
                if let s = tv.sections.first(where: { $0.answerEnd == loc }) {
                    tv.reveal(heading: s.headingRange)
                } else {
                    tv.scrollRangeToVisible(NSRange(location: l, length: 0))
                }
            }
            DispatchQueue.main.async { jumpTo = nil }
        } else {
            c.handledJump = nil
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        static let linkDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

        var parent: EditorView
        weak var textView: CountingTextView?
        var styledText: String?
        var styledMode = -1
        var styledScale: CGFloat = 1
        var handledJump: Int?
        /// Hashes of the last few texts this editor handed to the document.
        private var pushedHashes: [Int] = []
        func remember(_ text: String) {
            pushedHashes.append(text.hashValue)
            if pushedHashes.count > 30 { pushedHashes.removeFirst() }
        }
        func recentlyPushed(_ text: String) -> Bool { pushedHashes.contains(text.hashValue) }

        /// Reports which question sits at the top of the visible area (only when it changes).
        /// When you last typed or moved the cursor; scrolling right after that is the editor
        /// keeping the cursor in view, so the cursor's question stays the focus.
        var lastCaretMove = Date.distantPast

        /// While you scroll, the focused question is the last one whose heading has passed a
        /// reading line a third of the way down the editor. Over the last screenful the line
        /// slides to the bottom, so the final questions (which can never scroll up to it)
        /// still each become the focus, and the last one is at the very end.
        @objc func didScroll() {
            guard Date().timeIntervalSince(lastCaretMove) > 0.4,
                  let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer,
                  let scroll = tv.enclosingScrollView else { return }
            // What you can actually see: below the toolbar, which the editor scrolls under.
            let top = tv.visibleRect.minY + scroll.contentInsets.top
            let height = max(1, tv.visibleRect.maxY - top)
            // Measured from the laid-out text itself, so it matches what's on screen.
            let origin = tv.textContainerOrigin
            let textBottom = lm.usedRect(for: tc).maxY + origin.y
            let remaining = max(0, textBottom - (top + height))    // text still below the window
            let scrollable = max(0, textBottom - height)            // how far the text can scroll
            let span = min(height, scrollable)
            let endProgress = span > 0 ? 1 - min(1, remaining / span) : 0
            let fraction = 1.0 / 3 + (0.97 - 1.0 / 3) * endProgress
            let probe = NSPoint(x: EditorView.inset.width, y: top + height * fraction - origin.y)
            let glyph = lm.glyphIndex(for: probe, in: tc)
            let loc = lm.characterIndexForGlyph(at: glyph)
            let id = tv.sections.last(where: { $0.headingRange.location <= loc })?.id ?? tv.sections.first?.id
            if parent.focusSection != id { parent.focusSection = id }
        }

        init(_ parent: EditorView) {
            self.parent = parent
            super.init()
            NotificationCenter.default.addObserver(
                forName: AppDelegate.flushNotification, object: nil, queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                if self.saveWork != nil {
                    self.saveNow(forceSnapshot: true)
                } else if let tv = self.textView, let window = tv.window,
                          let doc = NSDocumentController.shared.document(for: window) {
                    // Leaving the app: make sure the latest state is in the history.
                    History.snapshot(tv.string, for: doc.fileURL, force: true)
                }
            }
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = textView else { return }
            // Only write when the text really changed, so the document isn't marked edited for nothing.
            remember(tv.string)
            if parent.text != tv.string { parent.text = tv.string }
            DebugLog.shared.add("text changed length=\((tv.string as NSString).length) selection=\(NSStringFromRange(tv.selectedRange()))")
            restyle()
            scheduleSave()
        }

        // MARK: Autosave: write to disk ~1s after typing stops.
        private var saveWork: DispatchWorkItem?

        func saveNow(forceSnapshot: Bool = false) {
            saveWork?.cancel()
            saveWork = nil
            guard let tv = textView, let window = tv.window,
                  let doc = NSDocumentController.shared.document(for: window) else { return }
            AppDelegate.save(doc)
            History.snapshot(tv.string, for: doc.fileURL, force: forceSnapshot)
        }

        func scheduleSave() {
            saveWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.saveNow()
            }
            saveWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let tv = textView else { return }
            let loc = tv.selectedRange().location
            let source: String
            switch NSApp.currentEvent?.type {
            case .leftMouseDown?, .leftMouseDragged?, .leftMouseUp?: source = "mouse"
            case .keyDown?: source = "keyboard"
            default: source = "other"
            }
            DebugLog.shared.add("selection -> \(NSStringFromRange(tv.selectedRange())) via \(source)" +
                                (source == "other" ? " stack: \(DebugLog.shortStack())" : ""))
            lastCaretMove = Date()
            let id = tv.sections.last(where: { $0.headingRange.location <= loc })?.id ?? tv.sections.first?.id
            DispatchQueue.main.async {
                if self.parent.cursor != loc { self.parent.cursor = loc }
                if self.parent.focusSection != id { self.parent.focusSection = id }
            }
        }

        func restyle() {
            guard let tv = textView, let storage = tv.textStorage else { return }
            let text = tv.string
            let parsed = Parser.parse(text, mode: parent.levelMode)
            styledText = text
            styledMode = parent.levelMode
            let scale = parent.scale
            styledScale = scale
            let baseFont = AppFont.ns(15 * scale)
            tv.textScale = scale

            let para = NSMutableParagraphStyle()
            para.lineSpacing = 3
            let base: [NSAttributedString.Key: Any] = [
                .font: baseFont, .foregroundColor: NSColor.textColor, .paragraphStyle: para,
            ]

            storage.beginEditing()
            storage.setAttributes(base, range: NSRange(location: 0, length: storage.length))
            for h in parsed.headings {
                let q = parsed.questionLevel ?? h.level
                let font: NSFont
                let color: NSColor
                if h.level == q {
                    font = AppFont.ns(18 * scale, .bold); color = .textColor
                } else if h.level > q {
                    font = AppFont.ns(14 * scale, .semibold); color = .secondaryLabelColor
                } else {
                    font = AppFont.ns(26 * scale, .heavy); color = .textColor
                }
                storage.addAttributes([.font: font, .foregroundColor: color], range: h.lineRange)
                if h.level < q {
                    let p = NSMutableParagraphStyle()
                    p.lineSpacing = 3
                    p.paragraphSpacingBefore = CountingTextView.dividerSpace
                    p.paragraphSpacing = 14
                    storage.addAttribute(.paragraphStyle, value: p, range: h.lineRange)
                }
            }
            // List items: wrapped lines line up under the item's text, not under its bullet.
            MarkdownList.pattern.enumerateMatches(in: text, range: NSRange(location: 0, length: storage.length)) { match, _, _ in
                guard let match else { return }
                let prefix = (text as NSString).substring(with: match.range)
                let p = ListStyle.paragraph(para, prefix: prefix, font: baseFont)
                storage.addAttribute(.paragraphStyle, value: p, range: (text as NSString).lineRange(for: match.range))
                storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: match.range(at: 2))
            }
            // Draft markers (!! / ??) in red or orange.
            for s in parsed.sections {
                // Draft text that isn't counted (the answer has final text too) is dimmed.
                for r in s.excludedRanges where NSMaxRange(r) <= storage.length {
                    storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: r)
                }
                for m in s.markers where NSMaxRange(m.range) <= storage.length {
                    storage.addAttributes([.foregroundColor: m.kind == .wip ? NSColor.systemRed : NSColor.systemOrange,
                                           .font: AppFont.ns(15 * scale, .heavy)], range: m.range)
                }
            }
            // The template note on the first line is bookkeeping: keep it quiet.
            if let (_, r) = TemplateMarker.find(in: text) {
                storage.addAttributes([.foregroundColor: NSColor.tertiaryLabelColor,
                                       .font: AppFont.ns(11 * scale)], range: r)
            }
            // Linkify URLs (and bare domains like example.com). Display only: the file stays plain text.
            if let detector = Self.linkDetector {
                detector.enumerateMatches(in: text, range: NSRange(location: 0, length: storage.length)) { match, _, _ in
                    guard let match, let url = match.url else { return }
                    storage.addAttribute(.link, value: url, range: match.range)
                }
            }
            storage.endEditing()

            tv.typingAttributes = base
            tv.sections = parsed.sections
            let q = parsed.questionLevel ?? 0
            tv.dividerRanges = parsed.headings.filter { $0.level < q }.map(\.lineRange)
            tv.needsDisplay = true
        }
    }
}
