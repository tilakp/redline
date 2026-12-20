# While Claude works, Resolve and the editing of a comment line wait: a message, and no change.
printf '# Plan\n\nThe {==plan==}{>>Is it final?<<} is good. We meet on Friday.\n' > f34.md
fake ask-1 <<'EOF'
sleep 3
echo '{"type":"result","is_error":false,"session_id":"s33","result":"No change needed."}'
EOF
app <<EOF
open $W/f34.md
wait 0.5
menu k
wait 0.3
type Make it short
key return
wait 0.5
tab comments
wait 0.3
press Resolve
wait 0.3
status st1
sidebar l1
sideclick Is it final?
wait 0.3
status st2
responder r2
wait 3.5
sidebar l2
file f2
quit
EOF
