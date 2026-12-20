# Claude lost its session: the request goes again in a new session.
mkdir drafts
printf '# Note\n\nThe team meets in spring.\n' > drafts/r29.md
repo drafts
fake ask-1 <<'EOF'
echo '{"type":"system","subtype":"init","session_id":"sess-a"}'
echo '{"type":"result","is_error":false,"session_id":"sess-a","result":"First answer."}'
EOF
fake ask-2 <<'EOF'
echo '{"type":"result","subtype":"error_during_execution","is_error":true,"num_turns":0,"session_id":"sess-a","errors":["No conversation found with session ID: sess-a"],"startup_failure_reason":"resume_target_not_found"}'
exit 1
EOF
fake ask-3 <<'EOF'
echo '{"type":"result","is_error":false,"session_id":"sess-b","result":"Second answer, in a new session."}'
EOF
app <<EOF
open $W/drafts/r29.md
wait 0.5
menu k
wait 0.3
type First
key return
wait 1.5
chat c1
menu k
wait 0.3
type Second
key return
wait 2
chat c2
state s2
quit
EOF
awk '/^=== /{c=$0} /^ARG: --resume/{getline; print c, "resume", $2}' fake/calls.log
