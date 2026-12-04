#!/bin/sh
# Commits changes in drafts/ (launchd runs this every 5 minutes). Does nothing if nothing changed.
cd "$(dirname "$0")" || exit 1
git add drafts
git diff --cached --quiet && exit 0
git commit -qm "autosave $(date '+%Y-%m-%d %H:%M')"
