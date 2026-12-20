# A regular file prevents creation of the backup folder.
touch store/backups
printf 'Original.\n' > a.md
app <<END
open $W/a.md
wait 0.4
type X
write $W/a.md Revised.\n
wait 1.5
dump retained
file external
saveas $W/rescued.md
file rescued
quit
END
