import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mg_go/core/formatters.dart';
import 'package:mg_go/core/privacy.dart';
import 'package:mg_go/core/theme.dart';
import 'package:mg_go/models/app_settings.dart';
import 'package:mg_go/models/vehicle.dart';
import 'package:mg_go/models/vehicle_status.dart';
import 'package:mg_go/state/app_controller.dart';
import 'package:mg_go/ui/pages/dashboard_page.dart';
import 'package:mg_go/ui/pages/energy_page.dart';
import 'package:mg_go/ui/pages/login_page.dart';
import 'package:mg_go/ui/pages/records_page.dart';
import 'package:mg_go/ui/pages/settings_page.dart';
import 'package:mg_go/ui/pages/shell_page.dart';
import 'package:mg_go/ui/pages/status_page.dart';
import 'package:mg_go/ui/pages/welcome_page.dart';
import 'package:provider/provider.dart';

/// 与 app.dart 相同的主题驱动方式，方便断言外观切换。
class _TestHarness extends StatelessWidget {
  const _TestHarness({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<AppController>.value(
      value: controller,
      child: Consumer<AppController>(
        builder: (BuildContext context, AppController c, Widget? child) {
          final ThemeMode mode = switch (c.settings.theme) {
            AppThemePreference.system => ThemeMode.system,
            AppThemePreference.dark => ThemeMode.dark,
            AppThemePreference.light => ThemeMode.light,
          };
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: mode,
            home: const ShellPage(),
          );
        },
      ),
    );
  }
}

/// 仅提供部分车况字段的控制器：用于验证缺失字段显示「接口未提供」且不猜测。
class _PartialStatusController extends AppController {
  _PartialStatusController(this._car, this._status);

  final Vehicle _car;
  final VehicleStatus _status;
  int _tab = 0;
  bool _privacy = false;
  final AppSettings _cfg = AppSettings(
    theme: AppThemePreference.light,
    privacyMode: false,
    dataSource: AppDataSource.demo,
    onboardingSeen: true,
    selectedVin: 'LSJDEM07A0A000099',
    selectedMonth: currentMonthKey(),
  );

  @override
  bool get initialized => true;
  @override
  bool get entered => true;
  @override
  bool get active => true;
  @override
  bool get isDemo => true;
  @override
  bool get isLive => false;
  @override
  AppSettings get settings =>
      _privacy ? _cfg.copyWith(privacyMode: true) : _cfg;
  @override
  List<Vehicle> get vehicles => <Vehicle>[_car];
  @override
  Vehicle? get vehicle => _car;
  @override
  String? get selectedVin => _car.vin;
  @override
  VehicleStatus? get status => _status;
  @override
  DateTime? get statusFetchedAt => DateTime(2026, 12, 30, 20);
  @override
  String get selectedMonth => currentMonthKey();
  @override
  int get selectedTab => _tab;
  @override
  String? get accountPhoneMasked => '138****0707';
  @override
  bool get hasSession => false;
  @override
  bool get allowLiveLogin => false;

  @override
  void selectTab(int index) {
    _tab = index.clamp(0, 3);
    notifyListeners();
  }

  @override
  Future<void> togglePrivacy() async {
    _privacy = !_privacy;
    notifyListeners();
  }

  @override
  Future<void> refreshAll({bool force = true}) async {}

  @override
  Future<void> refreshStatus() async {}
}

void _usePhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<AppController> _pumpShell(
  WidgetTester tester, {
  AppController? controller,
}) async {
  _usePhoneViewport(tester);
  final AppController c = controller ?? AppController.test();
  addTearDown(c.dispose);
  await tester.pumpWidget(_TestHarness(controller: c));
  await tester.pumpAndSettle();
  return c;
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('车辆首页与隐私', () {
    testWidgets('车辆首页展示 MG 07、续航/电量、充电设置与只读状态', (
      WidgetTester tester,
    ) async {
      final AppController c = await _pumpShell(tester);
      final vehicle = c.vehicle!;
      final status = c.status!;
      final summary = c.energy?.summary;

      expect(c.isDemo, isTrue);
      expect(find.byType(WelcomePage), findsNothing);
      expect(find.byType(DashboardPage), findsOneWidget);

      // 顶栏：系列名、驻车状态、页脚品牌与 VIN；不出现示例/演示字样。
      expect(find.text('我的 MG 07'), findsOneWidget);
      expect(find.textContaining('已驻车'), findsOneWidget);
      expect(find.text('MG Go · 只读车况与能耗台账'), findsOneWidget);
      expect(find.textContaining('示例'), findsNothing);
      expect(find.textContaining('演示'), findsNothing);
      expect(
        find.textContaining('VIN ${maskVin(vehicle.vin, privacy: false)}'),
        findsOneWidget,
      );

      // 大号续航 + 电量 + 车锁快照。
      expect(find.text(formatNumber(status.rangeKm)), findsWidgets);
      expect(find.text('km'), findsOneWidget);
      expect(
        find.text('${formatNumber(status.batteryPercent)}%'),
        findsOneWidget,
      );
      expect(find.text('未插枪'), findsOneWidget);
      expect(find.text('车门已锁'), findsOneWidget);

      // MG 07 官方主车图。
      expect(find.byKey(const Key('dashboard-hero-car')), findsOneWidget);

      // 四个只读圆入口：车锁 / 车窗 / 后备箱 / 空调，状态来自车况快照。
      for (final key in <String>[
        'dash-quick-lock',
        'dash-quick-window',
        'dash-quick-trunk',
        'dash-quick-ac',
      ]) {
        expect(find.byKey(Key(key)), findsOneWidget);
      }
      expect(find.text('车锁'), findsOneWidget);
      expect(find.text('已锁'), findsOneWidget);
      expect(find.text('车窗'), findsOneWidget);
      expect(find.text('已关'), findsNWidgets(2));
      expect(find.text('后备箱'), findsOneWidget);
      expect(find.text('空调'), findsOneWidget);
      expect(find.text('未开'), findsOneWidget);

      // 充电设置卡：本机记录的 100% / 32A / 每天 23:00 充至上限。
      expect(find.text('充电设置'), findsOneWidget);
      expect(find.text('未充电'), findsOneWidget);
      expect(find.text('100'), findsOneWidget);
      expect(find.text('充电上限'), findsOneWidget);
      expect(find.text('充电电流 32A'), findsOneWidget);
      expect(find.text('预约 23:00–次日 07:00'), findsOneWidget);
      expect(find.textContaining('米莉亚粉'), findsOneWidget);

      // 本月电耗卡。
      expect(find.text('本月电耗'), findsOneWidget);
      expect(find.text('查看统计'), findsOneWidget);
      if (summary?.avgConsumptionKwhPer100Km != null) {
        expect(
          find.text(
            formatNumber(summary!.avgConsumptionKwhPer100Km, decimals: 1),
          ),
          findsWidgets,
        );
      }

      // 四只读快捷入口：充电 / 胎压 / 车况 / 统计。
      expect(find.text('充电'), findsOneWidget);
      expect(find.text('胎压'), findsOneWidget);
      expect(find.text('车况'), findsOneWidget);
      expect(find.text('统计'), findsWidgets);
    });

    testWidgets('隐私模式开启后车辆首页 VIN 脱敏，关闭后恢复', (
      WidgetTester tester,
    ) async {
      final AppController c = await _pumpShell(tester);
      final vehicle = c.vehicle!;
      expect(c.settings.privacyMode, isFalse);
      expect(find.textContaining(vehicle.vin), findsOneWidget);

      // 从首页进入「我的」，打开隐私开关。
      await tester.tap(find.byKey(const Key('nav-settings')));
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.byKey(const Key('privacy-switch')));
      expect(c.settings.privacyMode, isTrue);
      expect(
        tester.widget<Switch>(find.byKey(const Key('privacy-switch'))).value,
        isTrue,
      );

      // 回到首页：VIN 显示为脱敏形式，原文不再出现。
      await tester.tap(find.byKey(const Key('nav-dashboard')));
      await tester.pumpAndSettle();
      expect(find.textContaining(vehicle.vin), findsNothing);
      expect(
        find.textContaining('VIN ${maskVin(vehicle.vin, privacy: true)}'),
        findsOneWidget,
      );

      // 关闭隐私模式后恢复显示。
      await tester.tap(find.byKey(const Key('nav-settings')));
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.byKey(const Key('privacy-switch')));
      await tester.tap(find.byKey(const Key('nav-dashboard')));
      await tester.pumpAndSettle();
      expect(c.settings.privacyMode, isFalse);
      expect(find.textContaining(vehicle.vin), findsOneWidget);
    });

    testWidgets('Shell 展示并清空 controller 的全局提示', (WidgetTester tester) async {
      final AppController c = await _pumpShell(tester);

      await tester.tap(find.byKey(const Key('dashboard-refresh')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('车辆数据已刷新'), findsOneWidget);
      expect(c.noticeMessage, isNull);
      expect(c.errorMessage, isNull);
    });

    testWidgets('点击车辆名打开车辆选择弹层并切换示例车', (
      WidgetTester tester,
    ) async {
      final AppController c = await _pumpShell(tester);
      final first = c.vehicles[0];
      final second = c.vehicles[1];
      expect(c.vehicles.length, 2);
      expect(c.vehicle!.vin, first.vin);
      expect(find.text('467'), findsOneWidget);

      await tester.tap(find.text('我的 MG 07'));
      await tester.pumpAndSettle();

      expect(find.text('选择车辆'), findsOneWidget);
      expect(find.text(first.displayName), findsWidgets);
      expect(find.text(second.displayName), findsWidgets);
      expect(find.text('当前查看'), findsOneWidget);

      await tester.tap(find.byKey(Key('vehicle-option-${second.vin}')));
      await tester.pumpAndSettle();

      expect(c.vehicle!.vin, second.vin);
      expect(find.text('选择车辆'), findsNothing);
      // 第二辆车续航 392 km，首页大号续航随之更新。
      expect(find.text('392'), findsOneWidget);
    });
  });

  group('4 Tab 导航与车况二级页', () {
    testWidgets('四个 Tab 在 IndexedStack 内切换，车况改为可返回的二级页', (
      WidgetTester tester,
    ) async {
      final AppController c = await _pumpShell(tester);

      // 4 个一级页面常驻 IndexedStack；车况不再占 Tab。
      expect(find.byType(IndexedStack), findsOneWidget);
      expect(find.byType(DashboardPage, skipOffstage: false), findsOneWidget);
      expect(find.byType(EnergyPage, skipOffstage: false), findsOneWidget);
      expect(find.byType(RecordsPage, skipOffstage: false), findsOneWidget);
      expect(find.byType(SettingsPage, skipOffstage: false), findsOneWidget);
      expect(find.byType(StatusPage, skipOffstage: false), findsNothing);

      // 统计 Tab。
      await tester.tap(find.byKey(const Key('nav-energy')));
      await tester.pumpAndSettle();
      expect(c.selectedTab, 2);
      expect(find.byType(EnergyPage), findsOneWidget);
      expect(find.text('统计'), findsWidgets);

      // 记录 Tab。
      await tester.tap(find.byKey(const Key('nav-records')));
      await tester.pumpAndSettle();
      expect(c.selectedTab, 1);
      expect(find.byType(RecordsPage), findsOneWidget);
      expect(find.text('记录'), findsWidgets);
      expect(find.text('同步步骤'), findsOneWidget);

      // 我的 Tab。
      await tester.tap(find.byKey(const Key('nav-settings')));
      await tester.pumpAndSettle();
      expect(c.selectedTab, 3);
      expect(find.byType(SettingsPage), findsOneWidget);
      expect(find.text('我的'), findsWidgets);
      expect(find.text('账号与数据来源'), findsOneWidget);

      // 回到车辆首页，通过只读快捷入口进入车况二级页。
      await tester.tap(find.byKey(const Key('nav-dashboard')));
      await tester.pumpAndSettle();
      expect(c.selectedTab, 0);
      expect(find.byType(DashboardPage), findsOneWidget);

      await _tapVisible(tester, find.byKey(const Key('dash-quick-lock')));
      expect(find.byType(StatusPage), findsOneWidget);
      expect(find.byTooltip('返回'), findsOneWidget);
      expect(find.text('车况'), findsWidgets);
      expect(find.text('四轮胎压'), findsOneWidget);
      expect(find.text('充电与预约'), findsOneWidget);
      expect(find.text('座舱与环境'), findsOneWidget);
      expect(find.text('数据说明'), findsOneWidget);

      // 二级页可返回首页，底部导航仍在。
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();
      expect(find.byType(StatusPage), findsNothing);
      expect(find.byType(DashboardPage), findsOneWidget);
      expect(find.byKey(const Key('nav-dashboard')), findsOneWidget);
    });
  });

  group('我的（设置页）', () {
    testWidgets('外观切换立即生效并保存；隐私开关联动车辆脱敏', (
      WidgetTester tester,
    ) async {
      final AppController c = AppController.test(initialTab: 3);
      await _pumpShell(tester, controller: c);
      expect(find.byType(SettingsPage), findsOneWidget);
      expect(c.settings.theme, AppThemePreference.light);
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.light,
      );

      await _tapVisible(tester, find.byKey(const Key('theme-option-dark')));
      await tester.pumpAndSettle();
      expect(c.settings.theme, AppThemePreference.dark);
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.dark,
      );

      await _tapVisible(tester, find.byKey(const Key('theme-option-system')));
      await tester.pumpAndSettle();
      expect(c.settings.theme, AppThemePreference.system);
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.system,
      );

      await _tapVisible(tester, find.byKey(const Key('theme-option-light')));
      await tester.pumpAndSettle();
      expect(c.settings.theme, AppThemePreference.light);
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.light,
      );

      // 隐私开关：示例模式默认关闭；打开后账号卡的当前车辆车牌保持脱敏。
      final vehicle = c.vehicle!;
      expect(c.settings.privacyMode, isFalse);
      await _tapVisible(tester, find.byKey(const Key('privacy-switch')));
      expect(c.settings.privacyMode, isTrue);
      expect(
        tester.widget<Switch>(find.byKey(const Key('privacy-switch'))).value,
        isTrue,
      );
      await tester.ensureVisible(find.byKey(const Key('account-card')));
      await tester.pumpAndSettle();
      expect(
        find.text('${vehicle.displayName} · ${maskPlate(vehicle.plateNumber)}'),
        findsOneWidget,
      );
    });

    testWidgets('导出备份可预览 JSON；导入非法备份内联报错、合法备份成功合并', (
      WidgetTester tester,
    ) async {
      final AppController c = AppController.test(initialTab: 3);
      final backup = await c.exportBackupJson();
      expect(backup, contains('mg-go-backup'));
      await _pumpShell(tester, controller: c);

      // 导出：先弹出敏感信息确认，再展示可滚动 JSON。
      await _tapVisible(tester, find.byKey(const Key('action-export')));
      expect(find.text('导出本地备份'), findsOneWidget);
      expect(find.textContaining('原始接口响应、VIN'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '继续导出'));
      await tester.pumpAndSettle();

      expect(find.text('备份已生成'), findsOneWidget);
      final preview = tester.widget<SelectableText>(
        find.byKey(const Key('backup-json-preview')),
      );
      expect(preview.data, contains('mg-go-backup'));
      expect(preview.data, contains('"records"'));
      expect(find.text('复制到剪贴板'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, '关闭'));
      await tester.pumpAndSettle();
      expect(find.text('备份已生成'), findsNothing);

      // 导入：非法 format → 内联错误，弹窗保留。
      await _tapVisible(tester, find.byKey(const Key('action-import')));
      expect(find.byKey(const Key('import-json-field')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('import-json-field')),
        '{"format":"not-mg07"}',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('import-confirm-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('import-error')), findsOneWidget);
      expect(find.textContaining('不是 MG Go 的备份文件'), findsOneWidget);
      expect(find.byKey(const Key('import-json-field')), findsOneWidget);

      // 导入：合法备份 → 收起弹窗并提示已导入。
      await tester.enterText(
        find.byKey(const Key('import-json-field')),
        backup,
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('import-confirm-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('import-json-field')), findsNothing);
      expect(find.textContaining('已导入'), findsOneWidget);
    });

    testWidgets('清空本地数据需勾选知晓二次确认，成功后回欢迎页并提示', (
      WidgetTester tester,
    ) async {
      final AppController c =
          AppController.test(initialTab: 3, privacyMode: true);
      await _pumpShell(tester, controller: c);

      await _tapVisible(tester, find.byKey(const Key('action-clear')));
      expect(find.text('清空本地数据？'), findsOneWidget);
      expect(find.textContaining('此操作不可恢复'), findsOneWidget);
      final confirmFinder = find.byKey(const Key('clear-confirm-button'));
      expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNull);

      await _tapVisible(tester, find.byKey(const Key('clear-ack')));
      expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNotNull);

      await tester.tap(confirmFinder);
      await tester.pumpAndSettle();

      expect(c.entered, isFalse);
      expect(c.canShowOfflineCache, isFalse);
      expect(c.vehicles, isEmpty);
      expect(c.settings.privacyMode, isFalse);
      // 清空设置后回到默认（跟随系统主题）。
      expect(c.settings.theme, AppThemePreference.system);
      expect(find.byType(WelcomePage), findsOneWidget);
      expect(find.byType(SettingsPage), findsNothing);
      expect(find.byKey(const Key('welcome-notice')), findsOneWidget);
      expect(find.text('本地数据已清空'), findsOneWidget);
    });

    testWidgets('退出登录需确认，确认后回欢迎页并保留提示', (
      WidgetTester tester,
    ) async {
      final AppController c = AppController.test(initialTab: 3);
      await _pumpShell(tester, controller: c);

      await _tapVisible(tester, find.byKey(const Key('logout-button')));
      expect(find.text('退出登录？'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '退出登录'));
      await tester.pumpAndSettle();

      expect(c.entered, isFalse);
      expect(find.byType(WelcomePage), findsOneWidget);
      expect(find.byKey(const Key('welcome-notice')), findsOneWidget);
      expect(find.text('已退出登录'), findsOneWidget);
      expect(find.byType(LoginPage), findsOneWidget);
    });
  });

  group('欢迎与真实登录', () {
    testWidgets('真实登录默认关闭，显式授权后可提交，失败后需重新授权', (
      WidgetTester tester,
    ) async {
      final AppController c = AppController.test();
      await c.logout();
      await _pumpShell(tester, controller: c);

      expect(c.entered, isFalse);
      expect(find.byType(WelcomePage), findsOneWidget);
      expect(find.text('MG Go'), findsWidgets);
      expect(find.text('只读车况与能耗台账'), findsOneWidget);
      expect(find.text('只读安全 · 无控车'), findsOneWidget);
      expect(find.text('本地优先 · 离线可查'), findsOneWidget);
      expect(find.text('月度能耗 · 清晰台账'), findsOneWidget);
      expect(find.text('已退出登录'), findsOneWidget);
      expect(find.textContaining('示例'), findsNothing);

      // 正式版默认展示登录表单：默认不允许、按钮禁用、风险文案可见。
      expect(find.byType(LoginPage), findsOneWidget);
      expect(c.allowLiveLogin, isFalse);
      final submitFinder = find.byKey(const Key('live-login-submit'));
      await tester.ensureVisible(submitFinder);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(submitFinder).onPressed, isNull);
      expect(find.textContaining('本次允许真实登录'), findsWidgets);
      expect(find.textContaining('登录可能使官方手机 App 的登录态失效'), findsOneWidget);
      expect(find.textContaining('本次仅尝试一次'), findsOneWidget);
      expect(find.textContaining('仅支持本人账号及本人授权车辆'), findsOneWidget);

      // 密码可显式显示 / 隐藏，默认隐藏。
      final passwordFieldFinder = find.descendant(
        of: find.byKey(const Key('login-password-field')),
        matching: find.byType(TextField),
      );
      await tester.ensureVisible(passwordFieldFinder);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(passwordFieldFinder).obscureText, isTrue);
      await tester.tap(find.byTooltip('显示密码'));
      await tester.pump();
      expect(
          tester.widget<TextField>(passwordFieldFinder).obscureText, isFalse);
      await tester.tap(find.byTooltip('隐藏密码'));
      await tester.pump();
      expect(tester.widget<TextField>(passwordFieldFinder).obscureText, isTrue);

      // 显式打开「本次允许真实登录」后按钮才可用。
      final allowSwitchFinder = find.byKey(
        const Key('allow-live-login-switch'),
      );
      await tester.ensureVisible(allowSwitchFinder);
      await tester.pumpAndSettle();
      await tester.tap(allowSwitchFinder);
      await tester.pumpAndSettle();
      expect(c.allowLiveLogin, isTrue);
      await tester.ensureVisible(submitFinder);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(submitFinder).onPressed, isNotNull);

      // 手机号格式校验：不合法时不调用登录。
      await tester.ensureVisible(find.byKey(const Key('login-phone-field')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('login-phone-field')),
        '12345',
      );
      await tester.ensureVisible(submitFinder);
      await tester.pumpAndSettle();
      await tester.tap(submitFinder);
      await tester.pumpAndSettle();
      expect(find.text('请输入 11 位中国大陆手机号'), findsOneWidget);
      expect(find.text('请输入密码'), findsOneWidget);
      expect(c.allowLiveLogin, isTrue);

      // 合法输入：测试控制器未配置网络客户端 → 失败内联提示，密码不回显。
      await tester.ensureVisible(find.byKey(const Key('login-phone-field')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('login-phone-field')),
        '13800138000',
      );
      await tester.ensureVisible(passwordFieldFinder);
      await tester.pumpAndSettle();
      await tester.enterText(passwordFieldFinder, 'Demo-pass-0707');
      await tester.pump();
      await tester.ensureVisible(submitFinder);
      await tester.pumpAndSettle();
      await tester.tap(submitFinder);
      await tester.pumpAndSettle();

      expect(c.entered, isFalse);
      expect(find.byKey(const Key('login-error')), findsOneWidget);
      expect(find.textContaining('当前控制器未配置网络客户端'), findsOneWidget);
      // 密码不得回显在界面文本中（输入框本身保持 obscureText）。
      final leakedPassword = find.byWidgetPredicate(
        (Widget w) =>
            w is Text &&
            ((w.data ?? w.textSpan?.toPlainText() ?? '')
                .contains('Demo-pass-0707')),
      );
      expect(leakedPassword, findsNothing);
      expect(tester.widget<TextField>(passwordFieldFinder).obscureText, isTrue);
      // 单次尝试：失败后授权关闭，重试必须再次显式开启。
      expect(c.allowLiveLogin, isFalse);
      expect(tester.widget<Switch>(allowSwitchFinder).value, isFalse);
      await tester.ensureVisible(submitFinder);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(submitFinder).onPressed, isNull);

      // 仍停留在登录页，未进入主壳。
      expect(c.entered, isFalse);
      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.byKey(const Key('login-error')), findsOneWidget);
    });
  });

  group('缺失字段与空态', () {
    testWidgets('车况缺失字段显示「接口未提供」；首页无数据时不猜测、不补 0', (
      WidgetTester tester,
    ) async {
      const Vehicle car = Vehicle(
        vin: 'LSJDEM07A0A000099',
        modelName: 'MG07 测试车',
        plateNumber: '沪A·T0707',
        relation: '1',
      );
      const VehicleStatus onlyBattery = VehicleStatus(batteryPercent: 50);
      final _PartialStatusController c = _PartialStatusController(
        car,
        onlyBattery,
      );
      await _pumpShell(tester, controller: c);
      expect(find.byType(DashboardPage), findsOneWidget);

      // 首页：只有电量 50% 是已知值；车锁/车窗/后备箱/空调状态与续航保持「—」，不猜测、不补 0。
      expect(find.text('50%'), findsOneWidget);
      expect(find.text('—'), findsWidgets);
      expect(find.text('已锁'), findsNothing);
      expect(find.text('未锁'), findsNothing);
      expect(find.text('已关'), findsNothing);
      expect(find.text('未关'), findsNothing);
      expect(find.text('已开'), findsNothing);
      expect(find.text('未开'), findsNothing);
      expect(find.text('已驻车'), findsNothing);
      expect(find.text('未插枪'), findsNothing);
      expect(find.text('0%'), findsNothing);
      expect(find.text('0 km'), findsNothing);

      // 进入车况二级页：缺失字段显示「接口未提供」，不推测状态。
      await _tapVisible(tester, find.byKey(const Key('dash-quick-lock')));
      expect(find.byType(StatusPage), findsOneWidget);
      expect(find.text('50'), findsWidgets);
      expect(find.text('接口未提供'), findsWidgets);
      expect(
        find.text('四轮胎压接口未提供，全部显示「接口未提供」，不做推测。'),
        findsOneWidget,
      );
      expect(find.textContaining('0/7 项有数据'), findsOneWidget);
      expect(find.text('已锁'), findsNothing);
      expect(find.text('未锁'), findsNothing);
      expect(find.text('在线'), findsNothing);
      expect(find.text('离线'), findsNothing);
      expect(find.text('充电中'), findsNothing);
      expect(find.text('0%'), findsNothing);
      expect(find.text('0 km'), findsNothing);
    });
  });
}
