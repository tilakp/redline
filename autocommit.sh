#!/bin/sh
# Redline auto-commit: commits changes in a drafts folder (a git repo).
#   ./autocommit.sh <folder>            commit now if anything changed
#   ./autocommit.sh install <folder>    commit every 5 minutes (macOS launchd)
#   ./autocommit.sh uninstall           stop it
LABEL=redline.autocommit
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

case "$1" in
  install)
    DIR=$(cd "${2:?usage: autocommit.sh install <folder>}" && pwd) || exit 1
    SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
    [ -d "$DIR/.git" ] || git -C "$DIR" init -q
    cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>/bin/sh</string><string>$SELF</string><string>$DIR</string></array>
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
    git add -A
    git diff --cached --quiet && exit 0
    git commit -qm "autosave $(date '+%Y-%m-%d %H:%M')"
    ;;
esac
