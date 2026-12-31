import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../state/app_controller.dart';

/// 等宽数字，保证台账数值纵向对齐。
const List<FontFeature> kTabularFigures = <FontFeature>[
  FontFeature.tabularFigures(),
];

/// 轻提示统一入口：错误用暖红描边，普通提示用青绿描边。
void showAppSnackBar(
  BuildContext context,
  String message, {
  bool isError = false,
  Duration? duration,
}) {
  final colors = AppColors.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final accent = isError ? colors.danger : colors.teal;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      backgroundColor: Color.lerp(colors.cardHi, accent, 0.14),
      duration: duration ?? Duration(seconds: isError ? 5 : 3),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      content: Row(
        children: <Widget>[
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: Icon(
              isError
                  ? Icons.error_outline_rounded
                  : Icons.check_circle_outline_rounded,
              size: 17,
              color: accent,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 13,
                height: 1.4,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// 统一确认对话框（主题化 24 圆角、危险操作暖红主按钮）。
Future<bool> showAppConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = '确认',
  String cancelLabel = '取消',
  bool danger = false,
  IconData? icon,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (BuildContext ctx) {
      final colors = AppColors.of(ctx);
      return AlertDialog(
        backgroundColor: colors.panel,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: colors.cardBorder),
        ),
        titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 8),
        contentPadding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
        actionsPadding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
        title: Row(
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: (danger ? colors.danger : colors.teal)
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: danger ? colors.danger : colors.teal,
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: colors.textPrimary,
                  height: 1.25,
                ),
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Text(
            message,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.65,
              color: colors.textMuted,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            style: TextButton.styleFrom(
              foregroundColor: colors.textMuted,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
            child: Text(cancelLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: danger ? colors.danger : colors.teal,
              foregroundColor:
                  danger ? Colors.white : Theme.of(ctx).colorScheme.onPrimary,
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return result ?? false;
}

/// MG Go 自研品牌标识：青绿渐变圆角方块 + “07”字标 + 橙色闪电徽章。
/// 纯代码绘制，不依赖任何图片素材。
class MgGoMark extends StatelessWidget {
  const MgGoMark({super.key, this.size = 64, this.showShadow = true});

  final double size;
  final bool showShadow;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = colors.brightness == Brightness.dark;
    final radius = size * 0.24;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        color: Colors.black,
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.white.withValues(alpha: 0.85),
          width: 1,
        ),
        boxShadow: showShadow
            ? <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? 0.42 : 0.18),
                  blurRadius: size * 0.32,
                  offset: Offset(0, size * 0.10),
                  spreadRadius: -size * 0.06,
                ),
              ]
            : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset(
        'assets/icon/app_icon.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
        errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
            Center(
          child: Text(
            'MG',
            style: TextStyle(
              fontSize: size * 0.34,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              letterSpacing: -size * 0.02,
            ),
          ),
        ),
      ),
    );
  }
}

/// 顶栏右侧玻璃质感图标按钮。
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.active = false,
    this.busy = false,
    this.size = 44,
    this.iconSize = 21,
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
    final colors = AppColors.of(context);
    final disabled = onPressed == null && !busy;
    final fg = active ? colors.accentStrong : colors.ink;
    final bg = active
        ? colors.accentStrong.withValues(alpha: 0.12)
        : colors.glassTint;
    final border =
        active ? colors.accentStrong.withValues(alpha: 0.30) : colors.glassRim;
    final Widget button = Opacity(
      opacity: disabled ? 0.42 : 1,
      child: Material(
        color: bg,
        shape: CircleBorder(side: BorderSide(color: border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: busy ? null : onPressed,
          child: SizedBox(
            width: size,
            height: size,
            child: Center(
              child: busy
                  ? SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.teal,
                      ),
                    )
                  : Icon(icon, size: iconSize, color: fg),
            ),
          ),
        ),
      ),
    );
    final labelled = Semantics(
      button: true,
      enabled: !disabled,
      label: tooltip,
      child: button,
    );
    if (tooltip == null) return labelled;
    return Tooltip(message: tooltip!, child: labelled);
  }
}

/// 顶栏三枚状态图标：刷新 / 隐私眼睛 / 设置。
/// 默认行为全部走 [AppController]（刷新全部、切换隐私、切到设置 Tab）。
class TopStatusIcons extends StatelessWidget {
  const TopStatusIcons({
    super.key,
    this.showRefresh = true,
    this.showPrivacy = true,
    this.showSettings = true,
    this.onRefresh,
    this.onPrivacy,
    this.onSettings,
    this.refreshTooltip = '刷新数据',
  });

  final bool showRefresh;
  final bool showPrivacy;
  final bool showSettings;
  final VoidCallback? onRefresh;
  final VoidCallback? onPrivacy;
  final VoidCallback? onSettings;
  final String refreshTooltip;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final privacy = controller.settings.privacyMode;
    final busy = controller.syncing || controller.busy;
    final buttons = <Widget>[
      if (showRefresh)
        GlassIconButton(
          icon: Icons.refresh_rounded,
          tooltip: busy ? '正在同步…' : refreshTooltip,
          busy: busy,
          onPressed: busy
              ? null
              : (onRefresh ?? () => controller.refreshAll(force: true)),
        ),
      if (showPrivacy)
        GlassIconButton(
          icon:
              privacy ? Icons.visibility_off_rounded : Icons.visibility_rounded,
          tooltip: privacy ? '关闭隐私模式' : '开启隐私模式',
          active: privacy,
          onPressed: onPrivacy ?? () => controller.togglePrivacy(),
        ),
      if (showSettings)
        GlassIconButton(
          icon: Icons.tune_rounded,
          tooltip: '设置',
          active: controller.selectedTab == 3,
          onPressed: onSettings ?? () => controller.selectTab(3),
        ),
    ];
    if (buttons.isEmpty) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (var i = 0; i < buttons.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 8),
          buttons[i],
        ],
      ],
    );
  }
}

/// 页面顶栏：左标题 + 可选副标题 + 右侧动作。标题 30 bold。
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const <Widget>[],
    this.titleAccessory,
    this.leading,
    this.padding = const EdgeInsets.fromLTRB(20, 12, 20, 12),
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  /// 可选左侧返回按钮（二级页面使用）。
  final Widget? leading;

  /// 标题右侧的小徽标（如「示例数据」）。
  final Widget? titleAccessory;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (leading != null)
            Padding(
              padding: const EdgeInsets.only(right: 8, top: 1),
              child: leading!,
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        height: 1.12,
                        letterSpacing: -0.6,
                        color: colors.textPrimary,
                      ),
                    ),
                    if (titleAccessory != null) titleAccessory!,
                  ],
                ),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        fontWeight: FontWeight.w500,
                        color: colors.textMuted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (actions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 10, top: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: actions,
              ),
            ),
        ],
      ),
    );
  }
}

/// 卡片内区块标题：左侧青绿竖条 + 标题 + 说明/右侧注记。
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.padding = EdgeInsets.zero,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 3,
            height: 16,
            margin: const EdgeInsets.only(top: 2.5, right: 8),
            decoration: BoxDecoration(
              color: colors.teal,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                    letterSpacing: -0.1,
                    color: colors.textPrimary,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      subtitle!,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        fontWeight: FontWeight.w500,
                        color: colors.textMuted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (trailing != null)
            Padding(
              padding: const EdgeInsets.only(left: 10, top: 1),
              child: trailing!,
            ),
        ],
      ),
    );
  }
}

/// 大圆角（24）细边框 + 轻渐变面板卡片，可带标题与右侧说明。
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    this.title,
    this.subtitle,
    this.trailing,
    this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.onTap,
    this.gradient = true,
  });

  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final bool gradient;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(24);
    final hasHeader = title != null || subtitle != null;
    final Widget column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (hasHeader)
          SectionHeader(
            title: title ?? '',
            subtitle: subtitle,
            trailing: trailing,
          ),
        if (hasHeader && child != null) const SizedBox(height: 14),
        if (child != null) child!,
      ],
    );
    Widget content = Padding(padding: padding, child: column);
    if (onTap != null) {
      content = Material(
        color: Colors.transparent,
        child: InkWell(onTap: onTap, child: content),
      );
    }
    return Container(
      margin: margin,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: colors.cardBorder),
        gradient: gradient
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  Color.lerp(colors.card, colors.cardHi, 0.55)!,
                  colors.card,
                ],
              )
            : null,
        color: gradient ? null : colors.card,
        boxShadow: dark
            ? <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.16),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: content,
    );
  }
}

/// 指标网格单元：标签 + 大数字（等宽）+ 单位 + 说明。数字缺省（—）自动弱化。
class MetricTile extends StatelessWidget {
  const MetricTile({
    super.key,
    required this.label,
    required this.value,
    this.unit,
    this.caption,
    this.valueColor,
    this.icon,
    this.onTap,
    this.compact = false,
    this.accent,
  });

  final String label;
  final String value;
  final String? unit;
  final String? caption;
  final Color? valueColor;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool compact;

  /// 左侧强调色（可选，用于重点指标）。
  final Color? accent;

  bool get _missing =>
      value.isEmpty || value == '—' || value == '接口未提供' || value == '暂无';

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final effectiveColor =
        _missing ? colors.textFaint : (valueColor ?? colors.textPrimary);
    final Widget body = Padding(
      padding: const EdgeInsets.fromLTRB(13, 12, 13, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              if (accent != null)
                Container(
                  width: 3,
                  height: 11,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                    color: colors.textMuted,
                  ),
                ),
              ),
              if (icon != null)
                Container(
                  width: 22,
                  height: 22,
                  margin: const EdgeInsets.only(left: 4),
                  decoration: BoxDecoration(
                    color: colors.chipBackground,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Icon(icon, size: 13, color: colors.textMuted),
                ),
            ],
          ),
          const SizedBox(height: 9),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  value,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: compact ? 24 : 29,
                    fontWeight: FontWeight.w800,
                    height: 1.05,
                    letterSpacing: -0.7,
                    color: effectiveColor,
                    fontFeatures: kTabularFigures,
                  ),
                ),
                if (unit != null && unit!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 1),
                    child: Text(
                      unit!,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: _missing ? colors.textFaint : colors.textMuted,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (caption != null && caption!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Text(
                caption!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                  color: colors.textFaint,
                ),
              ),
            ),
        ],
      ),
    );
    final radius = BorderRadius.circular(16);
    Widget content = body;
    if (onTap != null) {
      content = Material(
        color: Colors.transparent,
        child: InkWell(onTap: onTap, child: body),
      );
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: radius,
        color: colors.cardHi.withValues(
          alpha: Theme.of(context).brightness == Brightness.dark ? 0.72 : 0.9,
        ),
        border: Border.all(
          color: colors.cardBorder.withValues(alpha: 0.75),
        ),
      ),
      child: content,
    );
  }
}

enum ChipTone { neutral, teal, success, warning, danger, orange }

/// 状态色查询（图标、描边等与 [StatusChip] 保持同色）。
Color chipToneColor(ChipTone tone, AppColors colors) {
  switch (tone) {
    case ChipTone.teal:
      return colors.teal;
    case ChipTone.success:
      return colors.success;
    case ChipTone.warning:
      return colors.warning;
    case ChipTone.danger:
      return colors.danger;
    case ChipTone.orange:
      return colors.orange;
    case ChipTone.neutral:
      return colors.textMuted;
  }
}

/// 胶囊状态标签：状态色 + 浅底 + 细边，全圆角。
class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.label,
    this.tone = ChipTone.neutral,
    this.icon,
    this.dense = false,
  });

  final String label;
  final ChipTone tone;
  final IconData? icon;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final fg = chipToneColor(tone, colors);
    final bg = tone == ChipTone.neutral
        ? colors.chipBackground
        : fg.withValues(alpha: 0.13);
    final borderColor = tone == ChipTone.neutral
        ? colors.cardBorder
        : fg.withValues(alpha: 0.32);
    return Container(
      padding: dense
          ? const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5)
          : const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Icon(icon, size: dense ? 11 : 12.5, color: fg),
            ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: dense ? 10.5 : 11.5,
              fontWeight: FontWeight.w700,
              height: 1.2,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}

/// 「示例数据」徽标：所有示例内容都必须带它。
class DemoBadge extends StatelessWidget {
  const DemoBadge({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: compact
          ? const EdgeInsets.symmetric(horizontal: 7, vertical: 3)
          : const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
      decoration: BoxDecoration(
        color: colors.orange.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.orange.withValues(alpha: 0.36)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            Icons.science_outlined,
            size: compact ? 10.5 : 12,
            color: colors.orange,
          ),
          const SizedBox(width: 4),
          Text(
            '示例数据',
            style: TextStyle(
              fontSize: compact ? 10 : 11,
              fontWeight: FontWeight.w800,
              height: 1.2,
              letterSpacing: 0.2,
              color: colors.orange,
            ),
          ),
        ],
      ),
    );
  }
}

/// 主视觉渐变卡片（圆角 24）：深色青绿微光，浅色薄荷 → 白。
class GradientHeroCard extends StatelessWidget {
  const GradientHeroCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.margin,
    this.onTap,
    this.gradientColors,
    this.glowColor,
    this.borderColor,
    this.borderRadius = 24,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final List<Color>? gradientColors;
  final Color? glowColor;
  final Color? borderColor;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colorsList = gradientColors ??
        <Color>[
          Color.lerp(colors.cardHi, colors.teal, dark ? 0.13 : 0.12)!,
          Color.lerp(colors.card, colors.orange, dark ? 0.04 : 0.05)!,
        ];
    final glow = glowColor ?? colors.teal;
    final radius = BorderRadius.circular(borderRadius);
    Widget content = Padding(padding: padding, child: child);
    if (onTap != null) {
      content = Material(
        color: Colors.transparent,
        child: InkWell(onTap: onTap, child: content),
      );
    }
    return Container(
      margin: margin,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colorsList,
        ),
        border: Border.all(
          color: borderColor ??
              (dark
                  ? colors.teal.withValues(alpha: 0.24)
                  : colors.teal.withValues(alpha: 0.22)),
        ),
        boxShadow: dark
            ? <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 26,
                  offset: const Offset(0, 12),
                ),
              ]
            : <BoxShadow>[
                BoxShadow(
                  color: const Color(0xFF0F9C82).withValues(alpha: 0.10),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
      ),
      child: Stack(
        children: <Widget>[
          Positioned(
            top: -80,
            right: -60,
            child: IgnorePointer(
              child: Container(
                width: 220,
                height: 220,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: <Color>[
                      glow.withValues(alpha: dark ? 0.24 : 0.20),
                      glow.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          content,
        ],
      ),
    );
  }
}

/// 空态 / 无数据占位，带图标与可选操作按钮。
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    this.message,
    this.icon = Icons.inbox_outlined,
    this.action,
    this.compact = false,
  });

  final String title;
  final String? message;
  final IconData icon;
  final Widget? action;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 12,
        vertical: compact ? 14 : 28,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: compact ? 44 : 56,
            height: compact ? 44 : 56,
            decoration: BoxDecoration(
              color: colors.chipBackground,
              shape: BoxShape.circle,
              border: Border.all(color: colors.cardBorder),
            ),
            child: Icon(
              icon,
              size: compact ? 20 : 25,
              color: colors.textMuted,
            ),
          ),
          SizedBox(height: compact ? 10 : 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: compact ? 14 : 15.5,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          if (message != null && message!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 300),
                child: Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.55,
                    color: colors.textMuted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          if (action != null)
            Padding(padding: const EdgeInsets.only(top: 14), child: action!),
        ],
      ),
    );
  }
}

/// 胶囊分段控件（跟随系统 / 深色 / 浅色等），选中项为实心 teal 胶囊。
class SegmentedPills<T> extends StatelessWidget {
  const SegmentedPills({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
    this.iconOf,
    this.enabled = true,
  });

  final List<T> values;
  final T selected;
  final String Function(T value) labelOf;
  final ValueChanged<T> onChanged;
  final IconData Function(T value)? iconOf;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final onSelected = Theme.of(context).colorScheme.onPrimary;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.chipBackground,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.cardBorder),
      ),
      child: Row(
        children: <Widget>[
          for (final value in values)
            Expanded(
              child: _buildSegment(
                context: context,
                value: value,
                isSelected: value == selected,
                colors: colors,
                onSelected: onSelected,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSegment({
    required BuildContext context,
    required T value,
    required bool isSelected,
    required AppColors colors,
    required Color onSelected,
  }) {
    final icon = iconOf?.call(value);
    final Widget label = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (icon != null)
          Padding(
            padding: const EdgeInsets.only(right: 3),
            child: Icon(
              icon,
              size: 14,
              color: isSelected ? onSelected : colors.textMuted,
            ),
          ),
        Flexible(
          child: Text(
            labelOf(value),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
              color: isSelected ? onSelected : colors.textMuted,
              height: 1.2,
            ),
          ),
        ),
      ],
    );
    return Semantics(
      button: true,
      selected: isSelected,
      enabled: enabled,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: enabled && !isSelected ? () => onChanged(value) : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            decoration: BoxDecoration(
              color: isSelected ? colors.teal : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
              boxShadow: isSelected
                  ? <BoxShadow>[
                      BoxShadow(
                        color: colors.teal.withValues(alpha: 0.28),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            child: label,
          ),
        ),
      ),
    );
  }
}

/// 左标签右值的台账信息行。
class InfoRow extends StatelessWidget {
  const InfoRow({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.mono = false,
    this.valueColor,
    this.trailing,
  });

  final String label;
  final String value;
  final IconData? icon;
  final bool mono;
  final Color? valueColor;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (icon != null)
            Padding(
              padding: const EdgeInsets.only(right: 7, top: 1),
              child: Icon(icon, size: 15, color: colors.textMuted),
            ),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: colors.textMuted,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: valueColor ?? colors.textPrimary,
                fontFeatures: mono ? kTabularFigures : null,
              ),
            ),
          ),
          if (trailing != null)
            Padding(padding: const EdgeInsets.only(left: 6), child: trailing!),
        ],
      ),
    );
  }
}
