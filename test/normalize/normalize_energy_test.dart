// 能耗 / 驾驶 / 充电归一化测试。
//
// 覆盖：envelope 解包、字符串数值（逗号/空格/单位/全角）、dayInfo 乱序排序与去重、
// 日期窗口、空数据不造数、config energyType、混动 dmh/oil 分支、分项分布不凭空拆分。

import 'package:flutter_test/flutter_test.dart';
import 'package:mg_go/services/normalize/normalize.dart';

Map<String, dynamic> envelope(Map<String, dynamic> data) => <String, dynamic>{
      'code': 200,
      'msg': 'success',
      'data': data,
    };

void main() {
  group('字符串数值与单位容错', () {
    test('summary 解析千分位、空格、单位后缀，原始字符串不作为数字', () {
      final summary = Normalize.energySummary(
        envelope(<String, dynamic>{
          'sumMileage': ' 1,458.6 km ',
          'sumElc': '210.4kWh',
          'chargeMonth': '188.2 kWh',
          'ecPer100kmAvg': '14.42 kWh/100km',
          'commSpeed': '28.6 km/h',
          'maxSpeed': '112 km/h',
          'rapAccelsCnt': '12',
          'rapDecelsCnt': '6',
          'rapTurnsCnt': '18',
          'activeDays': '26',
          'chargeDuring': '24.5 h',
          'chargeCnt': '4',
          'aiMileage': '1,234.5 km',
          'driveTime': '1,850.5 min',
          'unknownFutureField': <String, dynamic>{'x': 1},
        }),
        month: '2026-12',
      );

      expect(summary, isNotNull);
      expect(summary!.month, '2026-12');
      expect(summary.distanceKm, closeTo(1458.6, 1e-9));
      expect(summary.energyKwh, closeTo(210.4, 1e-9));
      expect(summary.chargeKwh, closeTo(188.2, 1e-9));
      expect(summary.avgConsumptionKwhPer100Km, closeTo(14.42, 1e-9));
      expect(summary.avgSpeedKmh, closeTo(28.6, 1e-9));
      expect(summary.maxSpeedKmh, closeTo(112.0, 1e-9));
      expect(summary.rapidAccelCount, 12);
      expect(summary.rapidDecelCount, 6);
      expect(summary.rapidTurnCount, 18);
      expect(summary.activeDays, 26);
      expect(summary.chargeDurationHours, closeTo(24.5, 1e-9));
      expect(summary.chargeCount, 4);
      expect(summary.aiDrivingKm, closeTo(1234.5, 1e-9));
      expect(summary.drivingDurationMinutes, closeTo(1850.5, 1e-9));
      expect(summary.oilLiters, isNull);
      // 未知字段保留在 raw 中。
      expect(summary.raw['unknownFutureField'], <String, dynamic>{'x': 1});
      expect(summary.raw['sumMileage'], ' 1,458.6 km ');
    });

    test('全角数字/逗号、Unicode 负号与非法占位符', () {
      final summary = Normalize.energySummary(
        envelope(<String, dynamic>{
          'sumMileage': '１，２３４．５ km',
          'sumElc': '１８０',
          'chargeMonth': '--',
          'ecPer100kmAvg': 'N/A',
          'commSpeed': '暂无',
        }),
        month: '2026-12',
      );
      expect(summary, isNotNull);
      expect(summary!.distanceKm, closeTo(1234.5, 1e-9));
      expect(summary.energyKwh, closeTo(180, 1e-9));
      expect(summary.chargeKwh, isNull, reason: '"--" 不能被当作 0 或数字');
      expect(summary.avgConsumptionKwhPer100Km, isNull);
      expect(summary.avgSpeedKmh, isNull);
    });

    test('真实 0 是有效值，缺失字段保持 null', () {
      final summary = Normalize.energySummary(
        envelope(<String, dynamic>{'sumElc': '0', 'sumMileage': '0.0'}),
        month: '2026-12',
      );
      expect(summary, isNotNull);
      expect(summary!.energyKwh, 0.0);
      expect(summary.distanceKm, 0.0);
      expect(summary.chargeKwh, isNull);
      expect(summary.avgConsumptionKwhPer100Km, isNull);
      expect(summary.chargeCount, isNull);
    });

    test('仅未知字段的 summary 返回 null（不硬造空对象）', () {
      final summary = Normalize.energySummary(
        envelope(<String, dynamic>{'foo': 'bar', 'isHasData': 1}),
        month: '2026-12',
      );
      expect(summary, isNull);
    });

    test('负数/超范围的计数字段被拒绝，不变成合法数据', () {
      final summary = Normalize.energySummary(
        envelope(<String, dynamic>{
          'sumElc': '-12',
          'rapAccelsCnt': '-3',
          'chargeCnt': '1.5',
        }),
        month: '2026-12',
      );
      // sumElc 为负 -> null；rapAccelsCnt 为负 -> null；chargeCnt=1.5 -> 2（四舍五入）
      expect(summary, isNotNull);
      expect(summary!.energyKwh, isNull);
      expect(summary.rapidAccelCount, isNull);
      expect(summary.chargeCount, 2);
    });
  });

  group('envelope 解包与空数据', () {
    test('data 直接对象', () {
      final s = Normalize.energySummary(
        envelope(<String, dynamic>{'sumElc': '10'}),
        month: '2026-12',
      );
      expect(s, isNotNull);
      expect(s!.energyKwh, 10);
    });

    test('data.result 内层对象，raw 保留内层未知字段', () {
      final s = Normalize.energySummary(
        <String, dynamic>{
          'resultCode': '0',
          'resultMsg': 'ok',
          'data': <String, dynamic>{
            'result': <String, dynamic>{
              'sumElc': '20',
              'foo': 'keep-me',
            },
          },
        },
        month: '2026-12',
      );
      expect(s, isNotNull);
      expect(s!.energyKwh, 20);
      expect(s.raw['foo'], 'keep-me');
      expect(s.raw.containsKey('result'), isFalse);
    });

    test('data 为 JSON 字符串也能解包', () {
      final c = Normalize.energyConfig(<String, dynamic>{
        'code': 200,
        'data': '{"energyType":"0","isHasData":1}',
      });
      expect(c.hasData, isTrue);
      expect(c.energyType, '0');
    });

    test('data == null / data.isHasData == 0 / 空对象均为空数据', () {
      expect(
        Normalize.energySummary(<String, dynamic>{'code': 200, 'data': null},
                month: '2026-12')
            ?.energyKwh,
        isNull,
      );
      expect(
        Normalize.energySummary(
          envelope(<String, dynamic>{'isHasData': 0, 'sumElc': '99'}),
          month: '2026-12',
        ),
        isNull,
      );
      expect(
        Normalize.energySummary(envelope(<String, dynamic>{}),
            month: '2026-12'),
        isNull,
      );
      // isHasData 为字符串 "0" 或 false 也判空。
      expect(
        Normalize.energySummary(
          envelope(<String, dynamic>{'isHasData': '0', 'sumElc': '99'}),
          month: '2026-12',
        ),
        isNull,
      );
      expect(
        Normalize.energySummary(
          envelope(<String, dynamic>{'isHasData': false, 'sumElc': '99'}),
          month: '2026-12',
        ),
        isNull,
      );
    });

    test('空数据时各方法的返回值', () {
      final empty = <String, dynamic>{'code': 200, 'data': null};
      final cfg = Normalize.energyConfig(empty);
      expect(cfg.hasData, isFalse);
      expect(cfg.energyType, isNull);
      expect(cfg.raw, isEmpty);

      final acc = Normalize.energyAccumulate(empty);
      expect(acc.hasData, isFalse);
      expect(acc.totalDistanceKm, isNull);
      expect(acc.updatedAt, isNull);

      expect(Normalize.energySummary(empty, month: '2026-12'), isNull);
      expect(Normalize.energyTrend(empty, month: '2026-12').days, isEmpty);
      expect(Normalize.energyTrend(empty, month: '2026-12').isEmpty, isTrue);

      final bd = Normalize.energyBreakdown(empty, month: '2026-12');
      expect(bd.hasData, isFalse);
      expect(bd.segments, isEmpty);
      expect(bd.estimated, isFalse);

      expect(Normalize.drivingBehavior(empty, month: '2026-12'), isNull);
      expect(Normalize.chargingBehavior(empty, month: '2026-12'), isNull);
    });

    test('isHasData == 0 的 config/accumulate 保留 raw 但无业务字段', () {
      final e = envelope(<String, dynamic>{
        'isHasData': 0,
        'energyType': '0',
        'totalMileage': '123',
      });
      final cfg = Normalize.energyConfig(e);
      expect(cfg.hasData, isFalse);
      expect(cfg.energyType, isNull);
      expect(cfg.raw['energyType'], '0');
      final acc = Normalize.energyAccumulate(e);
      expect(acc.hasData, isFalse);
      expect(acc.totalDistanceKm, isNull);
      expect(acc.raw['totalMileage'], '123');
    });

    test('成功码与信封字段不参与数据解析；无 data 的纯信封视为空', () {
      final none = Normalize.energySummary(
        <String, dynamic>{'code': 200, 'msg': 'success'},
        month: '2026-12',
      );
      expect(none, isNull);
    });

    test('直接传入 data 载荷（不再包 data）也兼容', () {
      final s = Normalize.energySummary(
        <String, dynamic>{'sumElc': '42'},
        month: '2026-12',
      );
      expect(s?.energyKwh, 42);
      final c = Normalize.energyConfig(<String, dynamic>{'energyType': '0'});
      expect(c.energyType, '0');
      expect(c.hasData, isTrue);
    });
  });

  group('config 归一化', () {
    test('energyType="0" -> AP4EM · 纯电；isAiSmartDriving/dataSource/hasData', () {
      final c = Normalize.energyConfig(
        envelope(<String, dynamic>{
          'energyType': '0',
          'isAiSmartDriving': true,
          'dataSource': 1,
          'isHasData': 1,
          'vendorExtra': 'x',
        }),
      );
      expect(c.energyType, '0');
      expect(c.energyTypeLabel, 'AP4EM · 纯电');
      expect(c.isAiSmartDriving, isTrue);
      expect(c.dataSource, '1');
      expect(c.hasData, isTrue);
      expect(c.raw['vendorExtra'], 'x');
    });

    test('数字 0、字符串 "0.0" 归一为 "0"；未知类型标签为 null', () {
      expect(
        Normalize.energyConfig(envelope(<String, dynamic>{'energyType': 0}))
            .energyType,
        '0',
      );
      expect(
        Normalize.energyConfig(envelope(<String, dynamic>{'energyType': '0.0'}))
            .energyType,
        '0',
      );
      final unknown =
          Normalize.energyConfig(envelope(<String, dynamic>{'energyType': '9'}));
      expect(unknown.energyType, '9');
      expect(unknown.energyTypeLabel, isNull);
      expect(unknown.hasData, isTrue);
    });

    test('布尔字段字符串形态：true/1/yes 与 false/0/no', () {
      expect(
        Normalize.energyConfig(
          envelope(<String, dynamic>{'isAiSmartDriving': 'true'}),
        ).isAiSmartDriving,
        isTrue,
      );
      expect(
        Normalize.energyConfig(
          envelope(<String, dynamic>{'isAiSmartDriving': '1'}),
        ).isAiSmartDriving,
        isTrue,
      );
      expect(
        Normalize.energyConfig(
          envelope(<String, dynamic>{'isAiSmartDriving': '0'}),
        ).isAiSmartDriving,
        isFalse,
      );
      // 缺失时默认 false（模型约束），其余字段仍为 null。
      final missing =
          Normalize.energyConfig(envelope(<String, dynamic>{'energyType': '0'}));
      expect(missing.isAiSmartDriving, isFalse);
      expect(missing.dataSource, isNull);
    });
  });

  group('accumulate 归一化', () {
    test('累计距离/电量/充电/平均电耗/更新时间候选键与字符串数值', () {
      final acc = Normalize.energyAccumulate(
        envelope(<String, dynamic>{
          'totalMileage': '13,728.2 km',
          'totalElc': '1,935.7 kWh',
          'totalCharge': '1,664.7',
          'ecPer100kmAvg': '14.1 kWh/100km',
          'updateTime': '2026-12-30 18:30:00',
          'isHasData': 1,
          'extra': 7,
        }),
      );
      expect(acc.hasData, isTrue);
      expect(acc.totalDistanceKm, closeTo(13728.2, 1e-9));
      expect(acc.totalEnergyKwh, closeTo(1935.7, 1e-9));
      expect(acc.totalChargeKwh, closeTo(1664.7, 1e-9));
      expect(acc.avgConsumptionKwhPer100Km, closeTo(14.1, 1e-9));
      expect(acc.updatedAt, DateTime(2026, 12, 30, 18, 30));
      expect(acc.raw['extra'], 7);
    });

    test('标准候选键 totalDistanceKm/totalEnergyKwh/totalChargeKwh', () {
      final acc = Normalize.energyAccumulate(
        envelope(<String, dynamic>{
          'totalDistanceKm': 9000,
          'totalEnergyKwh': 1260,
          'totalChargeKwh': 1000,
          'avgConsumptionKwhPer100Km': 14,
          'updatedAt': '2026-12-30T18:30:00',
        }),
      );
      expect(acc.totalDistanceKm, 9000);
      expect(acc.totalEnergyKwh, 1260);
      expect(acc.totalChargeKwh, 1000);
      expect(acc.avgConsumptionKwhPer100Km, 14);
      expect(acc.updatedAt, DateTime(2026, 12, 30, 18, 30));
    });

    test('updatedAt 支持秒/毫秒时间戳与紧凑时间', () {
      final expected = DateTime(2026, 12, 30, 18, 30);
      for (final raw in <Object>[
        expected.millisecondsSinceEpoch,
        expected.millisecondsSinceEpoch ~/ 1000,
        '20261230183000',
        '2026-12-30 18:30:00',
        '2026/12/30 18:30',
      ]) {
        final acc = Normalize.energyAccumulate(
          envelope(<String, dynamic>{'totalMileage': 1, 'updateTime': raw}),
        );
        expect(acc.updatedAt, expected, reason: 'updateTime=$raw');
      }
    });

    test('缺失/非法更新时间返回 null', () {
      final acc = Normalize.energyAccumulate(
        envelope(<String, dynamic>{'totalMileage': '1', 'updateTime': '--'}),
      );
      expect(acc.totalDistanceKm, 1);
      expect(acc.updatedAt, isNull);
    });
  });

  group('trend（dayInfo）排序、去重与日期窗口', () {
    Map<String, dynamic> day(String pt, {String? mileage, String? elc}) =>
        <String, dynamic>{
          'pt': pt,
          'sumMileage': mileage ?? '40.0',
          'sumElc': elc ?? '5.6',
        };

    test('无序 dayInfo 归一化为升序，并从字符串解析各指标', () {
      final summaryEnvelope = envelope(<String, dynamic>{
        'sumMileage': '120',
        'dayInfo': <Map<String, dynamic>>[
          <String, dynamic>{
            'pt': '20261203',
            'sumMileage': '50.5',
            'sumElc': '7.2',
            'ecPer100kmAvg': '14.3',
            'commSpeed': '31.2',
            'chargeDay': '12.5',
            'chargeDuring': '2.5',
            'rapAccelsCnt': '2',
            'rapDecelsCnt': '1',
            'aiMileage': '10.4',
          },
          day('20261201'),
          day('20261202'),
        ],
      });

      final trend = Normalize.energyTrend(summaryEnvelope, month: '2026-12');
      expect(trend.days.map((d) => d.date), <DateTime>[
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 2),
        DateTime(2026, 12, 3),
      ]);
      final last = trend.days.last;
      expect(last.distanceKm, closeTo(50.5, 1e-9));
      expect(last.energyKwh, closeTo(7.2, 1e-9));
      expect(last.avgConsumptionKwhPer100Km, closeTo(14.3, 1e-9));
      expect(last.avgSpeedKmh, closeTo(31.2, 1e-9));
      expect(last.chargeKwh, closeTo(12.5, 1e-9));
      expect(last.chargeDurationHours, closeTo(2.5, 1e-9));
      expect(last.rapidAccelCount, 2);
      expect(last.rapidDecelCount, 1);
      expect(last.aiDrivingKm, closeTo(10.4, 1e-9));
      expect(last.raw['pt'], '20261203');
    });

    test('trend 从 summary envelope 的 dayInfo 与 trend envelope 的 data.dayInfo 取到相同数据', () {
      final rawDays = <Map<String, dynamic>>[
        day('20261202'),
        day('20261201'),
        day('20261203'),
      ];
      final summaryEnv = envelope(<String, dynamic>{
        'sumElc': '20',
        'dayInfo': rawDays,
      });
      final trendEnv = envelope(<String, dynamic>{
        'isHasData': 1,
        'dayInfo': rawDays,
      });
      final fromSummary =
          Normalize.energyTrend(summaryEnv, month: '2026-12');
      final fromTrend = Normalize.energyTrend(trendEnv, month: '2026-12');
      expect(fromSummary.days.length, 3);
      expect(
        fromSummary.days.map((d) => d.date).toList(),
        fromTrend.days.map((d) => d.date).toList(),
      );
      expect(
        fromSummary.days.map((d) => d.energyKwh).toList(),
        fromTrend.days.map((d) => d.energyKwh).toList(),
      );
    });

    test('pt 兼容 YYYY-MM-DD、10/13 位时间戳、带时区时间字符串；data 直接是 List 也可', () {
      final trend = Normalize.energyTrend(
        <String, dynamic>{
          'data': <Map<String, dynamic>>[
            <String, dynamic>{'pt': '2026-12-02', 'sumElc': '1'},
            <String, dynamic>{
              'pt': DateTime(2026, 12, 3).millisecondsSinceEpoch,
              'sumElc': '2',
            },
            <String, dynamic>{
              'pt': DateTime(2026, 12, 4).millisecondsSinceEpoch ~/ 1000,
              'sumElc': '3',
            },
            <String, dynamic>{'pt': '2026-12-05T23:30:00+08:00', 'sumElc': '4'},
          ],
        },
        month: '2026-12',
      );
      expect(trend.days.map((d) => d.date.day), <int>[2, 3, 4, 5]);
      expect(trend.days.map((d) => d.energyKwh), <double>[1, 2, 3, 4]);
    });

    test('dayInfo 以日期为 key 的 Map 也兼容', () {
      final trend = Normalize.energyTrend(
        envelope(<String, dynamic>{
          'dayInfo': <String, dynamic>{
            '20261202': <String, dynamic>{'sumElc': '2'},
            '20261201': <String, dynamic>{'sumElc': '1'},
          },
        }),
        month: '2026-12',
      );
      expect(trend.days.map((d) => d.energyKwh), <double>[1, 2]);
    });

    test('同一天重复 pt 去重：保留字段更完整的一条；完整度相同保留后出现的一条', () {
      final trend = Normalize.energyTrend(
        envelope(<String, dynamic>{
          'dayInfo': <Map<String, dynamic>>[
            <String, dynamic>{'pt': '20261202', 'sumElc': '5'},
            <String, dynamic>{
              'pt': '20261202',
              'sumElc': '7.5',
              'sumMileage': '50',
              'commSpeed': '30',
            },
            // 完整度相同：后者覆盖前者。
            <String, dynamic>{'pt': '20261203', 'sumElc': '3'},
            <String, dynamic>{'pt': '20261203', 'sumElc': '4'},
          ],
        }),
        month: '2026-12',
      );
      expect(trend.days.length, 2);
      final d2 = trend.days.firstWhere((d) => d.date.day == 2);
      expect(d2.energyKwh, 7.5);
      expect(d2.distanceKm, 50);
      expect(d2.avgSpeedKmh, 30);
      final d3 = trend.days.firstWhere((d) => d.date.day == 3);
      expect(d3.energyKwh, 4);
    });

    test('日期窗口：只保留请求月份内的日期', () {
      final trend = Normalize.energyTrend(
        envelope(<String, dynamic>{
          'dayInfo': <Map<String, dynamic>>[
            day('20261130'),
            day('20261215'),
            day('20270101'),
            <String, dynamic>{'pt': '2026-12-20', 'sumElc': '2'},
            <String, dynamic>{'pt': '2026-12-21', 'sumElc': '3'},
          ],
        }),
        month: '2026-12',
      );
      expect(trend.days.map((d) => d.date.day), <int>[15, 20, 21]);

      final november = Normalize.energyTrend(
        envelope(<String, dynamic>{
          'dayInfo': <Map<String, dynamic>>[day('20261201'), day('20261101')],
        }),
        month: '2026-11',
      );
      expect(november.days.map((d) => d.date.day), <int>[1]);
    });

    test('只有日期、没有指标的条目被丢弃；不可解析日期被丢弃', () {
      final trend = Normalize.energyTrend(
        envelope(<String, dynamic>{
          'dayInfo': <Map<String, dynamic>>[
            <String, dynamic>{'pt': '20261201'},
            <String, dynamic>{'pt': 'not-a-date', 'sumElc': '5'},
            <String, dynamic>{'pt': '20261202', 'sumElc': '--'},
            <String, dynamic>{'pt': '20261203', 'sumElc': '6'},
          ],
        }),
        month: '2026-12',
      );
      expect(trend.days.map((d) => d.date.day), <int>[3]);
    });

    test('空 dayInfo / isHasData==0 / 缺失 dayInfo 返回空 trend', () {
      expect(
        Normalize.energyTrend(
          envelope(<String, dynamic>{'dayInfo': <Map<String, dynamic>>[]}),
          month: '2026-12',
        ).isEmpty,
        isTrue,
      );
      expect(
        Normalize.energyTrend(
          envelope(<String, dynamic>{
            'isHasData': 0,
            'dayInfo': <Map<String, dynamic>>[day('20261201')],
          }),
          month: '2026-12',
        ).isEmpty,
        isTrue,
      );
      expect(
        Normalize.energyTrend(
          envelope(<String, dynamic>{'sumElc': '10'}),
          month: '2026-12',
        ).isEmpty,
        isTrue,
      );
    });

    test('dayInfo 中出现的 day 数值：chargeDuring 小时、chargeDay kWh、缺失为 null', () {
      final trend = Normalize.energyTrend(
        envelope(<String, dynamic>{
          'dayInfo': <Map<String, dynamic>>[
            <String, dynamic>{
              'pt': '20261201',
              'sumMileage': '30',
              'sumElc': '4.2',
              'chargeDay': '0',
              'chargeDuring': '0',
              'rapAccelsCnt': '0',
              'rapDecelsCnt': '0',
            },
            <String, dynamic>{
              'pt': '20261202',
              'sumMileage': '0',
              'sumElc': '0',
              'chargeDay': '20.5',
              'chargeDuring': '3.25',
            },
          ],
        }),
        month: '2026-12',
      );
      expect(trend.days.length, 2);
      final d1 = trend.days[0];
      expect(d1.chargeKwh, 0.0);
      expect(d1.chargeDurationHours, 0.0);
      expect(d1.rapidAccelCount, 0);
      expect(d1.aiDrivingKm, isNull);
      final d2 = trend.days[1];
      expect(d2.chargeKwh, 20.5);
      expect(d2.chargeDurationHours, 3.25);
      expect(d2.avgConsumptionKwhPer100Km, isNull);
      expect(d2.avgSpeedKmh, isNull);
    });

    test('逐日充电时长显式分钟/秒字段可换算为小时', () {
      final trend = Normalize.energyTrend(
        envelope(<String, dynamic>{
          'dayInfo': <Map<String, dynamic>>[
            <String, dynamic>{
              'pt': '20261201',
              'sumElc': '1',
              'chargeDurationMinutes': '90',
            },
            <String, dynamic>{
              'pt': '20261202',
              'sumElc': '1',
              'chargeDurationSeconds': '5400',
            },
          ],
        }),
        month: '2026-12',
      );
      expect(trend.days[0].chargeDurationHours, 1.5);
      expect(trend.days[1].chargeDurationHours, 1.5);
    });
  });

  group('分项分布（breakdown）', () {
    test('没有分项字段时不拆分：hasData=false、segments 为空', () {
      final bd = Normalize.energyBreakdown(
        envelope(<String, dynamic>{
          'sumMileage': '1458.6',
          'sumElc': '210.4',
          'dayInfo': <Map<String, dynamic>>[
            <String, dynamic>{'pt': '20261201', 'sumElc': '7.2'},
          ],
        }),
        month: '2026-12',
      );
      expect(bd.hasData, isFalse);
      expect(bd.segments, isEmpty);
      expect(bd.totalKwh, 0);
      expect(bd.estimated, isFalse);
    });

    test('空数据 / isHasData==0 时为空', () {
      expect(
        Normalize.energyBreakdown(
          envelope(<String, dynamic>{'isHasData': 0, 'drivingElc': '90'}),
          month: '2026-12',
        ).hasData,
        isFalse,
      );
      expect(
        Normalize.energyBreakdown(
          <String, dynamic>{'code': 200, 'data': null},
          month: '2026-12',
        ).hasData,
        isFalse,
      );
    });

    test('平铺 driving/ac/other 绝对值字段 -> 驱动/空调/其他三段', () {
      final bd = Normalize.energyBreakdown(
        envelope(<String, dynamic>{
          'sumElc': '103.6',
          'drivingElc': '92.3',
          'acElc': '8.1',
          'otherElc': '3.2',
        }),
        month: '2026-12',
      );
      expect(bd.hasData, isTrue);
      expect(bd.estimated, isFalse);
      expect(bd.segments.map((s) => s.label), <String>['驱动', '空调', '其他']);
      expect(bd.segments.map((s) => s.colorIndex), <int>[0, 1, 2]);
      expect(bd.segments.map((s) => s.value), <double>[92.3, 8.1, 3.2]);
      expect(bd.totalKwh, closeTo(103.6, 1e-9));
    });

    test('只有部分分项时只输出存在的分项', () {
      final bd = Normalize.energyBreakdown(
        envelope(<String, dynamic>{'drivingEnergy': '90', 'acEnergy': '10'}),
        month: '2026-12',
      );
      expect(bd.hasData, isTrue);
      expect(bd.segments.map((s) => s.label), <String>['驱动', '空调']);
      expect(bd.segments.map((s) => s.colorIndex), <int>[0, 1]);
    });

    test('列表形式 energyBreakdown：[{name, value}]', () {
      final bd = Normalize.energyBreakdown(
        envelope(<String, dynamic>{
          'energyBreakdown': <Map<String, dynamic>>[
            <String, dynamic>{'name': 'driving', 'value': '90.5'},
            <String, dynamic>{'name': '空调', 'value': 8.2},
            <String, dynamic>{'label': '其他', 'energy': '3.1'},
          ],
        }),
        month: '2026-12',
      );
      expect(bd.hasData, isTrue);
      expect(bd.estimated, isFalse);
      expect(bd.segments.map((s) => s.label), <String>['驱动', '空调', '其他']);
      expect(bd.segments.map((s) => s.value), <double>[90.5, 8.2, 3.1]);
      expect(bd.totalKwh, closeTo(101.8, 1e-9));
    });

    test('映射形式 energyBreakdown：{driving, ac, other}，忽略 total 等非分项键', () {
      final bd = Normalize.energyBreakdown(
        envelope(<String, dynamic>{
          'energyBreakdown': <String, dynamic>{
            'other': '3.1',
            'total': '101.8',
            'ac': 8.2,
            'driving': '90.5',
            'unit': 'kWh',
          },
        }),
        month: '2026-12',
      );
      expect(bd.hasData, isTrue);
      expect(bd.segments.map((s) => s.label), <String>['驱动', '空调', '其他']);
      expect(bd.segments.map((s) => s.value), <double>[90.5, 8.2, 3.1]);
    });

    test('列表中的未知分项标签原样保留并分配后续颜色', () {
      final bd = Normalize.energyBreakdown(
        envelope(<String, dynamic>{
          'energyList': <Map<String, dynamic>>[
            <String, dynamic>{'name': '电池预热', 'value': 2.5},
            <String, dynamic>{'name': '驱动', 'value': 90},
          ],
        }),
        month: '2026-12',
      );
      expect(bd.hasData, isTrue);
      expect(bd.segments.map((s) => s.label), <String>['电池预热', '驱动']);
      expect(bd.segments.map((s) => s.colorIndex), <int>[3, 0]);
      expect(bd.totalKwh, closeTo(92.5, 1e-9));
    });

    test('只有占比/比例字段而没有绝对值时，不计算也不拆分', () {
      final bd = Normalize.energyBreakdown(
        envelope(<String, dynamic>{
          'sumElc': '100',
          'energyBreakdown': <Map<String, dynamic>>[
            <String, dynamic>{'name': 'driving', 'ratio': 0.9},
            <String, dynamic>{'name': 'ac', 'ratio': 0.1},
          ],
        }),
        month: '2026-12',
      );
      expect(bd.hasData, isFalse);
      expect(bd.segments, isEmpty);
    });

    test('dayInfo 之类的普通列表不会被误当作分项分布', () {
      final bd = Normalize.energyBreakdown(
        envelope(<String, dynamic>{
          'sumElc': '100',
          'energyList': <Map<String, dynamic>>[
            <String, dynamic>{
              'pt': '20261201',
              'sumElc': '7.2',
              'sumMileage': '50',
            },
          ],
        }),
        month: '2026-12',
      );
      expect(bd.hasData, isFalse);
    });
  });

  group('drivingBehavior 归一化', () {
    test('解析里程/速度/急加速/急减速/急转弯/超速/AI 里程/时长/电耗，保留 raw', () {
      final d = Normalize.drivingBehavior(
        envelope(<String, dynamic>{
          'mileage': '1,250.5 km',
          'avgSpeed': '31.2 km/h',
          'maxSpeed': '112 km/h',
          'rapAccelsCnt': '14',
          'rapDecelsCnt': '7',
          'rapTurnsCnt': '21',
          'overSpeedCnt': '3',
          'aiDrivingMileage': '310.5',
          'driveTime': '125.5',
          'sumElc': '176.3',
          'isHasData': 1,
          'foo': 'bar',
        }),
        month: '2026-12',
      );
      expect(d, isNotNull);
      expect(d!.month, '2026-12');
      expect(d.distanceKm, closeTo(1250.5, 1e-9));
      expect(d.avgSpeedKmh, closeTo(31.2, 1e-9));
      expect(d.maxSpeedKmh, closeTo(112, 1e-9));
      expect(d.rapidAccelCount, 14);
      expect(d.rapidDecelCount, 7);
      expect(d.rapidTurnCount, 21);
      expect(d.overspeedCount, 3);
      expect(d.aiDrivingKm, closeTo(310.5, 1e-9));
      expect(d.drivingDurationMinutes, closeTo(125.5, 1e-9));
      expect(d.energyKwh, closeTo(176.3, 1e-9));
      // 上游未给比例时由 AI 里程 / 总里程推导（模型注释允许）。
      expect(d.aiDrivingRatio, closeTo(310.5 / 1250.5, 1e-9));
      expect(d.raw['foo'], 'bar');
    });

    test('上游显式 aiDrivingRatio（0..1 或百分数）优先于推导', () {
      final ratio = Normalize.drivingBehavior(
        envelope(<String, dynamic>{
          'mileage': '1000',
          'aiDrivingMileage': '300',
          'aiDrivingRatio': '0.31',
        }),
        month: '2026-12',
      )!;
      expect(ratio.aiDrivingRatio, closeTo(0.31, 1e-9));

      final percent = Normalize.drivingBehavior(
        envelope(<String, dynamic>{
          'mileage': '1000',
          'aiDrivingMileage': '300',
          'aiDrivingPercent': '31',
        }),
        month: '2026-12',
      )!;
      expect(percent.aiDrivingRatio, closeTo(0.31, 1e-9));
    });

    test('driveDuring（小时）换算为分钟；drivingDurationMinutes 原样', () {
      final hours = Normalize.drivingBehavior(
        envelope(<String, dynamic>{'mileage': '100', 'driveDuring': '2.5'}),
        month: '2026-12',
      )!;
      expect(hours.drivingDurationMinutes, 150);

      final minutes = Normalize.drivingBehavior(
        envelope(<String, dynamic>{
          'mileage': '100',
          'drivingDurationMinutes': '95.5',
        }),
        month: '2026-12',
      )!;
      expect(minutes.drivingDurationMinutes, 95.5);
    });

    test('空数据 / 只有未知字段返回 null', () {
      expect(
        Normalize.drivingBehavior(
          envelope(<String, dynamic>{'isHasData': 0, 'rapAccelsCnt': 3}),
          month: '2026-12',
        ),
        isNull,
      );
      expect(
        Normalize.drivingBehavior(
          envelope(<String, dynamic>{'unknown': 'x'}),
          month: '2026-12',
        ),
        isNull,
      );
      expect(
        Normalize.drivingBehavior(
          <String, dynamic>{'code': 200, 'data': null},
          month: '2026-12',
        ),
        isNull,
      );
    });
  });

  group('chargingBehavior 归一化', () {
    test('解析次数/充电量/时长/快慢充/天数/功率，并保留 raw', () {
      final c = Normalize.chargingBehavior(
        envelope(<String, dynamic>{
          'chargeCnt': '5',
          'chargeMonth': '162.3 kWh',
          'chargeDuring': '15.75',
          'fastChargeCnt': '2',
          'slowChargeCnt': '3',
          'chargeDays': '5',
          'avgChargePower': '10.3',
          'maxChargePower': '48.6',
          'vendor': 'x',
        }),
        month: '2026-12',
      );
      expect(c, isNotNull);
      expect(c!.month, '2026-12');
      expect(c.chargeCount, 5);
      expect(c.chargedKwh, closeTo(162.3, 1e-9));
      expect(c.chargeDurationHours, closeTo(15.75, 1e-9));
      expect(c.fastCount, 2);
      expect(c.slowCount, 3);
      expect(c.chargeDays, 5);
      expect(c.avgPowerKw, closeTo(10.3, 1e-9));
      expect(c.maxPowerKw, closeTo(48.6, 1e-9));
      expect(c.derivedAvgPowerKw, closeTo(162.3 / 15.75, 1e-9));
      expect(c.raw['vendor'], 'x');
    });

    test('剩余/时长/功率单位：chargeDurationMinutes、chargeDurationSeconds、W->kW', () {
      final minutes = Normalize.chargingBehavior(
        envelope(<String, dynamic>{
          'chargeDurationMinutes': '90',
          'maxPowerKw': '7.2',
        }),
        month: '2026-12',
      )!;
      expect(minutes.chargeDurationHours, 1.5);
      expect(minutes.maxPowerKw, 7.2);

      final seconds = Normalize.chargingBehavior(
        envelope(<String, dynamic>{
          'chargeDurationSeconds': '5400',
          'maxChargePower': '7000',
        }),
        month: '2026-12',
      )!;
      expect(seconds.chargeDurationHours, 1.5);
      expect(seconds.maxPowerKw, 7.0);
    });

    test('真实接口无 chargeCnt 时用 fastChargeCnt + slowChargeCnt 推导总次数', () {
      // 2026-12-30 真车 charging 响应结构：没有 chargeCnt 字段，只有互斥的
      // fastChargeCnt / slowChargeCnt（实测 1 + 6 = 7 次）。两者之和即总次数。
      final c = Normalize.chargingBehavior(
        envelope(<String, dynamic>{
          'fastChargeCnt': '2',
          'slowChargeCnt': '3',
        }),
        month: '2026-12',
      )!;
      expect(c.fastCount, 2);
      expect(c.slowCount, 3);
      expect(c.chargeCount, 5);
    });

    test('空数据 / 只有未知字段返回 null', () {
      expect(
        Normalize.chargingBehavior(
          envelope(<String, dynamic>{'isHasData': 0, 'chargeCnt': 3}),
          month: '2026-12',
        ),
        isNull,
      );
      expect(
        Normalize.chargingBehavior(
          envelope(<String, dynamic>{'foo': 'bar'}),
          month: '2026-12',
        ),
        isNull,
      );
      expect(
        Normalize.chargingBehavior(
          <String, dynamic>{'code': 200, 'data': null},
          month: '2026-12',
        ),
        isNull,
      );
    });
  });

  group('混动 dmh/oil 分支不污染纯电', () {
    test('energyType="0" 纯电：忽略 dmh*/oil* 字段，不参与任何指标', () {
      final summary = Normalize.energySummary(
        envelope(<String, dynamic>{
          'energyType': '0',
          'sumElc': '200',
          'sumMileage': '1400',
          'dmhElc': '999',
          'dmhMileage': '9999',
          'dmhEcPer100kmAvg': '7.7',
          'oilMass': '88',
          'dmhOilMass': '77',
          'oilLiters': '66',
        }),
        month: '2026-12',
      )!;
      expect(summary.energyKwh, 200);
      expect(summary.distanceKm, 1400);
      expect(summary.avgConsumptionKwhPer100Km, isNull);
      expect(summary.oilLiters, isNull);

      // 纯电响应只有 dmh* 字段而缺少正常字段时，也不能把混动字段拿来当纯电数据。
      final onlyDmh = Normalize.energySummary(
        envelope(<String, dynamic>{
          'energyType': '0',
          'dmhElc': '120',
          'dmhMileage': '900',
          'dmhOilMass': '35',
          'dmhEcPer100kmAvg': '13.3',
        }),
        month: '2026-12',
      );
      expect(onlyDmh, isNull);
    });

    test('纯电 energyType="0" 且 normal 字段缺失时，driving 也不读 dmh 回退', () {
      final d = Normalize.drivingBehavior(
        envelope(<String, dynamic>{
          'energyType': '0',
          'dmhMileage': '900',
          'dmhElc': '120',
          'rapAccelsCnt': 2,
        }),
        month: '2026-12',
      )!;
      expect(d.distanceKm, isNull);
      expect(d.energyKwh, isNull);
      expect(d.rapidAccelCount, 2);
    });

    test('明确混动（isHybrid=true）时读取 dmh*/oil* 字段并允许 dmh 回退', () {
      final summary = Normalize.energySummary(
        envelope(<String, dynamic>{
          'isHybrid': true,
          'dmhElc': '120',
          'dmhMileage': '900',
          'dmhEcPer100kmAvg': '13.3',
          'dmhOilMass': '35',
        }),
        month: '2026-12',
      )!;
      expect(summary.energyKwh, 120);
      expect(summary.distanceKm, 900);
      expect(summary.avgConsumptionKwhPer100Km, 13.3);
      expect(summary.oilLiters, 35);

      // 普通字段优先于 dmh 回退。
      final preferNormal = Normalize.energySummary(
        envelope(<String, dynamic>{
          'energyType': 'DMH',
          'sumElc': '80',
          'sumMileage': '600',
          'dmhElc': '120',
          'dmhMileage': '900',
          'oilMass': '12.5',
        }),
        month: '2026-12',
      )!;
      expect(preferNormal.energyKwh, 80);
      expect(preferNormal.distanceKm, 600);
      expect(preferNormal.oilLiters, 12.5);
    });

    test('无类型信息但存在正数燃油字段时按混动处理；纯电模式下不读油量', () {
      final inferred = Normalize.energySummary(
        envelope(<String, dynamic>{
          'sumElc': '100',
          'sumMileage': '700',
          'oilMass': '4.2',
        }),
        month: '2026-12',
      )!;
      expect(inferred.oilLiters, 4.2);

      final pure = Normalize.energySummary(
        envelope(<String, dynamic>{
          'energyType': '0',
          'sumElc': '100',
          'sumMileage': '700',
          'oilMass': '4.2',
        }),
        month: '2026-12',
      )!;
      expect(pure.oilLiters, isNull);
    });
  });
}
