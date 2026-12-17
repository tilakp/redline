# Redline: how Claude works here

The user writes drafts in Redline (`index.html`, open in Chrome). Drafts are Markdown files in the user's drafts folder,
which is its own git repo. `CLAUDE.local.md` gives its path. If that file is missing, ask the user where their drafts are.
The editor watches the open file. When Claude changes it, the editor shows a word diff and the user accepts or rejects each change.

## Editing a draft

Run git in the drafts folder (`git -C <drafts folder> ...`), not in this repo.

1. Before editing, commit the user's current text:
   `git -C <drafts> add -A && git -C <drafts> commit -m "you: <file> before edit"` (skip if nothing changed).
2. If you edited this file before, see what the user did with your edits:
   `git -C <drafts> diff $(git -C <drafts> log -1 --format=%h --grep='^claude:' -- <file>) -- <file>`.
   Text that went back to the older wording is a rejected edit. Do not make that edit again unless the user asks.
3. Edit the file in place with normal edits. Do not add diff markup. The editor computes the diff.
4. After editing, commit: `git -C <drafts> commit -am "claude: <short summary>"`.
5. Tell the user in one or two lines what changed. They review in the editor.

The user's accept/reject result is written to the file. The next step-1 commit (or the 5-minute auto-commit) records it.
To undo a round: `git log --oneline -- <file>`, then `git checkout <commit> -- <file>`.

## Style sheet

`style-sheet.md` in the drafts folder has the user's rules for all drafts. If it is there, read it before you edit a draft, and follow it in every edit
unless the user asks for something else. Add a rule only if the user asks: one line, `- <rule>`, at the end of the list.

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
  One JSON object per line, appended at the end. `thread` is the original comments plus one `Claude: ` line that says what was done. Never delete or change existing log lines. The user can delete them in Redline: do not add those lines again.
- If a comment is unclear or needs the user's decision, keep it and add a reply `{>>Claude: ...<<}` after it. Do not log it.
- Do not change text outside what the user asked for, unless the user asks for a general edit.

## Tracked changes (the user's copy edits)

- `{--old--}{++new++}` is a replacement, `{--old--}` a deletion, `{++new++}` an insertion. The user made these in copy-edit mode.
- They show how the user wants the text. Use them to learn the user's style, but do not accept or reject them unless asked.
- "Apply my edits" or "accept my changes": remove each `{--...--}` with its text, and keep the text of each `{++...++}` without the markup.
- When you edit near tracked changes, keep their markup intact.
