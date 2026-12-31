import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/app_info.dart';
import '../../core/privacy.dart';
import '../../core/theme.dart';
import '../../models/app_exception.dart';
import '../../state/app_controller.dart';
import '../widgets/common.dart';

/// MG Live 账号登录表单（LeapMore 浅色白卡语言）。
///
/// 安全约定：
/// - 默认不允许真实登录；必须由用户显式打开「本次允许真实登录」开关；
/// - 单次尝试，失败后自动关闭授权，不自动重试；提交中防重复点击；
/// - 密码只在本次请求中使用，不写入日志、不回显在错误信息里。
///
/// 可作为欢迎页的内嵌面板（[embedded] = true），也可作为独立页面打开。
class LoginPage extends StatefulWidget {
  const LoginPage({
    super.key,
    this.embedded = false,
    this.onCancel,
    this.onSuccess,
  });

  final bool embedded;
  final VoidCallback? onCancel;
  final VoidCallback? onSuccess;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  bool _obscure = true;
  bool _allow = false;
  bool _attempted = false;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // 开关状态以控制器内存态为准（每次启动默认 false）。
    _allow = context.read<AppController>().allowLiveLogin;
  }

  @override
  void dispose() {
    _phoneController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _onAllowChanged(bool value) {
    if (_submitting) return;
    setState(() {
      _allow = value;
      _error = null;
    });
    context.read<AppController>().setAllowLiveLogin(value);
  }

  void _clearErrorOnEdit() {
    if (_error != null) {
      setState(() => _error = null);
    }
  }

  String? _validatePhone(String? value) {
    final phone = (value ?? '').trim();
    if (phone.isEmpty) return '请输入手机号';
    if (!isValidPhone(phone)) return '请输入 11 位中国大陆手机号';
    return null;
  }

  String? _validatePassword(String? value) {
    final password = value ?? '';
    if (password.isEmpty) return '请输入密码';
    return null;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final controller = context.read<AppController>();
    if (!_allow || !controller.allowLiveLogin) {
      setState(() {
        _attempted = true;
        _error = '请先开启「本次允许真实登录」后再提交。';
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _attempted = true;
      _error = null;
    });
    final valid = _formKey.currentState?.validate() ?? false;
    if (!valid) return;

    setState(() => _submitting = true);
    var ok = false;
    String? failure;
    try {
      ok = await controller.loginLive(
        phone: _phoneController.text.trim(),
        password: _passwordController.text,
      );
      if (!ok) {
        failure =
            controller.errorMessage ?? '登录失败，请检查手机号、密码或网络；本次授权已关闭，重试需重新开启。';
      }
    } on AppException catch (e) {
      failure = e.userMessage;
    } catch (_) {
      failure = '登录未能完成，请稍后重试；若持续失败，请检查网络或账号状态。';
    }
    if (!mounted) return;
    if (ok) {
      // 清理密码；保留控制器在首次只读同步中产生的提示，由 Shell 统一展示。
      _passwordController.clear();
      setState(() => _submitting = false);
      widget.onSuccess?.call();
      if (!widget.embedded) {
        Navigator.of(context).maybePop();
      }
      return;
    }
    controller.clearMessages();
    // 单次尝试：失败后一律关闭本次授权，重试必须由用户再次显式开启。
    controller.setAllowLiveLogin(false);
    setState(() {
      _submitting = false;
      _allow = false;
      _error = failure ?? '登录失败，请稍后重试。';
    });
  }

  @override
  Widget build(BuildContext context) {
    final panel = _buildPanel(context);
    if (widget.embedded) return panel;
    final colors = AppColors.of(context);
    return Scaffold(
      backgroundColor: colors.pageFloor,
      body: Stack(
        children: <Widget>[
          Positioned.fill(child: _LoginBackdrop(colors: colors)),
          SafeArea(
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
                  child: Row(
                    children: <Widget>[
                      _BackButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '登录 MG Live 账号',
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.3,
                                color: colors.ink,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '只读查询 · 不控车 · 本地优先',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: colors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.fromLTRB(
                      20,
                      10,
                      20,
                      28 + MediaQuery.viewInsetsOf(context).bottom,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: panel,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPanel(BuildContext context) {
    final colors = AppColors.of(context);
    final controller = context.watch<AppController>();
    final dark = colors.brightness == Brightness.dark;
    final busy = _submitting || controller.busy;
    final canSubmit = _allow && !busy;
    final onPrimary = Theme.of(context).colorScheme.onPrimary;
    final autoValidate = _attempted
        ? AutovalidateMode.onUserInteraction
        : AutovalidateMode.disabled;
    return Container(
      key: const Key('live-login-panel'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(24),
        border: dark
            ? Border.all(color: colors.cardBorder.withValues(alpha: 0.75))
            : null,
        boxShadow: dark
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
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: colors.accent.withValues(alpha: dark ? 0.18 : 0.10),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.shield_outlined,
                    size: 20,
                    color: colors.accent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '登录 MG Live 账号',
                        style: TextStyle(
                          fontSize: 17.5,
                          fontWeight: FontWeight.w700,
                          color: colors.ink,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '只读查询 · 不控车 · 不保存密码',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: colors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.embedded && widget.onCancel != null)
                  TextButton(
                    key: const Key('collapse-live-login'),
                    onPressed: busy ? null : widget.onCancel,
                    style: TextButton.styleFrom(
                      foregroundColor: colors.textMuted,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('收起'),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            // 风险提示：暖色语义 surface（只用于警示，不做装饰）。
            Container(
              padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
              decoration: BoxDecoration(
                color: colors.warningSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: colors.warning.withValues(alpha: 0.26),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 17,
                        color: colors.warningInk,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '登录前请了解风险',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: colors.warningInk,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const _RiskLine(
                    icon: Icons.swap_horiz_rounded,
                    text: '登录可能使官方手机 App 的登录态失效，如被挤下线需在官方 App 重新登录。',
                  ),
                  const SizedBox(height: 6),
                  const _RiskLine(
                    icon: Icons.visibility_outlined,
                    text: '仅读取车况与能耗聚合数据，不提供任何控车、门锁、空调、车窗等写操作。',
                  ),
                  const SizedBox(height: 6),
                  const _RiskLine(
                    icon: Icons.looks_one_outlined,
                    text: '本次仅尝试一次，失败后需重新开启授权；请确认账号与密码后再提交。',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              key: const Key('login-phone-field'),
              controller: _phoneController,
              enabled: !busy,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              autofillHints: const <String>[AutofillHints.telephoneNumber],
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(11),
              ],
              autovalidateMode: autoValidate,
              style: TextStyle(
                color: colors.textPrimary,
                fontFeatures: kTabularFigures,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
              decoration: const InputDecoration(
                labelText: '手机号',
                hintText: '请输入 11 位手机号',
                prefixIcon: Icon(Icons.smartphone_rounded, size: 20),
              ),
              validator: _validatePhone,
              onChanged: (_) => _clearErrorOnEdit(),
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('login-password-field'),
              controller: _passwordController,
              enabled: !busy,
              obscureText: _obscure,
              enableSuggestions: false,
              autocorrect: false,
              textInputAction: TextInputAction.done,
              autovalidateMode: autoValidate,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
              decoration: InputDecoration(
                labelText: '密码',
                hintText: '仅用于本次登录请求，不会保存',
                prefixIcon: const Icon(Icons.lock_outline_rounded, size: 20),
                suffixIcon: IconButton(
                  tooltip: _obscure ? '显示密码' : '隐藏密码',
                  onPressed:
                      busy ? null : () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 20,
                  ),
                ),
              ),
              validator: _validatePassword,
              onChanged: (_) => _clearErrorOnEdit(),
              onFieldSubmitted: (_) {
                if (canSubmit) _submit();
              },
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.fromLTRB(11, 7, 5, 7),
              decoration: BoxDecoration(
                color: _allow
                    ? colors.accent.withValues(alpha: dark ? 0.16 : 0.08)
                    : colors.chipBackground,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _allow
                      ? colors.accent.withValues(alpha: 0.38)
                      : colors.cardBorder,
                ),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    _allow
                        ? Icons.verified_user_rounded
                        : Icons.verified_user_outlined,
                    size: 18,
                    color: _allow ? colors.accent : colors.textMuted,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '本次允许真实登录',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: colors.ink,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '仅本次有效；提交或重启应用后自动关闭',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: colors.textMuted,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    key: const Key('allow-live-login-switch'),
                    value: _allow,
                    onChanged: busy ? null : _onAllowChanged,
                  ),
                ],
              ),
            ),
            if (_error != null)
              Container(
                key: const Key('login-error'),
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
                decoration: BoxDecoration(
                  color: colors.dangerSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: colors.danger.withValues(alpha: 0.36),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.error_outline_rounded,
                        size: 17,
                        color: colors.dangerInk,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _error!,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          fontWeight: FontWeight.w600,
                          color: colors.dangerInk,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 14),
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                boxShadow: canSubmit
                    ? <BoxShadow>[
                        BoxShadow(
                          color: colors.accent
                              .withValues(alpha: dark ? 0.30 : 0.22),
                          blurRadius: 18,
                          spreadRadius: -6,
                          offset: const Offset(0, 9),
                        ),
                      ]
                    : null,
              ),
              child: FilledButton.icon(
                key: const Key('live-login-submit'),
                onPressed: canSubmit ? _submit : null,
                icon: busy
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.textMuted,
                        ),
                      )
                    : const Icon(Icons.login_rounded, size: 18),
                label: Text(
                  busy ? '正在验证并只读同步…' : '登录并同步',
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: colors.accent,
                  foregroundColor: onPrimary,
                  minimumSize: const Size.fromHeight(54),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  disabledBackgroundColor: colors.cardHi,
                  disabledForegroundColor: colors.textFaint,
                ),
              ),
            ),
            const SizedBox(height: 9),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    _allow
                        ? Icons.lock_outline_rounded
                        : Icons.lock_person_outlined,
                    size: 13,
                    color: colors.textFaint,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _allow
                        ? '密码只用于本次登录请求，不会写入日志、本地数据库或备份。'
                        : '未开启「本次允许真实登录」前，登录按钮不可用。',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.45,
                      fontWeight: FontWeight.w500,
                      color: _allow ? colors.textMuted : colors.textFaint,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Divider(height: 1, color: colors.cardBorder),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.info_outline_rounded,
                    size: 14,
                    color: colors.textFaint,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '仅支持本人账号及本人授权车辆；MG Live 为非公开接口，可能随时变更或失效，使用风险自担。'
                    '${AppInfo.name} 与上汽 MG / 斑马智行无关联或背书。',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.55,
                      fontWeight: FontWeight.w500,
                      color: colors.textFaint,
                    ),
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

/// 独立登录页的雾蓝渐变背景（与欢迎页同一套自然光语言）。
class _LoginBackdrop extends StatelessWidget {
  const _LoginBackdrop({required this.colors});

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
                stops: const <double>[0, 0.4, 1],
                colors: <Color>[
                  colors.skyTop,
                  colors.skyMid,
                  colors.pageFloor,
                ],
              ),
            ),
          ),
          Positioned(
            top: -150,
            right: -130,
            width: 420,
            height: 420,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: <Color>[
                    colors.accent.withValues(alpha: dark ? 0.24 : 0.16),
                    colors.accent.withValues(alpha: 0),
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

class _BackButton extends StatelessWidget {
  const _BackButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Tooltip(
      message: '返回',
      child: Material(
        color: colors.glassTint,
        shape: CircleBorder(
          side: BorderSide(color: colors.glassRim.withValues(alpha: 0.9)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          child: SizedBox(
            width: 42,
            height: 42,
            child: Icon(
              Icons.arrow_back_rounded,
              size: 21,
              color: colors.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class _RiskLine extends StatelessWidget {
  const _RiskLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 14, color: colors.warningInk),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              fontWeight: FontWeight.w500,
              color: colors.textPrimary.withValues(alpha: 0.86),
            ),
          ),
        ),
      ],
    );
  }
}
