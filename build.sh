#!/bin/bash
# 打包入口：一次同时产出 rootless 与 roothide 两个 deb
#   rootless 走 $THEOS_ROOTLESS（默认 ~/theos）
#   roothide 走 $THEOS_ROOTHIDE（默认 ~/theos-roothide）
set -euo pipefail
cd "$(dirname "$0")"

THEOS_ROOTLESS="${THEOS_ROOTLESS:-$HOME/theos}"
THEOS_ROOTHIDE="${THEOS_ROOTHIDE:-$HOME/theos-roothide}"

for dir in "$THEOS_ROOTLESS" "$THEOS_ROOTHIDE"; do
    if [[ ! -d "$dir" ]]; then
        echo "缺少 Theos：$dir" >&2
        exit 1
    fi
done

# 版本号唯一来源是 control；Makefile 的 before-package 会校验 prefs/Resources/Info.plist 与之一致
PACKAGE_ID=$(awk -F': *' '/^Package:/ {print $2; exit}' control)
VERSION=$(awk -F': *' '/^Version:/ {print $2; exit}' control)
echo "==> 包名 ${PACKAGE_ID}，版本 ${VERSION}"

mkdir -p packages

build() {
    local scheme=$1 theos=$2
    echo "==> 构建 ${scheme}（${theos}）"
    THEOS="$theos" make clean >/dev/null
    THEOS="$theos" make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME="$scheme"
}

build rootless "$THEOS_ROOTLESS"
build roothide "$THEOS_ROOTHIDE"

echo "==> 产物"
ls -1 "packages/${PACKAGE_ID}_${VERSION}"*.deb
