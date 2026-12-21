Develop
========

Tests
------

```sh
scripts/test.sh
```

This runs the unit tests (`NooTests`) the same way CI does. It signs ad hoc, so it needs no certificate, and it
builds under the bundle identifier `tanin.noo.tests` without the sandbox, so it works while an installed Noo is running.

While hosting tests, Noo doesn't install its event tap or show a window (see `AppDelegate.isRunningTests`).

The UI tests (`NooUITests`) need Accessibility, so they only run from Xcode. Also go through the manual checklist
under "Testing" in README.md.

CI
---

`.github/workflows/ci.yml` runs on every pull request and push to `master`. It runs the unit tests and archives the
release build (signed ad hoc), then checks it with `release/verify-app.sh`.

Release
--------

1. Bump `CFBundleShortVersionString` and `CFBundleVersion` in `Noo/Info.plist`, and merge.
2. Publish a GitHub release whose tag is `v<CFBundleShortVersionString>`, for example `v3.4`.
   The **Release** workflow builds a Developer ID-signed, notarized `Noo-<version>.dmg` and attaches it to the release.
3. In the Actions tab, run **Publish to TestFlight** on that tag. It builds the Mac App Store package and uploads
   it to App Store Connect. The build shows up in TestFlight once Apple has processed it. Each run gets its own
   build number, `<CFBundleVersion>.<run number>.<attempt>`.

Both scripts also run locally: `release/release-direct.sh` (set `SKIP_NOTARIZE=1` to try it without notarizing)
and `release/release-app-store.sh`.

### Mac App Store provisioning profile

`release/release-app-store.sh` needs the Mac App Store provisioning profile for `tanin.noo` at
`release/AppStore.provisionprofile`. Create it at https://developer.apple.com/account/resources/profiles
(Distribution → Mac App Store Connect, App ID `tanin.noo`), download it, and commit it. It holds no secret.

### Secrets

| Secret | Used by | What |
|---|---|---|
| `DEVELOPER_ID_CERTIFICATE_P12_BASE64` | Release | The "Developer ID Application" certificate and its key, exported as .p12, base64 encoded |
| `DEVELOPER_ID_CERTIFICATE_PASSWORD` | Release | The password of that .p12 |
| `APP_STORE_CERTIFICATES_P12_BASE64` | Publish to TestFlight | The "3rd Party Mac Developer Application" and "3rd Party Mac Developer Installer" certificates and keys, exported together as one .p12, base64 encoded |
| `APP_STORE_CERTIFICATES_PASSWORD` | Publish to TestFlight | The password of that .p12 |
| `NOTARY_APPLE_ID` | Both | The Apple ID that notarizes and uploads |
| `NOTARY_PASSWORD` | Both | An app-specific password for that Apple ID (https://account.apple.com) |

To base64 encode a .p12: `base64 -i certificate.p12 | pbcopy`.
