# Comments in the side bar: add, reply, resolve, undo, and delete a resolved comment.
printf '# A test draft\n\nWe ship in spring. Prices are low.\n\nA second paragraph with a {==highlight==}{>>Which one?<<}{>>Claude: This one.<<} and a note{>>Check this.<<} here.\n' > c.md
app <<EOF
open $W/c.md
sidebar closed
menu c option
wait 0.3
sidebar open
shot $W/t11-open.png
select Prices
menu m option
wait 0.2
responder box
type Which prices?
key return
wait 0.3
dump added
sidebar after-add
press Reply 1
wait 0.2
responder reply
type Lower than last year.
key return
wait 0.3
dump replied
press Resolve 2
wait 0.3
dump resolved
sidebar after-resolve
shot $W/t11-resolved.png
menu z
wait 0.3
dump undo-resolve
menu z shift
wait 0.3
press Delete 1
wait 0.8
wait 0.3
file disk
menu z
wait 0.8
file disk-undo-delete
quit
EOF
