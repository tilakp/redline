# Focus on the sentence while you type and move with the arrow keys: the line stays in the middle, and the
# page moves smoothly (at most 10 points in one frame).
cp "$HERE/files/focus.md" f.md
app <<EOF | awk '/^(typing|arrows): / { split($0, a, ", "); n = a[4]; sub(/ pt at most in one frame/, "", n);
    print $1, (a[3] + 0 >= 10 ? "the page moves" : "the page does not move") ", " (n + 0 <= 10 ? "smoothly" : "NOT smoothly: " n " pt in one frame"); next } { print }'
open $W/f.md
caret In and and we
menu d
wait 0.6
focusinfo on
scrolltrack start
type And this is a new sentence that I type now, so long that it wraps over more than two lines of the page in the editor, as in real work.
wait 0.6
scrolltrack typing
focusinfo after-typing
dump text
scrolltrack start
key up
key up
key up
key up
wait 0.6
scrolltrack arrows
focusinfo after-arrows
shot $W/t10-sentence.png
menu d
wait 0.3
focusinfo paragraph
shot $W/t10-paragraph.png
menu d
wait 0.3
focusinfo off
quit
EOF
