printf 'We meet Monday.\n' > a.md
printf 'Other.\n' > b.md
app <<END
open $W/a.md
write $W/a.md We meet Tuesday.\n
wait 1.4
action nextUndecided:
menu r option
open $W/b.md
open $W/a.md
state resumed
action finalPreview:
press Copy
board final
press Done
file saved
quit
END
