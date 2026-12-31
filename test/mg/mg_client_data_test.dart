import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mg_go/core/privacy.dart' show maskPhone, maskVin;
import 'package:mg_go/services/mg/mg_exception.dart';
import 'package:mg_go/services/mg/zone_config.dart';

import 'mg_test_support.dart';

Map<String, dynamic> _exchangeBody({
  String swapToken = kSwapToken,
  String saicUserId = kSaicUserId,
  String zoneAccessToken = kZoneToken,
  String zoneUserId = kZoneUserId,
}) =>
    <String, dynamic>{
      'data': <String, dynamic>{
        'swapToken': swapToken,
        'saicUserId': saicUserId,
        'zoneAccessToken': zoneAccessToken,
        'zoneUserId': zoneUserId,
      },
    };

void main() {
  // -------------------------------------------------------------------------
  // fetchVehicles
  // -------------------------------------------------------------------------
  group('fetchVehicles', () {
    test('旧版为空 → 回退 Zone currentVehicle；请求/签名/头/解析', () async {
      final requests = <http.Request>[];
      final mock = MockClient((request) async {
        requests.add(request);
        if (request.url.host == 'mp.ebanma.com' &&
            request.url.path == '/app-mp/user/2.0/findBoundVehicleList') {
          return jsonResponse(<String, dynamic>{
            'resultCode': 0,
            'resultMsg': 'success',
            'data': <String, dynamic>{'result': <dynamic>[]},
          });
        }
        if (request.url.host == 'app-vc.z-onesoft.com' &&
            request.url.path == '/car/api/app/currentVehicle') {
          return jsonResponse(<String, dynamic>{
            'code': 200,
            'msg': 'success',
            'data': <dynamic>[
              <String, dynamic>{
                'vin': kVin,
                'modelName': 'MG 07 610 旗舰版',
                'plateNumber': '沪A·D0707',
                'relation': '2',
              },
            ],
          });
        }
        fail('unexpected request: ${request.method} ${request.url}');
      });
      final client = makeClient(mock);
      final vehicles = await client.fetchVehicles(testSession());

      expect(requests, hasLength(2));
      expect(requests[0].url.host, 'mp.ebanma.com');
      expect(requests[1].url.host, 'app-vc.z-onesoft.com');

      // ---- 旧版 findBoundVehicleList ----
      final legacyReq = requests[0];
      expect(
        legacyReq.url.toString(),
        'https://mp.ebanma.com/app-mp/user/2.0/findBoundVehicleList',
      );
      expectBanmaSigned(legacyReq, 'user/2.0/findBoundVehicleList');
      expect(header(legacyReq, 'token'), kSwapToken);
      expect(header(legacyReq, 'userid'), kSaicUserId);
      expect(header(legacyReq, 'Uuid'), isNull);
      expect(header(legacyReq, 'X-client-id'), isNull);
      final legacyPayload = decodeFormPayload(legacyReq);
      expect(legacyPayload.keys.toSet(), <String>{'nonce'});
      expect(legacyPayload['nonce'], startsWith(BanmaConfig.privateKey));

      // ---- Zone currentVehicle ----
      final zoneReq = requests[1];
      expect(
        zoneReq.url.toString(),
        'https://app-vc.z-onesoft.com/car/api/app/currentVehicle',
      );
      expect(zoneReq.method, 'POST');
      expect(zoneReq.body, isEmpty);
      expectZoneSigned(zoneReq);
      expect(header(zoneReq, 't-brand'), 'MG');
      expect(header(zoneReq, 't-tenantcode'), 'R_Tenant');
      expect(header(zoneReq, 't-channel'), 'APP');
      expect(header(zoneReq, 'sdk-version-name'), '1.0.0');
      expect(header(zoneReq, 'sdk-version-code'), '1382');
      expect(header(zoneReq, 't-usertype'), '2');
      expect(header(zoneReq, 't-platform'), 'Android');
      expect(header(zoneReq, 't-osversion'), '1');
      expect(header(zoneReq, 't-deviceversion'), '16');
      expect(header(zoneReq, 't-devicescreen'), '1');
      expect(header(zoneReq, 't-deviceid'), kDeviceId);
      expect(header(zoneReq, 'path'), '/car/api/app/currentVehicle');
      expect(header(zoneReq, 'vin'), isNull);

      // ---- 解析结果（仅 Zone 车辆）----
      expect(vehicles, hasLength(1));
      final v = vehicles.single;
      expect(v.vin, kVin);
      expect(v.modelName, 'MG 07 610 旗舰版');
      expect(v.plateNumber, '沪A·D0707');
      expect(v.relation, '2');
      expect(v.source, 'zone');
      expect(v.raw['vin'], kVin);
    });

    test('旧版非空 → 返回 legacy 车辆，不调用 Zone', () async {
      final requests = <http.Request>[];
      final mock = MockClient((request) async {
        requests.add(request);
        expect(request.url.host, 'mp.ebanma.com');
        return jsonResponse(<String, dynamic>{
          'resultCode': 0,
          'data': <String, dynamic>{
            'result': <dynamic>[
              <String, dynamic>{
                'vin': kVin2,
                'model_name': 'MG 07 845 旗舰版',
                'vehicle_no': '沪A·D0708',
                'relation': 2,
              },
            ],
          },
        });
      });
      final client = makeClient(mock);
      final vehicles = await client.fetchVehicles(testSession());

      expect(requests, hasLength(1));
      expect(requests.single.url.host, 'mp.ebanma.com');
      expect(vehicles, hasLength(1));
      final v = vehicles.single;
      expect(v.vin, kVin2);
      expect(v.modelName, 'MG 07 845 旗舰版');
      expect(v.plateNumber, '沪A·D0708');
      expect(v.relation, '2');
      expect(v.source, 'legacy');
    });

    test('Zone 车辆响应多形态：data 列表/单对象/result.list/data.list/顶层 result.list，且按 VIN 去重', () async {
      final vehicle = <String, dynamic>{
        'vin': kVin,
        'modelName': 'MG 07 610 旗舰版',
        'relation': '2',
      };
      final bodies = <Object?>[
        <dynamic>[vehicle],
        vehicle,
        <String, dynamic>{
          'result': <String, dynamic>{'list': <dynamic>[vehicle]},
        },
        <String, dynamic>{
          'list': <dynamic>[vehicle],
        },
        <String, dynamic>{
          'data': <String, dynamic>{'list': <dynamic>[vehicle]},
        },
      ];
      for (final data in bodies) {
        final mock = MockClient((request) async {
          if (request.url.host == 'mp.ebanma.com') {
            return jsonResponse(<String, dynamic>{
              'data': <String, dynamic>{'result': <dynamic>[]},
            });
          }
          return jsonResponse(<String, dynamic>{'code': 200, 'data': data});
        });
        final client = makeClient(mock);
        final vehicles = await client.fetchVehicles(testSession());
        expect(vehicles, hasLength(1), reason: 'data=$data');
        expect(vehicles.single.vin, kVin, reason: 'data=$data');
        expect(vehicles.single.source, 'zone');
        client.close();
      }

      // 顶层 result.list（data 为 null）。
      final mockTopLevel = MockClient((request) async {
        if (request.url.host == 'mp.ebanma.com') {
          return jsonResponse(<String, dynamic>{
            'data': <String, dynamic>{'result': <dynamic>[]},
          });
        }
        return jsonResponse(<String, dynamic>{
          'code': 200,
          'data': null,
          'result': <String, dynamic>{
            'list': <dynamic>[vehicle],
          },
        });
      });
      final clientTopLevel = makeClient(mockTopLevel);
      final topLevelVehicles = await clientTopLevel.fetchVehicles(testSession());
      expect(topLevelVehicles, hasLength(1));
      expect(topLevelVehicles.single.vin, kVin);

      // 重复 VIN 去重。
      final mockDuplicate = MockClient((request) async {
        if (request.url.host == 'mp.ebanma.com') {
          return jsonResponse(<String, dynamic>{
            'data': <String, dynamic>{'result': <dynamic>[]},
          });
        }
        return jsonResponse(<String, dynamic>{
          'code': 200,
          'data': <dynamic>[vehicle, vehicle],
        });
      });
      final clientDuplicate = makeClient(mockDuplicate);
      final deduped = await clientDuplicate.fetchVehicles(testSession());
      expect(deduped, hasLength(1));
    });

    test('旧版业务失败 → 回退 Zone；旧版 401 → 刷新一次并重试旧版（成功则不再走 Zone）', () async {
      // Part A：旧版业务错误（14751）→ 回退 Zone。
      final requestsA = <http.Request>[];
      final mockA = MockClient((request) async {
        requestsA.add(request);
        if (request.url.host == 'mp.ebanma.com') {
          return jsonResponse(<String, dynamic>{
            'err_resp': <String, dynamic>{
              'code': '14751',
              'msg': '你无权使用车辆，请咨询车主或联系客服',
            },
          });
        }
        return jsonResponse(<String, dynamic>{
          'code': 200,
          'data': <dynamic>[
            <String, dynamic>{'vin': kVin},
          ],
        });
      });
      final clientA = makeClient(mockA);
      final vehiclesA = await clientA.fetchVehicles(testSession());
      expect(requestsA, hasLength(2));
      expect(requestsA[0].url.host, 'mp.ebanma.com');
      expect(requestsA[1].url.host, 'app-vc.z-onesoft.com');
      expect(vehiclesA.single.vin, kVin);

      // Part B：旧版 401 → 刷新（重新交换令牌）→ 重试旧版成功。
      final requestsB = <http.Request>[];
      var legacyCalls = 0;
      final mockB = MockClient((request) async {
        requestsB.add(request);
        if (request.url.host == 'mp.ebanma.com') {
          legacyCalls++;
          if (legacyCalls == 1) {
            return jsonResponse(<String, dynamic>{'msg': '登录失效'}, status: 401);
          }
          return jsonResponse(<String, dynamic>{
            'resultCode': 0,
            'data': <String, dynamic>{
              'result': <dynamic>[
                <String, dynamic>{
                  'vin': kVin2,
                  'model_name': 'MG 07 845 旗舰版',
                },
              ],
            },
          });
        }
        if (request.url.path == '/app-mp/user/1.1/getOutSideServiceToken') {
          return jsonResponse(_exchangeBody(
            swapToken: 'swap-new',
            saicUserId: 'saic-new',
            zoneAccessToken: 'zone-new',
            zoneUserId: 'zu-new',
          ));
        }
        fail('unexpected request: ${request.url}');
      });
      final clientB = makeClient(mockB);
      final vehiclesB = await clientB.fetchVehicles(testSession());
      expect(requestsB, hasLength(3));
      expect(requestsB[0].url.host, 'mp.ebanma.com');
      expect(
        requestsB[1].url.path,
        '/app-mp/user/1.1/getOutSideServiceToken',
      );
      expect(requestsB[2].url.host, 'mp.ebanma.com');
      expectBanmaSigned(requestsB[1], 'user/1.1/getOutSideServiceToken');
      expect(decodeFormPayload(requestsB[1])['token'], kLoginToken);
      expect(header(requestsB[2], 'token'), 'swap-new');
      expect(header(requestsB[2], 'userid'), 'saic-new');
      expect(vehiclesB.single.vin, kVin2);
      expect(vehiclesB.single.source, 'legacy');
      expect(clientB.currentSession!.zoneAccessToken, 'zone-new');
      expect(clientB.currentSession!.swapToken, 'swap-new');
    });

    test('旧版无 swapToken 时跳过旧版，直接请求 Zone', () async {
      final requests = <http.Request>[];
      final mock = MockClient((request) async {
        requests.add(request);
        return jsonResponse(<String, dynamic>{
          'code': 200,
          'data': <dynamic>[
            <String, dynamic>{'vin': kVin},
          ],
        });
      });
      final client = makeClient(mock);
      final vehicles =
          await client.fetchVehicles(testSession(swapToken: null));
      expect(requests, hasLength(1));
      expect(requests.single.url.host, 'app-vc.z-onesoft.com');
      expect(requests.single.url.path, '/car/api/app/currentVehicle');
      expect(vehicles.single.vin, kVin);
    });
  });

  // -------------------------------------------------------------------------
  // fetchVehicleStatus
  // -------------------------------------------------------------------------
  group('fetchVehicleStatus', () {
    test('POST queryMappingData：JSON 体、Zone 头、签名、返回完整 envelope', () async {
      final requests = <http.Request>[];
      final envelope = <String, dynamic>{
        'code': '200',
        'msg': 'success',
        'data': <String, dynamic>{
          'vehicle_value': <String, dynamic>{'battery_pack_prc': 800},
          'update_time': 1798631400000,
        },
      };
      final mock = MockClient((request) async {
        requests.add(request);
        return jsonResponse(envelope);
      });
      final client = makeClient(mock);
      final result = await client.fetchVehicleStatus(testSession(), kVin);

      expect(requests, hasLength(1));
      final req = requests.single;
      expect(
        req.url.toString(),
        'https://app-vc.z-onesoft.com/biz/cvl/digitalMapping/queryMappingData',
      );
      expect(req.method, 'POST');
      expect(req.body, '{"vin":"$kVin"}');
      expect(jsonDecode(req.body), <String, dynamic>{'vin': kVin});
      expectZoneSigned(req);
      expect(header(req, 't-brand'), 'MG');
      expect(header(req, 't-tenantcode'), 'R_Tenant');
      expect(header(req, 't-channel'), 'APP');
      expect(header(req, 'sdk-version-name'), '1.0.0');
      expect(header(req, 'sdk-version-code'), '1382');
      expect(header(req, 't-usertype'), '2');
      expect(header(req, 't-platform'), 'Android');
      expect(header(req, 't-deviceid'), kDeviceId);
      expect(header(req, 'path'), '/biz/cvl/digitalMapping/queryMappingData');
      expect(header(req, 'vin'), kVin);

      // 完整 envelope 透传（含 code/msg/data，不只是 data）。
      expect(result, envelope);
      expect(result['code'], '200');
      expect(result['data'], envelope['data']);
    });

    test('业务失败：code != 200 / err_resp → business；保留上游 code 与可读文案', () async {
      final mockCode = MockClient((request) async => jsonResponse(<String, dynamic>{
            'code': 500,
            'msg': '系统繁忙，请稍后重试',
            'data': null,
          }));
      final clientCode = makeClient(mockCode);
      await expectLater(
        clientCode.fetchVehicleStatus(testSession(), kVin),
        throwsA(
          isA<MgApiException>()
              .having((e) => e.kind, 'kind', MgErrorKind.business)
              .having((e) => e.code, 'code', '500')
              .having((e) => e.httpStatus, 'httpStatus', 200)
              .having((e) => e.userMessage, 'userMessage', '系统繁忙，请稍后重试'),
        ),
      );

      final mockErrResp = MockClient((request) async => jsonResponse(<String, dynamic>{
            'err_resp': <String, dynamic>{
              'code': '14751',
              'msg': '你无权使用车辆，请咨询车主或联系客服',
            },
          }));
      final clientErrResp = makeClient(mockErrResp);
      await expectLater(
        clientErrResp.fetchVehicleStatus(testSession(), kVin),
        throwsA(
          isA<MgApiException>()
              .having((e) => e.kind, 'kind', MgErrorKind.business)
              .having((e) => e.code, 'code', '14751')
              .having((e) => e.userMessage, 'userMessage', '你无权使用车辆，请咨询车主或联系客服'),
        ),
      );
    });

    test('401 → 刷新 Zone 令牌一次并重试；刷新后的 token 用于后续请求', () async {
      final requests = <http.Request>[];
      var statusCalls = 0;
      final seenTokens = <String?>[];
      final mock = MockClient((request) async {
        requests.add(request);
        if (request.url.host == 'capi-pv.saicmotor.com') {
          return jsonResponse(_exchangeBody(
            swapToken: 'swap-refreshed',
            saicUserId: 'saic-refreshed',
            zoneAccessToken: 'zone-token-refreshed',
            zoneUserId: 'zone-user-refreshed',
          ));
        }
        if (request.url.host == 'app-vc.z-onesoft.com' &&
            request.url.path == '/biz/cvl/digitalMapping/queryMappingData') {
          statusCalls++;
          seenTokens.add(header(request, 'x-token'));
          if (statusCalls == 1) {
            return jsonResponse(<String, dynamic>{'code': 401, 'msg': '登录已失效'}, status: 401);
          }
          return jsonResponse(<String, dynamic>{
            'code': 200,
            'data': <String, dynamic>{'battery_percent': 80},
          });
        }
        fail('unexpected request: ${request.method} ${request.url}');
      });
      final client = makeClient(mock);
      final oldSession = testSession();

      final first = await client.fetchVehicleStatus(oldSession, kVin);
      expect(first['code'], 200);
      expect(requests, hasLength(3));
      expect(requests[0].url.host, 'app-vc.z-onesoft.com');
      expect(
        requests[1].url.path,
        '/app-mp/user/1.1/getOutSideServiceToken',
      );
      expect(requests[2].url.path, '/biz/cvl/digitalMapping/queryMappingData');
      expect(seenTokens, <String?>[
        'Bearer $kZoneToken',
        'Bearer zone-token-refreshed',
      ]);
      expectZoneSigned(requests[0], token: kZoneToken);
      expectBanmaSigned(requests[1], 'user/1.1/getOutSideServiceToken');
      expectZoneSigned(requests[2], token: 'zone-token-refreshed');
      final refreshPayload = decodeFormPayload(requests[1]);
      expect(refreshPayload['token'], kLoginToken);
      expect(refreshPayload['types'], <dynamic>[1, 2]);
      expect(refreshPayload['deviceId'], kDeviceId);
      expect(refreshPayload['brandCode'], '2');

      // 新会话：保留账号资料，更新令牌。
      final refreshed = client.currentSession!;
      expect(refreshed.loginToken, kLoginToken);
      expect(refreshed.userId, kUserId);
      expect(refreshed.phoneMasked, '138****0707');
      expect(refreshed.nickname, kNickname);
      expect(refreshed.swapToken, 'swap-refreshed');
      expect(refreshed.saicUserId, 'saic-refreshed');
      expect(refreshed.zoneAccessToken, 'zone-token-refreshed');
      expect(refreshed.zoneUserId, 'zone-user-refreshed');

      // 后续继续传旧 session：直接复用已刷新 token，不再触发交换。
      final second = await client.fetchVehicleStatus(oldSession, kVin);
      expect(second['code'], 200);
      expect(requests, hasLength(4));
      expect(header(requests[3], 'x-token'), 'Bearer zone-token-refreshed');
      expect(statusCalls, 3);
    });

    test('401 刷新失败 → auth；不重试原请求', () async {
      final requests = <http.Request>[];
      final mock = MockClient((request) async {
        requests.add(request);
        if (request.url.host == 'capi-pv.saicmotor.com') {
          return jsonResponse(<String, dynamic>{
            'err_resp': <String, dynamic>{'code': '14101', 'msg': '账号已失效，请重新登录'},
          });
        }
        return jsonResponse(<String, dynamic>{'msg': '登录失效'}, status: 401);
      });
      final client = makeClient(mock);
      await expectLater(
        client.fetchVehicleStatus(testSession(), kVin),
        throwsA(
          isA<MgApiException>()
              .having((e) => e.kind, 'kind', MgErrorKind.auth)
              .having((e) => e.code, 'code', '14101')
              .having((e) => e.userMessage, 'userMessage', '登录已失效，请重新登录'),
        ),
      );
      expect(requests, hasLength(2));
      expect(requests[0].url.host, 'app-vc.z-onesoft.com');
      expect(requests[1].url.path, '/app-mp/user/1.1/getOutSideServiceToken');
      expect(client.currentSession, isNull);
    });

    test('刷新成功但重试仍 401 → auth；只刷新一次', () async {
      var refreshCalls = 0;
      var statusCalls = 0;
      final mock = MockClient((request) async {
        if (request.url.host == 'capi-pv.saicmotor.com') {
          refreshCalls++;
          return jsonResponse(<String, dynamic>{
            'data': <String, dynamic>{'zoneAccessToken': 'zone-new'},
          });
        }
        statusCalls++;
        return jsonResponse(<String, dynamic>{'msg': '登录失效'}, status: 401);
      });
      final client = makeClient(mock);
      await expectLater(
        client.fetchVehicleStatus(testSession(), kVin),
        throwsA(
          isA<MgApiException>()
              .having((e) => e.kind, 'kind', MgErrorKind.auth)
              .having((e) => e.httpStatus, 'httpStatus', 401),
        ),
      );
      expect(statusCalls, 2);
      expect(refreshCalls, 1);
    });

    test('HTTP 200 + 业务码 401 也按登录失效处理：无 loginToken 时直接 auth', () async {
      var calls = 0;
      final mock = MockClient((request) async {
        calls++;
        return jsonResponse(<String, dynamic>{'code': 401, 'msg': '登录已失效'});
      });
      final client = makeClient(mock);
      await expectLater(
        client.fetchVehicleStatus(testSession(loginToken: ''), kVin),
        throwsA(
          isA<MgApiException>()
              .having((e) => e.kind, 'kind', MgErrorKind.auth)
              .having((e) => e.code, 'code', '401')
              .having((e) => e.httpStatus, 'httpStatus', 200),
        ),
      );
      expect(calls, 1);
    });

    test('HTTP 200 + 业务码 401 且有 loginToken：刷新一次后重试成功', () async {
      var statusCalls = 0;
      var refreshCalls = 0;
      final mock = MockClient((request) async {
        if (request.url.host == 'capi-pv.saicmotor.com') {
          refreshCalls++;
          return jsonResponse(_exchangeBody(zoneAccessToken: 'zone-new'));
        }
        statusCalls++;
        if (statusCalls == 1) {
          return jsonResponse(<String, dynamic>{'code': 401, 'msg': '登录已失效'});
        }
        return jsonResponse(<String, dynamic>{'code': 200, 'data': {}});
      });
      final client = makeClient(mock);
      final result = await client.fetchVehicleStatus(testSession(), kVin);
      expect(result['code'], 200);
      expect(statusCalls, 2);
      expect(refreshCalls, 1);
    });

    test('x-token 样式：raw / 已有 Bearer 不重复 / MG_APP 预设（16 位 nonce 后缀）', () async {
      // raw
      final rawConfig = ZoneConfig.resolve(
        presetName: 'mg_live',
        appKey: MgZonePresets.mgLive.appKey,
        appSecret: MgZonePresets.mgLive.appSecret,
        tokenStyle: 'raw',
      );
      final rawRequests = <http.Request>[];
      final rawMock = MockClient((request) async {
        rawRequests.add(request);
        return jsonResponse(<String, dynamic>{'code': 200, 'data': {}});
      });
      final rawClient = makeClient(rawMock, zoneConfig: rawConfig);
      await rawClient.fetchVehicleStatus(testSession(), kVin);
      expect(header(rawRequests.single, 'x-token'), kZoneToken);
      expectZoneSigned(rawRequests.single, config: rawConfig);

      // 已带 Bearer 前缀不重复拼接。
      final bearerRequests = <http.Request>[];
      final bearerMock = MockClient((request) async {
        bearerRequests.add(request);
        return jsonResponse(<String, dynamic>{'code': 200, 'data': {}});
      });
      final bearerClient = makeClient(bearerMock);
      await bearerClient.fetchVehicleStatus(
        testSession(zoneToken: 'Bearer $kZoneToken'),
        kVin,
      );
      expect(header(bearerRequests.single, 'x-token'), 'Bearer $kZoneToken');
      expectZoneSigned(bearerRequests.single, token: 'Bearer $kZoneToken');

      // MG_APP 备选预设。
      final appRequests = <http.Request>[];
      final appMock = MockClient((request) async {
        appRequests.add(request);
        return jsonResponse(<String, dynamic>{'code': 200, 'data': {}});
      });
      final appClient = makeClient(appMock, zoneConfig: testAppConfig);
      await appClient.fetchVehicleStatus(testSession(), kVin);
      expect(header(appRequests.single, 'x-appKey'), MgZonePresets.mgApp.appKey);
      expect(header(appRequests.single, 'x-nonce')!.length, 13 + 16);
      expectZoneSigned(appRequests.single, config: testAppConfig);
    });
  });

  // -------------------------------------------------------------------------
  // 能耗 / 驾驶 / 充电
  // -------------------------------------------------------------------------
  group('能耗只读接口', () {
    test('六个接口：路径/方法/请求体/签名/最小请求头，返回完整 envelope，日志脱敏', () async {
      final requests = <http.Request>[];
      final logs = <String>[];
      final mock = MockClient((request) async {
        requests.add(request);
        return jsonResponse(<String, dynamic>{
          'code': 200,
          'msg': 'success',
          'data': <String, dynamic>{'seq': requests.length},
        });
      });
      final client = makeClient(mock, logger: logs.add);
      final session = testSession();
      final configEnv = await client.fetchEnergyConfig(session, kVin);
      final configCustom =
          await client.fetchEnergyConfig(session, kVin, code: 'ABC');
      final accEnv = await client.fetchEnergyAccumulate(session, kVin);
      final summaryEnv = await client.fetchEnergySummary(
        session,
        kVin,
        month: '2026-12',
        pt: kPt,
      );
      final trendEnv = await client.fetchEnergyTrend(
        session,
        kVin,
        month: '2026-12',
        pt: kPt,
      );
      final drivingEnv = await client.fetchDrivingBehavior(
        session,
        kVin,
        month: '2026-12',
        pt: kPt,
      );
      final chargingEnv = await client.fetchChargingBehavior(
        session,
        kVin,
        month: '2026-12',
        pt: kPt,
      );

      expect(requests, hasLength(7));
      for (final env in <Map<String, dynamic>>[
        configEnv,
        configCustom,
        accEnv,
        summaryEnv,
        trendEnv,
        drivingEnv,
        chargingEnv,
      ]) {
        expect(env['code'], 200);
        expect(env['msg'], 'success');
        expect(env['data'], isA<Map<String, dynamic>>());
      }

      void checkCommon(http.Request req) {
        expect(req.url.host, 'app-vc.z-onesoft.com');
        expectZoneSigned(req);
        // 能耗接口只带 README 列出的最小头集合（不含车辆/车况的富客户端头）。
        expect(header(req, 't-brand'), isNull);
        expect(header(req, 't-tenantcode'), isNull);
        expect(header(req, 't-channel'), isNull);
        expect(header(req, 't-deviceid'), isNull);
        expect(header(req, 'sdk-version-name'), isNull);
        expect(header(req, 'path'), isNull);
        expect(header(req, 'vin'), isNull);
      }

      // 0) config（默认 code=NHSJ）
      checkCommon(requests[0]);
      expect(requests[0].method, 'GET');
      expect(
        requests[0].url.path,
        '/cid/dict-mode-config/find-config-By-function-code-vin/NHSJ/$kVin',
      );
      expect(requests[0].body, isEmpty);

      // 1) config（自定义 code）
      checkCommon(requests[1]);
      expect(requests[1].method, 'GET');
      expect(
        requests[1].url.path,
        '/cid/dict-mode-config/find-config-By-function-code-vin/ABC/$kVin',
      );

      // 2) accumulate
      checkCommon(requests[2]);
      expect(requests[2].method, 'GET');
      expect(
        requests[2].url.path,
        '/cid/comprehensive-data/find-accumulate-data/$kVin',
      );
      expect(requests[2].body, isEmpty);

      // 3) summary
      checkCommon(requests[3]);
      expect(requests[3].method, 'POST');
      expect(requests[3].url.path, '/cid/comprehensive-data/query');
      expect(jsonDecode(requests[3].body), <String, dynamic>{
        'vin': kVin,
        'code': 'NHSJ',
        'mm': '202612',
        'pt': kPt,
      });

      // 4) trend
      checkCommon(requests[4]);
      expect(requests[4].method, 'POST');
      expect(
        requests[4].url.path,
        '/cid/comprehensive-data/find-energy-consumption',
      );
      expect(jsonDecode(requests[4].body), <String, dynamic>{
        'vin': kVin,
        'code': 'NHSJ',
        'mm': '202612',
        'pt': kPt,
      });

      // 5) driving
      checkCommon(requests[5]);
      expect(requests[5].method, 'POST');
      expect(requests[5].url.path, '/cid/driving-behavior/find-performance');
      expect(jsonDecode(requests[5].body), <String, dynamic>{
        'vin': kVin,
        'code': 'NHSJ',
        'mm': '202612',
        'pt': kPt,
      });

      // 6) charging
      checkCommon(requests[6]);
      expect(requests[6].method, 'POST');
      expect(
        requests[6].url.path,
        '/cid/charging-behavior-analysis/query',
      );
      expect(jsonDecode(requests[6].body), <String, dynamic>{
        'vin': kVin,
        'code': 'NHSJ',
        'mm': '202612',
        'pt': kPt,
      });

      // 日志脱敏：GET 路径中的 VIN 被掩码，token/sign 不出现。
      final logText = logs.join('\n');
      expect(logText, isNot(contains(kVin)));
      expect(logText, contains(maskVin(kVin)));
      expect(logText, isNot(contains(kZoneToken)));
      expect(logText, isNot(contains(kLoginToken)));
      expect(logText, isNot(contains(header(requests[0], 'x-sign')!)));
      expect(
        logText,
        contains(
          'GET /cid/dict-mode-config/find-config-By-function-code-vin/NHSJ/${maskVin(kVin)} -> HTTP 200',
        ),
      );
    });

    test('mm/pt 规则与 driving/charging 字段差异（charging 永不传 isAiSmartDriving）', () async {
      final requests = <http.Request>[];
      final mock = MockClient((request) async {
        requests.add(request);
        return jsonResponse(<String, dynamic>{'code': 200, 'data': {}});
      });
      final client = makeClient(mock);
      final session = testSession();

      // month 可传 YYYYMM；空 pt 用注入时钟的本地时间生成 YYYY-MM-DDTHH:mm:ss。
      await client.fetchEnergySummary(session, kVin, month: '202612', pt: '');
      expect(jsonDecode(requests[0].body), <String, dynamic>{
        'vin': kVin,
        'code': 'NHSJ',
        'mm': '202612',
        'pt': kPt,
      });

      // month=YYYY-MM（controller 约定）；pt 非空原样使用。
      await client.fetchEnergySummary(
        session,
        kVin,
        month: '2026-12',
        pt: '2026-12-30T17:50:00',
      );
      expect(jsonDecode(requests[1].body), <String, dynamic>{
        'vin': kVin,
        'code': 'NHSJ',
        'mm': '202612',
        'pt': '2026-12-30T17:50:00',
      });

      // driving 默认不带 updateTime / isAiSmartDriving。
      await client.fetchDrivingBehavior(
        session,
        kVin,
        month: '2026-12',
        pt: kPt,
      );
      var body = jsonDecode(requests[2].body) as Map<String, dynamic>;
      expect(body, <String, dynamic>{
        'vin': kVin,
        'code': 'NHSJ',
        'mm': '202612',
        'pt': kPt,
      });
      expect(body.containsKey('updateTime'), isFalse);
      expect(body.containsKey('isAiSmartDriving'), isFalse);

      // driving 显式传 updateTime / isAiSmartDriving / code。
      await client.fetchDrivingBehavior(
        session,
        kVin,
        month: '2026-12',
        pt: kPt,
        updateTime: '2026-12-30T18:00:00',
        isAiSmartDriving: true,
        code: 'XYZ',
      );
      body = jsonDecode(requests[3].body) as Map<String, dynamic>;
      expect(body, <String, dynamic>{
        'vin': kVin,
        'code': 'XYZ',
        'mm': '202612',
        'pt': kPt,
        'updateTime': '2026-12-30T18:00:00',
        'isAiSmartDriving': true,
      });

      // isAiSmartDriving=false 也应显式写入（区分「未传」与 false）。
      await client.fetchDrivingBehavior(
        session,
        kVin,
        month: '2026-12',
        pt: kPt,
        isAiSmartDriving: false,
      );
      body = jsonDecode(requests[4].body) as Map<String, dynamic>;
      expect(body.containsKey('isAiSmartDriving'), isTrue);
      expect(body['isAiSmartDriving'], isFalse);

      // charging 可带 updateTime；绝不带 isAiSmartDriving。
      await client.fetchChargingBehavior(
        session,
        kVin,
        month: '2026-12',
        pt: kPt,
        updateTime: '2026-12-30T18:00:00',
      );
      body = jsonDecode(requests[5].body) as Map<String, dynamic>;
      expect(body, <String, dynamic>{
        'vin': kVin,
        'code': 'NHSJ',
        'mm': '202612',
        'pt': kPt,
        'updateTime': '2026-12-30T18:00:00',
      });
      expect(body.containsKey('isAiSmartDriving'), isFalse);

      // charging 自定义 code。
      await client.fetchChargingBehavior(
        session,
        kVin,
        month: '2026-12',
        pt: kPt,
        code: 'ABC',
      );
      body = jsonDecode(requests[6].body) as Map<String, dynamic>;
      expect(body['code'], 'ABC');
      expect(body.containsKey('isAiSmartDriving'), isFalse);

      // config 空白 code 回退 NHSJ。
      await client.fetchEnergyConfig(session, kVin, code: '  ');
      expect(requests[7].url.path, endsWith('/NHSJ/$kVin'));
      expect(requests, hasLength(8));
    });

    test('非法 month / 空 VIN：本地抛 protocol，不发起请求', () async {
      var calls = 0;
      final mock = MockClient((request) async {
        calls++;
        return jsonResponse(<String, dynamic>{'code': 200, 'data': {}});
      });
      final client = makeClient(mock);
      for (final bad in const <String>[
        '2026-13',
        '2026-12-30',
        'bad',
        '2026-1',
        '',
      ]) {
        await expectLater(
          client.fetchEnergyTrend(testSession(), kVin, month: bad, pt: kPt),
          throwsA(
            isA<MgApiException>().having((e) => e.kind, 'kind', MgErrorKind.protocol),
          ),
          reason: 'month=$bad',
        );
      }
      await expectLater(
        client.fetchEnergyConfig(testSession(), '   '),
        throwsA(
          isA<MgApiException>().having((e) => e.kind, 'kind', MgErrorKind.protocol),
        ),
      );
      await expectLater(
        client.fetchVehicleStatus(testSession(), ''),
        throwsA(
          isA<MgApiException>().having((e) => e.kind, 'kind', MgErrorKind.protocol),
        ),
      );
      expect(calls, 0);
    });

    test('成功码与业务码：code==200 / err_resp / 缺 code 宽容 / code=0 视为失败 / 登录失效', () async {
      Future<(Map<String, dynamic>?, MgApiException?)> run(
        Map<String, dynamic> body,
      ) async {
        final mock = MockClient((request) async => jsonResponse(body));
        final client = makeClient(mock);
        try {
          final env = await client.fetchEnergyAccumulate(
            testSession(loginToken: ''),
            kVin,
          );
          return (env, null);
        } on MgApiException catch (e) {
          return (null, e);
        }
      }

      // code == 200（数字/字符串）成功，返回完整 envelope。
      var r = await run(<String, dynamic>{
        'code': 200,
        'msg': 'success',
        'data': <String, dynamic>{'x': 1},
      });
      expect(r.$2, isNull);
      expect(r.$1!['msg'], 'success');
      expect(r.$1!['data'], <String, dynamic>{'x': 1});

      r = await run(<String, dynamic>{'code': '200', 'data': <String, dynamic>{'x': 1}});
      expect(r.$2, isNull);

      // 缺 code 时宽容接受（无错误指示）。
      r = await run(<String, dynamic>{'data': <String, dynamic>{'x': 1}});
      expect(r.$2, isNull);
      r = await run(<String, dynamic>{'resultCode': 200, 'data': <String, dynamic>{'x': 1}});
      expect(r.$2, isNull);
      // err_resp 为成功码时可忽略。
      r = await run(<String, dynamic>{
        'code': 200,
        'err_resp': <String, dynamic>{'code': '0', 'msg': 'ok'},
        'data': <String, dynamic>{'x': 1},
      });
      expect(r.$2, isNull);

      // 能耗成功码为 200：code=0 视为业务失败。
      r = await run(<String, dynamic>{'code': 0, 'data': <String, dynamic>{'x': 1}});
      expect(r.$2, isNotNull);
      expect(r.$2!.kind, MgErrorKind.business);
      expect(r.$2!.code, '0');
      expect(r.$2!.httpStatus, 200);

      // code=500 → business，保留上游文案。
      r = await run(<String, dynamic>{'code': 500, 'msg': '系统繁忙'});
      expect(r.$2!.kind, MgErrorKind.business);
      expect(r.$2!.code, '500');
      expect(r.$2!.userMessage, '系统繁忙');

      // err_resp → business。
      r = await run(<String, dynamic>{
        'err_resp': <String, dynamic>{
          'code': '14751',
          'msg': '你无权使用车辆，请咨询车主或联系客服',
        },
      });
      expect(r.$2!.kind, MgErrorKind.business);
      expect(r.$2!.code, '14751');
      expect(r.$2!.userMessage, '你无权使用车辆，请咨询车主或联系客服');

      // 只有 resultCode/resultMsg（旧版字段）也识别失败。
      r = await run(<String, dynamic>{'resultCode': 500, 'resultMsg': '旧版失败'});
      expect(r.$2!.kind, MgErrorKind.business);
      expect(r.$2!.code, '500');
      expect(r.$2!.userMessage, '旧版失败');

      // 登录失效业务码 → auth。
      r = await run(<String, dynamic>{
        'err_resp': <String, dynamic>{'code': '14101', 'msg': '账号已失效，请重新登录'},
      });
      expect(r.$2!.kind, MgErrorKind.auth);
      expect(r.$2!.code, '14101');
      expect(r.$2!.userMessage, '登录已失效，请重新登录');

      r = await run(<String, dynamic>{'code': 401, 'msg': '登录已失效'});
      expect(r.$2!.kind, MgErrorKind.auth);
      expect(r.$2!.code, '401');
    });

    test('上游错误文案脱敏：VIN / 手机号不落原文，日志同样脱敏', () async {
      final logs = <String>[];
      final mock = MockClient((request) async => jsonResponse(<String, dynamic>{
            'code': 50001,
            'msg': '车辆 $kVin 手机 $kPhone 数据异常',
          }));
      final client = makeClient(mock, logger: logs.add);
      await expectLater(
        client.fetchEnergyConfig(testSession(), kVin),
        throwsA(
          isA<MgApiException>()
              .having((e) => e.kind, 'kind', MgErrorKind.business)
              .having((e) => e.code, 'code', '50001')
              .having(
                (e) => e.userMessage,
                'userMessage',
                allOf(
                  contains(maskVin(kVin)),
                  contains(maskPhone(kPhone)),
                  isNot(contains(kVin)),
                  isNot(contains(kPhone)),
                ),
              ),
        ),
      );
      final logText = logs.join('\n');
      expect(logs, isNotEmpty);
      expect(logText, isNot(contains(kVin)));
      expect(logText, isNot(contains(kPhone)));
      expect(logText, contains(maskVin(kVin)));
    });
  });

  // -------------------------------------------------------------------------
  // 错误映射
  // -------------------------------------------------------------------------
  group('错误映射', () {
    test('网络错误：ClientException / SocketException → network，可读提示且不泄露原始异常', () async {
      for (final error in <Object>[
        http.ClientException('Connection refused'),
        const SocketException('Network is unreachable'),
      ]) {
        final mock = MockClient((request) async => throw error);
        final client = makeClient(mock);
        await expectLater(
          client.fetchEnergyAccumulate(testSession(), kVin),
          throwsA(
            isA<MgApiException>()
                .having((e) => e.kind, 'kind', MgErrorKind.network)
                .having((e) => e.httpStatus, 'httpStatus', isNull)
                .having((e) => e.userMessage, 'userMessage', contains('网络'))
                .having(
                  (e) => e.toString(),
                  'toString',
                  isNot(contains('Connection refused')),
                ),
          ),
          reason: '$error',
        );
      }
    });

    test('超时：可注入 timeout → timeout，只请求一次（不重试）', () async {
      var calls = 0;
      final pending = Completer<http.Response>();
      final mock = MockClient((request) async {
        calls++;
        return pending.future;
      });
      final client = makeClient(
        mock,
        timeout: const Duration(milliseconds: 30),
      );
      await expectLater(
        client.fetchEnergyAccumulate(testSession(), kVin),
        throwsA(
          isA<MgApiException>()
              .having((e) => e.kind, 'kind', MgErrorKind.timeout)
              .having((e) => e.httpStatus, 'httpStatus', isNull)
              .having((e) => e.userMessage, 'userMessage', contains('超时')),
        ),
      );
      expect(calls, 1);
    });

    test('HTTP 状态映射：400/403/429 → business；404/302/5xx → protocol；408 → timeout；401 → auth', () async {
      final cases = <(int, http.Response Function(), MgErrorKind, String, String)>[
        (
          400,
          () => jsonResponse(<String, dynamic>{
                'err_resp': <String, dynamic>{'code': '40001', 'msg': '参数异常'},
              }, status: 400),
          MgErrorKind.business,
          '40001',
          '参数异常',
        ),
        (
          400,
          () => textResponse('', status: 400),
          MgErrorKind.business,
          '400',
          '请求参数有误（HTTP 400），请检查输入后重试',
        ),
        (
          403,
          () => jsonResponse(<String, dynamic>{'msg': '无权限'}, status: 403),
          MgErrorKind.business,
          '403',
          '无权限',
        ),
        (
          429,
          () => jsonResponse(<String, dynamic>{'msg': '太快了'}, status: 429),
          MgErrorKind.business,
          '429',
          '太快了',
        ),
        (
          404,
          () => textResponse('', status: 404),
          MgErrorKind.protocol,
          '404',
          '接口不存在（HTTP 404），应用可能需要更新',
        ),
        (
          302,
          () => textResponse('', status: 302),
          MgErrorKind.protocol,
          '302',
          '请求被重定向（HTTP 302），已停止访问',
        ),
        (
          500,
          () => jsonResponse(<String, dynamic>{'msg': '上游异常'}, status: 500),
          MgErrorKind.protocol,
          '500',
          '上游异常',
        ),
        (
          503,
          () => textResponse('', status: 503),
          MgErrorKind.protocol,
          '503',
          '服务暂时不可用（HTTP 503），请稍后重试',
        ),
        (
          408,
          () => textResponse('', status: 408),
          MgErrorKind.timeout,
          '408',
          '请求超时（HTTP 408），请稍后重试',
        ),
      ];
      for (final c in cases) {
        final mock = MockClient((request) async => c.$2());
        final client = makeClient(mock);
        await expectLater(
          client.fetchVehicleStatus(testSession(loginToken: ''), kVin),
          throwsA(
            isA<MgApiException>()
                .having((e) => e.kind, 'kind', c.$3)
                .having((e) => e.httpStatus, 'httpStatus', c.$1)
                .having((e) => e.code, 'code', c.$4)
                .having((e) => e.userMessage, 'userMessage', c.$5),
          ),
          reason: 'HTTP ${c.$1}',
        );
      }

      // HTTP 401：无 loginToken → 不刷新，直接 auth。
      var calls = 0;
      final mock401 = MockClient((request) async {
        calls++;
        return jsonResponse(<String, dynamic>{'msg': '未授权'}, status: 401);
      });
      final client401 = makeClient(mock401);
      await expectLater(
        client401.fetchVehicleStatus(testSession(loginToken: ''), kVin),
        throwsA(
          isA<MgApiException>()
              .having((e) => e.kind, 'kind', MgErrorKind.auth)
              .having((e) => e.httpStatus, 'httpStatus', 401)
              .having((e) => e.code, 'code', '401')
              .having((e) => e.userMessage, 'userMessage', '登录已失效，请重新登录'),
        ),
      );
      expect(calls, 1);
    });

    test('2xx 空响应 / 非 JSON / 非对象 → protocol', () async {
      final responses = <(http.Response, String)>[
        (textResponse('', status: 200), '服务端返回为空（HTTP 200）'),
        (textResponse('not-json'), '服务端响应格式异常（HTTP 200）'),
        (textResponse('[1,2,3]'), '服务端响应格式异常（HTTP 200）'),
        (textResponse('"text"'), '服务端响应格式异常（HTTP 200）'),
      ];
      for (final r in responses) {
        final mock = MockClient((request) async => r.$1);
        final client = makeClient(mock);
        await expectLater(
          client.fetchEnergyAccumulate(testSession(loginToken: ''), kVin),
          throwsA(
            isA<MgApiException>()
                .having((e) => e.kind, 'kind', MgErrorKind.protocol)
                .having((e) => e.httpStatus, 'httpStatus', 200)
                .having((e) => e.userMessage, 'userMessage', r.$2),
          ),
          reason: r.$2,
        );
      }
    });

    test('异常对象 toString 不泄露 cause 中的令牌/手机号', () async {
      final mock = MockClient((request) async => throw http.ClientException(
            'failed token=$kZoneToken phone=$kPhone',
          ));
      final client = makeClient(mock);
      try {
        await client.fetchEnergyAccumulate(testSession(), kVin);
        fail('should throw MgApiException');
      } on MgApiException catch (e) {
        expect(e.kind, MgErrorKind.network);
        expect(e.userMessage, isNot(contains(kZoneToken)));
        expect(e.userMessage, isNot(contains(kPhone)));
        expect(e.toString(), isNot(contains(kZoneToken)));
        expect(e.toString(), isNot(contains(kPhone)));
        expect(e.cause, isNotNull);
      }
    });
  });
}
