#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Re-sign the LineageOS WebView (arm64) with the yunluo WebView key.
#
# Fetches the latest webview.apk from
# LineageOS/android_external_chromium-webview_prebuilt_arm64 (Git LFS),
# checks size, sha256 and the original signer, signs it again with the
# key that signs the system WebView in yunluo builds and checks the result.
#
# Usage: webview-sign.sh <out-dir>
#
# Environment:
#   WEBVIEW_KEY_PK8   path to the private key (PKCS#8 DER)
#   WEBVIEW_CERT_PEM  path to the certificate (PEM)
#   BUILD_TOOLS       Android build-tools dir (apksigner, aapt2, zipalign)
#   WEBVIEW_COMMIT    optional: commit of the prebuilt repo (default: main)
#
# Writes to <out-dir>: the signed APK, SHA256SUMS and webview.env
# (VERSION, VERSION_CODE, APK, SHA256, SIZE, COMMIT) for the workflow.

set -euo pipefail

OUT=${1:?usage: webview-sign.sh <out-dir>}
: "${WEBVIEW_KEY_PK8:?}" "${WEBVIEW_CERT_PEM:?}" "${BUILD_TOOLS:?}"

REPO=LineageOS/android_external_chromium-webview_prebuilt_arm64
LFS=https://review.lineageos.org/LineageOS/android_external_chromium-webview_prebuilt_arm64.git/info/lfs/objects/batch
# Public Chromium debug key (build/android/chromium-debug.keystore).
# LineageOS signs the prebuilt with it; anything else means the upstream
# process changed and a human has to look.
UPSTREAM_CERT=32a2fc74d731105859e5a85df16d95f102d85b22099b8064c5d8915c61dad1e0
PACKAGE=com.android.webview
UA=webview-sign

mkdir -p "$OUT"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# With GH_TOKEN (set in the workflow) the GitHub API calls are authenticated;
# anonymous calls from shared runner IPs run into the rate limit.
auth=()
[[ -n ${GH_TOKEN:-} ]] && auth=(-H "Authorization: Bearer $GH_TOKEN")
api() { curl -fsSL -A "$UA" "${auth[@]}" -H "Accept: application/vnd.github+json" "$@"; }

commit=${WEBVIEW_COMMIT:-$(api "https://api.github.com/repos/$REPO/commits/main" | jq -r .sha)}
[[ $commit =~ ^[0-9a-f]{40}$ ]] || { echo "no upstream commit: '$commit'" >&2; exit 1; }
echo "prebuilt commit: $commit"

# Git LFS pointer of webview.apk
api -H "Accept: application/vnd.github.raw" \
    "https://api.github.com/repos/$REPO/contents/webview.apk?ref=$commit" > "$work/pointer"
oid=$(sed -n 's/^oid sha256:\([0-9a-f]\{64\}\)$/\1/p' "$work/pointer")
size=$(sed -n 's/^size \([0-9]\+\)$/\1/p' "$work/pointer")
[[ -n $oid && -n $size ]] || { echo "no LFS pointer for webview.apk" >&2; exit 1; }
echo "lfs object: $oid ($size bytes)"

href=$(jq -n --arg oid "$oid" --argjson size "$size" \
        '{operation:"download",transfers:["basic"],objects:[{oid:$oid,size:$size}]}' |
       curl -fsSL -A "$UA" \
            -H "Accept: application/vnd.git-lfs+json" \
            -H "Content-Type: application/vnd.git-lfs+json" \
            --data @- "$LFS" |
       jq -r '.objects[0].actions.download.href // empty')
[[ -n $href ]] || { echo "LFS server returned no download URL" >&2; exit 1; }

curl -fsSL -A "$UA" --retry 3 -o "$work/upstream.apk" "$href"
[[ $(stat -c %s "$work/upstream.apk") == "$size" ]] || { echo "size mismatch" >&2; exit 1; }
echo "$oid  $work/upstream.apk" | sha256sum -c --quiet -

signer() {
    local out
    if ! out=$("$BUILD_TOOLS/apksigner" verify --print-certs "$1" 2>&1); then
        printf 'apksigner verify failed for %s:\n%s\n' "$1" "$out" >&2
        return 1
    fi
    sed -n 's/^Signer #1 certificate SHA-256 digest: //p' <<<"$out"
}

up=$(signer "$work/upstream.apk")
[[ $up == "$UPSTREAM_CERT" ]] || { echo "unexpected upstream signer: $up" >&2; exit 1; }

# Write to a file first: "| head -1" would end aapt2 with SIGPIPE (pipefail).
"$BUILD_TOOLS/aapt2" dump badging "$work/upstream.apk" > "$work/badging"
badging=$(sed -n '1p' "$work/badging")
pkg=$(sed -n "s/.*package: name='\([^']*\)'.*/\1/p" <<<"$badging")
version=$(sed -n "s/.*versionName='\([^']*\)'.*/\1/p" <<<"$badging")
code=$(sed -n "s/.*versionCode='\([^']*\)'.*/\1/p" <<<"$badging")
[[ $pkg == "$PACKAGE" ]] || { echo "unexpected package: $pkg" >&2; exit 1; }
[[ $version =~ ^[0-9]+(\.[0-9]+){3}$ ]] || { echo "unexpected version: $version" >&2; exit 1; }
echo "package $pkg $version ($code)"

apk=webview-$version-yunluo-arm64.apk
# The upstream APK has no v1 files; apksigner replaces the v2/v3 signature
# and keeps the alignment.
"$BUILD_TOOLS/apksigner" sign \
    --key "$WEBVIEW_KEY_PK8" --cert "$WEBVIEW_CERT_PEM" \
    --out "$OUT/$apk" "$work/upstream.apk"
rm -f "$OUT/$apk.idsig"

own=$(openssl x509 -in "$WEBVIEW_CERT_PEM" -outform der | sha256sum | cut -d' ' -f1)
[[ $(signer "$OUT/$apk") == "$own" ]] || { echo "signed APK has the wrong signer" >&2; exit 1; }
"$BUILD_TOOLS/apksigner" verify "$OUT/$apk"
"$BUILD_TOOLS/zipalign" -c -P 16 4 "$OUT/$apk"

sha=$(cd "$OUT" && sha256sum "$apk" | tee SHA256SUMS | cut -d' ' -f1)
cat > "$OUT/webview.env" <<EOF
VERSION=$version
VERSION_CODE=$code
APK=$apk
SHA256=$sha
SIZE=$(stat -c %s "$OUT/$apk")
COMMIT=$commit
EOF
cat "$OUT/webview.env"
