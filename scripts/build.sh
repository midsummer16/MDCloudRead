#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE="$(cd "${SCRIPT_DIR}/.." && pwd)"
APP_DIR="${WORKSPACE}/app"

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/env.sh"

BUILD_MODE="debug"
TARGET_TYPE="hap"
DO_CLEAN=false
DO_INSTALL=false

while [ "$#" -gt 0 ]; do
  case "$1" in
    --mode)
      BUILD_MODE="${2:-}"
      if [ "$BUILD_MODE" != "debug" ] && [ "$BUILD_MODE" != "release" ]; then
        echo "[错误] --mode 仅支持 debug 或 release，收到: ${BUILD_MODE}" >&2
        exit 1
      fi
      shift 2
      ;;
    --target)
      TARGET_TYPE="${2:-}"
      if [ "$TARGET_TYPE" != "hap" ] && [ "$TARGET_TYPE" != "app" ] && [ "$TARGET_TYPE" != "all" ]; then
        echo "[错误] --target 仅支持 hap、app 或 all，收到: ${TARGET_TYPE}" >&2
        exit 1
      fi
      shift 2
      ;;
    --clean)
      DO_CLEAN=true
      shift
      ;;
    --install)
      DO_INSTALL=true
      shift
      ;;
    -h|--help)
      cat <<'EOF'
用法: ./scripts/build.sh [--mode debug|release] [--target hap|app|all] [--clean] [--install]

4GB 内存专用构建参数：
  - NODE_OPTIONS=--max-old-space-size=1536
  - hvigorw --no-daemon --no-parallel
EOF
      exit 0
      ;;
    *)
      echo "[错误] 未知参数: $1" >&2
      exit 1
      ;;
  esac
done

if ! command -v hvigorw >/dev/null 2>&1 || ! command -v ohpm >/dev/null 2>&1; then
  echo "[错误] 未检测到 hvigorw 或 ohpm，请先将官方 Command Line Tools 放入 downloads/ 并执行 make setup。" >&2
  exit 1
fi

echo "==> 构建前系统内存快照:"
free -h | sed 's/^/  /'
AVAIL_MIB="$(awk '/MemAvailable:/ {printf "%d", $2/1024}' /proc/meminfo 2>/dev/null || echo 0)"
if [ "${AVAIL_MIB}" -lt 500 ]; then
  echo "[警告] 当前可用物理内存仅 ${AVAIL_MIB} MiB，编译可能会较慢或触发较多 swap；建议先关闭不必要的重型程序。" >&2
fi

cd "${APP_DIR}"

# Ensure no lingering daemon hogs memory before or after build
hvigorw --stop-daemon >/dev/null 2>&1 || true

if [ "$DO_INSTALL" = true ] || [ ! -d "${APP_DIR}/oh_modules" ]; then
  echo "==> 安装 ohpm 依赖..."
  ohpm install --all
fi

if [ "$DO_CLEAN" = true ]; then
  echo "==> 清理旧构建产物..."
  hvigorw clean --no-daemon
fi

run_hvigor_cmd() {
  local label="$1"
  shift
  echo "==> 开始低内存编译 (${label}, mode=${BUILD_MODE}, NODE_OPTIONS=${NODE_OPTIONS})..."
  if [ -x /usr/bin/time ]; then
    local time_log
    time_log="$(mktemp)"
    /usr/bin/time -v -o "${time_log}" "$@"
    echo ""
    echo "==> 编译资源占用统计 (${label}):"
    awk -F': ' '
      /Elapsed \(wall clock\) time/ { printf "  总耗时     : %s\n", $2 }
      /Maximum resident set size/   { printf "  单进程峰值RSS: %.1f MiB (%s KB)\n", $2/1024, $2 }
    ' "${time_log}"
    rm -f "${time_log}"
  else
    "$@"
  fi
  hvigorw --stop-daemon >/dev/null 2>&1 || true
}

if [ "${TARGET_TYPE}" = "hap" ] || [ "${TARGET_TYPE}" = "all" ]; then
  run_hvigor_cmd "HAP" \
    hvigorw --mode module -p module=entry@default -p product=default -p "buildMode=${BUILD_MODE}" assembleHap --no-daemon --no-parallel
fi

if [ "${TARGET_TYPE}" = "app" ] || [ "${TARGET_TYPE}" = "all" ]; then
  run_hvigor_cmd "APP" \
    hvigorw --mode project -p product=default -p "buildMode=${BUILD_MODE}" assembleApp --no-daemon --no-parallel
fi

echo ""
echo "==> 构建完成！输出产物:"
find "${APP_DIR}/entry/build" "${APP_DIR}/build" -type f \( -name "*.hap" -o -name "*.app" \) 2>/dev/null | sed 's/^/  /' || true
echo "==> 构建后系统内存快照 (daemon 已禁用，内存已归还):"
free -h | sed 's/^/  /'
