#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE="$(cd "${SCRIPT_DIR}/.." && pwd)"
SIGN_DIR="${WORKSPACE}/.signing"
SIGN_ENV="${SIGN_DIR}/.signing.env"

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/env.sh"

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  cat <<'EOF'
用法: ./scripts/sign.sh [未签名hap路径]

默认读取 app/entry/build/default/outputs/default/entry-default-unsigned.hap，
并使用 .signing/.signing.env 中的配置通过 hap-sign-tool.jar 完成离线签名。
EOF
  exit 0
fi

if [ ! -f "${HAP_SIGN_TOOL_JAR}" ]; then
  echo "[错误] 未找到 hap-sign-tool.jar (${HAP_SIGN_TOOL_JAR})，请先完成 make setup。" >&2
  exit 1
fi

if [ ! -f "${SIGN_ENV}" ]; then
  echo "[错误] 未找到签名配置 ${SIGN_ENV}，请先运行 make gen-csr 生成并配置签名凭据。" >&2
  exit 1
fi

# shellcheck disable=SC1090
source "${SIGN_ENV}"

UNSIGNED_HAP="${1:-${WORKSPACE}/app/entry/build/default/outputs/default/entry-default-unsigned.hap}"
if [ ! -f "${UNSIGNED_HAP}" ]; then
  echo "[错误] 未找到未签名包: ${UNSIGNED_HAP}，请先执行 make build。" >&2
  exit 1
fi

for var_name in KEYSTORE_FILE KEY_ALIAS KEY_PWD KEYSTORE_PWD APP_CERT_FILE PROFILE_FILE; do
  if [ -z "${!var_name:-}" ]; then
    echo "[错误] ${SIGN_ENV} 中缺少变量 ${var_name}。" >&2
    exit 1
  fi
done

for req_file in "${KEYSTORE_FILE}" "${APP_CERT_FILE}" "${PROFILE_FILE}"; do
  if [ ! -f "${req_file}" ]; then
    echo "[错误] 缺少签名文件: ${req_file}" >&2
    echo "       请确认已从 AGC 下载调试证书 (.cer) 和 Profile (.p7b) 并放入 ${SIGN_DIR}/。" >&2
    exit 1
  fi
done

if [[ "${UNSIGNED_HAP}" == *-unsigned.hap ]]; then
  SIGNED_HAP="${UNSIGNED_HAP%-unsigned.hap}-signed.hap"
else
  SIGNED_HAP="${UNSIGNED_HAP%.hap}-signed.hap"
fi

COMPATIBLE_API_VERSION="$(python3 -c '
import re, sys
p = sys.argv[1]
try:
    txt = open(p, encoding="utf-8").read()
    m = re.search(r"\"compatibleSdkVersion\"\s*:\s*\"([^\"]+)\"", txt)
    val = m.group(1) if m else ""
    mp = re.search(r"\((\d+)\)", val)
    if mp:
        print(mp.group(1))
    else:
        md = re.match(r"(\d+)", val.strip())
        print(md.group(1) if md else "12")
except Exception:
    print("12")
' "${WORKSPACE}/app/build-profile.json5")"

echo "==> 正在使用 hap-sign-tool.jar 离线签名 (JVM ${HAP_SIGN_JVM_OPTS}, compatibleVersion=${COMPATIBLE_API_VERSION})..."
java ${HAP_SIGN_JVM_OPTS} -jar "${HAP_SIGN_TOOL_JAR}" sign-app \
  -mode "localSign" \
  -keyAlias "${KEY_ALIAS}" \
  -signAlg "SHA256withECDSA" \
  -appCertFile "${APP_CERT_FILE}" \
  -profileFile "${PROFILE_FILE}" \
  -inFile "${UNSIGNED_HAP}" \
  -outFile "${SIGNED_HAP}" \
  -keystoreFile "${KEYSTORE_FILE}" \
  -keyPwd "${KEY_PWD}" \
  -keystorePwd "${KEYSTORE_PWD}" \
  -compatibleVersion "${COMPATIBLE_API_VERSION}" \
  -signCode "1"

echo "==> 签名完成: ${SIGNED_HAP}"
