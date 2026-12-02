#!/usr/bin/env bash
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
source_sha=${1:?Pass the frozen commit}
build=${2:?Pass the selected Bridge build}
app="$RUNNER_TEMP/BridgeBuild.noindex/Agent Flow Bridge.app"
output="$RUNNER_TEMP/BridgeRelease.noindex"
framework="$app/Contents/Frameworks/Sparkle.framework"
identity='Developer ID Application: Ethan Sarif-Kattan (T34G959ZG8)'

[[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted ]]
test "$(git -C "$here" rev-parse HEAD)" = "$source_sha"
test -z "$(git -C "$here" status --porcelain)"
test -d "$app"
test ! -e "$output"
key="$("$SPARKLE_TOOLS/generate_keys" --account "$SPARKLE_ACCOUNT" -p)"
[[ "$key" == "$BRIDGE_SPARKLE_PUBLIC_KEY" ]] || {
  echo "The imported Bridge signing key does not match the pinned updater key." >&2
  exit 1
}
mkdir -m 700 "$output"
python3 "$here/release.py" prepare --expected-build "$build" --path "$app" \
  --sparkle-license "$SPARKLE_TOOLS/../LICENSE"

# The standalone host and Sparkle's bare Autoupdate executable sit outside the
# nested-bundle list and need their own hardened signatures before the outer app.
sign() {
  codesign --force --options runtime --timestamp --keychain "$NOTARY_KEYCHAIN" --sign "$identity" "$@"
}
sign "$app/Contents/Helpers/AgentFlowBridgeHost"
sign "$framework/Versions/Current/Autoupdate"
while IFS= read -r -d '' nested; do
  sign "$nested"
done < <(find "$framework" -depth ! -type l \( -name '*.xpc' -o -name '*.app' -o -name '*.dylib' \) -print0)
sign "$framework"
sign --entitlements "$here/bridge.entitlements" "$app"
codesign --verify --deep --strict "$app"

submission="$output/notary-submission.zip"
ditto -c -k --keepParent "$app" "$submission"
xcrun notarytool submit "$submission" --keychain "$NOTARY_KEYCHAIN" --keychain-profile "$NOTARY_PROFILE" \
  --wait --timeout 45m --output-format json > "$output/notary-result.json"
python3 - "$output/notary-result.json" <<'PY'
import json, sys
with open(sys.argv[1]) as f:
    if json.load(f).get("status") != "Accepted":
        sys.exit("Apple did not accept the Bridge notarization submission.")
PY
xcrun stapler staple "$app"
rm -- "$submission"
cdhash="$(
  python3 "$here/release.py" verify-bundle --expected-build "$build" --path "$app" | tail -1
)"

archive="$output/$BRIDGE_ARCHIVE"
ditto -c -k --keepParent "$app" "$archive"
feed_dir="$output/FeedInput.noindex"
mkdir "$feed_dir"
ditto "$archive" "$feed_dir/$BRIDGE_ARCHIVE"
feed="$output/bridge-appcast.xml"
download_prefix="https://github.com/$GITHUB_REPOSITORY/releases/download/$BRIDGE_TAG/"
"$SPARKLE_TOOLS/generate_appcast" --ed-key-file "$SPARKLE_KEY_FILE" --maximum-deltas 0 \
  --download-url-prefix "$download_prefix" -o "$feed" "$feed_dir"
# generate_appcast signs the feed when the app requires it. The independent
# archive verifier requires that native Sparkle signature and the archive signature.
python3 "$here/release.py" receipt --expected-build "$build" --path "$output" --source "$source_sha" --cdhash "$cdhash"
python3 "$here/release.py" verify-archive --expected-build "$build" --path "$output" --source "$source_sha"
