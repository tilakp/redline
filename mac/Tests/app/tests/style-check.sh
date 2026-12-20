# Style check: the marks, their tips, your own words, and Syntax highlight.
printf 'We will basically make a decision. The report was written by Anna.\n\nThis sentence is very long because it has many words in it and it goes on and on without any stop for more than twenty five words in all.\n' > st.md
app <<EOF
open $W/st.md
marks m1
menu d shift option
wait 0.2
marks m2
hover basically
state s1
hover written
state s2
hover sentence is very
state s3
hover make a decision
state s3b
caret Anna.
type  It is.
wait 0.2
marks m3
state s4
menu e shift
select very
key backspace
wait 0.2
marks m4
action editStyleWords:
wait 0.3
dialog d1
field 1 reach out\n-basically
press Passive voice
press Save
wait 0.3
marks m5
shot $W/t19-style.png
action toggleSyntax:
wait 0.8
marks m6
shot $W/t19-syntax.png
quit
EOF
