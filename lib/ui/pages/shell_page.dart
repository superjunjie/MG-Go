import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_info.dart';
import '../../core/theme.dart';
import '../../state/app_controller.dart';
import '../widgets/common.dart';
import 'dashboard_page.dart';
import 'energy_page.dart';
import 'records_page.dart';
import 'settings_page.dart';
import 'welcome_page.dart';

/// App 主壳：
/// - `initialized == false` → 品牌启动页；
/// - `entered == false` → 欢迎 / 登录页；
/// - `entered == true` → 4 Tab 主界面（车辆 / 记录 / 统计 / 我的）。
///
/// 视觉（clean-room 参考 LeapMore 的交互语言）：浅色雾蓝底 + 悬浮毛玻璃胶囊导航，
/// 选中项为浅蓝镜片 + 蓝色图标/文字；内容延伸到导航下方，各页底部预留约 120px。
/// 全局错误 / 提示统一在这里用 SnackBar 展示并调用 `clearMessages()`，按内容去重。
class ShellPage extends StatefulWidget {
  const ShellPage({super.key});

  @override
  State<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends State<ShellPage> {
  String? _lastShownError;
  String? _lastShownNotice;
  bool _messageScheduled = false;

  void _handleMessages(AppController controller) {
    final error = controller.errorMessage;
    final notice = controller.noticeMessage;
    if (error == null && notice == null) {
      // 消息已被消费（clearMessages 后），允许下一次相同文案再次提示。
      _lastShownError = null;
      _lastShownNotice = null;
      return;
    }
    if (!controller.entered) return;
    final isError = error != null;
    final message = error ?? notice;
    if (message == null || message.trim().isEmpty) return;
    if (isError) {
      if (message == _lastShownError) return;
    } else {
      if (message == _lastShownNotice) return;
    }
    if (_messageScheduled) return;
    _messageScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _messageScheduled = false;
      if (!mounted) return;
      final ctrl = context.read<AppController>();
      if (!ctrl.entered) return;
      final latestError = ctrl.errorMessage;
      final latestNotice = ctrl.noticeMessage;
      final latestIsError = latestError != null;
      final latest = latestError ?? latestNotice;
      if (latest == null || latest.trim().isEmpty) return;
      if (latestIsError) {
        if (latest == _lastShownError) return;
        _lastShownError = latest;
      } else {
        if (latest == _lastShownNotice) return;
        _lastShownNotice = latest;
      }
      showAppSnackBar(context, latest, isError: latestIsError);
      ctrl.clearMessages();
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final colors = AppColors.of(context);

    if (!controller.initialized) {
      return const _SplashScreen();
    }
    if (!controller.entered) {
      return const WelcomePage();
    }

    _handleMessages(controller);

    final index = controller.selectedTab.clamp(0, 3);
    return PopScope(
      canPop: index == 0,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        if (controller.selectedTab != 0) {
          controller.selectTab(0);
        }
      },
      child: Scaffold(
        backgroundColor: colors.pageFloor,
        extendBody: true,
        body: IndexedStack(
          index: index,
          children: const <Widget>[
            DashboardPage(),
            RecordsPage(),
            EnergyPage(),
            SettingsPage(),
          ],
        ),
        bottomNavigationBar: _GlassTabBar(
          index: index,
          onSelect: controller.selectTab,
        ),
      ),
    );
  }
}

/// 悬浮毛玻璃胶囊导航：左右 18、底部 16 + 安全区、高 64（LeapMore 语言）。
class _GlassTabBar extends StatelessWidget {
  const _GlassTabBar({required this.index, required this.onSelect});

  final int index;
  final ValueChanged<int> onSelect;

  static const List<_TabSpec> _tabs = <_TabSpec>[
    _TabSpec(
      key: Key('nav-dashboard'),
      label: '车辆',
      icon: Icons.directions_car_outlined,
      selectedIcon: Icons.directions_car_filled_rounded,
    ),
    _TabSpec(
      key: Key('nav-records'),
      label: '记录',
      icon: Icons.receipt_long_outlined,
      selectedIcon: Icons.receipt_long_rounded,
    ),
    _TabSpec(
      key: Key('nav-energy'),
      label: '统计',
      icon: Icons.bar_chart_outlined,
      selectedIcon: Icons.bar_chart_rounded,
    ),
    _TabSpec(
      key: Key('nav-settings'),
      label: '我的',
      icon: Icons.person_outline_rounded,
      selectedIcon: Icons.person_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = colors.brightness == Brightness.dark;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(32),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? 0.36 : 0.12),
                blurRadius: 28,
                spreadRadius: -8,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(32),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Container(
                height: 64,
                decoration: BoxDecoration(
                  color: colors.glassTint,
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(color: colors.glassRim, width: 1),
                ),
                child: Row(
                  children: <Widget>[
                    for (int i = 0; i < _tabs.length; i++)
                      Expanded(
                        child: _GlassTabButton(
                          spec: _tabs[i],
                          selected: i == index,
                          onTap: () => onSelect(i),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TabSpec {
  const _TabSpec({
    required this.key,
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final Key key;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

class _GlassTabButton extends StatelessWidget {
  const _GlassTabButton({
    required this.spec,
    required this.selected,
    required this.onTap,
  });

  final _TabSpec spec;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = colors.brightness == Brightness.dark;
    final fg = selected ? colors.accentStrong : colors.textMuted;
    return Padding(
      padding: const EdgeInsets.all(4),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: spec.key,
          borderRadius: BorderRadius.circular(28),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color: selected
                  ? colors.accentStrong.withValues(alpha: dark ? 0.22 : 0.11)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(
                  selected ? spec.selectedIcon : spec.icon,
                  size: 23,
                  color: fg,
                ),
                const SizedBox(height: 2),
                Text(
                  spec.label,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.15,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: fg,
                    letterSpacing: 0.1,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 初始化期间的品牌启动页：自绘字标 + 轻量加载态。
class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: colors.backgroundDeep,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -0.25),
            radius: 1.05,
            colors: <Color>[
              Color.lerp(
                  colors.backgroundDeep, colors.accent, dark ? 0.16 : 0.08)!,
              colors.backgroundDeep,
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const MgGoMark(size: 84),
                const SizedBox(height: 22),
                Text(
                  AppInfo.name,
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                    color: colors.textPrimary,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  AppInfo.tagline,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 1.2,
                    color: colors.textMuted,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 34),
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: colors.accent,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '正在载入本地台账…',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: colors.textFaint,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
