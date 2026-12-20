# The file changes on disk, and you did not type: no "file changed while you were typing" banner, also when
# the file is not in the form that Redline writes (here: no line end at the end).
printf '# T\n\nThe text is here.\n\n<!-- resolved-comments\n{"quote":"x","thread":["a"],"by":"you","date":"2026-01-05"}\n-->' > f37.md
( sleep 2.5; /usr/bin/python3 -I -c "import sys; p=sys.argv[1]; s=open(p).read().replace('is here','is there'); open(p,'w').write(s)" f37.md ) &
app <<EOF
open $W/f37.md
wait 0.5
state s1
wait 3
state s2
file f2
quit
EOF
wait
