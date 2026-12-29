#!/bin/zsh
# Builds and runs the checks in Tests. Uses dummy files in a temporary folder.
set -e
cd "${0:A:h}"
mkdir -p .build
swiftc -swift-version 5 -module-cache-path .build/cache-test Sources/Store.swift Sources/Item.swift Sources/Reader.swift Tests/main.swift -o .build/tests
.build/tests "$PWD/$(mktemp -d .build/test.XXXXXX)"
