#!/bin/sh
# Redline auto-commit: commits changes in a drafts folder (a git repo).
#   ./autocommit.sh <folder>            commit now if anything changed
#   ./autocommit.sh install <folder>    commit every 5 minutes (macOS launchd)
#   Add --drafts-only after the folder to commit only Markdown and text files.
#   ./autocommit.sh uninstall           stop it
LABEL=redline.autocommit
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

case "$1" in
  install)
    DIR=$(cd "${2:?usage: autocommit.sh install <folder>}" && pwd) || exit 1
    SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
    [ -d "$DIR/.git" ] || git -C "$DIR" init -q
    OPTION=
    if [ "${3:-}" = --drafts-only ]; then OPTION='<string>--drafts-only</string>'; fi
    cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>/bin/sh</string><string>$SELF</string><string>$DIR</string>$OPTION</array>
  <key>StartInterval</key><integer>300</integer>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/$LABEL.log</string>
</dict>
</plist>
EOF
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
    launchctl bootstrap "gui/$(id -u)" "$PLIST" && echo "Auto-commit every 5 minutes: $DIR"
    ;;
  uninstall)
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
    rm -f "$PLIST" && echo "Auto-commit stopped"
    ;;
  *)
    cd "${1:?usage: autocommit.sh <folder> | install <folder> | uninstall}" || exit 1
    if [ "${2:-}" = --drafts-only ]; then
      set -- ':(icase,glob)**/*.md' ':(icase,glob)**/*.markdown' ':(icase,glob)**/*.txt'
      paths=$(mktemp) || exit 1
      trap 'rm -f "$paths"' EXIT
      git ls-files --cached --others --exclude-standard -z -- "$@" > "$paths" || exit 1
      if [ -s "$paths" ]; then
        git --literal-pathspecs add -A --pathspec-from-file="$paths" --pathspec-file-nul || exit 1
      fi
      git diff --cached --no-renames --name-only -z -- "$@" > "$paths" || exit 1
      [ -s "$paths" ] || exit 0
      git --literal-pathspecs commit -qm "autosave $(date '+%Y-%m-%d %H:%M')" --only --pathspec-from-file="$paths" --pathspec-file-nul
    else
      git add -A || exit 1
      git diff --cached --quiet && exit 0
      git commit -qm "autosave $(date '+%Y-%m-%d %H:%M')"
    fi
    ;;
esac
