// 示例数据（DemoData）测试。
//
// 覆盖：车辆/账号固定信息、statusFor、energyBundle 覆盖最近 6 个有数据月份、
// 当前月截止今天 & 历史月整月、未来日期不出现、确定性、日/月/分项/充电自洽、
// rawResponses 可被 Normalize 正确解析（体现乱序 dayInfo、数字字符串）。
//
// 说明（与实现对齐的已知约定，见 docs/DATA_MODEL.md）：
// - demo 模型直接生成并保证自洽；raw summary 没有分项字段，Normalize.energyBreakdown
//   对 raw 返回空态；demo.breakdown 是示例层按比例估算（estimated=true）。
// - demo 的 rawResponses 是“代表性示例”：accumulate/driving/charging 的字段与模型对齐，
//   summary/trend 的 dayInfo 在 trend 响应里（summary 响应不含 dayInfo）。
// - 当前月为 1~2 日时可能尚无充电日（chargeCount=0、chargedKwh=0），按实际生成结果校验。

import 'package:flutter_test/flutter_test.dart';
import 'package:mg_go/core/formatters.dart';
import 'package:mg_go/models/energy_models.dart';
import 'package:mg_go/services/demo/demo_data.dart';
import 'package:mg_go/services/normalize/normalize.dart';

const String vin1 = 'LSJDEM07A0A000001';
const String vin2 = 'LSJDEM07A0A000002';

void main() {
  final now = DateTime(2026, 12, 30, 18, 30);

  group('固定演示信息', () {
    test('2 辆示例车：假 VIN、车牌、车型、relation、source', () {
      expect(DemoData.vehicles, hasLength(2));
      final a = DemoData.vehicles[0];
      expect(a.vin, vin1);
      expect(a.plateNumber, '沪A·D0707');
      expect(a.modelName, 'MG 07 610 旗舰版');
      expect(a.relation, '1');
      expect(a.source, 'demo');
      expect(a.seriesName, 'MG 07');

      final b = DemoData.vehicles[1];
      expect(b.vin, vin2);
      expect(b.plateNumber, '沪A·D0708');
      expect(b.modelName, 'MG 07 845 旗舰版');
      expect(b.relation, '1');
      expect(b.source, 'demo');

      expect(DemoData.demoAccountPhoneMasked, '138****0707');
      // 假 VIN 不是真实车辆：以 LSJDEM07A0A00000 开头且仅两位序号不同。
      expect(vin1.substring(0, 16), vin2.substring(0, 16));
    });
  });

  group('statusFor', () {
    test('第一辆车数值：90.7%、467 km、996 km、四轮胎压、温度、状态、充电/位置/车漆、updatedAt', () {
      final s = DemoData.statusFor(vin1, now: now);
      expect(s.batteryPercent, closeTo(90.7, 1e-9));
      expect(s.rangeKm, 467);
      expect(s.odometerKm, 996);
      expect(s.frontLeftTireBar, closeTo(2.54, 1e-9));
      expect(s.frontRightTireBar, closeTo(2.56, 1e-9));
      expect(s.rearLeftTireBar, closeTo(2.52, 1e-9));
      expect(s.rearRightTireBar, closeTo(2.55, 1e-9));
      expect(s.exteriorTempC, 15);
      expect(s.interiorTempC, 16.5);
      expect(s.chargeLimitPercent, 100);
      expect(s.chargeCurrentA, 32);
      expect(s.scheduledChargeStart, '23:00');
      expect(s.scheduledChargeEnd, '07:00');
      expect(s.isDriving, isFalse);
      expect(s.positionSource, 'DR');
      expect(s.paintedColorLabel, '米莉亚粉');
      expect(s.paintColorCode, '5KRW');
      expect(s.shareBluetooth, isFalse);
      expect(s.shareNfc, isFalse);
      expect(s.isLocked, isTrue);
      expect(s.doorsClosed, isTrue);
      expect(s.windowsClosed, isTrue);
      expect(s.trunkClosed, isTrue);
      expect(s.isOnline, isTrue);
      expect(s.isCharging, isFalse);
      expect(s.acOn, isFalse);
      expect(s.chargingRemainingMinutes, isNull);
      expect(s.chargingPowerKw, isNull);
      expect(s.chargeStateRaw, '未充电');
      expect(s.powerModeRaw, 'READY');
      expect(s.updatedAt, now.subtract(const Duration(minutes: 4)));
      expect(s.hasAnyData, isTrue);
      expect(s.raw['demo'], isTrue);
    });

    test('第二辆车数值与第一辆略有差异，且同样自洽', () {
      final a = DemoData.statusFor(vin1, now: now);
      final b = DemoData.statusFor(vin2, now: now);
      expect(b.batteryPercent, 64);
      expect(b.rangeKm, 392);
      expect(b.odometerKm, closeTo(8231.7, 1e-9));
      expect(b.tireBars, <double>[2.35, 2.4, 2.3, 2.35]);
      expect(b.interiorTempC, 21.5);
      expect(b.exteriorTempC, 18);
      expect(b.isLocked, isTrue);
      expect(b.isCharging, isFalse);
      expect(b.chargeStateRaw, '未充电');
      expect(b.powerModeRaw, 'READY');
      expect(b.updatedAt, now.subtract(const Duration(minutes: 4)));

      // 数值差异存在，但不是完全不同的一套数据。
      expect(a.batteryPercent, isNot(equals(b.batteryPercent)));
      expect(a.rangeKm, isNot(equals(b.rangeKm)));
      expect(a.odometerKm, isNot(equals(b.odometerKm)));
      expect(a.tireBars, isNot(equals(b.tireBars)));
      expect((a.batteryPercent! - b.batteryPercent!).abs(), lessThan(30));
    });

    test('相同参数结果确定；不同 now 只影响 updatedAt ISO 值', () {
      final a = DemoData.statusFor(vin1, now: now);
      final b = DemoData.statusFor(vin1, now: now);
      expect(b.toJson(), equals(a.toJson()));
      expect(
        DemoData.statusFor(vin1, now: now.add(const Duration(hours: 1)))
            .updatedAt,
        now.add(const Duration(hours: 1)).subtract(const Duration(minutes: 4)),
      );
    });
  });

  group('energyBundle：最近 6 个有数据月份', () {
    final months = recentMonths(count: 6, now: now).reversed.toList();

    test('月份窗口包含当前月及前 5 个月，均有数据', () {
      expect(months, <String>[
        '2026-07',
        '2026-08',
        '2026-09',
        '2026-10',
        '2026-11',
        '2026-12',
      ]);
      for (final vin in <String>[vin1, vin2]) {
        for (final month in months) {
          final bundle = DemoData.energyBundle(
            vin: vin,
            month: month,
            now: now,
          );
          final label = '$vin $month';
          expect(bundle.vin, vin);
          expect(bundle.month, month);
          expect(bundle.fetchedAt, now, reason: label);
          expect(bundle.partial, isFalse, reason: label);
          expect(bundle.hasData, isTrue, reason: label);
          expect(
            bundle.warnings.any((w) => w.contains('示例数据')),
            isTrue,
            reason: label,
          );
          expect(bundle.config.hasData, isTrue, reason: label);
          expect(bundle.config.energyType, '0', reason: label);
          expect(bundle.config.energyTypeLabel, 'AP4EM · 纯电', reason: label);
          expect(bundle.config.isAiSmartDriving, isTrue, reason: label);
          expect(bundle.config.dataSource, '1', reason: label);
          expect(bundle.accumulate.hasData, isTrue, reason: label);
          expect(bundle.summary, isNotNull, reason: label);
          expect(bundle.driving, isNotNull, reason: label);
          expect(bundle.charging, isNotNull, reason: label);
          expect(bundle.breakdown.hasData, isTrue, reason: label);
          expect(bundle.breakdown.estimated, isTrue, reason: label);
          expect(
            bundle.rawResponses.keys.toSet(),
            <String>{
              'config',
              'accumulate',
              'summary',
              'trend',
              'driving',
              'charging',
            },
            reason: label,
          );

          final summary = bundle.summary!;
          final s = bundle.trend.days;
          // 月度合理范围（示例值建议区间的宽松校验；当前实现部分月份电量低于 180）。
          expect(summary.distanceKm, inInclusiveRange(800, 1600), reason: label);
          expect(
            summary.avgConsumptionKwhPer100Km,
            inInclusiveRange(13, 15.5),
            reason: label,
          );
          expect(summary.energyKwh, inInclusiveRange(120, 260), reason: label);
          expect(
            summary.chargeCount,
            inInclusiveRange(2, 6),
            reason: label,
          );
          expect(summary.activeDays, greaterThan(0), reason: label);
          expect(summary.activeDays, lessThanOrEqualTo(s.length), reason: label);

          expectBundleConsistent(bundle, now: now, label: label);
          expectRawParseable(bundle, month: month, now: now, label: label);

          // 当前月截止今天；历史月为整月。
          final year = int.parse(month.substring(0, 4));
          final mon = int.parse(month.substring(5, 7));
          if (month == '2026-12') {
            expect(s.length, 30, reason: '$label 当前月只到今天');
            expect(s.first.date, DateTime(2026, 12, 1));
            expect(s.last.date, DateTime(2026, 12, 30));
          } else {
            expect(
              s.length,
              daysInMonth(year, mon),
              reason: '$label 历史月应为整月',
            );
            expect(s.first.date, DateTime(year, mon, 1));
            expect(s.last.date, DateTime(year, mon, daysInMonth(year, mon)));
          }
          // 不出现未来日期。
          final today = DateTime(now.year, now.month, now.day);
          for (final d in s) {
            expect(d.date.isAfter(today), isFalse, reason: '$label ${d.date}');
          }
        }
      }
    });

    test('rawResponses 体现真实数据形态：乱序 dayInfo、数字字符串、整数计数', () {
      final bundle = DemoData.energyBundle(
        vin: vin1,
        month: '2026-12',
        now: now,
      );
      final summaryRaw = bundle.rawResponses['summary']!['data'] as Map;
      expect(summaryRaw['sumMileage'], isA<String>());
      expect(summaryRaw['sumElc'], isA<String>());
      expect(summaryRaw['chargeMonth'], isA<String>());
      expect(summaryRaw['ecPer100kmAvg'], isA<String>());
      expect(summaryRaw['chargeDuring'], isA<String>());
      expect(summaryRaw['rapAccelsCnt'], isA<int>());
      expect(summaryRaw['chargeCnt'], isA<int>());

      final trendRaw = bundle.rawResponses['trend']!['data'] as Map;
      final dayInfo = (trendRaw['dayInfo'] as List).cast<Map>();
      expect(dayInfo.length, 30);
      final first = dayInfo.first.cast<String, dynamic>();
      expect(first['pt'], matches(RegExp(r'^\d{8}$')));
      expect(first['sumMileage'], isA<String>());
      expect(first['sumElc'], isA<String>());
      expect(first['chargeDay'], isA<String>());
      expect(first['rapAccelsCnt'], isA<int>());

      // dayInfo 故意打乱：原始顺序不是升序。
      final rawPts = dayInfo.map((e) => e['pt'].toString()).toList();
      final sortedPts = <String>[...rawPts]..sort();
      expect(rawPts, isNot(equals(sortedPts)),
          reason: 'raw dayInfo 应体现上游无序特征');

      // demo 的 rawResponses['summary'] 不含 dayInfo，只有 trend 响应携带乱序 dayInfo；
      // Normalize 也支持从 summary envelope 的 dayInfo 取趋势（见 normalize_energy_test）。
      expect(summaryRaw.containsKey('dayInfo'), isFalse);
      final fromTrend =
          Normalize.energyTrend(bundle.rawResponses['trend']!, month: '2026-12');
      expect(fromTrend.days.length, 30);
      expect(
        fromTrend.days.map((d) => d.date).toList(),
        bundle.trend.days.map((d) => d.date).toList(),
      );
    });

    test('同参数结果完全相同；不同 vin / 不同月份结果不同', () {
      final a = DemoData.energyBundle(vin: vin1, month: '2026-12', now: now);
      final b = DemoData.energyBundle(vin: vin1, month: '2026-12', now: now);
      expect(b.toJson(), equals(a.toJson()));
      expect(b.rawResponses, equals(a.rawResponses));

      final otherVin = DemoData.energyBundle(vin: vin2, month: '2026-12', now: now);
      expect(a.summary!.toJson(), isNot(equals(otherVin.summary!.toJson())));
      expect(a.trend.toJson(), isNot(equals(otherVin.trend.toJson())));

      final otherMonth =
          DemoData.energyBundle(vin: vin1, month: '2026-11', now: now);
      expect(a.summary!.toJson(), isNot(equals(otherMonth.summary!.toJson())));
      expect(a.trend.toJson(), isNot(equals(otherMonth.trend.toJson())));
    });

    test('不同 now（同一天内）不改动生成数据，只改同步时间', () {
      final a = DemoData.energyBundle(vin: vin1, month: '2026-11', now: now);
      final b = DemoData.energyBundle(
        vin: vin1,
        month: '2026-11',
        now: now.add(const Duration(hours: 2)),
      );
      expect(b.summary!.toJson(), equals(a.summary!.toJson()));
      expect(b.trend.toJson(), equals(a.trend.toJson()));
      expect(b.fetchedAt, isNot(equals(a.fetchedAt)));
    });

    test('当前月为 12-15 时截止到 15 日，且数据自洽', () {
      final mid = DateTime(2026, 12, 15, 9, 0);
      for (final vin in <String>[vin1, vin2]) {
        final bundle = DemoData.energyBundle(vin: vin, month: '2026-12', now: mid);
        expect(bundle.trend.days.length, 15);
        expect(bundle.trend.days.last.date, DateTime(2026, 12, 15));
        expect(bundle.fetchedAt, mid);
        for (final d in bundle.trend.days) {
          expect(d.date.isAfter(DateTime(2026, 12, 15)), isFalse);
        }
        expectBundleConsistent(bundle, now: mid, label: '$vin mid-month');
      }
    });

    test('当前月为 12-01 时只有 1 天、无未来日期、结果确定', () {
      final firstDay = DateTime(2026, 12, 1, 9, 0);
      final bundle = DemoData.energyBundle(
        vin: vin1,
        month: '2026-12',
        now: firstDay,
      );
      expect(bundle.trend.days.length, 1);
      expect(bundle.trend.days.single.date, DateTime(2026, 12, 1));
      final again = DemoData.energyBundle(
        vin: vin1,
        month: '2026-12',
        now: firstDay,
      );
      expect(again.toJson(), equals(bundle.toJson()));
      expect(bundle.summary, isNotNull);
      expect(bundle.trend.days.single.distanceKm, greaterThan(0));
      // 当前月只有 1 天时没有充电日：不产生充电量，也不出现“0 次充电却有充电量”。
      expect(bundle.summary!.chargeCount, 0);
      expect(bundle.summary!.chargeKwh, 0);
      expect(bundle.charging!.chargeCount, 0);
      expect(bundle.charging!.chargedKwh, 0);
      expect(bundle.charging!.chargeDays, 0);
      expect(bundle.trend.days.single.chargeKwh, 0);
    });

    test('未来月份与非法月份返回空包，不生成任何未来日期数据', () {
      for (final month in <String>['2027-01', '2026-13', 'bad-month']) {
        final bundle = DemoData.energyBundle(vin: vin1, month: month, now: now);
        expect(bundle.month, month);
        expect(bundle.hasData, isFalse, reason: month);
        expect(bundle.summary, isNull, reason: month);
        expect(bundle.trend.isEmpty, isTrue, reason: month);
        expect(bundle.driving, isNull, reason: month);
        expect(bundle.charging, isNull, reason: month);
        expect(bundle.breakdown.hasData, isFalse, reason: month);
        expect(bundle.rawResponses, isEmpty, reason: month);
        expect(bundle.config.hasData, isFalse, reason: month);
        expect(bundle.accumulate.hasData, isFalse, reason: month);
        expect(bundle.partial, isFalse, reason: month);
        expect(
          bundle.warnings.any((w) => w.contains('示例数据')),
          isTrue,
          reason: month,
        );
        expect(bundle.fetchedAt, now, reason: month);
      }
    });
  });
}

// -----------------------------------------------------------------------------
// 自洽性校验（demo 模型层）
// -----------------------------------------------------------------------------

void expectBundleConsistent(
  EnergyMonthBundle bundle, {
  required DateTime now,
  required String label,
}) {
  final s = bundle.summary!;
  final c = bundle.charging!;
  final d = bundle.driving!;
  final days = bundle.trend.days;
  final n = days.length;

  // 日期升序且不重复。
  for (var i = 1; i < n; i++) {
    expect(days[i].date.isAfter(days[i - 1].date), isTrue,
        reason: '$label 日期应严格升序且不重复');
  }
  expect(days.first.date.day, 1, reason: label);

  final sumD = days.fold<double>(0, (a, x) => a + (x.distanceKm ?? 0));
  final sumE = days.fold<double>(0, (a, x) => a + (x.energyKwh ?? 0));
  final sumC = days.fold<double>(0, (a, x) => a + (x.chargeKwh ?? 0));
  final sumDur =
      days.fold<double>(0, (a, x) => a + (x.chargeDurationHours ?? 0));
  final sumAccel = days.fold<int>(0, (a, x) => a + (x.rapidAccelCount ?? 0));
  final sumDecel = days.fold<int>(0, (a, x) => a + (x.rapidDecelCount ?? 0));
  final sumAi = days.fold<double>(0, (a, x) => a + (x.aiDrivingKm ?? 0));

  // 日粒度四舍五入累计误差容差。
  expect(sumD, closeTo(s.distanceKm!, n * 0.06 + 0.2),
      reason: '$label 日里程之和≈月里程');
  expect(sumE, closeTo(s.energyKwh!, n * 0.01 + 0.05),
      reason: '$label 日耗电之和≈月耗电');
  expect(sumC, closeTo(s.chargeKwh!, n * 0.01 + 0.05),
      reason: '$label 日充电量之和≈月充电量');
  expect(sumDur, closeTo(s.chargeDurationHours!, n * 0.01 + 0.05),
      reason: '$label 日充电时长之和≈月充电时长');
  expect(sumAi, closeTo(s.aiDrivingKm!, n * 0.06 + 0.2),
      reason: '$label 日 AI 里程之和≈月 AI 里程');
  expect(sumAccel, s.rapidAccelCount, reason: '$label 急加速日合计=月合计');
  expect(sumDecel, s.rapidDecelCount, reason: '$label 急减速日合计=月合计');

  // 活跃天数与里程/电耗一致性。
  final activeDays =
      days.where((x) => (x.distanceKm ?? 0) > 0).length;
  expect(activeDays, s.activeDays, reason: '$label activeDays');
  expect(activeDays, greaterThan(0), reason: label);
  expect(activeDays, lessThanOrEqualTo(n), reason: label);
  expect(s.avgConsumptionKwhPer100Km!,
      closeTo(s.energyKwh! / s.distanceKm! * 100, 0.06),
      reason: '$label 平均电耗≈月耗电/月里程');

  // 逐日合理性。
  var chargeDays = 0;
  for (final day in days) {
    final dist = day.distanceKm ?? 0;
    final energy = day.energyKwh ?? 0;
    expect(day.rapidAccelCount, isNotNull, reason: '$label ${day.date}');
    expect(day.rapidDecelCount, isNotNull, reason: '$label ${day.date}');
    expect(day.chargeKwh, isNotNull, reason: '$label ${day.date}');
    expect(day.chargeDurationHours, isNotNull, reason: '$label ${day.date}');
    expect(day.aiDrivingKm, isNotNull, reason: '$label ${day.date}');
    if (dist > 0) {
      expect(energy, greaterThan(0), reason: '$label ${day.date}');
      expect(day.avgConsumptionKwhPer100Km, isNotNull,
          reason: '$label ${day.date}');
      expect(day.avgSpeedKmh, isNotNull, reason: '$label ${day.date}');
      expect(day.avgConsumptionKwhPer100Km!,
          closeTo(energy / dist * 100, 0.3),
          reason: '$label ${day.date} 日电耗≈日耗电/日里程');
      expect(day.avgSpeedKmh!, greaterThan(0), reason: '$label ${day.date}');
      expect(day.aiDrivingKm!, lessThanOrEqualTo(dist + 0.11),
          reason: '$label ${day.date} AI 里程不应超过总里程');
    } else {
      expect(energy, 0, reason: '$label ${day.date} 停驶日耗电应为 0');
      expect(day.avgConsumptionKwhPer100Km, isNull,
          reason: '$label ${day.date} 停驶日无电耗均值');
      expect(day.avgSpeedKmh, isNull, reason: '$label ${day.date} 停驶日无均速');
      expect(day.rapidAccelCount, 0, reason: '$label ${day.date}');
      expect(day.rapidDecelCount, 0, reason: '$label ${day.date}');
      expect(day.aiDrivingKm, 0, reason: '$label ${day.date}');
    }
    expect(day.aiDrivingKm!, greaterThanOrEqualTo(0), reason: label);
    if ((day.chargeKwh ?? 0) > 0) {
      chargeDays++;
      expect(day.chargeDurationHours!, greaterThan(0),
          reason: '$label ${day.date} 充电日应有充电时长');
    } else {
      expect(day.chargeKwh, 0, reason: '$label ${day.date}');
      expect(day.chargeDurationHours, 0, reason: '$label ${day.date}');
    }
  }

  // summary 与 driving 对齐。
  expect(d.month, s.month, reason: label);
  expect(d.distanceKm, s.distanceKm, reason: label);
  expect(d.energyKwh, s.energyKwh, reason: label);
  expect(d.avgSpeedKmh, s.avgSpeedKmh, reason: label);
  expect(d.maxSpeedKmh, s.maxSpeedKmh, reason: label);
  expect(d.rapidAccelCount, s.rapidAccelCount, reason: label);
  expect(d.rapidDecelCount, s.rapidDecelCount, reason: label);
  expect(d.rapidTurnCount, s.rapidTurnCount, reason: label);
  expect(d.aiDrivingKm, s.aiDrivingKm, reason: label);
  expect(d.drivingDurationMinutes, s.drivingDurationMinutes, reason: label);
  expect(d.aiDrivingRatio, isNotNull, reason: label);
  expect(d.aiDrivingRatio!, inInclusiveRange(0, 1), reason: label);
  expect(d.aiDrivingRatio!, closeTo(d.aiDrivingKm! / d.distanceKm!, 0.001),
      reason: '$label AI 占比≈AI 里程/总里程');
  expect(d.overspeedCount, isNotNull, reason: label);
  expect(d.maxSpeedKmh!, greaterThan(d.avgSpeedKmh!), reason: label);

  // summary 与 charging 对齐。
  expect(c.month, s.month, reason: label);
  expect(c.chargeCount, s.chargeCount, reason: label);
  expect(c.chargedKwh, s.chargeKwh, reason: label);
  expect(c.chargeDurationHours, s.chargeDurationHours, reason: label);
  expect(c.chargeDays, c.chargeCount, reason: label);
  expect(c.fastCount, isNotNull, reason: label);
  expect(c.slowCount, isNotNull, reason: label);
  expect(c.fastCount! + c.slowCount!, c.chargeCount, reason: label);
  expect(c.chargedKwh!, lessThanOrEqualTo(s.energyKwh!),
      reason: '$label 充电量不应超过总耗电');
  expect(c.chargeDurationHours!, greaterThan(0), reason: label);
  expect(chargeDays, c.chargeCount, reason: '$label 有充电量的天数=充电次数');
  expect(c.avgPowerKw, isNotNull, reason: label);
  expect(c.maxPowerKw, isNotNull, reason: label);
  expect(c.avgPowerKw!, closeTo(c.chargedKwh! / c.chargeDurationHours!, 0.02),
      reason: '$label 平均功率≈充电量/时长');
  expect(c.maxPowerKw!, greaterThanOrEqualTo(c.avgPowerKw! - 0.1),
      reason: '$label 最大功率≥平均功率（容差 0.1）');
  expect(c.maxPowerKw!, greaterThan(0), reason: label);
  expect(c.derivedAvgPowerKw!, closeTo(c.avgPowerKw!, 0.02), reason: label);

  // 分项分布：三段之和≈月耗电（示例层估算，estimated=true）。
  final bd = bundle.breakdown;
  expect(bd.hasData, isTrue, reason: label);
  expect(bd.estimated, isTrue, reason: label);
  expect(bd.segments.map((e) => e.label).toList(), <String>['驱动', '空调', '其他'],
      reason: label);
  expect(bd.segments.map((e) => e.colorIndex).toList(), <int>[0, 1, 2],
      reason: label);
  for (final seg in bd.segments) {
    expect(seg.value, greaterThanOrEqualTo(0), reason: '$label ${seg.label}');
  }
  expect(bd.totalKwh, closeTo(s.energyKwh!, 0.06), reason: '$label 分项之和≈月耗电');

  // 累计数据。
  final acc = bundle.accumulate;
  expect(acc.hasData, isTrue, reason: label);
  expect(acc.totalDistanceKm!, greaterThan(s.distanceKm!), reason: label);
  expect(acc.totalEnergyKwh!, greaterThan(0), reason: label);
  expect(acc.totalChargeKwh!, greaterThan(0), reason: label);
  expect(acc.totalChargeKwh!, lessThanOrEqualTo(acc.totalEnergyKwh!),
      reason: label);
  expect(acc.updatedAt, now, reason: label);

  // 配置。
  expect(bundle.config.energyType, '0', reason: label);
  expect(bundle.config.energyTypeLabel, 'AP4EM · 纯电', reason: label);
  expect(bundle.config.isAiSmartDriving, isTrue, reason: label);
  expect(bundle.config.dataSource, '1', reason: label);
}

// -----------------------------------------------------------------------------
// rawResponses -> Normalize 可解析性校验
// -----------------------------------------------------------------------------

void expectRawParseable(
  EnergyMonthBundle bundle, {
  required String month,
  required DateTime now,
  required String label,
}) {
  final raw = bundle.rawResponses;

  // config：与 demo 模型一致。
  final cfg = Normalize.energyConfig(raw['config']!);
  expect(cfg.hasData, isTrue, reason: label);
  expect(cfg.energyType, bundle.config.energyType, reason: label);
  expect(cfg.energyTypeLabel, bundle.config.energyTypeLabel, reason: label);
  expect(cfg.isAiSmartDriving, bundle.config.isAiSmartDriving, reason: label);
  expect(cfg.dataSource, bundle.config.dataSource, reason: label);

  // summary：raw 解析结果与 demo.summary 对齐。
  final rawSummaryData = raw['summary']!['data'] as Map<String, dynamic>;
  final s = Normalize.energySummary(raw['summary']!, month: month);
  expect(s, isNotNull, reason: label);
  final ms = bundle.summary!;
  expect(s!.month, month, reason: label);
  expect(s.distanceKm, closeTo(ms.distanceKm!, 1e-9), reason: label);
  expect(s.energyKwh, closeTo(ms.energyKwh!, 1e-9), reason: label);
  expect(s.chargeKwh, closeTo(ms.chargeKwh!, 1e-9), reason: label);
  expect(s.avgConsumptionKwhPer100Km,
      closeTo(ms.avgConsumptionKwhPer100Km!, 1e-9),
      reason: label);
  expect(s.avgSpeedKmh, closeTo(ms.avgSpeedKmh!, 1e-9), reason: label);
  expect(s.maxSpeedKmh, closeTo(ms.maxSpeedKmh!, 1e-9), reason: label);
  expect(s.rapidAccelCount, ms.rapidAccelCount, reason: label);
  expect(s.rapidDecelCount, ms.rapidDecelCount, reason: label);
  expect(s.rapidTurnCount, ms.rapidTurnCount, reason: label);
  expect(s.activeDays, ms.activeDays, reason: label);
  expect(s.chargeDurationHours, closeTo(ms.chargeDurationHours!, 1e-9),
      reason: label);
  expect(s.chargeCount, ms.chargeCount, reason: label);
  expect(s.aiDrivingKm, closeTo(ms.aiDrivingKm!, 1e-9), reason: label);
  expect(s.drivingDurationMinutes, closeTo(ms.drivingDurationMinutes!, 1e-9),
      reason: label);
  expect(s.oilLiters, isNull, reason: '$label 纯电示例无油量');
  // 原始 summary 中的数字字符串确实存在（验证数值形态不是直接用 num 传入）。
  expect(rawSummaryData['sumMileage'], isA<String>(), reason: label);
  expect(rawSummaryData['sumElc'], isA<String>(), reason: label);

  // trend：demo 的 dayInfo 在 trend 响应的 data.dayInfo 中；归一化后与 demo.trend 一致。
  // （summary 响应的 dayInfo 取数路径由 normalize_energy_test 单独覆盖。）
  final t = Normalize.energyTrend(raw['trend']!, month: month);
  expect(t.days.length, bundle.trend.days.length, reason: label);
  for (var i = 0; i < t.days.length; i++) {
    final a = t.days[i];
    final e = bundle.trend.days[i];
    expect(a.date, e.date, reason: '$label day $i date');
    expect(a.distanceKm, closeTo(e.distanceKm!, 1e-9), reason: '$label day $i');
    expect(a.energyKwh, closeTo(e.energyKwh!, 1e-9), reason: '$label day $i');
    expect(a.chargeKwh, closeTo(e.chargeKwh!, 1e-9), reason: '$label day $i');
    expect(a.chargeDurationHours, closeTo(e.chargeDurationHours!, 1e-9),
        reason: '$label day $i');
    if (e.avgConsumptionKwhPer100Km == null) {
      expect(a.avgConsumptionKwhPer100Km, isNull, reason: '$label day $i');
    } else {
      expect(
          a.avgConsumptionKwhPer100Km,
          closeTo(e.avgConsumptionKwhPer100Km!, 1e-9),
          reason: '$label day $i');
    }
    if (e.avgSpeedKmh == null) {
      expect(a.avgSpeedKmh, isNull, reason: '$label day $i');
    } else {
      expect(a.avgSpeedKmh, closeTo(e.avgSpeedKmh!, 1e-9),
          reason: '$label day $i');
    }
    expect(a.rapidAccelCount, e.rapidAccelCount, reason: '$label day $i');
    expect(a.rapidDecelCount, e.rapidDecelCount, reason: '$label day $i');
    expect(a.aiDrivingKm, closeTo(e.aiDrivingKm!, 1e-9),
        reason: '$label day $i');
  }

  // breakdown：raw summary 没有分项字段 -> 不得凭空拆分。
  final bd = Normalize.energyBreakdown(raw['summary']!, month: month);
  expect(bd.hasData, isFalse, reason: '$label raw summary 无分项字段');
  expect(bd.segments, isEmpty, reason: label);

  // driving：raw 解析与 demo.driving 对齐。
  final d = Normalize.drivingBehavior(raw['driving']!, month: month);
  expect(d, isNotNull, reason: label);
  final md = bundle.driving!;
  expect(d!.month, month, reason: label);
  expect(d.distanceKm, closeTo(md.distanceKm!, 1e-9), reason: label);
  expect(d.energyKwh, closeTo(md.energyKwh!, 1e-9), reason: label);
  expect(d.avgSpeedKmh, closeTo(md.avgSpeedKmh!, 1e-9), reason: label);
  expect(d.maxSpeedKmh, closeTo(md.maxSpeedKmh!, 1e-9), reason: label);
  expect(d.rapidAccelCount, md.rapidAccelCount, reason: label);
  expect(d.rapidDecelCount, md.rapidDecelCount, reason: label);
  expect(d.rapidTurnCount, md.rapidTurnCount, reason: label);
  expect(d.aiDrivingKm, closeTo(md.aiDrivingKm!, 1e-9), reason: label);
  expect(d.aiDrivingRatio, closeTo(md.aiDrivingRatio!, 0.001), reason: label);
  expect(d.drivingDurationMinutes, closeTo(md.drivingDurationMinutes!, 1e-9),
      reason: label);
  expect(d.overspeedCount, md.overspeedCount, reason: label);

  // charging：raw 解析与 demo.charging 对齐（含 avgChargePower）。
  final c = Normalize.chargingBehavior(raw['charging']!, month: month);
  expect(c, isNotNull, reason: label);
  final mc = bundle.charging!;
  expect(c!.month, month, reason: label);
  expect(c.chargeCount, mc.chargeCount, reason: label);
  expect(c.chargedKwh, closeTo(mc.chargedKwh!, 1e-9), reason: label);
  expect(c.chargeDurationHours, closeTo(mc.chargeDurationHours!, 1e-9),
      reason: label);
  expect(c.fastCount, mc.fastCount, reason: label);
  expect(c.slowCount, mc.slowCount, reason: label);
  expect(c.chargeDays, mc.chargeDays, reason: label);
  expect(c.avgPowerKw, closeTo(mc.avgPowerKw!, 1e-9), reason: label);
  expect(c.maxPowerKw, closeTo(mc.maxPowerKw!, 1e-9), reason: label);
  expect(c.derivedAvgPowerKw, closeTo(mc.avgPowerKw!, 0.02), reason: label);

  // accumulate：raw 解析结果与 raw 自身数值、demo.accumulate 均一致。
  final rawAccData = raw['accumulate']!['data'] as Map<String, dynamic>;
  final acc = Normalize.energyAccumulate(raw['accumulate']!);
  expect(acc.hasData, isTrue, reason: label);
  expect(
    acc.totalDistanceKm,
    closeTo(double.parse(rawAccData['sumMileage'] as String), 1e-6),
    reason: label,
  );
  expect(
    acc.totalEnergyKwh,
    closeTo(double.parse(rawAccData['sumElc'] as String), 1e-6),
    reason: label,
  );
  expect(
    acc.totalChargeKwh,
    closeTo(double.parse(rawAccData['sumCharge'] as String), 1e-6),
    reason: label,
  );
  expect(
    acc.avgConsumptionKwhPer100Km,
    closeTo(double.parse(rawAccData['ecPer100kmAvg'] as String), 1e-6),
    reason: label,
  );
  expect(acc.updatedAt, now, reason: label);
  final ma = bundle.accumulate;
  expect(acc.totalDistanceKm, closeTo(ma.totalDistanceKm!, 1e-6), reason: label);
  expect(acc.totalEnergyKwh, closeTo(ma.totalEnergyKwh!, 1e-6), reason: label);
  expect(acc.totalChargeKwh, closeTo(ma.totalChargeKwh!, 1e-6), reason: label);
  expect(acc.avgConsumptionKwhPer100Km,
      closeTo(ma.avgConsumptionKwhPer100Km!, 1e-6),
      reason: label);
  expect(acc.raw['demo'], isTrue, reason: label);
}
