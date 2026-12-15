<p align="center"><img src="icon.svg" width="96" alt="Redline icon"></p>
<h1 align="center">Redline</h1>
<p align="center">A quiet writing editor for drafting with Claude.<br>You write. Claude edits. You see every change and decide.</p>

![Writing with comments for Claude](docs/write.jpg)

Redline is a small Mac app (and the same editor as one HTML file for Chrome). There is no server and no account. It edits plain Markdown files on your disk,
so [Claude Code](https://claude.com/claude-code) (or any tool) can edit the same file. When the file changes, Redline shows a word-level diff
that you accept or reject one change at a time.

![Reviewing Claude's edits](docs/review.jpg)

## Features

- **Distraction-free writing** in the style of iA Writer and Freewrite: one column, monospace or serif, dark and light themes.
- **See every edit.** Added text is green, removed text is red. Accept or reject each change, or all of them. In the Mac app, point to a change to see why Claude made it.
- **Comments for Claude.** Select words and click **✱ Comment**. The text shows only a highlight. Click it to open the thread in the side panel, where you reply or resolve. Comments are plain [CriticMarkup](https://criticmarkup.com) in the file, so Claude sees them next to the text.
- **Track your own edits.** Turn on **Track changes** (⇧⌘E) to copy-edit like in Word: deleted text stays, struck through, and new text is underlined in green. Point to a change to accept or reject it. Claude sees your edits in the file.
- **Comment history.** Resolved comments are kept in a hidden block at the end of the file, with who resolved them and what was done. **Comments** (⌥⌘C) shows or hides all of it at once (highlights and panel). Each file opens with comments hidden, for a clean page while you write.
- **Never lose text.** Autosave, save when you leave the tab, a browser backup of unsaved text, and optional git auto-commit every 5 minutes.
- **Email in and out.** Paste formatted text from Mail, Outlook or Word and it becomes Markdown. **Copy** (⇧⌘C) puts clean rich text on the clipboard, ready for an email.
- **Compare versions.** Paste or open another version of the text, and its differences show as tracked changes.
- **Paste edits.** Select a paragraph and press ⌥⇧⌘V to paste someone's edited version over it. Only the differences show as tracked changes.
- **Find and replace** (⌘F). With Track changes on, each replacement is a tracked change.
- **Review with keys.** ⌥⌘↓ and ⌥⌘↑ go to the next or previous change or comment. ⌥⌘A accepts and ⌥⌘R rejects, then moves to the next.
- **Focus** (⌘D). Dims all but the current sentence or paragraph, and keeps the line in the middle of the screen.
- **Style check** (⌥⇧⌘D). Strikes through fillers, redundancies, clichés, weasel words, hedges and passive voice while you write. It runs on your computer and does not change the file. Click ✎ to turn groups on or off and add your own words.
- **Spelling and grammar** (Mac app). macOS's own checker underlines spelling and grammar mistakes as you type. Edit > Spelling and Grammar changes it.
- **AI suggestions** (Mac app). **Proofread** (⌥⌘P) fixes spelling, grammar and punctuation. **Tighten** (⌥⌘T) removes fillers and redundancies, and keeps real doubts such as "probably". They work on the selection, or on the whole text if nothing is selected. Each change comes in as a tracked change that you accept or reject. **Settings** (⌘,) picks the model: **Claude** (the default: Sonnet, Haiku or Opus, through a lean Claude Code call of about 1,000 tokens per paragraph; it also gives a reason for each change), **Ollama** (any local model) or **Apple Intelligence** (on-device). If Claude fails, for example at a usage limit, Redline uses Ollama if it is running, otherwise Apple Intelligence.
- **Syntax highlight** (Mac app, View menu). Colors nouns, verbs, adjectives, adverbs and conjunctions, like iA Writer, with Apple's on-device language tools.
- **Chat with Claude in the side bar** (⌘K, Mac app). The Claude tab, next to Comments, keeps one chat per file. Type a request ("tighten this", "address my comments"), then follow up ("shorter", "why did you cut that?"): Claude remembers the chat. It also gets the changes that you rejected, so that it does not make them again. Selected text goes with your request. The app runs [Claude Code](https://claude.com/claude-code) on the open file with your existing login, commits before and after with git, and shows the edits for review. ⌘. stops it. The chat also lists Proofread and Tighten runs with Claude and Claude's comment replies (click one to see the comment), and Claude gets them with your next request. **New chat** starts over, but keeps the changes that you rejected. The chat is kept in the app, not in your file.
- **Style sheet** (Mac app, Review menu). Your rules for all drafts, in `style-sheet.md` in your drafts folder, so that a new draft does not start from zero. When you reject Claude's changes one at a time, Claude suggests rules from them, such as `Keep "touch base"; do not replace it.` You add or skip each rule in the Claude tab. You can also write your own rules in the file. It goes with every request: the chat, Proofread and Tighten, with any of the models.
- **New from clipboard** (⇧⌘N, Mac app). Makes a new draft in your drafts folder from the copied text, for text that someone sent you.
- **Past versions** (Mac app). Pick any git round of the file to see it as tracked changes against today's text. Accept all restores it.
- **Open Recent**, and a warning with **Save as…** when the open file is moved or deleted.
- **Export HTML.** A clean, standalone page with no comments, ready to share.

## Start

### Mac app (recommended)

The Mac app is the main way to use Redline (about 1 MB, macOS 14 or later). It has native menus, opens `.md` files from Finder,
and reads the clipboard for **Paste edits** without asking. Build it with the Xcode command line tools:

```sh
git clone https://github.com/tilakp/redline && cd redline/mac
./build_app.sh --install   # builds Redline.app and copies it to /Applications
```

Then open a Markdown file (try [`examples/welcome.md`](examples/welcome.md)), write, ask Claude to edit the file,
and review the changes in Redline.

### In a browser (no install)

The app is a window around `index.html`, so the same editor also runs in **Chrome, Edge or Arc** on any system.
Open `index.html`, click **Open file…**, and choose **Allow on every visit** when the browser asks.
Safari and Firefox do not support the File System Access API that it needs.

For the full iA Writer look, install the free [iA Writer Duo](https://github.com/iaolo/iA-Fonts) font. Without it, Redline uses your system monospace font.

## Working with Claude Code

Run Claude Code in this repo. [`CLAUDE.md`](CLAUDE.md) tells Claude how to work with Redline: edit the file in place,
address comments and log what was done, and commit before and after each round so you can undo any round with git.

Keep your drafts in a separate folder with its own git repo, and tell Claude where it is in `CLAUDE.local.md` (not committed):

```
Drafts folder: ~/writing
```

## Auto-commit (optional, macOS)

```sh
./autocommit.sh install ~/writing   # commit changes every 5 minutes
./autocommit.sh uninstall           # stop
```

## Shortcuts

| Keys | Action |
|---|---|
| ⌥⌘M | Comment on the selection |
| ⌥⌘C | Show or hide comments |
| ⇧⌘E | Track changes on or off |
| ⇧⌘C | Copy clean text for email |
| ⌘K / ⌘. | Chat with Claude in the side bar / stop (Mac app) |
| ⌥⌘P / ⌥⌘T | Proofread / Tighten with AI (Mac app) |
| ⌘, | Settings: which AI model (Mac app) |
| ⇧⌘N | New from clipboard (Mac app) |
| ⌥⇧⌘V | Paste edits over the selection |
| ⌘F | Find and replace |
| ⌥⌘↓ / ⌥⌘↑ | Next or previous change or comment |
| ⌥⌘A / ⌥⌘R | Accept or reject, then move to the next |
| ⌘D | Focus: off, sentence, paragraph |
| ⌥⇧⌘D | Style check |

## File format

Redline files are plain Markdown. Comments use CriticMarkup:

```
The market is {==growing fast==}{>>Need a number.<<}{>>Claude: Added "12% (2026)".<<} this year.
```

Tracked changes also use CriticMarkup: `{--old--}{++new++}`.

Resolved comments go in an HTML comment at the end of the file, one JSON object per line:

```
<!-- resolved-comments
{"quote":"growing fast","thread":["Need a number.","Claude: Added \"12%\"."],"by":"Claude","date":"2026-12-03"}
-->
```

## License

[MIT](LICENSE)
