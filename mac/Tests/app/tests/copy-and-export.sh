# Copy for email (clean HTML), the send check, Export as HTML, and Print to PDF.
mkdir drafts
printf '# Plan for <May>\n\nSome **bold** and a [link](https://example.com).\n\n- one\n- two\n' > drafts/plan.md
printf 'Dear [Name],\n\nWe meet on {==Monday==}{>>Which one?<<} at TBD. The {--old--}{++new++} plan.\n' > drafts/letter.md
app <<EOF
pref draftsFolder $W/drafts
open $W/drafts/plan.md
menu c shift
board b1
state s1
export $W/out.html
pdf $W/out.pdf
wait 3
open $W/drafts/letter.md
menu c shift
state s2
wait 0.4
shot $W/t25-send.png
press Show
selection w1
state w1s
press Show
selection w2
press Show
selection w3
press Show
selection w4
press Show
selection w5
select TBD
type noon
state s3
select Dear [Name],
menu c shift
board b2
state s4
press Close
state s5
quit
EOF
sed -n '/<title>/p;/<body>/,/<\/body>/p' out.html
head -c 5 out.pdf; echo
