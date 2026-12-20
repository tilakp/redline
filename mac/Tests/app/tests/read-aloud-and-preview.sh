# The count details, Read aloud (a selection, a sentence, stop), and Preview final.
printf 'We will ship soon. Is the plan {--late--}{++ready++}? The team {==agrees==}{>>Sure?<<} with it.\n\nA second paragraph here.\n' > r.md
app <<EOF
open $W/r.md
wait 0.4
state c0
action toggleCount:
state c1
select Is the plan
state c2
caret We will ship soon. 
menu l option
state r1
wait 4
state r2
select The team agrees with it.
menu l option
state r3
menu .
state r4
caret A
menu l option
state r5
wait 0.1
state r5b
type x
state r6
press Preview final
state p1
shot $W/t24-preview.png
press Show changes
state p2
press Preview final
menu a option
state p3
selection p3s
menu a option
state p4
dump p4d
action toggleCount:
quit
EOF
