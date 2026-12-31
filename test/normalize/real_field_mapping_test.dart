import 'package:flutter_test/flutter_test.dart';
import 'package:mg_go/services/normalize/normalize.dart';

// 合成夹具（非真实车辆数据）：字段名来自 2026-12-30 真车只读响应的结构核对，
// 数值全部是自造测试值。用于锁定「真实字段名 → 领域模型」的映射，防止回归。
void main() {
  group('MG07 Zone 车况真实字段名', () {
    test('电量/续航/里程/胎压/温度/门窗/在线/充电', () {
      final status = Normalize.vehicleStatus(<String, dynamic>{
        'code': 200,
        'data': <String, dynamic>{
          'bmsPackSOCDsp': 78.6,
          'vehElecRng': 420,
          'vehOdo': 1234,
          'flTirePrs': 250,
          'frTirePrs': 255,
          'rlTirePrs': 260,
          'rrTirePrs': 245,
          'acAmbtTem': 12.5,
          'acInCarTem': 18.0,
          'flDoorOpenSts': 0,
          'frDoorOpenSts': 1,
          'rlDoorOpenSts': 0,
          'rrDoorOpenSts': 0,
          'flWndOpenSts': 0,
          'frWndOpenSts': 0,
          'rlWndOpenSts': 0,
          'rrWndOpenSts': 0,
          'IsOnLine': 1,
          'bmsChrgSts': 0,
          'chrgngRmnngTime': 27,
          'sysPwrMd': 0,
          'UpdateTime': 1798632597752,
        },
      });
      expect(status.batteryPercent, closeTo(78.6, 0.01));
      expect(status.rangeKm, 420);
      expect(status.odometerKm, 1234);
      expect(status.frontLeftTireBar, closeTo(2.50, 0.001));
      expect(status.frontRightTireBar, closeTo(2.55, 0.001));
      expect(status.rearLeftTireBar, closeTo(2.60, 0.001));
      expect(status.rearRightTireBar, closeTo(2.45, 0.001));
      expect(status.exteriorTempC, 12.5);
      expect(status.interiorTempC, 18.0);
      expect(status.doorsClosed, isFalse);
      expect(status.windowsClosed, isTrue);
      expect(status.isOnline, isTrue);
      expect(status.isCharging, isFalse);
      // 非充电状态下不展示剩余充电时间（API 会保留上一次的值）。
      expect(status.chargingRemainingMinutes, isNull);
      expect(status.chargeStateRaw, '0');
      expect(status.powerModeRaw, '0');
      expect(status.updatedAt, isNotNull);
    });

    test('bmsChrgSts=12 不是充电中（官方枚举），不展示旧剩余分钟', () {
      final status = Normalize.vehicleStatus(<String, dynamic>{
        'data': <String, dynamic>{
          'bmsChrgSts': 12,
          'chrgngRmnngTime': 45,
        },
      });
      expect(status.isCharging, isFalse);
      expect(status.chargingRemainingMinutes, isNull);
      expect(status.chargeStateRaw, '12');
    });

    test('bmsChrgSts=1/3/10 视为充电中，13/20 放电不算充电', () {
      for (final code in <int>[1, 3, 10]) {
        final s = Normalize.vehicleStatus(<String, dynamic>{
          'data': <String, dynamic>{'bmsChrgSts': code, 'chrgngRmnngTime': 45},
        });
        expect(s.isCharging, isTrue, reason: 'bmsChrgSts=$code');
        expect(s.chargingRemainingMinutes, 45);
      }
      for (final code in <int>[0, 2, 7, 9, 12, 13, 20]) {
        final s = Normalize.vehicleStatus(<String, dynamic>{
          'data': <String, dynamic>{'bmsChrgSts': code},
        });
        expect(s.isCharging, isFalse, reason: 'bmsChrgSts=$code');
      }
    });

    test('真实字段字典：车锁/尾门/空调/挡位/充电配置/预约/位置/在线', () {
      final status = Normalize.vehicleStatus(<String, dynamic>{
        'data': <String, dynamic>{
          'vehLckSts': 3,
          'pwrLftgtSts': 0,
          'ldspcOpenSts': 0,
          'rmtACSts': 0,
          'acAPPDrvrTemDspCmd': 21.5,
          'trShftLvrPos': 1,
          'sysPwrMd': 0,
          'bmsChrgSts': 0,
          'chrgTrgtSOCVal': 100,
          'altngChrgCrntReq': 32,
          'reserChrgSts': 3,
          'reserStHour': 15,
          'reserStMinute': 0,
          'reserSpHour': 23,
          'reserSpMinute': 0,
          'rdStatus': 0,
          'drStatus': 0,
          'coOdntSysFmt1': 1,
          'latitude1': 28.295,
          'longitude1': 112.925,
          'latitude1_updateTime': 1798632000000,
          'privateSwSts': 1,
          'posAuthSts': 2,
          'IsOnLine': 0,
          'paintColor': '粉',
          'paintColorCode': '5KRW',
          'saleModelName': 'MG 07',
          'shareBluetooth': false,
          'shareNfc': false,
        },
      });
      expect(status.isLocked, isTrue, reason: 'vehLckSts=3 已锁');
      expect(status.trunkClosed, isTrue, reason: 'pwrLftgtSts=0 已关');
      expect(status.acOn, isFalse, reason: 'rmtACSts=0 关闭');
      expect(status.acTargetTempC, 21.5);
      expect(status.isDriving, isFalse, reason: 'P 挡 + sysPwrMd=0 已驻车');
      expect(status.gearRaw, '1');
      expect(status.chargeLimitPercent, 100);
      expect(status.chargeCurrentA, 32);
      expect(status.scheduledChargeEnabled, isTrue);
      expect(status.scheduledChargeStart, '23:00');
      expect(status.scheduledChargeEnd, '07:00');
      expect(status.scheduledChargeLabel, '23:00–次日 07:00');
      expect(status.reservationChargeStatusRaw, 3);
      expect(status.positionAvailable, isTrue);
      expect(status.positionSource, 'DR');
      expect(status.latitude, closeTo(28.295, 1e-6));
      expect(status.longitude, closeTo(112.925, 1e-6));
      expect(status.positionUpdatedAt, isNotNull);
      expect(status.isOnline, isFalse);
      expect(status.paintedColorLabel, '米莉亚粉');
      expect(status.paintColorCode, '5KRW');
      expect(status.saleModelName, 'MG 07');
      expect(status.shareBluetooth, isFalse);
      expect(status.shareNfc, isFalse);
    });

    test('车锁 0/1 为解锁；尾门开启/关闭执行中不算关闭；行驶中判定', () {
      final unlocked = Normalize.vehicleStatus(<String, dynamic>{
        'data': <String, dynamic>{
          'vehLckSts': 1,
          'pwrLftgtSts': 2,
          'sysPwrMd': 2,
          'trShftLvrPos': 4,
        },
      });
      expect(unlocked.isLocked, isFalse);
      expect(unlocked.trunkClosed, isFalse);
      expect(unlocked.isDriving, isTrue);
    });

    test('位置：DR 状态优先；GNSS WGS84 转 GCJ-02；未授权则不展示', () {
      final gnss = Normalize.vehicleStatus(<String, dynamic>{
        'data': <String, dynamic>{
          'privateSwSts': 1,
          'posAuthSts': 2,
          'drStatus': 1,
          'gnssSts': 4,
          'coOdntSysFmt': 0,
          'latitude': 28.299,
          'longitude': 112.925,
          'latitude_updateTime': 1798632000000,
        },
      });
      expect(gnss.positionSource, 'GNSS');
      expect(gnss.latitude, isNotNull);
      expect(gnss.longitude, isNotNull);
      // WGS84 → GCJ-02 后会有几百米级偏移，不再是原值。
      expect(gnss.latitude, isNot(closeTo(28.299, 1e-6)));
      final denied = Normalize.vehicleStatus(<String, dynamic>{
        'data': <String, dynamic>{
          'privateSwSts': 0,
          'posAuthSts': 2,
          'drStatus': 0,
          'latitude1': 28.295,
          'longitude1': 112.925,
        },
      });
      expect(denied.positionAvailable, isFalse);
      expect(denied.latitude, isNull);
      expect(denied.longitude, isNull);
    });
  });

  group('真实能耗字段布局', () {
    final trendEnvelope = <String, dynamic>{
      'code': 200,
      'data': <String, dynamic>{
        'sumElc': '50.0',
        'sumElcDriving': '42.5',
        'elcPark': '7.5',
        'chargeMonth': '30.0',
        'dayInfo': <Map<String, dynamic>>[
          <String, dynamic>{'pt': '20261202', 'ecPer100kmAvg': '14.2'},
          <String, dynamic>{'pt': '20261201', 'ecPer100kmAvg': '13.8'},
        ],
      },
    };

    test('trend dayInfo 只有逐日电耗：排序 + 能耗总量/充电量可被 summary 复用', () {
      final trend = Normalize.energyTrend(trendEnvelope, month: '2026-12');
      expect(trend.days, hasLength(2));
      expect(trend.days.first.date, DateTime(2026, 12, 1));
      expect(trend.days.first.avgConsumptionKwhPer100Km, closeTo(13.8, 0.01));
      expect(trend.days.first.energyKwh, isNull); // 不虚构逐日电量

      final totals = Normalize.energySummary(trendEnvelope, month: '2026-12');
      expect(totals, isNotNull);
      expect(totals!.energyKwh, 50.0);
      expect(totals.chargeKwh, 30.0);
      expect(totals.distanceKm, isNull);
    });

    test('trend 分项：行驶/驻车（不再只显示 otherElc=总量）', () {
      final breakdown =
          Normalize.energyBreakdown(trendEnvelope, month: '2026-12');
      expect(breakdown.hasData, isTrue);
      expect(breakdown.segments.map((s) => s.label).toList(), ['行驶', '驻车']);
      expect(breakdown.segments[0].value, 42.5);
      expect(breakdown.segments[1].value, 7.5);
    });

    test('charging：fast+slow 推导次数、dayInfo 推导天数与时长', () {
      final charging = Normalize.chargingBehavior(<String, dynamic>{
        'code': 200,
        'data': <String, dynamic>{
          'chargeMonth': '30.0',
          'fastChargeCnt': 1,
          'slowChargeCnt': 2,
          'dayInfo': <Map<String, dynamic>>[
            <String, dynamic>{
              'pt': '20261201',
              'chargeDay': '10.0',
              'chargeDuring': '2.0',
            },
            <String, dynamic>{
              'pt': '20261205',
              'chargeDay': '20.0',
              'chargeDuring': '4.5',
            },
          ],
        },
      }, month: '2026-12');
      expect(charging, isNotNull);
      expect(charging!.chargeCount, 3);
      expect(charging.chargeDays, 2);
      expect(charging.chargeDurationHours, 6.5);
      expect(charging.fastCount, 1);
      expect(charging.slowCount, 2);
      expect(charging.chargedKwh, 30.0);
    });

    test('driving：sharpTurnsCnt 与 dayInfo.speedMax', () {
      final driving = Normalize.drivingBehavior(<String, dynamic>{
        'code': 200,
        'data': <String, dynamic>{
          'commSpeed': '4.9',
          'rapAccelsCnt': 2,
          'rapDecelsCnt': 1,
          'sharpTurnsCnt': 3,
          'dayInfo': <Map<String, dynamic>>[
            <String, dynamic>{'pt': '20261201', 'speedMax': '88.8'},
            <String, dynamic>{'pt': '20261202', 'speedMax': '101.2'},
          ],
        },
      }, month: '2026-12');
      expect(driving, isNotNull);
      expect(driving!.rapidTurnCount, 3);
      expect(driving.maxSpeedKmh, 101.2);
      expect(driving.rapidAccelCount, 2);
      expect(driving.rapidDecelCount, 1);
    });
  });
}
