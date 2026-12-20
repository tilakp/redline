# The Claude tab: a request, the review of Claude's change with its reason, a rejected change that Claude gets
# as a note, a lost session, Accept all, and a stop (⌘.) when you open another file.
mkdir drafts
printf 'The meeting is in spring. We will talk about the plan.\n' > drafts/note.md
repo drafts
printf 'Another draft.\n' > drafts/other.md
fake ask-1 <<'EOF'
/usr/bin/sed -i '' 's/in spring/in April/' "$1"
echo '{"type":"result","is_error":false,"session_id":"sess-1","result":"I changed the month.\n\nCHANGES: [{\"new\":\"in April\",\"why\":\"A month is more exact\"}]"}'
EOF
fake ask-2 <<'EOF'
echo '{"type":"result","is_error":true,"subtype":"error","result":"No conversation found with session ID: sess-1"}'
exit 1
EOF
fake ask-3 <<'EOF'
/usr/bin/sed -i '' 's/the plan/the new plan/' "$1"
echo '{"type":"result","is_error":false,"session_id":"sess-2","result":"Added new.\nCHANGES: [{\"new\":\"new \",\"why\":\"Says which plan\"}]"}'
EOF
fake ask-4 <<'EOF'
exec /bin/sleep 30
EOF
app <<EOF
open $W/drafts/note.md
wait 0.5
menu k
wait 0.3
responder r1
type Make it April
key return
wait 1.5
state s1
chat c1
hover April
wait 0.3
state s2
press ✕ Reject
wait 0.3
press Done
wait 0.5
state s3
chat c2
file f1
menu k
type Say which plan
key return
wait 2.5
state s4
chat c3
hover new
wait 0.3
state s5
press Accept all
wait 0.5
chat c4
file f2
menu k
type Slow one
key return
wait 1
chat c5
open $W/drafts/other.md
wait 0.3
text o1
menu .
wait 1
text o2
chat c6
state s6
shot $W/t14-chat.png
quit
EOF
