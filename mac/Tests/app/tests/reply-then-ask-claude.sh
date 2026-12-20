# You write a reply, then click Ask Claude on its card: Claude gets the reply, and it is in the file.
printf '# Plan\n\nThe {==plan==}{>>Which plan?<<} is good.\n' > f39.md
fake ask-1 <<'EOF'
sleep 1
echo '{"type":"result","is_error":false,"session_id":"s39","result":"Noted."}'
EOF
app <<EOF
open $W/f39.md
wait 0.5
tab comments
wait 0.3
press Reply
wait 0.3
type Use the April plan
press Ask Claude 2
wait 0.5
file f1
wait 1.5
chat c1
quit
EOF
