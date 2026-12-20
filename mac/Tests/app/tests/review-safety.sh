printf 'North opens Monday. South opens Monday.\n' > c.md
app <<END
open $W/c.md
write $W/c.md North opens Friday. South opens Friday.\n
wait 1.5
menu down option
menu a option
menu r option
menu c shift
board copied
writeThenReject $W/c.md North opens Friday. South opens Friday. More.\n
file latest
quit
END
