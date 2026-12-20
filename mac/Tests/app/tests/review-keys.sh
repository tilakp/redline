# A review with the keyboard: the next change, accept, reject, accept all, and Done.
printf 'We ship in spring. Prices are high.\n' > rv.md
app <<EOF
open $W/rv.md
write $W/rv.md We ship in April. Prices are low.\n
wait 1.6
state s1
menu down option
menu a option
wait 0.2
menu r option
wait 0.2
state s2
menu a shift
press Done
wait 0.4
file f1
state s3
menu a option
menu down option
quit
EOF
