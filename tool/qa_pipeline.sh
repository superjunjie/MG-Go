#!/usr/bin/env bash
# MG Go · 质量流水线（analyze → test → debug APK → release APK）
#
# 用法：
#   tool/qa_pipeline.sh                 # 依次执行全部步骤（失败不中断，最后汇总）
#   tool/qa_pipeline.sh analyze test    # 只执行指定步骤
# 步骤：pubget | analyze | test | debug | release | all
#
# 产物：
#   日志：tool/logs/{analyze,test,build_debug,build_release}.log
#   APK ：build/app/outputs/flutter-apk/*.apk，并复制到 dist/
# 不会修改 lib/、test/、pubspec.yaml、android/ 等业务/配置文件。
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tool/env.sh
source "$SCRIPT_DIR/env.sh"
cd "$MG_GO_ROOT" || exit 1

LOG_DIR="$MG_GO_ROOT/tool/logs"
mkdir -p "$LOG_DIR" "$MG_GO_ROOT/dist"
APK_DIR="$MG_GO_ROOT/build/app/outputs/flutter-apk"

FLUTTER="${MG_GO_FLUTTER:-flutter}"
if [ ! -x "$FLUTTER" ]; then
  echo "ERROR: flutter 不存在：$FLUTTER（检查 FLUTTER_ROOT）" >&2
  exit 1
fi

declare -a SUMMARY=()
overall=0

record() { SUMMARY+=("$1"); }

hr() { printf '\n===== %s =====\n' "$1"; }

step_pubget() {
  hr "flutter pub get"
  "$FLUTTER" pub get 2>&1 | tee "$LOG_DIR/pub_get.log" | tail -n 8
  local rc=${PIPESTATUS[0]}
  if [ "$rc" -eq 0 ]; then record "pub get: OK"; else record "pub get: FAIL($rc)"; overall=1; fi
  return 0
}

step_analyze() {
  hr "flutter analyze"
  "$FLUTTER" analyze --no-pub --no-fatal-infos > "$LOG_DIR/analyze.log" 2>&1
  local rc=$?
  # 汇总 error / warning / info 数量
  local errors warnings infos issues
  errors=$(grep -cE '^\s*error\s+•' "$LOG_DIR/analyze.log" || true)
  warnings=$(grep -cE '^\s*warning\s+•' "$LOG_DIR/analyze.log" || true)
  infos=$(grep -cE '^\s*info\s+•' "$LOG_DIR/analyze.log" || true)
  issues=$(grep -E '^[0-9]+ issues? found|No issues found' "$LOG_DIR/analyze.log" | tail -n 1)
  tail -n 25 "$LOG_DIR/analyze.log"
  echo "analyze rc=$rc  errors=$errors warnings=$warnings infos=$infos  (${issues:-n/a})"
  if [ "$rc" -eq 0 ]; then
    record "flutter analyze: OK (errors=$errors warnings=$warnings infos=$infos; ${issues:-n/a}; info 不阻塞)"
  else
    record "flutter analyze: FAIL rc=$rc (errors=$errors warnings=$warnings infos=$infos)"
    overall=1
  fi
  return 0
}

step_test() {
  hr "flutter test"
  "$FLUTTER" test --no-pub --reporter expanded > "$LOG_DIR/test.log" 2>&1
  local rc=$?
  local passed failed skipped
  passed=$(grep -cE '^[0-9:]+ \+[0-9]+' "$LOG_DIR/test.log" || true)
  failed=$(grep -cE '\[E\]|Some tests failed' "$LOG_DIR/test.log" || true)
  tail -n 30 "$LOG_DIR/test.log"
  local last
  last=$(tail -n 3 "$LOG_DIR/test.log" | tr '\n' ' ')
  if [ "$rc" -eq 0 ]; then
    record "flutter test: OK (${last})"
  else
    record "flutter test: FAIL rc=$rc (${last})"
    overall=1
  fi
  return 0
}

step_build() {
  local mode="$1"   # debug | release
  local log="$LOG_DIR/build_${mode}.log"
  hr "flutter build apk --${mode}"
  local start; start=$(date +%s)
  "$FLUTTER" build apk "--${mode}" --no-pub > "$log" 2>&1
  local rc=$?
  local elapsed=$(( $(date +%s) - start ))
  tail -n 20 "$log"
  local apk="$APK_DIR/app-${mode}.apk"
  if [ "$rc" -eq 0 ] && [ -f "$apk" ]; then
    local size; size=$(du -h "$apk" | awk '{print $1}')
    local bytes; bytes=$(stat -f%z "$apk" 2>/dev/null || stat -c%s "$apk")
    cp -f "$apk" "$MG_GO_ROOT/dist/"
    record "build ${mode}: OK  ${size} (${bytes} bytes)  -> dist/app-${mode}.apk  [${elapsed}s]"
    echo "APK: $apk  $size  (${bytes} bytes, ${elapsed}s)"
  else
    record "build ${mode}: FAIL rc=$rc  [${elapsed}s]  log=$log"
    overall=1
  fi
  return 0
}

if [ "$#" -eq 0 ]; then set -- all; fi
steps=()
for arg in "$@"; do
  case "$arg" in
    all) steps+=(pubget analyze test debug release) ;;
    pubget|analyze|test|debug|release) steps+=("$arg") ;;
    *) echo "未知步骤：$arg（可选 pubget|analyze|test|debug|release|all）" >&2; exit 2 ;;
  esac
done

for s in "${steps[@]}"; do
  case "$s" in
    pubget) step_pubget ;;
    analyze) step_analyze ;;
    test) step_test ;;
    debug) step_build debug ;;
    release) step_build release ;;
  esac
done

echo
echo "================ 汇总 ================"
for line in "${SUMMARY[@]}"; do echo "  - $line"; done
echo "overall=$overall"
exit "$overall"
