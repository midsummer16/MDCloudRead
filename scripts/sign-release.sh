#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE="$(cd "${SCRIPT_DIR}/.." && pwd)"
SIGN_DIR="${WORKSPACE}/.signing"
SIGN_ENV="${SIGN_DIR}/.signing-release.env"

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/env.sh"

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  cat <<'EOF'
用法: ./scripts/sign-release.sh [release未签名hap] [release未签名app]

使用 .signing/.signing-release.env 中的 AGC 发布证书 (.cer) 与发布 Profile (.p7b)，
对 release .hap 签名并重打包签署上架用 release .app，最终输出到 release/v<versionName>/。
EOF
  exit 0
fi

APP_PACKING_TOOL_JAR="${DEVECO_SDK_HOME}/default/openharmony/toolchains/lib/app_packing_tool.jar"

if [ ! -f "${HAP_SIGN_TOOL_JAR}" ]; then
  echo "[错误] 未找到 hap-sign-tool.jar (${HAP_SIGN_TOOL_JAR})，请先完成 make setup。" >&2
  exit 1
fi
if [ ! -f "${APP_PACKING_TOOL_JAR}" ]; then
  echo "[错误] 未找到 app_packing_tool.jar (${APP_PACKING_TOOL_JAR})，请检查 SDK 工具链。" >&2
  exit 1
fi

if [ ! -f "${SIGN_ENV}" ]; then
  cat >&2 <<EOF
[错误] 未找到 Release 签名配置: ${SIGN_ENV}
请按以下步骤完成准备：
  1. 运行 make gen-release-csr 生成发布密钥库 (.signing/release.p12) 与请求文件 (.signing/release.csr)
  2. 在 AGC 后台申请发布证书与发布 Profile，下载并保存为:
     ${SIGN_DIR}/release.cer
     ${SIGN_DIR}/release.p7b
  3. 再次运行 make sign-release
EOF
  exit 1
fi

# shellcheck disable=SC1090
source "${SIGN_ENV}"

for var_name in KEYSTORE_FILE KEY_ALIAS KEY_PWD KEYSTORE_PWD APP_CERT_FILE PROFILE_FILE; do
  if [ -z "${!var_name:-}" ]; then
    echo "[错误] ${SIGN_ENV} 中缺少变量 ${var_name}。" >&2
    exit 1
  fi
done

for req_file in "${KEYSTORE_FILE}" "${APP_CERT_FILE}" "${PROFILE_FILE}"; do
  if [ ! -f "${req_file}" ]; then
    echo "[错误] 缺少 Release 签名文件: ${req_file}" >&2
    echo "       请确认已从 AGC 申请并下载【发布证书 (.cer)】与【发布 Profile (.p7b)】放入 ${SIGN_DIR}/。" >&2
    exit 1
  fi
done

VERSION_NAME="$(python3 -c '
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
print((data.get("app") or {}).get("versionName") or "1.0.0")
' "${WORKSPACE}/app/AppScope/app.json5")"

COMPATIBLE_API_VERSION="$(python3 -c '
import re, sys
txt = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r"\"compatibleSdkVersion\"\s*:\s*\"([^\"]+)\"", txt)
val = m.group(1) if m else ""
mp = re.search(r"\((\d+)\)", val)
if mp:
    print(mp.group(1))
else:
    md = re.match(r"(\d+)", val.strip())
    print(md.group(1) if md else "12")
' "${WORKSPACE}/app/build-profile.json5")"

RELEASE_DIR="${WORKSPACE}/release/v${VERSION_NAME}"
mkdir -p "${RELEASE_DIR}"

UNSIGNED_HAP="${1:-${WORKSPACE}/app/entry/build/default/outputs/default/entry-default-unsigned.hap}"
if [ ! -f "${UNSIGNED_HAP}" ] && [ -f "${RELEASE_DIR}/MDCloudRead-${VERSION_NAME}-release-unsigned.hap" ]; then
  UNSIGNED_HAP="${RELEASE_DIR}/MDCloudRead-${VERSION_NAME}-release-unsigned.hap"
fi
if [ ! -f "${UNSIGNED_HAP}" ]; then
  echo "[错误] 未找到未签名 Release .hap (${UNSIGNED_HAP})，请先运行 make build-app。" >&2
  exit 1
fi

UNSIGNED_APP="${2:-${WORKSPACE}/app/build/outputs/default/app-default-unsigned.app}"
if [ ! -f "${UNSIGNED_APP}" ] && [ -f "${RELEASE_DIR}/MDCloudRead-${VERSION_NAME}-release-unsigned.app" ]; then
  UNSIGNED_APP="${RELEASE_DIR}/MDCloudRead-${VERSION_NAME}-release-unsigned.app"
fi
if [ ! -f "${UNSIGNED_APP}" ]; then
  echo "[错误] 未找到未签名 Release .app (${UNSIGNED_APP})，请先运行 make build-app。" >&2
  exit 1
fi

SIGNED_HAP="${RELEASE_DIR}/MDCloudRead-${VERSION_NAME}-release-signed.hap"
SIGNED_APP="${RELEASE_DIR}/MDCloudRead-${VERSION_NAME}-release-signed.app"

WORK_TMP="$(mktemp -d)"
trap 'rm -rf "${WORK_TMP}"' EXIT

echo "==> [1/4] 正在签名 Release HAP (compatibleVersion=${COMPATIBLE_API_VERSION})..."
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

echo "==> [2/4] 正在解包元信息并重组已签名 HAP 为未签名 .app 容器..."
UNPACK_DIR="${WORK_TMP}/app_unpack"
HAP_STAGE_DIR="${WORK_TMP}/hap_stage"
mkdir -p "${UNPACK_DIR}" "${HAP_STAGE_DIR}"
unzip -q "${UNSIGNED_APP}" -d "${UNPACK_DIR}"
cp "${SIGNED_HAP}" "${HAP_STAGE_DIR}/entry-default.hap"

PACK_ARGS=(
  --mode app
  --hap-path "${HAP_STAGE_DIR}/entry-default.hap"
  --out-path "${WORK_TMP}/repacked-unsigned.app"
  --force true
)
if [ -f "${UNPACK_DIR}/pack.info" ]; then
  PACK_ARGS+=(--pack-info-path "${UNPACK_DIR}/pack.info")
fi
if [ -f "${UNPACK_DIR}/pac.json" ]; then
  PACK_ARGS+=(--pac-json-path "${UNPACK_DIR}/pac.json")
fi
if [ -e "${UNPACK_DIR}/pack.res" ]; then
  PACK_ARGS+=(--pack-res-path "${UNPACK_DIR}/pack.res")
fi

java ${HAP_SIGN_JVM_OPTS} -jar "${APP_PACKING_TOOL_JAR}" "${PACK_ARGS[@]}"

echo "==> [3/4] 正在对 Release .app 进行上架签名 (-inForm zip, -signCode 0)..."
java ${HAP_SIGN_JVM_OPTS} -jar "${HAP_SIGN_TOOL_JAR}" sign-app \
  -mode "localSign" \
  -keyAlias "${KEY_ALIAS}" \
  -signAlg "SHA256withECDSA" \
  -appCertFile "${APP_CERT_FILE}" \
  -profileFile "${PROFILE_FILE}" \
  -inForm "zip" \
  -inFile "${WORK_TMP}/repacked-unsigned.app" \
  -outFile "${SIGNED_APP}" \
  -keystoreFile "${KEYSTORE_FILE}" \
  -keyPwd "${KEY_PWD}" \
  -keystorePwd "${KEYSTORE_PWD}" \
  -signCode "0"

echo "==> [4/4] 正在校验签名完整性..."
VERIFY_DIR="${WORK_TMP}/verify"
mkdir -p "${VERIFY_DIR}"
java ${HAP_SIGN_JVM_OPTS} -jar "${HAP_SIGN_TOOL_JAR}" verify-app \
  -inFile "${SIGNED_HAP}" \
  -outCertChain "${VERIFY_DIR}/hap.cer" \
  -outProfile "${VERIFY_DIR}/hap.p7b"

java ${HAP_SIGN_JVM_OPTS} -jar "${HAP_SIGN_TOOL_JAR}" verify-app \
  -inForm "zip" \
  -inFile "${SIGNED_APP}" \
  -outCertChain "${VERIFY_DIR}/app.cer" \
  -outProfile "${VERIFY_DIR}/app.p7b"

echo ""
echo "==> Release 正式签名包生成并校验成功！可直接用于 AGC 上架或校验："
ls -lh "${SIGNED_HAP}" "${SIGNED_APP}"
(cd "${RELEASE_DIR}" && sha256sum ./*.hap ./*.app > SHA256SUMS.txt 2>/dev/null || true)
echo "==> 校验摘要已更新: ${RELEASE_DIR}/SHA256SUMS.txt"
