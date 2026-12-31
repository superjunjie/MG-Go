#!/usr/bin/env bash
# MG Go · Android SDK 包安装（幂等，不重复下载已装包）
#
# 背景：lead 的原始安装脚本把 JAVA_HOME 指到 jdk17 根目录，而 Temurin 解压后
# 实际在 jdk17/Contents/Home，导致 sdkmanager 报 "invalid directory" 并中断。
# 本脚本用正确 JAVA_HOME 只补装尚未安装的 SDK 包（cmdline-tools 已存在，不再下载）。
#
# 用法：tool/install_android_sdk.sh
# 环境：ANDROID_HOME 默认 ~/Library/Android/sdk；日志写到 tool/logs/。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tool/env.sh
source "$SCRIPT_DIR/env.sh"

SDK="$ANDROID_HOME"
LOG_DIR="$MG_GO_ROOT/tool/logs"
mkdir -p "$LOG_DIR"
SDKMANAGER="$SDK/cmdline-tools/latest/bin/sdkmanager"
[ -x "$SDKMANAGER" ] || { echo "ERROR: 未找到 sdkmanager: $SDKMANAGER" >&2; exit 1; }
[ -x "$JAVA_HOME/bin/java" ] || { echo "ERROR: JAVA_HOME 无效: ${JAVA_HOME:-<empty>}" >&2; exit 1; }
echo "[sdk] JAVA_HOME=$JAVA_HOME"
echo "[sdk] ANDROID_HOME=$SDK"
java -version 2>&1 | head -2

PACKAGES=(
  "platform-tools"
  "platforms;android-36"
  "build-tools;36.0.0"
  "emulator"
  "system-images;android-36;google_apis;arm64-v8a"
)

# 幂等：检查每个包是否已安装（目录存在且非空即跳过，让 sdkmanager 自己校验也行）
echo "[sdk] 接受 licenses …"
yes | "$SDKMANAGER" --sdk_root="$SDK" --licenses > "$LOG_DIR/sdk-licenses.log" 2>&1 || true

echo "[sdk] 安装/校验包：${PACKAGES[*]}"
"$SDKMANAGER" --sdk_root="$SDK" "${PACKAGES[@]}" > "$LOG_DIR/sdk-install.log" 2>&1
rc=$?
tail -n 8 "$LOG_DIR/sdk-install.log"
if [ "$rc" -ne 0 ]; then
  echo "[sdk] sdkmanager 退出码 $rc，详见 $LOG_DIR/sdk-install.log" >&2
  exit "$rc"
fi

echo "[sdk] 安装完成，已装包："
"$SDKMANAGER" --sdk_root="$SDK" --list_installed 2>/dev/null | sed -n '1,40p'
echo "=== SDK READY ==="
