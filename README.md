<h1><img src="Resources/Icon/Applier-wordmark-transparent.svg" alt="Applier" width="300"></h1>

A Mac app for writing funding (or fellowship/job) applications that counts the characters or words in every answer as you type, marks which answers are done, and keeps every version of your work.

![A Project Tailwind application in Applier, partly filled in, with live character counts and a progress panel](docs/tailwind-application.jpg)

## Applier for AI Safety

The AI Safety edition opens with 25 forms from AI safety funders and programs ready to go, from
Coefficient Giving's Project Tailwind to BlueDot's grants, SFF and Lightcone Commons. Each one has
the form's questions and limits in order, so you pick a template and start writing. If a funder
revises a form, your copy updates and points out what's different.

**[Download Applier for AI Safety](https://github.com/seanahrens/applier/releases/latest/download/Applier-AI-Safety.zip)** · free, for macOS 15 or later

![The welcome window listing the AI Safety Applications templates](docs/welcome-window.jpg)

### Included applications

**Funding**
- Coefficient Giving: Project Tailwind funding proposal
- BlueDot Impact: Rapid Grants, Seed Grants, Career Transition Grants, Short Timelines Orientation Fund
- EA Funds: Transformative AI Fund
- Survival and Flourishing Fund
- Lightcone Commons
- Manifund (including the Sunlight Fund)
- Mozilla Fellowship 2027 (letter of intent)

**Founder residencies**
- Atlas Ignota: Founder in Residence
- GovAI: Entrepreneur in Residence
- Forethought: Founders Fellowship
- Catalyze Impact: Incubator

**Programs and investors**
- Swan Fellows
- AI Security Bootcamp
- Fifty Years: 5050
- Safe AI Fund (SAIF)
- Y Combinator

**Sign up for the next round** (interest forms while applications are closed)
- BlueDot Incubator Week · Constellation Founders Residency · Astra Fellowship ·
  Generator Residency · ERA:AI Fellowship · Mox Surplus

The list comes from the programs and funders on [safetyfounders.guide](https://safetyfounders.guide).
Each template shows how long ago it was copied from the form. Missing one? Any form can be turned
into a template in a minute (see **How it works** below).

## Download

| | |
|---|---|
| **[Download Applier for AI Safety](https://github.com/seanahrens/applier/releases/latest/download/Applier-AI-Safety.zip)** | With all 25 AI safety application forms built in. |
| [Download Applier](https://github.com/seanahrens/applier/releases/latest/download/Applier.zip) | The same app without the AI safety forms. |

Needs macOS 15 (Sequoia) or later. Works on Apple silicon and Intel Macs.

To install, unzip the download and drag **Applier** into your **Applications** folder.
It's signed and notarized by Apple, so it opens with a normal double-click.
Applier keeps itself up to date: when a new version is out, it downloads it in the
background and asks whether to restart now or install it the next time you quit.

Not applying in AI safety? Applier works for any application: grants, fellowships, jobs or
programs. Paste in any form's questions, or have an AI convert it for you (see below).

### Already have Applier? Add the AI Safety pack

In the welcome window, click **Add Template Pack…** and paste:

```
github.com/seanahrens/applier/packs/ai-safety
```

## How it works

```
# About you

## Why do you want this fellowship? (1,500 chars)
### Long text · Required · Help text from the form goes in subheadings. It's never counted.
I've spent five years building tools for researchers...
```

- `#` lines are form sections, `##` lines are questions, `###` lines are help text.
- A limit in a question, like `(1,500 chars)` or `(300 words)`, shows a live count such as
  **141 / 1,500 C** next to the question and in the side panel.
- Mark unfinished work: text starting with `??` needs a final review (orange), text starting
  with `!!` is a work in progress (red). Answers with final text get a green check, and draft
  text alongside a final answer isn't counted.
- Lists work as you'd expect: start a line with `- ` or `1. `, Return continues the list, Tab
  nests, numbers keep themselves in order, and wrapped lines stay indented. The file stays plain Markdown.
- Find (⌘F), find and replace (⌥⌘F), and find all (⇧⌘F).
- A document is named after its first line, and the file renames itself when you change it.
- **Copy All** in the toolbar copies the whole application, ready to paste into the real form.
- Everything is a plain Markdown file you own. Every change is saved automatically, and a
  History panel keeps a copy of every version.
- **Help › Applier Help** explains everything, including a prompt you can give ChatGPT,
  Claude or Gemini to turn any form (a link, PDF or saved web page) into a template.

## Template packs

A pack is a folder of templates that Applier keeps up to date. When a funder changes their
form, the pack's maintainer updates the template, every installed copy picks it up within a few
hours, and anyone who already started an application from the old version sees a banner
listing the questions that were added, removed or given new limits.

A pack folder holds a `pack.json` and one `.md` file per template:

```json
{
  "id": "ai-safety",
  "name": "AI Safety Applications",
  "description": "Application forms for AI safety funding and programs.",
  "homepage": "https://github.com/seanahrens/applier/tree/main/packs/ai-safety",
  "templates": [
    {
      "file": "tailwind.md",
      "name": "Project Tailwind Funding Proposal",
      "version": 1,
      "updated": "2026-12-01",
      "formURL": "https://…",
      "note": "What changed in this version."
    }
  ]
}
```

- **To update a template**, edit its `.md` file and increase its `version`. Put a short summary
  in `note`; people see it in the update banner.
- **To add a template**, add the file and a new entry. Everyone who has the pack is subscribed:
  it appears under New in their welcome window, marked **New**, within a few hours of your push.
- **Hosting:** any https folder works. On GitHub, people add a pack with
  `github.com/<owner>/<repo>/<folder>` (the `main` branch) or
  `github.com/<owner>/<repo>/tree/<branch>/<folder>`.
- **Moving a pack:** set `"source"` in `pack.json` to the new location; installed copies follow it.
- **Share a one-click link:** `applier://add-pack?source=github.com/<owner>/<repo>/<folder>`
  (many chat apps won't make custom links clickable, so share the plain address too).

Suggestions for the AI Safety pack are welcome: open an issue or a pull request against
[`packs/ai-safety`](packs/ai-safety).

## Building from source

```bash
./build.sh                     # build/Applier.app
EDITION=ai-safety ./build.sh   # build/ai-safety/Applier.app
./install.sh                   # install to /Applications (asks before restarting a running Applier)
./release.sh                   # signed, notarized dist/Applier.zip, dist/Applier-AI-Safety.zip, and Clipper*.zip for pre-rename copies
                               # bump VERSION first; publishing a GitHub release with them updates everyone
```

An edition is the standard app plus `editions/<name>.json`, which names packs from `packs/` to
bundle and keep updated. Requires the Xcode command-line tools.

Try a build as a brand-new user would (separate app ID, fresh settings, never touches your real
Applier): `scripts/test-copy.sh`, and `scripts/test-copy.sh --clean` afterwards.

Tests: `swiftc Sources/Parser.swift Sources/Templates.swift Sources/DebugLog.swift Sources/History.swift Sources/Updater.swift Sources/Lists.swift Tests/main.swift -o /tmp/applier-tests && /tmp/applier-tests`

The app's text uses the [Merriweather](https://fonts.google.com/specimen/Merriweather) typeface,
under the SIL Open Font License (`Resources/Fonts/Merriweather-OFL.txt`).
