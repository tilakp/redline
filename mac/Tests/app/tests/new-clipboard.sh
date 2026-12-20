mkdir drafts
printf 'Blank\n' > drafts/start.md
app <<END
pref draftsFolder $W/drafts
open $W/drafts/start.md
menu n
url empty
clip Draft\nA paragraph
menu n shift
url pasted
dump shown
file saved
quit
END
