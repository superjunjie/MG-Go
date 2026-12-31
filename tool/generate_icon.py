#!/usr/bin/env python3
"""MG Go · 应用图标生成器（自研图形，不依赖任何参考项目素材）。

设计：深夜石墨底 + 「GO 能量字标」。
- 「G」= 青绿渐变几何 G（圆弧 + 横杠，代表电量/续航）
- 「O」= 暖橙渐变能量环，环内嵌一道暖橙渐变闪电（代表电驱/能量）
- 底部一条青绿→暖橙的能量基线 + 四芒星火花（象征能耗台账与电量）
- 背景：深夜石墨渐变 + 左上青绿微光 + 右下暖橙微光
- 不出现任何官方 MG 商标；不使用「07」字样，适配 MG 全系车主品牌 MG Go

用法：
  python3 tool/generate_icon.py                 # 生成 assets/icon + design/icon 预览
  python3 tool/generate_icon.py --android-res   # 额外写入 android/app/src/main/res 图标资源
  python3 tool/generate_icon.py --only-preview  # 仅用已有 1024 PNG 重排预览图

依赖：Google Chrome（headless 渲染 SVG）、Pillow（缩放与拼版）。
"""
from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
ASSETS_ICON = ROOT / "assets" / "icon"
DESIGN_ICON = ROOT / "design" / "icon"
ANDROID_RES = ROOT / "android" / "app" / "src" / "main" / "res"

CHROME_CANDIDATES = [
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
    "/Applications/Chromium.app/Contents/MacOS/Chromium",
    shutil.which("google-chrome") or "",
    shutil.which("chromium") or "",
    shutil.which("chromium-browser") or "",
]

# ---- 设计常量（1024 画布坐标）------------------------------------------------
BG_DEEP = "#070D12"
TEAL = "#3FE0B5"
ORANGE = "#FF9455"
AMBER = "#FFB454"

# 主图标完整 SVG（满幅背景，供 legacy 图标 / 商店 / 预览使用）。
ICON_SVG = """<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <defs>
    <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#101E27"/>
      <stop offset="0.52" stop-color="#0A141B"/>
      <stop offset="1" stop-color="#050A0E"/>
    </linearGradient>
    <radialGradient id="glowTeal" cx="0.24" cy="0.2" r="0.72">
      <stop offset="0" stop-color="{teal}" stop-opacity="0.30"/>
      <stop offset="0.45" stop-color="{teal}" stop-opacity="0.10"/>
      <stop offset="1" stop-color="{teal}" stop-opacity="0"/>
    </radialGradient>
    <radialGradient id="glowOrange" cx="0.84" cy="0.86" r="0.62">
      <stop offset="0" stop-color="{orange}" stop-opacity="0.26"/>
      <stop offset="0.5" stop-color="{orange}" stop-opacity="0.08"/>
      <stop offset="1" stop-color="{orange}" stop-opacity="0"/>
    </radialGradient>
    <linearGradient id="gGrad" x1="0.08" y1="0.12" x2="0.86" y2="0.9">
      <stop offset="0" stop-color="#A6FDE9"/>
      <stop offset="0.35" stop-color="#4BE8C0"/>
      <stop offset="0.76" stop-color="#2BCBA5"/>
      <stop offset="1" stop-color="#12A98B"/>
    </linearGradient>
    <linearGradient id="oGrad" x1="0.22" y1="0.04" x2="0.78" y2="0.98">
      <stop offset="0" stop-color="#FFE2B4"/>
      <stop offset="0.32" stop-color="#FFB877"/>
      <stop offset="0.66" stop-color="#FF9455"/>
      <stop offset="1" stop-color="#FF6B3D"/>
    </linearGradient>
    <linearGradient id="boltGrad" x1="0.2" y1="0" x2="0.8" y2="1">
      <stop offset="0" stop-color="#FFF6E2"/>
      <stop offset="0.42" stop-color="#FFC77A"/>
      <stop offset="1" stop-color="#FF9455"/>
    </linearGradient>
    <linearGradient id="baseline" x1="0" y1="0" x2="1" y2="0">
      <stop offset="0" stop-color="{teal}" stop-opacity="0.05"/>
      <stop offset="0.25" stop-color="{teal}" stop-opacity="0.95"/>
      <stop offset="0.72" stop-color="{amber}" stop-opacity="0.95"/>
      <stop offset="1" stop-color="{orange}" stop-opacity="0.08"/>
    </linearGradient>
    <filter id="softGlow" x="-30%" y="-30%" width="160%" height="160%">
      <feGaussianBlur stdDeviation="22"/>
    </filter>
    <filter id="markShadow" x="-20%" y="-20%" width="140%" height="140%">
      <feDropShadow dx="0" dy="18" stdDeviation="22" flood-color="#000000" flood-opacity="0.45"/>
    </filter>
  </defs>

  <!-- 深夜石墨底 + 双侧微光（满幅方形，启动器负责圆角/圆形遮罩） -->
  <g>
    <rect width="1024" height="1024" fill="url(#bg)"/>
    <rect width="1024" height="1024" fill="url(#glowTeal)"/>
    <rect width="1024" height="1024" fill="url(#glowOrange)"/>
    <!-- 极细的等高线装饰：能量波纹 -->
    <g fill="none" stroke="#8FB6C8" stroke-opacity="0.055" stroke-width="2">
      <circle cx="856" cy="828" r="150"/>
      <circle cx="856" cy="828" r="216"/>
      <circle cx="856" cy="828" r="282"/>
    </g>
    <g fill="none" stroke="#8FB6C8" stroke-opacity="0.04" stroke-width="2">
      <circle cx="196" cy="196" r="118"/>
      <circle cx="196" cy="196" r="176"/>
    </g>
    <!-- 内描边（视觉圆角提示，非裁切） -->
    <rect x="18" y="18" width="988" height="988" rx="216" fill="none" stroke="#FFFFFF" stroke-opacity="0.06" stroke-width="3"/>
  </g>

  <!-- 字标：青绿 G + 暖橙 O（环内闪电） -->
  <g transform="translate(0,-58)">
    <!-- 柔光 -->
    <g filter="url(#softGlow)" opacity="0.34">
      <path d="M 404 409 A 132 132 0 1 0 425.5 531 L 425.5 486 L 298 486" fill="none" stroke="{teal}" stroke-width="92" stroke-linecap="round" stroke-linejoin="round"/>
      <circle cx="716" cy="490" r="138" fill="none" stroke="{orange}" stroke-width="92"/>
    </g>
    <g filter="url(#markShadow)">
      <!-- G：圆弧 + 右侧横杠 -->
      <path d="M 404 409 A 132 132 0 1 0 425.5 531 L 425.5 486 L 298 486" fill="none" stroke="url(#gGrad)" stroke-width="92" stroke-linecap="round" stroke-linejoin="round"/>
      <!-- O：暖橙能量环 -->
      <circle cx="716" cy="490" r="138" fill="none" stroke="url(#oGrad)" stroke-width="92"/>
    </g>
    <!-- G 高光弧 -->
    <path d="M 262 360 A 148 148 0 0 1 352 328" fill="none" stroke="#FFFFFF" stroke-opacity="0.55" stroke-width="13" stroke-linecap="round"/>
    <!-- O 内闪电 -->
    <g transform="translate(716,490) scale(0.86)">
      <polygon points="17,-86 53,-86 15,-12 51,-12 -39,88 -15,14 -53,14" fill="url(#boltGrad)" stroke="#5A2410" stroke-opacity="0.35" stroke-width="3" stroke-linejoin="round"/>
    </g>
    <!-- O 内圈柔光 -->
    <circle cx="716" cy="490" r="52" fill="none" stroke="#FFE3C2" stroke-opacity="0.20" stroke-width="10"/>
    <!-- 能量基线 + 三个电量刻度 -->
    <rect x="214" y="884" width="596" height="20" rx="10" fill="url(#baseline)"/>
    <g fill="{teal}">
      <circle cx="240" cy="894" r="30" fill="{teal}" fill-opacity="0.12"/>
      <circle cx="240" cy="894" r="12" fill="{teal}"/>
    </g>
    <g fill="{orange}">
      <circle cx="786" cy="894" r="30" fill="{orange}" fill-opacity="0.14"/>
      <circle cx="786" cy="894" r="12" fill="{orange}"/>
    </g>
    <!-- 顶部小火花（四芒星），点亮「GO」 -->
    <g transform="translate(866,250)">
      <path d="M 0 -34 C 4 -12 12 -4 34 0 C 12 4 4 12 0 34 C -4 12 -12 4 -34 0 C -12 -4 -4 -12 0 -34 Z" fill="{amber}"/>
    </g>
  </g>
</svg>
"""

# 自适应图标前景（透明背景，标记位于中心 66% 安全区内；108dp 画布，图形缩放后居中）。
FOREGROUND_SVG = """<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <defs>
    <linearGradient id="gGrad" x1="0.08" y1="0.12" x2="0.86" y2="0.9">
      <stop offset="0" stop-color="#A6FDE9"/>
      <stop offset="0.35" stop-color="#4BE8C0"/>
      <stop offset="0.76" stop-color="#2BCBA5"/>
      <stop offset="1" stop-color="#12A98B"/>
    </linearGradient>
    <linearGradient id="oGrad" x1="0.22" y1="0.04" x2="0.78" y2="0.98">
      <stop offset="0" stop-color="#FFE2B4"/>
      <stop offset="0.32" stop-color="#FFB877"/>
      <stop offset="0.66" stop-color="#FF9455"/>
      <stop offset="1" stop-color="#FF6B3D"/>
    </linearGradient>
    <linearGradient id="boltGrad" x1="0.2" y1="0" x2="0.8" y2="1">
      <stop offset="0" stop-color="#FFF6E2"/>
      <stop offset="0.42" stop-color="#FFC77A"/>
      <stop offset="1" stop-color="#FF9455"/>
    </linearGradient>
    <linearGradient id="baseline" x1="0" y1="0" x2="1" y2="0">
      <stop offset="0" stop-color="{teal}" stop-opacity="0.05"/>
      <stop offset="0.25" stop-color="{teal}" stop-opacity="0.95"/>
      <stop offset="0.72" stop-color="{amber}" stop-opacity="0.95"/>
      <stop offset="1" stop-color="{orange}" stop-opacity="0.08"/>
    </linearGradient>
    <filter id="softGlow" x="-30%" y="-30%" width="160%" height="160%">
      <feGaussianBlur stdDeviation="20"/>
    </filter>
    <filter id="markShadow" x="-20%" y="-20%" width="140%" height="140%">
      <feDropShadow dx="0" dy="12" stdDeviation="16" flood-color="#000000" flood-opacity="0.40"/>
    </filter>
  </defs>
  <!-- 标记组原始中心约 (511, 502)，缩放 0.70 后居中到 (512, 512)；最远点距中心约 32dp &lt; 33dp 安全半径 -->
  <g transform="translate(512,512) scale(0.70) translate(-511,-502)">
    <g filter="url(#softGlow)" opacity="0.30">
      <path d="M 404 409 A 132 132 0 1 0 425.5 531 L 425.5 486 L 298 486" fill="none" stroke="{teal}" stroke-width="92" stroke-linecap="round" stroke-linejoin="round"/>
      <circle cx="716" cy="490" r="138" fill="none" stroke="{orange}" stroke-width="92"/>
    </g>
    <g filter="url(#markShadow)">
      <path d="M 404 409 A 132 132 0 1 0 425.5 531 L 425.5 486 L 298 486" fill="none" stroke="url(#gGrad)" stroke-width="92" stroke-linecap="round" stroke-linejoin="round"/>
      <circle cx="716" cy="490" r="138" fill="none" stroke="url(#oGrad)" stroke-width="92"/>
    </g>
    <path d="M 262 360 A 148 148 0 0 1 352 328" fill="none" stroke="#FFFFFF" stroke-opacity="0.55" stroke-width="13" stroke-linecap="round"/>
    <g transform="translate(716,490) scale(0.86)">
      <polygon points="17,-86 53,-86 15,-12 51,-12 -39,88 -15,14 -53,14" fill="url(#boltGrad)" stroke="#5A2410" stroke-opacity="0.35" stroke-width="3" stroke-linejoin="round"/>
    </g>
    <circle cx="716" cy="490" r="52" fill="none" stroke="#FFE3C2" stroke-opacity="0.20" stroke-width="10"/>
    <rect x="214" y="884" width="596" height="20" rx="10" fill="url(#baseline)"/>
    <circle cx="240" cy="894" r="12" fill="{teal}"/>
    <circle cx="786" cy="894" r="12" fill="{orange}"/>
    <g transform="translate(866,250)">
      <path d="M 0 -34 C 4 -12 12 -4 34 0 C 12 4 4 12 0 34 C -4 12 -12 4 -34 0 C -12 -4 -4 -12 0 -34 Z" fill="{amber}"/>
    </g>
  </g>
</svg>
"""


def find_chrome() -> str:
    for c in CHROME_CANDIDATES:
        if c and Path(c).exists():
            return c
    raise SystemExit("未找到 Google Chrome / Chromium，无法渲染 SVG。")


def render_svg(svg: str, out_png: Path, size: int = 1024, transparent: bool = False) -> None:
    """用 headless Chrome 把 SVG 渲染为 PNG（2x 超采样后由调用方缩放）。"""
    chrome = find_chrome()
    out_png.parent.mkdir(parents=True, exist_ok=True)
    html = (
        "<!doctype html><html><head><meta charset='utf-8'>"
        "<style>html,body{margin:0;padding:0;background:transparent;overflow:hidden}"
        "svg{display:block;width:100vw;height:100vh}</style></head><body>"
        + svg
        + "</body></html>"
    )
    with tempfile.TemporaryDirectory(prefix="mggo_icon_") as td:
        html_path = Path(td) / "icon.html"
        html_path.write_text(html, encoding="utf-8")
        raw = Path(td) / "raw.png"
        scale = 2
        cmd = [
            chrome,
            "--headless=new",
            "--disable-gpu",
            "--hide-scrollbars",
            "--no-first-run",
            "--no-default-browser-check",
            f"--user-data-dir={td}/chrome-profile",
            f"--window-size={size},{size}",
            f"--force-device-scale-factor={scale}",
            "--virtual-time-budget=1500",
            f"--screenshot={raw}",
        ]
        if transparent:
            cmd.append("--default-background-color=00000000")
        cmd.append(html_path.as_uri())
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=120)
        if proc.returncode != 0 or not raw.exists():
            raise SystemExit(f"Chrome 渲染失败：{proc.stderr[-800:]}")
        img = Image.open(raw).convert("RGBA")
        target = size * scale
        if img.size != (target, target):
            img = img.resize((target, target), Image.LANCZOS)
        img = img.resize((size, size), Image.LANCZOS)
        img.save(out_png)
        print(f"rendered {out_png.relative_to(ROOT)}  {img.size}  mode={img.mode}")


def fill_svg(template: str) -> str:
    return template.format(teal=TEAL, orange=ORANGE, amber=AMBER)


def font(size: int, bold: bool = True) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    candidates = [
        "/System/Library/Fonts/PingFang.ttc",
        "/System/Library/Fonts/STHeiti Medium.ttc",
        "/System/Library/Fonts/Hiragino Sans GB.ttc",
        "/System/Library/Fonts/Supplemental/Arial Bold.ttf" if bold else "/System/Library/Fonts/Supplemental/Arial.ttf",
        "/Library/Fonts/Arial Bold.ttf",
    ]
    for c in candidates:
        if Path(c).exists():
            try:
                return ImageFont.truetype(c, size=size)
            except Exception:
                continue
    return ImageFont.load_default()


def rounded_mask(size: int, radius: int) -> Image.Image:
    mask = Image.new("L", (size * 4, size * 4), 0)
    d = ImageDraw.Draw(mask)
    d.rounded_rectangle([0, 0, size * 4 - 1, size * 4 - 1], radius=radius * 4, fill=255)
    return mask.resize((size, size), Image.LANCZOS)


def build_preview(icon_path: Path, fg_path: Path, out_path: Path) -> None:
    """生成 design/icon/icon_preview.png：深/浅底、多尺寸、前景示意与设计要点。"""
    icon = Image.open(icon_path).convert("RGBA")
    fg = Image.open(fg_path).convert("RGBA")
    W, H = 1680, 1180
    canvas = Image.new("RGB", (W, H), "#0B1218")
    d = ImageDraw.Draw(canvas)
    d.rounded_rectangle([32, 36, 952, 1144], radius=36, fill="#0F1A22", outline="#1E2E3A", width=2)
    d.rounded_rectangle([976, 36, 1648, 1144], radius=36, fill="#EEF4F1", outline="#DCE7E1", width=2)

    f_title = font(42)
    f_sub = font(22, bold=False)
    f_h = font(26)
    f_small = font(20, bold=False)
    f_cap = font(18, bold=False)
    f_note = font(19, bold=False)

    white = "#F2F7F9"
    muted = "#8FA3B0"
    ink = "#10201B"
    ink_muted = "#5A6E67"

    # ---------------- 左：深色面板 ----------------
    d.text((80, 82), "MG Go · 应用图标", font=f_title, fill=white)
    d.text((80, 144), "青绿 G + 暖橙 O 能量字标（O 内置闪电）｜ #3FE0B5 · #FF9455", font=f_sub, fill=muted)

    big = icon.resize((480, 480), Image.LANCZOS)
    canvas.paste(big, (236, 202), rounded_mask(480, 110))
    d.text((80, 702), "1024 × 1024 主图标（圆角预览 · 源文件满幅方形）", font=f_cap, fill=muted)

    d.text((80, 782), "小尺寸辨识度（48 / 72 / 96 / 144 / 192）", font=f_h, fill=white)
    x = 100
    for px in (48, 72, 96, 144, 192):
        sm = icon.resize((px, px), Image.LANCZOS)
        m = rounded_mask(px, max(8, int(px * 0.23)))
        y = 1012 - px
        canvas.paste(sm, (x, y), m)
        label = str(px)
        tw = d.textlength(label, font=f_cap)
        d.text((x + px / 2 - tw / 2, 1030), label, font=f_cap, fill=muted)
        x += px + 30
    d.text((80, 1086), "深夜石墨底 · 高对比双色字标 · 自适应图标前景安全区 66%", font=f_cap, fill="#6C8290")

    # ---------------- 右：浅色面板 ----------------
    d.text((1008, 82), "浅色壁纸上的表现", font=f_title, fill=ink)
    d.text((1008, 144), "同一图标在浅色桌面背景下的对比与可读性", font=f_sub, fill=ink_muted)

    # 360 主图 + 设计要点
    canvas.paste(icon.resize((360, 360), Image.LANCZOS), (1008, 202), rounded_mask(360, 84))
    d.text((1008, 576), "浅色背景 · 360px", font=f_cap, fill=ink_muted)

    d.text((1414, 204), "设计要点", font=f_h, fill=ink)
    notes = [
        "自研图形，零素材",
        "「G」青绿能量弧",
        "「O」暖橙能量环",
        "环内闪电 + 火花",
        "大色块，48px 可读",
        "适配深色优先 UI",
    ]
    yy = 254
    for n in notes:
        d.ellipse([1416, yy + 8, 1426, yy + 18], fill="#0F9C82")
        d.text((1438, yy), n, font=f_note, fill=ink)
        yy += 40

    # 小尺寸 + 圆形遮罩
    d.text((1008, 648), "小尺寸与圆形遮罩", font=f_h, fill=ink)
    row = [("144", 144, False), ("96", 96, False), ("72", 72, False), ("48", 48, False), ("圆形", 96, True)]
    x = 1008
    base_y = 858
    for label, px, is_circle in row:
        sm = icon.resize((px, px), Image.LANCZOS)
        m = rounded_mask(px, max(8, int(px * 0.23)))
        if is_circle:
            cm = Image.new("L", (px * 4, px * 4), 0)
            ImageDraw.Draw(cm).ellipse([0, 0, px * 4 - 1, px * 4 - 1], fill=255)
            m = cm.resize((px, px), Image.LANCZOS)
        canvas.paste(sm, (x, base_y - px), m)
        tw = d.textlength(label, font=f_cap)
        d.text((x + px / 2 - tw / 2, base_y + 12), label, font=f_cap, fill=ink_muted)
        x += px + 36

    # 自适应前景（透明棋盘格）
    fx, fy, fs = 1008, 916, 208
    checker = Image.new("RGB", (fs, fs), "#CBD6D1")
    cd = ImageDraw.Draw(checker)
    for yy2 in range(0, fs, 26):
        for xx2 in range(0, fs, 26):
            if (xx2 // 26 + yy2 // 26) % 2 == 0:
                cd.rectangle([xx2, yy2, xx2 + 25, yy2 + 25], fill="#E4ECE8")
    canvas.paste(checker, (fx, fy))
    fgr = fg.resize((fs, fs), Image.LANCZOS)
    canvas.paste(fgr, (fx, fy), fgr)
    d.text((1236, 916), "自适应图标前景层", font=f_h, fill=ink)
    d.text((1236, 956), "透明背景，安全区 66%", font=f_note, fill=ink_muted)
    d.text((1236, 990), "系统可叠加任意壁纸底色", font=f_note, fill=ink_muted)
    d.text((1236, 1024), "与圆形/圆角/水滴遮罩兼容", font=f_note, fill=ink_muted)

    canvas.save(out_path)
    print(f"preview {out_path.relative_to(ROOT)}  {canvas.size}")


def write_android_res() -> None:
    """把图标写入 Android res（legacy + adaptive icon）。仅在 android/ 已脚手架后运行。"""
    if not ANDROID_RES.exists():
        print(f"跳过 Android 资源：{ANDROID_RES} 不存在（android 脚手架尚未生成）")
        return
    icon = Image.open(ASSETS_ICON / "app_icon.png").convert("RGBA")
    fg = Image.open(ASSETS_ICON / "app_icon_foreground.png").convert("RGBA")

    legacy = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    for folder, px in legacy.items():
        out_dir = ANDROID_RES / folder
        out_dir.mkdir(parents=True, exist_ok=True)
        img = icon.resize((px, px), Image.LANCZOS)
        img.save(out_dir / "ic_launcher.png")
        # 圆形/自适应兜底也写入 ic_launcher_round（同一图形，launcher 用圆形遮罩裁切）
        img.save(out_dir / "ic_launcher_round.png")
        print(f"android {folder}/ic_launcher.png {px}px (+round)")

    # adaptive icon 前景：108dp 画布，各密度
    adaptive = {
        "mipmap-mdpi": 108,
        "mipmap-hdpi": 162,
        "mipmap-xhdpi": 216,
        "mipmap-xxhdpi": 324,
        "mipmap-xxxhdpi": 432,
    }
    for folder, px in adaptive.items():
        out_dir = ANDROID_RES / folder
        out_dir.mkdir(parents=True, exist_ok=True)
        img = fg.resize((px, px), Image.LANCZOS)
        img.save(out_dir / "ic_launcher_foreground.png")
        print(f"android {folder}/ic_launcher_foreground.png {px}px")

    anydpi = ANDROID_RES / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    adaptive_xml = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
"""
    (anydpi / "ic_launcher.xml").write_text(adaptive_xml, encoding="utf-8")
    (anydpi / "ic_launcher_round.xml").write_text(adaptive_xml, encoding="utf-8")

    values = ANDROID_RES / "values"
    values.mkdir(parents=True, exist_ok=True)
    colors_xml = """<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#070D12</color>
</resources>
"""
    (values / "ic_launcher_background.xml").write_text(colors_xml, encoding="utf-8")
    print("android adaptive icon xml + ic_launcher_background color written")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--android-res", action="store_true", help="写入 android/app/src/main/res 图标资源")
    ap.add_argument("--only-preview", action="store_true", help="仅用已有 PNG 重排预览图")
    ap.add_argument("--svg-only", action="store_true", help="仅写出 SVG 源文件")
    args = ap.parse_args()

    ASSETS_ICON.mkdir(parents=True, exist_ok=True)
    DESIGN_ICON.mkdir(parents=True, exist_ok=True)

    icon_svg = fill_svg(ICON_SVG)
    fg_svg = fill_svg(FOREGROUND_SVG)
    (DESIGN_ICON / "icon_source.svg").write_text(icon_svg, encoding="utf-8")
    (DESIGN_ICON / "icon_foreground_source.svg").write_text(fg_svg, encoding="utf-8")
    print("svg sources written to design/icon/")
    if args.svg_only:
        return

    icon_png = ASSETS_ICON / "app_icon.png"
    fg_png = ASSETS_ICON / "app_icon_foreground.png"
    if not args.only_preview:
        render_svg(icon_svg, icon_png, size=1024, transparent=False)
        render_svg(fg_svg, fg_png, size=1024, transparent=True)
        # 另存一份 512 便于文档/README 引用
        Image.open(icon_png).convert("RGB").resize((512, 512), Image.LANCZOS).save(
            DESIGN_ICON / "app_icon_512.png"
        )
        Image.open(icon_png).convert("RGB").save(
            DESIGN_ICON / "app_icon_1024.png"
        )
    build_preview(icon_png, fg_png, DESIGN_ICON / "icon_preview.png")
    if args.android_res:
        write_android_res()


if __name__ == "__main__":
    main()
