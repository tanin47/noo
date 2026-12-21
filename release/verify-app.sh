#!/bin/sh
#
# Checks a built Noo.app before it's shipped: the bundle identifier, that it runs on Apple silicon and Intel,
# the App Sandbox (the Mac App Store requires it) and the hardened runtime (notarization requires it).
#
# Usage: release/verify-app.sh <path to Noo.app>

set -eu

app="$1"

fail() {
  echo "error: $1" >&2
  exit 1
}

[ -d "$app" ] || fail "$app doesn't exist."

bundle_id=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")
[ "$bundle_id" = "tanin.noo" ] || fail "The bundle identifier is '$bundle_id', not 'tanin.noo'."

archs=$(lipo -archs "$app/Contents/MacOS/Noo")
case "$archs" in
  *arm64*x86_64* | *x86_64*arm64*) ;;
  *) fail "Noo should run on Apple silicon and Intel, but it's built for '$archs'." ;;
esac

if [ -e "$app/Contents/MacOS/Noo.debug.dylib" ]; then
  fail "This is a debug build (it has Noo.debug.dylib)."
fi

entitlements=$(codesign -d --entitlements - --xml "$app" 2> /dev/null)
echo "$entitlements" | grep -q "com.apple.security.app-sandbox" || fail "The app isn't sandboxed."
if echo "$entitlements" | grep -q "com.apple.security.get-task-allow"; then
  fail "The app has get-task-allow, which only debug builds should have."
fi

codesign -dv "$app" 2>&1 | grep -q "flags=.*runtime" || fail "The app isn't signed with the hardened runtime."

echo "$app: $bundle_id, $archs, sandboxed, hardened runtime"
