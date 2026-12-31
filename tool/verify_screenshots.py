#!/usr/bin/env python3
"""MG Go · 截图有效性校验。

检查 design/screenshots/*.png：
- PNG 可读、尺寸合理（模拟器 1080×2400）
- 文件大小、颜色数、亮度均值/方差：排除全黑、全白、纯色等无效截图
- 必须存在的关键页面清单（缺失记为失败，可在 --allow-missing 下仅警告）

用法：python3 tool/verify_screenshots.py [--dir design/screenshots]
退出码：0 全部有效且关键截图齐全；1 存在无效或缺失。
"""
from __future__ import annotations

import argparse
import hashlib
import sys
from pathlib import Path

from PIL import Image, ImageStat

ROOT = Path(__file__).resolve().parent.parent

REQUIRED = [
    ("01-welcome.png", "欢迎页"),
    ("03-dashboard.png", "总览（示例数据）"),
    ("04-status.png", "车况"),
    ("05-energy-overview.png", "能耗·总览"),
    ("06-energy-trend.png", "能耗·趋势"),
    ("07-energy-distribution.png", "能耗·分布"),
    ("08-energy-driving.png", "能耗·驾驶行为"),
    ("09-energy-charging.png", "能耗·充电行为"),
    ("11-records.png", "记录"),
    ("13-settings.png", "设置"),
    ("14-settings-light.png", "设置·浅色"),
    ("15-dashboard-light.png", "总览·浅色"),
    ("16-energy-light.png", "能耗·浅色"),
    ("17-privacy-on-dashboard.png", "总览·隐私模式开启（VIN/车牌脱敏）"),
]

OPTIONAL = [
    "02-welcome-login.png",
    "10-energy-prev-month.png",
    "12-record-detail.png",
]


def inspect(path: Path):
    img = Image.open(path)
    img.load()
    w, h = img.size
    rgb = img.convert("RGB")
    # 抽样统计（每 4 像素取 1，足够且快）
    small = rgb.resize((w // 4 or 1, h // 4 or 1), Image.BILINEAR)
    stat = ImageStat.Stat(small)
    mean = sum(stat.mean) / 3.0
    stdev = sum(stat.stddev) / 3.0
    colors = small.getcolors(maxcolors=1_000_000)
    uniq = len(colors) if colors else 999_999
    size = path.stat().st_size
    problems = []
    if w < 400 or h < 600:
        problems.append(f"尺寸过小 {w}x{h}")
    if size < 20_000:
        problems.append(f"文件过小 {size}B")
    if mean < 4:
        problems.append(f"画面几乎全黑（亮度均值 {mean:.1f}）")
    if mean > 251:
        problems.append(f"画面几乎全白（亮度均值 {mean:.1f}）")
    if stdev < 5:
        problems.append(f"画面近乎纯色（标准差 {stdev:.1f}）")
    if uniq < 60:
        problems.append(f"颜色过少（{uniq}）")
    md5 = hashlib.md5(path.read_bytes()).hexdigest()
    return {
        "size": (w, h),
        "bytes": size,
        "mean": mean,
        "stdev": stdev,
        "unique": uniq,
        "md5": md5,
        "problems": problems,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dir", default=str(ROOT / "design" / "screenshots"))
    ap.add_argument("--allow-missing", action="store_true", help="关键截图缺失只警告不失败")
    args = ap.parse_args()
    d = Path(args.dir)
    if not d.is_absolute():
        d = ROOT / d
    if not d.exists():
        print(f"目录不存在：{d}")
        sys.exit(1)

    pngs = sorted(d.glob("*.png"))
    failed = False
    print(f"截图目录：{d}（{len(pngs)} 张 PNG）")
    print(f"{'file':<32}{'size':<11}{'bytes':>9}  {'mean':>6} {'std':>6} {'colors':>7}  {'md5':<10} status")
    print("-" * 112)
    md5s: dict[str, list[str]] = {}
    for p in pngs:
        try:
            info = inspect(p)
        except Exception as e:  # noqa: BLE001
            print(f"{p.name:<32} 读取失败：{e}")
            failed = True
            continue
        md5s.setdefault(info["md5"], []).append(p.name)
        status = "OK" if not info["problems"] else "INVALID: " + "; ".join(info["problems"])
        if info["problems"]:
            failed = True
        print(
            f"{p.name:<32}{info['size'][0]}x{info['size'][1]:<6}{info['bytes']:>9}  "
            f"{info['mean']:>6.1f} {info['stdev']:>6.1f} {info['unique']:>7}  {info['md5'][:8]:<10} {status}"
        )

    dup = {k: v for k, v in md5s.items() if len(v) > 1}
    print()
    if dup:
        failed = True
        print("发现重复截图（MD5 相同）：")
        for k, v in dup.items():
            print(f"  - {k}: {', '.join(v)}")
    else:
        print(f"MD5 唯一性：{len(pngs)} 张截图、{len(md5s)} 个唯一 MD5，无重复 ✓")

    # 写出 md5 清单（design/screenshots/md5.txt）
    manifest = d / "md5.txt"
    try:
        lines = []
        for p in pngs:
            info = inspect(p) if p.name not in {n for v in dup.values() for n in v} else None
            if info is None:
                info = {"md5": hashlib.md5(p.read_bytes()).hexdigest()}
            lines.append(f"{info['md5']}  {p.name}")
        manifest.write_text("\n".join(lines) + "\n", encoding="utf-8")
        print(f"已写出 MD5 清单：{manifest}")
    except Exception as e:  # noqa: BLE001
        print(f"写出 md5.txt 失败：{e}")

    names = {p.name for p in pngs}
    missing_req = [(n, desc) for n, desc in REQUIRED if n not in names]
    missing_opt = [n for n in OPTIONAL if n not in names]
    print()
    if missing_req:
        print("缺少关键截图：")
        for n, desc in missing_req:
            print(f"  - {n}  ({desc})")
        if not args.allow_missing:
            failed = True
    else:
        print(f"关键截图齐全（{len(REQUIRED)}/{len(REQUIRED)}）。")
    if missing_opt:
        print("未包含的可选截图：" + ", ".join(missing_opt))
    print("\nRESULT:", "FAIL" if failed else "PASS")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
