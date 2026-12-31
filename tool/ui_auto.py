#!/usr/bin/env python3
"""MG Go · adb UI 自动化小工具。

子命令：
  ui_auto.py info                         打印设备/焦点 Activity/屏幕尺寸
  ui_auto.py texts [--all]                列出当前界面的可点击/文本节点（uiautomator dump）
  ui_auto.py dump [--raw]                 打印原始 XML 或节点表
  ui_auto.py tap <text> [--exact] [--index N] [--timeout 8]
                                          点击包含指定文本的节点（优先 clickable，其次中心点）
  ui_auto.py tap-desc <desc>              点击 content-desc 匹配的节点
  ui_auto.py tap-xy <x> <y>               按屏幕坐标点击
  ui_auto.py shot <out.png>               截图（adb exec-out screencap -p）
  ui_auto.py swipe <x1> <y1> <x2> <y2> [ms]
  ui_auto.py key <keycode>                发送按键（如 KEYCODE_BACK / 4）
  ui_auto.py wait <text> [--timeout 10]   等待文本出现
  ui_auto.py sleep <sec>

设备序列号默认取 $MG_GO_EMULATOR_SERIAL 或 emulator-5554；adb 默认 $ANDROID_HOME/platform-tools/adb。
"""
from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ANDROID_HOME = os.environ.get("ANDROID_HOME") or str(Path.home() / "Library/Android/sdk")
ADB = os.environ.get("MG_GO_ADB") or str(Path(ANDROID_HOME) / "platform-tools/adb")
SERIAL = os.environ.get("MG_GO_EMULATOR_SERIAL") or "emulator-5554"


def adb(*args: str, timeout: float = 60, binary: bool = False):
    cmd = [ADB, "-s", SERIAL, *args]
    proc = subprocess.run(cmd, capture_output=True, timeout=timeout)
    if binary:
        return proc
    out = proc.stdout.decode("utf-8", errors="replace")
    err = proc.stderr.decode("utf-8", errors="replace")
    return proc.returncode, out, err


def shell(cmd: str, timeout: float = 60) -> str:
    rc, out, err = adb("shell", cmd, timeout=timeout)
    return out.replace("\r", "")


def dump_xml(retries: int = 3) -> str:
    last = ""
    for _ in range(retries):
        out = shell("uiautomator dump /sdcard/mggo_ui.xml 2>&1 && cat /sdcard/mggo_ui.xml")
        m = re.search(r"<\?xml.*?</hierarchy>", out, re.S)
        if m:
            return m.group(0)
        last = out.strip()
        time.sleep(0.6)
    # 个别系统 dump 输出有截断，直接拉文件
    rc, out, err = adb("exec-out", "cat", "/sdcard/mggo_ui.xml")
    m = re.search(r"<\?xml.*?</hierarchy>", out, re.S)
    if m:
        return m.group(0)
    raise RuntimeError(f"uiautomator dump 失败：{last or err.strip()}")


def parse_nodes(xml: str):
    nodes = []
    try:
        root = ET.fromstring(xml.encode("utf-8"))
    except ET.ParseError:
        # 容错：清理非法控制字符后再解析
        cleaned = re.sub(r"[\x00-\x08\x0b\x0c\x0e-\x1f]", "", xml)
        root = ET.fromstring(cleaned.encode("utf-8"))
    for n in root.iter("node"):
        b = n.attrib.get("bounds", "")
        m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", b)
        if not m:
            continue
        x1, y1, x2, y2 = map(int, m.groups())
        nodes.append(
            {
                "text": n.attrib.get("text", ""),
                "desc": n.attrib.get("content-desc", ""),
                "res": n.attrib.get("resource-id", ""),
                "cls": n.attrib.get("class", ""),
                "clickable": n.attrib.get("clickable") == "true",
                "scrollable": n.attrib.get("scrollable") == "true",
                "enabled": n.attrib.get("enabled") != "false",
                "cx": (x1 + x2) // 2,
                "cy": (y1 + y2) // 2,
                "bounds": (x1, y1, x2, y2),
                "w": x2 - x1,
                "h": y2 - y1,
            }
        )
    return nodes


def find_nodes(nodes, text: str, exact: bool = False, use_desc: bool = False):
    """匹配节点文本。

    Flutter 在 Android 上把 Semantics label 暴露在 uiautomator 的 content-desc（而非 text），
    原生控件则多在 text。默认两者都匹配；use_desc=True 时只匹配 content-desc。
    """
    needle = text.strip()
    hits = []
    for n in nodes:
        vals = [(n["desc"] or "").strip()]
        if not use_desc:
            vals.append((n["text"] or "").strip())
        for val in vals:
            if not val:
                continue
            if exact:
                if val == needle:
                    hits.append(n)
                    break
            elif needle in val:
                hits.append(n)
                break
    return hits


def node_visible(n):
    return n["w"] > 0 and n["h"] > 0 and n["cx"] > 0 and n["cy"] > 0


def wait_text(text: str, timeout: float = 10, exact: bool = False, use_desc: bool = False):
    deadline = time.time() + timeout
    last_err = None
    while time.time() < deadline:
        try:
            nodes = parse_nodes(dump_xml(retries=1))
            hits = [n for n in find_nodes(nodes, text, exact=exact, use_desc=use_desc) if node_visible(n)]
            if hits:
                return hits
        except Exception as e:  # noqa: BLE001
            last_err = e
        time.sleep(0.5)
    raise RuntimeError(f"等待文本「{text}」超时（{timeout}s）{f'：{last_err}' if last_err else ''}")


def tap_node(n):
    adb("shell", "input", "tap", str(n["cx"]), str(n["cy"]))
    return n


def cmd_info(_args):
    print(f"serial={SERIAL}  adb={ADB}")
    rc, out, err = adb("get-state")
    print(f"state={out.strip() or err.strip()}")
    print("wb_size=" + shell("wm size").strip())
    print("density=" + shell("wm density").strip())
    print("locale=" + shell("getprop persist.sys.locale").strip() + " / " + shell("getprop ro.product.locale").strip())
    focus = shell("dumpsys window | grep -E 'mCurrentFocus|mFocusedApp' | head -4")
    print("focus:\n" + focus.strip())
    act = shell("dumpsys activity activities | grep -E 'mResumedActivity|topResumedActivity' | head -3")
    print("activity:\n" + act.strip())


def cmd_texts(args):
    xml = dump_xml()
    nodes = parse_nodes(xml)
    shown = 0
    for n in nodes:
        if not node_visible(n):
            continue
        if not args.all and not (n["text"] or n["desc"] or n["clickable"] or n["scrollable"]):
            continue
        tags = []
        if n["clickable"]:
            tags.append("CLICK")
        if n["scrollable"]:
            tags.append("SCROLL")
        t = n["text"].replace("\n", "\\n")
        d = n["desc"].replace("\n", "\\n")
        if not args.all and not (t or d) and not n["clickable"]:
            continue
        print(f"{n['cx']:>5},{n['cy']:>5}  [{n['w']}x{n['h']}]  {' '.join(tags):<10} text={t!r} desc={d!r} cls={n['cls'].split('.')[-1]}")
        shown += 1
    print(f"--- {shown} nodes (of {len(nodes)}) ---")


def cmd_dump(args):
    xml = dump_xml()
    if args.raw:
        print(xml)
    else:
        for n in parse_nodes(xml):
            print(n)


def cmd_tap(args):
    deadline = time.time() + args.timeout
    last = None
    while time.time() < deadline:
        try:
            nodes = parse_nodes(dump_xml(retries=1))
        except Exception as e:  # noqa: BLE001
            last = e
            time.sleep(0.4)
            continue
        hits = [n for n in find_nodes(nodes, args.text, exact=args.exact) if node_visible(n)]
        if hits:
            if args.index >= len(hits):
                raise SystemExit(f"找到 {len(hits)} 个「{args.text}」，index={args.index} 越界")
            n = hits[args.index]
            # 优先点击可点击祖先（Flutter 语义里文本节点自身常不可点）
            tap_node(n)
            print(f"tap '{args.text}' -> ({n['cx']},{n['cy']}) bounds={n['bounds']} text={n['text']!r}")
            return
        last = f"未找到「{args.text}」"
        time.sleep(0.4)
    raise SystemExit(f"点击失败：{last}")


def cmd_tap_desc(args):
    deadline = time.time() + args.timeout
    while time.time() < deadline:
        try:
            nodes = parse_nodes(dump_xml(retries=1))
        except Exception:  # noqa: BLE001
            time.sleep(0.4)
            continue
        hits = [n for n in find_nodes(nodes, args.desc, exact=args.exact, use_desc=True) if node_visible(n)]
        if hits:
            n = hits[args.index]
            tap_node(n)
            print(f"tap desc '{args.desc}' -> ({n['cx']},{n['cy']}) bounds={n['bounds']}")
            return
        time.sleep(0.4)
    raise SystemExit(f"点击失败：未找到 content-desc「{args.desc}」")


def cmd_tap_xy(args):
    adb("shell", "input", "tap", str(args.x), str(args.y))
    print(f"tap ({args.x},{args.y})")


def cmd_shot(args):
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    proc = adb("exec-out", "screencap", "-p", timeout=90, binary=True)
    data = proc.stdout
    if proc.returncode not in (0, None) and not data:
        raise SystemExit(f"screencap 失败：{proc.stderr.decode('utf-8', 'replace')[:300]}")
    if not data.startswith(b"\x89PNG"):
        raise SystemExit(f"screencap 返回非 PNG（{len(data)} bytes）：{data[:80]!r}")
    out.write_bytes(data)
    print(f"shot {out}  {len(data)} bytes")


def cmd_swipe(args):
    adb("shell", "input", "swipe", str(args.x1), str(args.y1), str(args.x2), str(args.y2), str(args.ms))
    print(f"swipe ({args.x1},{args.y1}) -> ({args.x2},{args.y2}) {args.ms}ms")


def cmd_key(args):
    adb("shell", "input", "keyevent", str(args.keycode))
    print(f"key {args.keycode}")


def cmd_wait(args):
    hits = wait_text(args.text, timeout=args.timeout, exact=args.exact, use_desc=args.desc)
    print(f"found '{args.text}' at ({hits[0]['cx']},{hits[0]['cy']})")


def main() -> None:
    ap = argparse.ArgumentParser(description="MG Go adb UI automation helper")
    sub = ap.add_subparsers(dest="cmd", required=True)

    sub.add_parser("info", help="设备与前台 Activity 信息")

    p = sub.add_parser("texts", help="列出文本/可点击节点")
    p.add_argument("--all", action="store_true")

    p = sub.add_parser("dump", help="打印节点/原始 XML")
    p.add_argument("--raw", action="store_true")

    p = sub.add_parser("tap", help="按文本点击")
    p.add_argument("text")
    p.add_argument("--exact", action="store_true")
    p.add_argument("--index", type=int, default=0)
    p.add_argument("--timeout", type=float, default=8)

    p = sub.add_parser("tap-desc", help="按 content-desc 点击")
    p.add_argument("desc")
    p.add_argument("--exact", action="store_true")
    p.add_argument("--index", type=int, default=0)
    p.add_argument("--timeout", type=float, default=8)

    p = sub.add_parser("tap-xy", help="坐标点击")
    p.add_argument("x", type=int)
    p.add_argument("y", type=int)

    p = sub.add_parser("shot", help="截图")
    p.add_argument("out")

    p = sub.add_parser("swipe", help="滑动")
    p.add_argument("x1", type=int)
    p.add_argument("y1", type=int)
    p.add_argument("x2", type=int)
    p.add_argument("y2", type=int)
    p.add_argument("ms", type=int, nargs="?", default=300)

    p = sub.add_parser("key", help="按键")
    p.add_argument("keycode")

    p = sub.add_parser("wait", help="等待文本")
    p.add_argument("text")
    p.add_argument("--timeout", type=float, default=10)
    p.add_argument("--exact", action="store_true")
    p.add_argument("--desc", action="store_true")

    sub.add_parser("sleep", help="等待").add_argument("sec", type=float)

    args = ap.parse_args()
    handlers = {
        "info": cmd_info,
        "texts": cmd_texts,
        "dump": cmd_dump,
        "tap": cmd_tap,
        "tap-desc": cmd_tap_desc,
        "tap-xy": cmd_tap_xy,
        "shot": cmd_shot,
        "swipe": cmd_swipe,
        "key": cmd_key,
        "wait": cmd_wait,
        "sleep": lambda a: time.sleep(a.sec),
    }
    handlers[args.cmd](args)


if __name__ == "__main__":
    main()
