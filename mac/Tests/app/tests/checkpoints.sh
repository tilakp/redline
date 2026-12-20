mkdir drafts
printf 'Original words.\n' > drafts/a.md
app <<END
pref draftsFolder $W/drafts
open $W/drafts/a.md
action saveCheckpoint:
field 1 First version
press Save
wait 0.3
type New.$(printf ' ')
wait 1
action browseHistory:
pick First version
wait 0.4
press Restore as copy
wait 0.5
file copy
open $W/drafts/a.md
file source
quit
END
