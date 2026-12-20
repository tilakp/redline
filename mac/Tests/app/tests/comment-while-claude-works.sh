# While Claude works, a new comment waits: a message, and nothing is lost.
printf '# Plan\n\nThe plan is good. We meet on Friday.\n' > f33.md
fake ask-1 <<'EOF'
sleep 3
echo '{"type":"result","is_error":false,"session_id":"s33","result":"No change needed."}'
EOF
app <<EOF
open $W/f33.md
wait 0.5
menu k
wait 0.3
type Make it short
key return
wait 0.5
select plan
menu m option
wait 0.3
status st1
responder r1
wait 3.5
file f2
quit
EOF
