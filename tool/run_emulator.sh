#!/usr/bin/env bash
# MG Go · Android 模拟器管理（headless 优先）
#
# 用法：
#   tool/run_emulator.sh start     # 创建 AVD（若不存在）并 headless 启动，等待开机完成
#   tool/run_emulator.sh stop      # 关闭模拟器
#   tool/run_emulator.sh status    # 查看设备/开机/AVD 状态
#   tool/run_emulator.sh create    # 仅创建（或重建）AVD
#   tool/run_emulator.sh log       # 查看模拟器日志尾部
#   tool/run_emulator.sh accel     # 打印加速/HVF 检查结果
#
# 可覆盖环境变量（见 tool/env.sh）：
#   MG_GO_AVD=mg07_api36  MG_GO_EMULATOR_PORT=5554  MG_GO_EMULATOR_GPU=swiftshader_indirect
#   MG_GO_HEADLESS=1（设为 0 则显示窗口） MG_GO_EMULATOR_WAIT=300（开机等待秒数）
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tool/env.sh
source "$SCRIPT_DIR/env.sh"

ADB="$MG_GO_ADB"
EMULATOR="$MG_GO_EMULATOR"
AVDMANAGER="$MG_GO_AVDMANAGER"
AVD="${MG_GO_AVD}"
SERIAL="${MG_GO_EMULATOR_SERIAL}"
PORT="${MG_GO_EMULATOR_PORT}"
GPU="${MG_GO_EMULATOR_GPU}"
LOG_DIR="${MG_GO_EMULATOR_LOG_DIR}"
LOG_FILE="$LOG_DIR/emulator.log"
PID_FILE="$LOG_DIR/emulator.pid"
HEADLESS="${MG_GO_HEADLESS:-1}"
BOOT_TIMEOUT="${MG_GO_EMULATOR_WAIT:-300}"

mkdir -p "$LOG_DIR"

die() { echo "ERROR: $*" >&2; exit 1; }
info() { echo "[mg-go-emulator] $*"; }

require_bins() {
  [ -x "$ADB" ] || die "未找到 adb：${ADB}（ANDROID_HOME=${ANDROID_HOME}）"
  [ -x "$EMULATOR" ] || die "未找到 emulator：${EMULATOR}（请确认已安装 emulator 包）"
  [ -x "$AVDMANAGER" ] || die "未找到 avdmanager：${AVDMANAGER}（请确认 cmdline-tools 已安装）"
}

avd_exists() {
  "$AVDMANAGER" list avd 2>/dev/null | grep -q "Name: ${AVD}$"
}

emulator_online() {
  "$ADB" devices 2>/dev/null | awk '{print $1}' | grep -qx "$SERIAL"
}

boot_completed() {
  [ "$("$ADB" -s "$SERIAL" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]
}

wait_for_boot() {
  local deadline=$(( $(date +%s) + BOOT_TIMEOUT ))
  local start; start=$(date +%s)
  info "等待 ${SERIAL} 开机完成（最多 ${BOOT_TIMEOUT}s）…"
  while [ "$(date +%s)" -lt "$deadline" ]; do
    if emulator_online; then
      local state
      state="$("$ADB" -s "$SERIAL" get-state 2>/dev/null | tr -d '\r' || true)"
      if [ "$state" = "device" ]; then
        local boot
        boot="$("$ADB" -s "$SERIAL" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)"
        if [ "$boot" = "1" ]; then
          local elapsed=$(( $(date +%s) - start ))
          info "开机完成（${elapsed}s）。"
          return 0
        fi
      fi
    fi
    # 模拟器进程提前退出时快速失败
    if [ -f "$PID_FILE" ] && ! kill -0 "$(cat "$PID_FILE" 2>/dev/null || echo 0)" 2>/dev/null; then
      echo "--- emulator.log (tail) ---" >&2
      tail -n 25 "$LOG_FILE" >&2 || true
      die "模拟器进程已退出，未完成开机。详见 $LOG_FILE"
    fi
    sleep 3
  done
  echo "--- emulator.log (tail) ---" >&2
  tail -n 25 "$LOG_FILE" >&2 || true
  die "等待开机超时（${BOOT_TIMEOUT}s）。可尝试调整 MG_GO_EMULATOR_GPU 或查看日志。"
}

post_boot_setup() {
  # 截图与自动化所需：常亮、解锁、关动画、中文区域（尽量，失败不致命）
  "$ADB" -s "$SERIAL" shell svc power stayon true >/dev/null 2>&1 || true
  "$ADB" -s "$SERIAL" shell settings put system screen_off_timeout 2147483647 >/dev/null 2>&1 || true
  "$ADB" -s "$SERIAL" shell settings put global window_animation_scale 0 >/dev/null 2>&1 || true
  "$ADB" -s "$SERIAL" shell settings put global transition_animation_scale 0 >/dev/null 2>&1 || true
  "$ADB" -s "$SERIAL" shell settings put global animator_duration_scale 0 >/dev/null 2>&1 || true
  "$ADB" -s "$SERIAL" shell settings put system system_locales zh-CN >/dev/null 2>&1 || true
  "$ADB" -s "$SERIAL" shell wm dismiss-keyguard >/dev/null 2>&1 || true
  "$ADB" -s "$SERIAL" shell input keyevent KEYCODE_WAKEUP >/dev/null 2>&1 || true
  "$ADB" -s "$SERIAL" shell input keyevent 82 >/dev/null 2>&1 || true
  "$ADB" -s "$SERIAL" shell wm size >/dev/null 2>&1 || true
  info "已应用：屏幕常亮 / 关闭动画 / 解锁 / zh-CN locale"
}

cmd_create() {
  require_bins
  mkdir -p "$HOME/.android/avd"
  local device_args=()
  if "$AVDMANAGER" list device 2>/dev/null | grep -qE 'id: [0-9]+ or "pixel_6"'; then
    device_args=(-d pixel_6)
  fi
  info "创建 AVD ${AVD}（system-image=${MG_GO_SYSTEM_IMAGE}，${device_args[*]:-默认设备}）…"
  echo "no" | "$AVDMANAGER" create avd -n "$AVD" -k "$MG_GO_SYSTEM_IMAGE" "${device_args[@]}" --force >/dev/null
  local cfg="$HOME/.android/avd/${AVD}.avd/config.ini"
  if [ -f "$cfg" ]; then
    # 中端配置，保证 headless 启动与 UI 截图稳定
    {
      grep -v -E '^(hw\.ramSize|hw\.cpu\.ncore|hw\.keyboard|hw\.lcd\.width|hw\.lcd\.height|hw\.lcd\.density|disk\.dataPartition\.size)=' "$cfg" || true
      echo "hw.ramSize=4096"
      echo "hw.cpu.ncore=4"
      echo "hw.keyboard=yes"
      echo "hw.lcd.width=1080"
      echo "hw.lcd.height=2400"
      echo "hw.lcd.density=420"
      echo "disk.dataPartition.size=8G"
    } > "$cfg.tmp" && mv "$cfg.tmp" "$cfg"
  fi
  info "AVD 已就绪：${AVD}（${HOME}/.android/avd/${AVD}.avd）"
}

cmd_start() {
  require_bins
  mkdir -p "$LOG_DIR"
  if [ -f "$PID_FILE" ] && kill -0 "$(cat "$PID_FILE" 2>/dev/null || echo 0)" 2>/dev/null && emulator_online; then
    info "模拟器已在运行（pid=$(cat "$PID_FILE")）。"
    wait_for_boot
    post_boot_setup
    return 0
  fi
  if ! avd_exists; then
    cmd_create
  fi
  local headless_args=(-no-window)
  if [ "$HEADLESS" = "0" ]; then headless_args=(); fi
  info "启动 ${AVD}（GPU=${GPU}，port=${PORT}，headless=${HEADLESS}）…"
  : > "$LOG_FILE"
  nohup "$EMULATOR" -avd "$AVD" \
    -port "$PORT" \
    "${headless_args[@]}" \
    -gpu "$GPU" \
    -no-snapshot -no-audio -no-boot-anim -no-metrics \
    -camera-back none -camera-front none \
    -netdelay none -netspeed full \
    -memory 4096 -cores 4 \
    >> "$LOG_FILE" 2>&1 &
  echo $! > "$PID_FILE"
  info "emulator pid=$(cat "$PID_FILE")，日志：$LOG_FILE"
  wait_for_boot
  post_boot_setup
  if boot_completed; then
    info "设备就绪：$SERIAL"
  fi
}

cmd_stop() {
  if emulator_online; then
    info "关闭 $SERIAL …"
    "$ADB" -s "$SERIAL" emu kill >/dev/null 2>&1 || true
  fi
  if [ -f "$PID_FILE" ]; then
    local pid; pid="$(cat "$PID_FILE" 2>/dev/null || true)"
    if [ -n "${pid:-}" ] && kill -0 "$pid" 2>/dev/null; then
      for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
      kill -0 "$pid" 2>/dev/null && kill "$pid" 2>/dev/null || true
    fi
    rm -f "$PID_FILE"
  fi
  info "已停止。"
}

cmd_status() {
  echo "AVD=${AVD}  SERIAL=${SERIAL}  GPU=${GPU}"
  echo "ANDROID_HOME=${ANDROID_HOME}  FLUTTER_ROOT=${FLUTTER_ROOT}  JAVA_HOME=${JAVA_HOME}"
  if [ -x "$ADB" ]; then
    echo "--- adb devices ---"; "$ADB" devices -l || true
  else
    echo "adb 不存在：$ADB"
  fi
  if avd_exists 2>/dev/null; then echo "AVD ${AVD}: 已创建"; else echo "AVD ${AVD}: 未创建"; fi
  if emulator_online 2>/dev/null; then
    echo "boot_completed=$("$ADB" -s "$SERIAL" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')"
    echo "model=$("$ADB" -s "$SERIAL" shell getprop ro.product.model 2>/dev/null | tr -d '\r')  api=$("$ADB" -s "$SERIAL" shell getprop ro.build.version.sdk 2>/dev/null | tr -d '\r')  abi=$("$ADB" -s "$SERIAL" shell getprop ro.product.cpu.abi 2>/dev/null | tr -d '\r')"
    echo "locale=$("$ADB" -s "$SERIAL" shell getprop persist.sys.locale 2>/dev/null | tr -d '\r')  size=$("$ADB" -s "$SERIAL" shell wm size 2>/dev/null | tr -d '\r')"
  else
    echo "设备 $SERIAL 未在线"
  fi
  if [ -f "$PID_FILE" ]; then echo "pid=$(cat "$PID_FILE")"; fi
}

cmd_log() {
  if [ -f "$LOG_FILE" ]; then tail -n "${1:-60}" "$LOG_FILE"; else echo "无日志：$LOG_FILE"; fi
}

cmd_accel() {
  require_bins
  "$EMULATOR" -accel-check 2>&1 || true
  echo "--- system images ---"
  ls "$ANDROID_HOME/system-images" 2>/dev/null || true
  find "$ANDROID_HOME/system-images" -maxdepth 4 -name 'package.xml' 2>/dev/null | head -5 || true
}

case "${1:-start}" in
  start)   cmd_start ;;
  stop)    cmd_stop ;;
  status)  cmd_status ;;
  create)  cmd_create ;;
  log)     cmd_log "${2:-60}" ;;
  accel)   cmd_accel ;;
  *) echo "用法: $0 {start|stop|status|create|log|accel}" >&2; exit 2 ;;
esac
