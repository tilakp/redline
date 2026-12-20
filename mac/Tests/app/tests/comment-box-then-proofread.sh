# The comment box is open when Proofread starts: the comment goes in first.
printf '# Plan\n\nWe meet on Friday.\n' > f40.md
fake ai-1 <<'EOF'
sleep 3
echo "[]"
EOF
app <<EOF
open $W/f40.md
wait 0.5
select meet
menu m option
wait 0.3
type Which day?
menu p option
wait 1
file f1
wait 3
quit
EOF
