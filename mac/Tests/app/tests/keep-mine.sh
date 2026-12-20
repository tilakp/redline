# You type while another app changes the file: Redline shows the other version and keeps yours. "Copy mine"
# puts your version on the clipboard of the app (in a test run, the test clipboard), and "Restore mine" puts it
# back in the file.
printf '# Notes\n\nThe plan is ready.\n' > f43.md
app <<EOF
open $W/f43.md
wait 0.5
caret ready.
type  We start Monday.
write $W/f43.md # Notes\n\nThe plan is late.\n
wait 1.5
state s1
press Copy mine
board b1
press Restore mine
wait 0.5
state s2
file f1
quit
EOF
