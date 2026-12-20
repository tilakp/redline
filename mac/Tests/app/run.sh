#!/bin/bash
# App tests. Each test in tests/ writes its files, runs Redline with the steps of the test hook
# (Sources/Redline/TestHook.swift) and prints what the steps show. The output must be expected/<test>.txt.
#
#   Tests/app/run.sh                  builds the app, then runs all tests (about 5 minutes)
#   Tests/app/run.sh review comment   runs only the tests whose names contain one of these words
#   Tests/app/run.sh --update ...     writes the output of the tests as their new expected output
#   Tests/app/run.sh --no-build ...   uses Redline.app as it is
#
# The tests use a copy of the app with its own app ID (io.github.tilakp.redline.test), its own settings and its
# own storage, in a new temporary folder. A fake claude (./claude) runs the replies of each test. The tests do not
# touch your Redline, its settings, your drafts or your clipboard, and the app does not come to the front.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
MAC=$(cd "$HERE/../.." && pwd)
ID=io.github.tilakp.redline.test
update=0 build=1 words=()
for a in "$@"; do
    case $a in --update) update=1 ;; --no-build) build=0 ;; *) words+=("$a") ;; esac
done
if [ $build = 1 ]; then out=$(cd "$MAC" && ./build_app.sh 2>&1) || { echo "$out"; echo "The build failed."; exit 1; }; fi

# the copy of the app, with its own ID (pwd -P: the paths that the app shows have no symbolic links)
ROOT=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/redline-app-tests.XXXXXX")" && pwd -P)
APP=$ROOT/RedlineTest.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$MAC/Redline.app/Contents/MacOS/Redline" "$APP/Contents/MacOS/"
cp "$MAC/Redline.app/Contents/Info.plist" "$APP/Contents/"
cp "$MAC/Redline.app/Contents/Resources/AppIcon.icns" "$APP/Contents/Resources/"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $ID" -c "Set :CFBundleName RedlineTest" "$APP/Contents/Info.plist"
codesign --force --sign - --identifier $ID "$APP" > /dev/null 2>&1

# For the tests. app <<STEPS: runs the app with these steps (in at most LIMIT/2 seconds) and prints what they show.
# SETTINGS="theme -string dark;size -float 15": settings for this run.
runs=0
app() {
    runs=$((runs + 1))
    local steps=$W/steps-$runs.txt out=$W/steps-$runs.out pid i
    cat > "$steps"
    defaults delete $ID.settings > /dev/null 2>&1
    if [ -n "${SETTINGS:-}" ]; then
        echo "$SETTINGS" | tr ';' '\n' | while read -r k t v; do defaults write $ID.settings "$k" "$t" "$v"; done
    fi
    REDLINE_STORE=$W/store REDLINE_DEFAULTS=$ID.settings REDLINE_TEST=$steps REDLINE_TEST_OUT=$out \
        REDLINE_CODEX=$W/fake/codex REDLINE_CLAUDE=${CLAUDE:-$HERE/claude} FAKE_DIR=$W/fake "$APP/Contents/MacOS/Redline" > "$W/app-$runs.log" 2>&1 &
    pid=$!
    for i in $(seq 1 "${LIMIT:-60}"); do kill -0 $pid 2> /dev/null || break; sleep 0.5; done
    if kill -0 $pid 2> /dev/null; then echo "(the app did not end in time: stopped)"; kill $pid; fi
    wait $pid 2> /dev/null; local code=$?
    cat "$out" 2> /dev/null || echo "(no output: the app stopped before the end of the steps, exit code $code)"
}
# fake ask-1 <<'EOF': what the fake claude does for the first chat request (ask-n), or the first short call (ai-n)
fake() { cat > "$W/fake/$1.sh"; }
# repo <folder> [message]: makes the folder a git repository with one commit
repo() { git -C "$1" init -q && git -C "$1" add -A && git -C "$1" -c user.name=test -c user.email=test@example.invalid commit -qm "${2:-init}"; }

# The parts of an output that change from run to run: the folder, dates and times, model availability and window geometry.
clean() {
    sed -E -e "s|$1|\$W|g" \
        -e 's/ \([0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}\)/ (TIME)/g' \
        -e "s/$(date +%Y-%m-%d)/TODAY/g" \
        -e 's/\(([^()·]+) · ([^()·]+\.md)\)/(DATE · \2)/g' \
        -e '/^d2: Settings /s/\[Apple Intelligence\] \| (on this Mac|not available: [^|]+) \|/[Apple Intelligence] | availability reported |/' \
        -e 's/(: |, caret line )-?[0-3] pt from the middle$/\1at the middle/' \
        -e 's/^(f0: focus "# Long", caret line )[1-9][0-9] pt from the middle$/\1below the middle/' \
        -e 's/^budget grew: [1-9][0-9]{3,} pt from the middle$/budget grew: below the viewport/' \
        -e 's/^(off: focus "\(none\)", caret line )-[1-9][0-9]{2} pt from the middle$/\1above the middle/' \
        -e 's/^(L[0-9]+:) [0-9]+ pt from the top, (-?[0-9]+ pt from the bottom); insets [0-9]+\/0$/\1 \2/'
}

pass=0 fail=0 failed=()
for f in "$HERE"/tests/*.sh; do
    name=$(basename "$f" .sh)
    if [ ${#words[@]} -gt 0 ]; then
        hit=0; for w in "${words[@]}"; do case $name in *"$w"*) hit=1 ;; esac; done
        [ $hit = 1 ] || continue
    fi
    W=$ROOT/$name
    mkdir -p "$W/fake" "$W/store"
    defaults delete $ID > /dev/null 2>&1
    (cd "$W" && source "$f") 2>&1 | clean "$W" > "$ROOT/$name.txt"
    if [ $update = 1 ]; then
        cp "$ROOT/$name.txt" "$HERE/expected/$name.txt"
        echo "written: $name"
    elif diff -u "$HERE/expected/$name.txt" "$ROOT/$name.txt" > "$ROOT/$name.diff" 2>&1; then
        pass=$((pass + 1)); echo "ok: $name"
    else
        fail=$((fail + 1)); failed+=("$name"); echo "FAILED: $name"; sed 's/^/    /' "$ROOT/$name.diff"
    fi
done

defaults delete $ID > /dev/null 2>&1
defaults delete $ID.settings > /dev/null 2>&1
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$APP" 2> /dev/null
[ $update = 1 ] && exit 0
echo "$pass passed, $fail failed"
[ $fail = 0 ] || { echo "Failed: ${failed[*]}. Their files are in $ROOT"; exit 1; }
