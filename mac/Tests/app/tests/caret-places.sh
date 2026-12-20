# Each file opens at the place where you left it. The places go into one settings key, and the places of an
# older version of Redline (a settings key for each file) go into it too.
printf '# One\n\nThe first file has some words.\n' > one.md
printf '# Two\n\nThe second file has other words.\n' > two.md
SETTINGS="place:$W/two.md -int 16"
app <<EOF
open $W/one.md
wait 0.3
caret some
open $W/two.md
wait 0.3
selection two
open $W/one.md
wait 0.3
selection one
quit
EOF
defaults export $ID.settings - | /usr/bin/python3 -I -c 'import os, plistlib, sys
d = plistlib.loads(sys.stdin.buffer.read())
print("places:", sorted((os.path.basename(k), int(v[0])) for k, v in d.get("places", {}).items()))
print("old keys:", [k for k in d if k.startswith("place:")])'
