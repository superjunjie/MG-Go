import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/app_info.dart';
import '../../core/privacy.dart';
import '../../core/theme.dart';
import '../../models/app_exception.dart';
import '../../models/app_settings.dart';
import '../../state/app_controller.dart';
import '../widgets/common.dart';
import 'vehicle_picker_page.dart';

/// “我的”（4 Tab 之一）：账号与车辆、外观、隐私、充电与预约、车辆与数据、关于。
///
/// 视觉：LeapMore 浅色设计语言（雾蓝底 + 白卡 + 单一蓝色强调 + 墨色文字）；
/// 列表采用 iOS 设置分组风格——白卡分组、细分隔线从文字左缘缩进、
/// 行尾 chevron / switch，而不是卡片堆叠。深色为完整第二套，全部取 [AppColors]。
///
/// 保留全部既有能力：主题切换、隐私开关、刷新、导出/导入备份、清空二次确认、
/// 退出登录确认与关于声明；充电与预约仅作本机记录，不向车辆下发写操作。
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _exporting = false;

  Future<void> _refreshAll(AppController controller) async {
    if (controller.busy || controller.syncing) return;
    await controller.refreshAll(force: true);
  }

  Future<void> _handleLogout(AppController controller) async {
    if (controller.busy) return;
    final offline = controller.isLive && !controller.hasSession;
    final message = offline
        ? '当前为离线缓存模式，未登录 MG Live 账号。返回欢迎页后可重新登录或再次查看本地缓存；本地数据会保留。'
        : '退出后将清除本机保存的登录会话，并返回欢迎页。本地车辆缓存与能耗台账会保留，可离线查看或稍后重新登录。';
    final confirmed = await showAppConfirmDialog(
      context,
      title: '退出登录？',
      message: message,
      confirmLabel: '退出登录',
      danger: true,
      icon: Icons.logout_rounded,
    );
    if (!confirmed || !mounted) return;
    await controller.logout();
  }

  Future<void> _openChargeProfileSheet(AppController controller) async {
    if (controller.busy) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      barrierColor: Colors.black.withValues(alpha: 0.58),
      builder: (BuildContext sheetContext) =>
          _ChargeProfileSheet(controller: controller),
    );
    if (saved == true && mounted) {
      showAppSnackBar(context, '充电与预约设置已保存（仅本机记录）');
    }
  }

  Future<void> _exportBackup(AppController controller) async {
    if (_exporting || controller.busy) return;
    final confirmed = await showAppConfirmDialog(
      context,
      title: '导出本地备份',
      message: '备份包含原始接口响应、VIN 等敏感信息，但不包含登录会话、密码或 Token。\n\n'
          '请妥善保管导出的 JSON，不要上传到公开仓库或分享给他人。',
      confirmLabel: '继续导出',
      icon: Icons.file_download_outlined,
    );
    if (!confirmed || !mounted) return;
    setState(() => _exporting = true);
    try {
      final json = await controller.exportBackupJson();
      if (!mounted) return;
      setState(() => _exporting = false);
      await showDialog<void>(
        context: context,
        builder: (BuildContext dialogContext) =>
            _BackupExportDialog(json: json),
      );
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() => _exporting = false);
      final msg = controller.errorMessage ?? e.userMessage;
      controller.clearMessages();
      showAppSnackBar(context, msg, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _exporting = false);
      final msg = controller.errorMessage ?? '导出备份失败，请稍后重试。';
      controller.clearMessages();
      showAppSnackBar(context, msg, isError: true);
    }
  }

  Future<void> _openImportDialog(AppController controller) async {
    if (_exporting || controller.busy) return;
    final message = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => const _ImportBackupDialog(),
    );
    if (message == null || message.isEmpty || !mounted) return;
    showAppSnackBar(context, message, duration: const Duration(seconds: 4));
  }

  Future<void> _openClearDialog(AppController controller) async {
    if (_exporting || controller.busy) return;
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => const _ClearDataDialog(),
    );
    // 清空成功后 controller 会把 entered 置为 false 并设置 noticeMessage，
    // Shell 切回欢迎页并展示提示；这里不需要额外 SnackBar。
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final colors = AppColors.of(context);
    final offline = controller.isLive && !controller.hasSession;
    final privacy = controller.settings.privacyMode;
    final busy = controller.busy || controller.syncing;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return SafeArea(
      top: true,
      bottom: false,
      child: ListView(
        key: const Key('settings-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        // 主壳是悬浮玻璃胶囊导航（extendBody 覆盖内容），底部预留足够留白。
        padding: EdgeInsets.only(bottom: 130 + bottomInset),
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _buildHeader(colors),
                const _SectionLabel('账号与数据来源'),
                _buildAccountCard(controller, colors, offline),
                const _SectionLabel('外观'),
                _buildAppearanceGroup(controller, colors),
                const _SectionLabel('隐私'),
                _buildPrivacyGroup(controller, colors, privacy),
                const _SectionLabel('充电'),
                _buildChargingGroup(controller, colors),
                const _SectionLabel('车辆与数据'),
                _buildDataGroup(controller, colors, offline, busy),
                const _SectionLabel('关于'),
                _buildAboutGroup(colors),
                const SizedBox(height: 22),
                _buildFooter(colors),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 顶栏
  // ---------------------------------------------------------------------------

  Widget _buildHeader(AppColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 10, 0, 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  '我的',
                  style: TextStyle(
                    fontSize: 31,
                    fontWeight: FontWeight.w700,
                    height: 1.15,
                    letterSpacing: -0.8,
                    color: colors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '账号、车辆与本地数据',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: colors.textMuted,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          // 保留旧设置页顶栏的隐私快捷开关（眼睛图标）；刷新在“车辆与数据”分组内。
          const TopStatusIcons(showRefresh: false, showSettings: false),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 账号与车辆
  // ---------------------------------------------------------------------------

  Widget _buildAccountCard(
    AppController controller,
    AppColors colors,
    bool offline,
  ) {
    final privacy = controller.settings.privacyMode;
    final vehicle = controller.vehicle;
    final vehicles = controller.vehicles;
    final phone = controller.accountPhoneMasked;
    final String title;
    final String phoneLine;
    final String hint;
    final String note;
    final IconData noteIcon;
    final Color noteTone;
    final _TinyPill badge;
    if (offline) {
      title = '离线缓存模式';
      phoneLine = '未登录';
      hint = '仅展示本机历史缓存 · 不发起网络请求';
      badge = _TinyPill(
        label: '离线缓存',
        icon: Icons.cloud_off_rounded,
        foreground: colors.warningInk,
        background: colors.warningSurface,
      );
      note = '本机保留了上次同步的车辆与月度能耗台账；离线模式不会联网，重新登录后才能刷新。';
      noteIcon = Icons.cloud_off_rounded;
      noteTone = colors.warning;
    } else {
      title = 'MG 账号';
      phoneLine = phone ?? '—';
      hint = '只读同步 · 手机号已脱敏 · 会话保存在系统安全存储';
      badge = _TinyPill(
        label: '实时只读',
        icon: Icons.sensors_rounded,
        foreground: colors.successInk,
        background: colors.successSurface,
      );
      note = '通过 MG Live 只读接口同步车辆、车况与月度能耗；登录态保存在系统安全存储。'
          '退出登录不会删除本地缓存。';
      noteIcon = Icons.info_outline_rounded;
      noteTone = colors.accent;
    }
    final plate = vehicle?.plateNumber?.trim();
    final plateText = (plate == null || plate.isEmpty)
        ? '车牌未提供'
        : maskPlate(plate, privacy: privacy);
    final currentVehicleLabel =
        vehicle == null ? '尚未选择' : '${vehicle.displayName} · $plateText';
    return Container(
      key: const Key('account-card'),
      decoration: _cardDecoration(colors, radius: 22),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const MgGoMark(size: 52, showShadow: false),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: colors.ink,
                              height: 1.25,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        badge,
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      phoneLine,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                        height: 1.3,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      hint,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: colors.textMuted,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          Container(
            padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
            decoration: BoxDecoration(
              color: colors.cardHi,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(noteIcon, size: 15, color: noteTone),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    note,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.55,
                      fontWeight: FontWeight.w500,
                      color: colors.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          _IndentedDivider(colors, indent: 0),
          const SizedBox(height: 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _RowIcon(
                icon: Icons.directions_car_filled_rounded,
                color: colors.accent,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '当前车辆',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: colors.textMuted,
                              height: 1.3,
                            ),
                          ),
                        ),
                        if (vehicles.isNotEmpty)
                          TextButton.icon(
                            key: const Key('settings-switch-vehicle'),
                            onPressed: () => showVehiclePicker(context),
                            style: TextButton.styleFrom(
                              foregroundColor: colors.accent,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              minimumSize: const Size(0, 28),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              visualDensity: VisualDensity.compact,
                              textStyle: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            icon: Icon(
                              vehicles.length > 1
                                  ? Icons.swap_horiz_rounded
                                  : Icons.directions_car_outlined,
                              size: 16,
                            ),
                            label: Text(vehicles.length > 1 ? '切换车辆' : '车辆'),
                          ),
                      ],
                    ),
                    Text(
                      currentVehicleLabel,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: privacy ? colors.accent : colors.ink,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('logout-button'),
              onPressed:
                  controller.busy ? null : () => _handleLogout(controller),
              icon: const Icon(Icons.logout_rounded, size: 18),
              label: const Text('退出登录'),
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.dangerInk,
                backgroundColor: colors.dangerSurface,
                side: BorderSide(
                  color: colors.danger.withValues(alpha: 0.28),
                ),
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 外观
  // ---------------------------------------------------------------------------

  Widget _buildAppearanceGroup(AppController controller, AppColors colors) {
    final current = controller.settings.theme;
    final String description;
    switch (current) {
      case AppThemePreference.system:
        description = '当前跟随系统外观；系统切换深色 / 浅色时应用会自动同步。';
      case AppThemePreference.light:
        description = '当前固定为浅色外观（雾蓝底 + 白卡 + 蓝色强调）。';
      case AppThemePreference.dark:
        description = '当前固定为深色外观（夜蓝底 + 浅蓝强调色）。';
    }
    return _GroupCard(
      key: const Key('appearance-card'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                _RowIcon(icon: Icons.palette_outlined, color: colors.accent),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        '界面外观',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: colors.ink,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '跟随系统、浅色或深色，立即生效并保存在本机',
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
              ],
            ),
            const SizedBox(height: 12),
            _ThemeSegmented(
              selected: current,
              onChanged: (AppThemePreference v) {
                controller.setTheme(v);
              },
            ),
            const SizedBox(height: 9),
            Text(
              description,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.45,
                fontWeight: FontWeight.w500,
                color: colors.textFaint,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 隐私
  // ---------------------------------------------------------------------------

  Widget _buildPrivacyGroup(
    AppController controller,
    AppColors colors,
    bool privacy,
  ) {
    return _GroupCard(
      key: const Key('privacy-card'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                _RowIcon(
                  icon: privacy
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_outlined,
                  color: privacy ? colors.accent : colors.textMuted,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Text(
                            '隐私模式',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w600,
                              color: colors.ink,
                              height: 1.3,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _TinyPill(
                            label: privacy ? '已开启' : '已关闭',
                            foreground:
                                privacy ? colors.accent : colors.textMuted,
                            background: privacy
                                ? colors.accent.withValues(alpha: 0.12)
                                : colors.chipBackground,
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '对车牌、VIN、手机号与原始记录中的敏感字段脱敏显示；仅影响界面展示，不改变本地数据库与导出的备份。',
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.55,
                          fontWeight: FontWeight.w500,
                          color: colors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Switch(
                  key: const Key('privacy-switch'),
                  value: privacy,
                  onChanged: controller.busy
                      ? null
                      : (_) {
                          controller.togglePrivacy();
                        },
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 45, top: 4, right: 8),
              child: Text(
                '也可随时点右上角的眼睛图标一键切换。',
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
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 充电与预约（本机记录，只读展示）
  // ---------------------------------------------------------------------------

  Widget _buildChargingGroup(AppController controller, AppColors colors) {
    final settings = controller.settings;
    final scheduled = settings.scheduledChargeEnabled;
    final summaryStyle = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: colors.textMuted,
      height: 1.55,
      fontFeatures: kTabularFigures,
    );
    return _GroupCard(
      key: const Key('charge-profile-card'),
      child: Column(
        children: <Widget>[
          Material(
            key: const Key('charge-profile-row'),
            color: Colors.transparent,
            child: InkWell(
              onTap: controller.busy
                  ? null
                  : () => _openChargeProfileSheet(controller),
              splashFactory: NoSplash.splashFactory,
              highlightColor: Colors.transparent,
              hoverColor: Colors.transparent,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _RowIcon(
                      icon: Icons.ev_station_rounded,
                      color: colors.accent,
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            '充电与预约',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w600,
                              color: colors.ink,
                              height: 1.3,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '充电上限 ${settings.chargeLimitPercent}%',
                            style: summaryStyle,
                          ),
                          Text(
                            '充电电流 ${settings.chargeCurrentA}A',
                            style: summaryStyle,
                          ),
                          Text(
                            scheduled
                                ? '预约充电 已开启 · 每天 ${settings.scheduledChargeTime} 充至上限'
                                : '预约充电 已关闭',
                            style: summaryStyle,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Padding(
                      padding: const EdgeInsets.only(top: 7),
                      child: Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: colors.textFaint.withValues(alpha: 0.85),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          _IndentedDivider(colors),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.lock_outline_rounded,
                    size: 13,
                    color: colors.textFaint,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '仅本机记录，不会向车辆下发任何写操作。',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: colors.textFaint,
                      height: 1.45,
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

  // ---------------------------------------------------------------------------
  // 车辆与数据
  // ---------------------------------------------------------------------------

  Widget _buildDataGroup(
    AppController controller,
    AppColors colors,
    bool offline,
    bool busy,
  ) {
    final canRefresh = !busy && !offline;
    final canExport = !busy && !_exporting;
    final canImport = !busy && !_exporting;
    final canClear = !busy && !_exporting;
    final syncing = controller.syncing || controller.busy;
    final sourceLabel = offline ? '本机离线缓存' : 'MG Live 只读接口 + 本地缓存';
    return _GroupCard(
      key: const Key('data-card'),
      child: Column(
        children: <Widget>[
          _SettingRow(
            key: const Key('data-source-row'),
            icon: Icons.storage_rounded,
            iconColor: colors.textMuted,
            title: '数据来源',
            subtitle: sourceLabel,
            showChevron: false,
          ),
          _IndentedDivider(colors),
          _SettingRow(
            key: const Key('action-refresh'),
            icon: Icons.refresh_rounded,
            iconColor: colors.accent,
            title: '刷新全部数据',
            subtitle:
                offline ? '当前离线缓存模式，无法刷新；请返回欢迎页重新登录' : '重新同步车辆、车况与月度能耗（只读）',
            trailing: syncing ? _Spinner(color: colors.accent) : null,
            onTap: canRefresh ? () => _refreshAll(controller) : null,
          ),
          _IndentedDivider(colors),
          _SettingRow(
            key: const Key('action-export'),
            icon: Icons.file_download_outlined,
            iconColor: colors.accent,
            title: '导出备份',
            subtitle: '生成 JSON 备份（含原始响应与 VIN，不含会话 / 密码 / Token）',
            trailing: _exporting ? _Spinner(color: colors.accent) : null,
            onTap: canExport ? () => _exportBackup(controller) : null,
          ),
          _IndentedDivider(colors),
          _SettingRow(
            key: const Key('action-import'),
            icon: Icons.file_upload_outlined,
            iconColor: colors.accent,
            title: '导入备份',
            subtitle: '粘贴备份 JSON，按来源与业务键合并去重，损坏记录会跳过',
            onTap: canImport ? () => _openImportDialog(controller) : null,
          ),
          _IndentedDivider(colors),
          _SettingRow(
            key: const Key('action-clear'),
            icon: Icons.delete_outline_rounded,
            iconColor: colors.danger,
            title: '清空本地数据',
            titleColor: colors.danger,
            subtitle: '清除缓存、原始记录、外观 / 隐私设置与登录会话，不可恢复',
            onTap: canClear ? () => _openClearDialog(controller) : null,
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 关于
  // ---------------------------------------------------------------------------

  Widget _buildAboutGroup(AppColors colors) {
    return _GroupCard(
      key: const Key('about-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Row(
              children: <Widget>[
                const MgGoMark(size: 46, showShadow: false),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        AppInfo.name,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: colors.ink,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '版本 ${AppInfo.version}（build ${AppInfo.buildNumber}）',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textMuted,
                          height: 1.35,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                    ],
                  ),
                ),
                _TinyPill(
                  label: '只读',
                  icon: Icons.lock_outline_rounded,
                  foreground: colors.accent,
                  background: colors.accent.withValues(alpha: 0.12),
                ),
              ],
            ),
          ),
          _IndentedDivider(colors, indent: 16),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _AboutStatement(
                  icon: Icons.shield_outlined,
                  title: '只读声明',
                  body: AppInfo.readOnlyNotice,
                ),
                _AboutStatement(
                  icon: Icons.gavel_rounded,
                  title: '独立开发与免责声明',
                  body: '${AppInfo.protocolNotice} 真实登录存在登录态被挤下线、接口变更或失效等风险，'
                      '使用风险自担。请仅用于本人账号及本人授权车辆。',
                ),
                _AboutStatement(
                  icon: Icons.lock_outline_rounded,
                  title: '本地优先与隐私',
                  body: '不提供服务端，不上传任何数据。${AppInfo.privacyNotice}',
                ),
                _AboutStatement(
                  icon: Icons.menu_book_outlined,
                  title: '参考关系',
                  body: '界面视觉参考 LeapMore 设计语言，代码与实现独立；未复制其代码、样式、图标或图片素材，'
                      '与 LeapMore 作者无关联。',
                ),
                _AboutStatement(
                  icon: Icons.build_circle_outlined,
                  title: '协议可能失效',
                  body: '所有接口均为只读；若官方调整接口、签名或登录策略，实时同步可能失败。'
                      '届时仍可查看本地缓存，不会进行任何控车或写操作。',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(AppColors colors) {
    return Column(
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(
              Icons.lock_outline_rounded,
              size: 12,
              color: colors.textFaint,
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                '${AppInfo.name} · 版本 ${AppInfo.version} · 无服务端 · 不上传数据',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                  color: colors.textFaint,
                  height: 1.4,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          '独立开发个人项目，与上汽 MG / 斑马智行无任何关联或背书。'
          '真实登录使用非公开接口，可能随时变更或失效。',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 10.5,
            height: 1.55,
            fontWeight: FontWeight.w500,
            color: colors.textFaint,
          ),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// 本地通用小组件（“我的”页专用，避免与其它作用域耦合）
// -----------------------------------------------------------------------------

/// 卡片轻双层阴影（与统计/记录页的白卡语言一致）。
BoxDecoration _cardDecoration(AppColors colors, {double radius = 20}) {
  final dark = colors.brightness == Brightness.dark;
  return BoxDecoration(
    color: colors.card,
    borderRadius: BorderRadius.circular(radius),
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
  );
}

BoxDecoration _dialogDecoration(AppColors colors) {
  final dark = colors.brightness == Brightness.dark;
  return BoxDecoration(
    color: colors.panel,
    borderRadius: BorderRadius.circular(26),
    border: dark ? Border.all(color: colors.cardBorder) : null,
    boxShadow: <BoxShadow>[
      BoxShadow(
        color: Colors.black.withValues(alpha: dark ? 0.45 : 0.18),
        blurRadius: 40,
        spreadRadius: -8,
        offset: const Offset(0, 18),
      ),
    ],
  );
}

/// 分组小标题：13px 灰、无背景、不抢视线（LeapMore“我的”页语言）。
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 18, 6, 8),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
          color: colors.textMuted,
          height: 1.3,
        ),
      ),
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      decoration: _cardDecoration(colors, radius: 20),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _IndentedDivider extends StatelessWidget {
  const _IndentedDivider(this.colors, {this.indent = 59});

  final AppColors colors;
  final double indent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: indent),
      child: Divider(
        height: 1,
        thickness: 1,
        color: colors.cardBorder.withValues(alpha: 0.7),
      ),
    );
  }
}

class _RowIcon extends StatelessWidget {
  const _RowIcon({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = colors.brightness == Brightness.dark;
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: color.withValues(alpha: dark ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(icon, size: 18, color: color),
    );
  }
}

class _TinyPill extends StatelessWidget {
  const _TinyPill({
    required this.label,
    required this.foreground,
    required this.background,
    this.icon,
  });

  final String label;
  final Color foreground;
  final Color background;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 11, color: foreground),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: foreground,
              height: 1.2,
              letterSpacing: 0.1,
            ),
          ),
        ],
      ),
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 18,
      height: 18,
      child: CircularProgressIndicator(strokeWidth: 2, color: color),
    );
  }
}

class _ThemeChoice {
  const _ThemeChoice(this.value, this.label, this.icon);

  final AppThemePreference value;
  final String label;
  final IconData icon;
}

/// 分段控件：浅灰轨道 + 白色凸起选中片（LeapMore 语言，不用实心胶囊）。
class _ThemeSegmented extends StatelessWidget {
  const _ThemeSegmented({required this.selected, required this.onChanged});

  final AppThemePreference selected;
  final ValueChanged<AppThemePreference> onChanged;

  static const List<_ThemeChoice> _choices = <_ThemeChoice>[
    _ThemeChoice(
      AppThemePreference.system,
      '跟随系统',
      Icons.brightness_auto_rounded,
    ),
    _ThemeChoice(AppThemePreference.light, '浅色', Icons.light_mode_outlined),
    _ThemeChoice(AppThemePreference.dark, '深色', Icons.dark_mode_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = colors.brightness == Brightness.dark;
    return Container(
      key: const Key('theme-segments'),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: dark ? colors.backgroundDeep : colors.cardHi,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: <Widget>[
          for (final choice in _choices)
            Expanded(
              child: Semantics(
                button: true,
                selected: selected == choice.value,
                label: '外观：${choice.label}',
                child: GestureDetector(
                  key: Key('theme-option-${choice.value.name}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(choice.value),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(
                      vertical: 9,
                      horizontal: 4,
                    ),
                    decoration: BoxDecoration(
                      color: selected == choice.value
                          ? (dark ? colors.cardHi : colors.card)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(11),
                      boxShadow: selected == choice.value
                          ? <BoxShadow>[
                              BoxShadow(
                                color: dark
                                    ? Colors.black.withValues(alpha: 0.28)
                                    : const Color(0x14253D57),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ]
                          : null,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Icon(
                          choice.icon,
                          size: 15,
                          color: selected == choice.value
                              ? colors.accentStrong
                              : colors.textMuted,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            choice.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: selected == choice.value
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: selected == choice.value
                                  ? colors.ink
                                  : colors.textMuted,
                              height: 1.2,
                            ),
                          ),
                        ),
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
}

/// iOS 设置风格行：图标 + 标题/副标题 + 行尾 chevron / switch / spinner。
class _SettingRow extends StatelessWidget {
  const _SettingRow({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    this.subtitle,
    this.titleColor,
    this.trailing,
    this.onTap,
    this.showChevron = true,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final Color? titleColor;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final informational = onTap == null && !showChevron;
    final enabled = onTap != null || informational;
    final Widget row = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
          child: Row(
            children: <Widget>[
              _RowIcon(icon: icon, color: iconColor),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: titleColor ?? colors.ink,
                        height: 1.3,
                      ),
                    ),
                    if (subtitle != null) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: colors.textMuted,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (trailing != null)
                trailing!
              else if (showChevron)
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: colors.textFaint.withValues(alpha: 0.85),
                ),
            ],
          ),
        ),
      ),
    );
    return Opacity(opacity: enabled ? 1 : 0.5, child: row);
  }
}

class _AboutStatement extends StatelessWidget {
  const _AboutStatement({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 15, color: colors.textMuted),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  body,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.62,
                    fontWeight: FontWeight.w500,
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

// -----------------------------------------------------------------------------
// 弹窗
// -----------------------------------------------------------------------------

class _DialogIconTile extends StatelessWidget {
  const _DialogIconTile({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Icon(icon, size: 21, color: color),
    );
  }
}

class _DialogCloseButton extends StatelessWidget {
  const _DialogCloseButton({this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return IconButton(
      tooltip: '关闭',
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: colors.cardHi,
        minimumSize: const Size(36, 36),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(Icons.close_rounded, size: 18, color: colors.textMuted),
    );
  }
}

/// 导出备份结果弹窗：可滚动预览 JSON，支持复制到剪贴板。
class _BackupExportDialog extends StatefulWidget {
  const _BackupExportDialog({required this.json});

  final String json;

  @override
  State<_BackupExportDialog> createState() => _BackupExportDialogState();
}

class _BackupExportDialogState extends State<_BackupExportDialog> {
  bool _copied = false;
  String? _copyError;

  int? get _recordCount {
    try {
      final dynamic decoded = jsonDecode(widget.json);
      if (decoded is Map && decoded['records'] is List) {
        return (decoded['records'] as List<dynamic>).length;
      }
    } catch (_) {
      // 仅用于展示统计，解析失败不影响导出结果。
    }
    return null;
  }

  Future<void> _copy() async {
    setState(() => _copyError = null);
    try {
      await Clipboard.setData(ClipboardData(text: widget.json));
      if (!mounted) return;
      setState(() => _copied = true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _copyError = '复制失败，请长按上方文本手动全选复制。';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.78;
    final count = _recordCount;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Container(
        constraints: BoxConstraints(maxWidth: 520, maxHeight: maxHeight),
        decoration: _dialogDecoration(colors),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                _DialogIconTile(
                  icon: Icons.file_download_done_rounded,
                  color: colors.accent,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        '备份已生成',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: colors.ink,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        count == null
                            ? '共 ${widget.json.length} 字符的 JSON'
                            : '共 $count 条原始记录 · ${widget.json.length} 字符',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: colors.textMuted,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                    ],
                  ),
                ),
                _DialogCloseButton(
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
              decoration: BoxDecoration(
                color: colors.warningSurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: colors.warning.withValues(alpha: 0.28),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.warning_amber_rounded,
                      size: 15,
                      color: colors.warningInk,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      '备份包含原始接口响应与 VIN 等敏感信息，不含登录会话、密码或 Token。请妥善保管，勿上传公开仓库或分享给他人。',
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.5,
                        fontWeight: FontWeight.w500,
                        color: colors.warningInk,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Flexible(
              child: Container(
                decoration: BoxDecoration(
                  color: colors.cardHi,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: colors.cardBorder),
                ),
                clipBehavior: Clip.antiAlias,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: SelectableText(
                    widget.json,
                    key: const Key('backup-json-preview'),
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontFamilyFallback: const <String>[
                        'Menlo',
                        'Courier New',
                      ],
                      fontSize: 10.5,
                      height: 1.5,
                      color: colors.textMuted,
                    ),
                  ),
                ),
              ),
            ),
            if (_copyError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _copyError!,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: colors.danger,
                  ),
                ),
              )
            else if (_copied)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.check_circle_rounded,
                      size: 14,
                      color: colors.success,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        '已复制到剪贴板，请妥善保管。',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: colors.successInk,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text('关闭'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    key: const Key('copy-backup-button'),
                    onPressed: _copy,
                    icon: Icon(
                      _copied ? Icons.check_rounded : Icons.copy_rounded,
                      size: 17,
                    ),
                    label: Text(_copied ? '已复制' : '复制到剪贴板'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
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

/// 导入备份弹窗：粘贴 JSON → controller.importBackupJson → 成功收起 / 失败内联提示。
class _ImportBackupDialog extends StatefulWidget {
  const _ImportBackupDialog();

  @override
  State<_ImportBackupDialog> createState() => _ImportBackupDialogState();
}

class _ImportBackupDialogState extends State<_ImportBackupDialog> {
  final TextEditingController _textController = TextEditingController();
  bool _importing = false;
  bool _pasting = false;
  String? _error;

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    if (_importing || _pasting) return;
    setState(() {
      _pasting = true;
      _error = null;
    });
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (!mounted) return;
      final text = data?.text;
      setState(() => _pasting = false);
      if (text == null || text.trim().isEmpty) {
        setState(() => _error = '剪贴板中没有可导入的文本。');
        return;
      }
      _textController.text = text;
      _textController.selection = TextSelection.collapsed(offset: text.length);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _pasting = false;
        _error = '读取剪贴板失败，请长按输入框手动粘贴。';
      });
    }
  }

  Future<void> _import() async {
    if (_importing) return;
    final controller = context.read<AppController>();
    final text = _textController.text.trim();
    if (text.isEmpty) {
      setState(() => _error = '请先粘贴备份 JSON 文本。');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _importing = true;
      _error = null;
    });
    String? failure;
    String? success;
    try {
      final ok = await controller.importBackupJson(text);
      if (ok) {
        success = controller.noticeMessage ?? '备份导入成功，已合并到本地台账。';
        controller.clearMessages();
      } else {
        failure = controller.errorMessage ?? '导入失败，请检查备份格式与内容。';
        controller.clearMessages();
      }
    } on AppException catch (e) {
      failure = e.userMessage;
      controller.clearMessages();
    } catch (_) {
      failure = controller.errorMessage ?? '导入失败，请稍后重试。';
      controller.clearMessages();
    }
    if (!mounted) return;
    if (success != null) {
      Navigator.of(context).pop<String>(success);
      return;
    }
    setState(() {
      _importing = false;
      _error = failure ?? '导入失败，请稍后重试。';
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.84;
    return AnimatedPadding(
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: Container(
          constraints: BoxConstraints(maxWidth: 520, maxHeight: maxHeight),
          decoration: _dialogDecoration(colors),
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    _DialogIconTile(
                      icon: Icons.file_upload_outlined,
                      color: colors.accent,
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            '导入备份',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: colors.ink,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '按 (source, bizKey) 合并去重，不覆盖登录会话',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: colors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _DialogCloseButton(
                      onPressed:
                          _importing ? null : () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  '粘贴 MG Go 导出的备份 JSON。损坏的记录会被跳过；备份中的外观与隐私设置也会一并应用。',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.55,
                    fontWeight: FontWeight.w500,
                    color: colors.textMuted,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('import-json-field'),
                  controller: _textController,
                  enabled: !_importing,
                  minLines: 7,
                  maxLines: 10,
                  keyboardType: TextInputType.multiline,
                  autocorrect: false,
                  enableSuggestions: false,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontFamilyFallback: const <String>['Menlo', 'Courier New'],
                    fontSize: 11.5,
                    height: 1.5,
                    color: colors.textPrimary,
                  ),
                  decoration: const InputDecoration(
                    hintText: '在此粘贴备份 JSON（以 {"format":"mg-go-backup",… 开头）',
                    hintMaxLines: 3,
                    alignLabelWithHint: true,
                    contentPadding: EdgeInsets.all(12),
                  ),
                  onChanged: (_) {
                    if (_error != null) {
                      setState(() => _error = null);
                    }
                  },
                ),
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    TextButton.icon(
                      key: const Key('paste-backup-button'),
                      onPressed: _importing || _pasting ? null : _paste,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        minimumSize: const Size(0, 34),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      icon: _pasting
                          ? SizedBox(
                              width: 13,
                              height: 13,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.8,
                                color: colors.accent,
                              ),
                            )
                          : const Icon(Icons.content_paste_rounded, size: 15),
                      label: const Text('从剪贴板粘贴'),
                    ),
                    const Spacer(),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _textController,
                      builder:
                          (BuildContext context, TextEditingValue value, _) {
                        return Text(
                          '${value.text.length} 字符',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: colors.textFaint,
                            fontFeatures: kTabularFigures,
                          ),
                        );
                      },
                    ),
                  ],
                ),
                if (_error != null)
                  Container(
                    key: const Key('import-error'),
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
                    decoration: BoxDecoration(
                      color: colors.dangerSurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: colors.danger.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            Icons.error_outline_rounded,
                            size: 16,
                            color: colors.dangerInk,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            _error!,
                            style: TextStyle(
                              fontSize: 12,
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
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _importing
                            ? null
                            : () => Navigator.of(context).pop(),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text('取消'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        key: const Key('import-confirm-button'),
                        onPressed: _importing ? null : _import,
                        icon: _importing
                            ? SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: colors.textMuted,
                                ),
                              )
                            : const Icon(Icons.merge_rounded, size: 17),
                        label: Text(_importing ? '正在导入…' : '导入并合并'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 清空本地数据二次确认弹窗：必须勾选「我已知晓」才能确认。
class _ClearDataDialog extends StatefulWidget {
  const _ClearDataDialog();

  @override
  State<_ClearDataDialog> createState() => _ClearDataDialogState();
}

class _ClearDataDialogState extends State<_ClearDataDialog> {
  bool _ack = false;
  bool _clearing = false;
  String? _error;

  Future<void> _clear() async {
    if (!_ack || _clearing) return;
    final controller = context.read<AppController>();
    setState(() {
      _clearing = true;
      _error = null;
    });
    try {
      await controller.clearLocalData();
      if (!mounted) return;
      if (!controller.entered) {
        Navigator.of(context).pop(true);
        return;
      }
      final message = controller.errorMessage ?? '清空失败，请稍后重试。';
      controller.clearMessages();
      setState(() {
        _clearing = false;
        _error = message;
      });
    } catch (e) {
      if (!mounted) return;
      final message = e is AppException
          ? e.userMessage
          : (controller.errorMessage ?? '清空失败，请稍后重试。');
      controller.clearMessages();
      setState(() {
        _clearing = false;
        _error = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 440),
        decoration: _dialogDecoration(colors),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  _DialogIconTile(
                    icon: Icons.delete_forever_rounded,
                    color: colors.danger,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      '清空本地数据？',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: colors.ink,
                        height: 1.25,
                      ),
                    ),
                  ),
                  _DialogCloseButton(
                    onPressed:
                        _clearing ? null : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
                decoration: BoxDecoration(
                  color: colors.dangerSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: colors.danger.withValues(alpha: 0.3),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 16,
                          color: colors.dangerInk,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '此操作不可恢复',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: colors.dangerInk,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '将清除本地缓存、原始记录、车况与能耗快照、外观/隐私/充电设置以及登录会话；'
                      '完成后返回欢迎页，需要重新登录并同步数据。',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.6,
                        fontWeight: FontWeight.w500,
                        color: colors.textPrimary.withValues(alpha: 0.88),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Material(
                color: Colors.transparent,
                child: CheckboxListTile(
                  key: const Key('clear-ack'),
                  value: _ack,
                  onChanged: _clearing
                      ? null
                      : (bool? value) => setState(() => _ack = value ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  activeColor: colors.danger,
                  checkColor: Colors.white,
                  title: Text(
                    '我已知晓：清空后无法恢复，需要重新同步',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                      height: 1.4,
                    ),
                  ),
                ),
              ),
              if (_error != null)
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
                  decoration: BoxDecoration(
                    color: colors.dangerSurface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: colors.danger.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      fontWeight: FontWeight.w600,
                      color: colors.dangerInk,
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _clearing
                          ? null
                          : () => Navigator.of(context).pop(false),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      key: const Key('clear-confirm-button'),
                      onPressed: _ack && !_clearing ? _clear : null,
                      icon: _clearing
                          ? SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: colors.textMuted,
                              ),
                            )
                          : const Icon(Icons.delete_forever_rounded, size: 17),
                      label: Text(_clearing ? '正在清空…' : '确认清空'),
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.danger,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: colors.cardHi,
                        disabledForegroundColor: colors.textFaint,
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 充电与预约编辑弹层
// -----------------------------------------------------------------------------

/// 充电与预约底部编辑弹层：仅修改本机记录，不会向车辆下发任何写操作。
///
/// 保存时统一调用 [AppController.setChargingProfile]；关闭 / 取消不落盘。
class _ChargeProfileSheet extends StatefulWidget {
  const _ChargeProfileSheet({required this.controller});

  final AppController controller;

  @override
  State<_ChargeProfileSheet> createState() => _ChargeProfileSheetState();
}

class _ChargeProfileSheetState extends State<_ChargeProfileSheet> {
  static const List<int> _currentOptions = <int>[8, 10, 13, 16, 32];
  static const List<int> _limitPresets = <int>[80, 90, 100];

  late int _limit;
  late int _currentA;
  late bool _scheduled;
  late String _time;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final settings = widget.controller.settings;
    _limit = settings.chargeLimitPercent.clamp(50, 100).toInt();
    _currentA = _currentOptions.contains(settings.chargeCurrentA)
        ? settings.chargeCurrentA
        : 32;
    _scheduled = settings.scheduledChargeEnabled;
    _time = _normalizeTime(settings.scheduledChargeTime);
  }

  static String _twoDigits(int value) => value.toString().padLeft(2, '0');

  static String _normalizeTime(String raw) {
    final match = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(raw.trim());
    if (match == null) return '23:00';
    return '${match.group(1)}:${match.group(2)}';
  }

  int get _minutes {
    final parts = _time.split(':');
    return int.parse(parts[0]) * 60 + int.parse(parts[1]);
  }

  void _stepTime(int deltaMinutes) {
    if (_saving) return;
    const int dayMinutes = 24 * 60;
    final int next = (_minutes + deltaMinutes) % dayMinutes;
    setState(() {
      _time = '${_twoDigits(next ~/ 60)}:${_twoDigits(next % 60)}';
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    await widget.controller.setChargingProfile(
      limitPercent: _limit,
      currentA: _currentA,
      scheduledEnabled: _scheduled,
      scheduledTime: _time,
    );
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  TextStyle _scaleStyle(AppColors colors) => TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
        color: colors.textFaint,
        fontFeatures: kTabularFigures,
      );

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = colors.brightness == Brightness.dark;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.92;
    final scheduledSummary = _scheduled ? '每天 $_time 开始，充至上限' : '已关闭，不记录预约充电';
    return AnimatedPadding(
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        key: const Key('charge-profile-sheet'),
        constraints: BoxConstraints(maxHeight: maxHeight),
        decoration: BoxDecoration(
          color: colors.panel,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border.all(color: colors.cardBorder),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.45 : 0.24),
              blurRadius: 32,
              offset: const Offset(0, -8),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.only(bottom: 6),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.textFaint.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _DialogIconTile(
                      icon: Icons.ev_station_rounded,
                      color: colors.accent,
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            '充电与预约',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: colors.ink,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '仅本机记录 · 不会向车辆下发任何写操作',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: colors.textMuted,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const Key('charge-profile-close'),
                      tooltip: '关闭',
                      onPressed: _saving
                          ? null
                          : () => Navigator.of(context).pop(false),
                      style: IconButton.styleFrom(
                        backgroundColor: colors.cardHi,
                        minimumSize: const Size(36, 36),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _ChargeFieldHeader(label: '充电上限', value: '$_limit%'),
                const SizedBox(height: 2),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    activeTrackColor: colors.accent,
                    inactiveTrackColor: colors.accent.withValues(
                      alpha: dark ? 0.22 : 0.14,
                    ),
                    thumbColor: colors.accent,
                    overlayColor: colors.accent.withValues(alpha: 0.12),
                    trackHeight: 4,
                    activeTickMarkColor: Colors.transparent,
                    inactiveTickMarkColor: Colors.transparent,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 10,
                    ),
                  ),
                  child: Slider(
                    key: const Key('charge-limit-slider'),
                    value: _limit.toDouble(),
                    min: 50,
                    max: 100,
                    divisions: 10,
                    label: '$_limit%',
                    onChanged: _saving
                        ? null
                        : (double value) =>
                            setState(() => _limit = value.round()),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: <Widget>[
                      Text('50%', style: _scaleStyle(colors)),
                      const Spacer(),
                      Text('100%', style: _scaleStyle(colors)),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final preset in _limitPresets)
                      _ChargeChoice(
                        key: Key('charge-limit-option-$preset'),
                        label: '$preset%',
                        selected: _limit == preset,
                        onTap: _saving
                            ? null
                            : () => setState(() => _limit = preset),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                _ChargeFieldHeader(label: '充电电流', value: '${_currentA}A'),
                const SizedBox(height: 9),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final option in _currentOptions)
                      _ChargeChoice(
                        key: Key('charge-current-option-$option'),
                        label: '${option}A',
                        selected: _currentA == option,
                        onTap: _saving
                            ? null
                            : () => setState(() => _currentA = option),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                Container(
                  decoration: BoxDecoration(
                    color: colors.cardHi,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  padding: const EdgeInsets.fromLTRB(12, 8, 6, 10),
                  child: Column(
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Icon(
                            Icons.schedule_rounded,
                            size: 19,
                            color:
                                _scheduled ? colors.accent : colors.textMuted,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  '预约充电',
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                    color: colors.ink,
                                    height: 1.3,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  scheduledSummary,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: colors.textMuted,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            key: const Key('charge-schedule-switch'),
                            value: _scheduled,
                            onChanged: _saving
                                ? null
                                : (bool value) =>
                                    setState(() => _scheduled = value),
                          ),
                        ],
                      ),
                      if (_scheduled) ...<Widget>[
                        Padding(
                          padding: const EdgeInsets.only(right: 6, top: 2),
                          child: Divider(
                            height: 1,
                            thickness: 1,
                            color: colors.cardBorder.withValues(alpha: 0.7),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: <Widget>[
                            const SizedBox(width: 2),
                            Icon(
                              Icons.bedtime_outlined,
                              size: 17,
                              color: colors.textMuted,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Text(
                                    '开始时间',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: colors.textPrimary,
                                      height: 1.3,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '按 30 分钟调整',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w500,
                                      color: colors.textFaint,
                                      height: 1.35,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            _TimeStepButton(
                              key: const Key('charge-time-minus'),
                              icon: Icons.remove_rounded,
                              onTap: _saving ? null : () => _stepTime(-30),
                            ),
                            const SizedBox(width: 10),
                            SizedBox(
                              width: 54,
                              child: Text(
                                _time,
                                key: const Key('charge-time-value'),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: colors.ink,
                                  height: 1.2,
                                  fontFeatures: kTabularFigures,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            _TimeStepButton(
                              key: const Key('charge-time-plus'),
                              icon: Icons.add_rounded,
                              onTap: _saving ? null : () => _stepTime(30),
                            ),
                            const SizedBox(width: 6),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
                  decoration: BoxDecoration(
                    color: colors.accent.withValues(alpha: dark ? 0.14 : 0.07),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Icon(
                          Icons.lock_outline_rounded,
                          size: 14,
                          color: colors.accent,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          '仅本机记录，不会向车辆下发任何写操作；不会改变车辆实际充电行为。',
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.5,
                            fontWeight: FontWeight.w500,
                            color: colors.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton(
                        key: const Key('charge-profile-cancel'),
                        onPressed: _saving
                            ? null
                            : () => Navigator.of(context).pop(false),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text('取消'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        key: const Key('charge-profile-save'),
                        onPressed: _saving ? null : _save,
                        icon: _saving
                            ? SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: colors.textMuted,
                                ),
                              )
                            : const Icon(Icons.check_rounded, size: 18),
                        label: Text(_saving ? '正在保存…' : '保存'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChargeFieldHeader extends StatelessWidget {
  const _ChargeFieldHeader({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Row(
      children: <Widget>[
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: colors.ink,
            height: 1.3,
          ),
        ),
        const Spacer(),
        Text(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: colors.accent,
            height: 1.2,
            fontFeatures: kTabularFigures,
          ),
        ),
      ],
    );
  }
}

class _ChargeChoice extends StatelessWidget {
  const _ChargeChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = colors.brightness == Brightness.dark;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? (dark
                ? colors.accent.withValues(alpha: 0.22)
                : colors.accent.withValues(alpha: 0.10))
            : colors.cardHi,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected
                ? colors.accent.withValues(alpha: 0.55)
                : colors.cardBorder,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected ? colors.accent : colors.textMuted,
                height: 1.2,
                fontFeatures: kTabularFigures,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TimeStepButton extends StatelessWidget {
  const _TimeStepButton({
    super.key,
    required this.icon,
    required this.onTap,
  });

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Material(
      color: colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: colors.cardBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        child: SizedBox(
          width: 38,
          height: 34,
          child: Icon(
            icon,
            size: 18,
            color: onTap == null ? colors.textFaint : colors.accent,
          ),
        ),
      ),
    );
  }
}
