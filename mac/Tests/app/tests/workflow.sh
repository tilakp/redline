printf '# Plan\n\nWe meet Monday. Prices are low.\n\nNext Friday.\n' > a.md
app <<END
open $W/a.md
action writingGoal:
field 1 300
press Save
wait 0.3
state goal
write $W/a.md # Plan\n\nWe meet Tuesday. Prices are high.\n\nNext Sunday.\n
wait 1.6
action reviewList:
field 1 Monday
rows review
pick Monday → Tuesday
action acceptParagraph:
menu r option
menu c shift
board copied
export $W/final.html
press Done
file result
quit
END
grep -q 'Next Friday' final.html && echo "HTML keeps Friday"
