# While Claude works, the chat shows its steps, then its answer and the change to review.
mkdir drafts
cat > drafts/q3-update.md <<'EOT'
# Q3 budget update

Hi team,

Thanks for the notes last week. Spending in Q3 is {==growing fast==}{>>Claude, give a number here.<<} and we really need to agree on **two new hires** before Friday.

I {--think we should--}{++propose that we++} move the design review to Tuesday, so finance has the final numbers first.

Please read [the plan](https://example.com/plan) and send me:

- your questions
- the hours of your team

Thanks,
Sam
EOT
repo drafts
SETTINGS="theme -string dark;size -float 15"
fake ask-1 <<'EOF'
f="$1"
echo '{"type":"system","subtype":"init","session_id":"sess-p"}'
sleep 0.5
printf '%s\n' '{"type":"assistant","message":{"content":[{"type":"text","text":"I will read the file, then give the number from the finance sheet."},{"type":"tool_use","name":"Read","input":{"file_path":"'"$f"'"}}]}}'
sleep 0.5
printf '%s\n' '{"type":"user","message":{"content":[{"type":"tool_result","content":"(the file)"}]}}'
/usr/bin/python3 -I - "$f" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read().replace('{==growing fast==}{>>Claude, give a number here.<<}', '12% higher than in Q2')
s += '\n<!-- resolved-comments\n{"quote":"growing fast","thread":["Claude, give a number here.","Claude: Changed to \\"12% higher than in Q2\\"."],"by":"Claude","date":"2026-01-05"}\n-->\n'
open(p, 'w').write(s)
PY
printf '%s\n' '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Edit","input":{"file_path":"'"$f"'","old_string":"growing fast","new_string":"12% higher than in Q2"}}]}}'
sleep 2.5
echo '{"type":"result","is_error":false,"session_id":"sess-p","result":"I replaced “growing fast” with 12% higher than in Q2.\n\nCHANGES: [{\"new\":\"12% higher than in Q2\",\"why\":\"The comment asked for a number\"}]"}'
EOF
app <<EOF
open $W/drafts/q3-update.md
size 960 680
menu c option
wait 0.4
press Ask Claude 2
wait 1.8
chat c1
shot $W/prog1.png
wait 3.5
chat c2
state s2
quit
EOF
