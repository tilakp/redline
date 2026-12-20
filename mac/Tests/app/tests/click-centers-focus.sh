# In Focus, a click on a comment card moves the focus to its sentence, in the middle of the page.
cp "$HERE/files/centering.md" centering.md
SETTINGS="focus -string sentence"
app <<EOF
open $W/centering.md
size 960 680
menu c option
wait 0.4
focusinfo f0
sideclick Which team?
wait 0.8
focusinfo f1
place team doubled
sideclick edge Need a number.
wait 0.8
focusinfo f2
quit
EOF
