#!/bin/sh
# Builds build/Tell.app, runs the self-test and installs it in Applications.
set -e
cd "$(dirname "$0")"
APP=build/Tell.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"
swiftc -O main.swift -o "$APP/Contents/MacOS/Tell"
cp Info.plist "$APP/Contents/"
# Icon: icon.swift draws the 1024px PNG, sips makes the sizes, iconutil packs them
I=build/Tell.iconset; rm -rf "$I"; mkdir -p "$I" "$APP/Contents/Resources"
swiftc icon.swift -o build/mkicon && build/mkicon "$I/icon_512x512@2x.png"
for n in 16 32 128 256 512; do
  sips -z $n $n "$I/icon_512x512@2x.png" --out "$I/icon_${n}x${n}.png" >/dev/null
  [ $n = 512 ] || sips -z $((n*2)) $((n*2)) "$I/icon_512x512@2x.png" --out "$I/icon_${n}x${n}@2x.png" >/dev/null
done
iconutil -c icns "$I" -o "$APP/Contents/Resources/Tell.icns"
# Apple Development cert when there is one, so the notification permission survives rebuilds
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force -s "${ID:--}" "$APP"
"$APP/Contents/MacOS/Tell" --selftest

# Copied next to it first and swapped in, so the taskbar never catches a half-copied app (it showed a blank icon)
rm -rf "/Applications/.Tell.new" && ditto "$APP" "/Applications/.Tell.new" && rm -rf "/Applications/Tell.app" && mv "/Applications/.Tell.new" "/Applications/Tell.app"
# Two copies share one bundle id: forget the build copy, so the Dock, Spotlight and launchers open the installed one
LS=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LS" -u "$PWD/$APP" 2>/dev/null || true; "$LS" -f "/Applications/Tell.app"
