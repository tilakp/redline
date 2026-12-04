# Local editor

A minimal writing editor (Freewrite / iA Writer style) for drafting with Claude.

- Open `editor.html` in Chrome. Click **Open file…** and pick a Markdown file in `drafts/`.
- Write. The editor saves automatically.
- Ask Claude to edit the file. The editor shows Claude's changes: green is added, red is removed.
  Point to a change to accept or reject it. Click **Done** when finished (undecided changes are accepted).
- Select text and press **⌥⌘M** (or click **Comment**) to leave a comment for Claude.
  Comments are stored in the file as CriticMarkup: `{==text==}{>>comment<<}`.
- History is in git. Each editing round is a commit.

Chrome asks for file permission again when you reopen the editor. Choose "Allow on every visit" to skip this.
For the iA Writer look, install the free iA Writer Duo font (github.com/iaolo/iA-Fonts). Without it, the editor uses your system monospace font.
