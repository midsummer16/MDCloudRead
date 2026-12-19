#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE="$(cd "${SCRIPT_DIR}/.." && pwd)"
VENDOR_DIR="${WORKSPACE}/app/entry/src/main/resources/rawfile/reader/vendor"
REGISTRY="${NPM_REGISTRY:-https://registry.npmmirror.com}"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

mkdir -p "${VENDOR_DIR}/fonts"

fetch_pkg_files() {
  local pkg="$1"
  shift
  local tgz="${TMP_DIR}/pkg.tgz"
  local ext="${TMP_DIR}/ext"
  rm -rf "${ext}"
  mkdir -p "${ext}"

  echo "==> 获取 ${pkg} tarball (${REGISTRY})..."
  local meta_url="${REGISTRY}/${pkg}/latest"
  local url
  url="$(curl -fsSL "${meta_url}" | python3 -c 'import json, sys; print(json.load(sys.stdin)["dist"]["tarball"])')"
  curl -fsSL "${url}" -o "${tgz}"

  # Extract requested paths inside package/
  tar -xzf "${tgz}" -C "${ext}" "$@"
}

# 1. markdown-it
fetch_pkg_files "markdown-it" "package/dist/browser/markdown-it.umd.min.js"
cp "${TMP_DIR}/ext/package/dist/browser/markdown-it.umd.min.js" "${VENDOR_DIR}/markdown-it.min.js"

# 2. @highlightjs/cdn-assets
fetch_pkg_files "@highlightjs/cdn-assets" \
  "package/highlight.min.js" \
  "package/styles/github.min.css" \
  "package/styles/github-dark.min.css"
cp "${TMP_DIR}/ext/package/highlight.min.js" "${VENDOR_DIR}/highlight.min.js"
cp "${TMP_DIR}/ext/package/styles/github.min.css" "${VENDOR_DIR}/github.min.css"
cp "${TMP_DIR}/ext/package/styles/github-dark.min.css" "${VENDOR_DIR}/github-dark.min.css"

# 3. katex (woff2 fonts only to keep HAP compact)
fetch_pkg_files "katex" \
  "package/dist/katex.min.js" \
  "package/dist/katex.min.css" \
  "package/dist/fonts"
cp "${TMP_DIR}/ext/package/dist/katex.min.js" "${VENDOR_DIR}/katex.min.js"
cp "${TMP_DIR}/ext/package/dist/katex.min.css" "${VENDOR_DIR}/katex.min.css"
find "${TMP_DIR}/ext/package/dist/fonts" -maxdepth 1 -name "*.woff2" -exec cp {} "${VENDOR_DIR}/fonts/" \;

# 4. mermaid
fetch_pkg_files "mermaid" "package/dist/mermaid.min.js"
cp "${TMP_DIR}/ext/package/dist/mermaid.min.js" "${VENDOR_DIR}/mermaid.min.js"

echo "==> 离线阅读器前端库已就绪:"
ls -lh "${VENDOR_DIR}" | sed 's/^/  /'
echo "==> KaTeX woff2 字体数量: $(find "${VENDOR_DIR}/fonts" -name '*.woff2' | wc -l)"
du -sh "${VENDOR_DIR}" | sed 's/^/==> 总体积: /'
