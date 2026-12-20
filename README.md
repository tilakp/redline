<p align="center"><img src="icon.svg" width="96" alt="Redline icon"></p>
<h1 align="center">Redline</h1>
<p align="center">A quiet writing editor for drafting with Claude.<br>You write. Claude edits. You see every change and decide.</p>

![Writing with comments for Claude](docs/write.jpg)

Redline is a small Mac app. There is no server and no account. It edits plain Markdown files on your disk,
so [Claude Code](https://claude.com/claude-code) (or any tool) can edit the same file. When the file changes, Redline shows a word-level diff
that you accept or reject one change at a time.

![Reviewing Claude's edits](docs/review.jpg)

## Features

### Write

- **A calm page.** One column, three fonts (monospace, serif, sans-serif), dark and light themes (Format menu). Headings have a soft color, and the Markdown marks are dim. ⌘+ and ⌘− change the text size. Comments and the chat have the same font as your text.
- **Easy typing.** Return continues a list, and the numbers stay in order. Tab and ⇧Tab move an item in or out. ⌘B and ⌘I make words bold or italic. Paste a web address on selected words to make a link, and ⌘-click to open it.
- **Drafts**. **＋ New** at the bottom left (⌘N) opens an empty page in your drafts folder immediately. ⇧⌘O shows all drafts and finds words in their text. Each file opens where you stopped. You can also drop a file on the window to open it. The first time, you choose the drafts folder. File > Set Drafts Folder changes it.
- **Focus** (⌘D). Dims all but the current sentence or paragraph. The line stays in the middle of the screen when you type, move the cursor or click, also at the start and the end of the text.
- **Style check** (⌥⇧⌘D). Strikes through fillers, redundancies, clichés, weasel words, hedges, AI phrases, difficult words, hidden verbs ("make a decision" for "decide") and passive voice while you write, and shades sentences of more than 25 words. Point to a mark to see the reason, or a simpler word. It runs on your computer and does not change the file. Click ✎ to turn groups on or off and to add your own words.
- **Spelling and grammar**. The checker of macOS underlines mistakes as you type. Edit > Spelling and Grammar changes it. Edit > Substitutions has curly quotes, smart dashes (off, because Markdown needs `---`) and your own text replacements.
- **Syntax highlight** (View menu). Colors nouns, verbs, adjectives, adverbs and conjunctions, like iA Writer, with Apple's on-device language tools.
- **Read aloud** (⌥⌘L). Reads from the cursor, or only the selection, and marks the current sentence. You hear mistakes that you do not see. ⌘. stops it.
- **Go to a heading** (⌘J), **Find and replace** (⌘F), and a **word count**. Click the count to see the time to read the text and the number of questions. Select text to count only that part.

### Edit with Claude

- **See every edit.** Added text is green, removed text is red. Accept or reject each change, or all of them. Point to a change to see why Claude made it. Comments do not show in the text: their threads are in the side bar, and Claude's new replies have the label "new". A green or red ✱ shows a comment that Claude added or removed, so that you can accept or reject it.
- **Comments for Claude.** Select words and click **✱ Comment** (⌥⌘M). The text shows only a highlight. Click it to open the thread in the side bar, where you reply or resolve. Click a thread in the side bar to bring its words to the middle of the page. Comments are plain [CriticMarkup](https://github.com/CriticMarkup/CriticMarkup-toolkit) in the file, so Claude sees them next to the text. **Ask Claude** on a comment does the work for that comment only. The Claude tab opens, so that you can follow the work and read the answer. If a fact is missing, Claude asks for it in a reply. Resolved comments stay in a hidden block at the end of the file, with what was done. If you reject the change that resolved a comment, the comment stays open. You can delete one or all of them in the side bar, and ⌘Z brings them back.
- **Chat in the side bar** (⌘K). One chat for each file. Type a request ("tighten this", "address my comments"), then follow up ("shorter", "why did you cut that?"): Claude remembers the chat, and the changes that you rejected. Selected text goes with your request. The app runs [Claude Code](https://claude.com/claude-code) on the open file with your existing login, and shows the edits for review. While Claude works, the chat shows each step: the file that it reads and the words that it changes. If the folder is a git repo, it commits before and after. ⌘. stops it. The chat is kept in the app, not in your file.
- **Your sizes.** Drag the edge of the side bar, the line above the request box, or the corner of the box for a new comment. Redline keeps the sizes. A double-click on the edge or on the line brings back the default.
- **Proofread** (⌥⌘P) and **Tighten** (⌥⌘T). Proofread fixes spelling, grammar and punctuation. Tighten removes the words that you do not need, and keeps your questions, your deadlines and real doubts such as "probably". Both work on the selection or on the whole text, and each change is a tracked change that you accept or reject.
- **Writing styles** (⌥⌘S). Writes the selection, or the whole text, again in a style: **Brief**, **Bottom line first**, **Plain language** or **Simplified Technical English**. You see a warning if a number, a name or a link is different. Then you keep the new or the old text.
- **Reader check** (Review menu). Say who will read the text and what you want from this person. Claude reads it as that person, and adds a maximum of four comments where the reader would have a question or misread the text. It does not edit the text.
- **Style sheet** (Review menu). Your rules for all drafts, in `style-sheet.md` in your drafts folder, so that a new draft does not start from zero. When you reject changes one at a time, Claude suggests rules from them, such as `Keep "touch base"; do not replace it.` You add or skip each rule. The rules go with every request that edits text.
- **Your model** (⌘,). The chat uses Claude. Proofread, Tighten and the writing styles use **Claude** (the default: a lean Claude Code call of about 1,000 tokens for a paragraph), **Ollama** (any local model) or **Apple Intelligence** (on-device). If Claude fails, for example at a usage limit, Redline uses Ollama if it is running, otherwise Apple Intelligence.

### Edit by hand

- **Track changes** (⇧⌘E). Copy-edit like in Word: deleted text stays, struck through, and new text is underlined in green. Point to a change to accept or reject it. Claude sees your edits in the file.
- **Review with keys.** ⌥⌘↓ and ⌥⌘↑ go to the next or previous change or comment. ⌥⌘A accepts and ⌥⌘R rejects, then moves to the next.
- **Compare versions.** Paste or open another version of the text, and its differences show as tracked changes. **Paste edits** (⌥⇧⌘V) does the same for one paragraph: select it, and paste the version that someone sent you.
- **Past versions** (File menu). Select any git version of the file to see it as tracked changes. Accept all restores it.

### Send

- **Copy** (⇧⌘C, or the button at the bottom) puts clean rich text on the clipboard, ready for an email: bold, links, lists and tables, without comments and Markdown marks. ⌘C on selected text does this too.
- **Check before you send.** After you copy, print or export, a line at the top shows what is not complete: open comments, changes that you did not decide, and empty places such as "[date]", "TBD" or "???". **Show** goes to each one.
- **Print or save as PDF** (⌘P), or **export HTML** (⌘E): a clean page with no comments.
- **Paste from Mail, Outlook, Word or Google Docs**, and it becomes Markdown. **New from clipboard** (⇧⌘N) makes a new draft from the text that someone sent you.

### Your files

- **Plain Markdown on your disk**, with autosave, a backup of text that is not saved, and optional git commits every 5 minutes. A save keeps the Finder tags and the creation date of the file.
- **Rename or move** (File menu) keeps the comments, the chat and the past versions. If the open file is moved or deleted by another app, Redline tells you and keeps your text.
- **Help** (⌘?). Type a word in the Help menu to find a command.

## Start

Redline is a Mac app (about 2 MB, macOS 14 or later). It opens `.md` files from Finder. Build it with the Xcode command line tools:

```sh
git clone https://github.com/tilakp/redline && cd redline/mac
./build_app.sh --install   # builds Redline.app and copies it to /Applications
```

Then open a Markdown file (try [`examples/welcome.md`](examples/welcome.md)), write, ask Claude to edit the file,
and review the changes in Redline.

To update, quit Redline first. If your copy is from before December 2026, its settings and chats do not carry over.
Your files, comments and tracked changes stay as they are.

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
| ⌘N / ⇧⌘N | New draft / new draft from the clipboard |
| ⇧⌘O / ⌘O | Open a draft from the list / open a file |
| ⌘B / ⌘I | Bold / italic |
| Tab / ⇧Tab | Move a list item in / out |
| ⌘+ / ⌘− / ⌘0 | Text size: bigger, smaller, default |
| ⌘D | Focus: off, sentence, paragraph |
| ⌥⇧⌘D | Style check |
| ⌥⌘L / ⌘. | Read aloud / stop |
| ⌘J | Go to a heading |
| ⌘F, then ⌘G / ⇧⌘G | Find and replace, then the next / previous one |
| ⌥⌘M | Comment on the selection |
| ⌥⌘C | Show or hide comments |
| ⌘K / ⌘. | Chat with Claude in the side bar / stop |
| ⌥⌘P / ⌥⌘T | Proofread / Tighten |
| ⌥⌘S | Writing styles |
| ⌘, | Settings: which AI model |
| ⇧⌘E | Track changes on or off |
| ⌥⌘↓ / ⌥⌘↑ | Next or previous change or comment |
| ⌥⌘A / ⌥⌘R | Accept or reject, then move to the next. In a writing style: keep the new or the old text |
| ⌥⇧⌘V | Paste edits over the selection |
| ⇧⌘V | Paste as plain text |
| ⇧⌘C | Copy clean text for email |
| ⌘P / ⌘E | Print or save as PDF / export HTML |
| ⌘? | Help: find a command |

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

## Tests

```sh
mac/test.sh            # the unit tests of the Mac app
mac/Tests/app/run.sh   # builds the app, then runs the app tests (about 4 minutes)
```

The unit tests use a temporary folder and their own storage. They do not call an AI model, they make no sound, and they do not touch your clipboard, settings or drafts.
Their windows never show on the screen.

The app tests run the real app through tasks such as "ask Claude about a comment, reject the change, click the comment card".
Each test gives the app the steps of its test hook, and compares what the app shows with `mac/Tests/app/expected/`.
The tests use a copy of the app with its own app ID, settings and storage, and a fake `claude` that gives fixed replies.
They make no sound and do not touch your clipboard, settings or drafts. The test app shows nothing on the screen, has no Dock icon and does not take the keyboard.
To run some of the tests, give words of their names: `mac/Tests/app/run.sh review comment`.
After a correct change to what the app shows, `--update` writes the new expected output.

## License

[MIT](LICENSE)
