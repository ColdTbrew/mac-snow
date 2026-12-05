#!/bin/bash
set -euo pipefail
if [ -z "${MACSNOW_SIGN_P12:-}" ] || [ -z "${MACSNOW_SIGN_P12_PASSWORD:-}" ]; then
  echo "note: 서명 인증서 시크릿이 없어서 애드혹으로 서명해요." >&2; echo ""; exit 0
fi
KC="${RUNNER_TEMP:-/tmp}/macsnow-signing.keychain-db"
KC_PASS="$(openssl rand -hex 16)"
P12="${RUNNER_TEMP:-/tmp}/macsnow-signing.p12"
printf '%s' "$MACSNOW_SIGN_P12" | base64 --decode > "$P12"
security create-keychain -p "$KC_PASS" "$KC" >/dev/null
security set-keychain-settings -lut 21600 "$KC"
security unlock-keychain -p "$KC_PASS" "$KC"
security import "$P12" -k "$KC" -P "$MACSNOW_SIGN_P12_PASSWORD" -T /usr/bin/codesign >/dev/null
rm -f "$P12"
security set-key-partition-list -S apple-tool:,apple: -s -k "$KC_PASS" "$KC" >/dev/null
security list-keychains -d user -s "$KC" $(security list-keychains -d user | tr -d '"')
ID="$(security find-identity -p codesigning "$KC" | awk '/MacSnow Self-Signed Code Signing/ {print $2; exit}')"
[ -n "$ID" ] || { echo "키체인에서 서명 ID를 못 찾았어요" >&2; exit 1; }
echo "$ID"
