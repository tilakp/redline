/usr/bin/python3 -I - <<'PY'
from pathlib import Path
old = "\n\n".join(f"Paragraph {i} opens Monday with a short update." for i in range(1600)) + "\n"
Path("a.md").write_text(old)
Path("b.md").write_text(old.replace("Monday","Friday"))
PY
app <<END
open $W/a.md
mvfile $W/a.md $W/old.md
mvfile $W/b.md $W/a.md
wait 3
state large
press Reject all
quit
END
cmp -s a.md old.md && echo "Original restored"
