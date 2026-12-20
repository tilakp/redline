# The comment cards follow your typing in the words of a highlight: with the side bar open, closed, or on
# the Claude tab.
printf '# T\n\nThe {==team grew==}{>>Which team?<<} fast. Other {==words==}{>>Note<<} here.\n' > f42.md
app <<EOF
open $W/f42.md
wait 0.5
menu c option
wait 0.3
sidebar l1
select team
key right
type s
wait 0.6
sidebar l2
menu c option
wait 0.3
select grew
type rose
wait 0.6
menu c option
wait 0.3
sidebar l3
tab claude
wait 0.3
select Other
type More
wait 0.6
tab comments
wait 0.3
sidebar l4
quit
EOF
