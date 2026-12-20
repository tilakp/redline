# A click on a comment card brings its words to the middle of the page.
cp "$HERE/files/centering.md" centering.md
app <<EOF
open $W/centering.md
size 960 680
menu c option
wait 0.4
place budget grew
sideclick Need a number.
wait 0.8
place budget grew
responder r1
sideclick edge Which team?
wait 0.8
place team doubled
sideclick budget grew
wait 0.8
place budget grew
sideclick Claude
wait 0.8
place team doubled
quit
EOF
