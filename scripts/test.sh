#!/bin/sh
#
# Runs the unit tests (NooTests). CI runs this too.
#
# Usage: scripts/test.sh [extra xcodebuild arguments]
#
# The test build is signed ad hoc, so it needs no certificate. It's also built without the sandbox and under its
# own bundle identifier: a sandboxed ad-hoc build can't use the container of an installed Noo, and LaunchServices
# won't start a second app with the bundle identifier of a running one.
#
# The UI tests (NooUITests) aren't run: they need Accessibility, which can't be granted unattended.

set -eu

cd "$(dirname "$0")/.."

xcodebuild test \
  -project Noo.xcodeproj \
  -scheme Debug \
  -destination 'platform=macOS' \
  -only-testing:NooTests \
  DEVELOPMENT_TEAM="" \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGN_ENTITLEMENTS="" \
  PRODUCT_BUNDLE_IDENTIFIER=tanin.noo.tests \
  "$@"
