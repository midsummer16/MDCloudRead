#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RULES_FILE="/etc/udev/rules.d/99-harmonyos.rules"
RULE_CONTENT='SUBSYSTEM=="usb", ATTR{idVendor}=="12d1", MODE="0666", GROUP="plugdev"'

DRY_RUN=false
if [ "${1:-}" = "--dry-run" ]; then
  DRY_RUN=true
elif [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  cat <<'EOF'
用法: ./scripts/setup-udev.sh [--dry-run]

为华为鸿蒙真机配置 Linux USB udev 调试规则（需要 sudo 权限）。
如果仅使用 Wi-Fi 无线调试（make run-wifi），则无需运行此脚本。
EOF
  exit 0
fi

if [ "$DRY_RUN" = true ]; then
  echo "[Dry-Run] 将写入规则文件 ${RULES_FILE}:"
  echo "  ${RULE_CONTENT}"
  echo "[Dry-Run] 将依次执行以下命令:"
  echo "  printf '%s\n' '${RULE_CONTENT}' | sudo tee '${RULES_FILE}' >/dev/null"
  echo "  sudo usermod -aG plugdev '${USER}'"
  echo "  sudo udevadm control --reload-rules"
  echo "  sudo udevadm trigger"
  echo "  hdc kill && hdc start  # (若 hdc 已安装)"
  exit 0
fi

echo "==> 写入华为 USB 调试 udev 规则到 ${RULES_FILE}（需要 sudo）..."
printf '%s\n' "${RULE_CONTENT}" | sudo tee "${RULES_FILE}" >/dev/null

echo "==> 将当前用户 (${USER}) 加入 plugdev 组..."
sudo usermod -aG plugdev "${USER}"

echo "==> 重载 udev 规则..."
sudo udevadm control --reload-rules
sudo udevadm trigger

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/env.sh" || true
if command -v hdc >/dev/null 2>&1; then
  echo "==> 重启 hdc 服务..."
  hdc kill >/dev/null 2>&1 || true
  hdc start >/dev/null 2>&1 || true
fi

echo ""
echo "配置完成！请重新插拔手机 USB 数据线（注：若刚加入 plugdev 组，新开终端或重新登录后生效）。"
