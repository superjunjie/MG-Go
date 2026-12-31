#!/usr/bin/env bash
# MG Go · 模拟器截图包装脚本
# 用法：
#   tool/capture_screens.sh                 # 安装 app-debug.apk 并跑完整截图流程
#   tool/capture_screens.sh --apk dist/app-release.apk
#   tool/capture_screens.sh --no-install    # 设备上已安装时直接跑流程
# 前置：模拟器已启动（tool/run_emulator.sh start）。
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tool/env.sh
source "$SCRIPT_DIR/env.sh"

PY="${MG_GO_PYTHON:-}"
if [ -z "$PY" ]; then
  for cand in \
    "$HOME/.dsh/dsh-runtimes/dsh-primary-runtime/dependencies/python/bin/python3" \
    "$(command -v python3 || true)"; do
    if [ -n "$cand" ] && [ -x "$cand" ] && "$cand" -c 'import xml.etree.ElementTree' >/dev/null 2>&1; then
      PY="$cand"; break
    fi
  done
fi
[ -n "$PY" ] || { echo "ERROR: 未找到 python3" >&2; exit 1; }

# 确认 adb 设备在线
if ! "$MG_GO_ADB" -s "$MG_GO_EMULATOR_SERIAL" get-state >/dev/null 2>&1; then
  echo "ERROR: 模拟器 $MG_GO_EMULATOR_SERIAL 未在线，请先运行 tool/run_emulator.sh start" >&2
  exit 1
fi

exec "$PY" "$SCRIPT_DIR/capture_screens.py" "$@"
