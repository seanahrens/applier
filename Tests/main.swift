import Foundation
func check(_ c: Bool, _ m: String) { print(c ? "PASS" : "FAIL", m); if !c { exit(1) } }

let doc = """
# Why us? (500 chars)
### guidance: be brief
Hello world.

Second para.
# Tell us about you (100 words)
One two three
```
# not a heading
```
## sub
more
"""
let p = Parser.parse(doc, mode: 0)
check(p.questionLevel == 1, "question level 1")
check(p.sections.count == 2, "two sections")
check(p.sections[0].body == "Hello world.\n\nSecond para.", "subheading excluded")
check(p.sections[0].chars == 26, "chars = 26 (got \(p.sections[0].chars))")
check(p.sections[0].charLimit == 500, "char limit parsed")
check(p.sections[1].wordLimit == 100, "word limit parsed")
check(p.sections[1].body.contains("# not a heading"), "fenced # ignored as heading")
check(!p.sections[1].body.contains("## sub"), "## excluded")

let titled = "# My Application\n## Q1\nabc\n## Q2\ndefg\n"
let t = Parser.parse(titled, mode: 0)
check(t.questionLevel == 2 && t.sections.map(\.chars) == [3, 4], "title heading auto-detected")
check(Parser.parse(titled, mode: 1).sections.count == 1, "manual mode 1")
check(Parser.parse("no headings", mode: 0).sections.isEmpty, "no headings")
check(Parser.parse("#hashtag\n# Real\nx", mode: 0).sections.count == 1, "#hashtag not heading")
let emoji = Parser.parse("# Q\n👍🏽 é", mode: 0)
check(emoji.sections[0].chars == 3, "grapheme counting")

let grouped = "# About you\n\n## Name\nAlex\n## Why\n### hint\nabc\n# Logistics\n## Money\n$1\n"
let g = Parser.parse(grouped, mode: 0)
check(g.questionLevel == 2 && g.sections.map(\.chars) == [4, 3, 2], "group headings detected")
let helpEvery = "Form\n\n# About you\n### Section note\n\n## Name\n### Short text · Required\n\n\n## Why (100 chars)\n### Long text\n\n\n# Logistics\n\n## When\n### Date\n\n"
let he = Parser.parse(helpEvery, mode: 0)
check(he.questionLevel == 2 && he.sections.count == 3 && he.sections.filter(\.hasLimit).count == 1, "### help under every ## question stays help")
let subFirst = "# Q1\n### guidance\nanswer\n# Q2\n### g\nx\n"
check(Parser.parse(subFirst, mode: 0).questionLevel == 1, "### subheading under # questions stays level 1")
let real = try! String(contentsOfFile: "packs/ai-safety/tailwind.md", encoding: .utf8)
let rp = Parser.parse(real, mode: 0)
check(rp.questionLevel == 2 && rp.sections.count == 31, "tailwind template: 31 questions at ##")
check(rp.sections.filter(\.hasLimit).count == 4 && rp.sections.allSatisfy { $0.chars == 0 }, "tailwind template: 4 limits, no answers")

let drafts = """
# A (10 chars)
!! rough idea !!
# B
?? almost
there ??
# C
Final answer.
# D
# E (5 chars)
too long here
# F
  !! open only
"""
let dp = Parser.parse(drafts, mode: 0)
check(dp.sections.map(\.progress) == [.wip, .review, .done, .empty, .overLimit, .wip], "progress states \(dp.sections.map(\.progress))")
check(dp.sections[0].body == "rough idea" && dp.sections[0].chars == 10, "markers excluded from count/body")
check(dp.sections[1].body == "almost\nthere", "multi-line review body")
let ns = drafts as NSString
check(dp.sections[0].markerRanges.map { ns.substring(with: $0) } == ["!!", "!!"], "wip marker ranges")
check(dp.sections[1].markerRanges.map { ns.substring(with: $0) } == ["??", "??"], "review marker ranges")
check(dp.sections[5].markerRanges.count == 1 && ns.substring(with: dp.sections[5].markerRanges[0]) == "!!", "indented open-only marker")

let gfix = Parser.parse("# About you\n## Name\nAlex\n## Site\nx.com\n# Logistics\n## Money\n$1\n", mode: 0)
check(gfix.sections.map { $0.groupTitle ?? "-" } == ["About you", "About you", "Logistics"], "groups assigned")
check(Parser.parse("# Q\nx", mode: 0).sections[0].groupTitle == nil, "no group when none above")

let lim = Parser.parse("# What are you missing? (1,400 chars)\nabc\n# Bio [150 words]\none two\n# Plain\nx\n", mode: 0)
check(lim.sections.map(\.sidebarTitle) == ["What are you missing?", "Bio", "Plain"], "sidebar titles \(lim.sections.map(\.sidebarTitle))")
check(lim.sections[0].shortCount == "3 / 1,400 C" && lim.sections[1].shortCount == "2 / 150 W", "short counts \(lim.sections.map(\.shortCount))")

// Draft paragraphs after final text aren't counted
let mixed = Parser.parse("# Q (100 chars)\nFinal answer here.\n\n?? maybe add this later\nand this ??\n\nMore final.\n# Q2\n?? all draft ??\n# Q3\nDone.\n\n!! idea\nstill idea\n# Q4\nPlain\n", mode: 0)
check(mixed.sections[0].body == "Final answer here.\n\n\nMore final." && mixed.sections[0].draft == .final, "final text only counted \(mixed.sections[0].body.debugDescription)")
check(mixed.sections[0].excludedRanges.count == 2, "draft lines dimmed")
check(mixed.sections[1].body == "all draft" && mixed.sections[1].excludedRanges.isEmpty, "all-draft answer still counted")
check(mixed.sections[2].body == "Done." && mixed.sections[2].draft == .final, "unclosed draft runs to end")
check(mixed.sections[3].draft == .final && mixed.sections[3].progress == .done, "plain final")
let titledGroups = Parser.parse("# My App\nnotes here\n\n# About\n## Name\nAlex\n## Why\nBecause\n# Logistics\n## When\nNow\n", mode: 0)
check(titledGroups.questionLevel == 2 && titledGroups.sections.count == 3, "title line above # containers keeps questions at ##")

// Template library helpers
MainActor.assumeIsolated {
    check(TemplateLibrary.resolve("github.com/seanahrens/applier/packs/ai-safety")?.absoluteString
          == "https://raw.githubusercontent.com/seanahrens/applier/main/packs/ai-safety/", "github shorthand")
    check(TemplateLibrary.resolve("https://github.com/o/r/tree/dev/p/pack.json")?.absoluteString
          == "https://raw.githubusercontent.com/o/r/dev/p/", "github tree link with branch")
    check(TemplateLibrary.resolve("http://example.com/p") == nil && TemplateLibrary.resolve("http://localhost:8000/p") != nil,
          "plain http only for localhost")
    check(TemplateLibrary.resolve("file:///etc") == nil, "no file links")
    let stripped = TemplateLibrary.stripAnswers("<!-- applier-template: x/y v1 -->\n\nTitle\n\n# A\n## Q1 (10 chars)\n### help\nmy answer\n## Q2\nother\n")
    check(stripped == "Title\n\n# A\n## Q1 (10 chars)\n### help\n\n## Q2\n", "strip answers \(stripped.debugDescription)")
}
let mk = TemplateMarker(pack: "ai-safety", template: "tailwind", version: 3)
check(TemplateMarker.find(in: mk.line + "\n\n# Q\n")?.0 == mk, "template marker round-trip")
check(TemplateMarker.find(in: "# Q\n" + mk.line) == nil, "marker only on first line")
let diff = TemplateDiff(document: "# A\n## Name\nx\n## Why? (500 chars)\ny\n## Old q\nz\n",
                        template: "# A\n## Name\n## Why? (800 chars)\n## New q\n")
check(diff.added == ["New q"] && diff.removed == ["Old q"] && diff.limits.count == 1, "template diff")
MainActor.assumeIsolated {
    check(TemplateLibrary.webURL("https://example.org/form") != nil && TemplateLibrary.webURL("file:///Applications/Calculator.app") == nil
          && TemplateLibrary.webURL("applier://add-pack") == nil && TemplateLibrary.webURL("javascript:alert(1)") == nil, "only web links open")
}
check(Parser.documentTitle("# Sean's Project Tailwind: Funding Proposal\nOnly three…\n# To Do\n") == "Sean's Project Tailwind - Funding Proposal", "title from first heading, colon made file-safe")
check(TemplateMarker.find(in: "<!-- clipper-template: ai-safety/tailwind v2 -->\n# A\n")?.0.version == 2, "old clipper marker still recognized")
check(TemplateMarker.find(in: "<!-- applicata-template: ai-safety/tailwind v2 -->\n# A\n")?.0.version == 2, "old applicata marker still recognized")
check(Parser.documentTitle("<!-- applier-template: ai-safety/tailwind v1 -->\nProject Tailwind: Funding Proposal\n\nQuestions…\n# About you\n") == "Project Tailwind - Funding Proposal", "title skips marker, plain first line")
check(Parser.documentTitle("\n\n") == nil && Parser.documentTitle(String(repeating: "word ", count: 30)) == nil, "no title for empty doc or long paragraph")
check(Parser.documentTitle("# A/B test plan\n") == "A-B test plan", "slash made file-safe")
check(Parser.documentTitle("# .hidden\n") == "hidden", "no hidden-file names")
check(Updater.isNewer("0.10.0", than: "0.9.2") && Updater.isNewer("0.2.1", than: "0.2.0") && !Updater.isNewer("0.2.0", than: "0.2.0") && !Updater.isNewer("0.1.9", than: "0.2"), "version comparison")

// Every template in the bundled pack is listed, parses into ## questions, starts empty and has a title.
let packDir = "packs/ai-safety/"
let manifest = try! JSONDecoder().decode(PackManifest.self, from: Data(contentsOf: URL(fileURLWithPath: packDir + "pack.json")))
let mdFiles = Set(try! FileManager.default.contentsOfDirectory(atPath: packDir).filter { $0.hasSuffix(".md") })
check(Set(manifest.templates.map(\.file)) == mdFiles && Set(manifest.templates.map(\.id)).count == mdFiles.count, "pack.json lists every template once")
for e in manifest.templates {
    let text = try! String(contentsOfFile: packDir + e.file, encoding: .utf8)
    let tp = Parser.parse(text, mode: 0)
    let fm = text.components(separatedBy: "\n").prefix(6).map { $0 }
    check(fm.first == "---" && fm.last == "---" && ["name: ", "application: ", "info: https://", "generated: 20"].enumerated().allSatisfy { fm[$0.offset + 1].hasPrefix($0.element) },
          "\(e.file): links header")
    check(tp.questionLevel == 2 && !tp.sections.isEmpty && tp.sections.allSatisfy { $0.chars == 0 } && Parser.documentTitle(text) != nil,
          "\(e.file): \(tp.sections.count) questions, \(tp.sections.filter(\.hasLimit).count) limits")
}
check(Parser.documentTitle("<!-- applier-template: p/t v1 -->\n\n---\nname: X\napplication: https://a\n---\n\nReal Title\n\n# A\n") == "Real Title", "title skips the links header")
check(Parser.documentTitle("Notes\n---\n") == "Notes", "a later --- isn't a header")
let hdr = Parser.frontmatter("<!-- applier-template: p/t v1 -->\n\n---\nname: X: Y\napplication: https://a.org/f\ngenerated: 2026-12-10\n---\nTitle\n")
check(hdr["name"] == "X: Y" && hdr["application"] == "https://a.org/f" && hdr["generated"] == "2026-12-10", "links header read")
check(Parser.frontmatter("Title\n---\na: b\n---\n").isEmpty && Parser.frontmatter("---\na: b\n").isEmpty, "no header unless at top and closed")

// Printing: the template marker and "---" header are left out; drafts optionally.
let printDoc = """
<!-- applier-template: x/y v1 -->
---
name: X
---

# Why us? (500 chars)
Final answer.
?? maybe add
this too ??
## guidance
!! rough note
# Next (10 words)
!! all draft !!
"""
let pClean = Parser.printable(printDoc)
check(pClean.hasPrefix("# Why us?"), "printable drops marker and header")
let noDrafts = Parser.withoutDrafts(pClean, mode: 0)
check(noDrafts.contains("Final answer.") && !noDrafts.contains("maybe add") && !noDrafts.contains("this too"), "review block removed")
check(noDrafts.contains("## guidance") && !noDrafts.contains("rough note"), "subheading kept, wip removed")
check(noDrafts.contains("# Next") && !noDrafts.contains("all draft"), "single-line draft removed")
check(Parser.parse(noDrafts, mode: 0).sections[0].chars == 13, "counts cover only final text")
check(Parser.withoutDrafts("# Q\nNo drafts here.\n", mode: 0) == "# Q\nNo drafts here.\n", "no drafts: unchanged")

// Lists: "|" marks the cursor or the two ends of the selection.
func marked(_ s: String) -> (String, NSRange) {
    let parts = s.components(separatedBy: "|")
    let a = (parts[0] as NSString).length
    return (parts.joined(), NSRange(location: a, length: parts.count > 2 ? (parts[1] as NSString).length : 0))
}
func list(_ input: String, _ expected: String?, _ name: String, _ f: (String, NSRange) -> MarkdownList.Edit?) {
    let (text, sel) = marked(input)
    let e = f(text, sel)
    guard let expected else { return check(e == nil, "list: \(name)") }
    guard let e else { return check(false, "list: \(name) (no edit)") }
    let out = NSMutableString(string: (text as NSString).replacingCharacters(in: e.range, with: e.replacement))
    if e.selection.length > 0 { out.insert("|", at: NSMaxRange(e.selection)) }
    out.insert("|", at: e.selection.location)
    check(out as String == expected, "list: \(name)" + (out as String == expected ? "" : " got \((out as String).debugDescription)"))
}
let ret = { MarkdownList.newline(in: $0, selection: $1) }
let tab = { MarkdownList.indent(in: $0, selection: $1, outward: false) }
let untab = { MarkdownList.indent(in: $0, selection: $1, outward: true) }
let bullets = { MarkdownList.toggle(.bullet, in: $0, selection: $1) }
let numbers = { MarkdownList.toggle(.numbered, in: $0, selection: $1) }
list("# Q\n- one|\n\nnext", "# Q\n- one\n- |\n\nnext", "Return continues bullets", ret)
list("* one|", "* one\n* |", "Return keeps the bullet's own character", ret)
list("- one| two", "- one\n- |two", "Return splits an item", ret)
list("- one |big| two", "- one \n- |two", "Return replaces a selection", ret)
list("1. a|\n2. b\n3. c", "1. a\n2. |\n3. b\n4. c", "Return renumbers what follows", ret)
list("9) a|", "9) a\n10) |", "Return past nine, with )", ret)
list("- a\n- |", "- a\n|", "Return on an empty item ends the list", ret)
list("- a\n\t- |", "- a\n- |", "Return on an empty nested item steps out", ret)
list("1. a\n\t1. b\n\t2. |\n2. c", "1. a\n\t1. b\n2. |\n3. c", "stepping out renumbers", ret)
list("|- a", nil, "Return before the marker is ordinary", ret)
list("plain|", nil, "Return in plain text is ordinary", ret)
list("-5 degrees|", nil, "a minus sign isn't a list", ret)
list("**bold** x|", nil, "bold isn't a list", ret)
list("---|", nil, "a rule isn't a list", ret)
list("2024. A year|", nil, "a year isn't a list", ret)
list("1. a\n2. b|\n3. c", "1. a\n\t1. b|\n2. c", "Tab nests and renumbers", tab)
list("1. a\n\t1. b|\n2. c", "1. a\n2. b|\n3. c", "Shift-Tab undoes it", untab)
list("|- a\n- b|\n- c", "|\t- a\n\t- b|\n- c", "Tab nests a selection", tab)
list("- a\n    - b|", "- a\n- b|", "Shift-Tab takes off four spaces", untab)
list("- a|", "- a|", "Shift-Tab at the edge changes nothing", untab)
list("plain|", nil, "Tab in plain text is ordinary", tab)
list("|one\ntwo|", "|- one\n- two|", "make bullets", bullets)
list("|- one\n- two|", "|one\ntwo|", "remove bullets", bullets)
list("|- one\n- two|", "|1. one\n2. two|", "bullets to numbers", numbers)
list("|1. one\n2. two|", "|- one\n- two|", "numbers to bullets", bullets)
list("# Q\n|", "# Q\n- |", "start a list on an empty line", bullets)
list("|one\n\ntwo\n|# Q", "|1. one\n\n2. two|\n# Q", "numbers skip blank lines", numbers)
list("# Q|", nil, "headings aren't made into lists", bullets)
list("- 👍🏽|\n- 👍", "- 👍🏽\n- |\n- 👍", "emoji survive", ret)
check(Parser.parse("# Q (50 chars)\n- one\n\t- two", mode: 0).sections[0].chars == 12, "list text is counted exactly as it's stored")
