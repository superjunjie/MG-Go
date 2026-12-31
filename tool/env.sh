#!/usr/bin/env bash
# MG Go · 构建与模拟器脚本共用的环境变量。
# 用法：source tool/env.sh
# 说明：本机工具链由项目 lead 预先安装在 ~/.toolchains 与 ~/Library/Android/sdk，
#       本脚本只做路径探测，不会下载/安装任何东西；可用环境变量覆盖默认值。

MG_GO_TOOL_ROOT="${MG_GO_TOOL_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export MG_GO_ROOT="$MG_GO_TOOL_ROOT"

# Flutter 3.50.4（arm64）与 JDK 17
if [ -z "${FLUTTER_ROOT:-}" ]; then
  if [ -x "$HOME/.toolchains/flutter/bin/flutter" ]; then
    FLUTTER_ROOT="$HOME/.toolchains/flutter"
  elif command -v flutter >/dev/null 2>&1; then
    FLUTTER_ROOT="$(cd "$(dirname "$(command -v flutter)")/.." && pwd)"
  fi
fi
export FLUTTER_ROOT="${FLUTTER_ROOT:-}"

# 注意：Temurin macOS 压缩包解压后 java 位于 jdk17/Contents/Home/bin/java，
# 不能把 jdk17 根目录当 JAVA_HOME（sdkmanager/gradle 会报 invalid directory）。
if [ -z "${JAVA_HOME:-}" ]; then
  for _mggo_jdk in "$HOME/.toolchains/jdk17/Contents/Home" "$HOME/.toolchains/jdk17" "/Library/Java/JavaVirtualMachines/temurin-17.jdk/Contents/Home"; do
    if [ -x "$_mggo_jdk/bin/java" ]; then
      JAVA_HOME="$_mggo_jdk"
      break
    fi
  done
  unset _mggo_jdk
fi
export JAVA_HOME="${JAVA_HOME:-}"

# Android SDK
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-$ANDROID_HOME}"

# 可执行文件
export MG_GO_FLUTTER="${MG_GO_FLUTTER:-${FLUTTER_ROOT:+$FLUTTER_ROOT/bin/flutter}}"
export MG_GO_DART="${MG_GO_DART:-${FLUTTER_ROOT:+$FLUTTER_ROOT/bin/dart}}"
export MG_GO_ADB="${MG_GO_ADB:-$ANDROID_HOME/platform-tools/adb}"
export MG_GO_EMULATOR="${MG_GO_EMULATOR:-$ANDROID_HOME/emulator/emulator}"
export MG_GO_AVDMANAGER="${MG_GO_AVDMANAGER:-$ANDROID_HOME/cmdline-tools/latest/bin/avdmanager}"
export MG_GO_SDKMANAGER="${MG_GO_SDKMANAGER:-$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager}"

# 构建/模拟器参数（可覆盖）
export MG_GO_AVD="${MG_GO_AVD:-mg07_api36}"
export MG_GO_SYSTEM_IMAGE="${MG_GO_SYSTEM_IMAGE:-system-images;android-36;default;arm64-v8a}"
export MG_GO_EMULATOR_PORT="${MG_GO_EMULATOR_PORT:-5554}"
export MG_GO_EMULATOR_SERIAL="${MG_GO_EMULATOR_SERIAL:-emulator-$MG_GO_EMULATOR_PORT}"
export MG_GO_EMULATOR_GPU="${MG_GO_EMULATOR_GPU:-swiftshader_indirect}"
export MG_GO_EMULATOR_LOG_DIR="${MG_GO_EMULATOR_LOG_DIR:-$MG_GO_ROOT/tool/logs}"

# 把工具链接进 PATH（已存在则前置）
_mggo_paths=()
[ -n "${FLUTTER_ROOT:-}" ] && _mggo_paths+=("$FLUTTER_ROOT/bin")
[ -d "$ANDROID_HOME/platform-tools" ] && _mggo_paths+=("$ANDROID_HOME/platform-tools")
[ -d "$ANDROID_HOME/emulator" ] && _mggo_paths+=("$ANDROID_HOME/emulator")
[ -d "$ANDROID_HOME/cmdline-tools/latest/bin" ] && _mggo_paths+=("$ANDROID_HOME/cmdline-tools/latest/bin")
[ -n "${JAVA_HOME:-}" ] && [ -d "$JAVA_HOME/bin" ] && _mggo_paths+=("$JAVA_HOME/bin")
if [ "${#_mggo_paths[@]}" -gt 0 ]; then
  _mggo_joined="$(IFS=:; echo "${_mggo_paths[*]}")"
  export PATH="$_mggo_joined:$PATH"
fi
unset _mggo_paths _mggo_joined
