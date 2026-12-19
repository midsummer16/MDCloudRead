# Source this file in bash: source /home/ztt/AI/huawei/scripts/env.sh
# NOTE: Intentionally does NOT set `set -e` or `set -u` so interactive shells stay safe.

_hw_script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export HUAWEI_WORKSPACE="$(cd "${_hw_script_dir}/.." && pwd)"

export COMMANDLINE_TOOL_DIR="${COMMANDLINE_TOOL_DIR:-${HUAWEI_WORKSPACE}/.toolchain/command-line-tools}"
export DEVECO_SDK_HOME="${COMMANDLINE_TOOL_DIR}/sdk"
export HDC_HOME="${COMMANDLINE_TOOL_DIR}/sdk/default/openharmony/toolchains"
export HVIGOR_USER_HOME="${HUAWEI_WORKSPACE}/.toolchain/.hvigor"

if [ -f "${HDC_HOME}/lib/hap-sign-tool.jar" ]; then
  export HAP_SIGN_TOOL_JAR="${HDC_HOME}/lib/hap-sign-tool.jar"
elif [ -f "${COMMANDLINE_TOOL_DIR}/sdk/default/hms/toolchains/lib/hap-sign-tool.jar" ]; then
  export HAP_SIGN_TOOL_JAR="${COMMANDLINE_TOOL_DIR}/sdk/default/hms/toolchains/lib/hap-sign-tool.jar"
else
  export HAP_SIGN_TOOL_JAR="${HDC_HOME}/lib/hap-sign-tool.jar"
fi

_hw_path_prepend() {
  local dir="$1"
  if [ -n "$dir" ] && [ -d "$dir" ]; then
    case ":${PATH}:" in
      *":${dir}:"*) ;;
      *) export PATH="${dir}:${PATH}" ;;
    esac
  fi
}

_hw_path_append() {
  local dir="$1"
  if [ -n "$dir" ] && [ -d "$dir" ]; then
    case ":${PATH}:" in
      *":${dir}:"*) ;;
      *) export PATH="${PATH}:${dir}" ;;
    esac
  fi
}

_hw_detect_clt_major() {
  local ver=""
  local vfile="${COMMANDLINE_TOOL_DIR}/version.txt"
  if [ -f "$vfile" ]; then
    ver="$(grep -E '^#[[:space:]]*Version:' "$vfile" 2>/dev/null | grep -oE '[0-9]+' | head -n1 || true)"
    if [ -n "$ver" ]; then
      printf '%s' "$ver"
      return 0
    fi
  fi
  local pkg
  for pkg in \
    "${COMMANDLINE_TOOL_DIR}/sdk/default/sdk-pkg.json" \
    "${COMMANDLINE_TOOL_DIR}/hvigor/hvigor-ohos-plugin/package.json" \
    "${COMMANDLINE_TOOL_DIR}/sdk/default/hms/sdk-pkg.json" \
    "${COMMANDLINE_TOOL_DIR}/sdk/default/openharmony/sdk-pkg.json"
  do
    if [ -f "$pkg" ] && command -v python3 >/dev/null 2>&1; then
      ver="$(python3 -c '
import json, re, sys
try:
    d = json.load(open(sys.argv[1], encoding="utf-8"))
    v = (d.get("data") or {}).get("platformVersion") or d.get("version") or (d.get("data") or {}).get("version") or ""
    m = re.match(r"(\d+)", str(v))
    if m:
        print(m.group(1))
except Exception:
    pass
' "$pkg" 2>/dev/null || true)"
      if [ -n "$ver" ]; then
        printf '%s' "$ver"
        return 0
      fi
    fi
  done
  if [ -x "${COMMANDLINE_TOOL_DIR}/bin/hvigorw" ]; then
    ver="$("${COMMANDLINE_TOOL_DIR}/bin/hvigorw" -v 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1 | cut -d. -f1 || true)"
  fi
  printf '%s' "$ver"
}

# Prefer bundled Node.js inside Command Line Tools to prevent version skew with hvigor/ohpm
if [ -d "${COMMANDLINE_TOOL_DIR}/tool/node/bin" ]; then
  export NODE_HOME="${COMMANDLINE_TOOL_DIR}/tool/node"
  _hw_path_prepend "${NODE_HOME}/bin"
fi

# Prefer bundled JRE inside CLT; otherwise select JDK 21 (>= CLT 26) or JDK 17 (< CLT 26)
if [ -n "${FORCE_JAVA_HOME:-}" ]; then
  export JAVA_HOME="${FORCE_JAVA_HOME}"
elif [ -x "${COMMANDLINE_TOOL_DIR}/tool/jre/bin/java" ]; then
  export JAVA_HOME="${COMMANDLINE_TOOL_DIR}/tool/jre"
else
  _hw_clt_major="$(_hw_detect_clt_major)"
  if [ -n "${_hw_clt_major}" ] && [ "${_hw_clt_major}" -ge 26 ] 2>/dev/null; then
    export JAVA_HOME="/usr/lib/jvm/java-21-openjdk-amd64"
  elif [ -x "${HOME}/.jdks/jbr-17.0.14/bin/java" ]; then
    export JAVA_HOME="${HOME}/.jdks/jbr-17.0.14"
  else
    export JAVA_HOME="/usr/lib/jvm/java-21-openjdk-amd64"
  fi
  unset _hw_clt_major
fi

if [ -d "${JAVA_HOME}/bin" ]; then
  _hw_path_prepend "${JAVA_HOME}/bin"
fi

_hw_path_prepend "${COMMANDLINE_TOOL_DIR}/bin"
_hw_path_append "${COMMANDLINE_TOOL_DIR}/ohpm/bin"
_hw_path_append "${COMMANDLINE_TOOL_DIR}/hvigor/bin"
_hw_path_append "${COMMANDLINE_TOOL_DIR}/codelinter/bin"
_hw_path_append "${HDC_HOME}"

# 4GB RAM guardrails
export NODE_OPTIONS="${NODE_OPTIONS:---max-old-space-size=1536}"
export HAP_SIGN_JVM_OPTS="${HAP_SIGN_JVM_OPTS:--Xmx384m}"
export HVIGOR_LOW_MEM="${HVIGOR_LOW_MEM:-1}"

unset -f _hw_path_prepend _hw_path_append _hw_detect_clt_major
unset _hw_script_dir
