#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE="$(cd "${SCRIPT_DIR}/.." && pwd)"

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/env.sh" || true

echo "============================================================"
echo "  HarmonyOS 4GB 内存 Linux 开发环境体检报告"
echo "============================================================"

echo ""
echo "[1] 系统内存、ZRAM 与存储健康状态"
free -h | sed 's/^/  /'

AVAIL_MIB="$(awk '/MemAvailable:/ {printf "%d", $2/1024}' /proc/meminfo 2>/dev/null || echo 0)"
echo "  可用物理内存: ${AVAIL_MIB} MiB"
if [ "${AVAIL_MIB}" -lt 600 ]; then
  echo "  [警告] 当前可用内存低于 600 MiB，建议先关闭大型浏览器标签页后再执行构建！"
else
  echo "  [正常] 当前可用内存充足，可安全执行低内存构建。"
fi

echo "  Swap 设备:"
swapon --show 2>/dev/null | sed 's/^/    /' || echo "    (未启用 Swap)"

if [ -r /sys/block/zram0/comp_algorithm ]; then
  echo "  zram0 压缩算法: $(cat /sys/block/zram0/comp_algorithm)"
fi
echo "  vm.swappiness : $(cat /proc/sys/vm/swappiness 2>/dev/null || echo 'unknown')"
echo "  工作区磁盘剩余: $(df -h "${WORKSPACE}" | awk 'NR==2 {print $4 " (已用 " $5 ")"}')"

if command -v earlyoom >/dev/null 2>&1; then
  echo "  earlyoom      : 已安装"
else
  echo "  earlyoom      : 未安装（可选防护: sudo apt install earlyoom）"
fi

echo ""
echo "[2] HarmonyOS 工具链与低内存运行时"
echo "  工作区根目录    : ${HUAWEI_WORKSPACE}"
echo "  NODE_OPTIONS    : ${NODE_OPTIONS:-unset}"
echo "  HAP_SIGN_JVM    : ${HAP_SIGN_JVM_OPTS:-unset}"
  echo "  JAVA_HOME       : ${JAVA_HOME:-unset}"
  if [ "${JAVA_HOME:-}" = "${COMMANDLINE_TOOL_DIR}/tool/jre" ]; then
    echo "  JRE 来源        : CLT 内置 Temurin JRE"
  fi
  if command -v java >/dev/null 2>&1; then
    echo "  java 版本       : $(java -version 2>&1 | head -n 1)"
  else
    echo "  java            : [缺失]"
  fi

  if [ -d "${COMMANDLINE_TOOL_DIR}" ]; then
    echo "  CLT 目录        : ${COMMANDLINE_TOOL_DIR} [已就绪]"
    echo "  DEVECO_SDK_HOME : ${DEVECO_SDK_HOME}"
    echo "  node 路径       : $(command -v node || echo '缺失') ($(node -v 2>/dev/null || echo 'N/A'))"
    echo "  ohpm            : $(ohpm -v 2>/dev/null || echo '未找到')"
    echo "  hvigorw         : $(hvigorw -v 2>/dev/null | head -n 1 || echo '未找到')"
    echo "  codelinter      : $(codelinter --version 2>/dev/null | head -n 1 || echo '未找到')"
    echo "  arkts-lsp       : $(arkts-lsp --version 2>/dev/null | head -n 1 || (command -v arkts-lsp >/dev/null 2>&1 && echo '已安装' || echo '未找到'))"
    echo "  hdc             : $(hdc -v 2>/dev/null || echo '未找到')"
  if [ -f "${HAP_SIGN_TOOL_JAR}" ]; then
    echo "  hap-sign-tool   : ${HAP_SIGN_TOOL_JAR} [存在]"
  else
    echo "  hap-sign-tool   : [未找到] (${HAP_SIGN_TOOL_JAR})"
  fi
else
  echo "  CLT 目录        : [尚未安装] (${COMMANDLINE_TOOL_DIR})"
  echo "  系统 Node       : $(command -v node || echo '缺失') ($(node -v 2>/dev/null || echo 'N/A'))"
  echo "  下一步          : 从华为开发者下载中心获取 commandline-tools-linux-x64-*.zip"
  echo "                    放入 ${WORKSPACE}/downloads/ 后运行: make setup"
fi

echo ""
echo "[3] 真机调试与离线签名材料状态"
if [ -f /etc/udev/rules.d/99-harmonyos.rules ]; then
  echo "  USB udev 规则   : /etc/udev/rules.d/99-harmonyos.rules [已配置]"
else
  echo "  USB udev 规则   : 未配置（USB 调试需运行 make udev；Wi-Fi 调试可跳过）"
fi

if id -nG 2>/dev/null | tr ' ' '\n' | grep -qx "plugdev"; then
  echo "  plugdev 用户组  : 当前用户已加入"
else
  echo "  plugdev 用户组  : 未加入（USB 调试时通过 make udev 自动加入）"
fi

if command -v hdc >/dev/null 2>&1; then
  TARGETS="$(hdc list targets 2>/dev/null | tr -d '\r' | grep -vE '^$|\[Empty\]' || true)"
  if [ -n "$TARGETS" ]; then
    echo "  在线 hdc 设备   :"
    printf '%s\n' "$TARGETS" | sed 's/^/    - /'
  else
    echo "  在线 hdc 设备   : 暂无（可插 USB 或运行 hdc tconn <IP>:<Port>）"
  fi
else
  echo "  在线 hdc 设备   : (等待 CLT 安装后可用)"
fi

SIGN_DIR="${WORKSPACE}/.signing"
for f in debug.p12 debug.csr .signing.env debug.cer debug.p7b; do
  if [ -f "${SIGN_DIR}/${f}" ]; then
    echo "  签名文件 ${f}: [已存在]"
  else
    echo "  签名文件 ${f}: 未生成/未放置"
  fi
done
echo "============================================================"
