# The file changes again during a review: your decisions stay, and the chat notes each reply only one time.
printf '# Plan\n\nThe {==plan==}{>>Which plan?<<} is good. We meet on Friday.\n' > f36.md
fake ask-1 <<'EOF'
f="$1"
/usr/bin/python3 -I - "$f" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read().replace('is good', 'is great').replace('on Friday', 'on Monday').replace('{>>Which plan?<<}', '{>>Which plan?<<}{>>Claude: The May plan.<<}')
open(p, 'w').write(s)
PY
echo '{"type":"result","is_error":false,"session_id":"s36","result":"Two changes and a reply."}'
EOF
( sleep 5; printf 'P.S. A new line from the terminal.\n' >> f36.md ) &
app <<EOF
open $W/f36.md
wait 0.5
menu k
wait 0.3
type Edit it
key return
wait 1.5
state s1
hover great
wait 0.3
press ✕ Reject
wait 0.3
state s2
wait 3
state s3
chat c3
text d3
quit
EOF
wait
