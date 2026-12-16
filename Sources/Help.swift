import SwiftUI

/// Help › Applier Help: how the app works, one topic at a time, with examples.
struct HelpView: View {
    enum Topic: String, CaseIterable, Identifiable {
        case basics = "Questions & answers"
        case editing = "Lists & finding text"
        case limits = "Character & word limits"
        case status = "Marking progress"
        case sidebar = "The side panel"
        case saving = "Saving & history"
        case templates = "Templates"
        case importing = "Importing a form"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .basics: return "number"
            case .editing: return "list.bullet"
            case .limits: return "textformat.characters"
            case .status: return "checkmark.circle"
            case .sidebar: return "sidebar.right"
            case .saving: return "clock.arrow.circlepath"
            case .templates: return "doc.on.doc"
            case .importing: return "square.and.arrow.down"
            }
        }
    }

    @State private var topic: Topic? = .basics
    @State private var copied = false

    var body: some View {
        NavigationSplitView {
            List(Topic.allCases, selection: $topic) { t in
                Label(t.rawValue, systemImage: t.icon).font(AppFont.ui(13)).tag(t)
            }
            .navigationSplitViewColumnWidth(220)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    content(topic ?? .basics)
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding(28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 780, minHeight: 520)
        .onChange(of: topic) { _, _ in copied = false }
    }

    @ViewBuilder
    private func content(_ t: Topic) -> some View {
        Text(t.rawValue).font(AppFont.ui(24, .heavy))
        switch t {
        case .basics:
            para("Write your application as plain text. Headings, lines starting with #, are the questions. Everything below a question, up to the next heading, is your answer.")
            example("""
            # About you
            ## Why do you want this role?
            ### Shown on the form as a large text box
            I've spent five years building tools for...
            """)
            bullet("**# About you** is a form section. It groups questions in the side panel.")
            bullet("**## Why do you want this role?** is a question.")
            bullet("**### …** is a subheading for help text or notes. It's never counted.")
            para("The app works out which heading level is the question automatically. If it guesses wrong, pick the level from the Questions menu in the toolbar.")
        case .editing:
            para("Start a line with - or 1. and a space to make a list. Wrapped lines line up under the item's text.")
            example("""
            - Built tools for researchers
            - Ran two programs
            \t- The second had 40 fellows
            """)
            bullet("**Return** starts the next item. Return on an empty item ends the list.")
            bullet("**Tab** nests an item and **⇧Tab** brings it back out. Numbered lists renumber themselves.")
            bullet("Turn lines into a list, or back, with Format › **Numbered List** (⇧⌘7) and **Bulleted List** (⇧⌘8).")
            bullet("Lists stay plain Markdown: you see the same - and 1. that are in the file, that count toward limits, and that get pasted into the form.")
            para("Finding and replacing")
                .font(AppFont.ui(14, .bold))
            bullet("**⌘F** (or ⌃F) finds text, highlights every match and shows how many there are. **⌘G** and **⇧⌘G** step through them.")
            bullet("**⌥⌘F** finds and replaces, one at a time or **All** at once. ⌘Z undoes the whole replacement.")
            bullet("**⇧⌘F** (Find All) selects every match.")
            para("Text size")
                .font(AppFont.ui(14, .bold))
            bullet("**⌘+** and **⌘−** change the editor's text size, and **⌘0** puts it back.")
        case .limits:
            para("Put the limit in the question's heading, in brackets. A live count appears next to the heading and in the side panel.")
            example("""
            ## Describe your idea (2,100 chars)
            ## Team bios (150 words)
            """)
            bullet("**C** means characters and **W** means words: **141 / 2,100 C**, **54 / 150 W**.")
            bullet("The count turns orange when you're close to the limit and red when you're over.")
            bullet("Questions without a limit show no count, only a status circle.")
            bullet("Spaces and line breaks at the start and end of an answer aren't counted.")
        case .status:
            para("Every question gets a status circle in the side panel. You set it by wrapping the answer in markers, so the status lives in the file itself.")
            statusRow("checkmark.circle.fill", .green, "Final", "No markers. The answer is done.")
            example("I've spent five years building tools for researchers.")
            statusRow("circle", .orange, "Needs a final review", "Wrap the text in ?? and ??.")
            example("?? I've spent five years building tools for researchers. ??")
            statusRow("circle", .red, "Work in progress", "Wrap the text in !! and !!.")
            example("!! rough notes: tools, researchers, 5 yrs, mention the grant !!")
            statusRow("circle", .secondary, "Empty", "No answer yet.")
            statusRow("exclamationmark.circle", .red, "Over the limit", "Shown instead of a check, even with no markers.")
            para("Draft text can sit alongside a final answer. A ?? or !! at the start of any line begins draft text, and it runs until a line ends with the same marker, or to the end of the answer.")
            example("""
            I've spent five years building tools for researchers.

            ?? Maybe also mention the grant I won in 2024,
            if there's room. ??
            """)
            bullet("When an answer has final text, only the final text counts toward the limit. Draft text is shown in grey so you can see it's left out.")
            bullet("When the whole answer is draft, the draft is counted, so you can see how close it is to the limit.")
            bullet("An answer with any final text gets a green check, even if it also has draft text. Only an answer that is all draft shows orange or red.")
            bullet("Markers never count toward the limit.")
            bullet("When an answer is final, delete its markers and it turns into a green check.")
        case .sidebar:
            bullet("**Progress** at the top is the share of questions with a green check.")
            bullet("Questions are grouped under their # sections. Click a section name to collapse or expand it.")
            bullet("Click a question to scroll it to the top of the editor. Its heading flashes so you can spot it.")
            bullet("Switch the panel between **Sections** and **History** with the control at its top.")
        case .saving:
            bullet("Once a file has a name (save it once with ⌘S), every change is saved automatically about a second after you stop typing, and whenever you switch away from the app.")
            bullet("**History** keeps a copy of your file when you open it, about once a minute while you write, and when you leave the app. Copies are never deleted.")
            bullet("Open it from the **History** tab in the side panel or with ⌥⌘H. Click a version to read it, then **Restore This Version** to bring it back. Your current text is saved first, and ⌘Z undoes a restore.")
            bullet("Copies are plain .md files in ~/Library/Application Support/Applier/History, kept apart from your document.")
        case .templates:
            para("A template is an application form with every question and limit ready and the answers empty.")
            bullet("Choose one from the welcome window, which opens when the app starts. Reopen it any time with File › New from Template… (⇧⌘N).")
            bullet("A template opens as a new untitled file. Save it to give it a name, and autosave starts.")
            bullet("**Template packs** are collections someone maintains online, like the AI Safety Applications pack. Add one with **Add Template Pack…** in the welcome window, or by clicking an \"Add to Applier\" link.")
            bullet("Packs update themselves. Applier checks them when it starts and every few hours, so when a funder changes their form, the template changes too.")
            bullet("If a form changes after you've started an application from it, a banner at the top of your document shows which questions were added, removed or given new limits.")
            bullet("**File › Save as Template…** turns your current document into a reusable template under My Templates, with your answers left out if you like.")
        case .importing:
            para("Got a form that isn't in a template yet? An AI assistant (ChatGPT, Claude, Gemini or similar) can convert it into Applier's format in a minute.")
            bullet("**1.** Copy the prompt below.")
            bullet("**2.** Paste it into the AI, then add the form: paste its **link**, or attach a **PDF** of it, or attach the page saved from your browser (File › Save Page As…).")
            bullet("**3.** Copy the AI's answer into a new document (**File › New**), then check it against the real form.")
            bullet("**4.** If you'll reuse it, choose **File › Save as Template…**.")
            HStack {
                Text("The prompt").font(AppFont.ui(14, .bold))
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Self.importPrompt, forType: .string)
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy Prompt", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.top, 6)
            example(Self.importPrompt)
            para("Tips")
                .font(AppFont.ui(14, .bold))
            bullet("Links only work with assistants that can open web pages. If the form needs a login, or the AI can't open it, save it as a PDF (File › Print › Save as PDF) or as a web page and attach that instead.")
            bullet("Long forms spread over several pages: open each page and save or print it, then attach them all.")
            bullet("Always compare the result with the real form. AIs sometimes miss a question or invent a limit.")
        }
    }

    /// Works in any chat assistant: plain instructions plus a worked example.
    static let importPrompt = """
    Convert the application form I share (a link, a PDF, or a saved web page) into a plain-text template for Applier, an app for writing applications. Follow these rules exactly.

    Output: only the template, inside one code block. Don't answer any questions.

    Structure:
    1. Start with a header of four lines between two "---" lines: "name: " the application's name, "application: " the link to the form itself, "info: " the link to the program's information page, and "generated: " today's date as YYYY-MM-DD. Leave a link blank if you don't know it.
    2. Then a blank line, the form's name as plain text (not a heading), a blank line and one short plain paragraph saying who runs it. Leave out deadlines and dates of rounds, which go out of date.
    3. Each page or section of the form becomes a line starting with "# " followed by the section name. If the form has no sections, use "# Application".
    4. Each question or field becomes a line starting with "## " followed by the question exactly as worded on the form. Include every field in order, including name, email and file uploads. Don't merge, summarize or skip questions.
    5. If a field has a hard limit, add it in brackets at the end of its "## " line: "(1,500 chars)" for characters or "(300 words)" for words. Only add limits the form enforces; put suggested lengths in the help line instead.
    6. Directly under each question, one line starting with "### " giving, separated by " · ": the field type (Short text, Long text, Dropdown, Multiple choice, Checkboxes, Yes/No, Date, Number, Currency, File upload), Required or Optional, the options separated by " / " if there are any, and the form's help text. If a question only appears depending on an earlier answer, say so here.
    7. Leave two blank lines after each question for the answer.
    8. Don't use "#" at the start of any other line, and don't use bold, bullet lists or tables.

    Example of the format:

    ```
    ---
    name: Example Fellowship 2027
    application: https://example.org/apply
    info: https://example.org/fellowship
    generated: 2026-12-10
    ---

    Example Fellowship 2027

    Run by the Example Foundation.

    # About you

    ## Full name
    ### Short text · Required


    ## Why do you want to join the fellowship? (1,500 chars)
    ### Long text · Required · Tell us what you hope to gain.


    # Logistics

    ## Can you attend in person?
    ### Yes/No · Required


    ## When can you start?
    ### Date · Optional · Only shown if you answered Yes above.
    ```

    Here is the form:
    """

    private func para(_ s: String) -> some View {
        Text(s).font(AppFont.ui(14)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
    }

    private func bullet(_ s: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•").foregroundStyle(.secondary)
            Text(s).font(AppFont.ui(14)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func example(_ s: String) -> some View {
        Text(s)
            .font(.system(size: 13, design: .monospaced))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
    }

    private func statusRow(_ icon: String, _ color: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon).foregroundStyle(color).fontWeight(.bold)
            Text(title).font(AppFont.ui(14, .bold))
            Text(detail).font(AppFont.ui(13)).foregroundStyle(.secondary)
        }
        .padding(.top, 6)
    }
}

/// Opens the help window from menus and buttons.
struct HelpMenuItem: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Applier Help") { openWindow(id: "help") }
            .keyboardShortcut("?", modifiers: .command)
    }
}
