import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_info.dart';
import '../../core/theme.dart';
import '../../models/app_exception.dart';
import '../../state/app_controller.dart';
import '../widgets/common.dart';
import 'login_page.dart';

/// 欢迎 / 登录首屏：雾蓝渐变 + GO 品牌标 + MG Live 账号登录。
///
/// 正式产品路径：默认展开 MG Live 账号登录表单，主按钮可随时展开并定位到
/// 登录表单；已登录过且本机有缓存时，额外提供离线缓存入口。
/// 视觉：LeapMore 浅色设计语言（自然光雾蓝底、白卡、单一蓝色强调、墨色标题），
/// 深色为完整第二套。窄屏与小屏均通过 SingleChildScrollView + SafeArea 保证
/// 可滚动、不被键盘遮挡。
class WelcomePage extends StatefulWidget {
  const WelcomePage({super.key});

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage> {
  final GlobalKey _loginAnchorKey = GlobalKey();

  /// 默认直接展示登录表单，登录是首屏主路径。
  bool _showLogin = true;
  bool _enteringCache = false;

  Future<void> _enterOfflineCache() async {
    if (_enteringCache) return;
    final controller = context.read<AppController>();
    if (controller.busy) return;
    controller.clearMessages();
    setState(() => _enteringCache = true);
    try {
      await controller.enterOfflineCache();
      if (!mounted) return;
      if (!controller.active) {
        final msg = controller.errorMessage ?? '暂无可用离线缓存。';
        controller.clearMessages();
        showAppSnackBar(context, msg, isError: true);
      }
    } on AppException catch (e) {
      if (!mounted) return;
      controller.clearMessages();
      showAppSnackBar(context, e.userMessage, isError: true);
    } catch (_) {
      if (!mounted) return;
      final msg = controller.errorMessage ?? '读取离线缓存失败，请稍后重试。';
      controller.clearMessages();
      showAppSnackBar(context, msg, isError: true);
    } finally {
      if (mounted) setState(() => _enteringCache = false);
    }
  }

  void _scrollToLogin() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final anchorContext = _loginAnchorKey.currentContext;
      if (anchorContext == null || !mounted) return;
      Scrollable.ensureVisible(
        anchorContext,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        alignment: 0.04,
      );
    });
  }

  /// 主按钮：折叠时展开登录表单并定位；已展开时直接定位到表单。
  /// 展开表单时重置登录授权，确保「本次允许真实登录」每次都需要显式开启。
  void _openLogin() {
    if (!_showLogin) {
      final controller = context.read<AppController>();
      controller.setAllowLiveLogin(false);
      setState(() => _showLogin = true);
    }
    _scrollToLogin();
  }

  void _collapseLogin() {
    if (_enteringCache) return;
    final controller = context.read<AppController>();
    if (controller.busy) return;
    // 收起表单即撤销本次登录许可，再次展开必须重新开启授权。
    controller.setAllowLiveLogin(false);
    setState(() => _showLogin = false);
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final colors = AppColors.of(context);
    final working = _enteringCache || controller.busy;
    final onPrimary = Theme.of(context).colorScheme.onPrimary;
    final welcomeError = controller.errorMessage;
    final welcomeNotice =
        welcomeError == null ? controller.noticeMessage : null;
    final bannerMessage = welcomeError ?? welcomeNotice;

    return Scaffold(
      backgroundColor: colors.pageFloor,
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            child: _WelcomeBackdrop(
              colors: colors,
            ),
          ),
          SafeArea(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 500),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _buildTopBar(colors),
                      const SizedBox(height: 20),
                      _buildHero(colors),
                      const SizedBox(height: 20),
                      if (bannerMessage != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _WelcomeBanner(
                            message: bannerMessage,
                            isError: welcomeError != null,
                            onDismiss: () =>
                                context.read<AppController>().clearMessages(),
                          ),
                        ),
                      _buildActions(
                        colors: colors,
                        working: working,
                        onPrimary: onPrimary,
                      ),
                      // 本机已有缓存时，在登录入口旁提供二级的离线查看入口。
                      if (controller.canShowOfflineCache) ...<Widget>[
                        const SizedBox(height: 12),
                        _OfflineCacheEntry(
                          key: const Key('enter-offline-cache'),
                          loading: _enteringCache,
                          onTap: working ? null : _enterOfflineCache,
                        ),
                      ],
                      if (_showLogin)
                        Padding(
                          key: _loginAnchorKey,
                          padding: const EdgeInsets.only(top: 12),
                          child: LoginPage(
                            embedded: true,
                            onCancel: _collapseLogin,
                          ),
                        ),
                      const SizedBox(height: 22),
                      _buildFeatureCard(colors),
                      const SizedBox(height: 22),
                      _buildFooter(colors),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(AppColors colors) {
    return Row(
      children: <Widget>[
        const MgGoMark(size: 34, showShadow: false),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                'MG Go',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                  color: colors.ink,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'LOCAL LEDGER · READ ONLY',
                style: TextStyle(
                  fontSize: 8.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.2,
                  color: colors.textFaint,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: colors.glassTint,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: colors.glassRim.withValues(alpha: 0.9)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  color: colors.accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                'v${AppInfo.version}',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: colors.textMuted,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHero(AppColors colors) {
    final dark = colors.brightness == Brightness.dark;
    return Column(
      children: <Widget>[
        // 品牌标落在柔和的玻璃圆片上：白卡 + 轻阴影，替代旧版仪表弧线。
        Container(
          width: 108,
          height: 108,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colors.glassTint,
            border: Border.all(
              color: colors.glassRim.withValues(alpha: dark ? 0.7 : 0.95),
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? 0.30 : 0.10),
                blurRadius: 28,
                spreadRadius: -8,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: const MgGoMark(size: 68),
        ),
        const SizedBox(height: 14),
        Text(
          AppInfo.name,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 38,
            fontWeight: FontWeight.w700,
            letterSpacing: -1,
            height: 1.14,
            color: colors.ink,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            color: colors.accent.withValues(alpha: dark ? 0.16 : 0.10),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.lock_outline_rounded, size: 12, color: colors.accent),
              const SizedBox(width: 5),
              Text(
                AppInfo.tagline,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: colors.accent,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '把每一次行驶与充电，记成看得懂的月度台账。',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            height: 1.55,
            color: colors.textMuted,
          ),
        ),
      ],
    );
  }

  Widget _buildFeatureCard(AppColors colors) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(22),
        border: colors.brightness == Brightness.dark
            ? Border.all(color: colors.cardBorder.withValues(alpha: 0.75))
            : null,
        boxShadow: colors.brightness == Brightness.dark
            ? <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 18,
                  spreadRadius: -4,
                  offset: const Offset(0, 8),
                ),
              ]
            : const <BoxShadow>[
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
              ],
      ),
      child: Column(
        children: <Widget>[
          _FeatureRow(
            icon: Icons.verified_user_outlined,
            accent: colors.accent,
            title: '只读安全 · 无控车',
            caption: '只读取车况与能耗，不提供锁车、空调、车窗等任何写操作',
          ),
          _FeatureDivider(color: colors.cardBorder),
          _FeatureRow(
            icon: Icons.offline_bolt_outlined,
            accent: colors.success,
            title: '本地优先 · 离线可查',
            caption: '台账保存在本机，断网也能翻看历史车况与月度能耗',
          ),
          _FeatureDivider(color: colors.cardBorder),
          _FeatureRow(
            icon: Icons.stacked_line_chart_rounded,
            accent: colors.accent,
            title: '月度能耗 · 清晰台账',
            caption: '里程、平均电耗、充电与驾驶行为，聚合到每个月',
          ),
        ],
      ),
    );
  }

  Widget _buildActions({
    required AppColors colors,
    required bool working,
    required Color onPrimary,
  }) {
    final dark = colors.brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // 主按钮带一层极轻的蓝色投影，像浮在雾蓝底上。
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: working
                ? null
                : <BoxShadow>[
                    BoxShadow(
                      color:
                          colors.accent.withValues(alpha: dark ? 0.30 : 0.24),
                      blurRadius: 20,
                      spreadRadius: -6,
                      offset: const Offset(0, 10),
                    ),
                  ],
          ),
          child: FilledButton(
            key: const Key('toggle-live-login'),
            onPressed: working ? null : _openLogin,
            style: FilledButton.styleFrom(
              backgroundColor: colors.accent,
              foregroundColor: onPrimary,
              disabledBackgroundColor: colors.cardHi,
              disabledForegroundColor: colors.textMuted,
              minimumSize: const Size.fromHeight(56),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(
                  _showLogin
                      ? Icons.arrow_downward_rounded
                      : Icons.login_rounded,
                  size: 20,
                ),
                const SizedBox(width: 8),
                const Flexible(
                  child: Text(
                    '登录 MG Live 账号',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(Icons.shield_outlined, size: 13, color: colors.textFaint),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                '只读同步 · 不保存密码 · 不提供任何控车能力',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: colors.textFaint,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFooter(AppColors colors) {
    return Column(
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(Icons.lock_outline_rounded, size: 12, color: colors.textFaint),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                '只读车况与能耗 · 不提供任何控车能力',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: colors.textFaint,
                  letterSpacing: 0.1,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '独立开发个人项目，与上汽 MG / 斑马智行无任何关联或背书。'
          '真实登录使用非公开接口，可能随时变更或失效，使用风险自担。',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 10.5,
            height: 1.6,
            fontWeight: FontWeight.w500,
            color: colors.textFaint,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '${AppInfo.name} · 版本 ${AppInfo.version} · 本地优先',
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: colors.textFaint.withValues(alpha: 0.9),
            fontFeatures: kTabularFigures,
          ),
        ),
      ],
    );
  }
}

/// 雾蓝自然光背景：天空渐变 + 两处柔和径向光晕（全部由主题 token 驱动）。
class _WelcomeBackdrop extends StatelessWidget {
  const _WelcomeBackdrop({required this.colors});

  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    final dark = colors.brightness == Brightness.dark;
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: const Alignment(-0.75, -1),
                end: const Alignment(0.55, 1),
                stops: const <double>[0, 0.36, 0.66, 1],
                colors: <Color>[
                  colors.skyTop,
                  colors.skyMid,
                  colors.skyBottom,
                  colors.pageFloor,
                ],
              ),
            ),
          ),
          // 右上冷蓝光晕（主强调色，极低透明度）。
          Positioned(
            top: -140,
            right: -120,
            width: 420,
            height: 420,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: <Color>[
                    colors.accent.withValues(alpha: dark ? 0.24 : 0.18),
                    colors.accent.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
          // 左上自然白光晕（浅色模式下给雾蓝底一点呼吸感）。
          Positioned(
            top: -180,
            left: -140,
            width: 460,
            height: 460,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: <Color>[
                    (dark ? colors.skyTop : Colors.white)
                        .withValues(alpha: dark ? 0.35 : 0.65),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          // 底部落回页面底色，和主壳的雾蓝底自然衔接。
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              height: 220,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    colors.pageFloor.withValues(alpha: 0),
                    colors.pageFloor,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 离线缓存入口：仅当本机已有可用缓存时展示。
class _OfflineCacheEntry extends StatelessWidget {
  const _OfflineCacheEntry({
    super.key,
    required this.loading,
    required this.onTap,
  });

  final bool loading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final enabled = onTap != null;
    return Opacity(
      opacity: enabled || loading ? 1 : 0.6,
      child: Material(
        color: colors.glassTint,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: colors.glassRim.withValues(alpha: 0.9)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: loading ? null : onTap,
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(13, 12, 10, 12),
            child: Row(
              children: <Widget>[
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: colors.warningSurface,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    Icons.cloud_off_rounded,
                    size: 18,
                    color: colors.warningInk,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        loading ? '正在读取离线缓存…' : '查看离线缓存',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colors.ink,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '无需登录 · 查看本机上次同步的车况与月度能耗',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: colors.textMuted,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (loading)
                  SizedBox(
                    width: 17,
                    height: 17,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.accent,
                    ),
                  )
                else
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: colors.textFaint.withValues(alpha: 0.85),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({
    required this.icon,
    required this.accent,
    required this.title,
    required this.caption,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = colors.brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Row(
        children: <Widget>[
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: dark ? 0.18 : 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 19, color: accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                    color: colors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  caption,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    height: 1.45,
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureDivider extends StatelessWidget {
  const _FeatureDivider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Divider(
        height: 1,
        thickness: 1,
        color: color.withValues(alpha: 0.7),
      ),
    );
  }
}

class _WelcomeBanner extends StatelessWidget {
  const _WelcomeBanner({
    required this.message,
    required this.isError,
    required this.onDismiss,
  });

  final String message;
  final bool isError;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final foreground = isError ? colors.dangerInk : colors.accent;
    final background =
        isError ? colors.dangerSurface : colors.accent.withValues(alpha: 0.10);
    final border = isError
        ? colors.danger.withValues(alpha: 0.32)
        : colors.accent.withValues(alpha: 0.28);
    return Container(
      key: Key(isError ? 'welcome-error' : 'welcome-notice'),
      padding: const EdgeInsets.fromLTRB(12, 9, 4, 9),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              isError
                  ? Icons.error_outline_rounded
                  : Icons.info_outline_rounded,
              size: 17,
              color: foreground,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                fontWeight: FontWeight.w600,
                color: foreground,
              ),
            ),
          ),
          IconButton(
            tooltip: '关闭提示',
            onPressed: onDismiss,
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close_rounded, size: 16, color: foreground),
          ),
        ],
      ),
    );
  }
}
