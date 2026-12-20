# Ask Claude on a comment: the change and the resolved comment in the review, the links in the chat.
mkdir drafts
printf 'The meeting is {==in spring==}{>>Which month?<<}. We will talk about the plan.{>>Add a date?<<}\n' > drafts/c.md
repo drafts
fake ask-1 <<'EOF'
/usr/bin/python3 -I - "$1" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
s = s.replace('{==in spring==}{>>Which month?<<}', 'in April').replace('{>>Add a date?<<}', '{>>Add a date?<<}{>>Claude: Which date?<<}')
s += '\n<!-- resolved-comments\n{"quote":"in spring","thread":["Which month?","Claude: Changed to April."],"by":"Claude","date":"2026-01-05"}\n-->\n'
open(p, 'w').write(s)
PY
echo '{"type":"result","is_error":false,"session_id":"sess-9","result":"Changed the month.\nCHANGES: [{\"new\":\"in April\",\"why\":\"The comment asked for a month\"}]"}'
EOF
app <<EOF
open $W/drafts/c.md
wait 0.5
menu c option
wait 0.3
sidebar l0
press Ask Claude 2
wait 1.5
state s1
text x1
chat c1
link 2
link 3
hover April
wait 0.3
state s2
press ✕ Reject
wait 0.2
press Accept 1 remaining
wait 0.5
state s3
file f1
chat c2
link 2
link 3
menu k
press New chat
wait 0.3
chat c3
shot $W/t15-chat.png
quit
EOF
