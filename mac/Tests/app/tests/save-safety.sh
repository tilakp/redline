printf 'The {++new++} text.\n' > a.md
printf 'Other.\n' > b.md
app <<END
open $W/a.md
wait 0.4
type X
press Preview final
wait 1
file preview
open $W/b.md
mvfile $W/b.md $W/away.md
wait 1.3
type Local
open $W/a.md
url retained
dump unsaved
saveas $W/saved.md
file saved
quit
END
