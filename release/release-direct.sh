#!/bin/sh
#
# Builds the direct-download release: a Developer ID-signed, notarized Noo.app (Apple silicon and Intel) in a
# disk image (.dmg). The Release workflow (.github/workflows/release.yml) runs this when a GitHub release is
# published, and attaches the disk image to it. See "Release" in DEVELOP.md.
#
# Usage: release/release-direct.sh
#
# Environment variables:
#   RELEASE_TAG         Tag of the GitHub release the disk image will be attached to (default: v<app version>).
#                       It must be v<app version>.
#   SKIP_NOTARIZE=1     Skip notarization. Only for trying the build on this Mac; never publish the result.
#   NOTARY_PROFILE      notarytool keychain profile to notarize with (default: noo-notary).
#   NOTARY_APPLE_ID, NOTARY_PASSWORD
#                       Notarize with this Apple ID and app-specific password instead of a keychain profile.
#
# The keychain must hold the "Developer ID Application" certificate of the team below.

set -eu

cd "$(dirname "$0")/.."

team_id=S6482XAL5E
build_dir="build/direct"
archive="$build_dir/Noo.xcarchive"
export_dir="$build_dir/export"
dist_dir="$build_dir/dist"
app="$export_dir/Noo.app"

rm -rf "$build_dir"
mkdir -p "$dist_dir"

version=$(plutil -extract CFBundleShortVersionString raw Noo/Info.plist)
build=$(plutil -extract CFBundleVersion raw Noo/Info.plist)
tag="${RELEASE_TAG:-v$version}"
if [ "$tag" != "v$version" ]; then
  echo "error: The release tag is $tag, but the app's version is $version. The tag must be v$version." >&2
  exit 1
fi
dmg="$dist_dir/Noo-$version.dmg"

# Signing with Developer ID from the start (instead of Xcode's automatic signing) needs only the certificate
# in a keychain, not an Apple account in Xcode, so it also works on CI.
echo "==> Archiving $version ($build)"
xcodebuild archive \
  -project Noo.xcodeproj \
  -scheme Release \
  -destination 'generic/platform=macOS' \
  -archivePath "$archive" \
  -derivedDataPath "$build_dir/DerivedData" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="Developer ID Application" \
  DEVELOPMENT_TEAM="$team_id" \
  > "$build_dir/archive.log" 2>&1 || { tail -40 "$build_dir/archive.log"; exit 1; }

echo "==> Exporting with Developer ID"
xcodebuild -exportArchive \
  -archivePath "$archive" \
  -exportOptionsPlist release/ExportOptions.plist \
  -exportPath "$export_dir" \
  > "$build_dir/export.log" 2>&1 || { tail -40 "$build_dir/export.log"; exit 1; }

echo "==> Verifying"
release/verify-app.sh "$app"
codesign --verify --deep --strict "$app"

# Submits a file to Apple's notary service and waits for the result.
notarize() {
  if [ -n "${NOTARY_APPLE_ID:-}" ]; then
    xcrun notarytool submit "$1" \
      --apple-id "$NOTARY_APPLE_ID" --team-id "$team_id" --password "$NOTARY_PASSWORD" --wait
  else
    xcrun notarytool submit "$1" --keychain-profile "${NOTARY_PROFILE:-noo-notary}" --wait
  fi
}

# The app is notarized and stapled first, so the copy people drag out of the disk image carries its own ticket
# and opens even when the Mac is offline. The disk image is then notarized and stapled too, so Gatekeeper
# accepts opening it.
if [ "${SKIP_NOTARIZE:-}" = 1 ]; then
  echo "==> Skipping notarization. Don't publish this build."
else
  echo "==> Notarizing the app (this takes a few minutes)"
  ditto -c -k --sequesterRsrc --keepParent "$app" "$build_dir/notarize.zip"
  notarize "$build_dir/notarize.zip"
  rm "$build_dir/notarize.zip"
  xcrun stapler staple "$app"
  spctl --assess --type execute --verbose "$app"
fi

echo "==> Packaging"
# The disk image holds the app and a link to /Applications to drag it onto.
dmg_root="$build_dir/dmg"
mkdir -p "$dmg_root"
ditto "$app" "$dmg_root/Noo.app"
ln -s /Applications "$dmg_root/Applications"
hdiutil create \
  -volname "Noo" \
  -srcfolder "$dmg_root" \
  -fs HFS+ \
  -format UDZO \
  -ov \
  "$dmg" > "$build_dir/dmg.log" 2>&1 || { tail -40 "$build_dir/dmg.log"; exit 1; }
rm -rf "$dmg_root"
# Signed with the same certificate as the app.
identity=$(codesign -dvv "$app" 2>&1 | sed -n 's/^Authority=\(Developer ID Application: .*\)$/\1/p' | head -1)
codesign --sign "$identity" --timestamp "$dmg"
codesign --verify --strict "$dmg"

if [ "${SKIP_NOTARIZE:-}" != 1 ]; then
  echo "==> Notarizing the disk image"
  notarize "$dmg"
  xcrun stapler staple "$dmg"
  spctl --assess --type open --context context:primary-signature --verbose "$dmg"
fi

echo
echo "Built $version ($build):"
ls -1 "$dist_dir"
