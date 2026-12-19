#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE="$(cd "${SCRIPT_DIR}/.." && pwd)"
TOOLCHAIN_ROOT="${WORKSPACE}/.toolchain"
TARGET_CLT_DIR="${TOOLCHAIN_ROOT}/command-line-tools"

ZIP_PATH=""
ADD_BASHRC=false

for arg in "$@"; do
  case "$arg" in
    --bashrc)
      ADD_BASHRC=true
      ;;
    -h|--help)
      cat <<'EOF'
用法: ./scripts/setup-clt.sh [commandline-tools-linux-x64-*.zip 路径] [--bashrc]

选项:
  [zip_path]   官方 Command Line Tools for Linux 压缩包路径（默认自动扫描 downloads/ 与 ~/Downloads/）
  --bashrc     幂等写入 source scripts/env.sh 到 ~/.bashrc
EOF
      exit 0
      ;;
    *)
      if [ -z "$ZIP_PATH" ]; then
        ZIP_PATH="$arg"
      else
        echo "[错误] 多余的参数: $arg" >&2
        exit 1
      fi
      ;;
  esac
done

if [ -z "$ZIP_PATH" ]; then
  shopt -s nullglob
  candidates=(
    "${WORKSPACE}/downloads"/commandline-tools-linux*.zip
    "${WORKSPACE}/downloads"/command-line-tools-linux*.zip
    "${HOME}/Downloads"/commandline-tools-linux*.zip
    "${HOME}/Downloads"/command-line-tools-linux*.zip
  )
  shopt -u nullglob
  if [ "${#candidates[@]}" -gt 0 ]; then
    ZIP_PATH="${candidates[0]}"
  fi
fi

if [ -z "$ZIP_PATH" ] || [ ! -f "$ZIP_PATH" ]; then
  cat >&2 <<EOF
[未找到 Command Line Tools 安装包]
华为官网要求登录后下载，请按以下步骤获取：
  1. 浏览器打开: https://developer.huawei.com/consumer/cn/download/command-line-tools-for-hmos
  2. 登录实名华为开发者账号，下载 Linux (x86_64) 版 zip 包
  3. 将压缩包放入: ${WORKSPACE}/downloads/
  4. 重新执行: make setup  或  ./scripts/setup-clt.sh <zip路径>
EOF
  exit 1
fi

echo "==> 使用安装包: ${ZIP_PATH}"
mkdir -p "${TOOLCHAIN_ROOT}"
STAGE_DIR="$(mktemp -d "${TOOLCHAIN_ROOT}/.extract.XXXXXX")"
trap 'rm -rf "${STAGE_DIR}"' EXIT

echo "==> 正在解压到临时目录（保留 Linux 权限）..."
unzip -q -o "${ZIP_PATH}" -d "${STAGE_DIR}"

EXTRACTED_CLT=""
if [ -d "${STAGE_DIR}/command-line-tools" ]; then
  EXTRACTED_CLT="${STAGE_DIR}/command-line-tools"
elif [ -d "${STAGE_DIR}/bin" ] && [ -d "${STAGE_DIR}/sdk" ]; then
  EXTRACTED_CLT="${STAGE_DIR}"
else
  FOUND_BIN="$(find "${STAGE_DIR}" -maxdepth 3 -type f -name "hvigorw" | head -n1 || true)"
  if [ -n "$FOUND_BIN" ]; then
    EXTRACTED_CLT="$(cd "$(dirname "$FOUND_BIN")/.." && pwd)"
  fi
fi

if [ -z "$EXTRACTED_CLT" ] || [ ! -d "$EXTRACTED_CLT" ]; then
  echo "[错误] 解压后未能识别 command-line-tools 目录结构，请检查压缩包完整性。" >&2
  exit 1
fi

rm -rf "${TARGET_CLT_DIR}"
if [ "${EXTRACTED_CLT}" = "${STAGE_DIR}" ]; then
  mkdir -p "${TARGET_CLT_DIR}"
  shopt -s dotglob
  mv "${STAGE_DIR}"/* "${TARGET_CLT_DIR}/"
  shopt -u dotglob
else
  mv "${EXTRACTED_CLT}" "${TARGET_CLT_DIR}"
fi

echo "==> 修复可执行权限..."
for d in bin tool/node/bin tool/jre/bin ohpm/bin hvigor/bin codelinter/bin arkts-lsp/bin; do
  if [ -d "${TARGET_CLT_DIR}/${d}" ]; then
    find "${TARGET_CLT_DIR}/${d}" -maxdepth 2 -type f -exec chmod +x {} + 2>/dev/null || true
  fi
done
find "${TARGET_CLT_DIR}/sdk" -type f \( -name "hdc" -o -name "restool" -o -name "ark_*" -o -name "es2abc" \) -exec chmod +x {} + 2>/dev/null || true

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/env.sh"

if command -v ohpm >/dev/null 2>&1; then
  echo "==> 配置 ohpm 官方仓库源..."
  ohpm config set registry https://ohpm.openharmony.cn/ohpm/ || true
fi

echo "==> 自动探测 SDK / Hvigor 版本并同步工程配置..."
python3 - "${TARGET_CLT_DIR}" "${WORKSPACE}" <<'PYEOF'
import json
import os
import re
import subprocess
import sys

clt_dir, workspace = sys.argv[1], sys.argv[2]

def read_json(path):
    if not os.path.isfile(path):
        return {}
    try:
        with open(path, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return {}

# 1. Inspect sdk/default/sdk-pkg.json and version.txt first (CLT 26.x+ layout)
sdk_pkg = read_json(os.path.join(clt_dir, "sdk/default/sdk-pkg.json"))
sdk_data = sdk_pkg.get("data") if isinstance(sdk_pkg.get("data"), dict) else {}

vtxt_platform = None
vtxt_api = None
vtxt_path = os.path.join(clt_dir, "version.txt")
if os.path.isfile(vtxt_path):
    with open(vtxt_path, "r", encoding="utf-8") as f:
        vtxt = f.read()
    m_pv = re.search(r"platformVersion\s*:\s*(\d+\.\d+\.\d+)", vtxt)
    m_av = re.search(r"apiVersion\s*:\s*(\d+)", vtxt)
    if m_pv:
        vtxt_platform = m_pv.group(1)
    if m_av:
        vtxt_api = m_av.group(1)

# 2. Determine modelVersion (prefer platformVersion in sdk-pkg.json / version.txt, fallback to hvigorw -v)
model_version = None
pv = str(sdk_data.get("platformVersion", "")).strip()
if re.match(r"^\d+\.\d+\.\d+$", pv):
    model_version = pv
elif vtxt_platform:
    model_version = vtxt_platform

if not model_version:
    hvigorw_bin = os.path.join(clt_dir, "bin", "hvigorw")
    if os.path.isfile(hvigorw_bin):
        try:
            out = subprocess.check_output([hvigorw_bin, "-v"], stderr=subprocess.STDOUT, text=True, timeout=15)
            m = re.search(r"(\d+\.\d+\.\d+)", out)
            if m:
                model_version = m.group(1)
        except Exception:
            pass

if not model_version:
    pkg = read_json(os.path.join(clt_dir, "hvigor", "hvigor-ohos-plugin", "package.json"))
    v = str(pkg.get("version", ""))
    m = re.match(r"(\d+\.\d+\.\d+)", v)
    if m:
        model_version = m.group(1)

# 3. Detect HarmonyOS targetSdkVersion ("26.0.1" for API >= 26, "<os>(<api>)" for API < 26)
def format_sdk_spec(ver_str, api_int):
    if api_int >= 26:
        return ver_str
    return f"{ver_str}({api_int})"

target_sdk_spec = None
target_api = None
for data in [
    sdk_data,
    *(
        (read_json(os.path.join(clt_dir, rel)).get("data")
         if isinstance(read_json(os.path.join(clt_dir, rel)).get("data"), dict)
         else read_json(os.path.join(clt_dir, rel)))
        for rel in [
            "sdk/default/hms/sdk-pkg.json",
            "sdk/default/hms/ets/oh-uni-package.json",
            "sdk/default/openharmony/sdk-pkg.json",
            "sdk/default/openharmony/ets/oh-uni-package.json",
        ]
    ),
]:
    if not isinstance(data, dict):
        continue
    pv_cand = str(data.get("platformVersion", "")).strip()
    ver_cand = str(data.get("version", "")).strip()
    api_cand = str(data.get("apiVersion", "")).strip()
    m_ver = re.match(r"^(\d+\.\d+\.\d+)$", pv_cand) or re.match(r"^(\d+\.\d+\.\d+)", ver_cand)
    if m_ver and api_cand.isdigit():
        target_api = int(api_cand)
        target_sdk_spec = format_sdk_spec(m_ver.group(1), target_api)
        break

if not target_sdk_spec and model_version and vtxt_api and vtxt_api.isdigit():
    target_api = int(vtxt_api)
    target_sdk_spec = format_sdk_spec(model_version, target_api)

def read_field(filepath, key):
    if not os.path.isfile(filepath):
        return None
    with open(filepath, "r", encoding="utf-8") as f:
        text = f.read()
    m = re.search(rf'"{re.escape(key)}"\s*:\s*"([^"]*)"', text)
    return m.group(1) if m else None

def parse_api_num(spec):
    if not spec:
        return None
    m_paren = re.search(r"\((\d+)\)", spec)
    if m_paren:
        return int(m_paren.group(1))
    m_dot = re.match(r"^([2-9]\d)\.\d+\.\d+$", spec.strip())
    if m_dot:
        return int(m_dot.group(1))
    return None

def regex_replace_field(filepath, key, new_val):
    if not os.path.isfile(filepath) or not new_val:
        return
    with open(filepath, "r", encoding="utf-8") as f:
        text = f.read()
    pattern = rf'("{re.escape(key)}"\s*:\s*)"([^"]*)"'
    m = re.search(pattern, text)
    old_val = m.group(2) if m else "<not found>"
    if m and old_val != new_val:
        updated = re.sub(pattern, rf'\g<1>"{new_val}"', text)
        with open(filepath, "w", encoding="utf-8") as f:
            f.write(updated)
        print(f"  [同步] {os.path.relpath(filepath, workspace)} -> {key}: {old_val} -> {new_val}")
    elif m:
        print(f"  [一致] {os.path.relpath(filepath, workspace)} -> {key}: {old_val}")

if model_version:
    regex_replace_field(os.path.join(workspace, "app/hvigor/hvigor-config.json5"), "modelVersion", model_version)
    regex_replace_field(os.path.join(workspace, "app/oh-package.json5"), "modelVersion", model_version)
else:
    print("  [提示] 未能自动探测 modelVersion，保持工程现有配置。")

if target_sdk_spec:
    bp = os.path.join(workspace, "app/build-profile.json5")
    regex_replace_field(bp, "targetSdkVersion", target_sdk_spec)
    cur_compat = read_field(bp, "compatibleSdkVersion")
    cur_compat_api = parse_api_num(cur_compat)
    if not cur_compat or cur_compat_api is None or (target_api is not None and cur_compat_api > target_api):
        regex_replace_field(bp, "compatibleSdkVersion", target_sdk_spec)
    else:
        print(f"  [保留] app/build-profile.json5 -> compatibleSdkVersion: {cur_compat} (兼容真机低版本)")
else:
    print("  [提示] 未能自动探测 SDK 版本标签，保持工程现有配置。")

# 3. Sync VS Code / Antigravity ets.sdkPath
vscode_settings = os.path.join(workspace, ".vscode/settings.json")
oh_sdk_path = os.path.join(clt_dir, "sdk/default/openharmony")
if os.path.isfile(vscode_settings) and os.path.isdir(oh_sdk_path):
    with open(vscode_settings, "r", encoding="utf-8") as f:
        cfg = json.load(f)
    if cfg.get("ets.sdkPath") != oh_sdk_path:
        cfg["ets.sdkPath"] = oh_sdk_path
        with open(vscode_settings, "w", encoding="utf-8") as f:
            json.dump(cfg, f, indent=2, ensure_ascii=False)
            f.write("\n")
        print(f"  [同步] .vscode/settings.json -> ets.sdkPath: {oh_sdk_path}")
PYEOF

echo ""
echo "==> 验证工具链版本:"
echo "  JAVA_HOME : ${JAVA_HOME}"
java -version 2>&1 | head -n 2 | sed 's/^/  /'
echo "  Node      : $(command -v node || echo 'missing') ($(node -v 2>/dev/null || echo 'N/A'))"
echo "  ohpm      : $(ohpm -v 2>/dev/null || echo 'N/A')"
echo "  hvigorw   : $(hvigorw -v 2>/dev/null | head -n 1 || echo 'N/A')"
echo "  hdc       : $(hdc -v 2>/dev/null || echo 'N/A')"
echo "  codelinter: $(codelinter --version 2>/dev/null | head -n 1 || echo 'N/A')"

if [ "$ADD_BASHRC" = true ]; then
  BASHRC="${HOME}/.bashrc"
  MARK_START="# >>> huawei-harmonyos-env >>>"
  MARK_END="# <<< huawei-harmonyos-env <<<"
  if [ -f "$BASHRC" ] && grep -Fq "$MARK_START" "$BASHRC"; then
    echo "==> ~/.bashrc 已包含鸿蒙环境变量配置，跳过重复写入。"
  else
    cat >> "$BASHRC" <<EOF

${MARK_START}
if [ -f "${SCRIPT_DIR}/env.sh" ]; then
  source "${SCRIPT_DIR}/env.sh"
fi
${MARK_END}
EOF
    echo "==> 已追加环境变量配置到 ${BASHRC}，请执行: source ~/.bashrc"
  fi
else
  echo ""
  echo "提示: 当前终端使用请运行: source ${SCRIPT_DIR}/env.sh"
  echo "      若要永久生效请运行: ./scripts/setup-clt.sh --bashrc (或使用 make 命令自动加载)"
fi
