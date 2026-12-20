printf 'A local draft.\n' > a.md
app <<END
pref localOnly true
pref aiProvider claude
pref chatProvider codex
open $W/a.md
providers models
menu ,
press Cancel
quit
END
test ! -f fake/calls.log && echo "No Claude calls"
