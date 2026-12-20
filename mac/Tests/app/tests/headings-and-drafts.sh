# Go to heading, Open Draft (with a search in the text), and the next and previous tracked change.
mkdir -p drafts/old drafts/.hidden
printf '# Plan for May\n\nWe ship in {==spring==}{>>Which month?<<}. The {--old--}{++new++} price.\n\n## Costs\n\nThe costs are high.\n\n```\n# not a heading\n```\n\n### Next steps\n\nCall Anna.\n' > drafts/a.md
printf 'Notes about the budget and the hiring plan for next year. We will hire two people in the spring and three more later in the year.\n' > drafts/old/b.md
touch -t 202601050900 drafts/old/b.md
printf 'hidden\n' > drafts/.hidden/x.md
: > drafts/c.md
app <<EOF
pref draftsFolder $W/drafts
open $W/drafts/a.md
menu j
rows h1
field 1 cost
rows h2
pick Costs
selection s1
menu o shift
wait 0.6
rows d1
field 1 hiring two
rows d2
pick Notes about the budget and the hiring plan for next year. We will hir…
wait 0.3
selection s2
open $W/drafts/a.md
menu c option
caret # Plan for May
menu down option
selection n1
menu down option
selection n2
menu a option
selection n3
dump x1
menu up option
selection n4
menu c option
menu down option
quit
EOF
