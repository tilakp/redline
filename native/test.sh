#!/bin/sh
# Runs the tests. With only the Command Line Tools (no Xcode), SwiftPM can fail to find the macros of
# Swift Testing ("plugin for module 'TestingMacros' not found"), so this gives them to the compiler.
cd "$(dirname "$0")" || exit 1
plugin=/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib
if [ "$(xcode-select -p)" = /Library/Developer/CommandLineTools ] && [ -f "$plugin" ]; then
  exec swift test -Xswiftc -load-plugin-library -Xswiftc "$plugin" "$@"
fi
exec swift test "$@"
