#!/bin/bash
# Builds Redline.app and runs tests.js in it. The tests use a temporary folder and their own empty storage.
# They do not call an AI model, and they do not touch your clipboard, your settings or your drafts.
set -euo pipefail
cd "$(dirname "$0")/.."

log=$(mac/build_app.sh 2>&1) || { echo "$log"; exit 1; }
dir=$(mktemp -d); mkdir "$dir/drafts"; printf 'Caf\351\n' > "$dir/old.txt"   # old.txt is not UTF-8
git -C "$dir" init -q
git -C "$dir" config user.name test; git -C "$dir" config user.email test@example.com; git -C "$dir" config commit.gpgsign false

out=$(REDLINE_TEST_JS="const DIR = '$dir'; $(cat test/tests.js)" mac/Redline.app/Contents/MacOS/Redline 2>&1 | sed '/^$/d; s/^RESULT //')
echo "$out"
[[ "$out" == "All "*" checks passed"* ]]
