# Proofread, rules to learn, Tighten, a writing style, the reader check and Settings, with replies from a fake Claude.
export REDLINE_OLLAMA=http://127.0.0.1:9/  # no Ollama
mkdir drafts
printf 'We will meet at teh office on monday. The plan is very good.\n\nSecond paragraph here.\n' > drafts/ai.md
repo drafts
fake ai-1 <<'EOF'
echo '[{"old":"teh","new":"the","why":"Spelling"},{"old":"monday","new":"Monday","why":"Day names take a capital"}]'
EOF
fake ai-2 <<'EOF'
echo 'Here are the rules:
["Keep \"monday\" in lower case."]'
EOF
fake ai-3 <<'EOF'
echo '[{"old":"very good","new":"good","why":"Filler word"}]'
EOF
fake ai-4 <<'EOF'
printf 'We meet at the office on monday. The plan is good. Anna agrees.\n\nSecond paragraph here.'
EOF
fake ai-5 <<'EOF'
echo '[{"quote":"The plan is good","note":"Which plan? Name it."},{"quote":"not in the text","note":""}]'
EOF
app <<EOF
pref draftsFolder $W/drafts
open $W/drafts/ai.md
wait 0.5
menu p option
wait 1.5
text x1
state s1
chat c1
hover Monday
wait 0.3
state s2
press ✕ Reject
wait 0.3
rules r1
chat c2
hover the
wait 0.3
press ✓ Accept
wait 1.5
rules r2
file f1
menu k
wait 0.3
press Add
wait 0.5
rules r3
select The plan is very good.
menu t option
wait 1.5
text x2
hover very
wait 0.3
state s2b
press ✓ Accept
wait 0.3
text x3
caret We
menu s option
wait 0.5
sheetshot $W/t16-picker.png
pick Plain language
wait 1.5
shot $W/t16-rewrite.png
state s3
text x4
press Show old text
text x5
press Keep new text
wait 0.5
state s4
file f2
menu z
wait 0.3
text x6
menu z shift
wait 0.3
action readerCheck:
wait 0.5
dialog d1
sheetshot $W/t16-reader.png
field 1 My manager
field 2 Approval
press Ask Claude
wait 1.5
state s5
sidebar l1
chat c3
menu ,
wait 0.5
dialog d2
sheetshot $W/t16-settings.png
press Cancel
wait 0.3
shot $W/t16.png
quit
EOF
