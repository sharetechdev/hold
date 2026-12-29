#!/bin/zsh
# Builds Hold.app for Apple and Intel Macs into .build. Needs Xcode or its command line tools.
set -e
cd "${0:A:h}"
out=.build; app=$out/Hold.app
mkdir -p $app/Contents/MacOS
pids=()
for arch in arm64 x86_64; do
  swiftc -swift-version 5 -O -module-cache-path $out/cache-$arch -target $arch-apple-macosx13.0 Sources/*.swift -o $out/Hold-$arch &
  pids+=$!
done
for p in $pids; do wait $p; done
lipo -create $out/Hold-arm64 $out/Hold-x86_64 -output $app/Contents/MacOS/Hold
cp Info.plist $app/Contents/Info.plist
codesign --force --options runtime --sign - $app
codesign --verify --strict $app
echo "Built $app"
