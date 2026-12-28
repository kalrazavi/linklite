#!/bin/bash
# Builds LinkLite on this Mac, puts it in your own Applications folder and opens it.
cd "$(dirname "$0")" || exit 1
weigh() { echo "$1: $(top -l 2 -s 5 -pid "$(pgrep -x LinkLite | head -1)" -stats cpu,idlew,mem 2>/dev/null | tail -1)" >> measure.log; }   # CPU %, wakeups, memory
fail() { echo "STOP: $1" | tee install.log; [ -f build.log ] && cat build.log; read -r -p "Copy the text above. Press Enter to close. " _; exit 1; }
B=$(mktemp -d)/LinkLite.app; D="$HOME/Applications/LinkLite.app"
mkdir -p "$B/Contents/MacOS" && cp Info.plist "$B/Contents/" || fail "could not prepare the app"
clang -fobjc-arc -Os -Wl,-dead_strip,-x -mmacosx-version-min=11.0 -o "$B/Contents/MacOS/LinkLite" main.m -framework Cocoa -framework AVFoundation -framework CoreMedia -framework CoreMediaIO -framework IOKit -weak_framework ServiceManagement 2>build.log || fail "build failed"
codesign -s - --force "$B" 2>>build.log || fail "signing failed"
echo "Measuring... about 15 seconds."; : > measure.log; pgrep -x LinkLite >/dev/null && weigh "old version, idle"
mkdir -p preview; for m in light dark; do "$B/Contents/MacOS/LinkLite" --picture "preview/card_$m.png" $m 2>>build.log; done   # pictures for the README
pkill -x LinkLite; sleep 1
mkdir -p "$HOME/Applications"; rm -rf "$D"; ditto "$B" "$D" || fail "could not copy the app"
open "$D" || fail "could not open the app"
sleep 8; pgrep -x LinkLite >/dev/null || fail "LinkLite closed right after opening"
weigh "new version, idle"; ls -l "$D/Contents/MacOS/LinkLite" >> measure.log
echo "OK 1.11 $(date)" > install.log
echo "LinkLite is running. Its icon shows at the top right whenever the camera is on."
read -r -p "Press Enter to close. " _
