#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE="$(cd "${SCRIPT_DIR}/.." && pwd)"

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/env.sh"

WIFI_ADDR=""
HAP_PATH=""
TARGET_ID=""
SHOW_LOG=false
ONLY_UDID=false
ONLY_LOG=false

while [ "$#" -gt 0 ]; do
  case "$1" in
    --wifi)
      WIFI_ADDR="${2:-}"
      if [ -z "${WIFI_ADDR}" ]; then
        echo "[错误] --wifi 需要传入 <IP>:<Port>，例如 192.168.1.100:37211" >&2
        exit 1
      fi
      shift 2
      ;;
    --hap)
      HAP_PATH="${2:-}"
      shift 2
      ;;
    --target)
      TARGET_ID="${2:-}"
      shift 2
      ;;
    --log)
      SHOW_LOG=true
      shift
      ;;
    --only-log)
      ONLY_LOG=true
      shift
      ;;
    --udid)
      ONLY_UDID=true
      shift
      ;;
    -h|--help)
      cat <<'EOF'
用法: ./scripts/deploy.sh [选项]

选项:
  --wifi <IP>:<Port>   先通过 Wi-Fi 无线调试连接设备 (hdc tconn)
  --target <device>    指定目标设备序列号或 IP:Port
  --hap <path>         指定已签名 .hap 路径
  --udid               仅读取并打印真机 64 位 UDID（供 AGC 注册设备）
  --only-log           不安装，直接持续输出应用 HiLog
  --log                安装并启动后持续输出 HiLog
EOF
      exit 0
      ;;
    *)
      echo "[错误] 未知参数: $1" >&2
      exit 1
      ;;
  esac
done

if ! command -v hdc >/dev/null 2>&1; then
  echo "[错误] 未找到 hdc 命令，请先将 Command Line Tools 放入 downloads/ 并执行 make setup。" >&2
  exit 1
fi

if [ -n "${WIFI_ADDR}" ]; then
  echo "==> 连接无线调试设备: ${WIFI_ADDR}"
  hdc tconn "${WIFI_ADDR}"
  if [ -z "${TARGET_ID}" ]; then
    TARGET_ID="${WIFI_ADDR}"
  fi
fi

TARGETS_RAW="$(hdc list targets 2>/dev/null | tr -d '\r' | grep -vE '^$|\[Empty\]' || true)"
if [ -z "${TARGETS_RAW}" ]; then
  cat >&2 <<'EOF'
[错误] 未检测到任何在线鸿蒙真机！请检查：
  - USB 模式: 手机已开启【开发者选项 -> USB 调试】并信任本机；Linux 已运行 make udev 并重新插拔数据线
  - Wi-Fi 模式: 手机已开启【无线调试】，然后执行: make run-wifi ADDR=<手机IP>:<端口>
EOF
  exit 1
fi

if [ -z "${TARGET_ID}" ]; then
  TARGET_ID="$(printf '%s\n' "${TARGETS_RAW}" | head -n1 | awk '{print $1}')"
fi

TARGET_ARGS=(-t "${TARGET_ID}")
echo "==> 使用目标设备: ${TARGET_ID}"

if [ "${ONLY_UDID}" = true ]; then
  echo "==> 真机 UDID:"
  hdc "${TARGET_ARGS[@]}" shell bm get --udid
  exit 0
fi

BUNDLE_NAME="$(python3 -c '
import json, re, sys
p = sys.argv[1]
txt = open(p, encoding="utf-8").read()
txt = re.sub(r"//.*", "", txt)
m = re.search(r"\"bundleName\"\s*:\s*\"([^\"]+)\"", txt)
print(m.group(1) if m else "com.example.harmonyapp")
' "${WORKSPACE}/app/AppScope/app.json5")"

if [ "${ONLY_LOG}" = true ]; then
  echo "==> 正在监听 HiLog (过滤: CloudRead|${BUNDLE_NAME})，按 Ctrl+C 退出..."
  hdc "${TARGET_ARGS[@]}" hilog | grep --line-buffered -E "CloudRead|${BUNDLE_NAME}"
  exit 0
fi

if [ -z "${HAP_PATH}" ]; then
  HAP_PATH="${WORKSPACE}/app/entry/build/default/outputs/default/entry-default-signed.hap"
fi

if [ ! -f "${HAP_PATH}" ]; then
  echo "[错误] 未找到已签名 HAP: ${HAP_PATH}，请先执行 make build && make sign。" >&2
  exit 1
fi

echo "==> 安装应用包: ${HAP_PATH}"
if ! hdc "${TARGET_ARGS[@]}" install -r "${HAP_PATH}"; then
  echo "==> hdc install 回退到 file send + bm install 模式..."
  REMOTE_TMP="/data/local/tmp/harmony_app_install.hap"
  hdc "${TARGET_ARGS[@]}" file send "${HAP_PATH}" "${REMOTE_TMP}"
  hdc "${TARGET_ARGS[@]}" shell bm install -p "${REMOTE_TMP}"
  hdc "${TARGET_ARGS[@]}" shell rm -f "${REMOTE_TMP}"
fi

echo "==> 拉起 EntryAbility (${BUNDLE_NAME})..."
hdc "${TARGET_ARGS[@]}" shell aa start -a EntryAbility -b "${BUNDLE_NAME}"

if [ "${SHOW_LOG}" = true ]; then
  echo "==> 正在监听 HiLog (过滤: CloudRead|${BUNDLE_NAME})，按 Ctrl+C 退出..."
  hdc "${TARGET_ARGS[@]}" hilog | grep --line-buffered -E "CloudRead|${BUNDLE_NAME}"
fi
