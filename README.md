# Local editor

A minimal writing editor (Freewrite / iA Writer style) for drafting with Claude.

- Open `editor.html` in Chrome. Click **Open file…** and pick a Markdown file in `drafts/`.
- Write. The editor saves automatically.
- Ask Claude to edit the file. The editor shows Claude's changes: green is added, red is removed.
  Point to a change to accept or reject it. Click **Done** when finished (undecided changes are accepted).
- Select text and press **⌥⌘M** (or click **Comment**) to leave a comment for Claude.
  Comments are stored in the file as CriticMarkup: `{==text==}{>>comment<<}`.
- Select text and click the **✱ Comment** button (or press ⌥⌘M) to comment. **Comments** in the bottom bar lists open and resolved comments. **Hide comments** (⌥⌘C) hides notes and highlights while you write.
  Resolved comments are kept in a hidden `<!-- resolved-comments -->` block at the end of the file.
- **Export HTML** saves a clean copy (no comments) for sharing.

## Saving and history

- The editor saves 0.5 s after you stop typing, and at once when you leave the tab. It warns you before closing with unsaved text.
- A backup of unsaved text is kept in the browser. If a save fails or Claude edits while you type, a bar offers to restore your version.
- Git: Claude commits before and after each edit round, and `autocommit.sh` commits `drafts/` every 5 minutes (launchd job `local-editor.autocommit`).
  Stop it: `launchctl bootout gui/$(id -u)/local-editor.autocommit`. Start it: `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/local-editor.autocommit.plist`.

Chrome asks for file permission again when you reopen the editor. Choose "Allow on every visit" to skip this.
For the iA Writer look, install the free iA Writer Duo font (github.com/iaolo/iA-Fonts). Without it, the editor uses your system monospace font.
