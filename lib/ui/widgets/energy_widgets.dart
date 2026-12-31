import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'charts.dart';

/// 统计 / 记录页复用的展示组件集合（LeapMore 浅色语言：白卡 + 轻阴影 +
/// 墨色大数字 + 单一蓝色强调；深色为完整第二套）。
///
/// 全部以 `Energy` 前缀命名，避免与 ui-shell 的 `common.dart` 冲突。
/// 颜色一律在 build 时从 [AppColors] 取，不把 BuildContext 传进 painter。

enum EnergyMetricTone { neutral, teal, orange }

enum EnergyBannerTone { info, warning, danger, success }

/// 卡片轻双层阴影：浅色为极轻冷调投影，深色为弱黑投影（不靠硬描边）。
List<BoxShadow> energyCardShadows(AppColors colors) {
  if (colors.brightness == Brightness.dark) {
    return <BoxShadow>[
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.28),
        blurRadius: 18,
        spreadRadius: -4,
        offset: const Offset(0, 8),
      ),
    ];
  }
  return const <BoxShadow>[
    BoxShadow(
      color: Color(0x12253D57),
      blurRadius: 3,
      offset: Offset(0, 1),
    ),
    BoxShadow(
      color: Color(0x26253D57),
      blurRadius: 18,
      spreadRadius: -3,
      offset: Offset(0, 7),
    ),
  ];
}

/// 白卡：无描边（深色保留极弱描边）+ 轻双层阴影 + 圆角 18。
class EnergyCard extends StatelessWidget {
  const EnergyCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 18,
    this.borderColor,
    this.gradient,
    this.onTap,
    this.margin,
    this.shadow = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? borderColor;
  final Gradient? gradient;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? margin;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final bool dark = colors.brightness == Brightness.dark;
    final BoxDecoration decoration = BoxDecoration(
      color: gradient == null ? colors.card : null,
      gradient: gradient,
      borderRadius: BorderRadius.circular(radius),
      border: (borderColor != null || dark)
          ? Border.all(
              color: borderColor ?? colors.cardBorder.withValues(alpha: 0.75),
            )
          : null,
      boxShadow: shadow ? energyCardShadows(colors) : null,
    );
    Widget content = Padding(padding: padding, child: child);
    if (onTap != null) {
      content = Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          borderRadius: BorderRadius.circular(radius),
          child: content,
        ),
      );
    }
    return Container(
      margin: margin,
      decoration: decoration,
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }
}

/// 区块标题：15.5/700 墨色标题 + 右侧灰色说明（LeapMore 去掉彩色竖条）。
class EnergySectionTitle extends StatelessWidget {
  const EnergySectionTitle({
    super.key,
    required this.title,
    this.note,
    this.trailing,
  });

  final String title;
  final String? note;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final bool hasSide = trailing != null || (note != null && note!.isNotEmpty);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double totalWidth =
            constraints.maxWidth.isFinite ? constraints.maxWidth : 320.0;
        // 标题最多占约 60%，其余留给右侧说明；标题短时说明自动获得更多宽度。
        final double maxTitleWidth =
            (hasSide ? totalWidth * 0.60 : totalWidth).clamp(0.0, double.infinity);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxTitleWidth),
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  height: 1.25,
                ),
              ),
            ),
            if (trailing != null) ...<Widget>[
              const SizedBox(width: 8),
              const Spacer(),
              trailing!,
            ] else if (note != null && note!.isNotEmpty) ...<Widget>[
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  note!,
                  textAlign: TextAlign.right,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textMuted,
                    fontSize: 11.5,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// 胶囊标签：浅色底 + 同色文字（示例徽标、按日汇总、来源、已脱敏等）。
class EnergyPill extends StatelessWidget {
  const EnergyPill({
    super.key,
    required this.label,
    this.color,
    this.icon,
    this.dense = false,
    this.filled = false,
  });

  final String label;
  final Color? color;
  final IconData? icon;
  final bool dense;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final Color c = color ?? colors.accent;
    final Color onColor = ThemeData.estimateBrightnessForColor(c) == Brightness.dark
        ? Colors.white
        : const Color(0xFF0B2C4F);
    final TextStyle textStyle = TextStyle(
      color: filled ? onColor : c,
      fontSize: dense ? 10 : 11,
      fontWeight: FontWeight.w600,
      height: 1.2,
      letterSpacing: 0.05,
    );

    Widget buildRow({required bool flexible}) {
      final Widget text = Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: textStyle,
      );
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: dense ? 11 : 12, color: filled ? onColor : c),
            SizedBox(width: dense ? 3 : 4),
          ],
          // 只有父级给了有界宽度才使用 Flexible，避免放在 Row 的非弹性子项里
          // 触发 “non-zero flex but incoming width constraints are unbounded”。
          if (flexible) Flexible(child: text) else text,
        ],
      );
    }

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: dense ? 7 : 9,
            vertical: dense ? 3 : 4.5,
          ),
          decoration: BoxDecoration(
            color: filled ? c : c.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(999),
          ),
          child: buildRow(flexible: constraints.hasBoundedWidth),
        );
      },
    );
  }
}

/// 指标小卡：小图标底 + 灰色标签 + 墨色大数字（tabular）+ 灰单位 + 说明；
/// 缺失时显示「—」与「接口未提供」轻提示，绝不显示假 0。
class EnergyMetricTile extends StatelessWidget {
  const EnergyMetricTile({
    super.key,
    required this.label,
    this.value,
    this.unit,
    this.caption,
    this.icon,
    this.tone = EnergyMetricTone.neutral,
    this.missingText = '接口未提供',
    this.badge,
    this.dense = false,
    this.embedded = false,
  });

  final String label;

  /// 已格式化好的数值；null 或「—」表示缺失。
  final String? value;
  final String? unit;
  final String? caption;
  final IconData? icon;
  final EnergyMetricTone tone;
  final String missingText;
  final String? badge;
  final bool dense;

  /// true 时作为卡片内部的小格（浅灰底、圆角 14，不叠加白卡阴影）。
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final bool missing = value == null || value == '—' || value!.trim().isEmpty;
    final Color tint = switch (tone) {
      EnergyMetricTone.orange => colors.chartColors[2],
      EnergyMetricTone.teal => colors.success,
      EnergyMetricTone.neutral => colors.accent,
    };
    final Color valueColor = missing ? colors.textFaint : colors.textPrimary;
    final String? subCaption = missing ? missingText : caption;

    final Widget? iconBadge = icon == null
        ? null
        : Container(
            width: dense ? 24 : 28,
            height: dense ? 24 : 28,
            decoration: BoxDecoration(
              color: tint.withValues(
                alpha: colors.brightness == Brightness.dark ? 0.22 : 0.12,
              ),
              borderRadius: BorderRadius.circular(dense ? 8 : 9),
            ),
            child: Icon(icon, size: dense ? 13 : 15, color: tint),
          );

    final Widget? badgeWidget = badge == null
        ? null
        : EnergyPill(label: badge!, color: colors.accent, dense: true);

    final Widget valueRow = SizedBox(
      width: double.infinity,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text.rich(
          TextSpan(
            children: <InlineSpan>[
              TextSpan(
                text: missing ? '—' : value!,
                style: TextStyle(
                  color: valueColor,
                  fontSize: dense ? 22 : 28,
                  fontWeight: FontWeight.w600,
                  height: 1.05,
                  letterSpacing: -0.8,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
              if (!missing && unit != null && unit!.isNotEmpty)
                TextSpan(
                  text: ' $unit',
                  style: TextStyle(
                    color: colors.textMuted,
                    fontSize: dense ? 10.5 : 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
            ],
          ),
          maxLines: 1,
        ),
      ),
    );

    final Widget? captionWidget =
        (subCaption == null || subCaption.isEmpty)
            ? null
            : Padding(
                padding: EdgeInsets.only(top: dense ? 5 : 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (missing) ...<Widget>[
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Icon(
                          Icons.info_outline_rounded,
                          size: 11,
                          color: colors.textFaint,
                        ),
                      ),
                      const SizedBox(width: 3),
                    ],
                    Expanded(
                      child: Text(
                        subCaption,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textFaint,
                          fontSize: 10.5,
                          height: 1.4,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              );

    final TextStyle labelStyle = TextStyle(
      color: colors.textMuted,
      fontSize: dense ? 11.5 : 12.5,
      fontWeight: FontWeight.w500,
      height: 1.3,
    );

    Widget inner;
    if (dense) {
      inner = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (iconBadge != null || badgeWidget != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: <Widget>[
                  if (iconBadge != null) iconBadge,
                  if (badgeWidget != null) ...<Widget>[
                    if (iconBadge != null) const SizedBox(width: 4),
                    const Spacer(),
                    badgeWidget,
                  ] else
                    const Spacer(),
                ],
              ),
            ),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: labelStyle,
          ),
          const SizedBox(height: 4),
          valueRow,
          if (captionWidget != null) captionWidget,
        ],
      );
    } else {
      inner = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              if (iconBadge != null) ...<Widget>[
                iconBadge,
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: labelStyle,
                ),
              ),
              if (badgeWidget != null) ...<Widget>[
                const SizedBox(width: 4),
                badgeWidget,
              ],
            ],
          ),
          const SizedBox(height: 10),
          valueRow,
          if (captionWidget != null) captionWidget,
        ],
      );
    }

    if (embedded) {
      return Container(
        constraints: BoxConstraints(minHeight: dense ? 84 : 96),
        padding: EdgeInsets.all(dense ? 11 : 13),
        decoration: BoxDecoration(
          color: colors.cardHi,
          borderRadius: BorderRadius.circular(14),
        ),
        child: inner,
      );
    }

    final bool dark = colors.brightness == Brightness.dark;
    return Container(
      constraints: BoxConstraints(minHeight: dense ? 100 : 104),
      padding: EdgeInsets.all(dense ? 12 : 14),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(18),
        border: dark
            ? Border.all(color: colors.cardBorder.withValues(alpha: 0.75))
            : null,
        boxShadow: energyCardShadows(colors),
      ),
      child: inner,
    );
  }
}

/// 等宽指标网格（用 Wrap 实现，内容自适应高度，避免固定纵横比溢出）。
class EnergyMetricGrid extends StatelessWidget {
  const EnergyMetricGrid({
    super.key,
    required this.children,
    this.columns = 2,
    this.spacing = 10,
    this.runSpacing = 10,
  });

  final List<Widget> children;
  final int columns;
  final double spacing;
  final double runSpacing;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width =
            constraints.maxWidth.isFinite ? constraints.maxWidth : 320;
        final double itemWidth = (width - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: runSpacing,
          children: <Widget>[
            for (final Widget child in children)
              SizedBox(width: itemWidth, child: child),
          ],
        );
      },
    );
  }
}

/// 比例行：标签 + 墨色数值 + 蓝色比例条 + 说明（AI 辅助占比 / 快充占比等）。
class EnergyRatioRow extends StatelessWidget {
  const EnergyRatioRow({
    super.key,
    required this.label,
    this.value,
    this.fraction,
    this.color,
    this.caption,
  });

  final String label;
  final String? value;
  final double? fraction;
  final Color? color;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: colors.textMuted,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Text(
              value ?? '—',
              style: TextStyle(
                color: value == null ? colors.textFaint : colors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        MetricBar(
          fraction: fraction,
          color: color,
          height: 16,
          trackColor: colors.chipBackground,
          semanticLabel: label,
        ),
        if (caption != null) ...<Widget>[
          const SizedBox(height: 7),
          Text(
            caption!,
            style: TextStyle(
              color: colors.textFaint,
              fontSize: 10.5,
              height: 1.45,
            ),
          ),
        ],
      ],
    );
  }
}

/// 提示条：部分接口失败、数据口径、按日汇总估算等（浅色语义底，无硬边框）。
class EnergyInfoBanner extends StatelessWidget {
  const EnergyInfoBanner({
    super.key,
    required this.message,
    this.title,
    this.icon,
    this.tone = EnergyBannerTone.info,
    this.trailing,
  });

  final String message;
  final String? title;
  final IconData? icon;
  final EnergyBannerTone tone;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final bool dark = colors.brightness == Brightness.dark;
    final Color bg;
    final Color fg;
    final IconData defaultIcon;
    switch (tone) {
      case EnergyBannerTone.warning:
        bg = colors.warningSurface;
        fg = colors.warningInk;
        defaultIcon = Icons.warning_amber_rounded;
      case EnergyBannerTone.danger:
        bg = colors.dangerSurface;
        fg = colors.dangerInk;
        defaultIcon = Icons.error_outline_rounded;
      case EnergyBannerTone.success:
        bg = colors.successSurface;
        fg = colors.successInk;
        defaultIcon = Icons.check_circle_outline_rounded;
      case EnergyBannerTone.info:
        bg = colors.accent.withValues(alpha: dark ? 0.20 : 0.08);
        fg = colors.accent;
        defaultIcon = Icons.info_outline_rounded;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon ?? defaultIcon, size: 16, color: fg),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (title != null && title!.isNotEmpty) ...<Widget>[
                  Text(
                    title!,
                    style: TextStyle(
                      color: fg,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  message,
                  style: TextStyle(
                    color: colors.textMuted,
                    fontSize: 11.5,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 8),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// 空态卡：白卡 + 浅蓝图标底 + 标题 + 说明 + 可选蓝色按钮。
class EnergyEmptyCard extends StatelessWidget {
  const EnergyEmptyCard({
    super.key,
    required this.title,
    this.message,
    this.icon = Icons.inbox_outlined,
    this.actionLabel,
    this.onAction,
    this.padding = const EdgeInsets.symmetric(horizontal: 20, vertical: 30),
  });

  final String title;
  final String? message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return EnergyCard(
      padding: padding,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: colors.accent.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(icon, size: 25, color: colors.accent),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                height: 1.35,
                letterSpacing: -0.2,
              ),
            ),
            if (message != null && message!.isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colors.textMuted,
                    fontSize: 12.5,
                    height: 1.55,
                  ),
                ),
              ),
            ],
            if (actionLabel != null && onAction != null) ...<Widget>[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: Text(actionLabel!),
                style: FilledButton.styleFrom(
                  backgroundColor: colors.accent,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 42),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 骨架占位块（静态，避免测试中无限动画）。
class EnergySkeletonBlock extends StatelessWidget {
  const EnergySkeletonBlock({
    super.key,
    this.height = 14,
    this.width,
    this.radius = 8,
  });

  final double height;
  final double? width;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: colors.cardHi,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// 统计页加载骨架：白卡 + 指标格占位。
class EnergySkeletonCard extends StatelessWidget {
  const EnergySkeletonCard({super.key});

  @override
  Widget build(BuildContext context) {
    return EnergyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const EnergySkeletonBlock(width: 96, height: 15),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Expanded(child: EnergySkeletonBlock(height: 72, radius: 14)),
              const SizedBox(width: 10),
              Expanded(child: EnergySkeletonBlock(height: 72, radius: 14)),
              const SizedBox(width: 10),
              Expanded(child: EnergySkeletonBlock(height: 72, radius: 14)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(child: EnergySkeletonBlock(height: 72, radius: 14)),
              const SizedBox(width: 10),
              Expanded(child: EnergySkeletonBlock(height: 72, radius: 14)),
              const SizedBox(width: 10),
              Expanded(child: EnergySkeletonBlock(height: 72, radius: 14)),
            ],
          ),
          const SizedBox(height: 14),
          const EnergySkeletonBlock(height: 10, width: 140),
          const SizedBox(height: 8),
          const EnergySkeletonBlock(height: 10, width: 200),
        ],
      ),
    );
  }
}

/// 统计 / 记录页的顶部圆形图标按钮（LeapMore 玻璃白圆钮 + 蓝色激活态）。
class EnergyTopButton extends StatelessWidget {
  const EnergyTopButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.active = false,
    this.busy = false,
    this.size = 40,
    this.iconSize = 19,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final bool active;
  final bool busy;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final bool dark = colors.brightness == Brightness.dark;
    final bool disabled = onPressed == null && !busy;
    final Color fg = active ? colors.accent : colors.textPrimary;
    final Widget button = Opacity(
      opacity: disabled ? 0.42 : 1,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: active
              ? colors.accent.withValues(
                  alpha: dark ? 0.24 : 0.12,
                )
              : (dark ? colors.cardHi : colors.card),
          shape: BoxShape.circle,
          boxShadow: active ? null : energyCardShadows(colors),
        ),
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: busy ? null : onPressed,
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            hoverColor: Colors.transparent,
            child: Center(
              child: busy
                  ? SizedBox(
                      width: iconSize - 3,
                      height: iconSize - 3,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.accent,
                      ),
                    )
                  : Icon(icon, size: iconSize, color: fg),
            ),
          ),
        ),
      ),
    );
    final Widget semantic = Semantics(
      button: true,
      enabled: !disabled,
      label: tooltip,
      child: button,
    );
    if (tooltip == null) return semantic;
    return Tooltip(message: tooltip!, child: semantic);
  }
}

/// 统计 / 记录页的雾蓝底：顶部微冷雾光 + 底部落点雾蓝（深色为夜空蓝灰）。
class EnergyPageBackdrop extends StatelessWidget {
  const EnergyPageBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final bool dark = colors.brightness == Brightness.dark;
    final Color top = Color.lerp(
      colors.pageFloor,
      colors.skyTop,
      dark ? 0.55 : 0.72,
    )!;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[top, colors.pageFloor, colors.pageFloor],
              stops: const <double>[0.0, 0.46, 1.0],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0.9, -0.95),
              radius: 1.15,
              colors: <Color>[
                colors.accent.withValues(alpha: dark ? 0.16 : 0.08),
                Colors.transparent,
              ],
            ),
          ),
        ),
        child,
      ],
    );
  }
}
