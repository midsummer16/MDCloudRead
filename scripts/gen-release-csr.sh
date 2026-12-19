#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE="$(cd "${SCRIPT_DIR}/.." && pwd)"
SIGN_DIR="${WORKSPACE}/.signing"

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/env.sh"

FORCE=false
if [ "${1:-}" = "--force" ]; then
  FORCE=true
elif [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  cat <<'EOF'
用法: ./scripts/gen-release-csr.sh [--force]

本地生成 HarmonyOS 上架发布密钥库 (.signing/release.p12) 与证书签名请求 (.signing/release.csr)。
可通过环境变量 SIGN_PASSWORD 预先传入密码（长度 >= 8 位）。
EOF
  exit 0
fi

if [ ! -f "${HAP_SIGN_TOOL_JAR}" ]; then
  echo "[错误] 未找到 hap-sign-tool.jar (${HAP_SIGN_TOOL_JAR})，请先完成 make setup。" >&2
  exit 1
fi

mkdir -p "${SIGN_DIR}"
chmod 700 "${SIGN_DIR}"

P12_FILE="${SIGN_DIR}/release.p12"
CSR_FILE="${SIGN_DIR}/release.csr"
KEY_ALIAS="${KEY_ALIAS:-releasekey}"
ENV_FILE="${SIGN_DIR}/.signing-release.env"
ENV_EXAMPLE="${SIGN_DIR}/.signing-release.env.example"

if [ -f "${P12_FILE}" ] && [ "${FORCE}" != true ]; then
  echo "[提示] ${P12_FILE} 已存在；如需重新生成请运行: ./scripts/gen-release-csr.sh --force"
  exit 0
fi

PASSWORD="${SIGN_PASSWORD:-}"
if [ -z "${PASSWORD}" ]; then
  read -rsp "请设置【发布】密钥库与私钥密码（至少 8 位，建议妥善备份）: " PASSWORD
  echo ""
  read -rsp "请再次输入确认密码: " PASSWORD_CONFIRM
  echo ""
  if [ "${PASSWORD}" != "${PASSWORD_CONFIRM}" ]; then
    echo "[错误] 两次输入的密码不一致。" >&2
    exit 1
  fi
fi

if [ "${#PASSWORD}" -lt 8 ]; then
  echo "[错误] 密码长度至少需要 8 位字符。" >&2
  exit 1
fi

rm -f "${P12_FILE}" "${CSR_FILE}"

echo "==> 正在生成 Release ECC NIST-P-256 密钥对 (${P12_FILE})..."
java ${HAP_SIGN_JVM_OPTS} -jar "${HAP_SIGN_TOOL_JAR}" generate-keypair \
  -keyAlias "${KEY_ALIAS}" \
  -keyAlg "ECC" \
  -keySize "NIST-P-256" \
  -keystoreFile "${P12_FILE}" \
  -keyPwd "${PASSWORD}" \
  -keystorePwd "${PASSWORD}"

echo "==> 正在生成 Release 证书请求文件 (${CSR_FILE})..."
java ${HAP_SIGN_JVM_OPTS} -jar "${HAP_SIGN_TOOL_JAR}" generate-csr \
  -keyAlias "${KEY_ALIAS}" \
  -subject "C=CN,O=ZTT,OU=Mobile,CN=${KEY_ALIAS}" \
  -signAlg "SHA256withECDSA" \
  -keystoreFile "${P12_FILE}" \
  -keyPwd "${PASSWORD}" \
  -keystorePwd "${PASSWORD}" \
  -outFile "${CSR_FILE}"

cat > "${ENV_EXAMPLE}" <<EOF
# 复制并按实际文件名填写后保存为 .signing/.signing-release.env
KEYSTORE_FILE="${SIGN_DIR}/release.p12"
KEY_ALIAS="${KEY_ALIAS}"
KEY_PWD="替换为你的发布密钥密码"
KEYSTORE_PWD="替换为你的发布密钥库密码"
APP_CERT_FILE="${SIGN_DIR}/release.cer"
PROFILE_FILE="${SIGN_DIR}/release.p7b"
EOF

if [ ! -f "${ENV_FILE}" ] || [ "${FORCE}" = true ]; then
  cat > "${ENV_FILE}" <<EOF
KEYSTORE_FILE="${P12_FILE}"
KEY_ALIAS="${KEY_ALIAS}"
KEY_PWD="${PASSWORD}"
KEYSTORE_PWD="${PASSWORD}"
APP_CERT_FILE="${SIGN_DIR}/release.cer"
PROFILE_FILE="${SIGN_DIR}/release.p7b"
EOF
  chmod 600 "${ENV_FILE}"
fi

cat <<EOF

==> Release 密钥与 CSR 生成成功！下一步请前往 AppGallery Connect 申请正式发布证书与 Profile：
  1. 打开 AppGallery Connect: https://developer.huawei.com/consumer/cn/service/josp/agc/index.html
  2. 在【用户与访问 -> 证书管理】上传 ${CSR_FILE} 申请【发布证书】，下载后重命名为:
     ${SIGN_DIR}/release.cer
  3. 在【我的项目 -> MD云阅读 (com.ztt.CloudRead) -> HarmonyOS应用 -> HAP Provision Profile管理】申请【发布 Profile】（绑定发布证书），下载后重命名为:
     ${SIGN_DIR}/release.p7b
  4. 执行签名打包生成可上架的 Release .app 与 .hap：
     make sign-release
EOF
