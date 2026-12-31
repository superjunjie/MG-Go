import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../models/vehicle_status.dart';
import 'common.dart';

/// 电量环：60 格刻度 + 蓝色渐变进度弧 + 中央大数字。
/// 百分比为 null 时显示「— / 接口未提供」，绝不猜测。
class BatteryRing extends StatelessWidget {
  const BatteryRing({
    super.key,
    required this.percent,
    this.size = 136,
    this.caption = '剩余电量',
    this.lowThreshold = 20,
  });

  /// 0-100；null 表示接口未提供。
  final double? percent;
  final double size;
  final String caption;

  /// 低于等于该值时用暖色提示低电量（纯视觉提示，不改变数据）。
  final double lowThreshold;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final p = percent?.clamp(0.0, 100.0).toDouble();
    final low = p != null && p <= lowThreshold;
    final arcColor = low ? colors.warning : colors.accent;
    final isMissing = p == null;
    return Semantics(
      label: isMissing ? '剩余电量接口未提供' : '剩余电量 ${formatNumber(p)}%',
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            Positioned.fill(
              child: CustomPaint(
                painter: _BatteryRingPainter(
                  percent: p,
                  color: arcColor,
                  trackColor: colors.grid,
                  tickColor: colors.cardBorder,
                  strokeWidth: size * 0.06,
                ),
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: <Widget>[
                    Text(
                      isMissing ? '—' : formatNumber(p),
                      style: TextStyle(
                        fontSize: size * 0.265,
                        fontWeight: FontWeight.w700,
                        height: 1.0,
                        letterSpacing: -1.1,
                        color: isMissing ? colors.textFaint : colors.ink,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                    if (!isMissing)
                      Padding(
                        padding: const EdgeInsets.only(left: 1.5),
                        child: Text(
                          '%',
                          style: TextStyle(
                            fontSize: size * 0.105,
                            fontWeight: FontWeight.w600,
                            height: 1.0,
                            color: low ? colors.warning : colors.textMuted,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  isMissing ? '接口未提供' : caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: size * 0.082,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                    letterSpacing: 0.2,
                    color: low ? colors.warning : colors.textMuted,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BatteryRingPainter extends CustomPainter {
  _BatteryRingPainter({
    required this.percent,
    required this.color,
    required this.trackColor,
    required this.tickColor,
    required this.strokeWidth,
  });

  final double? percent;
  final Color color;
  final Color trackColor;
  final Color tickColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final tickOuter = size.width / 2 - 1;
    final tickInner = tickOuter - size.width * 0.024;
    const tickCount = 60;
    for (var i = 0; i < tickCount; i++) {
      final angle = -math.pi / 2 + i * (2 * math.pi / tickCount);
      final major = i % 5 == 0;
      final tickPaint = Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = major ? 1.6 : 1.0
        ..color = tickColor.withValues(alpha: major ? 0.95 : 0.5);
      final r1 = tickOuter;
      final r2 = major ? tickInner - 1.2 : tickInner + 0.8;
      canvas.drawLine(
        center + Offset(math.cos(angle) * r2, math.sin(angle) * r2),
        center + Offset(math.cos(angle) * r1, math.sin(angle) * r1),
        tickPaint,
      );
    }
    final radius = size.width / 2 - strokeWidth / 2 - size.width * 0.07;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = trackColor;
    canvas.drawCircle(center, radius, track);
    final value = percent;
    if (value == null || value <= 0) return;
    final sweep = math.pi * 2 * (value / 100);
    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: math.pi * 1.5,
        colors: <Color>[
          color.withValues(alpha: 0.45),
          color,
        ],
      ).createShader(rect);
    canvas.drawArc(rect, -math.pi / 2, sweep, false, arcPaint);
  }

  @override
  bool shouldRepaint(covariant _BatteryRingPainter oldDelegate) =>
      oldDelegate.percent != percent ||
      oldDelegate.color != color ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.tickColor != tickColor ||
      oldDelegate.strokeWidth != strokeWidth;
}

/// 四轮胎压可视化（LeapMore 风格）：
/// 自有顶视车模居中、车头朝上；四个轻量读数气泡分布在车模左右两侧，
/// 通过细引线指向对应车轮位置。任一轮缺失时该气泡显示「— / 接口未提供」。
class TirePressureDiagram extends StatelessWidget {
  const TirePressureDiagram({
    super.key,
    required this.status,
    this.height = 264,
  });

  final VehicleStatus? status;
  final double height;

  static const List<String> _labels = <String>['左前', '右前', '左后', '右后'];

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = colors.brightness == Brightness.dark;
    final values = <double?>[
      status?.frontLeftTireBar,
      status?.frontRightTireBar,
      status?.rearLeftTireBar,
      status?.rearRightTireBar,
    ];
    final allMissing = values.every((double? v) => v == null);
    final stageColors = dark
        ? <Color>[
            colors.cardHi.withValues(alpha: 0.72),
            Color.lerp(colors.cardHi, colors.skyTop, 0.45)!
                .withValues(alpha: 0.55),
          ]
        : <Color>[
            colors.cardHi,
            Color.lerp(colors.cardHi, colors.skyTop, 0.42)!,
          ];
    final bubbleBg = dark ? colors.card : colors.card;
    final bubbleBorder = colors.cardBorder.withValues(alpha: dark ? 0.9 : 0.85);
    final shadowColor = dark ? colors.pageFloor : colors.ink;
    final leaderColor = colors.textFaint.withValues(alpha: dark ? 0.6 : 0.68);
    final dotMissing = colors.textFaint.withValues(alpha: 0.85);

    return SizedBox(
      height: height,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final width = constraints.maxWidth;
              final carH = math.min(244.0, width * 0.72);
              final carW = carH * 640 / 1200;
              final carLeft = (width - carW) / 2;
              final carTop = (height - carH) / 2;
              const double side = 12;
              const double bubbleH = 52;
              final bubbleW =
                  (carLeft - side - 16).clamp(54.0, 68.0).toDouble();
              final frontY = carTop + carH * 0.305;
              final rearY = carTop + carH * 0.735;
              final axles = <double>[frontY, frontY, rearY, rearY];
              final leftDot = carLeft + carW * 0.20;
              final rightDot = carLeft + carW * 0.80;

              return DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: stageColors,
                  ),
                  border: dark
                      ? Border.all(
                          color: colors.cardBorder.withValues(alpha: 0.45),
                        )
                      : null,
                ),
                child: Stack(
                  clipBehavior: Clip.antiAlias,
                  children: <Widget>[
                    // 车模背后的柔和冷雾光晕。
                    Positioned(
                      left: carLeft - carW * 0.35,
                      top: carTop + carH * 0.08,
                      width: carW * 1.7,
                      height: carH * 0.84,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.all(
                              Radius.elliptical(carW * 0.85, carH * 0.42),
                            ),
                            gradient: RadialGradient(
                              colors: <Color>[
                                colors.accent
                                    .withValues(alpha: dark ? 0.14 : 0.07),
                                colors.accent.withValues(alpha: 0),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    // 顶视车模（自有素材，车头朝上）；缺失素材时用图标兜底。
                    Positioned(
                      left: carLeft,
                      top: carTop,
                      width: carW,
                      height: carH,
                      child: Opacity(
                        opacity: allMissing ? 0.72 : 1,
                        child: Image.asset(
                          'assets/vehicle/tire_top.png',
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.high,
                          semanticLabel: '车辆顶视图，车头朝上',
                          errorBuilder: (
                            BuildContext context,
                            Object error,
                            StackTrace? stackTrace,
                          ) =>
                              Center(
                            child: Icon(
                              Icons.directions_car_filled_rounded,
                              size: math.min(72, carW * 0.72),
                              color: colors.textFaint.withValues(alpha: 0.6),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // 细引线 + 车轮定位点。
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: _TireLeaderPainter(
                            axles: axles,
                            leftStart: side + bubbleW,
                            rightStart: width - side - bubbleW,
                            leftEnd: leftDot,
                            rightEnd: rightDot,
                            lineColor: leaderColor,
                            accentColor: colors.accent,
                            missingColor: dotMissing,
                            hasValue: <bool>[
                              for (final double? v in values) v != null,
                            ],
                          ),
                        ),
                      ),
                    ),
                    // 四个轻量读数气泡：左前 / 右前 / 左后 / 右后。
                    for (var i = 0; i < 4; i++)
                      Positioned(
                        top: axles[i] - bubbleH / 2,
                        left: i.isEven ? side : null,
                        right: i.isOdd ? side : null,
                        width: bubbleW,
                        height: bubbleH,
                        child: _TireBubble(
                          label: _labels[i],
                          value: values[i],
                          background: bubbleBg,
                          borderColor: bubbleBorder,
                          shadowColor: shadowColor,
                          dark: dark,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 胎压读数小气泡：上方轮位标签，下方读数（2.4 bar）或缺失占位（— 接口未提供）。
class _TireBubble extends StatelessWidget {
  const _TireBubble({
    required this.label,
    required this.value,
    required this.background,
    required this.borderColor,
    required this.shadowColor,
    required this.dark,
  });

  final String label;
  final double? value;
  final Color background;
  final Color borderColor;
  final Color shadowColor;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final hasValue = value != null;
    return Semantics(
      container: true,
      label: hasValue
          ? '$label轮胎压 ${formatNumber(value, decimals: 1)} bar'
          : '$label轮胎压接口未提供',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: borderColor),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: shadowColor.withValues(alpha: dark ? 0.32 : 0.10),
              blurRadius: 10,
              spreadRadius: -2,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                height: 1.15,
                letterSpacing: 0.2,
                color: colors.textMuted,
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: hasValue
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: <Widget>[
                        Text(
                          formatNumber(value, decimals: 1),
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            height: 1.1,
                            letterSpacing: -0.2,
                            color: colors.ink,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Text(
                          'bar',
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                            color: colors.textMuted,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ],
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: <Widget>[
                        Text(
                          '—',
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            height: 1.1,
                            color: colors.textFaint,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Text(
                          '接口未提供',
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                            letterSpacing: -0.1,
                            color: colors.textFaint,
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 胎压细引线：从气泡内侧边缘水平指向车模侧面的车轮定位点。
class _TireLeaderPainter extends CustomPainter {
  _TireLeaderPainter({
    required this.axles,
    required this.leftStart,
    required this.rightStart,
    required this.leftEnd,
    required this.rightEnd,
    required this.lineColor,
    required this.accentColor,
    required this.missingColor,
    required this.hasValue,
  });

  final List<double> axles;
  final double leftStart;
  final double rightStart;
  final double leftEnd;
  final double rightEnd;
  final Color lineColor;
  final Color accentColor;
  final Color missingColor;
  final List<bool> hasValue;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < 4; i++) {
      final y = axles[i];
      final isLeft = i.isEven;
      final start = isLeft ? leftStart : rightStart;
      final end = isLeft ? leftEnd : rightEnd;
      final dotColor = hasValue[i] ? accentColor : missingColor;
      final linePaint = Paint()
        ..color = lineColor
        ..strokeWidth = 1.1
        ..strokeCap = StrokeCap.round;
      if ((end - start).abs() > 2) {
        canvas.drawLine(Offset(start, y), Offset(end, y), linePaint);
      }
      canvas.drawCircle(
        Offset(end, y),
        4.4,
        Paint()..color = dotColor.withValues(alpha: 0.16),
      );
      canvas.drawCircle(Offset(end, y), 2.6, Paint()..color = dotColor);
    }
  }

  @override
  bool shouldRepaint(covariant _TireLeaderPainter oldDelegate) =>
      !listEquals(oldDelegate.axles, axles) ||
      oldDelegate.leftStart != leftStart ||
      oldDelegate.rightStart != rightStart ||
      oldDelegate.leftEnd != leftEnd ||
      oldDelegate.rightEnd != rightEnd ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.missingColor != missingColor ||
      !listEquals(oldDelegate.hasValue, hasValue);
}

/// 布尔车况状态磁贴：图标 + 标签 + 状态点/状态文字。
/// null 时统一显示「接口未提供」，不猜测；窄卡片用上下布局，宽卡片自动改为单行。
class BooleanStateTile extends StatelessWidget {
  const BooleanStateTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.trueLabel,
    required this.falseLabel,
    this.nullLabel = '接口未提供',
    this.trueTone = ChipTone.success,
    this.falseTone = ChipTone.warning,
    this.nullTone = ChipTone.neutral,
    this.trueIcon,
    this.falseIcon,
    this.nullIcon,
  });

  final IconData icon;
  final String label;
  final bool? value;
  final String trueLabel;
  final String falseLabel;
  final String nullLabel;
  final ChipTone trueTone;
  final ChipTone falseTone;
  final ChipTone nullTone;
  final IconData? trueIcon;
  final IconData? falseIcon;
  final IconData? nullIcon;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = colors.brightness == Brightness.dark;
    final bool? v = value;
    final tone = v == true
        ? trueTone
        : v == false
            ? falseTone
            : nullTone;
    final text = v == true
        ? trueLabel
        : v == false
            ? falseLabel
            : nullLabel;
    final shownIcon = v == true
        ? (trueIcon ?? icon)
        : v == false
            ? (falseIcon ?? icon)
            : (nullIcon ?? icon);
    final toneColor = chipToneColor(tone, colors);
    final valueColor = v == null ? colors.textMuted : toneColor;
    final tileBg = dark ? colors.cardHi.withValues(alpha: 0.55) : colors.cardHi;
    final tileBorder = colors.cardBorder.withValues(alpha: dark ? 0.5 : 0.55);
    final iconBg = toneColor.withValues(alpha: v == null ? 0.08 : 0.13);
    final iconColor = v == null ? colors.textFaint : toneColor;

    Widget iconTile(double size) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(shownIcon, size: size * 0.56, color: iconColor),
        );

    Widget valueRow(double dotSize) => Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: dotSize,
              height: dotSize,
              decoration: BoxDecoration(
                color: v == null ? colors.textFaint : toneColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                  color: valueColor,
                ),
              ),
            ),
          ],
        );

    final labelStyle = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      height: 1.2,
      color: colors.textMuted,
    );

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final wide = constraints.maxWidth >= 220;
        return Container(
          padding: wide
              ? const EdgeInsets.symmetric(horizontal: 13, vertical: 11)
              : const EdgeInsets.fromLTRB(12, 10, 12, 11),
          decoration: BoxDecoration(
            color: tileBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tileBorder),
          ),
          child: wide
              ? Row(
                  children: <Widget>[
                    iconTile(30),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: labelStyle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(child: valueRow(6.5)),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        iconTile(28),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: labelStyle,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    valueRow(6),
                  ],
                ),
        );
      },
    );
  }
}

/// 温度小卡：图标 + 标签 + 大数字 + 单位；缺数据时显示「接口未提供」。
class TemperatureTile extends StatelessWidget {
  const TemperatureTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.accentColor,
  });

  final String label;
  final double? value;
  final IconData icon;

  /// 图标强调色（默认主题蓝）；车内 / 车外可用不同语义色区分。
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = colors.brightness == Brightness.dark;
    final accent = accentColor ?? colors.accent;
    final missing = value == null;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 13),
      decoration: BoxDecoration(
        color: dark ? colors.cardHi.withValues(alpha: 0.55) : colors.cardHi,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: colors.cardBorder.withValues(alpha: dark ? 0.5 : 0.55),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 16, color: accent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                    color: colors.textMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  missing ? '—' : formatNumber(value, decimals: 1),
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                    height: 1.05,
                    letterSpacing: -0.8,
                    color: missing ? colors.textFaint : colors.ink,
                    fontFeatures: kTabularFigures,
                  ),
                ),
                if (!missing)
                  Padding(
                    padding: const EdgeInsets.only(left: 3, bottom: 2),
                    child: Text(
                      '°C',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textMuted,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (missing)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '接口未提供',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  height: 1.3,
                  color: colors.textFaint,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
