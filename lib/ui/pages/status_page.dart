import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../core/privacy.dart';
import '../../core/theme.dart';
import '../../models/app_settings.dart';
import '../../models/vehicle.dart';
import '../../models/vehicle_status.dart';
import '../../state/app_controller.dart';
import '../widgets/common.dart';
import '../widgets/status_widgets.dart';

/// 车况详细（LeapMore 视觉语言）：电量 / 续航 / 里程、四轮胎压车模、
/// 充电与预约、座舱温度与车辆状态磁贴、数据说明。
///
/// 所有字段均允许为空；空值统一显示「接口未提供」，不猜测、不补 0。
/// 充电配置来自本机 [AppSettings]，仅作展示，不向车辆写入任何设置。
class StatusPage extends StatelessWidget {
  const StatusPage({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final colors = AppColors.of(context);
    final status = controller.status;
    final vehicle = controller.vehicle;
    final syncing = controller.syncing || controller.busy;
    return Scaffold(
      backgroundColor: colors.pageFloor,
      body: SafeArea(
        top: true,
        bottom: false,
        child: RefreshIndicator(
          color: colors.accent,
          backgroundColor: colors.card,
          onRefresh: () => controller.refreshStatus(),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 32),
            children: <Widget>[
              PageHeader(
                leading: Navigator.of(context).canPop()
                    ? GlassIconButton(
                        icon: Icons.arrow_back_ios_new_rounded,
                        iconSize: 17,
                        tooltip: '返回',
                        onPressed: () => Navigator.of(context).maybePop(),
                      )
                    : null,
                title: '车况',
                subtitle: _subtitle(controller),
                actions: <Widget>[
                  TopStatusIcons(
                    refreshTooltip: '刷新车况',
                    onRefresh: syncing
                        ? null
                        : () {
                            controller.refreshStatus();
                          },
                  ),
                ],
              ),
              if (syncing || controller.busyLabel != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: _StatusSyncStrip(
                    label: controller.busyLabel,
                    syncing: syncing,
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: status == null
                    ? _buildNoStatus(context, controller, syncing)
                    : _buildStatus(
                        context: context,
                        controller: controller,
                        status: status,
                        vehicle: vehicle,
                        privacy: controller.settings.privacyMode,
                        colors: colors,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _subtitle(AppController controller) {
    final updated = controller.status?.updatedAt ?? controller.statusFetchedAt;
    return updated == null ? '尚未同步' : '更新于 ${formatShortDateTime(updated)}';
  }

  Widget _buildNoStatus(
    BuildContext context,
    AppController controller,
    bool syncing,
  ) {
    return _StatusCard(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: EmptyState(
        icon: syncing ? Icons.sync_rounded : Icons.health_and_safety_outlined,
        title: syncing ? '正在同步实时车况…' : '暂无车况数据',
        message: '尚未获取到实时车况快照。请检查网络后刷新；接口未返回的字段不会猜测或补 0。',
        action: FilledButton.icon(
          onPressed: syncing ? null : () => controller.refreshStatus(),
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: Text(syncing ? '同步中…' : '刷新车况'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(160, 46),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatus({
    required BuildContext context,
    required AppController controller,
    required VehicleStatus status,
    required Vehicle? vehicle,
    required bool privacy,
    required AppColors colors,
  }) {
    final tires = <double?>[
      status.frontLeftTireBar,
      status.frontRightTireBar,
      status.rearLeftTireBar,
      status.rearRightTireBar,
    ];
    final tireProvided = tires.where((double? t) => t != null).length;
    final stateValues = <bool?>[
      status.isLocked,
      status.doorsClosed,
      status.windowsClosed,
      status.trunkClosed,
      status.isOnline,
      status.isCharging,
      status.acOn,
    ];
    final stateProvided = stateValues.where((bool? v) => v != null).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _BatteryHeroCard(
          status: status,
          vehicle: vehicle,
          privacy: privacy,
        ),
        if (!status.hasAnyData) ...<Widget>[
          const SizedBox(height: 12),
          const _InfoNote(
            icon: Icons.info_outline_rounded,
            text: '本次车况快照未返回可用字段，以下均显示「接口未提供」；请稍后刷新或查看原始记录。',
            tone: _NoteTone.neutral,
          ),
        ],
        const SizedBox(height: 12),
        _StatusCard(
          title: '四轮胎压',
          subtitle: '胎压监测 · 车头朝上',
          trailing: const _MetaTag('单位 bar'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              TirePressureDiagram(status: status),
              const SizedBox(height: 12),
              _TireStatusLine(provided: tireProvided),
              if (tireProvided == 0) ...<Widget>[
                const SizedBox(height: 8),
                const _NoteLine(
                  icon: Icons.info_outline_rounded,
                  text: '四轮胎压接口未提供，全部显示「接口未提供」，不做推测。',
                ),
              ] else if (tireProvided < 4) ...<Widget>[
                const SizedBox(height: 8),
                _NoteLine(
                  icon: Icons.info_outline_rounded,
                  text: '共 $tireProvided/4 个轮胎有数据，缺失轮胎显示「接口未提供」。',
                ),
              ],
              const SizedBox(height: 10),
              const _NoteLine(
                icon: Icons.shield_outlined,
                text: '胎压来自最近一次车况快照，仅作记录；异常或告警请以车辆仪表为准。',
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _StatusCard(
          title: '充电与预约',
          subtitle: (status.chargeLimitPercent != null ||
                  status.chargeCurrentA != null ||
                  status.scheduledChargeStart != null ||
                  status.scheduledChargeEnd != null)
              ? '来自最近一次车况快照'
              : '本机记录，仅展示',
          child: _ChargingProfileCard(
            status: status,
            settings: controller.settings,
          ),
        ),
        const SizedBox(height: 12),
        _StatusCard(
          title: '座舱与环境',
          subtitle: '温度来自最近一次车况快照',
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: TemperatureTile(
                    label: '车内温度',
                    value: status.interiorTempC,
                    icon: Icons.thermostat_rounded,
                    accentColor: colors.accent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TemperatureTile(
                    label: '车外温度',
                    value: status.exteriorTempC,
                    icon: Icons.device_thermostat_rounded,
                    accentColor: colors.warning,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        _StatusCard(
          title: '车辆状态',
          subtitle: '缺失字段不做猜测',
          trailing: _MetaTag('$stateProvided/7 项有数据'),
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final tileWidth = (constraints.maxWidth - 10) / 2;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: <Widget>[
                  SizedBox(
                    width: tileWidth,
                    child: BooleanStateTile(
                      icon: Icons.lock_rounded,
                      label: '门锁',
                      value: status.isLocked,
                      trueLabel: '已锁',
                      falseLabel: '未锁',
                      trueTone: ChipTone.success,
                      falseTone: ChipTone.warning,
                      trueIcon: Icons.lock_rounded,
                      falseIcon: Icons.lock_open_rounded,
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: BooleanStateTile(
                      icon: Icons.door_front_door_outlined,
                      label: '车门',
                      value: status.doorsClosed,
                      trueLabel: '已关闭',
                      falseLabel: '未关闭',
                      trueTone: ChipTone.success,
                      falseTone: ChipTone.warning,
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: BooleanStateTile(
                      icon: Icons.window_rounded,
                      label: '车窗',
                      value: status.windowsClosed,
                      trueLabel: '已关闭',
                      falseLabel: '未关闭',
                      trueTone: ChipTone.success,
                      falseTone: ChipTone.warning,
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: BooleanStateTile(
                      icon: Icons.luggage_outlined,
                      label: '后备箱',
                      value: status.trunkClosed,
                      trueLabel: '已关闭',
                      falseLabel: '未关闭',
                      trueTone: ChipTone.success,
                      falseTone: ChipTone.warning,
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: BooleanStateTile(
                      icon: Icons.wifi_rounded,
                      label: '在线状态',
                      value: status.isOnline,
                      trueLabel: '在线',
                      falseLabel: '离线',
                      trueTone: ChipTone.success,
                      falseTone: ChipTone.neutral,
                      trueIcon: Icons.wifi_rounded,
                      falseIcon: Icons.wifi_off_rounded,
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: BooleanStateTile(
                      icon: Icons.ev_station_rounded,
                      label: '充电状态',
                      value: status.isCharging,
                      trueLabel: '充电中',
                      falseLabel: '未充电',
                      trueTone: ChipTone.teal,
                      falseTone: ChipTone.neutral,
                      trueIcon: Icons.bolt_rounded,
                      falseIcon: Icons.ev_station_rounded,
                    ),
                  ),
                  SizedBox(
                    width: constraints.maxWidth,
                    child: BooleanStateTile(
                      icon: Icons.ac_unit_rounded,
                      label: '空调',
                      value: status.acOn,
                      trueLabel: '已开启',
                      falseLabel: '已关闭',
                      trueTone: ChipTone.teal,
                      falseTone: ChipTone.neutral,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        _ArchiveLocationCard(
          controller: controller,
          status: status,
          vehicle: vehicle,
          privacy: privacy,
        ),
        const SizedBox(height: 12),
        _DataNotesCard(
          controller: controller,
          status: status,
          vehicle: vehicle,
          privacy: privacy,
        ),
        const SizedBox(height: 16),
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
                '只读车况快照 · 不提供任何控车操作 · 不持续轮询',
                style: TextStyle(
                  fontSize: 10.5,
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
}

/// LeapMore 风格纯白卡片：20 圆角 + 极轻双层阴影（深色为细描边 + 深阴影）。
class _StatusCard extends StatelessWidget {
  const _StatusCard({
    this.title,
    this.subtitle,
    this.trailing,
    this.child,
    this.padding = const EdgeInsets.all(18),
  });

  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = colors.brightness == Brightness.dark;
    final hasHeader = title != null || subtitle != null;
    return Container(
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(20),
        border: dark
            ? Border.all(color: colors.cardBorder.withValues(alpha: 0.75))
            : null,
        boxShadow: dark
            ? <BoxShadow>[
                BoxShadow(
                  color: colors.pageFloor.withValues(alpha: 0.55),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ]
            : <BoxShadow>[
                BoxShadow(
                  color: colors.ink.withValues(alpha: 0.055),
                  blurRadius: 18,
                  spreadRadius: -3,
                  offset: const Offset(0, 7),
                ),
                BoxShadow(
                  color: colors.ink.withValues(alpha: 0.035),
                  blurRadius: 3,
                  offset: const Offset(0, 1),
                ),
              ],
      ),
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (hasHeader)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          title ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                            letterSpacing: -0.15,
                            color: colors.ink,
                          ),
                        ),
                        if (subtitle != null && subtitle!.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              subtitle!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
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
            if (hasHeader && child != null) const SizedBox(height: 14),
            if (child != null) child!,
          ],
        ),
      ),
    );
  }
}

/// 主卡：车辆身份 + 电量环 + 剩余续航 + 累计里程（纯白卡片，无蓝色渐变）。
class _BatteryHeroCard extends StatelessWidget {
  const _BatteryHeroCard({
    required this.status,
    required this.vehicle,
    required this.privacy,
  });

  final VehicleStatus status;
  final Vehicle? vehicle;
  final bool privacy;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 350;
    final battery = status.batteryPercent;
    final rangeKm = status.rangeKm;
    final odoKm = status.odometerKm;
    final plate = vehicle?.plateNumber?.trim();
    final plateText = (plate == null || plate.isEmpty)
        ? '车牌未提供'
        : maskPlate(plate, privacy: privacy);
    final vin = vehicle?.vin.trim() ?? '';
    final vinText =
        vin.isEmpty ? 'VIN 未提供' : 'VIN ${maskVin(vin, privacy: privacy)}';
    final name = vehicle?.displayName ?? 'MG 车辆';
    final identity = vehicle == null ? '车辆信息未提供' : '$plateText · $vinText';

    return _StatusCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: colors.accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.directions_car_filled_rounded,
                  size: 20,
                  color: colors.accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        height: 1.22,
                        letterSpacing: -0.2,
                        color: colors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      identity,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: privacy ? colors.accent : colors.textMuted,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const StatusChip(
                label: '只读快照',
                tone: ChipTone.teal,
                icon: Icons.sensors_rounded,
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              BatteryRing(
                percent: battery,
                size: narrow ? 104 : 120,
                caption: '剩余电量',
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      '剩余续航',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            rangeKm == null ? '—' : formatNumber(rangeKm),
                            style: TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w700,
                              height: 1.0,
                              letterSpacing: -1.0,
                              color: rangeKm == null
                                  ? colors.textFaint
                                  : colors.ink,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                          if (rangeKm != null)
                            Padding(
                              padding:
                                  const EdgeInsets.only(left: 4, bottom: 2),
                              child: Text(
                                'km',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: colors.textMuted,
                                  fontFeatures: kTabularFigures,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      height: 1,
                      color: colors.cardBorder.withValues(alpha: 0.8),
                    ),
                    const SizedBox(height: 10),
                    _KvLine(
                      label: '累计里程',
                      value:
                          odoKm == null ? '接口未提供' : '${formatNumber(odoKm)} km',
                      valueColor: odoKm == null ? colors.textFaint : colors.ink,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _KvLine extends StatelessWidget {
  const _KvLine({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: 52,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: colors.textMuted,
              height: 1.45,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: valueColor,
              height: 1.35,
              fontFeatures: kTabularFigures,
            ),
          ),
        ),
      ],
    );
  }
}

/// 胎压状态行：四轮齐全时绿色对勾；缺失时提示未完整上报。
class _TireStatusLine extends StatelessWidget {
  const _TireStatusLine({required this.provided});

  final int provided;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final complete = provided == 4;
    final fg = complete ? colors.successInk : colors.textMuted;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: complete
              ? colors.successSurface
              : colors.cardHi.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: complete
                ? colors.success.withValues(alpha: 0.28)
                : colors.cardBorder.withValues(alpha: 0.8),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              complete
                  ? Icons.check_circle_rounded
                  : Icons.info_outline_rounded,
              size: 15,
              color: complete ? colors.success : colors.textMuted,
            ),
            const SizedBox(width: 6),
            Text(
              complete ? '四轮胎压均已上报' : '胎压未完整上报',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                height: 1.25,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 充电与预约：本机记录的充电配置（上限 / 电流 / 预约）+ 当前充电状态。
class _ChargingProfileCard extends StatelessWidget {
  const _ChargingProfileCard({
    required this.status,
    required this.settings,
  });

  final VehicleStatus status;
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = colors.brightness == Brightness.dark;
    final charging = status.isCharging;
    final hasStatusSchedule = status.scheduledChargeStart != null ||
        status.scheduledChargeEnd != null;
    final scheduled = hasStatusSchedule
        ? (status.scheduledChargeEnabled ?? true)
        : settings.scheduledChargeEnabled;
    final limitPercent =
        status.chargeLimitPercent?.round() ?? settings.chargeLimitPercent;
    final currentA = status.chargeCurrentA?.round() ?? settings.chargeCurrentA;
    final String scheduleText;
    if (hasStatusSchedule) {
      if (!scheduled) {
        scheduleText = '预约充电已关闭';
      } else {
        final start = status.scheduledChargeStart ?? '—';
        final end = status.scheduledChargeEnd ?? '—';
        final cross = start.compareTo(end) > 0;
        scheduleText = '预约 $start–${cross ? '次日 ' : ''}$end 充至上限';
      }
    } else {
      scheduleText =
          scheduled ? '每天 ${settings.scheduledChargeTime} 充至上限' : '未开启预约充电';
    }
    final blockBg =
        dark ? colors.cardHi.withValues(alpha: 0.55) : colors.cardHi;
    final blockBorder = colors.cardBorder.withValues(alpha: dark ? 0.5 : 0.55);

    final String chargingLabel;
    final ChipTone chargingTone;
    final String chargingDetail;
    if (charging == null) {
      chargingLabel = '—';
      chargingTone = ChipTone.neutral;
      chargingDetail = '接口未返回充电状态';
    } else if (charging) {
      chargingLabel = '充电中';
      chargingTone = ChipTone.teal;
      final parts = <String>[];
      if (status.chargingRemainingMinutes != null) {
        parts.add(
            '剩余 ${formatDurationMinutes(status.chargingRemainingMinutes)}');
      }
      if (status.chargingPowerKw != null) {
        parts.add('${formatNumber(status.chargingPowerKw, decimals: 1)} kW');
      }
      chargingDetail = parts.isEmpty ? '车辆正在充电' : parts.join(' · ');
    } else {
      chargingLabel = '未充电';
      chargingTone = ChipTone.neutral;
      chargingDetail = '车辆当前未在充电';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            // 320 窄屏下隐藏标签图标并收紧分隔线，避免三列标签被截断。
            final compact = constraints.maxWidth < 260;
            final divider = _MetricDivider(
              color: colors.cardBorder.withValues(alpha: 0.85),
              margin: compact ? 4 : 8,
            );
            return Container(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              decoration: BoxDecoration(
                color: blockBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: blockBorder),
              ),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(
                      child: _ChargeMetric(
                        icon: Icons.battery_charging_full_rounded,
                        label: '充电上限',
                        value: '$limitPercent',
                        unit: '%',
                        compact: compact,
                      ),
                    ),
                    divider,
                    Expanded(
                      child: _ChargeMetric(
                        icon: Icons.bolt_rounded,
                        label: '充电电流',
                        value: '$currentA',
                        unit: 'A',
                        compact: compact,
                      ),
                    ),
                    divider,
                    Expanded(
                      child: _ChargeMetric(
                        icon: Icons.schedule_rounded,
                        label: '预约充电',
                        value: scheduled ? '已开启' : '已关闭',
                        valueColor:
                            scheduled ? colors.accent : colors.textMuted,
                        compact: compact,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Icon(
              Icons.schedule_rounded,
              size: 14,
              color: scheduled ? colors.accent : colors.textFaint,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                scheduleText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                  color: scheduled ? colors.ink : colors.textMuted,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          height: 1,
          color: colors.cardBorder.withValues(alpha: 0.8),
        ),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: (charging == true ? colors.accent : colors.textMuted)
                    .withValues(alpha: charging == true ? 0.12 : 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                charging == true
                    ? Icons.bolt_rounded
                    : Icons.ev_station_rounded,
                size: 17,
                color: charging == true ? colors.accent : colors.textMuted,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '当前充电状态',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                      color: colors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    chargingDetail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      height: 1.35,
                      color: colors.textFaint,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            StatusChip(
              label: chargingLabel,
              tone: chargingTone,
              icon: charging == true ? Icons.bolt_rounded : null,
            ),
          ],
        ),
      ],
    );
  }
}

/// 充电配置三列指标之一。
class _ChargeMetric extends StatelessWidget {
  const _ChargeMetric({
    required this.icon,
    required this.label,
    required this.value,
    this.unit,
    this.valueColor,
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? unit;
  final Color? valueColor;

  /// 窄屏紧凑模式：隐藏标签图标、略缩字号，避免三列标签被截断。
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            if (!compact) ...<Widget>[
              Icon(icon, size: 13.5, color: colors.accent),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? 11.2 : 11.5,
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                  color: colors.textMuted,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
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
                  fontSize: compact ? 19.5 : 21,
                  fontWeight: FontWeight.w700,
                  height: 1.05,
                  letterSpacing: -0.5,
                  color: valueColor ?? colors.ink,
                  fontFeatures: kTabularFigures,
                ),
              ),
              if (unit != null)
                Padding(
                  padding: const EdgeInsets.only(left: 2, bottom: 1),
                  child: Text(
                    unit!,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: compact ? 10.5 : 11,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                      color: colors.textMuted,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MetricDivider extends StatelessWidget {
  const _MetricDivider({required this.color, this.margin = 8});

  final Color color;
  final double margin;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      margin: EdgeInsets.symmetric(horizontal: margin, vertical: 2),
      color: color,
    );
  }
}

/// 数据说明：只读来源、车辆身份、时间与隐私状态。
/// 车辆档案（车漆/蓝牙钥匙/NFC 钥匙分享）与当前位置快照。
class _ArchiveLocationCard extends StatelessWidget {
  const _ArchiveLocationCard({
    required this.controller,
    required this.status,
    required this.vehicle,
    required this.privacy,
  });

  final AppController controller;
  final VehicleStatus status;
  final Vehicle? vehicle;
  final bool privacy;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final settings = controller.settings;
    final model = (status.saleModelName?.trim().isNotEmpty ?? false)
        ? status.saleModelName!.trim()
        : (vehicle?.seriesName?.trim().isNotEmpty == true
            ? vehicle!.seriesName!.trim()
            : (vehicle?.displayName ?? 'MG 车辆'));
    final colorName = status.paintedColorLabel ?? settings.paintColorName;
    final colorCode =
        status.paintColorCode ?? settings.paintColorCode;
    final shareBt = status.shareBluetooth ?? settings.shareBluetooth;
    final shareNfc = status.shareNfc ?? settings.shareNfc;
    final lat = status.latitude;
    final lng = status.longitude;
    final hasCoords = lat != null && lng != null;
    final posAllowed = status.positionAvailable != false;
    final posSource = status.positionSource;
    final posUpdatedAt = status.positionUpdatedAt;

    Widget row(IconData icon, String label, String value, {Color? tone}) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 16, color: colors.textMuted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: colors.textMuted,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: tone ?? colors.ink,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return _StatusCard(
      title: '车辆档案与位置',
      subtitle: '车漆 / 钥匙分享 · 当前位置快照（非历史轨迹）',
      trailing: const _MetaTag('只读'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          row(Icons.directions_car_filled_rounded, '车型', model),
          row(
            Icons.palette_outlined,
            '车漆',
            colorCode.isEmpty ? colorName : '$colorName · $colorCode',
          ),
          row(
            Icons.bluetooth_rounded,
            '蓝牙钥匙分享',
            shareBt ? '已分享' : '未分享',
          ),
          row(
            Icons.nfc_rounded,
            'NFC 钥匙分享',
            shareNfc ? '已分享' : '未分享',
          ),
          const SizedBox(height: 6),
          Divider(height: 1, color: colors.cardBorder.withValues(alpha: 0.75)),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: colors.accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.my_location_rounded,
                  size: 17,
                  color: colors.accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      '当前位置',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: colors.ink,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      privacy
                          ? '隐私模式已开启，位置已隐藏'
                          : (!posAllowed
                              ? '位置未授权或接口未提供'
                              : (!hasCoords
                                  ? '当前位置尚未上报'
                                  : '${posSource ?? '未知来源'} · 高德坐标（GCJ-02）')),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: colors.textMuted,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              if (!privacy && posAllowed && hasCoords)
                TextButton.icon(
                  onPressed: () async {
                    final text =
                        '${lng.toStringAsFixed(6)},${lat.toStringAsFixed(6)}';
                    await Clipboard.setData(ClipboardData(text: text));
                    if (context.mounted) {
                      showAppSnackBar(
                        context,
                        '已复制高德坐标 $text，可粘贴到高德地图搜索',
                      );
                    }
                  },
                  icon: const Icon(Icons.copy_rounded, size: 14),
                  label: const Text('复制坐标'),
                  style: TextButton.styleFrom(
                    foregroundColor: colors.accent,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          if (!privacy && posAllowed && hasCoords) ...<Widget>[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: colors.cardHi,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.cardBorder),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '${lat.toStringAsFixed(6)}, ${lng.toStringAsFixed(6)}',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: colors.ink,
                        fontFeatures: kTabularFigures,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                  if (posUpdatedAt != null)
                    Text(
                      '定位 ${formatShortDateTime(posUpdatedAt)}',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w500,
                        color: colors.textFaint,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            const _NoteLine(
              icon: Icons.info_outline_rounded,
              text: '位置来自最近一次车况快照，可能比车况更新时间旧；仅表示当前定位，不提供历史轨迹。',
            ),
          ],
        ],
      ),
    );
  }
}

class _DataNotesCard extends StatelessWidget {
  const _DataNotesCard({
    required this.controller,
    required this.status,
    required this.vehicle,
    required this.privacy,
  });

  final AppController controller;
  final VehicleStatus status;
  final Vehicle? vehicle;
  final bool privacy;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final plate = vehicle?.plateNumber?.trim();
    final plateText = (plate == null || plate.isEmpty)
        ? '—'
        : maskPlate(plate, privacy: privacy);
    final vin = vehicle?.vin.trim() ?? '';
    final vinText = vin.isEmpty ? '—' : (privacy ? maskVin(vin) : vin);
    final updatedAt = status.updatedAt;
    final fetchedAt = controller.statusFetchedAt;
    final source = controller.isDemo ? '本机只读数据' : 'MG Live 只读接口 + 本地缓存';
    return _StatusCard(
      title: '数据说明',
      subtitle: '只读 · 本地优先 · 不猜测',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InfoRow(
            label: '数据来源',
            value: source,
            icon: Icons.storage_rounded,
          ),
          _divider(colors),
          InfoRow(
            label: '车辆',
            value:
                vehicle == null ? '—' : '${vehicle!.displayName} · $plateText',
            icon: Icons.directions_car_filled_rounded,
            valueColor: privacy ? colors.accent : null,
          ),
          _divider(colors),
          InfoRow(
            label: 'VIN',
            value: vinText,
            icon: Icons.fingerprint_rounded,
            mono: true,
            valueColor: privacy ? colors.accent : null,
          ),
          _divider(colors),
          InfoRow(
            label: '车况更新时间',
            value: updatedAt == null ? '接口未提供' : formatDateTime(updatedAt),
            icon: Icons.update_rounded,
            mono: true,
          ),
          _divider(colors),
          InfoRow(
            label: '本机拉取时间',
            value: fetchedAt == null ? '尚未同步' : formatDateTime(fetchedAt),
            icon: Icons.download_done_rounded,
            mono: true,
          ),
          _divider(colors),
          InfoRow(
            label: '隐私模式',
            value: privacy ? '已开启（车牌 / VIN 已脱敏）' : '未开启',
            icon: privacy
                ? Icons.visibility_off_rounded
                : Icons.visibility_rounded,
            valueColor: privacy ? colors.accent : null,
          ),
          const SizedBox(height: 10),
          const _InfoNote(
            icon: Icons.shield_outlined,
            text: '车况为最近一次同步的只读快照，不是持续实时监控。缺失字段显示「接口未提供」，不会以 0 或推测值填充；'
                '如与车辆仪表或官方 App 不一致，请以官方为准。',
            tone: _NoteTone.teal,
          ),
        ],
      ),
    );
  }

  Widget _divider(AppColors colors) => Divider(
        height: 1,
        thickness: 1,
        color: colors.cardBorder.withValues(alpha: 0.7),
      );
}

enum _NoteTone { neutral, teal }

/// 说明提示条（用于数据说明与整页无数据提示）。
class _InfoNote extends StatelessWidget {
  const _InfoNote({
    required this.icon,
    required this.text,
    required this.tone,
  });

  final IconData icon;
  final String text;
  final _NoteTone tone;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = colors.brightness == Brightness.dark;
    final accent = tone == _NoteTone.teal ? colors.accent : colors.textMuted;
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
      decoration: BoxDecoration(
        color: tone == _NoteTone.teal
            ? colors.accent.withValues(alpha: dark ? 0.14 : 0.07)
            : colors.cardHi.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: tone == _NoteTone.teal
              ? colors.accent.withValues(alpha: 0.22)
              : colors.cardBorder.withValues(alpha: 0.8),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 14, color: accent),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11,
                height: 1.5,
                fontWeight: FontWeight.w500,
                color: tone == _NoteTone.teal
                    ? colors.textPrimary
                    : colors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 轻量说明行（无底色）：图标 + 小字，用于胎压提示。
class _NoteLine extends StatelessWidget {
  const _NoteLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 1.5),
          child: Icon(icon, size: 13, color: colors.textFaint),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 11,
              height: 1.5,
              fontWeight: FontWeight.w500,
              color: colors.textMuted,
            ),
          ),
        ),
      ],
    );
  }
}

/// 卡片标题右侧的小型元信息标签（单位 / 数据计数）。
class _MetaTag extends StatelessWidget {
  const _MetaTag(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
      decoration: BoxDecoration(
        color: colors.cardHi,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: colors.cardBorder.withValues(alpha: 0.7),
        ),
      ),
      child: Text(
        text,
        maxLines: 1,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          height: 1.2,
          color: colors.textMuted,
          fontFeatures: kTabularFigures,
        ),
      ),
    );
  }
}

class _StatusSyncStrip extends StatelessWidget {
  const _StatusSyncStrip({this.label, required this.syncing});

  final String? label;
  final bool syncing;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = colors.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.accent.withValues(alpha: dark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.accent.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: <Widget>[
          if (syncing)
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 1.8,
                color: colors.accent,
              ),
            )
          else
            Icon(Icons.sync_rounded, size: 15, color: colors.accent),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              (label == null || label!.trim().isEmpty) ? '正在同步只读数据…' : label!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: colors.ink,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
