# Local editor: how Claude works here

The user writes drafts in `editor.html` (open in Chrome). Drafts are Markdown files in `drafts/`.
The editor watches the open file. When Claude changes it, the editor shows a word diff and the user accepts or rejects each change.

## Editing a draft

1. Before editing, commit the user's current text:
   `git add -A && git commit -m "you: <file> before edit"` (skip if nothing changed).
2. Edit the file in place with normal edits. Do not add diff markup. The editor computes the diff.
3. After editing, commit: `git commit -am "claude: <short summary>"`.
4. Tell the user in one or two lines what changed. They review in the editor.

The user's accept/reject result is written to the file. The next step-1 commit records it.
To undo a round: `git log --oneline -- <file>`, then `git checkout <commit> -- <file>`.

## Comments (CriticMarkup)

- `{==text==}{>>comment<<}` is a comment on `text`. `{>>comment<<}` alone is a comment at that point.
- Several comments in a row form a thread: `{==text==}{>>question<<}{>>Claude: answer<<}`.
- Comments that start with `Claude:` are Claude's. All others are the user's.
- To address a comment: change the text as asked, then remove the markup (keep `text`, remove `{==`, `==}` and the comments).
  Then record it in the resolved log at the end of the file (create the block if it is not there):
  ```
  <!-- resolved-comments
  {"quote":"in spring","thread":["Which month?","Claude: Changed to \"in April\"."],"by":"Claude","date":"2026-12-03"}
  -->
  ```
  One JSON object per line, appended at the end. `thread` is the original comments plus one `Claude: ` line that says what was done. Never delete or change existing log lines.
- If a comment is unclear or needs the user's decision, keep it and add a reply `{>>Claude: ...<<}` after it. Do not log it.
- Do not change text outside what the user asked for, unless the user asks for a general edit.
