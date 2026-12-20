# Proofread right after you type: your words are saved before the text is read-only.
printf '# Note\n\nThe team meets in spring.\n' > f38.md
fake ai-1 <<'EOF'
sleep 3
echo "[]"
EOF
app <<EOF
open $W/f38.md
wait 0.5
type Extra words. 
menu p option
wait 1
file f1
wait 3
quit
EOF
