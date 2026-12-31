import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../models/energy_models.dart';

/// 一条趋势数据点：标签 + 可空数值（缺失时折线断开、柱状留空）。
typedef TrendPoint = ({String label, double? value});

/// 趋势指标：能耗（kWh）或电耗（kWh/100km）。
enum TrendMetric { energy, consumption }

/// 每日电耗（kWh/100km）：优先接口字段；缺失时由「当日能耗 ÷ 当日里程 × 100」计算。
///
/// 该函数只做简单换算，调用方若使用推算结果应显式标注「按日汇总 / 推算」。
double? dailyConsumptionKwhPer100Km(EnergyDay day) {
  final direct = day.avgConsumptionKwhPer100Km;
  if (direct != null) return direct;
  final energy = day.energyKwh;
  final distance = day.distanceKm;
  if (energy == null || distance == null || distance <= 0) return null;
  return energy / distance * 100;
}

// ---------------------------------------------------------------------------
// 通用绘制工具（所有图表共用，全部纯 Canvas，不读取 BuildContext）
// ---------------------------------------------------------------------------

TextPainter _layoutLabel(String text, TextStyle style) => TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();

TextStyle _tabularTextStyle({
  required Color color,
  required double fontSize,
  FontWeight weight = FontWeight.w600,
}) =>
    TextStyle(
      color: color,
      fontSize: fontSize,
      fontWeight: weight,
      height: 1.1,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );

String _formatValue(double value, {String unit = ''}) {
  final decimals = value.abs() > 0 && value.abs() < 0.1 ? 2 : 1;
  final text = formatNumber(value, decimals: decimals);
  return unit.isEmpty ? text : '$text $unit';
}

/// 计算「好看」的 Y 轴刻度。maxValue <= 0 时回退到 0..4。
({double yMax, double step, int ticks}) _niceScale(double maxValue) {
  const divisions = 4;
  if (!maxValue.isFinite || maxValue <= 0) {
    return (yMax: divisions.toDouble(), step: 1, ticks: divisions);
  }
  final rawStep = maxValue / divisions;
  final exponent = (math.log(rawStep) / math.ln10).floor();
  final magnitude = math.pow(10, exponent).toDouble();
  final normalized = rawStep / magnitude;
  double niceNorm;
  if (normalized <= 1) {
    niceNorm = 1;
  } else if (normalized <= 2) {
    niceNorm = 2;
  } else if (normalized <= 5) {
    niceNorm = 5;
  } else {
    niceNorm = 10;
  }
  final step = niceNorm * magnitude;
  final ticks = math.max(1, (maxValue / step - 1e-9).ceil());
  return (yMax: step * ticks, step: step, ticks: ticks);
}

int _tickDecimals(double step) => step >= 1 ? 0 : (step >= 0.1 ? 1 : 2);

/// 稀疏 X 轴标签：按点数与可用宽度挑出不会互相挤压的下标。
List<int> _xLabelIndices(int count, double plotWidth) {
  if (count <= 0) return const <int>[];
  if (count == 1) return const <int>[0];
  final maxLabels = math.max(2, (plotWidth / 38).floor());
  final desired = count > 20 ? 5 : (count > 12 ? 3 : (count > 7 ? 2 : 1));
  final minStep = (count / maxLabels).ceil();
  final step = math.max(desired, minStep);
  final indices = <int>[];
  for (var i = 0; i < count; i += step) {
    indices.add(i);
  }
  final last = count - 1;
  if (indices.last != last) {
    final gap = last - indices.last;
    // 只有与上一个标签间距足够时才补上最后一天，避免两个标签叠在一起。
    if (gap >= step) indices.add(last);
  }
  return indices;
}

/// 图表内置空态（用于无数据 / 全为 null 的情况）。
class _ChartEmpty extends StatelessWidget {
  const _ChartEmpty({
    required this.colors,
    required this.title,
    required this.message,
    this.icon = Icons.show_chart_rounded,
  });

  final AppColors colors;
  final String title;
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: colors.accent.withValues(
                  alpha: colors.brightness == Brightness.dark ? 0.20 : 0.09,
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, size: 22, color: colors.accent),
            ),
            const SizedBox(height: 10),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textMuted,
                fontSize: 11.5,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 能耗趋势图：折线 / 柱状（纯 CustomPainter）
// ---------------------------------------------------------------------------

/// 能耗趋势图。
///
/// 输入二选一：[days]（按 [metric] 取字段）或 [points]（任意标签 + 数值，缺失传 null）。
/// 默认选中最大值点并展示数值；点击柱/点可切换选中项。空列表、单点、全零、
/// 部分缺失都不会抛异常。
class EnergyTrendChart extends StatefulWidget {
  const EnergyTrendChart({
    super.key,
    this.days = const <EnergyDay>[],
    this.points,
    this.metric = TrendMetric.energy,
    this.deriveConsumption = false,
    this.bars = false,
    this.unit,
    this.seriesLabel,
    this.height = 240,
    this.emptyTitle = '暂无趋势数据',
    this.emptyMessage = '所选月份没有可绘制的每日数据',
  });

  final List<EnergyDay> days;

  /// 自定义数据点（如「最近 7 天」「近 14 天」）。传入时优先于 [days]。
  final List<TrendPoint>? points;
  final TrendMetric metric;

  /// 当 [days] 中缺少每日电耗时，是否允许用「能耗 ÷ 里程 × 100」补算。
  final bool deriveConsumption;

  /// true 为柱状图，false 为折线图。
  final bool bars;

  /// Y 轴单位，默认根据 [metric] 取 kWh / kWh/100km。
  final String? unit;
  final String? seriesLabel;
  final double height;
  final String emptyTitle;
  final String emptyMessage;

  String get effectiveUnit =>
      unit ?? (metric == TrendMetric.consumption ? 'kWh/100km' : 'kWh');

  String get effectiveSeriesLabel =>
      seriesLabel ?? (metric == TrendMetric.consumption ? '电耗' : '能耗');

  @override
  State<EnergyTrendChart> createState() => _EnergyTrendChartState();
}

class _EnergyTrendChartState extends State<EnergyTrendChart> {
  int? _selected;

  List<TrendPoint> _resolvePoints(EnergyTrendChart w) {
    final custom = w.points;
    if (custom != null) return custom;
    return w.days.map((EnergyDay d) {
      final String label = '${two(d.date.month)}/${two(d.date.day)}';
      double? value;
      if (w.metric == TrendMetric.energy) {
        value = d.energyKwh;
      } else {
        value = w.deriveConsumption
            ? dailyConsumptionKwhPer100Km(d)
            : d.avgConsumptionKwhPer100Km;
      }
      return (label: label, value: value);
    }).toList(growable: false);
  }

  String _signature(List<TrendPoint> points) =>
      points.map((TrendPoint p) => '${p.label}=${p.value}').join('|');

  @override
  void didUpdateWidget(covariant EnergyTrendChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldPoints = _resolvePoints(oldWidget);
    final newPoints = _resolvePoints(widget);
    if (_signature(oldPoints) != _signature(newPoints)) {
      _selected = null;
    }
  }

  void _handleTap(double dx, double width, List<TrendPoint> points) {
    if (points.isEmpty) return;
    const double left = _TrendPainter.leftGutter;
    const double right = _TrendPainter.rightGutter;
    final double plotWidth = math.max(1.0, width - left - right);
    final double slot = plotWidth / points.length;
    final int index = math.min(
      points.length - 1,
      math.max(0, ((dx - left) / slot).floor()),
    );
    if (points[index].value == null) return;
    setState(() => _selected = index);
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final String unit = widget.effectiveUnit;
    final String seriesLabel = widget.effectiveSeriesLabel;
    final List<TrendPoint> points = _resolvePoints(widget);

    var anyValue = false;
    int? maxIndex;
    double maxValue = 0;
    for (var i = 0; i < points.length; i++) {
      final double? raw = points[i].value;
      if (raw == null || !raw.isFinite) continue;
      anyValue = true;
      if (maxIndex == null || raw > maxValue) {
        maxValue = raw;
        maxIndex = i;
      }
    }

    if (!anyValue) {
      final String msg =
          points.isEmpty ? widget.emptyMessage : '$seriesLabel接口未提供可绘制的数值';
      return Semantics(
        container: true,
        label: '$seriesLabel趋势图：暂无数据',
        child: SizedBox(
          height: widget.height,
          width: double.infinity,
          child: _ChartEmpty(
            colors: colors,
            title: widget.emptyTitle,
            message: msg,
          ),
        ),
      );
    }

    final int? selected = (_selected != null &&
            _selected! >= 0 &&
            _selected! < points.length &&
            points[_selected!].value != null)
        ? _selected
        : maxIndex;

    final int? minIndex = _minIndex(points);
    final String summary =
        '$seriesLabel趋势图，共 ${points.length} 个数据点：最高 ${_formatValue(maxValue, unit: unit)}（${points[maxIndex!].label}）'
        '${minIndex != null ? '，最低 ${_formatValue(points[minIndex].value!, unit: unit)}（${points[minIndex].label}）' : ''}'
        '${selected != null ? '，当前选中 ${points[selected].label} ${_formatValue(points[selected].value!, unit: unit)}' : ''}。';

    return Semantics(
      container: true,
      label: summary,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double width =
              constraints.maxWidth.isFinite ? constraints.maxWidth : 320.0;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (TapDownDetails details) =>
                _handleTap(details.localPosition.dx, width, points),
            child: SizedBox(
              height: widget.height,
              width: double.infinity,
              child: CustomPaint(
                painter: _TrendPainter(
                  points: points,
                  bars: widget.bars,
                  selectedIndex: selected,
                  unit: unit,
                  colors: colors,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  int? _minIndex(List<TrendPoint> points) {
    int? index;
    double minValue = 0;
    for (var i = 0; i < points.length; i++) {
      final double? raw = points[i].value;
      if (raw == null || !raw.isFinite) continue;
      if (index == null || raw < minValue) {
        minValue = raw;
        index = i;
      }
    }
    return index;
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter({
    required this.points,
    required this.bars,
    required this.selectedIndex,
    required this.unit,
    required this.colors,
  });

  static const double leftGutter = 44;
  static const double rightGutter = 10;
  static const double topPadding = 34;
  static const double bottomPadding = 26;

  final List<TrendPoint> points;
  final bool bars;
  final int? selectedIndex;
  final String unit;
  final AppColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || size.width <= 0 || size.height <= 0) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);

    final double plotLeft = leftGutter;
    final double plotRight = size.width - rightGutter;
    final double plotTop = topPadding;
    final double plotBottom = size.height - bottomPadding;
    final double plotW = plotRight - plotLeft;
    final double plotH = plotBottom - plotTop;
    if (plotW <= 4 || plotH <= 4) {
      canvas.restore();
      return;
    }

    double maxValue = 0;
    var anyValue = false;
    for (final TrendPoint p in points) {
      final double? v = p.value;
      if (v == null || !v.isFinite) continue;
      anyValue = true;
      if (v > maxValue) maxValue = v;
    }
    if (!anyValue) {
      canvas.restore();
      return;
    }

    final ({double yMax, double step, int ticks}) scale = _niceScale(maxValue);
    final double yMax = scale.yMax;
    final double step = scale.step;
    final int ticks = scale.ticks;

    double yFor(double value) {
      final double clamped = value.clamp(0.0, yMax).toDouble();
      return plotBottom - (clamped / yMax) * plotH;
    }

    // 1) 柔和水平网格线 + Y 轴刻度标签（墨色/灰蓝，不用高对比硬线）
    final Paint gridPaint = Paint()
      ..color = colors.grid.withValues(
        alpha: colors.brightness == Brightness.dark ? 0.55 : 0.72,
      )
      ..strokeWidth = 1;
    final Paint baselinePaint = Paint()
      ..color = colors.cardBorder.withValues(alpha: 0.95)
      ..strokeWidth = 1.2;
    final TextStyle tickStyle = _tabularTextStyle(
      color: colors.textMuted,
      fontSize: 10,
      weight: FontWeight.w500,
    );
    final int tickDecimals = _tickDecimals(step);
    for (var i = 0; i <= ticks; i++) {
      final double value = step * i;
      final double y = plotBottom - (value / yMax) * plotH;
      if (y < plotTop - 0.5) continue;
      canvas.drawLine(
        Offset(plotLeft, y),
        Offset(plotRight, y),
        i == 0 ? baselinePaint : gridPaint,
      );
      final TextPainter tp = _layoutLabel(
        formatNumber(value, decimals: tickDecimals),
        tickStyle,
      );
      tp.paint(
        canvas,
        Offset(plotLeft - 8 - tp.width, y - tp.height / 2),
      );
    }

    final int n = points.length;
    final double slot = plotW / n;

    // 2) 柱状或折线
    if (bars) {
      final double barW = math.min(22.0, math.max(4.0, slot * 0.54));
      for (var i = 0; i < n; i++) {
        final double? raw = points[i].value;
        if (raw == null || !raw.isFinite) continue;
        final double value = raw < 0 ? 0.0 : raw;
        final double centerX = plotLeft + slot * (i + 0.5);
        final double top = yFor(value);
        final double barH = math.max(2.0, plotBottom - top);
        final Rect rect = Rect.fromLTWH(
          centerX - barW / 2,
          plotBottom - barH,
          barW,
          barH,
        );
        final bool isSelected = i == selectedIndex;
        final bool isZero = value == 0;
        // LeapMore 柱图：未选中为浅蓝灰，选中为蓝色强调（深色主题自动用亮蓝）。
        final Color topColor = isSelected
            ? colors.accent
            : (isZero
                ? colors.textFaint.withValues(alpha: 0.5)
                : colors.chartColors[4].withValues(alpha: 0.78));
        final Color bottomColor = isSelected
            ? colors.accent.withValues(alpha: 0.72)
            : (isZero
                ? colors.textFaint.withValues(alpha: 0.28)
                : colors.chartColors[4].withValues(alpha: 0.32));
        final double topRadius =
            math.min(6.0, math.min(barW / 2, math.min(barH, 6.0)));
        final double bottomRadius =
            math.min(3.0, math.min(barW / 2, math.min(barH, 3.0)));
        final RRect rrect = RRect.fromRectAndCorners(
          rect,
          topLeft: Radius.circular(topRadius),
          topRight: Radius.circular(topRadius),
          bottomLeft: Radius.circular(bottomRadius),
          bottomRight: Radius.circular(bottomRadius),
        );
        final Paint fill = Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[topColor, bottomColor],
          ).createShader(rect);
        canvas.drawRRect(rrect, fill);
      }
    } else {
      final List<Offset?> linePoints = List<Offset?>.filled(n, null);
      for (var i = 0; i < n; i++) {
        final double? raw = points[i].value;
        if (raw == null || !raw.isFinite) continue;
        final double value = raw < 0 ? 0.0 : raw;
        linePoints[i] = Offset(plotLeft + slot * (i + 0.5), yFor(value));
      }

      final Rect fillRect =
          Rect.fromLTRB(plotLeft, plotTop, plotRight, plotBottom);
      final Paint fillPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            colors.accent.withValues(alpha: 0.22),
            colors.accent.withValues(alpha: 0.015),
          ],
        ).createShader(fillRect);
      final Paint linePaint = Paint()
        ..color = colors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      var i = 0;
      while (i < n) {
        if (linePoints[i] == null) {
          i++;
          continue;
        }
        final List<Offset> segment = <Offset>[];
        while (i < n && linePoints[i] != null) {
          segment.add(linePoints[i]!);
          i++;
        }
        if (segment.length >= 2) {
          final Path area = Path()..moveTo(segment.first.dx, plotBottom);
          for (final Offset p in segment) {
            area.lineTo(p.dx, p.dy);
          }
          area
            ..lineTo(segment.last.dx, plotBottom)
            ..close();
          canvas.drawPath(area, fillPaint);

          final Path line = Path()..moveTo(segment.first.dx, segment.first.dy);
          for (final Offset p in segment.skip(1)) {
            line.lineTo(p.dx, p.dy);
          }
          canvas.drawPath(line, linePaint);
        }
      }

      // 数据点
      final double dotRadius = n > 16 ? 2.6 : 3.3;
      for (var j = 0; j < n; j++) {
        final Offset? p = linePoints[j];
        if (p == null || j == selectedIndex) continue;
        canvas.drawCircle(p, dotRadius, Paint()..color = colors.card);
        canvas.drawCircle(
          p,
          dotRadius,
          Paint()
            ..color = colors.accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8,
        );
      }
    }

    // 3) X 轴日期标签（稀疏）
    final List<int> labelIndices = _xLabelIndices(n, plotW);
    final TextStyle xStyle = _tabularTextStyle(
      color: colors.textMuted,
      fontSize: 10,
      weight: FontWeight.w500,
    );
    for (final int index in labelIndices) {
      if (index < 0 || index >= n) continue;
      final String label = points[index].label;
      final TextPainter tp = _layoutLabel(label, xStyle);
      final double centerX = plotLeft + slot * (index + 0.5);
      double left = centerX - tp.width / 2;
      left = left.clamp(2.0, math.max(2.0, size.width - tp.width - 2.0));
      tp.paint(canvas, Offset(left, plotBottom + 9));
    }

    // 4) 选中点（默认最大值）高亮 + 数值标签
    final int? sel = selectedIndex;
    if (sel != null && sel >= 0 && sel < n) {
      final double? raw = points[sel].value;
      if (raw != null && raw.isFinite) {
        final double value = raw < 0 ? 0.0 : raw;
        final double centerX = plotLeft + slot * (sel + 0.5);
        double anchorY = yFor(value);
        if (bars) {
          anchorY = plotBottom - math.max(2.0, plotBottom - anchorY);
          // 选中柱再画一层高亮渐变
          final double barW = math.min(22.0, math.max(4.0, slot * 0.54));
          final double barH = math.max(2.0, plotBottom - anchorY);
          final Rect rect = Rect.fromLTWH(
            centerX - barW / 2,
            plotBottom - barH,
            barW,
            barH,
          );
          final double radius =
              math.min(6.0, math.min(barW / 2, math.min(barH, 6.0)));
          final RRect rrect = RRect.fromRectAndCorners(
            rect,
            topLeft: Radius.circular(radius),
            topRight: Radius.circular(radius),
          );
          canvas.drawRRect(
            rrect,
            Paint()
              ..shader = LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  colors.accent,
                  colors.accent.withValues(alpha: 0.74),
                ],
              ).createShader(rect),
          );
        } else {
          // 光晕 + 实心点
          canvas.drawCircle(
            Offset(centerX, anchorY),
            10,
            Paint()..color = colors.accent.withValues(alpha: 0.18),
          );
          canvas.drawCircle(
            Offset(centerX, anchorY),
            5,
            Paint()..color = colors.card,
          );
          canvas.drawCircle(
            Offset(centerX, anchorY),
            4.4,
            Paint()..color = colors.accentStrong,
          );
        }
        _paintCallout(
          canvas,
          size,
          Offset(centerX, anchorY),
          _formatValue(value, unit: unit),
        );
      }
    }

    canvas.restore();
  }

  void _paintCallout(Canvas canvas, Size size, Offset anchor, String text) {
    final TextPainter tp = _layoutLabel(
      text,
      _tabularTextStyle(
        color: colors.ink,
        fontSize: 11,
        weight: FontWeight.w700,
      ),
    );
    const double padH = 8;
    const double padV = 4;
    final double w = tp.width + padH * 2;
    final double h = tp.height + padV * 2;
    double left = anchor.dx - w / 2;
    left = left.clamp(2.0, math.max(2.0, size.width - w - 2.0));
    double top = anchor.dy - h - 10;
    if (top < 2) top = anchor.dy + 10;
    if (top + h > size.height - 2) top = size.height - h - 2;
    final RRect rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, w, h),
      const Radius.circular(9),
    );
    canvas.drawRRect(rrect, Paint()..color = colors.card);
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = colors.cardBorder
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    tp.paint(canvas, Offset(left + padH, top + padV));
  }

  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) =>
      oldDelegate.bars != bars ||
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.unit != unit ||
      oldDelegate.colors != colors ||
      !listEquals<TrendPoint>(oldDelegate.points, points);
}

// ---------------------------------------------------------------------------
// 分项能耗环形图
// ---------------------------------------------------------------------------

class _DonutSlice {
  const _DonutSlice({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final double value;
  final Color color;

  @override
  bool operator ==(Object other) =>
      other is _DonutSlice &&
      other.label == label &&
      other.value == value &&
      other.color == color;

  @override
  int get hashCode => Object.hash(label, value, color);
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({
    required this.slices,
    required this.total,
    required this.trackColor,
  });

  final List<_DonutSlice> slices;
  final double total;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final double side = math.min(size.width, size.height);
    if (side <= 0) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);

    final Offset center = size.center(Offset.zero);
    final double stroke = side * 0.135;
    final double radius = (side - stroke) / 2 - 1;
    if (radius <= 0) {
      canvas.restore();
      return;
    }
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    if (total <= 0 || slices.isEmpty) {
      canvas.restore();
      return;
    }

    final List<_DonutSlice> visible = slices
        .where((_DonutSlice s) => s.value > 0 && s.value.isFinite)
        .toList(growable: false);
    if (visible.isEmpty) {
      canvas.restore();
      return;
    }
    final bool rounded = visible.length > 1;
    final double gap = rounded ? 0.045 : 0.0;
    final double usable =
        math.pi * 2 - (rounded ? gap * visible.length : 0);
    double start = -math.pi / 2 + (rounded ? gap / 2 : 0);
    for (final _DonutSlice s in visible) {
      final double sweep = usable * (s.value / total);
      if (sweep <= 0) continue;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start,
        sweep,
        false,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = rounded ? StrokeCap.round : StrokeCap.butt,
      );
      start += sweep + (rounded ? gap : 0);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) =>
      oldDelegate.total != total ||
      oldDelegate.trackColor != trackColor ||
      !listEquals<_DonutSlice>(oldDelegate.slices, slices);
}

/// 分项能耗环形图：环形 + 中心合计 + 图例（颜色 / 标签 / kWh / 占比）。
///
/// [breakdown] 为空或没有分项时显示内置空态（调用方也可自行先判断 hasData）。
class EnergyDistributionChart extends StatelessWidget {
  const EnergyDistributionChart({
    super.key,
    required this.breakdown,
    this.donutSize = 168,
    this.emptyTitle = '暂无分项能耗数据',
    this.emptyMessage = '接口未返回可拆分的分项字段，本应用不虚构占比。',
  });

  final EnergyBreakdown breakdown;
  final double donutSize;
  final String emptyTitle;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final List<EnergySegment> segments = breakdown.segments
        .where((EnergySegment s) => s.label.trim().isNotEmpty)
        .toList(growable: false);
    if (segments.isEmpty) {
      return Semantics(
        container: true,
        label: '分项能耗环形图：暂无数据',
        child: SizedBox(
          height: math.max(140.0, donutSize * 0.85),
          width: double.infinity,
          child: _ChartEmpty(
            colors: colors,
            title: emptyTitle,
            message: emptyMessage,
            icon: Icons.donut_large_rounded,
          ),
        ),
      );
    }

    final List<Color> palette = colors.chartColors;
    final List<_DonutSlice> slices = <_DonutSlice>[];
    double total = 0;
    for (var i = 0; i < segments.length; i++) {
      final EnergySegment seg = segments[i];
      final double value =
          seg.value.isFinite && seg.value > 0 ? seg.value : 0.0;
      total += value;
      final int rawIndex = seg.colorIndex + i;
      final int paletteIndex =
          ((rawIndex % palette.length) + palette.length) % palette.length;
      slices.add(
        _DonutSlice(
          label: seg.label,
          value: value,
          color: palette[paletteIndex],
        ),
      );
    }

    final String totalText =
        formatNumber(total, decimals: total >= 1000 ? 0 : 1);
    final double totalFontSize = totalText.length > 6 ? 20 : 26;

    final String summary = <String>[
      '分项能耗环形图，合计 ${_formatValue(total, unit: 'kWh')}',
      for (final _DonutSlice s in slices)
        '${s.label} ${_formatValue(s.value, unit: 'kWh')} 占 ${total > 0 ? formatNumber(s.value / total * 100, decimals: 0) : '0'}%',
    ].join('；');

    final Widget donut = SizedBox(
      width: donutSize,
      height: donutSize,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          CustomPaint(
            size: Size.square(donutSize),
            painter: _DonutPainter(
              slices: slices,
              total: total,
              trackColor: colors.chipBackground,
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                totalText,
                style: TextStyle(
                  color: colors.ink,
                  fontSize: totalFontSize,
                  fontWeight: FontWeight.w700,
                  height: 1.05,
                  letterSpacing: -0.6,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'kWh',
                style: TextStyle(
                  color: colors.textMuted,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '分项合计',
                style: TextStyle(color: colors.textFaint, fontSize: 10.5),
              ),
            ],
          ),
        ],
      ),
    );

    final Widget legend = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final _DonutSlice s in slices)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5.5),
            child: Row(
              children: <Widget>[
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: s.color,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _formatValue(s.value, unit: 'kWh'),
                  style: _tabularTextStyle(
                    color: colors.textMuted,
                    fontSize: 12,
                    weight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 44,
                  child: Text(
                    '${total > 0 ? formatNumber(s.value / total * 100, decimals: s.value / total >= 0.1 ? 0 : 1) : '0'}%',
                    textAlign: TextAlign.right,
                    style: _tabularTextStyle(
                      color: colors.ink,
                      fontSize: 12.5,
                      weight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );

    return Semantics(
      container: true,
      label: summary,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final bool wide = constraints.maxWidth >= 460;
          if (wide) {
            return Row(
              children: <Widget>[
                donut,
                const SizedBox(width: 24),
                Expanded(child: legend),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(child: donut),
              const SizedBox(height: 16),
              legend,
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 迷你柱状趋势（驾驶 / 充电子页的「近 N 天」小图）
// ---------------------------------------------------------------------------

class _MiniSparkPainter extends CustomPainter {
  _MiniSparkPainter({
    required this.values,
    required this.colors,
    required this.highlightIndex,
  });

  final List<double?> values;
  final AppColors colors;
  final int? highlightIndex;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.width <= 0 || size.height <= 0) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);

    double maxValue = 0;
    var any = false;
    for (final double? v in values) {
      if (v == null || !v.isFinite || v < 0) continue;
      any = true;
      if (v > maxValue) maxValue = v;
    }
    if (!any) {
      canvas.restore();
      return;
    }

    final int n = values.length;
    final double slot = size.width / n;
    final double barW = math.min(12.0, math.max(3.0, slot * 0.55));
    final double baseline = size.height - 1;
    final double usableH = math.max(1.0, size.height - 2);

    for (var i = 0; i < n; i++) {
      final double? v = values[i];
      final double x = slot * (i + 0.5);
      if (v == null || !v.isFinite || v < 0) {
        // 缺失：淡色短横线，避免被误读为 0。
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x - barW / 2, baseline - 1, barW, 2),
            const Radius.circular(1),
          ),
          Paint()..color = colors.grid,
        );
        continue;
      }
      final double h =
          maxValue <= 0 ? 2.5 : math.max(2.5, usableH * (v / maxValue));
      final Rect rect = Rect.fromLTWH(x - barW / 2, baseline - h, barW, h);
      final bool isHighlight = highlightIndex == i;
      // 非峰值柱用浅蓝灰、峰值柱用蓝色强调（LeapMore 柱图：选中深、其余浅）。
      final Color topColor = isHighlight
          ? colors.accent
          : colors.chartColors[4].withValues(alpha: 0.78);
      final Color bottomColor = isHighlight
          ? colors.accent.withValues(alpha: 0.66)
          : colors.chartColors[4].withValues(alpha: 0.32);
      final double radius = math.min(4.0, math.min(barW / 2, h));
      final RRect rrect = RRect.fromRectAndCorners(
        rect,
        topLeft: Radius.circular(radius),
        topRight: Radius.circular(radius),
      );
      canvas.drawRRect(
        rrect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[topColor, bottomColor],
          ).createShader(rect),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MiniSparkPainter oldDelegate) =>
      oldDelegate.highlightIndex != highlightIndex ||
      oldDelegate.colors != colors ||
      !listEquals<double?>(oldDelegate.values, values);
}

/// 迷你柱状趋势图：无坐标轴，用于展示近 N 天数据；缺失用淡色短横线表示。
class MiniSparkBars extends StatelessWidget {
  const MiniSparkBars({
    super.key,
    required this.values,
    this.height = 56,
    this.highlightPeak = true,
    this.emptyMessage = '暂无每日数据',
    this.semanticLabel = '每日趋势',
    this.unit = '',
  });

  final List<double?> values;
  final double height;

  /// true 时高亮最大值柱（全零时高亮最后一根）；false 时不高亮。
  final bool highlightPeak;
  final String emptyMessage;
  final String semanticLabel;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final List<double> valid = values
        .whereType<double>()
        .where((double v) => v.isFinite)
        .toList(growable: false);
    if (valid.isEmpty) {
      return Semantics(
        container: true,
        label: '$semanticLabel：暂无数据',
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: Center(
            child: Text(
              emptyMessage,
              style: TextStyle(color: colors.textFaint, fontSize: 12),
            ),
          ),
        ),
      );
    }

    int? highlight;
    final double maxValue = valid.reduce((double a, double b) => a > b ? a : b);
    if (highlightPeak) {
      if (maxValue > 0) {
        for (var i = 0; i < values.length; i++) {
          final double? v = values[i];
          if (v != null && v.isFinite && v == maxValue) {
            highlight = i;
            break;
          }
        }
      } else {
        for (var i = values.length - 1; i >= 0; i--) {
          final double? v = values[i];
          if (v != null && v.isFinite) {
            highlight = i;
            break;
          }
        }
      }
    }
    final double minValue = valid.reduce((double a, double b) => a < b ? a : b);
    final String summary =
        '$semanticLabel：共 ${valid.length} 个有效数据点，最高 ${formatNumber(maxValue, decimals: 1)} $unit，最低 ${formatNumber(minValue, decimals: 1)} $unit。';

    return Semantics(
      container: true,
      label: summary,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _MiniSparkPainter(
            values: values,
            colors: colors,
            highlightIndex: highlight,
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 比例条（AI 辅助占比 / 快慢充构成等）
// ---------------------------------------------------------------------------

/// 水平比例条。[fraction] 取值 0..1；为 null 时只显示空轨道并标记「暂无」。
class MetricBar extends StatelessWidget {
  const MetricBar({
    super.key,
    required this.fraction,
    this.color,
    this.height = 8,
    this.trackColor,
    this.semanticLabel,
  });

  final double? fraction;
  final Color? color;
  final double height;
  final Color? trackColor;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final double? raw = fraction;
    final double? clamped =
        raw == null || !raw.isFinite ? null : raw.clamp(0.0, 1.0).toDouble();
    final String pct =
        clamped == null ? '暂无' : '${formatNumber(clamped * 100, decimals: 0)}%';
    return Semantics(
      label: '${semanticLabel ?? '占比'}：$pct',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              ColoredBox(
                color: trackColor ?? colors.chipBackground,
              ),
              if (clamped != null && clamped > 0)
                Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: clamped,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: color ?? colors.accent,
                        borderRadius: BorderRadius.circular(height),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
