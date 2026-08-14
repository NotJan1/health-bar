#!/bin/bash
#
# Signs, notarises and staples Health Bar for distribution to other people.
# Requires a paid Apple Developer Program membership; the ad-hoc signature
# that build-app.sh applies is only good on the machine that built it.
#
# One-time setup
# --------------
# 1. Enrol at developer.apple.com/programs ($99/yr).
# 2. Create a "Developer ID Application" certificate and install it in your
#    login keychain (Xcode › Settings › Accounts › Manage Certificates › +,
#    or generate a CSR in Keychain Access and upload it on the developer site).
#    Confirm it is present:
#
#      security find-identity -v -p codesigning
#
# 3. Create an app-specific password at appleid.apple.com (Sign-In and
#    Security › App-Specific Passwords) — your normal Apple ID password will
#    not work.
# 4. Store the notary credentials once, under a profile name this script uses:
#
#      xcrun notarytool store-credentials "healthbar-notary" \
#        --apple-id "you@example.com" \
#        --team-id "YOURTEAMID" \
#        --password "abcd-efgh-ijkl-mnop"
#
# Then just run:  ./scripts/notarize.sh
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/build/Health Bar.app"
ZIP="$ROOT/build/HealthBar.zip"
PROFILE="${NOTARY_PROFILE:-healthbar-notary}"

# Pick the Developer ID automatically unless one was given explicitly.
# `|| true` matters: with `set -e` and pipefail, grep finding nothing would
# abort the script before the explanatory error below could print.
IDENTITY="${SIGNING_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
  IDENTITY=$(security find-identity -v -p codesigning \
    | grep "Developer ID Application" | head -1 | sed 's/.*"\(.*\)"/\1/') || true
fi

if [ -z "$IDENTITY" ]; then
  echo "error: no 'Developer ID Application' certificate found." >&2
  echo "       Run: security find-identity -v -p codesigning" >&2
  exit 1
fi
echo "==> signing as: $IDENTITY"

"$ROOT/scripts/build-app.sh" release

# Re-sign over build-app.sh's ad-hoc signature with the real identity.
#
#   --options runtime  enables the hardened runtime, which notarisation
#                      REQUIRES; without it the submission is rejected.
#   --timestamp        embeds a secure timestamp, also required.
#
# Health Bar needs no entitlements: it neither JITs nor loads unsigned
# libraries, and IOKit reads are unaffected by the hardened runtime.
echo "==> codesign"
codesign --force --deep --options runtime --timestamp \
  --sign "$IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"

# Notarisation is submitted as an archive, so zip first.
echo "==> packaging for submission"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

echo "==> submitting to Apple (this usually takes a few minutes)"
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait

# Staple the ticket to the .app, not the zip — a zip cannot be stapled. The
# ticket lets Gatekeeper verify the app offline, so first launch works even
# without a network connection.
echo "==> stapling"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"

# Re-zip AFTER stapling so the distributed archive contains the ticket.
echo "==> repackaging stapled app"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

echo "==> Gatekeeper assessment"
spctl --assess --type exec -vvv "$APP"

echo
echo "Done: $ZIP"
echo "This build opens on other Macs with no warning and no xattr command."
