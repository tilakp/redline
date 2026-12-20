<p align="center"><img src="icon.svg" width="96" alt="Redline icon"></p>
<h1 align="center">Redline</h1>
<p align="center">A Markdown editor for Mac.<br>Write, compare revisions and decide which changes to keep.</p>

![Writing with comments for Claude](docs/write.jpg)

Redline is a small Mac app. There is no server and no account. It edits plain Markdown files on your disk,
so [Claude Code](https://claude.com/claude-code) (or any tool) can edit the same file. When the file changes, Redline shows a word-level diff
that you accept or reject one change at a time.

![Reviewing Claude's edits](docs/review.jpg)

## Features

### Write

- **A calm page.** One column, three fonts (monospace, serif, sans-serif), dark and light themes (Format menu). Headings have a soft color, and the Markdown marks are dim. ⌘+ and ⌘− change the text size. Comments and the chat have the same font as your text.
- **Easy typing.** Return continues a list, and the numbers stay in order. Tab and ⇧Tab move an item in or out. ⌘B and ⌘I make words bold or italic. Paste a web address on selected words to make a link, and ⌘-click to open it.
- **Drafts**. **＋ New** at the bottom left (⌘N) opens an empty page in your drafts folder immediately. ⇧⌘O lists drafts and searches their text. Each file opens where you stopped. You can also drop a file on the window to open it. The first time, you choose the drafts folder. File > Set Drafts Folder changes it.
- **Focus** (⌘D). Dims all but the current sentence or paragraph. The line stays in the middle of the screen when you type, move the cursor or click, also at the start and the end of the text.
- **Style check** (⌥⇧⌘D). Strikes through fillers, redundancies, clichés, weasel words, hedges, AI phrases, difficult words, hidden verbs ("make a decision" for "decide") and passive voice while you write, and shades sentences of more than 25 words. Point to a mark to see the reason, or a simpler word. It runs on your computer and does not change the file. Click ✎ to turn groups on or off and to add your own words.
- **Spelling and grammar**. The checker of macOS underlines mistakes as you type. Edit > Spelling and Grammar changes it. Edit > Substitutions has curly quotes, smart dashes (off, because Markdown needs `---`) and your own text replacements.
- **Syntax highlight** (View menu). Colors nouns, verbs, adjectives, adverbs and conjunctions, like iA Writer, with Apple's on-device language tools.
- **Read aloud** (⌥⌘L). Reads from the cursor, or only the selection, and marks the current sentence. You hear mistakes that you do not see. ⌘. stops it.
- **Go to a heading** (⌘J), **Find and replace** (⌘F), and a **word count**. Click the count to see the time to read the text and the number of questions. Select text to count only that part.

- **Organize drafts.** Use File > Pin Draft to put a draft at the top of the list. File > Group Drafts by Folder sorts by folder. Open Draft shows filenames first. It searches the contents of up to 2,000 files smaller than 1 MB.
- **Move sections.** Put the caret in a section. Use View > Move Section Up or Down to swap it with a section at the same heading level. Nested headings move with it. Finish tracked edits first.
- **Writing goal.** View > Writing Goal sets a target for the document. The word count also shows the change since you opened the draft. Set the goal to zero to hide these details.

### Choose a model

Use Settings (⌘,) to select the model for writing tools and the provider for chat and Reader Check. You can edit drafts without an AI account.

| Action | What the model receives |
| --- | --- |
| Proofread, Tighten, Writing Styles | The selection or the whole draft, style rules and relevant previous edits |
| Chat | The request, the file or its contents, selection, style rules and conversation context |
| Reader Check | The whole clean draft, the intended reader and the goal |
| Automatic rule suggestions | Recent rejected edits and current style rules, when Claude chat is selected |

- **Claude** is the default. Claude Code edits the file directly for chat. Redline shows the changes for review.
- **Codex** requires a configured Codex CLI. Redline runs `codex exec` with a read-only sandbox and an ephemeral session. It uses your CLI model. For chat, Redline includes the last six messages and checks the proposed replacements before writing the file. A missing, ambiguous or overlapping match stops the edit.
- **Local only** uses the on-device Apple Intelligence model for all AI requests. It disables automatic rule suggestions and model fallback. If the model is unavailable or the draft exceeds its limits, the request stops. This setting applies to Redline AI requests. It does not control other apps or file sync.
- **Ollama** and **Apple Intelligence** are also available for the writing tools. If a Claude writing request fails, Redline tries Ollama, then Apple Intelligence if Ollama is unavailable.

Use Review > Open Style Sheet to change the instructions. After a failed chat request, check the request box, edit the request if necessary and press Return to retry.

### Edit with an assistant

- **See every edit.** Green shows additions and red shows deletions. Point to a change to see its explanation when one is available. A ✱ marks a comment. Accept or reject each change separately or decide on the entire revision.
- **Comments.** Select words and click **✱ Comment** (⌥⌘M). Click a highlight to open the thread in the sidebar. You can reply, resolve the comment or ask the selected assistant to address it. Redline stores comments as [CriticMarkup](https://github.com/CriticMarkup/CriticMarkup-toolkit) and keeps a log of resolved comments at the end of the file. If you reject a resolution, the comment stays open.
- **Chat** (⌘K). Each draft has a separate chat. Your selection goes with the request. Claude Code shows the files it reads and the edits it makes. In a Git repository, Redline attempts a checkpoint before and after a request when the file changes. Press ⌘. to stop. Redline keeps chat history outside the draft.
- **Your sizes.** Drag the edge of the side bar, the line above the request box, or the corner of the box for a new comment. Redline keeps the sizes. A double-click on the edge or on the line brings back the default.
- **Proofread** (⌥⌘P) and **Tighten** (⌥⌘T). Proofread fixes spelling, grammar and punctuation. Tighten removes the words that you do not need, and keeps your questions, your deadlines and real doubts such as "probably". Both work on the selection or on the whole text, and each change is a tracked change that you accept or reject.
- **Writing styles** (⌥⌘S). Writes the selection, or the whole text, again in a style: **Brief**, **Bottom line first**, **Plain language** or **Simplified Technical English**. You see a warning if a number, a name or a link is different. Then you keep the new or the old text.
- **Reader check** (Review menu). Say who will read the text and what you want from this person. The selected chat model reads it as that person and adds a maximum of four comments where the reader would have a question or misread the text. It does not edit the text.
- **Style sheet** (Review menu). Your rules for all drafts, in `style-sheet.md` in your drafts folder, so that a new draft does not start from zero. When you select Claude chat and reject changes one at a time, Claude suggests rules from them, such as `Keep "touch base"; do not replace it.` You add or skip each rule. The rules go with every request that edits text.

### Review an external change

- Use Review > Review List to search by heading, words, comment or decision. Use ⌥⌘U to go to the next undecided change. Review > Accept Paragraph keeps earlier decisions and accepts the remaining changes in that paragraph.
- Redline saves decisions locally. Reopen the same revision to resume a review. When the file changes during review, Redline keeps a decision only if the passage and its position in the original still match.
- The finish button shows how many remaining changes it will accept. Accept all and Reject all override individual decisions.
- Redline labels changes from unknown sources as external edits. Comment prefixes identify Claude, Codex and Apple Intelligence.

### Edit by hand

- **Track changes** (⇧⌘E). Copy-edit like in Word: deleted text stays, struck through, and new text is underlined in green. Point to a change to accept or reject it. Claude sees your edits in the file.
- **Review with keys.** ⌥⌘↓ and ⌥⌘↑ go to the next or previous change or comment. ⌥⌘A accepts and ⌥⌘R rejects, then moves to the next.
- **Compare versions.** Paste or open another version of the text, and its differences show as tracked changes. **Paste edits** (⌥⇧⌘V) does the same for one paragraph: select it, and paste the version that someone sent you.
- **Past versions** (File menu). Select any git version of the file to see it as tracked changes. Accept all restores it.

### Send

- **Final preview.** Use File > Final Preview to check the whole draft before copying. Review, copy, HTML and PDF use your decisions. Undecided changes use the proposed text. The preview flags placeholders, comments and pending changes. During review it also checks for changes to names, numbers and links.

- **Copy** (⇧⌘C, or the button at the bottom) puts clean rich text on the clipboard, ready for an email: bold, links, lists and tables, without comments and Markdown marks. ⌘C on selected text does this too.
- **Check before you send.** After you copy, print or export, a line at the top shows what is not complete: open comments, changes that you did not decide, and empty places such as "[date]", "TBD" or "???". **Show** goes to each one.
- **Print or save as PDF** (⌘P), or **export HTML** (⌘E): a clean page with no comments.
- **Paste from Mail, Outlook, Word or Google Docs**, and it becomes Markdown. **New from clipboard** (⇧⌘N) makes a new draft from the text that someone sent you.

### Your files

- **File status.** The bottom bar shows whether the draft is saved, unsaved, missing or in review. If a warning appears, point to the filename for details.
- **Checkpoints.** Use File > Save Checkpoint to name a local copy. Use File > Checkpoints and Recovery to preview a copy, restore it as a new draft or compare it with the current text. These copies stay under `~/Library/Application Support/Redline` and do not require Git. Keep a separate backup of important files.
- **Conflicts.** Compare opens a preview of both versions. You can make a new draft with tracked changes to merge the versions. Restore mine keeps a checkpoint of the file it replaces. If Redline cannot save the recovery copy, use File > Save As (⇧⌘S) before leaving the draft.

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

The default stages all changes in the drafts repository. For a mixed folder, use `./autocommit.sh install ~/writing --drafts-only`. This option limits commits to .md, .markdown and .txt files and leaves unrelated staged changes alone.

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
| ⇧⌘S | Save As |
| ⌥⌘U | Next undecided change |
| ⌘K / ⌘. | Chat with the selected assistant / stop |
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

Run `python3 mac/Tests/benchmark.py` after a release build to check large revisions. The script verifies that each paragraph has its own change and prints the median of four runs. The Mac checks workflow runs tests on pushes and pull requests.

```sh
mac/test.sh            # the unit tests of the Mac app
mac/Tests/app/run.sh   # builds the app, then runs the app tests (about 4 minutes)
```

The unit tests use a temporary folder and their own storage. They do not call an AI model, they make no sound, and they do not touch your clipboard, settings or drafts.
Their windows never show on the screen.

The app tests run the real app through tasks such as "ask Claude about a comment, reject the change, click the comment card".
Each test gives the app the steps of its test hook, and compares what the app shows with `mac/Tests/app/expected/`.
The tests use a copy of the app with its own app ID, settings and storage, and simulated Claude and Codex commands that give fixed replies.
They make no sound and do not touch your clipboard, settings or drafts. The test app shows nothing on the screen, has no Dock icon and does not take the keyboard.
To run some of the tests, give words of their names: `mac/Tests/app/run.sh review comment`.
After a correct change to what the app shows, `--update` writes the new expected output.

## License

[MIT](LICENSE)
