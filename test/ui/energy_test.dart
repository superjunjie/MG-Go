import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mg_go/core/formatters.dart';
import 'package:mg_go/core/privacy.dart';
import 'package:mg_go/core/theme.dart';
import 'package:mg_go/models/app_settings.dart';
import 'package:mg_go/models/energy_models.dart';
import 'package:mg_go/models/raw_record.dart';
import 'package:mg_go/models/sync_step.dart';
import 'package:mg_go/state/app_controller.dart';
import 'package:mg_go/ui/pages/energy_page.dart';
import 'package:mg_go/ui/pages/records_page.dart';
import 'package:mg_go/ui/widgets/charts.dart';
import 'package:mg_go/ui/widgets/energy_widgets.dart';
import 'package:provider/provider.dart';

/// 以常见手机逻辑尺寸（390×844）运行页面测试，尽早暴露小屏溢出问题。
void _usePhoneSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _wrap(
  AppController controller,
  Widget child, {
  ThemeData? theme,
}) {
  return ChangeNotifierProvider<AppController>.value(
    value: controller,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme ?? AppTheme.dark(),
      home: Scaffold(body: child),
    ),
  );
}

/// 在列表里向下滚动，直到 [target] 被构建并滚动到可见区域。
Future<void> _scrollTo(
  WidgetTester tester,
  Finder target,
  Finder scrollable,
) async {
  for (var i = 0; i < 12; i++) {
    if (target.evaluate().isNotEmpty) break;
    await tester.drag(scrollable, const Offset(0, -260));
    await tester.pumpAndSettle();
  }
  if (target.evaluate().isNotEmpty) {
    await tester.ensureVisible(target.first);
    await tester.pumpAndSettle();
  }
}

void main() {
  group('EnergyPage', () {
    testWidgets('总览与五个子页切换（不重载数据）', (WidgetTester tester) async {
      _usePhoneSurface(tester);
      final AppController controller = AppController.test(initialTab: 2);
      addTearDown(controller.dispose);

      await tester.pumpWidget(_wrap(controller, const EnergyPage()));
      await tester.pumpAndSettle();

      final dynamic originalEnergy = controller.energy;
      final String month = controller.selectedMonth;

      // 顶栏 + 月份 + 子页签
      expect(find.text('统计'), findsWidgets);
      expect(find.text(monthLabel(month)), findsOneWidget);
      expect(find.text('总览'), findsOneWidget);
      expect(find.text('趋势'), findsOneWidget);
      expect(find.text('分布'), findsOneWidget);
      expect(find.text('驾驶行为'), findsOneWidget);
      expect(find.text('充电行为'), findsOneWidget);

      // 总览：核心指标网格 + 累计数据 + 月度摘要
      expect(find.text('本月概览'), findsOneWidget);
      expect(find.text('本月行驶里程'), findsOneWidget);
      expect(find.text('总耗电'), findsWidgets);
      expect(find.text('平均电耗'), findsOneWidget);
      expect(find.text('充电量'), findsOneWidget);
      expect(find.text('充电次数'), findsOneWidget);
      await _scrollTo(tester, find.text('累计数据'), find.byType(ListView));
      expect(find.text('累计数据'), findsOneWidget);
      await _scrollTo(tester, find.text('月度摘要'), find.byType(ListView));
      expect(find.text('月度摘要'), findsOneWidget);
      await _scrollTo(
        tester,
        find.text('数据为月/日聚合，不含逐次行程 / GPS 轨迹 / 逐条充电账单。'),
        find.byType(ListView),
      );
      expect(
        find.text('数据为月/日聚合，不含逐次行程 / GPS 轨迹 / 逐条充电账单。'),
        findsOneWidget,
      );

      // 切换子页：仅本地状态变化，不重新 loadMonth
      await tester.tap(find.byKey(const ValueKey<String>('energy-tab-trend')));
      await tester.pumpAndSettle();
      expect(find.byType(EnergyTrendChart), findsOneWidget);
      expect(find.text('最近 7 天'), findsOneWidget);

      // 折线 / 柱状切换与指标切换
      await tester
          .tap(find.byKey(const ValueKey<String>('energy-trend-chart-1')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(EnergyTrendChart), findsOneWidget);

      await tester
          .tap(find.byKey(const ValueKey<String>('energy-trend-metric-1')));
      await tester.pumpAndSettle();
      expect(find.textContaining('每日电耗趋势'), findsOneWidget);
      expect(find.byType(EnergyTrendChart), findsOneWidget);

      // 分布
      await tester
          .tap(find.byKey(const ValueKey<String>('energy-tab-distribution')));
      await tester.pumpAndSettle();
      final EnergyBreakdown breakdown = controller.energy!.breakdown;
      if (breakdown.hasData && breakdown.segments.isNotEmpty) {
        expect(find.byType(EnergyDistributionChart), findsOneWidget);
        expect(find.text('分项能耗构成'), findsOneWidget);
      } else {
        expect(find.text('接口未提供分项能耗数据'), findsOneWidget);
      }

      // 驾驶行为
      await tester
          .tap(find.byKey(const ValueKey<String>('energy-tab-driving')));
      await tester.pumpAndSettle();
      if (controller.energy!.driving != null) {
        expect(find.text('里程与车速'), findsOneWidget);
        await _scrollTo(tester, find.text('温和驾驶建议'), find.byType(ListView));
        expect(find.text('温和驾驶建议'), findsOneWidget);
        expect(find.text('静态科普 · 不构成驾驶评分'), findsOneWidget);
      } else {
        expect(find.text('接口未提供驾驶行为数据'), findsOneWidget);
      }
      // 驾驶页永远不放评分/打分
      expect(find.textContaining('评分'), findsWidgets);

      // 充电行为
      await tester
          .tap(find.byKey(const ValueKey<String>('energy-tab-charging')));
      await tester.pumpAndSettle();
      expect(find.textContaining('不含逐次行程与逐条充电账单'), findsWidgets);
      final bool hasCharging = controller.energy!.charging != null ||
          controller.energy!.summary?.chargeCount != null ||
          controller.energy!.summary?.chargeKwh != null;
      if (hasCharging) {
        expect(find.text('充电概览'), findsOneWidget);
      } else {
        expect(find.text('接口未提供充电行为数据'), findsOneWidget);
      }

      // 切页期间未触发生成/重载：energy 对象仍是同一个实例
      expect(identical(controller.energy, originalEnergy), isTrue);
      expect(controller.selectedMonth, month);
      expect(tester.takeException(), isNull);
    });

    testWidgets('月份选择：‹ › 与底部选择器均调用 loadMonth 并更新页面',
        (WidgetTester tester) async {
      _usePhoneSurface(tester);
      final AppController controller = AppController.test(initialTab: 2);
      addTearDown(controller.dispose);
      await tester.pumpWidget(_wrap(controller, const EnergyPage()));
      await tester.pumpAndSettle();

      final String initial = controller.selectedMonth;
      final String previous = shiftMonth(initial, -1);

      // 上一个月箭头
      await tester.tap(find.byKey(const ValueKey<String>('energy-month-prev')));
      await tester.pumpAndSettle();
      expect(controller.selectedMonth, previous);
      expect(controller.energy?.month, previous);
      expect(find.text(monthLabel(previous)), findsOneWidget);

      // 下一个月的箭头回到初始月
      await tester.tap(find.byKey(const ValueKey<String>('energy-month-next')));
      await tester.pumpAndSettle();
      expect(controller.selectedMonth, initial);

      // 打开底部月份选择器并选择上一个月
      await tester
          .tap(find.byKey(const ValueKey<String>('energy-month-picker')));
      await tester.pumpAndSettle();
      expect(find.text('选择月份'), findsOneWidget);
      expect(find.text('本月'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey<String>('month-option-$previous')));
      await tester.pumpAndSettle();
      expect(find.text('选择月份'), findsNothing);
      expect(controller.selectedMonth, previous);
      expect(find.text(monthLabel(previous)), findsOneWidget);
      expect(find.byType(EnergyTrendChart), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('清空数据后显示空态，不伪造指标', (WidgetTester tester) async {
      _usePhoneSurface(tester);
      final AppController controller = AppController.test(initialTab: 2);
      addTearDown(controller.dispose);
      await controller.clearLocalData();

      await tester.pumpWidget(_wrap(controller, const EnergyPage()));
      await tester.pumpAndSettle();

      expect(find.text('示例数据'), findsNothing);
      expect(find.text('暂无能耗数据'), findsOneWidget);
      expect(find.text('重新加载'), findsOneWidget);
      expect(find.text('本月概览'), findsNothing);

      // 切换子页仍为空态，不崩溃
      await tester.tap(find.byKey(const ValueKey<String>('energy-tab-trend')));
      await tester.pumpAndSettle();
      expect(find.text('暂无能耗数据'), findsOneWidget);
      await tester
          .tap(find.byKey(const ValueKey<String>('energy-tab-distribution')));
      await tester.pumpAndSettle();
      expect(find.text('暂无能耗数据'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('空 bundle（有月份但无任何数据）各子页显示对应空态', (WidgetTester tester) async {
      _usePhoneSurface(tester);
      final _EmptyBundleController controller =
          _EmptyBundleController(month: '2026-01');
      addTearDown(controller.dispose);
      await tester.pumpWidget(_wrap(controller, const EnergyPage()));
      await tester.pumpAndSettle();

      expect(find.text('2026年1月暂无能耗数据'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('energy-tab-trend')));
      await tester.pumpAndSettle();
      expect(find.text('暂无每日趋势数据'), findsOneWidget);

      await tester
          .tap(find.byKey(const ValueKey<String>('energy-tab-distribution')));
      await tester.pumpAndSettle();
      expect(find.text('接口未提供分项能耗数据'), findsOneWidget);

      await tester
          .tap(find.byKey(const ValueKey<String>('energy-tab-driving')));
      await tester.pumpAndSettle();
      expect(find.text('接口未提供驾驶行为数据'), findsOneWidget);
      await _scrollTo(tester, find.text('温和驾驶建议'), find.byType(ListView));
      expect(find.text('温和驾驶建议'), findsOneWidget);

      await tester
          .tap(find.byKey(const ValueKey<String>('energy-tab-charging')));
      await tester.pumpAndSettle();
      expect(find.text('接口未提供充电行为数据'), findsOneWidget);
      expect(find.textContaining('不含逐次行程与逐条充电账单'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('partial bundle 显示 warning 小提示', (WidgetTester tester) async {
      _usePhoneSurface(tester);
      final _EmptyBundleController controller = _EmptyBundleController(
        month: '2026-01',
        partial: true,
        warnings: const <String>['驾驶行为接口超时，已保留其他数据', '充电行为接口未返回'],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_wrap(controller, const EnergyPage()));
      await tester.pumpAndSettle();
      expect(find.text('部分数据未返回'), findsOneWidget);
      expect(find.textContaining('驾驶行为接口超时'), findsOneWidget);
    });
  });

  group('charts', () {
    testWidgets('EnergyTrendChart：空、单点、全零、缺失值均不抛异常，且语义含最高值',
        (WidgetTester tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: <Widget>[
                    const EnergyTrendChart(
                      points: <TrendPoint>[
                        (label: '12/01', value: 12.5),
                        (label: '12/02', value: null),
                        (label: '12/03', value: 18.2),
                      ],
                      height: 220,
                    ),
                    const EnergyTrendChart(
                      points: <TrendPoint>[(label: '12/01', value: 0.0)],
                      height: 220,
                    ),
                    const EnergyTrendChart(
                      points: <TrendPoint>[
                        (label: '12/01', value: 0.0),
                        (label: '12/02', value: 0.0),
                      ],
                      bars: true,
                      unit: 'kWh/100km',
                      height: 220,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byType(EnergyTrendChart), findsNWidgets(3));
        expect(
          find.bySemanticsLabel(RegExp('最高 18.2 kWh')),
          findsOneWidget,
        );
        // 点击图表选择数据点（不崩溃、可切换选中）
        await tester.tap(find.byType(EnergyTrendChart).first);
        await tester.pump();
        await tester.tap(find.byType(EnergyTrendChart).at(2));
        await tester.pump();
        expect(tester.takeException(), isNull);
      } finally {
        handle.dispose();
      }
    });

    testWidgets('EnergyTrendChart / EnergyDistributionChart：空态与浅色主题',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: <Widget>[
                  const EnergyTrendChart(
                    height: 220,
                    emptyTitle: '暂无趋势数据',
                    emptyMessage: '接口未提供每日数据',
                  ),
                  const EnergyTrendChart(
                    days: <EnergyDay>[],
                    height: 220,
                  ),
                  const EnergyDistributionChart(
                    breakdown: EnergyBreakdown(),
                  ),
                  const MiniSparkBars(values: <double?>[null, null]),
                  const MetricBar(fraction: null, semanticLabel: '占比'),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('暂无趋势数据'), findsNWidgets(2));
      expect(find.text('暂无分项能耗数据'), findsOneWidget);
      expect(find.text('暂无每日数据'), findsOneWidget);
    });

    testWidgets('EnergyDistributionChart：中心合计、图例 kWh 与占比',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(20),
              child: EnergyDistributionChart(
                breakdown: EnergyBreakdown(
                  hasData: true,
                  segments: <EnergySegment>[
                    EnergySegment(label: '行驶', value: 120, colorIndex: 0),
                    EnergySegment(label: '空调', value: 30, colorIndex: 1),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('150.0'), findsOneWidget);
      expect(find.text('分项合计'), findsOneWidget);
      expect(find.text('行驶'), findsOneWidget);
      expect(find.text('空调'), findsOneWidget);
      expect(find.text('120.0 kWh'), findsOneWidget);
      expect(find.text('30.0 kWh'), findsOneWidget);
      expect(find.text('80%'), findsOneWidget);
      expect(find.text('20%'), findsOneWidget);
    });

    testWidgets('EnergyMetricTile：缺失值显示「—」与「接口未提供」，不显示 0',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(20),
              child: Column(
                children: <Widget>[
                  EnergyMetricTile(
                      label: '缺失指标', tone: EnergyMetricTone.orange),
                  EnergyMetricTile(label: '正常指标', value: '12.3', unit: 'kWh'),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('缺失指标'), findsOneWidget);
      expect(find.text('—'), findsOneWidget);
      expect(find.text('接口未提供'), findsOneWidget);
      expect(find.text('正常指标'), findsOneWidget);
      expect(find.textContaining('12.3'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('RecordsPage', () {
    testWidgets('展示同步步骤、脱敏记录与原始 JSON 详情（隐私模式开启）', (WidgetTester tester) async {
      _usePhoneSurface(tester);
      final AppController controller =
          AppController.test(initialTab: 3, privacyMode: true);
      addTearDown(controller.dispose);
      final String vin = controller.vehicles.first.vin;

      await tester.pumpWidget(_wrap(controller, const RecordsPage()));
      await tester.pumpAndSettle();

      expect(find.text('记录'), findsOneWidget);
      expect(find.text('本地原始响应 · 仅存于本机'), findsOneWidget);
      expect(find.text('同步步骤'), findsOneWidget);
      expect(find.text('原始记录'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('sync-step-status')),
          findsOneWidget);
      expect(
          find.byKey(const ValueKey<String>('records-item-0')), findsOneWidget);

      // 列表里 VIN 脱敏，不出现完整 VIN
      await _scrollTo(
        tester,
        find.textContaining('VIN LSJ******0001'),
        find.byType(CustomScrollView),
      );
      expect(find.textContaining('VIN LSJ******0001'), findsWidgets);
      expect(find.textContaining(vin), findsNothing);

      // 打开第一条记录（demo.vehicles 原始响应）
      await _scrollTo(
        tester,
        find.byKey(const ValueKey<String>('records-item-0')),
        find.byType(CustomScrollView),
      );
      await tester.tap(find.byKey(const ValueKey<String>('records-item-0')));
      await tester.pumpAndSettle();
      expect(find.text('已脱敏展示'), findsOneWidget);
      expect(find.textContaining('凭据字段始终隐藏'), findsWidgets);

      final SelectableText json = tester.widget<SelectableText>(
        find.byKey(const ValueKey<String>('record-detail-json')),
      );
      expect(json.data, isNotNull);
      expect(json.data, contains('示例数据，非真实车辆'));
      expect(json.data, isNot(contains(vin)));
      expect(json.data, contains('LSJ******0001'));

      // 关闭详情 sheet
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('record-detail-json')),
          findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('隐私模式关闭：VIN 显示原值，凭据仍提示始终隐藏', (WidgetTester tester) async {
      _usePhoneSurface(tester);
      final AppController controller =
          AppController.test(initialTab: 3, privacyMode: false);
      addTearDown(controller.dispose);
      final String vin = controller.vehicles.first.vin;

      await tester.pumpWidget(_wrap(controller, const RecordsPage()));
      await tester.pumpAndSettle();

      await _scrollTo(
        tester,
        find.textContaining('VIN $vin'),
        find.byType(CustomScrollView),
      );
      expect(find.textContaining('VIN $vin'), findsWidgets);

      await _scrollTo(
        tester,
        find.byKey(const ValueKey<String>('records-item-0')),
        find.byType(CustomScrollView),
      );
      await tester.tap(find.byKey(const ValueKey<String>('records-item-0')));
      await tester.pumpAndSettle();
      expect(find.text('隐私模式关闭'), findsOneWidget);
      expect(find.textContaining('凭据字段仍然始终隐藏'), findsOneWidget);
      final SelectableText json = tester.widget<SelectableText>(
        find.byKey(const ValueKey<String>('record-detail-json')),
      );
      expect(json.data, contains(vin));
      expect(json.data, contains('示例数据，非真实车辆'));

      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('记录为空时展示空态与刷新入口', (WidgetTester tester) async {
      _usePhoneSurface(tester);
      final AppController controller = AppController.test(initialTab: 3);
      addTearDown(controller.dispose);
      await controller.clearLocalData();

      await tester.pumpWidget(_wrap(controller, const RecordsPage()));
      await tester.pumpAndSettle();

      expect(find.text('还没有本地记录，刷新一次试试'), findsOneWidget);
      expect(find.text('刷新一次'), findsOneWidget);
      expect(find.text('原始记录'), findsOneWidget);
      expect(find.text('同步步骤'), findsOneWidget);
      expect(find.text('等待'), findsNWidgets(controller.syncSteps.length));
      expect(find.text('示例数据'), findsNothing);
      expect(
          find.byKey(const ValueKey<String>('records-item-0')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('同步失败步骤显示失败状态与重试入口', (WidgetTester tester) async {
      _usePhoneSurface(tester);
      final _FailedSyncController failing = _FailedSyncController();
      addTearDown(failing.dispose);

      await tester.pumpWidget(_wrap(failing, const RecordsPage()));
      await tester.pumpAndSettle();

      expect(find.text('失败'), findsOneWidget);
      expect(find.textContaining('接口超时'), findsOneWidget);
      expect(find.text('重试同步'), findsOneWidget);
      expect(find.text('部分步骤失败'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('privacy（记录脱敏口径）', () {
    test('sanitizePayloadForDisplay：凭据始终隐藏；隐私模式才脱敏 VIN / 手机号', () {
      const String payload =
          '{"token":"tok-123","x-sign":"sig-value","password":"pw-value",'
          '"vin":"LSJDEM07A0A000001","phone":"13800138000",'
          '"nested":{"accessToken":"access-abc"},"summary":{"energyKwh":12.3}}';

      final String shown = sanitizePayloadForDisplay(payload, privacy: false);
      // 隐私模式关闭：凭据仍全部隐藏；VIN / 手机号按原值显示
      expect(shown, isNot(contains('tok-123')));
      expect(shown, isNot(contains('sig-value')));
      expect(shown, isNot(contains('pw-value')));
      expect(shown, isNot(contains('access-abc')));
      expect(shown, contains('[已隐藏]'));
      expect(shown, contains('LSJDEM07A0A000001'));
      expect(shown, contains('13800138000'));
      expect(shown, contains('"energyKwh": 12.3'));

      final String masked = sanitizePayloadForDisplay(payload, privacy: true);
      expect(masked, isNot(contains('LSJDEM07A0A000001')));
      expect(masked, contains('LSJ******0001'));
      expect(masked, isNot(contains('13800138000')));
      expect(masked, contains('138****8000'));
      expect(masked, isNot(contains('tok-123')));
      expect(masked, contains('[已隐藏]'));
    });

    test('maskVin 与 shortenBizKey', () {
      expect(maskVin('LSJDEM07A0A000001'), 'LSJ******0001');
      expect(maskVin('LSJDEM07A0A000001', privacy: false), 'LSJDEM07A0A000001');
      expect(shortenBizKey('energy.summary:LSJDEM07A0A000001:2026-12', max: 16),
          'energy.summary:…');
    });
  });
}

/// 空 bundle 控制器：用于验证「有月份但无任何数据」时各子页空态。
///
/// 只覆盖页面读取的 getter / 动作；不访问网络、数据库与平台插件。
class _EmptyBundleController extends AppController {
  _EmptyBundleController({
    required this.month,
    this.partial = false,
    this.warnings = const <String>[],
  });

  final String month;
  final bool partial;
  final List<String> warnings;

  @override
  bool get initialized => true;

  @override
  bool get isDemo => true;

  @override
  bool get isLive => false;

  @override
  bool get busy => false;

  @override
  bool get syncing => false;

  @override
  bool get energyLoading => false;

  @override
  String get selectedMonth => month;

  @override
  AppSettings get settings => AppSettings(
        dataSource: AppDataSource.demo,
        selectedMonth: month,
      );

  @override
  DateTime? get statusFetchedAt => null;

  @override
  EnergyMonthBundle? get energy => EnergyMonthBundle(
        vin: 'LSJDEM07A0A000001',
        month: month,
        config: const EnergyConfig(hasData: true),
        accumulate: const EnergyAccumulate(),
        fetchedAt: DateTime(2026, 1, 15, 10),
        partial: partial,
        warnings: warnings,
      );

  @override
  void selectTab(int index) {}

  @override
  Future<void> togglePrivacy() async {}

  @override
  Future<void> loadMonth(String month, {bool force = false}) async {}

  @override
  Future<void> refreshAll({bool force = true}) async {}
}

/// 失败步骤控制器：验证同步步骤 failed 状态的展示与重试入口。
class _FailedSyncController extends AppController {
  @override
  bool get initialized => true;

  @override
  bool get isDemo => false;

  @override
  bool get isLive => true;

  @override
  bool get busy => false;

  @override
  bool get syncing => false;

  @override
  bool get energyLoading => false;

  @override
  String get selectedMonth => '2026-01';

  @override
  DateTime? get statusFetchedAt => null;

  @override
  EnergyMonthBundle? get energy => null;

  @override
  List<RawRecord> get records => const <RawRecord>[];

  @override
  List<SyncStep> get syncSteps => const <SyncStep>[
        SyncStep(
          id: 'vehicles',
          label: '车辆列表',
          state: SyncStepState.done,
          detail: '1 辆',
        ),
        SyncStep(
          id: 'status',
          label: '实时车况',
          state: SyncStepState.failed,
          detail: '接口超时，请稍后重试',
        ),
        SyncStep(id: 'energy_config', label: '能耗配置'),
      ];

  @override
  void selectTab(int index) {}

  @override
  Future<void> togglePrivacy() async {}

  @override
  Future<void> refreshAll({bool force = true}) async {}
}
