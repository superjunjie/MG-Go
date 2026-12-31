#!/usr/bin/env python3
"""MG Go · 模拟器截图流水线。

前置：模拟器已启动（tool/run_emulator.sh start），APK 已构建（默认 build/app/outputs/flutter-apk/app-debug.apk）。
流程：安装 APK → 清数据冷启动 → 欢迎页 → 示例模式 → 总览/车况/能耗五子页/记录/设置 → 浅色主题 → 隐私模式 → 月份切换。
截图输出到 design/screenshots/，logcat 输出到 tool/logs/logcat_capture.txt。

用法：
  python3 tool/capture_screens.py [--apk PATH] [--out-dir design/screenshots] [--no-install] [--no-clear]
"""
from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

TOOL_DIR = Path(__file__).resolve().parent
ROOT = TOOL_DIR.parent
LOG_DIR = TOOL_DIR / "logs"
PKG = "com.mggo.assistant"
ACTIVITY = "com.mggo.assistant/.MainActivity"

# 在 import ui_auto 前设置设备序列号（ui_auto 在模块加载时读取环境变量）
SERIAL_ENV = os.environ.get("MG_GO_EMULATOR_SERIAL", "emulator-5554")
os.environ.setdefault("MG_GO_EMULATOR_SERIAL", SERIAL_ENV)
sys.path.insert(0, str(TOOL_DIR))
import ui_auto  # noqa: E402

ADB = ui_auto.ADB
SERIAL = ui_auto.SERIAL

REPORT: list[tuple[str, str, str]] = []  # (name, path, note)
FAILURES: list[str] = []


def log(msg: str) -> None:
    print(f"[{time.strftime('%H:%M:%S')}] {msg}", flush=True)


def adb_shell(cmd: str, timeout: float = 60) -> str:
    rc, out, err = ui_auto.adb("shell", cmd, timeout=timeout)
    return out


def sleep(sec: float) -> None:
    time.sleep(sec)


def wait_text(text: str, timeout: float = 15, exact: bool = True, desc: bool = False):
    return ui_auto.wait_text(text, timeout=timeout, exact=exact, use_desc=desc)


def has_text(text: str, exact: bool = False, desc: bool = False) -> bool:
    try:
        nodes = ui_auto.parse_nodes(ui_auto.dump_xml(retries=1))
    except Exception:  # noqa: BLE001
        return False
    return any(ui_auto.node_visible(n) for n in ui_auto.find_nodes(nodes, text, exact=exact, use_desc=desc))


def tap_text(text: str, exact: bool = True, timeout: float = 10, pick: str | None = None, index: int = 0) -> bool:
    """按文本点击。pick='bottom' 取最靠下命中（底部导航），pick='top' 取最靠上（子页签）。"""
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            nodes = ui_auto.parse_nodes(ui_auto.dump_xml(retries=1))
        except Exception:  # noqa: BLE001
            sleep(0.4)
            continue
        hits = [n for n in ui_auto.find_nodes(nodes, text, exact=exact) if ui_auto.node_visible(n)]
        if hits:
            hits.sort(key=lambda n: n["cy"])
            if pick == "bottom":
                n = hits[-1]
            elif pick == "top":
                n = hits[0]
            else:
                if index >= len(hits):
                    raise RuntimeError(f"「{text}」命中 {len(hits)} 个，index={index} 越界")
                n = hits[index]
            ui_auto.tap_node(n)
            log(f"tap '{text}' -> ({n['cx']},{n['cy']})  hits={len(hits)} pick={pick or index}")
            return True
        sleep(0.4)
    raise RuntimeError(f"点击失败：未找到文本「{text}」（timeout={timeout}s）")


def tap_desc(desc: str, exact: bool = False, timeout: float = 8) -> bool:
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            nodes = ui_auto.parse_nodes(ui_auto.dump_xml(retries=1))
        except Exception:  # noqa: BLE001
            sleep(0.4)
            continue
        hits = [n for n in ui_auto.find_nodes(nodes, desc, exact=exact, use_desc=True) if ui_auto.node_visible(n)]
        if hits:
            n = hits[0]
            ui_auto.tap_node(n)
            log(f"tap desc '{desc}' -> ({n['cx']},{n['cy']})")
            return True
        sleep(0.4)
    raise RuntimeError(f"点击失败：未找到 content-desc「{desc}」")


def tap_xy(x: int, y: int, note: str = "") -> None:
    ui_auto.adb("shell", "input", "tap", str(x), str(y))
    log(f"tap xy ({x},{y}) {note}")


def swipe(x1: int, y1: int, x2: int, y2: int, ms: int = 320) -> None:
    ui_auto.adb("shell", "input", "swipe", str(x1), str(y1), str(x2), str(y2), str(ms))
    sleep(0.7)


def screen_size() -> tuple[int, int]:
    out = adb_shell("wm size")
    m = re.search(r"(\d+)x(\d+)", out)
    if m:
        return int(m.group(1)), int(m.group(2))
    return 1080, 2400


def tap_nav(label: str) -> None:
    """点击底部导航：同文案优先取屏幕最下方的命中；否则按 5 等分坐标兜底。"""
    try:
        tap_text(label, exact=False, timeout=6, pick="bottom")
    except RuntimeError:
        idx = {"总览": 0, "车况": 1, "能耗": 2, "记录": 3, "设置": 4}[label]
        w, h = screen_size()
        tap_xy(int(w * (idx + 0.5) / 5), int(h * 0.945), note=f"nav fallback {label}")
    sleep(1.0)


def shot(name: str, note: str = "", settle: float = 1.0) -> Path:
    sleep(settle)
    out_dir = OUT_DIR
    out_dir.mkdir(parents=True, exist_ok=True)
    out = out_dir / name
    proc = ui_auto.adb("exec-out", "screencap", "-p", timeout=90, binary=True)
    data = proc.stdout
    if not data.startswith(b"\x89PNG"):
        raise RuntimeError(f"截图失败 {name}: 返回非 PNG（{len(data)} bytes）")
    out.write_bytes(data)
    REPORT.append((name, str(out.relative_to(ROOT)), note))
    log(f"shot {name}  {len(data)} bytes  {note}")
    return out


def try_step(fn, label: str) -> bool:
    try:
        fn()
        return True
    except Exception as e:  # noqa: BLE001
        FAILURES.append(f"{label}: {e}")
        log(f"!! 步骤失败 [{label}]: {e}")
        return False


def start_logcat() -> subprocess.Popen:
    LOG_DIR.mkdir(parents=True, exist_ok=True)
    path = LOG_DIR / "logcat_capture.txt"
    f = open(path, "w", encoding="utf-8")
    return subprocess.Popen([ADB, "-s", SERIAL, "logcat", "-v", "time", "flutter:V", "AndroidRuntime:E", "*:S"], stdout=f, stderr=subprocess.STDOUT)


def install_and_launch(apk: Path | None, fresh: bool, do_install: bool) -> None:
    rc, out, err = ui_auto.adb("get-state", timeout=15)
    if rc != 0 or "device" not in out:
        raise SystemExit(f"设备未就绪：{SERIAL}（{out.strip()} {err.strip()}）")
    # 保活/解锁/动画
    adb_shell("svc power stayon true")
    adb_shell("settings put system screen_off_timeout 2147483647")
    adb_shell("settings put global window_animation_scale 0")
    adb_shell("settings put global transition_animation_scale 0")
    adb_shell("settings put global animator_duration_scale 0")
    adb_shell("input keyevent KEYCODE_WAKEUP")
    adb_shell("wm dismiss-keyguard")
    adb_shell("input keyevent 82")
    w, h = screen_size()
    log(f"device {SERIAL}  screen {w}x{h}  locale={adb_shell('getprop persist.sys.locale').strip()}")

    if do_install:
        if apk is None or not apk.exists():
            raise SystemExit(f"APK 不存在：{apk}")
        log(f"adb install -r -t {apk}")
        rc, out, err = ui_auto.adb("install", "-r", "-t", str(apk), timeout=240)
        log((out or err).strip().splitlines()[-1] if (out or err).strip() else "install done")
        if rc != 0:
            raise SystemExit(f"APK 安装失败 rc={rc}: {out}\n{err}")
    if fresh:
        adb_shell(f"pm clear {PKG}")
        log("pm clear")
    adb_shell("am force-stop " + PKG)
    adb_shell("logcat -c")
    rc, out, err = ui_auto.adb("shell", "am", "start", "-W", "-n", ACTIVITY, timeout=60)
    log("launch: " + " ".join(out.split()[-3:]))
    # 等待首屏：欢迎页或已进入主界面（本地缓存/已进入）
    deadline = time.time() + 90
    while time.time() < deadline:
        if has_text("用示例数据预览", exact=True) or has_text("剩余电量", exact=False) or has_text("本月行驶里程", exact=False):
            break
        sleep(0.8)
    sleep(0.6)


def main_flow() -> None:
    # ---- 01 欢迎页 ----
    try_step(lambda: (wait_text("用示例数据预览", timeout=45), sleep(1.2)), "等待欢迎页")
    try_step(lambda: shot("01-welcome.png", "欢迎页（深色，示例入口 + 真实账号登录默认关闭）", settle=0.8), "截图 01-welcome")
    # 展开真实账号登录区域（不勾选风险确认、不输入凭据），展示默认关闭状态
    def expand_login():
        if has_text("真实账号登录", exact=False):
            tap_text("真实账号登录", exact=False, pick="top")
            sleep(1.0)
            swipe(540, 1700, 540, 900)
            sleep(0.8)
    try_step(expand_login, "展开真实账号登录")
    try_step(lambda: shot("02-welcome-login.png", "欢迎页 · 真实账号登录展开（默认关闭，不请求网络）"), "截图 02-welcome-login")

    # ---- 进入示例模式 ----
    # 若上一步滚动了页面，先滚回顶部再找主按钮
    def goto_demo():
        for _ in range(4):
            if has_text("用示例数据预览", exact=True):
                break
            swipe(540, 900, 540, 1900)
            sleep(0.8)
        # 若按钮在屏幕下方被遮住（语义节点存在但不可点），循环点击直到进入示例模式
        for attempt in range(3):
            try:
                tap_text("用示例数据预览", exact=True, pick="top", timeout=6)
            except Exception:  # noqa: BLE001
                pass
            for _ in range(20):
                if has_text("剩余电量", exact=False) or has_text("快捷入口", exact=False) or has_text("本月行驶里程", exact=False):
                    return
                sleep(0.5)
            swipe(540, 1700, 540, 1100)
            sleep(0.8)
        raise RuntimeError("点击「用示例数据预览」后未进入总览")
    try_step(goto_demo, "点击「用示例数据预览」")
    try_step(lambda: (wait_text("剩余电量", timeout=25, exact=False), sleep(1.5)), "等待示例总览加载")
    sleep(1.0)
    try_step(lambda: shot("03-dashboard.png", "总览（示例数据）：车辆卡 + 核心指标 + 快捷入口", settle=1.2), "截图 03-dashboard")

    # ---- 车况 ----
    try_step(lambda: tap_nav("车况"), "切换车况 Tab")
    try_step(lambda: (wait_text("四轮胎压", timeout=15, exact=False), sleep(1.2)), "等待车况页")
    try_step(lambda: shot("04-status.png", "车况：四轮胎压 / 座舱温度 / 门锁车窗后备箱 / 数据来源"), "截图 04-status")

    # ---- 能耗 · 总览 ----
    try_step(lambda: tap_nav("能耗"), "切换能耗 Tab")
    try_step(lambda: (wait_text("本月概览", timeout=15, exact=False), sleep(1.8)), "等待能耗总览")
    try_step(lambda: shot("05-energy-overview.png", "能耗 · 总览：月份选择器 + 核心指标（示例数据）", settle=1.2), "截图 05-energy-overview")

    # ---- 能耗 · 趋势 ----
    def energy_tab(label: str):
        tap_text(label, exact=False, pick="top", timeout=10)
        sleep(1.8)

    try_step(lambda: energy_tab("趋势"), "切换趋势子页")
    try_step(lambda: shot("06-energy-trend.png", "能耗 · 趋势：每日电耗折线/柱状图", settle=1.0), "截图 06-energy-trend")

    # ---- 能耗 · 分布 ----
    try_step(lambda: energy_tab("分布"), "切换分布子页")
    try_step(lambda: shot("07-energy-distribution.png", "能耗 · 分布：分项环形图与占比", settle=1.0), "截图 07-energy-distribution")

    # ---- 能耗 · 驾驶行为 ----
    try_step(lambda: energy_tab("驾驶行为"), "切换驾驶行为子页")
    try_step(lambda: shot("08-energy-driving.png", "能耗 · 驾驶行为：里程/时长/平均车速/驾驶事件", settle=1.0), "截图 08-energy-driving")

    # ---- 能耗 · 充电行为 ----
    try_step(lambda: energy_tab("充电行为"), "切换充电行为子页")
    try_step(lambda: shot("09-energy-charging.png", "能耗 · 充电行为：充电量/次数/时段分布", settle=1.0), "截图 09-energy-charging")

    # ---- 月份切换（趋势或总览页） ----
    def prev_month():
        energy_tab("总览")
        # 月份切换按钮带 tooltip「上一个月」，在 uiautomator 里表现为 content-desc 或文本
        if has_text("上一个月", exact=True, desc=True):
            tap_desc("上一个月", exact=True)
        elif has_text("上一个月", exact=False):
            tap_text("上一个月", exact=False, pick="top")
        else:
            raise RuntimeError("未找到「上一个月」按钮")
        sleep(1.6)
    try_step(prev_month, "切换到上一个月")
    try_step(lambda: shot("10-energy-prev-month.png", "能耗 · 上一个月（月份切换生效，示例数据）", settle=0.8), "截图 10-energy-prev-month")

    # ---- 记录 ----
    try_step(lambda: tap_nav("记录"), "切换记录 Tab")
    try_step(lambda: (wait_text("原始记录", timeout=15, exact=False), sleep(1.4)), "等待记录页")
    try_step(lambda: shot("11-records.png", "记录：同步步骤 + 原始响应记录列表", settle=1.0), "截图 11-records")

    # 尝试打开一条原始记录详情（若可见「查看 JSON」）
    def open_record_detail():
        if has_text("查看 JSON", exact=False):
            tap_text("查看 JSON", exact=False, pick="top", timeout=5)
            sleep(1.2)
            shot("12-record-detail.png", "记录 · 脱敏 JSON 详情弹层", settle=0.8)
            # 关闭：优先系统返回键（弹层 PopScope），并验证已回到记录列表
            ui_auto.adb("shell", "input", "keyevent", "4")
            sleep(1.2)
            if not has_text("总览\n第 1 个标签", exact=False) and has_text("关闭", exact=True):
                # 仍停留在弹层：点最靠下的「关闭」（弹层右上角按钮）
                tap_text("关闭", exact=True, pick="bottom", timeout=4)
                sleep(1.0)
            for _ in range(10):
                if has_text("第 1 个标签", exact=False) and not has_text("复制 JSON", exact=False):
                    break
                sleep(0.4)
            sleep(0.5)
        else:
            log("未找到「查看 JSON」（可能需要在记录列表中滚动），跳过详情弹层")
    try_step(open_record_detail, "记录详情")

    # ---- 设置 ----
    try_step(lambda: tap_nav("设置"), "切换设置 Tab")
    try_step(lambda: (wait_text("数据来源", timeout=15, exact=False), sleep(1.4)), "等待设置页")
    try_step(lambda: shot("13-settings.png", "设置（深色）：账号与数据来源（页面顶部）", settle=1.0), "截图 13-settings")

    # ---- 浅色主题 ----
    def switch_light():
        # 滚动到「外观」卡片；分段控件「浅色」出现后点击最靠上的命中（按钮在说明文字上方）
        for _ in range(4):
            nodes = ui_auto.parse_nodes(ui_auto.dump_xml())
            hits = [n for n in ui_auto.find_nodes(nodes, "浅色", exact=False) if ui_auto.node_visible(n)]
            # 仅当命中项位于屏幕中段且不是纯说明文字时才点击
            if hits:
                hits.sort(key=lambda n: n["cy"])
                target = hits[0]
                # 若最靠上的命中是说明文字（宽覆盖整行），继续找下一个
                for h in hits:
                    if h["w"] < 420 and 500 < h["cy"] < 2100:
                        target = h
                        break
                ui_auto.tap_node(target)
                log(f"tap '浅色' -> ({target['cx']},{target['cy']}) bounds={target['bounds']} text={target['text']!r} desc={target['desc']!r}")
                return
            swipe(540, 1850, 540, 1150)
            sleep(0.9)
        raise RuntimeError("未找到「浅色」主题选项")
    try_step(switch_light, "切换浅色主题")
    try_step(lambda: shot("14-settings-light.png", "设置 · 外观切换为浅色（分段控件 + 说明）", settle=1.4), "截图 14-settings-light")
    try_step(lambda: tap_nav("总览"), "切回总览（浅色）")
    try_step(lambda: (wait_text("剩余电量", timeout=15, exact=False), sleep(1.0)), "等待总览（浅色）")
    try_step(lambda: shot("15-dashboard-light.png", "总览 · 浅色主题", settle=1.2), "截图 15-dashboard-light")
    try_step(lambda: tap_nav("能耗"), "切到能耗（浅色）")
    try_step(lambda: (wait_text("本月概览", timeout=12, exact=False), sleep(1.4)), "等待能耗页（浅色）")
    try_step(lambda: shot("16-energy-light.png", "能耗 · 总览（浅色主题）", settle=1.0), "截图 16-energy-light")

    # ---- 隐私模式：在浅色能耗页顶栏点隐私按钮（content-desc 含「隐私模式」） ----
    def toggle_privacy():
        nodes = ui_auto.parse_nodes(ui_auto.dump_xml())
        hits = [n for n in nodes if ui_auto.node_visible(n) and ("隐私模式" in (n["desc"] or "") or "隐私模式" in (n["text"] or "")) and n["cy"] < 400]
        if not hits:
            raise RuntimeError("未找到顶栏隐私模式按钮")
        n = hits[0]
        ui_auto.tap_node(n)
        log(f"tap privacy -> ({n['cx']},{n['cy']}) desc={n['desc']!r}")
        sleep(1.6)
        # 到总览页验证隐私模式的实际效果：车牌 / VIN 脱敏
        tap_nav("总览")
        wait_text("剩余电量", timeout=12, exact=False)
        sleep(1.2)
        shot("17-privacy-on-dashboard.png", "总览 · 隐私模式开启：车牌与 VIN 脱敏", settle=1.0)
    try_step(toggle_privacy, "切换隐私模式")

    # 恢复：隐私关闭、深色主题（尽量，失败不视为致命）
    def restore():
        try:
            nodes = ui_auto.parse_nodes(ui_auto.dump_xml())
            hits = [n for n in nodes if ui_auto.node_visible(n) and ("隐私模式" in (n["desc"] or "") or "隐私模式" in (n["text"] or "")) and n["cy"] < 400]
            if hits:
                ui_auto.tap_node(hits[0])
                sleep(1.0)
        except Exception:  # noqa: BLE001
            pass
        try:
            tap_nav("设置")
            sleep(1.0)
            for _ in range(4):
                if has_text("深色", exact=False):
                    break
                swipe(540, 1850, 540, 1150)
                sleep(0.8)
            if has_text("深色", exact=False):
                tap_text("深色", exact=False, pick="top", timeout=5)
                sleep(1.2)
        except Exception as e:  # noqa: BLE001
            log(f"恢复深色主题失败（不影响已抓取截图）：{e}")
    try_step(restore, "恢复深色主题/关闭隐私模式")


OUT_DIR = ROOT / "design" / "screenshots"


def main() -> None:
    global OUT_DIR
    ap = argparse.ArgumentParser(description="MG Go 模拟器截图流水线")
    ap.add_argument("--apk", default=str(ROOT / "build/app/outputs/flutter-apk/app-debug.apk"))
    ap.add_argument("--out-dir", default=str(OUT_DIR))
    ap.add_argument("--no-install", action="store_true", help="跳过 adb install（已安装时）")
    ap.add_argument("--no-clear", action="store_true", help="不清除应用数据（保留登录/缓存）")
    args = ap.parse_args()
    OUT_DIR = Path(args.out_dir)
    if not OUT_DIR.is_absolute():
        OUT_DIR = ROOT / OUT_DIR
    apk = Path(args.apk)
    if not apk.is_absolute():
        apk = ROOT / apk

    LOG_DIR.mkdir(parents=True, exist_ok=True)
    log(f"serial={SERIAL}  apk={apk}  out={OUT_DIR}")
    logcat = start_logcat()
    try:
        install_and_launch(apk, fresh=not args.no_clear, do_install=not args.no_install)
        main_flow()
    finally:
        sleep(0.5)
        logcat.terminate()
        try:
            logcat.wait(timeout=5)
        except Exception:  # noqa: BLE001
            logcat.kill()
        # 保存一份当前界面 dump 便于排查
        try:
            (LOG_DIR / "last_ui_dump.xml").write_text(ui_auto.dump_xml(), encoding="utf-8")
        except Exception:  # noqa: BLE001
            pass

    log("========== 截图清单 ==========")
    for name, rel, note in REPORT:
        log(f"  {name}  {rel}  ({note})")
    if FAILURES:
        log("========== 失败/跳过步骤 ==========")
        for f in FAILURES:
            log("  - " + f)
    log(f"done: {len(REPORT)} screenshots, {len(FAILURES)} failures")
    # 输出机器可读清单
    manifest = LOG_DIR / "screenshots_manifest.txt"
    manifest.write_text(
        "\n".join(f"{name}\t{rel}\t{note}" for name, rel, note in REPORT)
        + ("\n\nFAILURES:\n" + "\n".join(FAILURES) if FAILURES else "")
        + "\n",
        encoding="utf-8",
    )
    sys.exit(1 if FAILURES else 0)


if __name__ == "__main__":
    main()
