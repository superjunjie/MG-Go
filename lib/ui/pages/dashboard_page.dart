import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../core/privacy.dart';
import '../../core/theme.dart';
import '../../models/vehicle.dart';
import '../../models/vehicle_status.dart';
import '../../state/app_controller.dart';
import '../widgets/common.dart';
import 'status_page.dart';
import 'vehicle_picker_page.dart';

/// 车辆首页（LeapMore 视觉语言，正式版）：
/// 天空渐变 + 车辆名 + 大号续航/电量 + MG 07 官方车图 + 只读四圆入口 +
/// 充电设置/本月电耗两张信息卡 + 只读状态入口 + 悬浮毛玻璃导航。
///
/// 所有数据均来自 [AppController]（MG Live 只读快照 / 本机记录的充电配置）；
/// 不提供任何控车写操作，缺失字段显示「—」。
class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final colors = AppColors.of(context);
    final vehicle = controller.vehicle;
    final status = controller.status;
    final syncing = controller.syncing || controller.busy;
    final topPad = MediaQuery.paddingOf(context).top;

    return Stack(
      children: <Widget>[
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 470,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    colors.skyTop,
                    colors.skyMid,
                    colors.skyBottom,
                    colors.pageFloor,
                  ],
                  stops: const <double>[0.0, 0.40, 0.72, 0.92],
                ),
              ),
            ),
          ),
        ),
        RefreshIndicator(
          color: colors.accent,
          backgroundColor: colors.card,
          onRefresh: () => controller.refreshAll(force: true),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: ClampingScrollPhysics(),
            ),
            padding: EdgeInsets.only(top: topPad + 4, bottom: 118),
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: _DashboardHeader(
                  controller: controller,
                  vehicle: vehicle,
                  status: status,
                  syncing: syncing,
                ),
              ),
              if (syncing)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: _SyncBar(label: controller.busyLabel),
                ),
              if (vehicle == null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                  child: _EmptyVehicle(controller: controller, syncing: syncing),
                )
              else ...<Widget>[
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: _RangeAndLock(status: status),
                ),
                _HeroCar(onTap: () => showVehiclePicker(context)),
                const SizedBox(height: 2),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: _StateCircles(
                    status: status,
                    onOpen: () => _openStatus(context),
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: _InfoCards(
                    controller: controller,
                    status: status,
                    colors: colors,
                    onOpenStatus: () => _openStatus(context),
                    onOpenEnergy: () => controller.selectTab(2),
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: _ShortcutRow(
                    onOpenStatus: () => _openStatus(context),
                    onOpenEnergy: () => controller.selectTab(2),
                  ),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: _Footer(
                    vehicle: vehicle,
                    privacy: controller.settings.privacyMode,
                    colorName: status?.paintedColorLabel ??
                        controller.settings.paintColorName,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  void _openStatus(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const StatusPage()),
    );
  }
}

class _DashboardHeader extends StatelessWidget {
  const _DashboardHeader({
    required this.controller,
    required this.vehicle,
    required this.status,
    required this.syncing,
  });

  final AppController controller;
  final Vehicle? vehicle;
  final VehicleStatus? status;
  final bool syncing;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final title = vehicle == null
        ? '我的车辆'
        : '我的 ${vehicle!.seriesName?.trim().isNotEmpty == true ? vehicle!.seriesName!.trim() : vehicle!.displayName}';
    final online = status?.isOnline;
    final at = status?.updatedAt ?? controller.statusFetchedAt;
    final String statusText;
    if (syncing) {
      statusText =
          '正在同步${controller.busyLabel == null ? '' : ' · ${controller.busyLabel}'}';
    } else if (vehicle == null) {
      statusText = '尚未载入车辆';
    } else if (at == null) {
      statusText = '尚未同步车况';
    } else {
      final String phase;
      if (status?.isDriving == true) {
        phase = '行驶中';
      } else if (status?.isCharging == true) {
        phase = '充电中';
      } else if (status?.isLocked == true) {
        phase = '已驻车';
      } else if (online == false) {
        phase = '离线';
      } else if (online == true) {
        phase = '已在线';
      } else {
        phase = '最近同步';
      }
      statusText = '$phase · ${_hm(at)} 更新';
    }
    final dotColor = online == false
        ? colors.textFaint
        : (online == true || status?.isLocked == true
            ? colors.success
            : colors.textFaint);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (vehicle != null)
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => showVehiclePicker(context),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                              height: 1.16,
                              letterSpacing: -0.6,
                              color: colors.ink,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 25,
                          color: colors.textMuted,
                        ),
                      ],
                    ),
                  ),
                )
              else
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 29,
                    fontWeight: FontWeight.w800,
                    height: 1.16,
                    letterSpacing: -0.6,
                    color: colors.ink,
                  ),
                ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      statusText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: colors.textMuted,
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        _RefreshButton(
          busy: syncing,
          onTap: () => controller.refreshAll(force: true),
        ),
      ],
    );
  }

  static String _hm(DateTime time) {
    final local = time.toLocal();
    return '${two(local.hour)}:${two(local.minute)}';
  }
}

class _RefreshButton extends StatelessWidget {
  const _RefreshButton({required this.busy, required this.onTap});

  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Semantics(
      button: true,
      label: '刷新车辆数据',
      child: Material(
        color: colors.card.withValues(alpha: 0.82),
        shape: const CircleBorder(),
        child: InkWell(
          key: const Key('dashboard-refresh'),
          customBorder: const CircleBorder(),
          onTap: busy ? null : onTap,
          child: SizedBox(
            width: 42,
            height: 42,
            child: busy
                ? Padding(
                    padding: const EdgeInsets.all(12),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.accent,
                    ),
                  )
                : Icon(Icons.refresh_rounded, size: 22, color: colors.ink),
          ),
        ),
      ),
    );
  }
}

class _SyncBar extends StatelessWidget {
  const _SyncBar({this.label});

  final String? label;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Row(
      children: <Widget>[
        SizedBox(
          width: 13,
          height: 13,
          child: CircularProgressIndicator(
            strokeWidth: 1.8,
            color: colors.accent,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          label ?? '正在同步车况与能耗…',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: colors.textMuted,
          ),
        ),
      ],
    );
  }
}

/// 大号续航 + 电量 + 车锁状态（只读快照）。
class _RangeAndLock extends StatelessWidget {
  const _RangeAndLock({required this.status});

  final VehicleStatus? status;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final rangeKm = status?.rangeKm;
    final battery = status?.batteryPercent;
    final charging = status?.isCharging;
    final locked = status?.isLocked;
    final rangeText = rangeKm == null ? '—' : formatNumber(rangeKm, decimals: 0);
    final rangeStyle = TextStyle(
      fontSize: 66,
      fontWeight: FontWeight.w800,
      height: 1.0,
      letterSpacing: -2.2,
      color: colors.ink,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );

    final String batteryText =
        battery == null ? '电量 —' : '${formatNumber(battery, decimals: 0)}%';
    final String chargeText;
    if (charging == true) {
      chargeText = status?.chargingRemainingMinutes != null
          ? '充电中 · 约 ${formatDurationMinutes(status!.chargingRemainingMinutes)}'
          : '充电中';
    } else if (charging == false) {
      chargeText = '未插枪';
    } else {
      chargeText = '充电状态 —';
    }
    final String lockText;
    if (locked == true) {
      lockText = '车门已锁';
    } else if (locked == false) {
      lockText = '车门未锁';
    } else {
      lockText = '车锁状态 —';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: <Widget>[
                  Text(rangeText, style: rangeStyle),
                  const SizedBox(width: 7),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'km',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        color: colors.textMuted,
                        height: 1.0,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    locked == false
                        ? Icons.lock_open_rounded
                        : Icons.lock_outline_rounded,
                    size: 17,
                    color: colors.ink,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    lockText,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: colors.ink,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            _BatteryGlyph(percent: battery, charging: charging == true),
            const SizedBox(width: 7),
            Text(
              batteryText,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: colors.ink,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
            Container(
              width: 1,
              height: 13,
              margin: const EdgeInsets.symmetric(horizontal: 10),
              color: colors.textFaint.withValues(alpha: 0.5),
            ),
            Flexible(
              child: Text(
                chargeText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: charging == true ? colors.success : colors.textMuted,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _BatteryGlyph extends StatelessWidget {
  const _BatteryGlyph({required this.percent, required this.charging});

  final double? percent;
  final bool charging;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final value = (percent ?? 0).clamp(0, 100) / 100.0;
    final tint = charging ? colors.success : colors.ink;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 28,
          height: 15,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4.5),
            border: Border.all(color: tint, width: 1.6),
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: value == 0 ? 0.001 : value,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: tint,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ),
        Container(
          width: 2.5,
          height: 6,
          margin: const EdgeInsets.only(left: 1.5),
          decoration: BoxDecoration(
            color: tint,
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(2),
            ),
          ),
        ),
      ],
    );
  }
}

/// MG 07 官方车型图（来源：上汽 MG 官网公开车型素材；仅本机个人使用）。
class _HeroCar extends StatelessWidget {
  const _HeroCar({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return SizedBox(
      height: 176,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            Positioned(
              bottom: 10,
              child: Container(
                width: 286,
                height: 20,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(50),
                  gradient: RadialGradient(
                    colors: <Color>[
                      colors.ink.withValues(alpha: 0.18),
                      colors.ink.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Image.asset(
                'assets/vehicle/mg_hero.png',
                key: const Key('dashboard-hero-car'),
                height: 174,
                fit: BoxFit.contain,
                semanticLabel: 'MG 07',
                errorBuilder:
                    (BuildContext context, Object error, StackTrace? stack) {
                  return _CarFallback(colors: colors);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CarFallback extends StatelessWidget {
  const _CarFallback({required this.colors});

  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    return Icon(
      Icons.directions_car_filled_rounded,
      size: 112,
      color: colors.textFaint.withValues(alpha: 0.55),
    );
  }
}

/// 四个只读圆入口：车锁 / 车窗 / 后备箱 / 空调。点击进入车况详页，不做任何写操作。
class _StateCircles extends StatelessWidget {
  const _StateCircles({required this.status, required this.onOpen});

  final VehicleStatus? status;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final locked = status?.isLocked;
    final windows = status?.windowsClosed;
    final trunk = status?.trunkClosed;
    final ac = status?.acOn;

    String stateOf(bool? closed, String ok, String bad) =>
        closed == null ? '—' : (closed ? ok : bad);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        _QuickCircle(
          key: const Key('dash-quick-lock'),
          icon: locked == false
              ? Icons.lock_open_rounded
              : Icons.lock_outline_rounded,
          label: '车锁',
          state: stateOf(locked, '已锁', '未锁'),
          tone: locked == false ? colors.warning : colors.success,
          onTap: onOpen,
        ),
        _QuickCircle(
          key: const Key('dash-quick-window'),
          icon: Icons.window_rounded,
          label: '车窗',
          state: stateOf(windows, '已关', '未关'),
          tone: windows == false ? colors.warning : colors.success,
          onTap: onOpen,
        ),
        _QuickCircle(
          key: const Key('dash-quick-trunk'),
          icon: Icons.luggage_outlined,
          label: '后备箱',
          state: stateOf(trunk, '已关', '未关'),
          tone: trunk == false ? colors.warning : colors.success,
          onTap: onOpen,
        ),
        _QuickCircle(
          key: const Key('dash-quick-ac'),
          icon: Icons.ac_unit_rounded,
          label: '空调',
          state: ac == null ? '—' : (ac ? '已开' : '未开'),
          tone: ac == true ? colors.accent : colors.success,
          onTap: onOpen,
        ),
      ],
    );
  }
}

class _QuickCircle extends StatelessWidget {
  const _QuickCircle({
    super.key,
    required this.icon,
    required this.label,
    required this.state,
    required this.tone,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String state;
  final Color tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = colors.brightness == Brightness.dark;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Material(
          color: colors.card,
          shape: const CircleBorder(),
          elevation: 0,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(alpha: dark ? 0.26 : 0.07),
                    blurRadius: 14,
                    spreadRadius: -4,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Icon(icon, size: 25, color: colors.ink),
            ),
          ),
        ),
        const SizedBox(height: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: colors.ink,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          state,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w500,
            color: tone,
            height: 1.2,
          ),
        ),
      ],
    );
  }
}

class _InfoCards extends StatelessWidget {
  const _InfoCards({
    required this.controller,
    required this.status,
    required this.colors,
    required this.onOpenStatus,
    required this.onOpenEnergy,
  });

  final AppController controller;
  final VehicleStatus? status;
  final AppColors colors;
  final VoidCallback onOpenStatus;
  final VoidCallback onOpenEnergy;

  @override
  Widget build(BuildContext context) {
    final settings = controller.settings;
    final charging = status?.isCharging;
    final chargingLabel = charging == true
        ? '充电中'
        : (charging == false ? '未充电' : '—');
    // 真实车况优先：chrgTrgtSOCVal / altngChrgCrntReq / reserStHour-SpHour；
    // 接口没有这些字段时才回退到本机记录的充电配置。
    final limitPercent =
        status?.chargeLimitPercent?.round() ?? settings.chargeLimitPercent;
    final currentA = status?.chargeCurrentA?.round() ?? settings.chargeCurrentA;
    final String scheduleLabel;
    final hasStatusSchedule = status?.scheduledChargeStart != null ||
        status?.scheduledChargeEnd != null;
    if (hasStatusSchedule) {
      if (status?.scheduledChargeEnabled == false) {
        scheduleLabel = '预约充电 已关闭';
      } else {
        final start = status?.scheduledChargeStart ?? '—';
        final end = status?.scheduledChargeEnd ?? '—';
        final cross = start.compareTo(end) > 0;
        scheduleLabel = '预约 $start–${cross ? '次日 ' : ''}$end';
      }
    } else if (settings.scheduledChargeEnabled) {
      scheduleLabel = '每天 ${settings.scheduledChargeTime} 充至上限';
    } else {
      scheduleLabel = '预约充电 已关闭';
    }

    final energy = controller.energy;
    final summary = energy?.summary;
    final loading = controller.energyLoading;
    final month = controller.selectedMonth;
    final monthShort = _monthShort(month);
    final avg = summary?.avgConsumptionKwhPer100Km;
    final String avgText;
    if (avg != null) {
      avgText = formatNumber(avg, decimals: 1);
    } else if (loading) {
      avgText = '…';
    } else {
      avgText = '—';
    }
    final String sub;
    if (summary != null) {
      final parts = <String>[];
      if (summary.distanceKm != null) {
        parts.add('行驶 ${formatDistance(summary.distanceKm, decimals: 0)}');
      }
      if (summary.chargeKwh != null) {
        parts.add('充电 ${formatKwh(summary.chargeKwh)}');
      }
      sub = parts.isEmpty ? '本月聚合数据' : parts.join(' · ');
    } else if (loading) {
      sub = '正在读取本月能耗…';
    } else {
      sub = '本月暂无聚合数据';
    }

    return SizedBox(
      height: 168,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: _GlassInfoCard(
              tint: colors.accent,
              onTap: onOpenStatus,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '充电设置',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: colors.ink,
                          ),
                        ),
                      ),
                      _MiniTag(text: chargingLabel),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: <Widget>[
                      Text(
                        '$limitPercent',
                        style: TextStyle(
                          fontSize: 29,
                          fontWeight: FontWeight.w800,
                          height: 1.0,
                          letterSpacing: -0.8,
                          color: colors.ink,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                      const SizedBox(width: 1),
                      Text(
                        '%',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: colors.ink,
                          height: 1.0,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          '充电上限',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                            color: colors.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '充电电流 ${currentA}A',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: colors.ink,
                      height: 1.25,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: colors.card.withValues(alpha: 0.82),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: colors.cardBorder),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.schedule_rounded,
                          size: 13,
                          color: colors.accent,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            scheduleLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _GlassInfoCard(
              tint: colors.success,
              onTap: onOpenEnergy,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '本月电耗',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: colors.ink,
                          ),
                        ),
                      ),
                      Text(
                        monthShort,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: colors.textMuted,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          avgText,
                          maxLines: 1,
                          overflow: TextOverflow.fade,
                          softWrap: false,
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                            height: 1.0,
                            letterSpacing: -0.8,
                            color: colors.ink,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          'kWh/100km',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w600,
                            color: colors.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    sub,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      height: 1.35,
                      color: colors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 9),
                  _MiniPill(label: '查看统计', onTap: onOpenEnergy),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _monthShort(String ym) {
    final parts = ym.split('-');
    if (parts.length == 2) {
      final m = int.tryParse(parts[1]);
      if (m != null) return '$m月';
    }
    return ym;
  }
}

class _MiniTag extends StatelessWidget {
  const _MiniTag({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isCharging = text == '充电中';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: isCharging
            ? colors.successSurface
            : colors.card.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isCharging
              ? colors.success.withValues(alpha: 0.25)
              : colors.cardBorder,
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w600,
          color: isCharging ? colors.successInk : colors.textMuted,
          height: 1.2,
        ),
      ),
    );
  }
}

class _GlassInfoCard extends StatelessWidget {
  const _GlassInfoCard({
    required this.child,
    required this.tint,
    required this.onTap,
  });

  final Widget child;
  final Color tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = colors.brightness == Brightness.dark;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.fromLTRB(14, 13, 13, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[
                Color.lerp(colors.card, tint, dark ? 0.14 : 0.10)!,
                colors.card,
              ],
            ),
            border: Border.all(
              color: dark ? colors.cardBorder : Colors.white,
              width: 1,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: const Color(0xFF253D57).withValues(
                  alpha: dark ? 0.30 : 0.08,
                ),
                blurRadius: 18,
                spreadRadius: -4,
                offset: const Offset(0, 8),
              ),
              BoxShadow(
                color: const Color(0xFF253D57).withValues(
                  alpha: dark ? 0.0 : 0.035,
                ),
                blurRadius: 3,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}

class _MiniPill extends StatelessWidget {
  const _MiniPill({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: colors.cardBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: colors.accent,
                height: 1.2,
              ),
            ),
            const SizedBox(width: 2),
            Icon(Icons.arrow_forward_rounded, size: 11, color: colors.accent),
          ],
        ),
      ),
    );
  }
}

/// 底部四个只读快捷入口（充电 / 胎压 / 车况 / 统计），风格对齐 LeapMore。
class _ShortcutRow extends StatelessWidget {
  const _ShortcutRow({
    required this.onOpenStatus,
    required this.onOpenEnergy,
  });

  final VoidCallback onOpenStatus;
  final VoidCallback onOpenEnergy;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final items = <_ShortcutData>[
      _ShortcutData(
        key: const Key('dash-shortcut-charge'),
        icon: Icons.ev_station_outlined,
        title: '充电',
        onTap: onOpenStatus,
      ),
      _ShortcutData(
        key: const Key('dash-shortcut-tire'),
        icon: Icons.tire_repair_outlined,
        title: '胎压',
        onTap: onOpenStatus,
      ),
      _ShortcutData(
        key: const Key('dash-shortcut-status'),
        icon: Icons.directions_car_outlined,
        title: '车况',
        onTap: onOpenStatus,
      ),
      _ShortcutData(
        key: const Key('dash-shortcut-energy'),
        icon: Icons.bar_chart_rounded,
        title: '统计',
        onTap: onOpenEnergy,
      ),
    ];
    return Row(
      children: <Widget>[
        for (final item in items)
          Expanded(
            child: InkWell(
              key: item.key,
              borderRadius: BorderRadius.circular(14),
              onTap: item.onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(item.icon, size: 24, color: colors.ink),
                    const SizedBox(height: 5),
                    Text(
                      item.title,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.ink,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ShortcutData {
  const _ShortcutData({
    required this.key,
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final Key key;
  final IconData icon;
  final String title;
  final VoidCallback onTap;
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.vehicle,
    required this.privacy,
    required this.colorName,
  });

  final Vehicle vehicle;
  final bool privacy;
  final String colorName;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final vin = maskVin(vehicle.vin, privacy: privacy);
    final extra = colorName.trim().isEmpty ? '' : ' · ${colorName.trim()}';
    return Column(
      children: <Widget>[
        Text(
          'MG Go · 只读车况与能耗台账',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: colors.textMuted,
            letterSpacing: 0.2,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'VIN $vin · ${vehicle.relationLabel}$extra',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 10.5,
            color: colors.textFaint,
            letterSpacing: 0.2,
          ),
        ),
      ],
    );
  }
}

class _EmptyVehicle extends StatelessWidget {
  const _EmptyVehicle({required this.controller, required this.syncing});

  final AppController controller;
  final bool syncing;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 22),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(22),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: const Color(0xFF253D57).withValues(
              alpha: colors.brightness == Brightness.dark ? 0.30 : 0.08,
            ),
            blurRadius: 20,
            spreadRadius: -4,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: EmptyState(
        icon: syncing ? Icons.sync_rounded : Icons.directions_car_outlined,
        title: syncing ? '正在同步车辆…' : '还没有车辆数据',
        message: '完成 MG Live 账号登录并同步后，这里会出现你的车辆与车况。',
        action: FilledButton.icon(
          onPressed: syncing ? null : () => controller.refreshAll(force: true),
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: Text(syncing ? '同步中…' : '重新同步'),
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
}
