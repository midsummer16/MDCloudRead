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
用法: ./scripts/gen-csr.sh [--force]

本地生成 HarmonyOS 调试密钥库 (.signing/debug.p12) 与证书签名请求 (.signing/debug.csr)。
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

P12_FILE="${SIGN_DIR}/debug.p12"
CSR_FILE="${SIGN_DIR}/debug.csr"
KEY_ALIAS="${KEY_ALIAS:-debugkey}"

if [ -f "${P12_FILE}" ] && [ "${FORCE}" != true ]; then
  echo "[提示] ${P12_FILE} 已存在；如需重新生成请运行: ./scripts/gen-csr.sh --force"
  exit 0
fi

PASSWORD="${SIGN_PASSWORD:-}"
if [ -z "${PASSWORD}" ]; then
  read -rsp "请设置调试密钥库与私钥密码（至少 8 位）: " PASSWORD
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

echo "==> 正在生成 ECC NIST-P-256 密钥对 (${P12_FILE})..."
java ${HAP_SIGN_JVM_OPTS} -jar "${HAP_SIGN_TOOL_JAR}" generate-keypair \
  -keyAlias "${KEY_ALIAS}" \
  -keyAlg "ECC" \
  -keySize "NIST-P-256" \
  -keystoreFile "${P12_FILE}" \
  -keyPwd "${PASSWORD}" \
  -keystorePwd "${PASSWORD}"

echo "==> 正在生成证书请求文件 (${CSR_FILE})..."
java ${HAP_SIGN_JVM_OPTS} -jar "${HAP_SIGN_TOOL_JAR}" generate-csr \
  -keyAlias "${KEY_ALIAS}" \
  -subject "C=CN,O=HarmonyDev,OU=Mobile,CN=${KEY_ALIAS}" \
  -signAlg "SHA256withECDSA" \
  -keystoreFile "${P12_FILE}" \
  -keyPwd "${PASSWORD}" \
  -keystorePwd "${PASSWORD}" \
  -outFile "${CSR_FILE}"

cat > "${SIGN_DIR}/.signing.env.example" <<EOF
# 复制并按实际文件名填写后保存为 .signing/.signing.env
KEYSTORE_FILE="${SIGN_DIR}/debug.p12"
KEY_ALIAS="${KEY_ALIAS}"
KEY_PWD="替换为你的密码"
KEYSTORE_PWD="替换为你的密码"
APP_CERT_FILE="${SIGN_DIR}/debug.cer"
PROFILE_FILE="${SIGN_DIR}/debug.p7b"
EOF

if [ ! -f "${SIGN_DIR}/.signing.env" ] || [ "${FORCE}" = true ]; then
  cat > "${SIGN_DIR}/.signing.env" <<EOF
KEYSTORE_FILE="${P12_FILE}"
KEY_ALIAS="${KEY_ALIAS}"
KEY_PWD="${PASSWORD}"
KEYSTORE_PWD="${PASSWORD}"
APP_CERT_FILE="${SIGN_DIR}/debug.cer"
PROFILE_FILE="${SIGN_DIR}/debug.p7b"
EOF
  chmod 600 "${SIGN_DIR}/.signing.env"
fi

cat <<EOF

==> 生成成功！下一步请完成 AGC 调试证书与 Profile 申请：
  1. 连接真机并运行 'make udid' 获取 64 位设备 UDID
  2. 打开 AppGallery Connect: https://developer.huawei.com/consumer/cn/service/josp/agc/index.html
  3. 在【用户与访问 -> 证书管理】上传 ${CSR_FILE} 申请【调试证书】，下载后重命名为:
     ${SIGN_DIR}/debug.cer
  4. 在【设备管理】添加刚才获取的手机 UDID
  5. 在【我的项目 -> HAP Provision Profile】申请调试 Profile（绑定上述证书与设备），下载后重命名为:
     ${SIGN_DIR}/debug.p7b
  6. 确认 ${SIGN_DIR}/.signing.env 中的文件名路径一致后，运行: make sign && make run
EOF
