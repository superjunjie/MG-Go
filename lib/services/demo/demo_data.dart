import '../../core/formatters.dart';
import '../../models/energy_models.dart';
import '../../models/vehicle.dart';
import '../../models/vehicle_status.dart';

/// 确定性示例数据。
///
/// - 车辆、VIN、车牌、手机号均为自造演示值（VIN 不是任何真实车辆）；
/// - 同一 `vin + month` 生成结果恒定；不依赖网络、系统时间（除 `now`）；
/// - 数值彼此自洽：日耗电 = 日里程 × 当日电耗 / 100；月充电量 ≤ 月总耗电；
/// - 仅用于示例模式，界面必须持续标注「示例数据」。
abstract final class DemoData {
  static const String demoAccountPhoneMasked = '138****0707';
  static const String demoVin = 'LSJDEM07A0A000001';

  static const List<Vehicle> vehicles = <Vehicle>[
    Vehicle(
      vin: demoVin,
      modelName: 'MG 07 610 旗舰版',
      seriesName: 'MG 07',
      plateNumber: '沪A·D0707',
      relation: '1',
      source: 'demo',
      raw: <String, dynamic>{'demo': true, 'boundDays': 428},
    ),
    Vehicle(
      vin: 'LSJDEM07A0A000002',
      modelName: 'MG 07 845 旗舰版',
      seriesName: 'MG 07',
      plateNumber: '沪A·D0708',
      relation: '1',
      source: 'demo',
      raw: <String, dynamic>{'demo': true, 'boundDays': 186},
    ),
  ];

  static const List<String> _demoWarnings = <String>['示例数据，非真实车辆数据'];

  static VehicleStatus statusFor(String vin, {DateTime? now}) {
    final current = now ?? DateTime.now();
    final second = vin == vehicles[1].vin;
    // 第一辆预览车按 docs/QUERY_MAPPING_DATA_FIELDS.md 的真实 MG07 样本对齐：
    // 90.7%、467 km、996 km、胎压约 2.52~2.56 bar、车内外 15/16.5℃；
    // 车锁已锁、尾门关闭、空调关闭、未充电；充电上限 100%、32A、预约 23:00–次日 07:00；
    // 位置来自 DR 坐标（约 28.295, 112.925）；车漆为米莉亚粉（paintColor=粉 / 5KRW）。
    final status = VehicleStatus(
      batteryPercent: second ? 64 : 90.7,
      rangeKm: second ? 392 : 467,
      odometerKm: second ? 8231.7 : 996,
      frontLeftTireBar: second ? 2.35 : 2.54,
      frontRightTireBar: second ? 2.4 : 2.56,
      rearLeftTireBar: second ? 2.3 : 2.52,
      rearRightTireBar: second ? 2.35 : 2.55,
      exteriorTempC: second ? 18 : 15,
      interiorTempC: second ? 21.5 : 16.5,
      isLocked: true,
      doorsClosed: true,
      windowsClosed: true,
      trunkClosed: true,
      isOnline: true,
      isCharging: false,
      acOn: false,
      chargingRemainingMinutes: null,
      chargingPowerKw: null,
      chargeStateRaw: '未充电',
      powerModeRaw: 'READY',
      chargeLimitPercent: second ? 90 : 100,
      chargeCurrentA: second ? 16 : 32,
      scheduledChargeStart: '23:00',
      scheduledChargeEnd: '07:00',
      scheduledChargeEnabled: true,
      reservationChargeStatusRaw: 3,
      acTargetTempC: second ? 22.0 : 21.5,
      isDriving: false,
      gearRaw: '1',
      latitude: second ? 28.31 : 28.295,
      longitude: second ? 112.91 : 112.925,
      positionSource: 'DR',
      positionUpdatedAt: current.subtract(const Duration(hours: 8)),
      positionAvailable: true,
      paintColor: second ? '蓝' : '粉',
      paintColorCode: second ? '5KRN' : '5KRW',
      saleModelName: 'MG 07',
      shareBluetooth: false,
      shareNfc: false,
      updatedAt: current.subtract(const Duration(minutes: 4)),
      raw: <String, dynamic>{
        'demo': true,
        'note': '示例数据，非真实车辆',
        'vehicleName': second ? 'MG 07 845 旗舰版' : 'MG 07 610 旗舰版',
      },
    );
    return status;
  }

  /// 生成某月的完整示例能耗包；不支持的/未来月份返回空包（hasData=false）。
  static EnergyMonthBundle energyBundle({
    required String vin,
    required String month,
    DateTime? now,
  }) {
    final nowDate = now ?? DateTime.now();
    final match = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(month);
    if (match == null) return _emptyBundle(vin, month, nowDate);
    final year = int.parse(match.group(1)!);
    final mon = int.parse(match.group(2)!);
    if (mon < 1 || mon > 12) return _emptyBundle(vin, month, nowDate);
    final currentMonth = monthKeyOf(nowDate);
    if (month.compareTo(currentMonth) > 0) {
      return _emptyBundle(vin, month, nowDate);
    }
    final isCurrent = month == currentMonth;
    final lastDay = isCurrent ? nowDate.day : daysInMonth(year, mon);
    if (lastDay <= 0) return _emptyBundle(vin, month, nowDate);

    final second = vin == vehicles[1].vin;
    final rng = _DemoRng(_seedFor(vin, month));
    final baseConsumption = second ? 14.9 : 14.1;

    // 预先确定充电日（每月 2–5 次，确定性）。
    final chargeDaySet = <int>{};
    for (var d = 2; d <= lastDay; d++) {
      if (rng.chance(0.16)) chargeDaySet.add(d);
    }
    if (chargeDaySet.isEmpty && lastDay >= 3) {
      chargeDaySet.add((lastDay / 2).round());
    }
    // 每月至少 1 次（月初）或 2 次（有过半月份）充电，最多 6 次。
    final minCharge = lastDay >= 14 ? 2 : 1;
    if (chargeDaySet.length < minCharge && lastDay >= 3) {
      for (final candidate in <int>[
        (lastDay * 0.35).round(),
        (lastDay * 0.65).round(),
        lastDay - 1,
      ]) {
        if (candidate >= 2 && candidate <= lastDay) {
          chargeDaySet.add(candidate);
        }
        if (chargeDaySet.length >= minCharge) break;
      }
    }
    if (chargeDaySet.length > 6) {
      final sorted = chargeDaySet.toList()..sort();
      chargeDaySet
        ..clear()
        ..addAll(sorted.take(6));
    }
    final chargeDays = chargeDaySet.toList()..sort();

    final drafts = <_DemoDayDraft>[];
    var totalDistance = 0.0;
    var totalEnergy = 0.0;
    var totalAi = 0.0;
    var totalDriveMinutes = 0.0;
    var activeDays = 0;
    var rapidAccel = 0;
    var rapidDecel = 0;
    var rapidTurn = 0;
    var maxAvgSpeed = 0.0;

    for (var day = 1; day <= lastDay; day++) {
      final date = DateTime(year, mon, day);
      final weekend =
          date.weekday == DateTime.saturday || date.weekday == DateTime.sunday;
      var distance = 0.0;
      var consumption = 0.0;
      var energy = 0.0;
      var avgSpeed = 0.0;
      var aiKm = 0.0;
      var accel = 0;
      var decel = 0;
      var turn = 0;
      if (!rng.chance(weekend ? 0.24 : 0.07)) {
        distance = rng.between(weekend ? 18 : 26, weekend ? 72 : 66) *
            (second ? 0.92 : 1.0);
        if (distance < 2) {
          distance = 0;
        } else {
          consumption = baseConsumption + rng.between(-1.0, 1.2) +
              (weekend ? -0.15 : 0.0);
          if (consumption < 11.8) consumption = 11.8;
          energy = distance * consumption / 100;
          avgSpeed = rng.between(weekend ? 32 : 27, weekend ? 52 : 46);
          aiKm = distance *
              (weekend ? rng.between(0.04, 0.20) : rng.between(0.12, 0.38));
          accel = (distance / 100 * rng.between(1.2, 3.6)).round();
          decel = (distance / 100 * rng.between(0.8, 2.4)).round();
          turn = (distance / 100 * rng.between(1.6, 4.2)).round();
          activeDays++;
          totalDistance += distance;
          totalEnergy += energy;
          totalAi += aiKm;
          totalDriveMinutes += distance / avgSpeed * 60;
          if (avgSpeed > maxAvgSpeed) maxAvgSpeed = avgSpeed;
          rapidAccel += accel;
          rapidDecel += decel;
          rapidTurn += turn;
        }
      }
      drafts.add(
        _DemoDayDraft(
          date: date,
          distance: distance,
          consumption: consumption,
          energy: energy,
          avgSpeed: avgSpeed,
          aiKm: aiKm,
          accel: accel,
          decel: decel,
          turn: turn,
        ),
      );
    }

    // 充电分布：总充电量 ≤ 月总耗电；平均/最大功率来自实际的功率设定。
    final chargeWeights = <double>[
      for (var i = 0; i < chargeDays.length; i++) rng.between(0.75, 1.25),
    ];
    final weightSum =
        chargeWeights.fold<double>(0, (sum, w) => sum + w);
    final chargeTotal = chargeDays.isEmpty
        ? 0.0
        : totalEnergy * rng.between(0.62, 0.84);
    final chargeByDay = <int, _DemoCharge>{};
    var chargeHoursTotal = 0.0;
    var chargePowerMax = 0.0;
    var fastCount = 0;
    var slowCount = 0;
    for (var i = 0; i < chargeDays.length; i++) {
      final kwh = weightSum <= 0 ? 0.0 : chargeTotal * chargeWeights[i] / weightSum;
      final isFast = i == chargeDays.length - 1;
      final power = isFast ? rng.between(38, 52) : rng.between(6.6, 11.2);
      final hours = power <= 0 ? 0.0 : kwh / power;
      chargeByDay[chargeDays[i]] = _DemoCharge(kwh: kwh, hours: hours, power: power);
      chargeHoursTotal += hours;
      if (power > chargePowerMax) chargePowerMax = power;
      if (power > 20) {
        fastCount++;
      } else {
        slowCount++;
      }
    }

    final trendDays = <EnergyDay>[];
    for (final d in drafts) {
      final charge = chargeByDay[d.date.day];
      trendDays.add(
        EnergyDay(
          date: d.date,
          distanceKm: _round(d.distance, 1),
          energyKwh: _round(d.energy, 2),
          chargeKwh: _round(charge?.kwh ?? 0, 2),
          avgConsumptionKwhPer100Km:
              d.distance > 0 ? _round(d.consumption, 1) : null,
          avgSpeedKmh: d.distance > 0 ? _round(d.avgSpeed, 1) : null,
          chargeDurationHours: _round(charge?.hours ?? 0, 2),
          rapidAccelCount: d.accel,
          rapidDecelCount: d.decel,
          aiDrivingKm: _round(d.aiKm, 1),
          raw: <String, dynamic>{
            'demo': true,
            'pt': '$year${two(mon)}${two(d.date.day)}',
          },
        ),
      );
    }

    final avgConsumption =
        totalDistance > 0 ? totalEnergy / totalDistance * 100 : null;
    final avgSpeed = totalDriveMinutes > 0
        ? totalDistance / (totalDriveMinutes / 60)
        : null;
    final maxSpeed = maxAvgSpeed > 0 ? maxAvgSpeed * 1.28 : null;
    final activeDaysValue = activeDays == 0 ? null : activeDays;

    final summary = EnergySummary(
      month: month,
      distanceKm: _round(totalDistance, 1),
      energyKwh: _round(totalEnergy, 2),
      chargeKwh: _round(chargeTotal, 2),
      avgConsumptionKwhPer100Km: avgConsumption == null
          ? null
          : _round(avgConsumption, 1),
      avgSpeedKmh: avgSpeed == null ? null : _round(avgSpeed, 1),
      maxSpeedKmh: maxSpeed == null ? null : _round(maxSpeed, 1),
      rapidAccelCount: rapidAccel,
      rapidDecelCount: rapidDecel,
      rapidTurnCount: rapidTurn,
      activeDays: activeDaysValue,
      chargeDurationHours: _round(chargeHoursTotal, 2),
      chargeCount: chargeDays.length,
      aiDrivingKm: _round(totalAi, 1),
      drivingDurationMinutes: _round(totalDriveMinutes, 1),
      oilLiters: null,
      raw: <String, dynamic>{'demo': true},
    );

    final overspeed =
        (totalDistance / 100 * rng.between(0.15, 0.50)).round();
    final driving = DrivingBehavior(
      month: month,
      distanceKm: _round(totalDistance, 1),
      avgSpeedKmh: avgSpeed == null ? null : _round(avgSpeed, 1),
      maxSpeedKmh: maxSpeed == null ? null : _round(maxSpeed, 1),
      rapidAccelCount: rapidAccel,
      rapidDecelCount: rapidDecel,
      rapidTurnCount: rapidTurn,
      overspeedCount: overspeed,
      aiDrivingKm: _round(totalAi, 1),
      aiDrivingRatio: totalDistance > 0
          ? _round(totalAi / totalDistance, 4)
          : null,
      drivingDurationMinutes: _round(totalDriveMinutes, 1),
      energyKwh: _round(totalEnergy, 2),
      raw: <String, dynamic>{'demo': true},
    );

    final charging = ChargingBehavior(
      month: month,
      chargeCount: chargeDays.length,
      chargedKwh: _round(chargeTotal, 2),
      chargeDurationHours: _round(chargeHoursTotal, 2),
      fastCount: fastCount,
      slowCount: slowCount,
      chargeDays: chargeDays.length,
      avgPowerKw: chargeHoursTotal > 0
          ? _round(chargeTotal / chargeHoursTotal, 2)
          : null,
      maxPowerKw: chargePowerMax > 0 ? _round(chargePowerMax, 1) : null,
      raw: <String, dynamic>{'demo': true},
    );

    final breakdown = _breakdown(totalEnergy);
    final accumulate = _accumulate(
      second: second,
      monthDistance: totalDistance,
      monthAvgConsumption: avgConsumption,
      now: nowDate,
    );

    final totalKm = (second ? 8231.7 : 12486.4) + totalDistance;
    final totalEnergyAccum = totalKm * baseConsumption / 100;
    final chargeTotalAccum = totalEnergyAccum * 0.86;
    final maxChargePower = chargePowerMax;

    final dayInfoRaw = <Map<String, dynamic>>[
      for (final d in trendDays)
        <String, dynamic>{
          'pt': '$year${two(mon)}${two(d.date.day)}',
          'sumMileage': (d.distanceKm ?? 0).toStringAsFixed(1),
          'sumElc': (d.energyKwh ?? 0).toStringAsFixed(2),
          'ecPer100kmAvg': d.avgConsumptionKwhPer100Km?.toStringAsFixed(1),
          'chargeDay': (d.chargeKwh ?? 0).toStringAsFixed(2),
          'chargeDuring': (d.chargeDurationHours ?? 0).toStringAsFixed(2),
          'commSpeed': d.avgSpeedKmh?.toStringAsFixed(1),
          'rapAccelsCnt': d.rapidAccelCount,
          'rapDecelsCnt': d.rapidDecelCount,
          'aiMileage': (d.aiDrivingKm ?? 0).toStringAsFixed(1),
        },
    ];
    // 真实上游 dayInfo 无序：示例原始响应故意打乱顺序，验证归一化排序。
    final shuffledDayInfo = <Map<String, dynamic>>[];
    for (final item in dayInfoRaw.reversed) {
      shuffledDayInfo.add(item);
    }
    if (shuffledDayInfo.length > 2) {
      final first = shuffledDayInfo.removeAt(0);
      shuffledDayInfo.add(first);
    }

    final rawResponses = <String, Map<String, dynamic>>{
      'config': <String, dynamic>{
        'code': 200,
        'data': <String, dynamic>{
          'energyType': '0',
          'isAiSmartDriving': true,
          'dataSource': 1,
          'isHasData': 1,
          'demo': true,
        },
      },
      'accumulate': <String, dynamic>{
        'code': 200,
        'data': <String, dynamic>{
          'sumMileage': (accumulate.totalDistanceKm ?? totalKm).toStringAsFixed(1),
          'sumElc': (accumulate.totalEnergyKwh ?? totalEnergyAccum).toStringAsFixed(1),
          'sumCharge': (accumulate.totalChargeKwh ?? chargeTotalAccum).toStringAsFixed(1),
          'ecPer100kmAvg':
              (accumulate.avgConsumptionKwhPer100Km ?? baseConsumption)
                  .toStringAsFixed(1),
          'updateTime': nowDate.millisecondsSinceEpoch,
          'demo': true,
        },
      },
      'summary': <String, dynamic>{
        'code': 200,
        'data': <String, dynamic>{
          'energyType': '0',
          'isAiSmartDriving': true,
          'isHasData': 1,
          'ecPer100kmAvg': avgConsumption?.toStringAsFixed(1),
          'sumMileage': totalDistance.toStringAsFixed(1),
          'sumElc': totalEnergy.toStringAsFixed(2),
          'chargeMonth': chargeTotal.toStringAsFixed(2),
          'chargeCnt': chargeDays.length,
          'chargeDuring': chargeHoursTotal.toStringAsFixed(2),
          'commSpeed': avgSpeed?.toStringAsFixed(1),
          'maxSpeed': maxSpeed?.toStringAsFixed(1),
          'rapAccelsCnt': rapidAccel,
          'rapDecelsCnt': rapidDecel,
          'rapTurnsCnt': rapidTurn,
          'activeDays': activeDays,
          'aiMileage': totalAi.toStringAsFixed(1),
          'driveTime': totalDriveMinutes.toStringAsFixed(1),
          'demo': true,
        },
      },
      'trend': <String, dynamic>{
        'code': 200,
        'data': <String, dynamic>{
          'energyType': '0',
          'isHasData': 1,
          'dayInfo': shuffledDayInfo,
          'demo': true,
        },
      },
      'driving': <String, dynamic>{
        'code': 200,
        'data': <String, dynamic>{
          'isHasData': 1,
          'isAiSmartDriving': true,
          'sumMileage': totalDistance.toStringAsFixed(1),
          'sumElc': totalEnergy.toStringAsFixed(2),
          'commSpeed': avgSpeed?.toStringAsFixed(1),
          'maxSpeed': maxSpeed?.toStringAsFixed(1),
          'rapAccelsCnt': rapidAccel,
          'rapDecelsCnt': rapidDecel,
          'rapTurnsCnt': rapidTurn,
          'overSpeedCnt': overspeed,
          'aiMileage': totalAi.toStringAsFixed(1),
          'driveTime': totalDriveMinutes.toStringAsFixed(1),
          'demo': true,
        },
      },
      'charging': <String, dynamic>{
        'code': 200,
        'data': <String, dynamic>{
          'isHasData': 1,
          'chargeCnt': chargeDays.length,
          'chargeMonth': chargeTotal.toStringAsFixed(2),
          'chargeDuring': chargeHoursTotal.toStringAsFixed(2),
          'fastChargeCnt': fastCount,
          'slowChargeCnt': slowCount,
          'chargeDays': chargeDays.length,
          'maxChargePower':
              maxChargePower > 0 ? maxChargePower.toStringAsFixed(1) : null,
          'avgChargePower': charging.avgPowerKw?.toStringAsFixed(2),
          'demo': true,
        },
      },
    };

    return EnergyMonthBundle(
      vin: vin,
      month: month,
      config: const EnergyConfig(
        energyType: '0',
        energyTypeLabel: 'AP4EM · 纯电',
        isAiSmartDriving: true,
        dataSource: '1',
        hasData: true,
        raw: <String, dynamic>{'demo': true},
      ),
      accumulate: accumulate,
      summary: summary,
      trend: EnergyTrend(days: trendDays),
      breakdown: breakdown,
      driving: driving,
      charging: charging,
      rawResponses: rawResponses,
      fetchedAt: nowDate,
      partial: false,
      warnings: _demoWarnings,
    );
  }

  static EnergyMonthBundle _emptyBundle(String vin, String month, DateTime now) {
    return EnergyMonthBundle(
      vin: vin,
      month: month,
      config: const EnergyConfig(),
      accumulate: const EnergyAccumulate(),
      summary: null,
      trend: const EnergyTrend(),
      breakdown: const EnergyBreakdown(),
      driving: null,
      charging: null,
      rawResponses: const <String, Map<String, dynamic>>{},
      fetchedAt: now,
      partial: false,
      warnings: _demoWarnings,
    );
  }

  static EnergyBreakdown _breakdown(double totalEnergy) {
    if (totalEnergy <= 0) return const EnergyBreakdown();
    final drive = _round(totalEnergy * 0.82, 1);
    final ac = _round(totalEnergy * 0.12, 1);
    final other = _round(totalEnergy - drive - ac, 1);
    return EnergyBreakdown(
      segments: <EnergySegment>[
        EnergySegment(label: '驱动', value: drive, colorIndex: 0),
        EnergySegment(label: '空调', value: ac, colorIndex: 1),
        EnergySegment(label: '其他', value: other, colorIndex: 2),
      ],
      hasData: true,
      estimated: true,
    );
  }

  static EnergyAccumulate _accumulate({
    required bool second,
    required double monthDistance,
    required double? monthAvgConsumption,
    required DateTime now,
  }) {
    final baseKm = second ? 8231.7 : 12486.4;
    final totalKm = baseKm + monthDistance;
    final per100 = second ? 14.6 : 13.9;
    final totalEnergy = totalKm * per100 / 100;
    return EnergyAccumulate(
      totalDistanceKm: _round(totalKm, 1),
      totalEnergyKwh: _round(totalEnergy, 1),
      totalChargeKwh: _round(totalEnergy * 0.86, 1),
      avgConsumptionKwhPer100Km: _round(
        monthAvgConsumption ?? per100,
        1,
      ),
      updatedAt: now,
      hasData: true,
      raw: <String, dynamic>{'demo': true},
    );
  }

  static int _seedFor(String vin, String month) {
    var h = 2166136261;
    for (final c in '$vin|$month'.codeUnits) {
      h ^= c;
      h = (h * 16777619) & 0x7fffffff;
    }
    final mixed = (h ^ (h >> 13)) & 0x7fffffff;
    return mixed == 0 ? 1 : mixed;
  }

  static double _round(double value, int digits) {
    if (!value.isFinite) return 0;
    final factor = _pow10(digits);
    return (value * factor).roundToDouble() / factor;
  }

  static double _pow10(int digits) {
    var p = 1.0;
    for (var i = 0; i < digits; i++) {
      p *= 10;
    }
    return p;
  }
}

class _DemoRng {
  _DemoRng(int seed) : _state = seed <= 0 ? 1 : seed & 0x7fffffff;

  int _state;

  int _next() {
    _state = (_state * 1103515245 + 12345) & 0x7fffffff;
    return _state;
  }

  double nextDouble() => _next() / 0x7fffffff;

  bool chance(double probability) => nextDouble() < probability;

  double between(double min, double max) =>
      min + (max - min) * nextDouble();
}

class _DemoDayDraft {
  const _DemoDayDraft({
    required this.date,
    required this.distance,
    required this.consumption,
    required this.energy,
    required this.avgSpeed,
    required this.aiKm,
    required this.accel,
    required this.decel,
    required this.turn,
  });

  final DateTime date;
  final double distance;
  final double consumption;
  final double energy;
  final double avgSpeed;
  final double aiKm;
  final int accel;
  final int decel;
  final int turn;
}

class _DemoCharge {
  const _DemoCharge({
    required this.kwh,
    required this.hours,
    required this.power,
  });

  final double kwh;
  final double hours;
  final double power;
}
