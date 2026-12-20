# claude stops before it reads a long request: the chat shows the error, and the app does not stop.
/usr/bin/python3 -I -c "open('big.md', 'w').write('# Big\n\n' + '\n\n'.join(f'Paragraph {i} has words in it so that the text is long enough for this test.' for i in range(2000)) + '\n')"
printf '#!/bin/sh\necho "env: claude: No such file or directory" >&2\nexit 127\n' > fake/claude
chmod +x fake/claude
CLAUDE=$W/fake/claude
app <<EOF
open $W/big.md
wait 0.5
menu a
menu k
wait 0.3
type Tighten this
key return
wait 2
chat c1
state s1
quit
EOF
