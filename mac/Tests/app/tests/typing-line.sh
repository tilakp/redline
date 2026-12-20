# Typing at the end of a long text: the line of the caret stays clear of the bar at the bottom (88 points).
cp "$HERE/files/long.md" long.md
app <<EOF
open $W/long.md
size 640 400
caret The very last line of this text.
type x
caretinfo L0
type and the text goes on with more words 
caretinfo L1
type and the text goes on with more words 
caretinfo L2
type and the text goes on with more words 
caretinfo L3
type and the text goes on with more words 
caretinfo L4
type and the text goes on with more words 
caretinfo L5
type and the text goes on with more words 
caretinfo L6
type and the text goes on with more words 
caretinfo L7
type and the text goes on with more words 
caretinfo L8
shot $W/t26-end.png
quit
EOF
