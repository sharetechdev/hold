#!/bin/zsh
# Checks that the whole app compiles, then builds and runs the checks in Tests.
# Uses dummy files in a temporary folder.
set -e
cd "${0:A:h}"
mkdir -p .build
swiftc -typecheck -swift-version 5 -module-cache-path .build/cache-check -target "$(uname -m)-apple-macosx13.0" Sources/*.swift &
check=$!
swiftc -swift-version 5 -module-cache-path .build/cache-test Sources/Store.swift Sources/Item.swift Sources/Reader.swift Tests/main.swift -o .build/tests
wait $check
.build/tests "$PWD/$(mktemp -d .build/test.XXXXXX)"
