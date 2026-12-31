import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../core/privacy.dart' show redactForLog;
import '../../core/theme.dart';
import '../../models/app_exception.dart';
import '../../models/energy_models.dart';
import '../../state/app_controller.dart';
import '../widgets/charts.dart';
import '../widgets/energy_widgets.dart';

/// 能耗页：月份切换 + 总览 / 趋势 / 分布 / 驾驶行为 / 充电行为五个子页。
///
/// 数据全部来自 [AppController.energy]（月 / 日聚合），不包含逐次行程、GPS 轨迹
/// 或逐条充电账单；接口缺失的字段显示「—」与「接口未提供」，不臆造数值。
class EnergyPage extends StatefulWidget {
  const EnergyPage({super.key});

  @override
  State<EnergyPage> createState() => _EnergyPageState();
}

enum _EnergyTab {
  overview('总览'),
  trend('趋势'),
  distribution('分布'),
  driving('驾驶行为'),
  charging('充电行为');

  const _EnergyTab(this.label);

  final String label;
}

class _EnergyPageState extends State<EnergyPage> {
  _EnergyTab _tab = _EnergyTab.overview;
  TrendMetric _trendMetric = TrendMetric.energy;
  bool _trendBars = false;

  // ---------------------------------------------------------------------------
  // 交互与数据动作
  // ---------------------------------------------------------------------------

  String _resolveMonth(AppController controller) {
    final String selected = controller.selectedMonth.trim();
    if (selected.isNotEmpty) return selected;
    final String? fromBundle = controller.energy?.month;
    if (fromBundle != null && fromBundle.isNotEmpty) return fromBundle;
    return currentMonthKey();
  }

  String _errorText(Object error) {
    if (error is AppException) return error.userMessage;
    return '操作未完成，请稍后重试。';
  }

  void _showSnack(String message) {
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _handleRefresh(AppController controller) async {
    if (controller.busy || controller.syncing || controller.energyLoading) {
      return;
    }
    try {
      await controller.refreshAll();
    } catch (error) {
      if (!mounted) return;
      _showSnack(_errorText(error));
    }
  }

  Future<void> _changeMonth(
    AppController controller,
    String month, {
    bool force = false,
  }) async {
    if (controller.energyLoading) return;
    if (!force && month == controller.selectedMonth) return;
    try {
      await controller.loadMonth(month, force: force);
    } catch (error) {
      if (!mounted) return;
      _showSnack(_errorText(error));
    }
  }

  Future<void> _retryLoadMonth(AppController controller, String month) async {
    if (controller.energyLoading) return;
    try {
      await controller.loadMonth(month, force: true);
    } catch (error) {
      if (!mounted) return;
      _showSnack(_errorText(error));
    }
  }

  Future<void> _handleTogglePrivacy(AppController controller) async {
    try {
      await controller.togglePrivacy();
    } catch (error) {
      if (!mounted) return;
      _showSnack(_errorText(error));
    }
  }

  List<String> _monthsForPicker(String selected) {
    final Set<String> months = recentMonths(count: 12).toSet();
    if (selected.isNotEmpty) months.add(selected);
    final List<String> list = months.toList()
      ..sort((String a, String b) => b.compareTo(a));
    return list;
  }

  Future<void> _openMonthPicker(
      AppController controller, String current) async {
    if (controller.energyLoading) return;
    final List<String> months = _monthsForPicker(current);
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.of(context).panel,
      builder: (BuildContext sheetContext) => _MonthPickerSheet(
        months: months,
        selected: current,
        currentMonth: currentMonthKey(),
      ),
    );
    if (!mounted || picked == null || picked == current) return;
    await _changeMonth(controller, picked);
  }

  // ---------------------------------------------------------------------------
  // 页面骨架：顶栏 / 月份选择 / 子页签 / 内容
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final AppController controller = context.watch<AppController>();
    final String month = _resolveMonth(controller);
    final bool loading = controller.energyLoading;
    final bool refreshing = controller.busy || controller.syncing;
    final DateTime? lastSync =
        controller.energy?.fetchedAt ?? controller.statusFetchedAt;
    final bool privacy = controller.settings.privacyMode;

    return _EnergySurface(
      child: SafeArea(
        top: true,
        bottom: false,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      Text(
                        '统计',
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
                        tooltip: loading || refreshing ? '正在刷新…' : '刷新能耗数据',
                        busy: loading || refreshing,
                        onPressed: loading || refreshing
                            ? null
                            : () => _handleRefresh(controller),
                      ),
                      const SizedBox(width: 8),
                      EnergyTopButton(
                        icon: privacy
                            ? Icons.visibility_off_rounded
                            : Icons.visibility_rounded,
                        tooltip: privacy ? '关闭隐私模式' : '开启隐私模式',
                        active: privacy,
                        onPressed: () => _handleTogglePrivacy(controller),
                      ),
                      const SizedBox(width: 8),
                      EnergyTopButton(
                        icon: Icons.settings_outlined,
                        tooltip: '设置',
                        onPressed: () => controller.selectTab(3),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      _buildMonthSelector(context, colors, controller, month),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          lastSync != null
                              ? '最后同步 ${relativeSince(lastSync)}'
                              : '仅聚合口径',
                          textAlign: TextAlign.right,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textFaint,
                            fontSize: 11,
                            height: 1.35,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            _buildTabs(context, colors),
            if (loading)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    minHeight: 2.5,
                    color: colors.accent,
                    backgroundColor: colors.cardBorder,
                  ),
                ),
              ),
            Expanded(
              child: _buildBody(context, controller, colors, month),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMonthSelector(
    BuildContext context,
    AppColors colors,
    AppController controller,
    String month,
  ) {
    final bool loading = controller.energyLoading;
    final bool isCurrent = month == currentMonthKey();
    final bool dark = colors.brightness == Brightness.dark;
    return Container(
      height: 40,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(999),
        border: dark
            ? Border.all(color: colors.cardBorder.withValues(alpha: 0.75))
            : null,
        boxShadow: energyCardShadows(colors),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _MonthArrow(
            key: const ValueKey<String>('energy-month-prev'),
            icon: Icons.chevron_left_rounded,
            tooltip: '上一个月',
            onTap: loading
                ? null
                : () => _changeMonth(controller, shiftMonth(month, -1)),
          ),
          InkWell(
            key: const ValueKey<String>('energy-month-picker'),
            onTap: loading ? null : () => _openMonthPicker(controller, month),
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    Icons.calendar_month_outlined,
                    size: 15,
                    color: colors.accent,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    monthLabel(month),
                    style: TextStyle(
                      color: colors.ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.1,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                  const SizedBox(width: 2),
                  if (loading)
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.accent,
                      ),
                    )
                  else
                    Icon(
                      Icons.expand_more_rounded,
                      size: 17,
                      color: colors.textMuted,
                    ),
                ],
              ),
            ),
          ),
          _MonthArrow(
            key: const ValueKey<String>('energy-month-next'),
            icon: Icons.chevron_right_rounded,
            tooltip: isCurrent ? '已是当前月份' : '下一个月',
            onTap: loading || isCurrent
                ? null
                : () => _changeMonth(controller, shiftMonth(month, 1)),
          ),
        ],
      ),
    );
  }

  Widget _buildTabs(BuildContext context, AppColors colors) {
    final bool dark = colors.brightness == Brightness.dark;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(999),
          border: dark
              ? Border.all(color: colors.cardBorder.withValues(alpha: 0.75))
              : null,
          boxShadow: energyCardShadows(colors),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (var i = 0; i < _EnergyTab.values.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(width: 2),
              _TabChip(
                key:
                    ValueKey<String>('energy-tab-${_EnergyTab.values[i].name}'),
                label: _EnergyTab.values[i].label,
                selected: _tab == _EnergyTab.values[i],
                onTap: () => setState(() => _tab = _EnergyTab.values[i]),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppController controller,
    AppColors colors,
    String month,
  ) {
    final EnergyMonthBundle? raw = controller.energy;
    final bool loading = controller.energyLoading;
    final EnergyMonthBundle? bundle =
        (raw != null && (raw.month == month || raw.month.isEmpty)) ? raw : null;

    if (bundle == null && loading) return _buildSkeleton();
    if (bundle == null) {
      return _scroll(
        controller,
        colors,
        <Widget>[
          const SizedBox(height: 6),
          EnergyEmptyCard(
            title: '暂无能耗数据',
            message: '${monthLabel(month)}还没有可展示的能耗数据。可以点击右上角刷新，或切换其他月份。',
            icon: Icons.energy_savings_leaf_outlined,
            actionLabel: '重新加载',
            onAction: () => _retryLoadMonth(controller, month),
          ),
          const SizedBox(height: 16),
          const _DataBoundaryFooter(),
        ],
      );
    }

    final List<Widget> tabChildren = switch (_tab) {
      _EnergyTab.overview =>
        _overviewWidgets(controller, bundle, colors, month),
      _EnergyTab.trend => _trendWidgets(bundle, colors),
      _EnergyTab.distribution => _distributionWidgets(bundle, colors),
      _EnergyTab.driving => _drivingWidgets(bundle, colors),
      _EnergyTab.charging => _chargingWidgets(bundle, colors),
    };

    return _scroll(
      controller,
      colors,
      <Widget>[
        if (bundle.partial) ...<Widget>[
          _PartialDataBanner(bundle: bundle, isDemo: controller.isDemo),
          const SizedBox(height: 12),
        ],
        ...tabChildren,
        const SizedBox(height: 16),
        const _DataBoundaryFooter(),
      ],
    );
  }

  Widget _scroll(
    AppController controller,
    AppColors colors,
    List<Widget> children,
  ) {
    return RefreshIndicator(
      color: colors.accent,
      backgroundColor: colors.card,
      onRefresh: () => _handleRefresh(controller),
      child: ListView(
        // 每个子页独立滚动位置：切换子页时回到顶部。
        key: ValueKey<String>('energy-scroll-${_tab.name}'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 132),
        children: children,
      ),
    );
  }

  Widget _buildSkeleton() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 132),
      children: const <Widget>[
        EnergySkeletonCard(),
        SizedBox(height: 14),
        EnergySkeletonCard(),
        SizedBox(height: 14),
        EnergySkeletonCard(),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 子页 1：总览
  // ---------------------------------------------------------------------------

  List<Widget> _overviewWidgets(
    AppController controller,
    EnergyMonthBundle bundle,
    AppColors colors,
    String month,
  ) {
    if (!bundle.hasData) {
      return <Widget>[
        EnergyEmptyCard(
          title: '${monthLabel(bundle.month)}暂无能耗数据',
          message: '本月没有可用的月度总览、每日趋势、驾驶或充电聚合数据；缺失月份不会以 0 或占位曲线填充。',
          icon: Icons.energy_savings_leaf_outlined,
          actionLabel: '重新加载',
          onAction: () => _retryLoadMonth(controller, month),
        ),
      ];
    }

    final _OverviewData data = _OverviewData.fromBundle(bundle);
    final List<Widget> children = <Widget>[];

    if (data.derived.isNotEmpty) {
      children
        ..add(
          const EnergyInfoBanner(
            tone: EnergyBannerTone.info,
            icon: Icons.calculate_outlined,
            title: '按日汇总',
            message: '月度总览接口缺少的部分指标由每日趋势求和 / 加权推算，对应指标已标注「按日汇总」，不代表接口原始字段。',
          ),
        )
        ..add(const SizedBox(height: 12));
    }

    children
      ..add(_monthHeroCard(bundle, data, colors))
      ..add(const SizedBox(height: 18))
      ..add(
        _GroupTitle(
          title: '本月概览',
          note: '${monthLabel(bundle.month)} · 仅聚合数据',
        ),
      )
      ..add(const SizedBox(height: 10))
      ..add(
        EnergyMetricGrid(
          children: <Widget>[
            EnergyMetricTile(
              label: '本月行驶里程',
              value: data.distanceKm != null
                  ? formatNumber(
                      data.distanceKm,
                      decimals: (data.distanceKm ?? 0) >= 1000 ? 0 : 1,
                    )
                  : null,
              unit: 'km',
              tone: EnergyMetricTone.neutral,
              icon: Icons.route_outlined,
              badge: data.badgeFor('distance'),
              caption: data.captionFor('distance'),
            ),
            EnergyMetricTile(
              label: '总耗电',
              value: data.energyKwh != null
                  ? formatNumber(data.energyKwh, decimals: 1)
                  : null,
              unit: 'kWh',
              tone: EnergyMetricTone.teal,
              icon: Icons.bolt_rounded,
              badge: data.badgeFor('energy'),
              caption: data.captionFor('energy'),
            ),
            EnergyMetricTile(
              label: '平均电耗',
              value: data.avgConsumption != null
                  ? formatNumber(data.avgConsumption, decimals: 1)
                  : null,
              unit: 'kWh/100km',
              tone: EnergyMetricTone.orange,
              icon: Icons.energy_savings_leaf_outlined,
              badge: data.badgeFor('avgConsumption'),
              caption: data.captionFor('avgConsumption'),
            ),
            EnergyMetricTile(
              label: '充电量',
              value: data.chargeKwh != null
                  ? formatNumber(data.chargeKwh, decimals: 1)
                  : null,
              unit: 'kWh',
              tone: EnergyMetricTone.teal,
              icon: Icons.battery_charging_full_rounded,
              badge: data.badgeFor('chargeKwh'),
              caption: data.captionFor('chargeKwh'),
            ),
            EnergyMetricTile(
              label: '充电次数',
              value: data.chargeCount != null
                  ? formatNumber(data.chargeCount, decimals: 0)
                  : null,
              unit: '次',
              icon: Icons.ev_station_outlined,
              badge: data.badgeFor('chargeCount'),
              caption: data.captionFor('chargeCount'),
            ),
            _sixthOverviewTile(data),
          ],
        ),
      )
      ..add(const SizedBox(height: 20))
      ..add(_accumulateSection(bundle.accumulate));

    final Widget? aiCard = _aiDrivingCard(data, colors);
    if (aiCard != null) {
      children
        ..add(const SizedBox(height: 14))
        ..add(aiCard);
    }

    children
      ..add(const SizedBox(height: 14))
      ..add(_monthlySummaryCard(data, colors));
    return children;
  }

  /// 本月汇总大卡：LeapMore 统计页主视觉 —— 纯白卡 + 浅绿图标块 + 墨色大数字 +
  /// 薄荷色迷你柱图 + 三枚小读数；缺失指标显示「—」，不补 0。
  Widget _monthHeroCard(
    EnergyMonthBundle bundle,
    _OverviewData data,
    AppColors colors,
  ) {
    final List<EnergyDay> days = <EnergyDay>[...bundle.trend.days]
      ..sort((EnergyDay a, EnergyDay b) => a.date.compareTo(b.date));
    final List<double?> dailyDistance =
        days.map((EnergyDay d) => d.distanceKm).toList(growable: false);
    final List<double> validDistance = dailyDistance
        .whereType<double>()
        .where((double v) => v.isFinite && v >= 0)
        .toList(growable: false);
    final bool hasSpark = validDistance.isNotEmpty;
    final double? distance = data.distanceKm;
    final String distanceText = distance != null
        ? formatNumber(distance, decimals: distance >= 1000 ? 0 : 1)
        : '—';
    final bool distanceDerived = data.derived.contains('distance');
    final String caption;
    if (distance == null) {
      caption = '接口未提供本月里程';
    } else if (hasSpark) {
      final double total =
          validDistance.fold<double>(0, (double a, double b) => a + b);
      caption =
          '日均 ${formatNumber(total / validDistance.length, decimals: 1)} km · ${validDistance.length} 天有里程数据';
    } else if (data.activeDays != null) {
      caption = '${data.activeDays} 天有数据';
    } else {
      caption = '来自月度总览';
    }

    final TextStyle dateStyle = TextStyle(
      color: colors.textFaint,
      fontSize: 10,
      fontWeight: FontWeight.w600,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );

    Widget stat(String label, String? value, String unit) {
      final bool missing = value == null;
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textMuted,
                fontSize: 11,
                fontWeight: FontWeight.w500,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text.rich(
                TextSpan(
                  children: <InlineSpan>[
                    TextSpan(
                      text: missing ? '—' : value,
                      style: TextStyle(
                        color: missing ? colors.textFaint : colors.ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                        letterSpacing: -0.3,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                    if (!missing)
                      TextSpan(
                        text: ' $unit',
                        style: TextStyle(
                          color: colors.textMuted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
                maxLines: 1,
              ),
            ),
          ],
        ),
      );
    }

    return EnergyCard(
      radius: 22,
      padding: const EdgeInsets.fromLTRB(18, 17, 18, 17),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const _PastelIcon(
                icon: Icons.route_outlined,
                tone: _PastelTone.mint,
                size: 36,
                iconSize: 18,
              ),
              const SizedBox(width: 10),
              Text(
                '本月行驶',
                style: TextStyle(
                  color: colors.ink,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  height: 1.2,
                ),
              ),
              const Spacer(),
              if (distanceDerived)
                EnergyPill(
                  label: '按日汇总',
                  color: colors.warning,
                  dense: true,
                )
              else
                Text(
                  '仅聚合口径',
                  style: TextStyle(
                    color: colors.textFaint,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    distanceText,
                    style: TextStyle(
                      color: distance == null ? colors.textFaint : colors.ink,
                      fontSize: 42,
                      fontWeight: FontWeight.w800,
                      height: 1.0,
                      letterSpacing: -1.8,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
              ),
              if (distance != null)
                Padding(
                  padding: const EdgeInsets.only(left: 5, bottom: 5),
                  child: Text(
                    'km',
                    style: TextStyle(
                      color: colors.textMuted,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      height: 1.1,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            caption,
            style: TextStyle(
              color: colors.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w500,
              height: 1.4,
            ),
          ),
          if (hasSpark) ...<Widget>[
            const SizedBox(height: 14),
            _MintSparkBars(
              values: dailyDistance,
              height: 54,
              semanticLabel: '本月逐日里程',
              unit: 'km',
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Text(
                  '${two(days.first.date.month)}/${two(days.first.date.day)}',
                  style: dateStyle,
                ),
                const Spacer(),
                Text(
                  '本月逐日里程',
                  style: TextStyle(
                    color: colors.textMuted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Text(
                  '${two(days.last.date.month)}/${two(days.last.date.day)}',
                  style: dateStyle,
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Container(
            height: 1,
            color: colors.cardBorder.withValues(alpha: 0.7),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              stat(
                '能耗合计',
                data.energyKwh != null
                    ? formatNumber(data.energyKwh, decimals: 1)
                    : null,
                'kWh',
              ),
              const SizedBox(width: 10),
              stat(
                '百公里电耗',
                data.avgConsumption != null
                    ? formatNumber(data.avgConsumption, decimals: 1)
                    : null,
                'kWh/100km',
              ),
              const SizedBox(width: 10),
              stat(
                '充电合计',
                data.chargeKwh != null
                    ? formatNumber(data.chargeKwh, decimals: 1)
                    : null,
                'kWh',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sixthOverviewTile(_OverviewData data) {
    final double? minutes = data.drivingDurationMinutes;
    if (minutes != null) {
      final bool asHours = minutes >= 60;
      return EnergyMetricTile(
        label: '驾驶时长',
        value: asHours
            ? formatNumber(minutes / 60, decimals: 1)
            : formatNumber(minutes, decimals: 0),
        unit: asHours ? '小时' : '分钟',
        tone: EnergyMetricTone.orange,
        icon: Icons.schedule_rounded,
        caption: '来自月度总览',
      );
    }
    return EnergyMetricTile(
      label: '活跃天数',
      value: data.activeDays != null
          ? formatNumber(data.activeDays, decimals: 0)
          : null,
      unit: '天',
      tone: EnergyMetricTone.teal,
      icon: Icons.calendar_today_outlined,
      badge: data.badgeFor('activeDays'),
      caption: data.captionFor('activeDays'),
    );
  }

  /// 累计数据：LeapMore 式三枚独立白卡（图标块 + 标签 + 大数字），不再塞进灰底内嵌格。
  Widget _accumulateSection(EnergyAccumulate acc) {
    final bool hasAny = acc.totalDistanceKm != null ||
        acc.totalEnergyKwh != null ||
        acc.totalChargeKwh != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _GroupTitle(
          title: '累计数据',
          note: hasAny
              ? (acc.updatedAt != null
                  ? '更新于 ${formatShortDateTime(acc.updatedAt)}'
                  : '来自累计接口')
              : '来自累计接口',
        ),
        const SizedBox(height: 10),
        if (!hasAny)
          const EnergyCard(
            padding: EdgeInsets.all(14),
            child: EnergyInfoBanner(
              tone: EnergyBannerTone.info,
              icon: Icons.info_outline_rounded,
              message: '接口未提供累计数据（总里程 / 总耗电 / 总充电），不以 0 代替。',
            ),
          )
        else
          EnergyMetricGrid(
            columns: 3,
            children: <Widget>[
              EnergyMetricTile(
                dense: true,
                label: '总里程',
                value: _fmtNum(acc.totalDistanceKm, decimals: 0),
                unit: 'km',
                tone: EnergyMetricTone.orange,
                icon: Icons.route_outlined,
              ),
              EnergyMetricTile(
                dense: true,
                label: '总耗电',
                value: _fmtNum(acc.totalEnergyKwh, decimals: 1),
                unit: 'kWh',
                tone: EnergyMetricTone.teal,
                icon: Icons.bolt_rounded,
              ),
              EnergyMetricTile(
                dense: true,
                label: '总充电',
                value: _fmtNum(acc.totalChargeKwh, decimals: 1),
                unit: 'kWh',
                icon: Icons.battery_charging_full_rounded,
              ),
            ],
          ),
      ],
    );
  }

  Widget? _aiDrivingCard(_OverviewData data, AppColors colors) {
    final double? aiKm = data.aiDrivingKm;
    final double? ratio = data.aiRatio;
    if (aiKm == null && ratio == null) return null;
    final List<String> parts = <String>[];
    if (aiKm != null) parts.add('AI 辅助里程 ${formatDistance(aiKm, decimals: 1)}');
    if (ratio != null && aiKm != null) {
      if (data.distanceKm != null && data.distanceKm! > 0) {
        parts.add('÷ 本月里程 ${formatDistance(data.distanceKm, decimals: 1)}');
      }
    } else if (ratio != null && aiKm == null) {
      parts.add('占比来自接口');
    }
    if (data.derived.contains('aiDrivingKm')) parts.add('按日汇总');
    return EnergyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const _SectionHeading(
            icon: Icons.auto_awesome_outlined,
            tone: _PastelTone.lavender,
            title: '驾驶方式',
            note: 'AI 辅助',
          ),
          const SizedBox(height: 12),
          EnergyRatioRow(
            label: 'AI 辅助里程占比',
            value:
                ratio != null ? formatPercent(ratio * 100, decimals: 1) : '—',
            fraction: ratio,
            color: colors.accent,
            caption: parts.isEmpty ? null : parts.join(' · '),
          ),
        ],
      ),
    );
  }

  Widget _monthlySummaryCard(_OverviewData data, AppColors colors) {
    final bool hasAny = data.avgSpeedKmh != null ||
        data.maxSpeedKmh != null ||
        data.rapidAccelCount != null ||
        data.rapidDecelCount != null ||
        data.rapidTurnCount != null ||
        data.activeDays != null;
    return EnergyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const _SectionHeading(
            icon: Icons.insights_rounded,
            tone: _PastelTone.lavender,
            title: '月度摘要',
            note: '车速与驾驶事件',
          ),
          const SizedBox(height: 12),
          if (!hasAny)
            const EnergyInfoBanner(
              tone: EnergyBannerTone.info,
              icon: Icons.info_outline_rounded,
              message: '接口未提供月度摘要（平均 / 最高车速、驾驶事件、活跃天数）。',
            )
          else
            EnergyMetricGrid(
              children: <Widget>[
                EnergyMetricTile(
                  embedded: true,
                  dense: true,
                  label: '平均车速',
                  value: _fmtNum(data.avgSpeedKmh, decimals: 1),
                  unit: 'km/h',
                  tone: EnergyMetricTone.neutral,
                  icon: Icons.speed_rounded,
                ),
                EnergyMetricTile(
                  embedded: true,
                  dense: true,
                  label: '最高车速',
                  value: _fmtNum(data.maxSpeedKmh, decimals: 1),
                  unit: 'km/h',
                  tone: EnergyMetricTone.orange,
                  icon: Icons.trending_up_rounded,
                ),
                EnergyMetricTile(
                  embedded: true,
                  dense: true,
                  label: '急加速',
                  value: data.rapidAccelCount != null
                      ? formatNumber(data.rapidAccelCount, decimals: 0)
                      : null,
                  unit: '次',
                  tone: EnergyMetricTone.orange,
                  icon: Icons.bolt_rounded,
                  badge: data.badgeFor('rapidAccel'),
                ),
                EnergyMetricTile(
                  embedded: true,
                  dense: true,
                  label: '急减速',
                  value: data.rapidDecelCount != null
                      ? formatNumber(data.rapidDecelCount, decimals: 0)
                      : null,
                  unit: '次',
                  tone: EnergyMetricTone.teal,
                  icon: Icons.trending_down_rounded,
                  badge: data.badgeFor('rapidDecel'),
                ),
                EnergyMetricTile(
                  embedded: true,
                  dense: true,
                  label: '急转弯',
                  value: data.rapidTurnCount != null
                      ? formatNumber(data.rapidTurnCount, decimals: 0)
                      : null,
                  unit: '次',
                  icon: Icons.rotate_right_rounded,
                ),
                EnergyMetricTile(
                  embedded: true,
                  dense: true,
                  label: '活跃天数',
                  value: data.activeDays != null
                      ? formatNumber(data.activeDays, decimals: 0)
                      : null,
                  unit: '天',
                  tone: EnergyMetricTone.teal,
                  icon: Icons.calendar_today_outlined,
                  badge: data.badgeFor('activeDays'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 子页 2：趋势
  // ---------------------------------------------------------------------------

  List<Widget> _trendWidgets(EnergyMonthBundle bundle, AppColors colors) {
    final List<EnergyDay> days = <EnergyDay>[...bundle.trend.days]
      ..sort((EnergyDay a, EnergyDay b) => a.date.compareTo(b.date));
    final bool hasAnyDay = days.any(
      (EnergyDay d) =>
          d.hasData ||
          d.avgConsumptionKwhPer100Km != null ||
          d.aiDrivingKm != null ||
          d.avgSpeedKmh != null,
    );
    if (days.isEmpty || !hasAnyDay) {
      return <Widget>[
        EnergyEmptyCard(
          title: '暂无每日趋势数据',
          message: '${monthLabel(bundle.month)}没有按日聚合的趋势数据；接口未提供时不会生成占位曲线。',
          icon: Icons.show_chart_rounded,
        ),
      ];
    }

    final bool isEnergy = _trendMetric == TrendMetric.energy;
    final List<TrendPoint> points = days.map((EnergyDay d) {
      final double? value =
          isEnergy ? d.energyKwh : dailyConsumptionKwhPer100Km(d);
      return (
        label: '${two(d.date.month)}/${two(d.date.day)}',
        value: value,
      );
    }).toList(growable: false);
    final int derivedDays = isEnergy
        ? 0
        : days
            .where(
              (EnergyDay d) =>
                  d.avgConsumptionKwhPer100Km == null &&
                  dailyConsumptionKwhPer100Km(d) != null,
            )
            .length;

    String? chartNote;
    if (isEnergy) {
      final List<double> values = days
          .map((EnergyDay d) => d.energyKwh)
          .whereType<double>()
          .where((double v) => v.isFinite)
          .toList(growable: false);
      if (values.isNotEmpty) {
        final double total =
            values.fold<double>(0, (double a, double b) => a + b);
        chartNote = '合计 ${formatNumber(total, decimals: 1)} kWh';
      }
    } else {
      final ({double? value, bool weighted}) agg = _aggregateConsumption(days);
      if (agg.value != null) {
        chartNote =
            '${agg.weighted ? '加权' : '日均'} ${formatNumber(agg.value, decimals: 1)} kWh/100km';
      }
    }

    final List<EnergyDay> recent =
        days.length > 7 ? days.sublist(days.length - 7) : days;
    final List<EnergyDay> recentDesc = recent.reversed.toList(growable: false);

    return <Widget>[
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          _SegmentedPills<TrendMetric>(
            values: const <TrendMetric>[
              TrendMetric.energy,
              TrendMetric.consumption
            ],
            selected: _trendMetric,
            labelOf: (TrendMetric m) =>
                m == TrendMetric.energy ? '能耗 kWh' : '电耗 kWh/100km',
            onChanged: (TrendMetric m) => setState(() => _trendMetric = m),
            keyPrefix: 'energy-trend-metric',
          ),
          _SegmentedPills<bool>(
            values: const <bool>[false, true],
            selected: _trendBars,
            labelOf: (bool b) => b ? '柱状' : '折线',
            iconOf: (bool b) =>
                b ? Icons.bar_chart_rounded : Icons.show_chart_rounded,
            onChanged: (bool b) => setState(() => _trendBars = b),
            keyPrefix: 'energy-trend-chart',
          ),
        ],
      ),
      if (derivedDays > 0) ...<Widget>[
        const SizedBox(height: 10),
        EnergyInfoBanner(
          tone: EnergyBannerTone.info,
          icon: Icons.calculate_outlined,
          message:
              '有 $derivedDays 天电耗由「当日能耗 ÷ 当日里程 × 100」推算（接口未直接给出每日电耗），仅供参考。',
        ),
      ],
      const SizedBox(height: 12),
      EnergyCard(
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _SectionHeading(
              icon: isEnergy
                  ? Icons.show_chart_rounded
                  : Icons.energy_savings_leaf_outlined,
              tone: _PastelTone.blue,
              title: isEnergy ? '每日能耗趋势' : '每日电耗趋势',
              note: chartNote,
            ),
            const SizedBox(height: 12),
            EnergyTrendChart(
              points: points,
              bars: _trendBars,
              unit: isEnergy ? 'kWh' : 'kWh/100km',
              seriesLabel: isEnergy ? '能耗' : '电耗',
              height: 240,
              emptyTitle: isEnergy ? '暂无每日能耗' : '暂无每日电耗',
              emptyMessage: isEnergy
                  ? '所选月份的趋势数据中没有每日能耗（kWh）。'
                  : '所选月份的趋势数据中没有每日电耗（kWh/100km）。',
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      EnergyCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const _SectionHeading(
              icon: Icons.calendar_month_outlined,
              tone: _PastelTone.mint,
              title: '最近 7 天',
              note: '逐日明细 · 缺失显示「—」',
            ),
            const SizedBox(height: 12),
            _RecentDaysTable(days: recentDesc, colors: colors),
          ],
        ),
      ),
    ];
  }

  ({double? value, bool weighted}) _aggregateConsumption(List<EnergyDay> days) {
    double energy = 0;
    double distance = 0;
    var hasEnergy = false;
    var hasDistance = false;
    for (final EnergyDay d in days) {
      final double? e = d.energyKwh;
      if (e != null && e.isFinite) {
        energy += e;
        hasEnergy = true;
      }
      final double? dist = d.distanceKm;
      if (dist != null && dist.isFinite) {
        distance += dist;
        hasDistance = true;
      }
    }
    if (hasEnergy && hasDistance && distance > 0) {
      return (value: energy / distance * 100, weighted: true);
    }
    double weightedSum = 0;
    double weight = 0;
    double simple = 0;
    var count = 0;
    for (final EnergyDay d in days) {
      final double? c = dailyConsumptionKwhPer100Km(d);
      if (c == null || !c.isFinite) continue;
      count++;
      simple += c;
      final double w =
          (d.distanceKm != null && d.distanceKm! > 0) ? d.distanceKm! : 0;
      if (w > 0) {
        weightedSum += c * w;
        weight += w;
      }
    }
    if (weight > 0) return (value: weightedSum / weight, weighted: true);
    if (count > 0) return (value: simple / count, weighted: false);
    return (value: null, weighted: false);
  }

  // ---------------------------------------------------------------------------
  // 子页 3：分布
  // ---------------------------------------------------------------------------

  List<Widget> _distributionWidgets(
      EnergyMonthBundle bundle, AppColors colors) {
    final EnergyBreakdown b = bundle.breakdown;
    final bool hasSegments =
        b.segments.any((EnergySegment s) => s.label.trim().isNotEmpty);
    if (!b.hasData || !hasSegments) {
      return const <Widget>[
        EnergyEmptyCard(
          title: '接口未提供分项能耗数据',
          message: '月度总览没有可直接拆分的分项字段；本应用不会凭空拆分或虚构占比。',
          icon: Icons.donut_large_rounded,
        ),
      ];
    }
    return <Widget>[
      if (b.estimated) ...<Widget>[
        const EnergyInfoBanner(
          tone: EnergyBannerTone.warning,
          icon: Icons.calculate_outlined,
          title: '按日汇总估算',
          message: '分项占比由每日聚合数据推算，并非接口直接返回的分项原值，仅供趋势参考。',
        ),
        const SizedBox(height: 12),
      ],
      EnergyCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _SectionHeading(
              icon: Icons.donut_large_rounded,
              tone: _PastelTone.lavender,
              title: '分项能耗构成',
              note:
                  '共 ${b.segments.length} 项 · 合计 ${formatNumber(b.totalKwh, decimals: 1)} kWh',
            ),
            const SizedBox(height: 16),
            EnergyDistributionChart(breakdown: b),
          ],
        ),
      ),
      const SizedBox(height: 12),
      const EnergyInfoBanner(
        tone: EnergyBannerTone.info,
        icon: Icons.info_outline_rounded,
        message: '各分项占比 = 分项电量 ÷ 分项合计；分项合计与月度总耗电可能存在统计口径差异。',
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // 子页 4：驾驶行为
  // ---------------------------------------------------------------------------

  List<Widget> _drivingWidgets(EnergyMonthBundle bundle, AppColors colors) {
    final DrivingBehavior? d = bundle.driving;
    final List<Widget> children = <Widget>[];

    if (d == null) {
      children.add(
        const EnergyEmptyCard(
          title: '接口未提供驾驶行为数据',
          message: '本月没有返回驾驶行为接口数据；不展示推断评分或占位数值。',
          icon: Icons.directions_car_outlined,
        ),
      );
    } else {
      final bool asHours =
          d.drivingDurationMinutes != null && d.drivingDurationMinutes! >= 60;
      final Widget? aiCard = _drivingAiCard(d, colors);

      children
        ..add(
          _GroupTitle(
            title: '里程与车速',
            note: '${monthLabel(bundle.month)} · 来自驾驶行为接口',
          ),
        )
        ..add(const SizedBox(height: 10))
        ..add(
          EnergyMetricGrid(
            children: <Widget>[
              EnergyMetricTile(
                label: '月度里程',
                value: _fmtNum(d.distanceKm, decimals: 1),
                unit: 'km',
                tone: EnergyMetricTone.orange,
                icon: Icons.route_outlined,
              ),
              EnergyMetricTile(
                label: '驾驶时长',
                value: d.drivingDurationMinutes == null
                    ? null
                    : (asHours
                        ? formatNumber(d.drivingDurationMinutes! / 60,
                            decimals: 1)
                        : formatNumber(d.drivingDurationMinutes, decimals: 0)),
                unit: d.drivingDurationMinutes == null
                    ? null
                    : (asHours ? '小时' : '分钟'),
                tone: EnergyMetricTone.neutral,
                icon: Icons.schedule_rounded,
              ),
              EnergyMetricTile(
                label: '平均车速',
                value: _fmtNum(d.avgSpeedKmh, decimals: 1),
                unit: 'km/h',
                tone: EnergyMetricTone.teal,
                icon: Icons.speed_rounded,
              ),
              EnergyMetricTile(
                label: '最高车速',
                value: _fmtNum(d.maxSpeedKmh, decimals: 1),
                unit: 'km/h',
                tone: EnergyMetricTone.orange,
                icon: Icons.trending_up_rounded,
              ),
            ],
          ),
        );

      if (aiCard != null) {
        children
          ..add(const SizedBox(height: 12))
          ..add(aiCard);
      }

      children
        ..add(const SizedBox(height: 18))
        ..add(const _GroupTitle(title: '驾驶事件', note: '次数为月度累计'))
        ..add(const SizedBox(height: 10))
        ..add(
          EnergyMetricGrid(
            children: <Widget>[
              EnergyMetricTile(
                label: '急加速',
                value: d.rapidAccelCount != null
                    ? formatNumber(d.rapidAccelCount, decimals: 0)
                    : null,
                unit: '次',
                tone: EnergyMetricTone.orange,
                icon: Icons.bolt_rounded,
              ),
              EnergyMetricTile(
                label: '急减速',
                value: d.rapidDecelCount != null
                    ? formatNumber(d.rapidDecelCount, decimals: 0)
                    : null,
                unit: '次',
                tone: EnergyMetricTone.teal,
                icon: Icons.trending_down_rounded,
              ),
              EnergyMetricTile(
                label: '急转弯',
                value: d.rapidTurnCount != null
                    ? formatNumber(d.rapidTurnCount, decimals: 0)
                    : null,
                unit: '次',
                icon: Icons.rotate_right_rounded,
              ),
              EnergyMetricTile(
                label: '超速',
                value: d.overspeedCount != null
                    ? formatNumber(d.overspeedCount, decimals: 0)
                    : null,
                unit: '次',
                tone: EnergyMetricTone.orange,
                icon: Icons.speed_rounded,
              ),
              EnergyMetricTile(
                label: '急加速 / 百公里',
                value: d.rapidAccelPer100Km != null
                    ? formatNumber(d.rapidAccelPer100Km, decimals: 2)
                    : null,
                unit: '次/100km',
                icon: Icons.bolt_rounded,
                tone: EnergyMetricTone.neutral,
                caption: '急加速次数 × 100 ÷ 里程',
              ),
              EnergyMetricTile(
                label: '行驶能耗',
                value: _fmtNum(d.energyKwh, decimals: 1),
                unit: 'kWh',
                tone: EnergyMetricTone.teal,
                icon: Icons.energy_savings_leaf_outlined,
                caption: '月度行驶耗电',
              ),
            ],
          ),
        );
    }

    final Widget? spark = _sparkCard(
      bundle: bundle,
      colors: colors,
      pick: (EnergyDay day) => day.distanceKm,
      title: '近 14 天行驶里程',
      unit: 'km',
      note: '来自每日趋势 · 按日汇总',
    );
    if (d != null && spark != null) {
      children
        ..add(const SizedBox(height: 18))
        ..add(spark);
    }

    children
      ..add(const SizedBox(height: 18))
      ..add(_drivingAdviceCard(colors));
    return children;
  }

  Widget? _drivingAiCard(DrivingBehavior d, AppColors colors) {
    final double? aiKm = d.aiDrivingKm;
    final double? rawRatio = d.aiDrivingRatio;
    double? interfaceRatio;
    if (rawRatio != null && rawRatio.isFinite) {
      final double normalized = rawRatio > 1 ? rawRatio / 100 : rawRatio;
      interfaceRatio = normalized.clamp(0.0, 1.0).toDouble();
    }
    final double? distance = d.distanceKm;
    double? computedRatio;
    if (aiKm != null && distance != null && distance > 0) {
      computedRatio = (aiKm / distance).clamp(0.0, 1.0).toDouble();
    }
    final double? ratio = interfaceRatio ?? computedRatio;
    if (aiKm == null && ratio == null) return null;

    final List<String> parts = <String>[];
    if (aiKm != null) parts.add('AI 辅助里程 ${formatDistance(aiKm, decimals: 1)}');
    if (ratio != null) {
      parts.add(
        interfaceRatio != null ? '占比来自驾驶行为接口' : 'AI 辅助里程 ÷ 月度里程',
      );
    }
    return EnergyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const _SectionHeading(
            icon: Icons.auto_awesome_outlined,
            tone: _PastelTone.lavender,
            title: 'AI 辅助驾驶',
            note: '有数据时显示',
          ),
          const SizedBox(height: 12),
          EnergyRatioRow(
            label: 'AI 辅助里程占比',
            value:
                ratio != null ? formatPercent(ratio * 100, decimals: 1) : '—',
            fraction: ratio,
            color: colors.accent,
            caption: parts.isEmpty ? null : parts.join(' · '),
          ),
        ],
      ),
    );
  }

  Widget _drivingAdviceCard(AppColors colors) {
    const List<(IconData, String, String)> tips = <(IconData, String, String)>[
      (
        Icons.play_circle_outline_rounded,
        '平稳起步',
        '缓踩加速踏板，避免频繁急加速；起步越柔和，瞬时电耗越低。',
      ),
      (
        Icons.timeline_rounded,
        '提前预判',
        '与前车保持距离，提前松开电门滑行，让动能回收承担减速。',
      ),
      (
        Icons.speed_rounded,
        '控制车速',
        '高速行驶时风阻明显增大，按道路限速平稳行驶更省电。',
      ),
      (
        Icons.battery_charging_full_rounded,
        '善用动能回收',
        '在安全前提下使用合适的回收强度，把减速能量还给电池。',
      ),
      (
        Icons.tire_repair_rounded,
        '检查胎压',
        '胎压偏低会增加滚动阻力与能耗，按车门标牌建议值定期检查。',
      ),
    ];
    const List<_PastelTone> tipTones = <_PastelTone>[
      _PastelTone.mint,
      _PastelTone.blue,
      _PastelTone.peach,
      _PastelTone.lavender,
      _PastelTone.mint,
    ];
    return EnergyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const _SectionHeading(
            icon: Icons.eco_outlined,
            tone: _PastelTone.mint,
            title: '温和驾驶建议',
            note: '静态科普 · 不构成驾驶评分',
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < tips.length; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == tips.length - 1 ? 0 : 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _PastelIcon(
                    icon: tips[i].$1,
                    tone: tipTones[i],
                    size: 30,
                    iconSize: 15,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          tips[i].$2,
                          style: TextStyle(
                            color: colors.ink,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tips[i].$3,
                          style: TextStyle(
                            color: colors.textMuted,
                            fontSize: 11.5,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Text(
            '以上为一般性节能科普，不基于个人驾驶数据打分，也不代表官方结论。',
            style: TextStyle(
              color: colors.textFaint,
              fontSize: 10.5,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 子页 5：充电行为
  // ---------------------------------------------------------------------------

  List<Widget> _chargingWidgets(EnergyMonthBundle bundle, AppColors colors) {
    final ChargingBehavior? c = bundle.charging;
    final EnergySummary? s = bundle.summary;

    final int? count = c?.chargeCount ?? s?.chargeCount;
    final bool countFromSummary =
        c?.chargeCount == null && s?.chargeCount != null;
    final double? kwh = c?.chargedKwh ?? s?.chargeKwh;
    final bool kwhFromSummary = c?.chargedKwh == null && s?.chargeKwh != null;
    final double? hours = c?.chargeDurationHours ?? s?.chargeDurationHours;
    final bool hoursFromSummary =
        c?.chargeDurationHours == null && s?.chargeDurationHours != null;
    final double? avgPower = c?.avgPowerKw ?? c?.derivedAvgPowerKw;
    final bool avgDerived =
        c?.avgPowerKw == null && c?.derivedAvgPowerKw != null;
    final double? maxPower = c?.maxPowerKw;
    final int? chargeDays = c?.chargeDays;
    final int? fast = c?.fastCount;
    final int? slow = c?.slowCount;

    final bool hasAny = count != null ||
        kwh != null ||
        hours != null ||
        avgPower != null ||
        maxPower != null ||
        chargeDays != null ||
        fast != null ||
        slow != null;

    final List<Widget> children = <Widget>[
      const EnergyInfoBanner(
        tone: EnergyBannerTone.info,
        icon: Icons.receipt_long_outlined,
        message: '数据为月/日聚合口径，不含逐次行程与逐条充电账单；不提供电费、电价或充电站信息。',
      ),
    ];

    if (!hasAny) {
      children
        ..add(const SizedBox(height: 12))
        ..add(
          const EnergyEmptyCard(
            title: '接口未提供充电行为数据',
            message: '本月没有返回充电次数、充电量或充电时长；缺失项不会以 0 代替。',
            icon: Icons.ev_station_outlined,
          ),
        );
      return children;
    }

    final bool usedSummary =
        countFromSummary || kwhFromSummary || hoursFromSummary;
    if (usedSummary) {
      children
        ..add(const SizedBox(height: 10))
        ..add(
          const EnergyInfoBanner(
            tone: EnergyBannerTone.info,
            icon: Icons.info_outline_rounded,
            message: '部分字段来自月度总览（充电行为接口未提供这些字段）。',
          ),
        );
    }

    children
      ..add(const SizedBox(height: 14))
      ..add(
        _GroupTitle(
          title: '充电概览',
          note: '${monthLabel(bundle.month)} · 仅聚合数据',
        ),
      )
      ..add(const SizedBox(height: 10))
      ..add(
        EnergyMetricGrid(
          children: <Widget>[
            EnergyMetricTile(
              label: '充电次数',
              value: count != null ? formatNumber(count, decimals: 0) : null,
              unit: '次',
              tone: EnergyMetricTone.orange,
              icon: Icons.ev_station_outlined,
              caption: countFromSummary ? '来自月度总览' : null,
            ),
            EnergyMetricTile(
              label: '充电量',
              value: kwh != null ? formatNumber(kwh, decimals: 1) : null,
              unit: 'kWh',
              tone: EnergyMetricTone.teal,
              icon: Icons.bolt_rounded,
              caption: kwhFromSummary ? '来自月度总览' : null,
            ),
            EnergyMetricTile(
              label: '充电时长',
              value: hours != null ? formatNumber(hours, decimals: 1) : null,
              unit: '小时',
              tone: EnergyMetricTone.neutral,
              icon: Icons.schedule_rounded,
              caption: hoursFromSummary ? '来自月度总览' : null,
            ),
            EnergyMetricTile(
              label: '充电天数',
              value: chargeDays != null
                  ? formatNumber(chargeDays, decimals: 0)
                  : null,
              unit: '天',
              icon: Icons.calendar_today_outlined,
            ),
            EnergyMetricTile(
              label: '平均充电功率',
              value:
                  avgPower != null ? formatNumber(avgPower, decimals: 1) : null,
              unit: 'kW',
              icon: Icons.speed_rounded,
              badge: avgDerived ? '推算' : null,
              caption: avgDerived ? '由充电量 ÷ 充电时长计算' : null,
            ),
            EnergyMetricTile(
              label: '最大充电功率',
              value:
                  maxPower != null ? formatNumber(maxPower, decimals: 1) : null,
              unit: 'kW',
              tone: EnergyMetricTone.orange,
              icon: Icons.offline_bolt_outlined,
            ),
            if (fast != null || slow != null) ...<Widget>[
              EnergyMetricTile(
                label: '快充次数',
                value: fast != null ? formatNumber(fast, decimals: 0) : null,
                unit: '次',
                tone: EnergyMetricTone.orange,
                icon: Icons.flash_on_rounded,
              ),
              EnergyMetricTile(
                label: '慢充次数',
                value: slow != null ? formatNumber(slow, decimals: 0) : null,
                unit: '次',
                icon: Icons.nightlight_outlined,
              ),
            ],
          ],
        ),
      );

    if (fast != null && slow != null && (fast + slow) > 0) {
      final int total = fast + slow;
      children
        ..add(const SizedBox(height: 12))
        ..add(
          EnergyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const _SectionHeading(
                  icon: Icons.pie_chart_outline_rounded,
                  tone: _PastelTone.peach,
                  title: '充电结构',
                  note: '按次数占比',
                ),
                const SizedBox(height: 12),
                EnergyRatioRow(
                  label: '快充占比',
                  value: formatPercent(fast / total * 100, decimals: 0),
                  fraction: fast / total,
                  color: colors.accent,
                  caption: '快充 $fast 次 · 慢充 $slow 次',
                ),
              ],
            ),
          ),
        );
    }

    final Widget? spark = _sparkCard(
      bundle: bundle,
      colors: colors,
      pick: (EnergyDay day) => day.chargeKwh,
      title: '近 14 天充电量',
      unit: 'kWh',
      note: '来自每日趋势 · 按日汇总',
    );
    if (spark != null) {
      children
        ..add(const SizedBox(height: 12))
        ..add(spark);
    }
    return children;
  }

  // ---------------------------------------------------------------------------
  // 共用：近 N 天迷你柱状卡
  // ---------------------------------------------------------------------------

  Widget? _sparkCard({
    required EnergyMonthBundle bundle,
    required AppColors colors,
    required double? Function(EnergyDay day) pick,
    required String title,
    required String unit,
    required String note,
    int count = 14,
  }) {
    final List<EnergyDay> sorted = <EnergyDay>[...bundle.trend.days]
      ..sort((EnergyDay a, EnergyDay b) => a.date.compareTo(b.date));
    if (sorted.isEmpty) return null;
    final List<EnergyDay> days =
        sorted.length > count ? sorted.sublist(sorted.length - count) : sorted;
    final List<double?> values =
        days.map((EnergyDay d) => pick(d)).toList(growable: false);
    final List<double> valid = values
        .whereType<double>()
        .where((double v) => v.isFinite)
        .toList(growable: false);
    if (valid.isEmpty) return null;
    final double maxValue = valid.reduce((double a, double b) => a > b ? a : b);
    final DateTime first = days.first.date;
    final DateTime last = days.last.date;
    final TextStyle dateStyle = TextStyle(
      color: colors.textFaint,
      fontSize: 10,
      fontWeight: FontWeight.w600,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    return EnergyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _SectionHeading(
            icon: Icons.bar_chart_rounded,
            tone: _PastelTone.mint,
            title: title,
            note: note,
          ),
          const SizedBox(height: 12),
          _MintSparkBars(
            values: values,
            height: 62,
            semanticLabel: title,
            unit: unit,
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Text('${two(first.month)}/${two(first.day)}', style: dateStyle),
              const Spacer(),
              Text(
                '最高 ${formatNumber(maxValue, decimals: 1)} $unit',
                style: TextStyle(
                  color: colors.textMuted,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
              const Spacer(),
              Text('${two(last.month)}/${two(last.day)}', style: dateStyle),
            ],
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 总览数据装配：summary 优先；summary 缺失字段用 trend 按日汇总（明确标注）
// -----------------------------------------------------------------------------

class _OverviewData {
  _OverviewData({
    this.distanceKm,
    this.energyKwh,
    this.avgConsumption,
    this.chargeKwh,
    this.chargeCount,
    this.drivingDurationMinutes,
    this.activeDays,
    this.avgSpeedKmh,
    this.maxSpeedKmh,
    this.rapidAccelCount,
    this.rapidDecelCount,
    this.rapidTurnCount,
    this.aiDrivingKm,
    this.aiRatio,
    Set<String>? derived,
    Map<String, String>? notes,
  })  : derived = derived ?? <String>{},
        notes = notes ?? <String, String>{};

  final double? distanceKm;
  final double? energyKwh;
  final double? avgConsumption;
  final double? chargeKwh;
  final int? chargeCount;
  final double? drivingDurationMinutes;
  final int? activeDays;
  final double? avgSpeedKmh;
  final double? maxSpeedKmh;
  final int? rapidAccelCount;
  final int? rapidDecelCount;
  final int? rapidTurnCount;
  final double? aiDrivingKm;
  final double? aiRatio;

  /// 哪些指标是由每日趋势按日汇总推导（非接口月度原值）。
  final Set<String> derived;
  final Map<String, String> notes;

  String? badgeFor(String key) => derived.contains(key) ? '按日汇总' : null;

  String? captionFor(String key) {
    final String? note = notes[key];
    if (note != null) return note;
    if (!derived.contains(key)) return null;
    return switch (key) {
      'distance' => '每日里程求和',
      'energy' => '每日能耗求和',
      'avgConsumption' => '按每日数据加权',
      'chargeKwh' => '每日充电量求和',
      'activeDays' => '有数据的自然日数',
      'aiDrivingKm' => '每日 AI 辅助里程求和',
      'rapidAccel' => '每日急加速求和',
      'rapidDecel' => '每日急减速求和',
      _ => '按日汇总',
    };
  }

  static _OverviewData fromBundle(EnergyMonthBundle bundle) {
    final EnergySummary? summary = bundle.summary;
    final List<EnergyDay> days = bundle.trend.days;
    final ChargingBehavior? charging = bundle.charging;
    final DrivingBehavior? driving = bundle.driving;

    double? sumDouble(double? Function(EnergyDay) pick) {
      double total = 0;
      var any = false;
      for (final EnergyDay d in days) {
        final double? v = pick(d);
        if (v == null || !v.isFinite) continue;
        any = true;
        total += v;
      }
      return any ? total : null;
    }

    int? sumInt(int? Function(EnergyDay) pick) {
      int total = 0;
      var any = false;
      for (final EnergyDay d in days) {
        final int? v = pick(d);
        if (v == null) continue;
        any = true;
        total += v;
      }
      return any ? total : null;
    }

    final double? derivedDistance = sumDouble((EnergyDay d) => d.distanceKm);
    final double? derivedEnergy = sumDouble((EnergyDay d) => d.energyKwh);
    final double? derivedCharge = sumDouble((EnergyDay d) => d.chargeKwh);
    final int? derivedAccel = sumInt((EnergyDay d) => d.rapidAccelCount);
    final int? derivedDecel = sumInt((EnergyDay d) => d.rapidDecelCount);
    final double? derivedAi = sumDouble((EnergyDay d) => d.aiDrivingKm);
    final int activeDayCount = days
        .where(
          (EnergyDay d) =>
              d.hasData ||
              d.aiDrivingKm != null ||
              d.rapidAccelCount != null ||
              d.rapidDecelCount != null,
        )
        .length;
    final int? derivedActiveDays = activeDayCount > 0 ? activeDayCount : null;

    double? derivedAvg;
    String? avgNote;
    if (derivedEnergy != null &&
        derivedDistance != null &&
        derivedDistance > 0) {
      derivedAvg = derivedEnergy / derivedDistance * 100;
      avgNote = '总耗电 ÷ 总里程 × 100';
    } else {
      double weighted = 0;
      double weight = 0;
      double simple = 0;
      var count = 0;
      for (final EnergyDay d in days) {
        final double? c = d.avgConsumptionKwhPer100Km;
        if (c == null || !c.isFinite) continue;
        count++;
        simple += c;
        final double w =
            (d.distanceKm != null && d.distanceKm! > 0) ? d.distanceKm! : 0;
        if (w > 0) {
          weighted += c * w;
          weight += w;
        }
      }
      if (weight > 0) {
        derivedAvg = weighted / weight;
        avgNote = '每日电耗按里程加权';
      } else if (count > 0) {
        derivedAvg = simple / count;
        avgNote = '每日电耗简单平均';
      }
    }

    final Set<String> derived = <String>{};
    final Map<String, String> notes = <String, String>{};

    double? pickD(double? fromSummary, double? fromTrend, String key) {
      if (fromSummary != null) return fromSummary;
      if (fromTrend != null) {
        derived.add(key);
        return fromTrend;
      }
      return null;
    }

    int? pickI(int? fromSummary, int? fromTrend, String key) {
      if (fromSummary != null) return fromSummary;
      if (fromTrend != null) {
        derived.add(key);
        return fromTrend;
      }
      return null;
    }

    final double? distance = pickD(
      summary?.distanceKm,
      derivedDistance,
      'distance',
    );
    final double? energy = pickD(
      summary?.energyKwh,
      derivedEnergy,
      'energy',
    );
    final double? avg = pickD(
      summary?.avgConsumptionKwhPer100Km,
      derivedAvg,
      'avgConsumption',
    );
    if (summary?.avgConsumptionKwhPer100Km == null && derivedAvg != null) {
      notes['avgConsumption'] = avgNote ?? '按日汇总';
    }

    double? chargeKwh = pickD(
      summary?.chargeKwh,
      derivedCharge,
      'chargeKwh',
    );
    if (chargeKwh == null && charging?.chargedKwh != null) {
      chargeKwh = charging!.chargedKwh;
      notes['chargeKwh'] = '来自充电行为';
    }
    int? chargeCount = pickI(summary?.chargeCount, null, 'chargeCount');
    if (chargeCount == null && charging?.chargeCount != null) {
      chargeCount = charging!.chargeCount;
      notes['chargeCount'] = '来自充电行为';
    }

    final int? rapidAccel = pickI(
      summary?.rapidAccelCount,
      derivedAccel,
      'rapidAccel',
    );
    final int? rapidDecel = pickI(
      summary?.rapidDecelCount,
      derivedDecel,
      'rapidDecel',
    );
    final int? activeDays = pickI(
      summary?.activeDays,
      derivedActiveDays,
      'activeDays',
    );

    double? aiKm = pickD(summary?.aiDrivingKm, derivedAi, 'aiDrivingKm');
    if (aiKm == null && driving?.aiDrivingKm != null) {
      aiKm = driving!.aiDrivingKm;
    }
    double? aiRatio;
    final double? aiDistance = distance ?? driving?.distanceKm;
    if (aiKm != null && aiDistance != null && aiDistance > 0) {
      aiRatio = (aiKm / aiDistance).clamp(0.0, 1.0).toDouble();
    } else {
      final double? rawRatio = driving?.aiDrivingRatio;
      if (rawRatio != null && rawRatio.isFinite) {
        final double normalized = rawRatio > 1 ? rawRatio / 100 : rawRatio;
        aiRatio = normalized.clamp(0.0, 1.0).toDouble();
      }
    }

    return _OverviewData(
      distanceKm: distance,
      energyKwh: energy,
      avgConsumption: avg,
      chargeKwh: chargeKwh,
      chargeCount: chargeCount,
      drivingDurationMinutes: summary?.drivingDurationMinutes,
      activeDays: activeDays,
      avgSpeedKmh: summary?.avgSpeedKmh,
      maxSpeedKmh: summary?.maxSpeedKmh,
      rapidAccelCount: rapidAccel,
      rapidDecelCount: rapidDecel,
      rapidTurnCount: summary?.rapidTurnCount,
      aiDrivingKm: aiKm,
      aiRatio: aiRatio,
      derived: derived,
      notes: notes,
    );
  }
}

// -----------------------------------------------------------------------------
// 局部组件
// -----------------------------------------------------------------------------

String? _fmtNum(double? value, {int decimals = 1}) {
  if (value == null || !value.isFinite) return null;
  return formatNumber(value, decimals: decimals);
}

class _MonthArrow extends StatelessWidget {
  const _MonthArrow({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            width: 34,
            height: 40,
            child: Icon(
              icon,
              size: 20,
              color: onTap == null
                  ? colors.textFaint.withValues(alpha: 0.38)
                  : colors.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class _TabChip extends StatelessWidget {
  const _TabChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final bool dark = colors.brightness == Brightness.dark;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected
            ? colors.accent.withValues(alpha: dark ? 0.24 : 0.11)
            : Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Text(
              label,
              style: TextStyle(
                color: selected ? colors.accent : colors.textMuted,
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                height: 1.1,
                letterSpacing: 0.05,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SegmentedPills<T> extends StatelessWidget {
  const _SegmentedPills({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
    this.iconOf,
    this.keyPrefix = 'seg',
  });

  final List<T> values;
  final T selected;
  final String Function(T value) labelOf;
  final ValueChanged<T> onChanged;
  final IconData Function(T value)? iconOf;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final bool dark = colors.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.chipBackground,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (var i = 0; i < values.length; i++)
            Semantics(
              button: true,
              selected: values[i] == selected,
              child: Material(
                color: values[i] == selected ? colors.card : Colors.transparent,
                shape: StadiumBorder(
                  side: values[i] == selected
                      ? BorderSide(
                          color: colors.cardBorder.withValues(
                            alpha: dark ? 0.9 : 0.7,
                          ),
                        )
                      : BorderSide.none,
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: ValueKey<String>('$keyPrefix-$i'),
                  onTap: () => onChanged(values[i]),
                  splashFactory: NoSplash.splashFactory,
                  highlightColor: Colors.transparent,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (iconOf != null) ...<Widget>[
                          Icon(
                            iconOf!(values[i]),
                            size: 14,
                            color: values[i] == selected
                                ? colors.accent
                                : colors.textMuted,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Text(
                          labelOf(values[i]),
                          style: TextStyle(
                            color: values[i] == selected
                                ? colors.ink
                                : colors.textMuted,
                            fontSize: 12,
                            fontWeight: values[i] == selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            height: 1.15,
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

class _RecentDaysTable extends StatelessWidget {
  const _RecentDaysTable({required this.days, required this.colors});

  final List<EnergyDay> days;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    if (days.isEmpty) {
      return Text(
        '暂无每日明细',
        style: TextStyle(color: colors.textFaint, fontSize: 12),
      );
    }
    final TextStyle headerStyle = TextStyle(
      color: colors.textMuted,
      fontSize: 10,
      fontWeight: FontWeight.w600,
      height: 1.2,
    );
    final TextStyle valueStyle = TextStyle(
      color: colors.ink,
      fontSize: 12,
      fontWeight: FontWeight.w600,
      height: 1.2,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    final TextStyle missingStyle = valueStyle.copyWith(
      color: colors.textFaint,
      fontWeight: FontWeight.w600,
    );

    Widget cell(
      String text,
      int flex, {
      bool right = true,
      bool header = false,
    }) {
      return Expanded(
        flex: flex,
        child: Text(
          text,
          textAlign: right ? TextAlign.right : TextAlign.left,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style:
              header ? headerStyle : (text == '—' ? missingStyle : valueStyle),
        ),
      );
    }

    String fmt(double? value) => value == null || !value.isFinite
        ? '—'
        : formatNumber(value, decimals: 1);

    return Column(
      children: <Widget>[
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: colors.chipBackground,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: <Widget>[
              cell('日期', 3, right: false, header: true),
              cell('里程 km', 3, header: true),
              cell('电耗 kWh/100km', 4, header: true),
              cell('能耗 kWh', 3, header: true),
            ],
          ),
        ),
        for (var i = 0; i < days.length; i++) ...<Widget>[
          if (i > 0)
            Divider(
              height: 1,
              thickness: 1,
              indent: 10,
              endIndent: 10,
              color: colors.cardBorder.withValues(alpha: 0.6),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Row(
              children: <Widget>[
                cell(
                  '${two(days[i].date.month)}/${two(days[i].date.day)}',
                  3,
                  right: false,
                ),
                cell(fmt(days[i].distanceKm), 3),
                cell(fmt(dailyConsumptionKwhPer100Km(days[i])), 4),
                cell(fmt(days[i].energyKwh), 3),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _MonthPickerSheet extends StatelessWidget {
  const _MonthPickerSheet({
    required this.months,
    required this.selected,
    required this.currentMonth,
  });

  final List<String> months;
  final String selected;
  final String currentMonth;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.62,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 16, 10),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          '选择月份',
                          style: TextStyle(
                            color: colors.ink,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '数据按自然月聚合 · 最近 ${months.length} 个月',
                          style: TextStyle(
                            color: colors.textMuted,
                            fontSize: 11.5,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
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
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                itemCount: months.length,
                separatorBuilder: (BuildContext context, int index) =>
                    const SizedBox(height: 6),
                itemBuilder: (BuildContext context, int index) {
                  final String m = months[index];
                  final bool isSelected = m == selected;
                  final bool isCurrent = m == currentMonth;
                  return Material(
                    color: isSelected
                        ? colors.accent.withValues(
                            alpha: colors.brightness == Brightness.dark
                                ? 0.22
                                : 0.09,
                          )
                        : colors.card,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: isSelected
                            ? colors.accent.withValues(alpha: 0.42)
                            : colors.cardBorder.withValues(alpha: 0.85),
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: ValueKey<String>('month-option-$m'),
                      onTap: () => Navigator.of(context).pop(m),
                      splashFactory: NoSplash.splashFactory,
                      highlightColor: Colors.transparent,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              Icons.calendar_month_outlined,
                              size: 17,
                              color:
                                  isSelected ? colors.accent : colors.textMuted,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              monthLabel(m),
                              style: TextStyle(
                                color: isSelected ? colors.accent : colors.ink,
                                fontSize: 14,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            if (isCurrent) ...<Widget>[
                              const SizedBox(width: 8),
                              EnergyPill(
                                label: '本月',
                                color: colors.accent,
                                dense: true,
                              ),
                            ],
                            const Spacer(),
                            Icon(
                              isSelected
                                  ? Icons.check_circle_rounded
                                  : Icons.chevron_right_rounded,
                              size: 18,
                              color:
                                  isSelected ? colors.accent : colors.textFaint,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PartialDataBanner extends StatelessWidget {
  const _PartialDataBanner({required this.bundle, required this.isDemo});

  final EnergyMonthBundle bundle;
  final bool isDemo;

  static bool _isDemoCopy(String text) =>
      text.contains('示例') ||
      text.contains('演示') ||
      text.contains('非真实') ||
      text.contains('非官方');

  @override
  Widget build(BuildContext context) {
    final List<String> warnings = bundle.warnings
        .map((String w) => redactForLog(w.trim()))
        .where((String w) => w.isNotEmpty)
        .where((String w) => !isDemo || !_isDemoCopy(w))
        .toList(growable: false);
    final List<String> parts = warnings.take(2).toList(growable: false);
    final String message = parts.isEmpty
        ? '部分接口本次未返回数据，缺失项以「—」或空态显示；可稍后刷新重试，已有数据不受影响。'
        : '${parts.join('；')}${warnings.length > 2 ? ' 等 ${warnings.length} 项' : ''}';
    return EnergyInfoBanner(
      tone: EnergyBannerTone.warning,
      icon: Icons.warning_amber_rounded,
      title: '部分数据未返回',
      message: message,
    );
  }
}

class _DataBoundaryFooter extends StatelessWidget {
  const _DataBoundaryFooter();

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
                '数据为月/日聚合，不含逐次行程 / GPS 轨迹 / 逐条充电账单。',
                style: style,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.only(left: 19),
          child: Text(
            '只读采集 · 仅展示接口返回的聚合数据，缺少字段不做推测。',
            style: style,
          ),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// LeapMore 浅色语言局部组件：近白底 + pastel 图标块 + 薄荷迷你柱图
// -----------------------------------------------------------------------------

/// 统计页底：浅色为近白极浅灰（去掉大面积雾蓝渐变），深色沿用夜底。
class _EnergySurface extends StatelessWidget {
  const _EnergySurface({required this.child});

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

/// 卡片内标题：Pastel 图标块 + 墨色标题 + 右侧说明。
class _SectionHeading extends StatelessWidget {
  const _SectionHeading({
    required this.title,
    required this.icon,
    required this.tone,
    this.note,
  });

  final String title;
  final String? note;
  final IconData icon;
  final _PastelTone tone;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        _PastelIcon(icon: icon, tone: tone, size: 28, iconSize: 15),
        const SizedBox(width: 8),
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colors.ink,
            fontSize: 15,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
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
                fontSize: 11,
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

/// 本月逐日迷你柱图（LeapMore 薄荷绿柱 + 深青峰值柱）；缺失日显示短横线，不当作 0。
class _MintSparkBars extends StatelessWidget {
  const _MintSparkBars({
    required this.values,
    required this.semanticLabel,
    required this.unit,
    this.height = 54,
  });

  final List<double?> values;
  final String semanticLabel;
  final String unit;
  final double height;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final List<double> valid = values
        .whereType<double>()
        .where((double v) => v.isFinite && v >= 0)
        .toList(growable: false);
    if (valid.isEmpty) {
      return SizedBox(
        height: height,
        child: Center(
          child: Text(
            '暂无每日数据',
            style: TextStyle(color: colors.textFaint, fontSize: 12),
          ),
        ),
      );
    }
    final double maxValue = valid.reduce((double a, double b) => a > b ? a : b);
    final double minValue = valid.reduce((double a, double b) => a < b ? a : b);
    int? highlight;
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
    final String summary =
        '$semanticLabel：共 ${valid.length} 个有效数据点，最高 ${formatNumber(maxValue, decimals: 1)} $unit，最低 ${formatNumber(minValue, decimals: 1)} $unit。';
    return Semantics(
      container: true,
      label: summary,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _MintSparkPainter(
            values: values,
            colors: colors,
            highlightIndex: highlight,
          ),
        ),
      ),
    );
  }
}

class _MintSparkPainter extends CustomPainter {
  _MintSparkPainter({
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
    final bool dark = colors.brightness == Brightness.dark;
    final Color normalTop =
        dark ? colors.success.withValues(alpha: 0.55) : const Color(0xFF9FD0C2);
    final Color normalBottom =
        dark ? colors.success.withValues(alpha: 0.26) : const Color(0xFFD3ECE5);
    final Color peakTop = dark ? colors.success : const Color(0xFF2F8570);
    final Color peakBottom =
        dark ? colors.success.withValues(alpha: 0.78) : const Color(0xFF3F9B84);
    final int n = values.length;
    final double slot = size.width / n;
    final double barW = math.min(11.0, math.max(3.0, slot * 0.56));
    final double baseline = size.height - 1;
    final double usableH = math.max(1.0, size.height - 2);
    for (var i = 0; i < n; i++) {
      final double? v = values[i];
      final double x = slot * (i + 0.5);
      if (v == null || !v.isFinite || v < 0) {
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
            colors: isHighlight
                ? <Color>[peakTop, peakBottom]
                : <Color>[normalTop, normalBottom],
          ).createShader(rect),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MintSparkPainter oldDelegate) {
    return oldDelegate.values != values ||
        oldDelegate.colors != colors ||
        oldDelegate.highlightIndex != highlightIndex;
  }
}
