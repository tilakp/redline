# Paste edits, Compare, Past versions (git), New from clipboard, Move, a missing file, and Save As.
mkdir -p drafts/sub
printf 'The team will meet on Friday to talk about the budget.\n\nSecond paragraph.\n' > drafts/meet.md
repo drafts 'first version'
printf 'The team will meet on Monday to talk about the budget.\n\nSecond paragraph.\n' > drafts/meet.md
git -C drafts -c user.name=test -c user.email=test@example.invalid commit -qam 'second version'
app <<EOF
pref draftsFolder $W/drafts
open $W/drafts/meet.md
select The team will meet on Monday to talk about the budget.
clip The team meets on Tuesday to discuss the budget.
menu v shift option
dump e1
state e1s
menu z
dump e2
action compareVersions:
sheetshot $W/t25-compare.png
field 1 The team will meet on Tuesday to talk about the budget.\n\nSecond paragraph here.
press Compare
dump c1
wait 0.4
press Reject all
dump c2
action pastVersions:
wait 0.8
rows v1
pick first version
wait 0.8
dump v2
wait 0.4
state v2s
press Reject all
dump v3
clip Notes from the call: budget and hiring\nMore text.
menu n shift
url n1
dump n2
moveto $W/drafts/sub/moved.md
url m1
exists $W/drafts/$(date +%Y-%m-%d) notes-from-the-call-budget-and.md
exists $W/drafts/sub/moved.md
mvfile $W/drafts/sub/moved.md $W/drafts/sub/away.md
wait 1.5
state g1
type Typed while gone. 
wait 1.2
exists $W/drafts/sub/moved.md
mvfile $W/drafts/sub/away.md $W/drafts/sub/moved.md
wait 1.5
state g2
file g3
mvfile $W/drafts/sub/moved.md $W/drafts/sub/away2.md
wait 1.5
saveas $W/drafts/saved.md
url g4
state g5
file g6
quit
EOF
