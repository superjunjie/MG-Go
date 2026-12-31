import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../core/privacy.dart';
import '../../core/theme.dart';
import '../../models/app_exception.dart';
import '../../models/raw_record.dart';
import '../../models/sync_step.dart';
import '../../state/app_controller.dart';
import '../widgets/common.dart' show showAppSnackBar;
import '../widgets/energy_widgets.dart';

/// 记录页（4 Tab 之一）：同步步骤 + 本地原始记录（脱敏查看）。
///
/// - 列表按抓取时间倒序；source 徽标、bizKey 截短、VIN 按隐私模式脱敏；
/// - 点击任意记录弹出等宽 JSON 详情（经 [sanitizePayloadForDisplay]）；
/// - 凭据字段（token / 签名 / 密码等）无论隐私模式开关都始终隐藏；
/// - 视觉为 LeapMore 浅色语言：近白底 + 纯白卡 + 墨色文字 + pastel 图标块。
class RecordsPage extends StatelessWidget {
  const RecordsPage({super.key});

  Future<void> _handleRefresh(
    BuildContext context,
    AppController controller,
  ) async {
    if (controller.busy || controller.syncing) return;
    try {
      await controller.refreshAll(force: true);
    } catch (error) {
      if (!context.mounted) return;
      final String message =
          error is AppException ? error.userMessage : '刷新未完成，请稍后重试。';
      showAppSnackBar(context, message, isError: true);
    }
  }

  Future<void> _handleTogglePrivacy(
    BuildContext context,
    AppController controller,
  ) async {
    try {
      await controller.togglePrivacy();
    } catch (error) {
      if (!context.mounted) return;
      final String message =
          error is AppException ? error.userMessage : '切换隐私模式失败，请稍后重试。';
      showAppSnackBar(context, message, isError: true);
    }
  }

  Future<void> _openRecord(
    BuildContext context,
    RawRecord record,
    bool privacyMode,
  ) async {
    final String sanitized = sanitizePayloadForDisplay(
      record.payload,
      privacy: privacyMode,
    );
    final AppColors colors = AppColors.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: colors.panel,
      builder: (BuildContext sheetContext) => _RecordDetailSheet(
        record: record,
        sanitizedJson: sanitized,
        privacyMode: privacyMode,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final AppController controller = context.watch<AppController>();
    final bool privacyMode = controller.settings.privacyMode;
    final bool demo = controller.isDemo;
    final bool busy = controller.syncing || controller.busy;
    final List<RawRecord> records = <RawRecord>[...controller.records]
      ..sort((RawRecord a, RawRecord b) {
        final int byTime = b.fetchedAt.compareTo(a.fetchedAt);
        if (byTime != 0) return byTime;
        return b.source.compareTo(a.source);
      });
    final List<SyncStep> steps = controller.syncSteps;

    return _RecordsSurface(
      child: SafeArea(
        top: true,
        bottom: false,
        child: RefreshIndicator(
          color: colors.accent,
          backgroundColor: colors.card,
          onRefresh: () => _handleRefresh(context, controller),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: <Widget>[
              SliverToBoxAdapter(
                child: _RecordsHeader(
                  privacyMode: privacyMode,
                  busy: busy,
                  onRefresh: () => _handleRefresh(context, controller),
                  onPrivacy: () => _handleTogglePrivacy(context, controller),
                  onSettings: () => controller.selectTab(3),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                sliver: SliverToBoxAdapter(
                  child: _SyncStepsCard(
                    steps: steps,
                    isDemo: demo,
                    busy: busy,
                    syncing: controller.syncing,
                    onRetry:
                        busy ? null : () => _handleRefresh(context, controller),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
                sliver: SliverToBoxAdapter(
                  child: _GroupTitle(
                    title: '原始记录',
                    note: records.isEmpty
                        ? (privacyMode ? '仅存于本机 · 隐私模式开启' : '仅存于本机')
                        : '共 ${records.length} 条 · 按时间倒序',
                  ),
                ),
              ),
              if (records.isEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
                  sliver: SliverToBoxAdapter(
                    child: EnergyEmptyCard(
                      title: '还没有本地记录，刷新一次试试',
                      message:
                          '同步或刷新后，接口原始响应会保存在本机应用私有数据库；界面按隐私模式脱敏展示，token、签名、密码等凭据字段始终隐藏。',
                      icon: Icons.inventory_2_outlined,
                      actionLabel: busy ? '正在刷新…' : '刷新一次',
                      onAction: busy
                          ? null
                          : () => _handleRefresh(context, controller),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                  // 原始记录通常只有几条到几十条：整列构建，滚动回看时卡片不重建闪烁。
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        for (var index = 0; index < records.length; index++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _RecordCard(
                              key: ValueKey<String>('records-item-$index'),
                              record: records[index],
                              privacyMode: privacyMode,
                              onTap: () => _openRecord(
                                context,
                                records[index],
                                privacyMode,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 132),
                sliver: SliverToBoxAdapter(
                  child: _RecordsFooter(
                    privacyMode: privacyMode,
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

// -----------------------------------------------------------------------------
// 顶栏：大标题「记录」+ 圆形图标按钮（刷新 / 隐私 / 设置）
// -----------------------------------------------------------------------------

class _RecordsHeader extends StatelessWidget {
  const _RecordsHeader({
    required this.privacyMode,
    required this.busy,
    required this.onRefresh,
    required this.onPrivacy,
    required this.onSettings,
  });

  final bool privacyMode;
  final bool busy;
  final VoidCallback onRefresh;
  final VoidCallback onPrivacy;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Text(
                '记录',
                style: TextStyle(
                  color: colors.ink,
                  fontSize: 37,
                  fontWeight: FontWeight.w800,
                  height: 1.08,
                  letterSpacing: -1.3,
                ),
              ),
              const Spacer(),
              EnergyTopButton(
                icon: Icons.refresh_rounded,
                tooltip: busy ? '正在刷新…' : '刷新同步',
                busy: busy,
                onPressed: busy ? null : onRefresh,
              ),
              const SizedBox(width: 8),
              EnergyTopButton(
                icon: privacyMode
                    ? Icons.visibility_off_rounded
                    : Icons.visibility_rounded,
                tooltip: privacyMode ? '关闭隐私模式' : '开启隐私模式',
                active: privacyMode,
                onPressed: onPrivacy,
              ),
              const SizedBox(width: 8),
              EnergyTopButton(
                icon: Icons.settings_outlined,
                tooltip: '设置',
                onPressed: onSettings,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '本地原始响应 · 仅存于本机',
            style: TextStyle(
              color: colors.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w500,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 同步步骤
// -----------------------------------------------------------------------------

class _SyncStepsCard extends StatelessWidget {
  const _SyncStepsCard({
    required this.steps,
    required this.isDemo,
    required this.busy,
    required this.syncing,
    required this.onRetry,
  });

  final List<SyncStep> steps;
  final bool isDemo;
  final bool busy;
  final bool syncing;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final int total = steps.length;
    final int done =
        steps.where((SyncStep s) => s.state == SyncStepState.done).length;
    final int skipped =
        steps.where((SyncStep s) => s.state == SyncStepState.skipped).length;
    final int failed =
        steps.where((SyncStep s) => s.state == SyncStepState.failed).length;
    int? runningIndex;
    for (var i = 0; i < steps.length; i++) {
      if (steps[i].state == SyncStepState.running) {
        runningIndex = i;
        break;
      }
    }
    final bool running = runningIndex != null || syncing;
    final String note;
    if (total == 0) {
      note = '暂无步骤';
    } else if (running) {
      note = runningIndex != null
          ? '正在同步 · 第 ${runningIndex + 1}/$total 步'
          : '正在同步…';
    } else if (failed > 0) {
      note = '完成 ${done + skipped}/$total · 失败 $failed';
    } else if (done + skipped == total) {
      note = '全部完成 · $total/$total';
    } else {
      note = '已完成 ${done + skipped}/$total';
    }

    double? progress;
    if (total > 0 && running) {
      final double completed = (done + skipped).toDouble();
      final double partial = runningIndex != null ? 0.5 : 0.0;
      progress = ((completed + partial) / total).clamp(0.0, 1.0).toDouble();
    }
    final bool showNote = running || failed == 0;
    final bool showRetry = failed > 0 && !running && onRetry != null;

    return EnergyCard(
      radius: 22,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const _PastelIcon(
                icon: Icons.sync_rounded,
                tone: _PastelTone.blue,
                size: 28,
                iconSize: 15,
              ),
              const SizedBox(width: 8),
              Text(
                '同步步骤',
                style: TextStyle(
                  color: colors.ink,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  height: 1.25,
                ),
              ),
              if (showRetry) ...<Widget>[
                const SizedBox(width: 8),
                const Spacer(),
                _RetryButton(label: '重试同步', onTap: onRetry!),
              ] else if (showNote) ...<Widget>[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    note,
                    textAlign: TextAlign.right,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textMuted,
                      fontSize: 11,
                      height: 1.35,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (running) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              note,
              style: TextStyle(
                color: colors.textMuted,
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 5,
                color: colors.accent,
                backgroundColor: colors.chipBackground,
              ),
            ),
            const SizedBox(height: 8),
          ] else
            const SizedBox(height: 10),
          if (steps.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                '暂无同步步骤。点击右上角刷新后查看同步进度。',
                style: TextStyle(
                  color: colors.textMuted,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
            )
          else
            for (var i = 0; i < steps.length; i++) ...<Widget>[
              if (i > 0)
                Divider(
                  height: 1,
                  thickness: 1,
                  indent: 36,
                  color: colors.cardBorder.withValues(alpha: 0.6),
                ),
              _SyncStepRow(step: steps[i], hideDemoCopy: isDemo),
            ],
          if (failed > 0 && !running) ...<Widget>[
            const SizedBox(height: 12),
            EnergyInfoBanner(
              tone: EnergyBannerTone.warning,
              icon: Icons.warning_amber_rounded,
              title: '部分步骤失败',
              message: '失败步骤不影响其他步骤已写入的数据；可点击「重试同步」或右上角刷新增量重试。',
              trailing: onRetry == null
                  ? null
                  : _RetryButton(label: '重试', onTap: onRetry!),
            ),
          ],
        ],
      ),
    );
  }
}

class _RetryButton extends StatelessWidget {
  const _RetryButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return Material(
      color: colors.accent.withValues(
        alpha: colors.brightness == Brightness.dark ? 0.22 : 0.10,
      ),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.refresh_rounded, size: 13, color: colors.accent),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  color: colors.accent,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SyncStepRow extends StatelessWidget {
  const _SyncStepRow({required this.step, required this.hideDemoCopy});

  final SyncStep step;
  final bool hideDemoCopy;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final String? rawDetail = step.detail?.trim();
    final String? normalizedDetail =
        rawDetail == null || rawDetail.isEmpty ? null : redactForLog(rawDetail);
    final String? detail = hideDemoCopy &&
            normalizedDetail != null &&
            _looksLikeDemoCopy(normalizedDetail)
        ? null
        : normalizedDetail;
    final bool failed = step.state == SyncStepState.failed;
    final bool pending = step.state == SyncStepState.pending;
    final String stateLabel;
    final Color stateColor;
    switch (step.state) {
      case SyncStepState.pending:
        stateLabel = '等待';
        stateColor = colors.textMuted;
      case SyncStepState.running:
        stateLabel = '进行中';
        stateColor = colors.accent;
      case SyncStepState.done:
        stateLabel = '完成';
        stateColor = colors.success;
      case SyncStepState.skipped:
        stateLabel = '跳过';
        stateColor = colors.textMuted;
      case SyncStepState.failed:
        stateLabel = '失败';
        stateColor = colors.danger;
    }
    return Padding(
      key: ValueKey<String>('sync-step-${step.id}'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          SizedBox(
            width: 20,
            height: 20,
            child: Center(
              child: step.state == SyncStepState.running
                  ? SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.accent,
                      ),
                    )
                  : Icon(
                      switch (step.state) {
                        SyncStepState.pending =>
                          Icons.radio_button_unchecked_rounded,
                        SyncStepState.done => Icons.check_circle_rounded,
                        SyncStepState.skipped =>
                          Icons.remove_circle_outline_rounded,
                        SyncStepState.failed => Icons.error_rounded,
                        SyncStepState.running => Icons.sync_rounded,
                      },
                      size: 18,
                      color: stateColor,
                    ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  step.label,
                  style: TextStyle(
                    color: pending ? colors.textMuted : colors.ink,
                    fontSize: 13,
                    fontWeight: failed ? FontWeight.w700 : FontWeight.w600,
                    height: 1.3,
                  ),
                ),
                if (detail != null) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: failed ? colors.danger : colors.textMuted,
                      fontSize: 11,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          EnergyPill(label: stateLabel, color: stateColor, dense: true),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 原始记录列表卡片
// -----------------------------------------------------------------------------

Color _sourceColor(String source, AppColors colors) {
  if (source.startsWith('demo')) return colors.accent;
  if (source.startsWith('energy')) return colors.success;
  if (source == 'status' || source.endsWith('.status')) {
    return colors.chartColors[2];
  }
  if (source.contains('vehicle')) return colors.chartColors[3];
  return colors.textMuted;
}

String _displayBizKey(String bizKey, {int max = 28}) {
  return shortenBizKey(redactForLog(bizKey.trim()), max: max);
}

/// 示例模式下的演示专用文案（如同步步骤 detail「示例数据」）：不当作真实步骤说明展示。
bool _looksLikeDemoCopy(String text) =>
    text.contains('示例') ||
    text.contains('演示') ||
    text.contains('非真实') ||
    text.contains('非官方');

class _RecordCard extends StatelessWidget {
  const _RecordCard({
    super.key,
    required this.record,
    required this.privacyMode,
    required this.onTap,
  });

  final RawRecord record;
  final bool privacyMode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final String? vin = record.vin;
    final String source = _displayBizKey(record.source, max: 26);
    return Semantics(
      button: true,
      label: '查看原始记录 ${record.source}',
      child: EnergyCard(
        radius: 20,
        padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: EnergyPill(
                      label: source,
                      color: _sourceColor(record.source, colors),
                      icon: Icons.description_outlined,
                      dense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatShortDateTime(record.fetchedAt),
                  style: TextStyle(
                    color: colors.textMuted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: colors.textFaint,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const _PastelIcon(
                  icon: Icons.data_object_rounded,
                  tone: _PastelTone.blue,
                  size: 36,
                  iconSize: 18,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        _displayBizKey(record.bizKey, max: 34),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          height: 1.3,
                          letterSpacing: -0.15,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: <Widget>[
                          Icon(
                            Icons.directions_car_outlined,
                            size: 12.5,
                            color: colors.textFaint,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              vin == null || vin.isEmpty
                                  ? '未关联 VIN'
                                  : 'VIN ${maskVin(vin, privacy: privacyMode)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.textMuted,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          if (privacyMode &&
                              vin != null &&
                              vin.isNotEmpty) ...<Widget>[
                            const SizedBox(width: 6),
                            Icon(
                              Icons.lock_outline_rounded,
                              size: 11,
                              color: colors.textFaint,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              '已脱敏',
                              style: TextStyle(
                                color: colors.textFaint,
                                fontSize: 10,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                Text(
                  '查看 JSON',
                  style: TextStyle(
                    color: colors.accent,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.arrow_forward_rounded,
                  size: 13,
                  color: colors.accent,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RecordsFooter extends StatelessWidget {
  const _RecordsFooter({required this.privacyMode});

  final bool privacyMode;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final TextStyle style = TextStyle(
      color: colors.textFaint,
      fontSize: 10.5,
      height: 1.5,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Divider(height: 1, color: colors.cardBorder.withValues(alpha: 0.7)),
        const SizedBox(height: 12),
        Row(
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
                '原始响应仅保存在本机应用私有数据库；界面展示按隐私模式脱敏（当前${privacyMode ? '已开启' : '已关闭'}），token / 签名 / 密码等凭据字段始终隐藏。',
                style: style,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.only(left: 19),
          child: Text(
            '导出备份可能包含原始响应与 VIN，请妥善保管；备份不包含登录凭据。',
            style: style,
          ),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// 原始记录详情（脱敏 JSON）
// -----------------------------------------------------------------------------

class _RecordDetailSheet extends StatefulWidget {
  const _RecordDetailSheet({
    required this.record,
    required this.sanitizedJson,
    required this.privacyMode,
  });

  final RawRecord record;
  final String sanitizedJson;
  final bool privacyMode;

  @override
  State<_RecordDetailSheet> createState() => _RecordDetailSheetState();
}

class _RecordDetailSheetState extends State<_RecordDetailSheet> {
  bool _copied = false;

  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.sanitizedJson));
      if (!mounted) return;
      setState(() => _copied = true);
    } catch (_) {
      if (!mounted) return;
      showAppSnackBar(context, '复制失败，请长按文本手动选择复制。', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final RawRecord record = widget.record;
    final String? vin = record.vin;
    return SafeArea(
      top: false,
      child: FractionallySizedBox(
        heightFactor: 0.88,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 14, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            EnergyPill(
                              label: _displayBizKey(record.source, max: 26),
                              color: _sourceColor(record.source, colors),
                              icon: Icons.description_outlined,
                              dense: true,
                            ),
                            if (vin != null && vin.isNotEmpty)
                              Text(
                                'VIN ${maskVin(vin, privacy: widget.privacyMode)}',
                                style: TextStyle(
                                  color: colors.textMuted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '原始记录',
                          style: TextStyle(
                            color: colors.ink,
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${_displayBizKey(record.bizKey, max: 48)} · ${formatDateTime(record.fetchedAt, withSeconds: true)}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textMuted,
                            fontSize: 11.5,
                            height: 1.4,
                            fontWeight: FontWeight.w500,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  EnergyTopButton(
                    icon: Icons.close_rounded,
                    tooltip: '关闭',
                    size: 36,
                    iconSize: 18,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: EnergyInfoBanner(
                tone: widget.privacyMode
                    ? EnergyBannerTone.success
                    : EnergyBannerTone.warning,
                icon: widget.privacyMode
                    ? Icons.lock_outline_rounded
                    : Icons.lock_open_rounded,
                title: widget.privacyMode ? '已脱敏展示' : '隐私模式关闭',
                message: widget.privacyMode
                    ? 'VIN / 车牌 / 手机号等已按隐私模式脱敏；token、签名、密码等凭据字段始终隐藏。'
                    : '当前按原值展示 VIN 等字段；token、签名、密码等凭据字段仍然始终隐藏。',
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Container(
                  decoration: BoxDecoration(
                    color: colors.cardHi,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(14),
                    child: SizedBox(
                      width: double.infinity,
                      child: SelectableText(
                        widget.sanitizedJson,
                        key: const ValueKey<String>('record-detail-json'),
                        style: TextStyle(
                          color: colors.ink,
                          fontSize: 11.5,
                          height: 1.6,
                          fontFamily: 'monospace',
                          fontFamilyFallback: const <String>[
                            'Menlo',
                            'Courier New',
                          ],
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '凭据字段始终隐藏 · 内容仅来自本机存储',
                      style: TextStyle(
                        color: colors.textFaint,
                        fontSize: 10.5,
                        height: 1.4,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    key: const ValueKey<String>('record-detail-copy'),
                    onPressed: _copy,
                    icon: Icon(
                      _copied ? Icons.check_rounded : Icons.copy_rounded,
                      size: 16,
                    ),
                    label: Text(_copied ? '已复制' : '复制 JSON'),
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.accent,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 42),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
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

// -----------------------------------------------------------------------------
// LeapMore 浅色语言局部组件：近白底 + pastel 图标块
// -----------------------------------------------------------------------------

/// 记录页底：浅色为近白极浅灰（去掉大面积雾蓝渐变），深色沿用夜底。
class _RecordsSurface extends StatelessWidget {
  const _RecordsSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final bool dark = colors.brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: dark ? colors.pageFloor : null,
        gradient: dark
            ? null
            : const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  Color(0xFFFFFFFF),
                  Color(0xFFF7F8FA),
                  Color(0xFFF4F6F8),
                ],
                stops: <double>[0.0, 0.28, 1.0],
              ),
      ),
      child: child,
    );
  }
}

enum _PastelTone { blue, mint, peach, lavender }

Color _pastelForeground(AppColors colors, _PastelTone tone) {
  return switch (tone) {
    _PastelTone.blue => colors.accent,
    _PastelTone.mint => colors.success,
    _PastelTone.peach => colors.chartColors[2],
    _PastelTone.lavender => colors.chartColors[3],
  };
}

/// Pastel 圆角图标块（浅蓝 / 浅绿 / 浅橙 / 浅紫），深色自动换低透明底。
class _PastelIcon extends StatelessWidget {
  const _PastelIcon({
    required this.icon,
    required this.tone,
    this.size = 32,
    this.iconSize,
  });

  final IconData icon;
  final _PastelTone tone;
  final double size;
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final bool dark = colors.brightness == Brightness.dark;
    final Color tint = _pastelForeground(colors, tone);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: dark ? 0.22 : 0.11),
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Icon(icon, size: iconSize ?? size * 0.5, color: tint),
    );
  }
}

/// 卡片外分组标题：17/700 墨色标题 + 右侧低对比说明（LeapMore 层级）。
class _GroupTitle extends StatelessWidget {
  const _GroupTitle({required this.title, this.note});

  final String title;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Text(
          title,
          style: TextStyle(
            color: colors.ink,
            fontSize: 17,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            height: 1.25,
          ),
        ),
        if (note != null && note!.isNotEmpty) ...<Widget>[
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
  }
}
