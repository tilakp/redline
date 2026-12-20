printf 'We meet Monday.\n' > a.md
cat > fake/codex <<'TOOL'
#!/bin/bash
printf '%s\n' "$*" > "$FAKE_DIR/options"
cat > "$FAKE_DIR/prompt"
echo '{"reply":"Changed the day.","edits":[{"old":"Monday","new":"Tuesday","why":"Requested date"}]}'
TOOL
chmod +x fake/codex
app <<END
pref chatProvider codex
open $W/a.md
menu k
wait 0.3
type Change the day
key return
wait 1.8
file edited
state review
press Reject all
file original
quit
END
cat fake/options
grep '^We meet Monday' fake/prompt
