# You reject the change that resolved a comment: the comment is open again, and shows only one time.
mkdir drafts
printf '# Report\n\nThe {==profits skyrocketed==}{>>@claude avoid weasel words<<} this year. {==Smithers==}{>>Check the name.<<} led the team.\n' > drafts/report.md
repo drafts
fake ask-1 <<'EOF'
f="$1"
/usr/bin/python3 -I - "$f" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read().replace('{==profits skyrocketed==}{>>@claude avoid weasel words<<}', 'profits rose')
s += '\n<!-- resolved-comments\n{"quote":"profits skyrocketed","thread":["@claude avoid weasel words","Claude: Changed \'skyrocketed\' to \'rose\'."],"by":"Claude","date":"2026-01-05"}\n-->\n'
open(p, 'w').write(s)
PY
echo '{"type":"result","is_error":false,"session_id":"sess-d","result":"I changed skyrocketed to rose."}'
EOF
app <<EOF
open $W/drafts/report.md
wait 0.5
menu c option
wait 0.3
press Ask Claude 2
wait 1.5
state s1
tab comments
wait 0.3
sidebar l1
hover rose
wait 0.3
press ✕ Reject
wait 0.3
sidebar l2
state s2
press Done
wait 0.5
sidebar l3
state s3
file f3
quit
EOF
