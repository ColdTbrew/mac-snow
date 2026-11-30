#!/bin/bash
# 고정 자체 서명 인증서 만들기 (한 번만): ./tools/make_signing_cert.sh [출력 폴더]
# 애드혹 서명은 빌드마다 cdhash가 바뀌어서 업데이트할 때마다 손쉬운 사용 권한이 풀려요.
# 같은 인증서로 계속 서명하면 지정 요구사항(DR)이 "identifier + certificate leaf"로 고정돼서
# 한 번 허용한 권한이 다음 업데이트에도 유지돼요.
# 결과: <폴더>/macsnow-signing.p12 (개인키 포함, 절대 커밋하지 마세요)와 그 base64 파일.
# 비밀번호는 MACSNOW_SIGN_P12_PASSWORD 환경 변수로 주거나, 없으면 새로 만들어 <폴더>/p12-password.txt에 저장해요.
# 화면에는 키나 비밀번호를 출력하지 않아요.
set -euo pipefail
OUT="${1:-$HOME/.macsnow-signing}"
CN="MacSnow Self-Signed Code Signing"
umask 077
mkdir -p "$OUT"
[ -e "$OUT/macsnow-signing.p12" ] && { echo "$OUT/macsnow-signing.p12가 이미 있어요. 인증서를 바꾸면 모두가 권한을 다시 줘야 하니 지우지 말고 그대로 쓰세요." >&2; exit 1; }
PASS="${MACSNOW_SIGN_P12_PASSWORD:-}"
if [ -z "$PASS" ]; then
  PASS="$(openssl rand -base64 24)"
  printf '%s' "$PASS" > "$OUT/p12-password.txt"
fi
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/cert.cnf" <<CNF
[req]
distinguished_name = dn
prompt = no
x509_extensions = ext
[dn]
CN = $CN
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
CNF
openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -sha256 \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/cert.cnf" 2>/dev/null
# macOS security import는 OpenSSL 3 기본(AES) p12를 못 읽을 수 있어서 가능하면 -legacy로 만들어요.
LEGACY=""; openssl pkcs12 -help 2>&1 | grep -q -- '-legacy' && LEGACY="-legacy"
openssl pkcs12 -export $LEGACY -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$CN" \
  -out "$OUT/macsnow-signing.p12" -passout "pass:$PASS"
base64 < "$OUT/macsnow-signing.p12" | tr -d '\n' > "$OUT/macsnow-signing.p12.base64"
echo "만들었어요: $OUT/macsnow-signing.p12 (+ .base64)"
echo "인증서 SHA-1(공개 정보): $(openssl x509 -in "$TMP/cert.pem" -noout -fingerprint -sha1 | cut -d= -f2 | tr -d :)"
echo "다음: 저장소 시크릿 MACSNOW_SIGN_P12 = .base64 파일 내용, MACSNOW_SIGN_P12_PASSWORD = 비밀번호"
echo "  gh secret set MACSNOW_SIGN_P12 -R ColdTbrew/mac-snow < \"$OUT/macsnow-signing.p12.base64\""
echo "  gh secret set MACSNOW_SIGN_P12_PASSWORD -R ColdTbrew/mac-snow < \"$OUT/p12-password.txt\""
echo "p12는 안전한 곳(비밀번호 관리자 등)에 백업해 두세요. 잃어버리면 새 인증서로 바뀌고 모두 권한을 한 번 다시 줘야 해요."
