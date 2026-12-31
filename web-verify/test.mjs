// MG Go 本机网页验证台 · 离线测试（node --test web-verify/test.mjs）
// 全部使用本地 mock 上游 / 纯函数断言；不访问真实 MG 接口，不使用真实账号/VIN/令牌。

import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import { once } from 'node:events';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import {
  BANMA_CONFIG,
  BANMA_PATHS,
  LEGACY_MP_CONFIG,
  ZONE_PRESETS,
  ZONE_PATHS,
  parseCliArgs,
  resolveConfig,
  summarizeConfig,
  usageText,
} from './lib/config.mjs';
import {
  InputError,
  banmaSign,
  buildEnergySpec,
  buildExchangePayload,
  buildLoginPayload,
  buildVehicleImagePayload,
  encodeRfc3986,
  formEncode,
  makeZoneNonce,
  zoneSign,
} from './lib/protocol.mjs';
import { createUpstream, analyzeEnvelope } from './lib/upstream.mjs';
import { extractEnergy, extractStatus } from './lib/extract.mjs';
import {
  parseExchangeFields,
  parseLoginFields,
  parseVehicleImageUrl,
  parseVehicles,
} from './lib/parse.mjs';
import { maskTokenInfo, sanitizeRawResponseText, sanitizeValue } from './lib/redact.mjs';
import { createWebVerifyApp } from './server.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));

const DEVICE = '0123456789abcdef0123456789abcdef';
const VIN = 'LSJDEM07A0A000001';
const VIN2 = 'LSJDEM07A0A000002';
const LOGIN_TOKEN = 'login-token-demo-0123456789abcdef';
const SWAP_TOKEN = 'swap-token-demo-0123456789abcdef';
const ZONE_TOKEN = 'zone-token-demo-0123456789abcdef';
const SAIC_USER = '20000000000002';
const ZONE_USER = '30000000000003';
const USER_ID = '10000000000001';
const PHONE = '13800000707';
const PASSWORD = 'demo-pass';
const NICKNAME = '演示车主';
const NOW = new Date(2026, 11, 30, 17, 50, 0); // 本地时间 2026-12-30 17:50:00
const NOW_MS = NOW.getTime();
const FIXTURE_UUID = '00000000-0000-4000-8000-000000000000';
const IMAGE_PATH = `/app-mp/${BANMA_PATHS.vehicleImageResource}`;
// 演示用 OSS 链接：包含 32 位 hash 与签名参数（与真实资源包同形，非真实资源）。
const IMAGE_URL =
  'https://oss.example.invalid/carbody-img/0123456789abcdef0123456789abcdef.zip' +
  '?OSSAccessKeyId=demo&Expires=1799999999&Signature=demo-signature';

const STATIC_DIR = path.join(__dirname, 'public');
const PUBLIC_INDEX = fs.readFileSync(path.join(STATIC_DIR, 'index.html'), 'utf8');

// ---------------------------------------------------------------------------
// 测试辅助
// ---------------------------------------------------------------------------

async function listen(server) {
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  return server.address().port;
}

async function closeServer(server) {
  await new Promise((resolve) => {
    server.close(() => resolve());
    server.closeAllConnections?.();
  });
}

async function call(origin, pathname, { method = 'GET', body, headers = {} } = {}) {
  const opts = { method, headers: { ...headers } };
  if (method !== 'GET') {
    if (!('content-type' in opts.headers) && !('Content-Type' in opts.headers)) {
      opts.headers['content-type'] = 'application/json';
    }
    opts.body = body === undefined ? undefined : JSON.stringify(body);
  }
  const response = await fetch(`${origin}${pathname}`, opts);
  const text = await response.text();
  let json = null;
  try {
    json = JSON.parse(text);
  } catch {
    json = null;
  }
  return { status: response.status, json, text, headers: response.headers };
}

function rawHttp(port, { method = 'GET', pathname = '/', headers = {}, body = '' } = {}) {
  return new Promise((resolve, reject) => {
    const req = http.request(
      { host: '127.0.0.1', port, method, path: pathname, headers },
      (res) => {
        const chunks = [];
        res.on('data', (c) => chunks.push(c));
        res.on('end', () => resolve({ status: res.statusCode, text: Buffer.concat(chunks).toString('utf8'), headers: res.headers }));
      },
    );
    req.on('error', reject);
    if (body) req.write(body);
    req.end();
  });
}

function createMockUpstream() {
  const calls = [];
  const routes = new Map();
  const server = http.createServer(async (req, res) => {
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    const url = new URL(req.url || '/', 'http://127.0.0.1');
    const entry = {
      method: req.method,
      path: url.pathname,
      search: url.search,
      headers: req.headers,
      body: Buffer.concat(chunks).toString('utf8'),
    };
    calls.push(entry);
    const handler = routes.get(`${req.method} ${url.pathname}`);
    if (!handler) {
      res.writeHead(404, { 'content-type': 'application/json; charset=utf-8' });
      res.end(JSON.stringify({ code: 404, msg: 'mock route not found' }));
      return;
    }
    try {
      const out = await handler(entry);
      if (res.writableEnded || res.destroyed) return;
      const status = out?.status ?? 200;
      const body = out?.raw !== undefined ? out.raw : JSON.stringify(out?.body ?? {});
      res.writeHead(status, { 'content-type': 'application/json; charset=utf-8' });
      res.end(body);
    } catch (error) {
      if (!res.headersSent) {
        res.writeHead(500, { 'content-type': 'application/json; charset=utf-8' });
        res.end(JSON.stringify({ code: 500, msg: 'mock handler error' }));
      }
    }
  });
  return {
    server,
    calls,
    routes,
    base: null,
    setRoute(method, pathname, handler) {
      routes.set(`${method} ${pathname}`, handler);
    },
    async start() {
      const port = await listen(server);
      this.base = `http://127.0.0.1:${port}`;
      return this;
    },
    async stop() {
      await closeServer(server);
    },
  };
}

function formPayload(entry) {
  const dataText = new URLSearchParams(entry.body).get('data');
  assert.ok(dataText, 'form body 缺少 data 字段');
  return { dataText, payload: JSON.parse(dataText) };
}

function assertBanmaRequest(entry, relativePath) {
  const h = entry.headers;
  assert.equal(entry.method, 'POST');
  assert.equal(h['app-type'], 'mgapp');
  assert.equal(h['brandcode'], '2');
  assert.equal(h['appid'], 'MG');
  assert.match(String(h['content-type']), /application\/x-www-form-urlencoded/);
  assert.equal(h['timestamp'], String(NOW_MS));
  const { dataText, payload } = formPayload(entry);
  assert.equal(h['sign'], banmaSign({ path: relativePath, timestamp: h['timestamp'], data: dataText }), `${relativePath} Banma 签名不匹配`);
  return { dataText, payload };
}

function assertZoneRequest(entry, { appKey, appSecret, token, nonceLength = 16, vin = null }) {
  const h = entry.headers;
  assert.equal(h['x-timestamp'], String(NOW_MS));
  assert.equal(h['x-v'], '4.0.0');
  assert.equal(h['t-devicetype'], '2');
  assert.equal(h['t-devicename'], '1');
  assert.equal(h['x-source'], 'app');
  assert.equal(h['t-brand'], 'MG');
  assert.equal(h['t-channel'], 'APP');
  assert.equal(h['t-tenantcode'], 'R_Tenant');
  assert.equal(h['sdk-version-name'], '1.0.0');
  assert.equal(h['sdk-version-code'], '1382');
  assert.equal(h['t-usertype'], '2');
  assert.equal(h['t-platform'], 'Android');
  assert.equal(h['t-deviceid'], DEVICE);
  assert.equal(h['path'], entry.path);
  assert.equal(h['content-type'], 'application/json; charset=UTF-8');
  assert.equal(h['x-appkey'], appKey);
  assert.equal(h['x-token'], token);
  const nonce = h['x-nonce'];
  assert.ok(nonce.startsWith(String(NOW_MS)), 'nonce 应以 timestamp 开头');
  assert.equal(nonce.length, String(NOW_MS).length + nonceLength);
  assert.match(nonce.slice(String(NOW_MS).length), /^[a-z0-9]+$/);
  assert.equal(
    h['x-sign'],
    zoneSign({
      nonce,
      timestamp: h['x-timestamp'],
      method: entry.method,
      path: entry.path,
      appKey,
      appSecret,
    }),
    `${entry.method} ${entry.path} Zone 签名不匹配`,
  );
  if (vin) assert.equal(h['vin'], vin);
  else assert.equal(h['vin'], undefined);
}

function loginOkBody({
  token = LOGIN_TOKEN,
  userId = USER_ID,
  phone = PHONE,
} = {}) {
  return {
    req_id: 'req-login',
    data: {
      loginData: {
        token,
        user_id: userId,
        mobile: phone,
        nick_name: NICKNAME,
        expiry_time: 1799999999000,
      },
    },
  };
}

function exchangeOkBody({
  swapToken = SWAP_TOKEN,
  saicUserId = SAIC_USER,
  zoneAccessToken = ZONE_TOKEN,
  zoneUserId = ZONE_USER,
} = {}) {
  return {
    req_id: 'req-exchange',
    data: { swapToken, saicUserId, zoneAccessToken, zoneUserId },
  };
}

const SUMMARY_BODY = {
  vin: VIN,
  code: 'NHSJ',
  mm: '202612',
  pt: '2026-12-30T17:50:00',
};

function installHappyRoutes(mock, {
  appKey = ZONE_PRESETS.mg_app.appKey,
  appSecret = ZONE_PRESETS.mg_app.appSecret,
  nonceLength = 16,
  tokenStyle = 'raw',
} = {}) {
  const zoneToken = tokenStyle === 'bearer' ? `Bearer ${ZONE_TOKEN}` : ZONE_TOKEN;
  mock.setRoute('POST', '/app-mp/user/1.0/loginV2', async (entry) => {
    const { payload } = assertBanmaRequest(entry, BANMA_PATHS.loginV2);
    assert.equal(entry.headers['x-client-id'], 'App');
    assert.equal(entry.headers['uuid'], DEVICE);
    assert.equal(payload.mobile, PHONE);
    assert.equal(payload.mobilePhone, undefined);
    assert.equal(payload.password, PASSWORD);
    assert.equal(payload.brandCode, '2');
    assert.equal(payload.appType, 'MG');
    assert.equal(payload.deviceId, DEVICE);
    assert.ok(String(payload.nonce).startsWith(BANMA_CONFIG.privateKey));
    return { body: loginOkBody() };
  });
  mock.setRoute('POST', '/app-mp/user/1.1/getOutSideServiceToken', async (entry) => {
    const { payload } = assertBanmaRequest(entry, BANMA_PATHS.outsideServiceToken);
    assert.deepEqual(payload.types, [1, 2]);
    assert.equal(payload.deviceId, DEVICE);
    assert.equal(payload.token, LOGIN_TOKEN);
    assert.equal(payload.brandCode, '2');
    assert.ok(String(payload.nonce).startsWith(BANMA_CONFIG.privateKey));
    return { body: exchangeOkBody() };
  });
  mock.setRoute('POST', '/app-mp/user/2.0/findBoundVehicleList', async (entry) => {
    const { payload } = assertBanmaRequest(entry, BANMA_PATHS.findBoundVehicleList);
    assert.equal(entry.headers.token, SWAP_TOKEN);
    assert.equal(entry.headers.userid, SAIC_USER);
    assert.deepEqual(Object.keys(payload), ['nonce']);
    return { body: { resultCode: 0, resultMsg: 'success', data: { result: [] } } };
  });
  mock.setRoute('POST', ZONE_PATHS.currentVehicle, async (entry) => {
    assertZoneRequest(entry, { appKey, appSecret, token: zoneToken, nonceLength });
    return {
      body: {
        code: 200,
        msg: 'success',
        data: [
          { vin: VIN, modelName: 'MG07 620 长续航版', plateNumber: '沪A·D0707', relation: '2' },
        ],
      },
    };
  });
  mock.setRoute('POST', ZONE_PATHS.vehicleStatus, async (entry) => {
    assertZoneRequest(entry, { appKey, appSecret, token: zoneToken, nonceLength, vin: VIN });
    assert.deepEqual(JSON.parse(entry.body), { vin: VIN });
    return {
      body: {
        code: '200',
        msg: 'success',
        data: {
          vehicle_value: {
            battery_pack_prc: 596,
            driving_range: '520',
            odometer: '12345.6',
            front_left_tyre_pressure: 250,
            front_right_tyre_pressure: '2.5',
            rear_left_tyre_pressure: 240,
            rear_right_tyre_pressure: 245,
            exterior_temp: '12',
            interior_temp: 21,
            charge_status: 1009,
            power_mode: 0,
          },
          vehicle_state: {
            lock: 'locked',
            door: 'closed',
            window: 'closed',
            boot: 'closed',
            can_bus: 1,
            charge: 'uncharged',
            climate: 'off',
          },
          update_time: 1798631400000,
        },
      },
    };
  });
  mock.setRoute('GET', `${ZONE_PATHS.energyConfigPrefix}/NHSJ/${VIN}`, async (entry) => {
    assertZoneRequest(entry, { appKey, appSecret, token: zoneToken, nonceLength });
    return { body: { code: 200, data: { energyType: '0', isAiSmartDriving: true, dataSource: '1' } } };
  });
  mock.setRoute('GET', `${ZONE_PATHS.energyAccumulatePrefix}/${VIN}`, async (entry) => {
    assertZoneRequest(entry, { appKey, appSecret, token: zoneToken, nonceLength });
    return {
      body: {
        code: 200,
        data: {
          totalDistanceKm: '12345.6',
          totalEnergyKwh: '2000.5',
          totalChargeKwh: '1500',
          ecPer100kmAvg: '15.1',
          updateTime: 1798631400000,
        },
      },
    };
  });
  mock.setRoute('POST', ZONE_PATHS.energySummary, async (entry) => {
    assertZoneRequest(entry, { appKey, appSecret, token: zoneToken, nonceLength });
    return {
      body: {
        code: 200,
        data: {
          sumMileage: '876.5',
          sumElc: '132.3',
          chargeMonth: '100',
          ecPer100kmAvg: '15.1',
          commSpeed: '32',
          maxSpeed: '118',
          rapAccelsCnt: 3,
          rapDecelsCnt: 2,
          rapTurnsCnt: 1,
          activeDays: 20,
          chargeCount: 3,
          aiDrivingKm: '300',
        },
      },
    };
  });
  mock.setRoute('POST', ZONE_PATHS.energyTrend, async (entry) => {
    assertZoneRequest(entry, { appKey, appSecret, token: zoneToken, nonceLength });
    return {
      body: {
        code: 200,
        data: {
          dayInfo: [
            { pt: '20261202', sumElc: '10', sumMileage: '60' },
            { pt: '20261201', sumElc: '12', sumMileage: '80' },
          ],
        },
      },
    };
  });
  mock.setRoute('POST', ZONE_PATHS.drivingBehavior, async (entry) => {
    assertZoneRequest(entry, { appKey, appSecret, token: zoneToken, nonceLength });
    return {
      body: {
        code: 200,
        data: {
          mileage: '876.5',
          commSpeed: '32',
          maxSpeed: '118',
          rapAccelsCnt: 3,
          rapDecelsCnt: 2,
          rapTurnsCnt: 1,
          overspeedCount: 0,
          aiDrivingKm: '300',
          aiDrivingRatio: '0.34',
          sumElc: '132.3',
        },
      },
    };
  });
  mock.setRoute('POST', ZONE_PATHS.chargingBehavior, async (entry) => {
    assertZoneRequest(entry, { appKey, appSecret, token: zoneToken, nonceLength });
    return {
      body: {
        code: 200,
        data: {
          chargeCount: 3,
          chargeMonth: '100',
          fastChargeCount: 1,
          slowChargeCount: 2,
          chargeDays: 2,
          avgPowerKw: '7',
          maxPowerKw: '11',
        },
      },
    };
  });
}

// 旧版 mp 车图资源请求断言：GET + query data + 参考实现的客户端头（无 sign / 无 Zone 头）。
function assertVehicleImageRequest(entry, { userid = SAIC_USER } = {}) {
  const h = entry.headers;
  assert.equal(entry.method, 'GET');
  assert.equal(entry.path, IMAGE_PATH);
  const query = new URLSearchParams(entry.search);
  assert.deepEqual([...query.keys()], ['data'], 'query 只能有 data 参数');
  const payload = JSON.parse(query.get('data'));
  assert.deepEqual(payload, {
    vin: VIN,
    ostype: 'IOS',
    appVersion: '2.0',
    appId: 'MG',
    timestamp: String(NOW_MS),
    token: SWAP_TOKEN,
  });
  // query 仅 data 一个参数，且为 RFC3986 百分号编码（与 App 的 Uri.encodeComponent 对齐）。
  assert.equal(entry.search, `?data=${encodeRfc3986(JSON.stringify(payload))}`);
  assert.equal(entry.body, '');
  assert.equal(h['content-type'], 'application/x-www-form-urlencoded');
  assert.equal(h.accept, 'application/json');
  assert.equal(h.token, SWAP_TOKEN);
  if (userid !== null) assert.equal(h.userid, userid);
  assert.equal(h.brandcode, '2');
  assert.equal(h.appid, 'MG');
  assert.equal(h['app-type'], 'mgapp');
  assert.equal(h.versioncode, '2.2.9');
  assert.equal(h.channelid, 'MG');
  assert.equal(h.os, 'iOS');
  assert.equal(h.osversion, '18.0');
  assert.equal(h.model, 'ehs');
  assert.equal(h['accept-language'], 'zh-cn');
  assert.equal(h.timestamp, String(NOW_MS));
  assert.equal(h['x-client-id'], 'App');
  assert.equal(h.uuid, DEVICE);
  assert.equal(h['user-agent'], LEGACY_MP_CONFIG.userAgent);
  // 参考实现不带 sign，也不能混入 Zone 头。
  assert.equal(h.sign, undefined);
  assert.equal(h['x-sign'], undefined);
  assert.equal(h['x-token'], undefined);
  assert.equal(h['t-brand'], undefined);
  return payload;
}

function installVehicleImageRoute(mock, handler = null) {
  mock.setRoute('GET', IMAGE_PATH, async (entry) => {
    assertVehicleImageRequest(entry);
    if (handler) return handler(entry);
    return { body: imageOkBody() };
  });
}

function imageOkBody(url = IMAGE_URL) {
  return { resultCode: 0, resultMsg: 'success', data: { url } };
}

async function startApp(mock, {
  env = {},
  overrides = {},
  now = NOW,
  timeoutMs = 3000,
  upstreamOptions = {},
} = {}) {
  const config = resolveConfig({
    env: {
      MG_DEVICE_ID: DEVICE,
      MG_ZONE_PRESET: 'mg_app',
      MG_ZONE_TOKEN_STYLE: 'raw',
      ...env,
    },
    overrides,
  });
  const fixedNow = now instanceof Date ? now : new Date(now);
  const app = createWebVerifyApp({
    config,
    now: () => new Date(fixedNow.getTime()),
    upstreamOptions: {
      baseUrls: { banmaApi: mock.base, legacyMp: mock.base, zone: mock.base },
      allowInsecureUpstream: true,
      timeoutMs,
      ...upstreamOptions,
    },
  });
  const server = http.createServer(app.handler);
  const port = await listen(server);
  return {
    app,
    server,
    port,
    origin: `http://127.0.0.1:${port}`,
    async stop() {
      await closeServer(server);
    },
  };
}

async function fullLoginToVehicles(origin) {
  const login = await call(origin, '/api/login', {
    method: 'POST',
    body: { phone: PHONE, password: PASSWORD, variant: 'default', allowLiveLogin: true },
  });
  assert.equal(login.status, 200);
  assert.equal(login.json.ok, true, JSON.stringify(login.json));
  const exchange = await call(origin, '/api/exchange', { method: 'POST', body: { variant: 'default' } });
  assert.equal(exchange.status, 200);
  assert.equal(exchange.json.ok, true, JSON.stringify(exchange.json));
  const vehicles = await call(origin, '/api/vehicles', { method: 'POST', body: {} });
  assert.equal(vehicles.status, 200);
  assert.equal(vehicles.json.ok, true, JSON.stringify(vehicles.json));
  return { login, exchange, vehicles };
}

function assertNoSecrets(text, secrets) {
  for (const secret of secrets) {
    assert.ok(!text.includes(secret), `响应/日志泄露敏感值：${secret}`);
  }
}

// ---------------------------------------------------------------------------
// 1. 签名固定向量
// ---------------------------------------------------------------------------

test('Banma 签名固定向量：相对 path + Base64URL 无填充；路径归一化', () => {
  assert.equal(
    banmaSign({ path: 'vp/1.1/requestLock', timestamp: '1700000000000', data: '{"nonce":"93721c4c-abc"}' }),
    'x31oo7GRibKen8cfsdAb91gwLXTk8n2y-c0Eaaj3O-c',
  );
  assert.equal(
    banmaSign({ path: '/app-mp/vp/1.1/requestLock', timestamp: '1700000000000', data: '{"nonce":"93721c4c-abc"}' }),
    'x31oo7GRibKen8cfsdAb91gwLXTk8n2y-c0Eaaj3O-c',
  );
  const nonce = `${BANMA_CONFIG.privateKey}${FIXTURE_UUID}`;
  const payload = buildLoginPayload({
    variant: 'default',
    phone: PHONE,
    password: PASSWORD,
    deviceId: DEVICE,
    nonce,
  });
  assert.equal(
    banmaSign({ path: 'user/1.0/loginV2', timestamp: '1700000000000', data: JSON.stringify(payload) }),
    'lBAAA37cruh9QjJPnMjpZdCbGpPwda_PY2DvF2ZO6t8',
  );
  const exchange = buildExchangePayload({ loginToken: 'login-token-demo', deviceId: DEVICE, nonce });
  assert.equal(
    banmaSign({ path: 'user/1.1/getOutSideServiceToken', timestamp: '1700000000000', data: JSON.stringify(exchange) }),
    'DBNv78J6Lt2BFeckudpTafYHk8CM2VJhv8apvQ56v0k',
  );
  const encoded = formEncode('{"a":"x y+&="}');
  assert.equal(new URLSearchParams(encoded).get('data'), '{"a":"x y+&="}');
  assert.ok(!banmaSign({ path: 'user/1.0/loginV2', timestamp: '1', data: '{}' }).includes('='));
});

test('Zone 签名固定向量：MG_APP（默认）与 MG Live；nonce 16/20 位规则', () => {
  const app = ZONE_PRESETS.mg_app;
  const live = ZONE_PRESETS.mg_live;
  assert.equal(
    zoneSign({
      nonce: '1700000000000abcdefghijklmnop',
      timestamp: '1700000000000',
      method: 'POST',
      path: '/car/api/app/currentVehicle',
      appKey: app.appKey,
      appSecret: app.appSecret,
    }),
    'g4PFDItQMskVdofOf/u35OXqXe/9JbGVeIUFMZvoOI8=',
  );
  assert.equal(
    zoneSign({
      nonce: '1700000000000abcdefghij0123456789',
      timestamp: '1700000000000',
      method: 'POST',
      path: '/car/api/app/currentVehicle',
      appKey: live.appKey,
      appSecret: live.appSecret,
    }),
    'SQWMvsxd7dIfcAkr2S0uQOvhin9HEHmiWg0VOCeapAk=',
  );
  assert.equal(
    zoneSign({
      nonce: '1755000000000a1b2c3d4e5f6g7h8',
      timestamp: '1755000000000',
      method: 'GET',
      path: '/cid/dict-mode-config/find-config-By-function-code-vin/NHSJ/LSJDEM07A0A000001',
      appKey: app.appKey,
      appSecret: app.appSecret,
    }),
    '9mDOsLiV8ZSxzG1XndIJsNF+PyWltRsSd2YDZdK+2EQ=',
  );
  assert.equal(
    zoneSign({
      nonce: '1755000000000a1b2c3d4e5f6g7h8',
      timestamp: '1755000000000',
      method: 'POST',
      path: '/cid/charging-behavior-analysis/query',
      appKey: app.appKey,
      appSecret: app.appSecret,
    }),
    'ZpMbi9XHSj2l4TkLXqD7HBLJjGV/fLpgcsGgpoIgavc=',
  );
  const nonce16 = makeZoneNonce('1700000000000', 16, () => 0);
  assert.equal(nonce16, '1700000000000aaaaaaaaaaaaaaaa');
  assert.equal(nonce16.length, 29);
  const nonce20 = makeZoneNonce('1700000000000', 20, () => 0);
  assert.equal(nonce20.length, 33);
  // 越界长度夹在 16~20。
  assert.equal(makeZoneNonce('1', 1, () => 0).length, 1 + 16);
  assert.equal(makeZoneNonce('1', 99, () => 0).length, 1 + 20);
});

// ---------------------------------------------------------------------------
// 2. 载荷构造（mobile 关键修复 + 变体 + 自定义模板）
// ---------------------------------------------------------------------------

test('默认登录体使用 mobile（不是 mobilePhone）；nonce 自动追加；兼容候选字段齐全', () => {
  const nonce = `${BANMA_CONFIG.privateKey}${FIXTURE_UUID}`;
  const payload = buildLoginPayload({
    variant: 'default',
    phone: ' 13800000707 ',
    password: PASSWORD,
    deviceId: DEVICE,
    nonce,
  });
  assert.deepEqual(Object.keys(payload), [
    'mobile',
    'password',
    'brandCode',
    'appType',
    'deviceId',
    'platformType',
    'appVersion',
    'nonce',
  ]);
  assert.equal(payload.mobile, '13800000707');
  assert.equal(payload.mobilePhone, undefined);
  assert.equal(payload.brandCode, '2');
  assert.equal(payload.appType, 'MG');
  assert.equal(payload.deviceId, DEVICE);
  assert.equal(payload.platformType, 'android');
  assert.equal(payload.appVersion, '2.3.1');
  assert.equal(payload.nonce, nonce);

  const auto = buildLoginPayload({ phone: PHONE, password: PASSWORD, deviceId: DEVICE });
  assert.ok(auto.nonce.startsWith(BANMA_CONFIG.privateKey));
  assert.equal(auto.nonce.slice(BANMA_CONFIG.privateKey.length).length, 36);

  const compat = buildLoginPayload({
    variant: 'compat',
    phone: PHONE,
    password: PASSWORD,
    deviceId: DEVICE,
    nonce,
  });
  for (const key of ['account', 'mobilePhone', 'mobile', 'phone', 'userName', 'loginName']) {
    assert.equal(compat[key], PHONE, `compat.${key}`);
  }
  for (const key of ['password', 'passwd', 'pwd']) {
    assert.equal(compat[key], PASSWORD, `compat.${key}`);
  }
  assert.equal(compat.nonce, nonce);
  assert.equal(compat.mobilePhone, PHONE);
  assert.throws(() => buildLoginPayload({ variant: 'unknown', phone: PHONE, password: PASSWORD, deviceId: DEVICE }));
  assert.throws(() => buildLoginPayload({ phone: '', password: PASSWORD, deviceId: DEVICE }));
});

test('自定义登录模板：占位符替换/转义、缺失 nonce 自动追加、非法模板报错', () => {
  const nonce = 'NONCE-FIXED';
  const custom = buildLoginPayload({
    variant: 'custom',
    customJson:
      '{"mobile":"{{phone}}","password":"{{password}}","deviceId":"{{deviceId}}","nonce":"{{nonce}}","note":"a\\"b"}',
    phone: PHONE,
    password: 'p"a\\s\ns',
    deviceId: DEVICE,
    nonce,
  });
  assert.deepEqual(custom, {
    mobile: PHONE,
    password: 'p"a\\s\ns',
    deviceId: DEVICE,
    nonce,
    note: 'a"b',
  });

  // 模板未包含 nonce：自动追加到末尾。
  const appended = buildLoginPayload({
    variant: 'custom',
    customJson: '{"mobile":"{{phone}}","password":"{{password}}"}',
    phone: PHONE,
    password: PASSWORD,
    deviceId: DEVICE,
    nonce,
  });
  assert.equal(appended.nonce, nonce);
  assert.equal(appended.mobile, PHONE);

  // 非对象 / 非法 JSON / 未知占位符 / 空模板。
  assert.throws(() => buildLoginPayload({ variant: 'custom', customJson: '[1,2]', phone: PHONE, password: PASSWORD, deviceId: DEVICE, nonce }));
  assert.throws(() => buildLoginPayload({ variant: 'custom', customJson: '{bad}', phone: PHONE, password: PASSWORD, deviceId: DEVICE, nonce }));
  assert.throws(() => buildLoginPayload({ variant: 'custom', customJson: '{"mobile":"{{oops}}"}', phone: PHONE, password: PASSWORD, deviceId: DEVICE, nonce }));
  assert.throws(() => buildLoginPayload({ variant: 'custom', customJson: '   ', phone: PHONE, password: PASSWORD, deviceId: DEVICE, nonce }));
});

test('令牌交换载荷：默认 types/deviceId/token/brandCode/nonce；自定义模板支持 loginToken 占位符', () => {
  const nonce = 'NONCE-FIXED';
  const payload = buildExchangePayload({
    variant: 'default',
    loginToken: LOGIN_TOKEN,
    deviceId: DEVICE,
    nonce,
  });
  assert.deepEqual(payload, {
    types: [1, 2],
    deviceId: DEVICE,
    token: LOGIN_TOKEN,
    brandCode: '2',
    nonce,
  });
  const custom = buildExchangePayload({
    variant: 'custom',
    customJson: '{"device":"{{deviceId}}","token":"{{loginToken}}"}',
    loginToken: LOGIN_TOKEN,
    deviceId: DEVICE,
    nonce,
  });
  assert.deepEqual(custom, { device: DEVICE, token: LOGIN_TOKEN, nonce });
  assert.throws(() =>
    buildExchangePayload({ variant: 'custom', customJson: '{"token":"{{password}}"}', loginToken: LOGIN_TOKEN, deviceId: DEVICE, nonce }),
  );
  assert.throws(() => buildExchangePayload({ loginToken: '', deviceId: DEVICE, nonce }));
});

// ---------------------------------------------------------------------------
// 3. 配置 / 摘要
// ---------------------------------------------------------------------------

test('配置默认 MG_APP + raw；--env/env 覆盖；摘要不含密钥', () => {
  const def = resolveConfig({ env: { MG_DEVICE_ID: DEVICE } });
  assert.equal(def.presetKey, 'mg_app');
  assert.equal(def.presetName, 'MG_APP');
  assert.equal(def.tokenStyle, 'raw');
  assert.equal(def.nonceLength, 16);
  assert.equal(def.port, 8791);
  assert.equal(def.host, '127.0.0.1');
  assert.equal(def.timeoutMs, 20000);
  assert.equal(def.appKey, ZONE_PRESETS.mg_app.appKey);
  assert.equal(def.appSecret, ZONE_PRESETS.mg_app.appSecret);

  const live = resolveConfig({
    env: { MG_DEVICE_ID: DEVICE, MG_ZONE_PRESET: 'mg_live', MG_ZONE_TOKEN_STYLE: 'bearer' },
  });
  assert.equal(live.presetKey, 'mg_live');
  assert.equal(live.nonceLength, 20);
  assert.equal(live.tokenStyle, 'bearer');
  assert.equal(live.appKey, ZONE_PRESETS.mg_live.appKey);

  const custom = resolveConfig({
    env: { MG_DEVICE_ID: DEVICE },
    overrides: {
      MG_ZONE_APP_KEY: 'a'.repeat(32),
      MG_ZONE_APP_SECRET: 'b'.repeat(32),
      MG_ZONE_TOKEN_STYLE: 'raw',
      PORT: '9001',
    },
  });
  assert.equal(custom.appKey, 'a'.repeat(32));
  assert.equal(custom.appSecret, 'b'.repeat(32));
  assert.equal(custom.port, 9001);
  assert.throws(() => resolveConfig({ env: { MG_ZONE_PRESET: 'nope' } }));
  assert.throws(() => resolveConfig({ env: { MG_ZONE_TOKEN_STYLE: 'nope' } }));
  assert.throws(() => resolveConfig({ env: { PORT: 'abc' } }));

  const summary = summarizeConfig(def);
  const text = JSON.stringify(summary);
  assertNoSecrets(text, [def.appKey, def.appSecret, BANMA_CONFIG.privateKey]);
  assert.equal(summary.zonePreset, 'MG_APP');
  assert.equal(summary.tokenStyle, 'raw');
  assert.equal(summary.appKeyMasked.length < def.appKey.length, true);
  assert.equal(summary.appSecret.configured, true);
  assert.equal(summary.appSecret.length, 32);

  const cli = parseCliArgs([
    '--env',
    'MG_ZONE_PRESET=mg_live',
    '--env=MG_ZONE_TOKEN_STYLE=bearer',
    '--port',
    '9000',
    '--device-id',
    'abcdefgh12345678',
  ]);
  assert.equal(cli.help, false);
  assert.deepEqual(cli.overrides, {
    MG_ZONE_PRESET: 'mg_live',
    MG_ZONE_TOKEN_STYLE: 'bearer',
    PORT: '9000',
    MG_DEVICE_ID: 'abcdefgh12345678',
  });
  assert.throws(() => parseCliArgs(['--env', 'BAD-KEY=1']));
  assert.throws(() => parseCliArgs(['--env', 'UNKNOWN_KEY=1']));
  assert.throws(() => parseCliArgs(['--nope']));
  assert.equal(parseCliArgs(['--help']).help, true);
  assertNoSecrets(usageText(), [ZONE_PRESETS.mg_app.appSecret, ZONE_PRESETS.mg_live.appSecret, BANMA_CONFIG.privateKey]);
});

// ---------------------------------------------------------------------------
// 4. 脱敏 / 解析 / 提取 / envelope
// ---------------------------------------------------------------------------

test('脱敏：token/密码/sign/cookie 隐藏；VIN/手机号/车牌/昵称部分遮罩；tokenInfo 仅长度+前缀', () => {
  const secret = 'super-secret-token-value-123456';
  const raw = {
    code: 200,
    data: {
      loginToken: secret,
      swapToken: secret,
      zoneAccessToken: secret,
      password: 'pw-secret-value',
      passwd: 'pw-secret-value',
      pwd: 'pw-secret-value',
      sign: 'signature-value',
      'x-sign': 'signature-value',
      cookie: 'c=1',
      authorization: 'Bearer abc',
      userId: '10000000000001',
      saicUserId: '20000000000002',
      mobile: PHONE,
      phoneNumber: PHONE,
      vin: VIN,
      plateNumber: '沪A·D0707',
      nick_name: NICKNAME,
      note: `手机 ${PHONE} 车辆 ${VIN} Bearer ${secret}`,
      nested: { zoneAccessToken: secret, list: [{ mobile: PHONE }] },
    },
  };
  const safe = sanitizeValue(raw);
  const text = JSON.stringify(safe);
  assertNoSecrets(text, [secret, PHONE, VIN, '沪A·D0707', NICKNAME, 'pw-secret-value', 'signature-value', 'c=1', 'Bearer abc']);
  assert.equal(safe.data.loginToken, '[已隐藏]');
  assert.equal(safe.data.zoneAccessToken, '[已隐藏]');
  assert.equal(safe.data.password, '[已隐藏]');
  assert.equal(safe.data.sign, '[已隐藏]');
  assert.equal(safe.data.userId, '[已隐藏]');
  assert.equal(safe.data.mobile, '138****0707');
  assert.equal(safe.data.vin, 'LSJ******0001');
  assert.match(safe.data.plateNumber, /^沪A\*+$/);
  assert.equal(safe.data.nested.zoneAccessToken, '[已隐藏]');
  assert.equal(safe.data.nested.list[0].mobile, '138****0707');
  assert.ok(safe.data.note.includes('138****0707'));
  assert.ok(safe.data.note.includes('LSJ******0001'));
  assert.ok(!safe.data.note.includes(PHONE));

  const info = maskTokenInfo(secret);
  assert.deepEqual(info, { present: true, length: secret.length, prefix: `${secret.slice(0, 4)}…` });
  assert.ok(!JSON.stringify(info).includes(secret));
  assert.deepEqual(maskTokenInfo(''), { present: false, length: 0, prefix: '' });

  const rawText = sanitizeRawResponseText(
    `not-json token=hunter2 password=pw-secret-value mobile=${PHONE} vin=${VIN} Authorization: Bearer ${secret}`,
  );
  assert.equal(rawText.isJson, false);
  assertNoSecrets(rawText.text, [secret, PHONE, VIN, 'hunter2', 'pw-secret-value']);
  const jsonText = sanitizeRawResponseText(JSON.stringify(raw));
  assert.equal(jsonText.isJson, true);
  assertNoSecrets(jsonText.text, [secret, PHONE, VIN, NICKNAME]);
});

test('响应解析：登录/交换多形态、JWT exp、车辆多形态', () => {
  const jwtPayload = Buffer.from(JSON.stringify({ exp: 1799999999 })).toString('base64url');
  const jwt = `eyJhbGciOiJub25lIn0.${jwtPayload}.sig`;
  const login = parseLoginFields({ data: { loginData: { token: jwt, user_id: 123, mobile: PHONE, nick_name: NICKNAME } } });
  assert.equal(login.loginToken, jwt);
  assert.equal(login.userId, '123');
  assert.equal(login.phone, PHONE);
  assert.equal(login.nickname, NICKNAME);
  assert.equal(login.expiresAt.getTime(), 1799999999000);

  assert.equal(parseLoginFields({ data: { token: 't', userId: 'u' } }).loginToken, 't');
  assert.equal(parseLoginFields({ data: { result: { token: 't', userId: 'u' } } }).loginToken, 't');
  assert.equal(parseLoginFields(null).loginToken, '');

  const exchange = parseExchangeFields({
    data: {
      result: {
        swap_token: 'swap-1',
        saic_user_id: 20002,
        zone_access_token: 'zone-1',
        zone_user_id: 30003,
      },
      user_id: '999',
    },
  });
  assert.equal(exchange.swapToken, 'swap-1');
  assert.equal(exchange.saicUserId, '20002');
  assert.equal(exchange.zoneAccessToken, 'zone-1');
  assert.equal(exchange.zoneUserId, '30003');
  assert.equal(exchange.userId, '999');
  assert.equal(parseExchangeFields({ data: { zone: { accessToken: 'zone-nested' }, userId: '5' } }).zoneAccessToken, 'zone-nested');
  assert.equal(parseExchangeFields({ data: { swapToken: 's' } }).saicUserId, '');

  const vehicle = { vin: VIN, modelName: 'MG07 620 长续航版', plateNumber: '沪A·D0707', relation: '2' };
  const shapes = [
    [vehicle],
    vehicle,
    { result: { list: [vehicle] } },
    { list: [vehicle] },
    { data: { list: [vehicle] } },
  ];
  for (const data of shapes) {
    const vehicles = parseVehicles({ code: 200, data }, 'zone');
    assert.equal(vehicles.length, 1);
    assert.equal(vehicles[0].vin, VIN);
    assert.equal(vehicles[0].source, 'zone');
  }
  const legacy = parseVehicles(
    { resultCode: 0, data: { result: [{ vin: VIN2, model_name: 'MG07 540 标准版', vehicle_no: '沪A·D0708', relation: 2 }] } },
    'legacy',
  );
  assert.equal(legacy[0].vin, VIN2);
  assert.equal(legacy[0].modelName, 'MG07 540 标准版');
  assert.equal(legacy[0].plateNumber, '沪A·D0708');
  assert.equal(legacy[0].relation, '2');
  // 去重 + 过滤空 VIN
  assert.equal(parseVehicles({ data: [vehicle, vehicle, { modelName: 'no-vin' }] }, 'zone').length, 1);
});

test('envelope 成功判定：Banma 0/200 + err_resp；Zone code==200；无 code 宽容', () => {
  assert.equal(analyzeEnvelope('banma', { code: 200, data: {} }).ok, true);
  assert.equal(analyzeEnvelope('banma', { resultCode: 0, data: {} }).ok, true);
  assert.equal(analyzeEnvelope('banma', { err_resp: { code: '14101', msg: '账号已失效' } }).kind, 'auth');
  assert.equal(analyzeEnvelope('banma', { err_resp: { code: '14034', msg: '手机号为空' } }).kind, 'business');
  assert.equal(analyzeEnvelope('banma', { err_resp: { code: '0', msg: 'ok' }, code: 200, data: {} }).ok, true);
  assert.equal(analyzeEnvelope('banma', { data: { loginResult: false, code: '21102' } }).ok, false);
  assert.equal(analyzeEnvelope('zone', { code: 200, data: {} }).ok, true);
  assert.equal(analyzeEnvelope('zone', { code: '200', data: {} }).ok, true);
  assert.equal(analyzeEnvelope('zone', { resultCode: 0, data: {} }).ok, true);
  assert.equal(analyzeEnvelope('zone', { data: {} }).ok, true);
  const zero = analyzeEnvelope('zone', { code: 0, data: {} });
  assert.equal(zero.ok, false);
  assert.equal(zero.kind, 'business');
  const code500 = analyzeEnvelope('zone', { code: 500, msg: '系统繁忙' });
  assert.equal(code500.ok, false);
  assert.equal(code500.code, '500');
  assert.equal(code500.message, '系统繁忙');
  const authErr = analyzeEnvelope('zone', { err_resp: { code: '14101', msg: '账号已失效，请重新登录' } });
  assert.equal(authErr.kind, 'auth');
  assert.equal(authErr.message, '登录已失效，请重新登录');
  assert.equal(analyzeEnvelope('zone', null).kind, 'protocol');
});

test('车况/能耗提取：主要字段可识别，缺失不编造', () => {
  const status = extractStatus({
    code: 200,
    data: {
      vehicle_value: {
        battery_pack_prc: 596,
        driving_range: '520',
        odometer: '12345.6',
        front_left_tyre_pressure: 250,
        front_right_tyre_pressure: '2.5',
        rear_left_tyre_pressure: 240,
        rear_right_tyre_pressure: 245,
        exterior_temp: '12',
        interior_temp: 21,
        charge_status: 1009,
        power_mode: 0,
      },
      vehicle_state: {
        lock: 'locked',
        door: 'closed',
        window: 'closed',
        boot: 'closed',
        can_bus: 1,
        charge: 'uncharged',
        climate: 'off',
      },
      update_time: 1798631400000,
    },
  });
  assert.equal(status.hasData, true);
  assert.equal(status.values.batteryPercent, 59.6);
  assert.equal(status.values.rangeKm, 520);
  assert.equal(status.values.odometerKm, 12345.6);
  assert.deepEqual(status.values.tires, {
    frontLeftBar: 2.5,
    frontRightBar: 2.5,
    rearLeftBar: 2.4,
    rearRightBar: 2.45,
  });
  assert.equal(status.values.isLocked, true);
  assert.equal(status.values.doorsClosed, true);
  assert.equal(status.values.windowsClosed, true);
  assert.equal(status.values.trunkClosed, true);
  assert.equal(status.values.isOnline, true);
  assert.equal(status.values.isCharging, false);
  assert.equal(status.values.acOn, false);
  assert.equal(status.values.chargeStateRaw, '1009');
  assert.equal(status.values.powerModeRaw, '0');
  assert.match(status.values.updatedAt, /^\d{4}-\d{2}-\d{2}T/);

  const emptyStatus = extractStatus({ code: 200, data: { isHasData: 0 } });
  assert.equal(emptyStatus.hasData, false);
  assert.deepEqual(emptyStatus.values, {});

  const summary = extractEnergy('summary', {
    code: 200,
    data: { sumMileage: '876.5', sumElc: '132.300', chargeMonth: 100, ecPer100kmAvg: '15.1', commSpeed: '32', rapAccelsCnt: 3, chargeCount: '3', dayInfo: [{ pt: '20261202', sumElc: '10' }, { pt: '20261201', sumElc: '12' }] },
  });
  assert.equal(summary.hasData, true);
  assert.equal(summary.values.distanceKm, 876.5);
  assert.equal(summary.values.energyKwh, 132.3);
  assert.equal(summary.values.chargeKwh, 100);
  assert.equal(summary.values.avgSpeedKmh, 32);
  assert.equal(summary.values.rapidAccelCount, 3);
  assert.equal(summary.values.chargeCount, 3);

  const trend = extractEnergy('trend', { code: 200, data: { dayInfo: [{ pt: '20261202', sumElc: '10' }, { pt: '20261201', sumElc: '12' }] } });
  assert.equal(trend.values.dayCount, 2);
  assert.equal(trend.values.firstDay, '20261201');
  assert.equal(trend.values.lastDay, '20261202');
  assert.equal(trend.values.totalEnergyKwh, 22);
  const emptyEnergy = extractEnergy('summary', { code: 200, data: { isHasData: 0 } });
  assert.equal(emptyEnergy.hasData, false);

  const config = extractEnergy('config', { code: 200, data: { energyType: '0', isAiSmartDriving: true, dataSource: '1' } });
  assert.deepEqual(config.values, { energyType: '0', dataSource: '1', isAiSmartDriving: true });
  const charging = extractEnergy('charging', { code: 200, data: { chargeCount: 3, chargeMonth: '100', fastChargeCount: 1, slowChargeCount: 2, chargeDays: 2, avgPowerKw: '7', maxPowerKw: '11' } });
  assert.equal(charging.values.chargedKwh, 100);
  assert.equal(charging.values.fastCount, 1);
  assert.equal(charging.values.avgPowerKw, 7);
});

test('能耗请求规格：mm/pt 推导、driving 可选字段、charging 永不传 isAiSmartDriving', () => {
  const summary = buildEnergySpec({
    kind: 'summary',
    vin: VIN,
    month: '2026-12',
    pt: '',
    now: NOW,
  });
  assert.equal(summary.method, 'POST');
  assert.equal(summary.path, ZONE_PATHS.energySummary);
  assert.deepEqual(summary.body, { vin: VIN, code: 'NHSJ', mm: '202612', pt: '2026-12-30T17:50:00' });

  const historical = buildEnergySpec({
    kind: 'summary',
    vin: VIN,
    month: '2026-11',
    pt: '',
    now: NOW,
  });
  assert.equal(historical.body.mm, '202611');
  assert.equal(historical.body.pt, '2026-11-30T23:59:59');

  const yyyymm = buildEnergySpec({ kind: 'trend', vin: VIN, month: '202612', pt: '', now: NOW });
  assert.equal(yyyymm.body.mm, '202612');

  const driving = buildEnergySpec({
    kind: 'driving',
    vin: VIN,
    month: '2026-12',
    pt: '',
    updateTime: '2026-12-30T18:00:00',
    isAiSmartDriving: true,
    code: 'XYZ',
    now: NOW,
  });
  assert.deepEqual(driving.body, {
    vin: VIN,
    code: 'XYZ',
    mm: '202612',
    pt: '2026-12-30T17:50:00',
    updateTime: '2026-12-30T18:00:00',
    isAiSmartDriving: true,
  });

  const charging = buildEnergySpec({
    kind: 'charging',
    vin: VIN,
    month: '2026-12',
    pt: '2026-12-30T17:50:00',
    updateTime: '2026-12-30T18:00:00',
    isAiSmartDriving: true,
    now: NOW,
  });
  assert.deepEqual(Object.keys(charging.body).sort(), ['code', 'mm', 'pt', 'updateTime', 'vin']);
  assert.equal('isAiSmartDriving' in charging.body, false);

  const config = buildEnergySpec({ kind: 'config', vin: VIN, code: 'NHSJ' });
  assert.equal(config.method, 'GET');
  assert.equal(config.path, `/cid/dict-mode-config/find-config-By-function-code-vin/NHSJ/${VIN}`);
  assert.equal(config.body, null);
  const accumulate = buildEnergySpec({ kind: 'accumulate', vin: VIN });
  assert.equal(accumulate.path, `/cid/comprehensive-data/find-accumulate-data/${VIN}`);
  assert.throws(() => buildEnergySpec({ kind: 'summary', vin: VIN, month: '2026-13' }), InputError);
  assert.throws(() => buildEnergySpec({ kind: 'summary', vin: VIN, month: '2026-12', pt: 'bad' }), InputError);
  assert.throws(() => buildEnergySpec({ kind: 'nope', vin: VIN }), InputError);
});

// ---------------------------------------------------------------------------
// 5. 上游客户端：超时 / 网络错误映射（fake fetch）
// ---------------------------------------------------------------------------

test('上游超时/网络错误映射：timeout / network，不重试、不泄露 URL/令牌', async () => {
  const config = resolveConfig({ env: { MG_DEVICE_ID: DEVICE } });
  const payload = buildLoginPayload({ phone: PHONE, password: PASSWORD, deviceId: DEVICE, nonce: 'n' });

  const timeoutUpstream = createUpstream({
    config,
    deviceId: DEVICE,
    fetchImpl: async () => {
      const error = new Error('aborted');
      error.name = 'TimeoutError';
      throw error;
    },
    timeoutMs: 50,
  });
  const timeout = await timeoutUpstream.login(payload);
  assert.equal(timeout.analysis.ok, false);
  assert.equal(timeout.analysis.kind, 'timeout');
  assert.match(timeout.analysis.message, /超时/);
  assert.equal(timeout.response, null);
  assert.ok(!JSON.stringify(timeout.request).includes(PASSWORD));

  let calls = 0;
  const networkUpstream = createUpstream({
    config,
    deviceId: DEVICE,
    fetchImpl: async () => {
      calls += 1;
      const cause = Object.assign(new Error('connect failed'), { code: 'ECONNREFUSED' });
      throw Object.assign(new Error('fetch failed'), { cause });
    },
  });
  const network = await networkUpstream.login(payload);
  assert.equal(network.analysis.kind, 'network');
  assert.match(network.analysis.message, /ECONNREFUSED/);
  assert.equal(calls, 1);
  assert.equal(network.response, null);
  assert.ok(!JSON.stringify(network.analysis).includes('https://'));
});

// ---------------------------------------------------------------------------
// 6. 端到端（本地 mock）：登录 + 令牌交换 + 单次限制 + 脱敏
// ---------------------------------------------------------------------------

test('端到端登录/交换（本地 mock）：mobile 字段、Banma 签名、单次登录限制、响应脱敏', async () => {
  const mock = await createMockUpstream().start();
  installHappyRoutes(mock);
  const app = await startApp(mock);
  const secrets = [PASSWORD, PHONE, LOGIN_TOKEN, SWAP_TOKEN, ZONE_TOKEN, ZONE_USER, SAIC_USER, USER_ID];
  const logs = [];
  const origLog = console.log;
  const origError = console.error;
  console.log = (...args) => logs.push(args.join(' '));
  console.error = (...args) => logs.push(args.join(' '));
  try {
    // 初始状态
    const init = await call(app.origin, '/api/state');
    assert.equal(init.status, 200);
    assert.equal(init.json.ok, true);
    assert.equal(init.json.state.phase, 'idle');
    assert.equal(init.json.state.loginAttemptsRemaining, 1);
    assert.equal(init.json.state.config.zonePreset, 'MG_APP');
    assert.equal(init.json.state.config.tokenStyle, 'raw');
    assert.equal(init.json.state.config.loginFieldDefault, 'mobile');
    assertNoSecrets(init.text, [...secrets, ZONE_PRESETS.mg_app.appKey, ZONE_PRESETS.mg_app.appSecret, BANMA_CONFIG.privateKey]);

    // 未勾选允许 → 403，不请求上游、不消耗登录机会
    const noConsent = await call(app.origin, '/api/login', {
      method: 'POST',
      body: { phone: PHONE, password: PASSWORD, variant: 'default' },
    });
    assert.equal(noConsent.status, 403);
    assert.equal(noConsent.json.error.code, 'CONFIRM_REQUIRED');
    assert.equal(mock.calls.length, 0);
    assert.equal((await call(app.origin, '/api/state')).json.state.loginAttemptsRemaining, 1);

    // 非法自定义模板 → 400，不消耗机会
    const badTemplate = await call(app.origin, '/api/login', {
      method: 'POST',
      body: { phone: PHONE, password: PASSWORD, variant: 'custom', customJson: '{bad', allowLiveLogin: true },
    });
    assert.equal(badTemplate.status, 400);
    assert.equal(badTemplate.json.error.code, 'INVALID_LOGIN_TEMPLATE');
    assert.equal(mock.calls.length, 0);
    assert.equal((await call(app.origin, '/api/state')).json.state.loginAttemptsRemaining, 1);

    // 正常登录
    const login = await call(app.origin, '/api/login', {
      method: 'POST',
      body: { phone: PHONE, password: PASSWORD, variant: 'default', allowLiveLogin: true },
    });
    assert.equal(login.status, 200);
    assert.equal(login.json.ok, true, JSON.stringify(login.json));
    assert.equal(login.json.step.status, 'ok');
    assert.equal(login.json.step.httpStatus, 200);
    assert.equal(login.json.state.loginAttemptsRemaining, 0);
    assert.equal(login.json.state.session.loggedIn, true);
    assert.equal(login.json.state.session.phoneMasked, '138****0707');
    assert.equal(login.json.state.session.loginToken.present, true);
    assert.equal(login.json.state.session.loginToken.length, LOGIN_TOKEN.length);
    assert.ok(!JSON.stringify(login.json.state.session).includes(LOGIN_TOKEN));
    assert.equal(login.json.step.tokens.loginToken.length, LOGIN_TOKEN.length);
    // 响应中不得包含完整 token/密码/手机号
    assertNoSecrets(login.text, secrets);
    // 请求摘要中密码已隐藏、mobile 保留（手机号被遮罩）
    assert.equal(login.json.step.request.body.password, '[已隐藏]');
    assert.equal(login.json.step.request.body.mobile, '138****0707');
    assert.equal(login.json.step.request.headers.sign, '[已隐藏]');
    assert.equal(login.json.step.response.text.includes(LOGIN_TOKEN), false);
    assert.ok(login.json.step.response.text.includes('[已隐藏]'));
    // 上游只收到 1 次 loginV2，且 payload 用 mobile
    const loginCalls = mock.calls.filter((c) => c.path === `/app-mp/${BANMA_PATHS.loginV2}`);
    assert.equal(loginCalls.length, 1);
    assert.equal(JSON.parse(new URLSearchParams(loginCalls[0].body).get('data')).mobile, PHONE);

    // 第二次登录：409，不再请求上游
    const second = await call(app.origin, '/api/login', {
      method: 'POST',
      body: { phone: PHONE, password: PASSWORD, variant: 'default', allowLiveLogin: true },
    });
    assert.equal(second.status, 409);
    assert.equal(second.json.error.code, 'LOGIN_ATTEMPTS_EXHAUSTED');
    assert.equal(mock.calls.filter((c) => c.path === `/app-mp/${BANMA_PATHS.loginV2}`).length, 1);

    // 令牌交换
    const exchange = await call(app.origin, '/api/exchange', { method: 'POST', body: { variant: 'default' } });
    assert.equal(exchange.status, 200);
    assert.equal(exchange.json.ok, true, JSON.stringify(exchange.json));
    assert.equal(exchange.json.state.session.exchanged, true);
    assert.equal(exchange.json.state.session.zoneAccessToken.present, true);
    assert.equal(exchange.json.state.session.zoneAccessToken.length, ZONE_TOKEN.length);
    assert.equal(exchange.json.state.session.swapToken.present, true);
    assert.equal(exchange.json.state.session.saicUserId.present, true);
    assertNoSecrets(exchange.text, secrets);
    assert.equal(exchange.json.step.request.body.token, '[已隐藏]');
    assert.equal(exchange.json.step.request.headers.sign, '[已隐藏]');
    assert.equal(exchange.json.step.response.text.includes(ZONE_TOKEN), false);
    assert.equal(exchange.json.state.phase, 'exchanged');
    // 日志无敏感信息
    const logText = logs.join('\n');
    assertNoSecrets(logText, [...secrets, ZONE_PRESETS.mg_app.appKey, ZONE_PRESETS.mg_app.appSecret]);
    assert.match(logText, /\[web-verify\] POST \/api\/login -> 200/);
  } finally {
    console.log = origLog;
    console.error = origError;
    await app.stop();
    await mock.stop();
  }
});

test('登录失败诊断：14034 手机号为空提示 mobile；14030 未注册说明字段已识别；各只请求 1 次', async () => {
  for (const scenario of [
    {
      code: '14034',
      msg: '手机号为空',
      expect: ['mobile', '手机号为空'],
      variant: 'default',
    },
    {
      code: '14030',
      msg: '该手机号未注册',
      expect: ['字段已被识别', '未注册'],
      variant: 'compat',
    },
  ]) {
    const mock = await createMockUpstream().start();
    let loginCalls = 0;
    mock.setRoute('POST', '/app-mp/user/1.0/loginV2', async () => {
      loginCalls += 1;
      return { body: { err_resp: { code: scenario.code, msg: scenario.msg } } };
    });
    const app = await startApp(mock);
    try {
      const login = await call(app.origin, '/api/login', {
        method: 'POST',
        body: { phone: PHONE, password: PASSWORD, variant: scenario.variant, allowLiveLogin: true },
      });
      assert.equal(login.status, 200);
      assert.equal(login.json.ok, false);
      assert.equal(login.json.step.status, 'error');
      assert.equal(login.json.step.code, scenario.code);
      assert.equal(login.json.step.errorKind, 'business');
      assert.equal(loginCalls, 1, '登录只请求一次、不自动重试');
      for (const part of scenario.expect) {
        assert.ok(login.json.step.diagnosis.includes(part), `诊断缺少「${part}」：${login.json.step.diagnosis}`);
      }
      assert.equal(login.json.state.loginAttemptsRemaining, 0);
      assert.equal(login.json.state.session.loggedIn, false);
      // 响应脱敏
      assertNoSecrets(login.text, [PASSWORD, PHONE]);
      // 用尽后再点 → 409，不再请求上游
      const again = await call(app.origin, '/api/login', {
        method: 'POST',
        body: { phone: PHONE, password: PASSWORD, variant: 'default', allowLiveLogin: true },
      });
      assert.equal(again.status, 409);
      assert.equal(loginCalls, 1);
    } finally {
      await app.stop();
      await mock.stop();
    }
  }
});

test('登录接口支持 compat / 自定义模板载荷（通过 API）', async () => {
  for (const variant of ['compat', 'custom']) {
    const mock = await createMockUpstream().start();
    let captured = null;
    mock.setRoute('POST', '/app-mp/user/1.0/loginV2', async (entry) => {
      captured = assertBanmaRequest(entry, BANMA_PATHS.loginV2).payload;
      return { body: loginOkBody() };
    });
    mock.setRoute('POST', '/app-mp/user/1.1/getOutSideServiceToken', async (entry) => {
      assertBanmaRequest(entry, BANMA_PATHS.outsideServiceToken);
      return { body: exchangeOkBody() };
    });
    const app = await startApp(mock);
    try {
      const body = {
        phone: PHONE,
        password: PASSWORD,
        variant,
        allowLiveLogin: true,
      };
      if (variant === 'custom') {
        body.customJson = '{"mobile":"{{phone}}","password":"{{password}}","deviceId":"{{deviceId}}","nonce":"{{nonce}}","tag":"custom"}';
      }
      const res = await call(app.origin, '/api/login', { method: 'POST', body });
      assert.equal(res.status, 200, JSON.stringify(res.json));
      if (variant === 'compat') {
        assert.equal(captured.account, PHONE);
        assert.equal(captured.mobilePhone, PHONE);
        assert.equal(captured.mobile, PHONE);
        assert.equal(captured.phone, PHONE);
        assert.equal(captured.userName, PHONE);
        assert.equal(captured.loginName, PHONE);
        assert.equal(captured.password, PASSWORD);
        assert.equal(captured.passwd, PASSWORD);
        assert.equal(captured.pwd, PASSWORD);
      } else {
        assert.equal(captured.mobile, PHONE);
        assert.equal(captured.tag, 'custom');
        assert.ok(captured.nonce.startsWith(BANMA_CONFIG.privateKey));
      }
      // 请求摘要中不得出现完整密码/手机号
      assertNoSecrets(res.text, [PASSWORD, PHONE]);
    } finally {
      await app.stop();
      await mock.stop();
    }
  }
});

// ---------------------------------------------------------------------------
// 7. 端到端：令牌交换失败 / 前置条件
// ---------------------------------------------------------------------------

test('令牌交换失败（14101）：提示登录态失效、不自动重试；再次手动交换可重新请求', async () => {
  const mock = await createMockUpstream().start();
  installHappyRoutes(mock);
  let exchangeCalls = 0;
  mock.setRoute('POST', '/app-mp/user/1.1/getOutSideServiceToken', async () => {
    exchangeCalls += 1;
    return { body: { err_resp: { code: '14101', msg: '账号已失效，请重新登录' } } };
  });
  const app = await startApp(mock);
  try {
    const login = await call(app.origin, '/api/login', {
      method: 'POST',
      body: { phone: PHONE, password: PASSWORD, variant: 'default', allowLiveLogin: true },
    });
    assert.equal(login.json.ok, true);
    const exchange = await call(app.origin, '/api/exchange', { method: 'POST', body: {} });
    assert.equal(exchange.status, 200);
    assert.equal(exchange.json.ok, false);
    assert.equal(exchange.json.step.code, '14101');
    assert.equal(exchange.json.step.errorKind, 'auth');
    assert.match(exchange.json.step.diagnosis, /14101|登录态失效|loginToken/);
    assert.equal(exchangeCalls, 1, '不自动重试');
    assert.equal(exchange.json.state.session.exchanged, false);
    assert.equal(exchange.json.state.session.loggedIn, true);
    // 再次手动点击可再次请求（不是自动重试）
    const retry = await call(app.origin, '/api/exchange', { method: 'POST', body: {} });
    assert.equal(retry.status, 200);
    assert.equal(exchangeCalls, 2);
  } finally {
    await app.stop();
    await mock.stop();
  }
});

test('前置条件与本地校验：未登录/未交换/未选车均 409 且不请求上游；非法月份 400', async () => {
  const mock = await createMockUpstream().start();
  installHappyRoutes(mock);
  const app = await startApp(mock);
  try {
    const exchangeBefore = await call(app.origin, '/api/exchange', { method: 'POST', body: {} });
    assert.equal(exchangeBefore.status, 409);
    assert.equal(exchangeBefore.json.error.code, 'LOGIN_REQUIRED');
    const vehiclesBefore = await call(app.origin, '/api/vehicles', { method: 'POST', body: {} });
    assert.equal(vehiclesBefore.status, 409);
    assert.equal(vehiclesBefore.json.error.code, 'LOGIN_REQUIRED');
    const statusBefore = await call(app.origin, '/api/status', { method: 'POST', body: {} });
    assert.equal(statusBefore.status, 409);
    const energyBefore = await call(app.origin, '/api/energy/summary', { method: 'POST', body: { month: '2026-12' } });
    assert.equal(energyBefore.status, 409);
    assert.equal(mock.calls.length, 0);

    await fullLoginToVehicles(app.origin);
    const beforeEnergy = mock.calls.length;
    const badMonth = await call(app.origin, '/api/energy/summary', {
      method: 'POST',
      body: { month: '2026-13' },
    });
    assert.equal(badMonth.status, 400);
    assert.equal(badMonth.json.error.code, 'INVALID_ENERGY_PARAMS');
    const badPt = await call(app.origin, '/api/energy/trend', {
      method: 'POST',
      body: { month: '2026-12', pt: 'bad' },
    });
    assert.equal(badPt.status, 400);
    assert.equal(mock.calls.length, beforeEnergy, '参数校验失败不应请求上游');

    const badKind = await call(app.origin, '/api/energy/nope', { method: 'POST', body: {} });
    assert.equal(badKind.status, 400);
    assert.equal(badKind.json.error.code, 'UNKNOWN_ENERGY_KIND');

    const badVehicle = await call(app.origin, '/api/select-vehicle', {
      method: 'POST',
      body: { vehicleId: 'v999' },
    });
    assert.equal(badVehicle.status, 400);
    assert.equal(badVehicle.json.error.code, 'UNKNOWN_VEHICLE');
  } finally {
    await app.stop();
    await mock.stop();
  }
});

// ---------------------------------------------------------------------------
// 8. 端到端：车辆 + 车况
// ---------------------------------------------------------------------------

test('端到端车辆+车况（本地 mock）：旧版空回退 Zone、VIN 遮罩、请求头与签名、提取值、脱敏', async () => {
  const mock = await createMockUpstream().start();
  installHappyRoutes(mock);
  const app = await startApp(mock);
  const secrets = [LOGIN_TOKEN, SWAP_TOKEN, ZONE_TOKEN, PASSWORD, PHONE, USER_ID, SAIC_USER, ZONE_USER, VIN];
  try {
    const { exchange } = await fullLoginToVehicles(app.origin);
    assert.equal(exchange.json.ok, true);

    // 上游顺序：legacy → zone；旧版响应为空
    const legacyCalls = mock.calls.filter((c) => c.path === `/app-mp/${BANMA_PATHS.findBoundVehicleList}`);
    const zoneCalls = mock.calls.filter((c) => c.path === ZONE_PATHS.currentVehicle);
    assert.equal(legacyCalls.length, 1);
    assert.equal(zoneCalls.length, 1);
    assert.ok(mock.calls.indexOf(legacyCalls[0]) < mock.calls.indexOf(zoneCalls[0]));

    // 车辆步骤响应：完整响应脱敏（VIN 不出现原文）；状态只有遮罩后的车辆
    const vehicles = await call(app.origin, '/api/vehicles', { method: 'POST', body: {} });
    assert.equal(vehicles.status, 200);
    assert.equal(vehicles.json.ok, true, JSON.stringify(vehicles.json));
    assert.equal(vehicles.json.step.source, 'zone');
    assert.equal(vehicles.json.step.count, 1);
    assert.equal(vehicles.json.step.legacy.ok, true);
    assert.equal(vehicles.json.step.legacy.vehicleCount, 0);
    assert.equal(vehicles.json.step.zone.ok, true);
    assert.equal(vehicles.json.state.vehicles.length, 1);
    assert.equal(vehicles.json.state.vehicles[0].vinMasked, 'LSJ******0001');
    assert.equal(vehicles.json.state.vehicles[0].modelName, 'MG07 620 长续航版');
    assert.equal(vehicles.json.state.vehicles[0].plateMasked, '沪A******');
    assert.equal(vehicles.json.state.vehicles[0].source, 'zone');
    assert.equal(vehicles.json.state.vehicles[0].vin, undefined);
    assert.equal(vehicles.json.state.selectedVehicleId, 'v1');
    assertNoSecrets(vehicles.text, secrets);
    assert.ok(!vehicles.text.includes(VIN));
    // 旧版/Zone 两次请求的摘要都包含
    assert.ok(vehicles.json.step.legacy.request);
    assert.ok(vehicles.json.step.zone.request);
    assert.equal(vehicles.json.step.zone.request.headers['x-token'], '[已隐藏]');
    assert.equal(vehicles.json.step.zone.request.headers['x-sign'], '[已隐藏]');
    // 车辆响应里的 VIN 遮罩
    assert.ok(vehicles.json.step.zone.response.text.includes('LSJ******0001'));
    assert.ok(!vehicles.json.step.zone.response.text.includes(VIN));

    // 额外调用一次车辆以断言上游请求头（installHappyRoutes 已校验签名/头/字段）
    const beforeZone = mock.calls.filter((c) => c.path === ZONE_PATHS.currentVehicle).length;

    // 车况
    const status = await call(app.origin, '/api/status', { method: 'POST', body: {} });
    assert.equal(status.status, 200);
    assert.equal(status.json.ok, true, JSON.stringify(status.json));
    assert.equal(status.json.step.status, 'ok');
    assert.equal(status.json.step.extracted.batteryPercent, 59.6);
    assert.equal(status.json.step.extracted.rangeKm, 520);
    assert.equal(status.json.step.extracted.isLocked, true);
    assert.equal(status.json.step.extracted.doorsClosed, true);
    assert.equal(status.json.step.extracted.isCharging, false);
    assert.deepEqual(status.json.step.extracted.tires, {
      frontLeftBar: 2.5,
      frontRightBar: 2.5,
      rearLeftBar: 2.4,
      rearRightBar: 2.45,
    });
    assert.ok(Array.isArray(status.json.step.dataKeys));
    assert.ok(status.json.step.dataKeys.includes('vehicle_value'));
    assertNoSecrets(status.text, secrets);
    assert.ok(!status.text.includes(VIN));
    assert.ok(status.json.step.request.body.vin.startsWith('LSJ******'));
    assert.equal(status.json.state.phase, 'status');
    assert.equal(mock.calls.filter((c) => c.path === ZONE_PATHS.currentVehicle).length, beforeZone);
  } finally {
    await app.stop();
    await mock.stop();
  }
});

// ---------------------------------------------------------------------------
// 9. 端到端：六个能耗接口 + 重置
// ---------------------------------------------------------------------------

test('端到端六个能耗接口（本地 mock）：方法/路径/body/mm/pt/charging 差异/提取/脱敏/重置', async () => {
  const mock = await createMockUpstream().start();
  installHappyRoutes(mock);
  const app = await startApp(mock);
  const secrets = [LOGIN_TOKEN, SWAP_TOKEN, ZONE_TOKEN, PASSWORD, PHONE, VIN];
  try {
    await fullLoginToVehicles(app.origin);
    const before = mock.calls.length;
    const expectedPt = '2026-12-30T17:50:00';

    const configRes = await call(app.origin, '/api/energy/config', { method: 'POST', body: { month: '2026-12' } });
    assert.equal(configRes.status, 200);
    assert.equal(configRes.json.ok, true, JSON.stringify(configRes.json));
    assert.equal(configRes.json.step.extracted.energyType, '0');
    assert.equal(configRes.json.step.extracted.isAiSmartDriving, true);

    const accumulateRes = await call(app.origin, '/api/energy/accumulate', { method: 'POST', body: { month: '2026-12' } });
    assert.equal(accumulateRes.json.ok, true);
    assert.equal(accumulateRes.json.step.extracted.totalDistanceKm, 12345.6);
    assert.equal(accumulateRes.json.step.extracted.totalEnergyKwh, 2000.5);

    const summaryRes = await call(app.origin, '/api/energy/summary', { method: 'POST', body: { month: '2026-12' } });
    assert.equal(summaryRes.json.ok, true, JSON.stringify(summaryRes.json));
    assert.equal(summaryRes.json.step.extracted.distanceKm, 876.5);
    assert.equal(summaryRes.json.step.extracted.avgConsumptionKwhPer100Km, 15.1);
    assert.equal(summaryRes.json.step.extracted.chargeCount, 3);
    assert.equal(summaryRes.json.step.meta.mm, '202612');
    assert.equal(summaryRes.json.step.meta.pt, expectedPt);

    const trendRes = await call(app.origin, '/api/energy/trend', { method: 'POST', body: { month: '2026-12' } });
    assert.equal(trendRes.json.ok, true);
    assert.equal(trendRes.json.step.extracted.dayCount, 2);
    assert.equal(trendRes.json.step.extracted.firstDay, '20261201');
    assert.equal(trendRes.json.step.extracted.totalEnergyKwh, 22);

    const drivingRes = await call(app.origin, '/api/energy/driving', {
      method: 'POST',
      body: { month: '2026-12', updateTime: '2026-12-30T18:00:00', isAiSmartDriving: true, code: 'XYZ' },
    });
    assert.equal(drivingRes.json.ok, true);
    assert.equal(drivingRes.json.step.extracted.distanceKm, 876.5);
    assert.equal(drivingRes.json.step.extracted.rapidAccelCount, 3);
    assert.equal(drivingRes.json.step.extracted.overspeedCount, 0);

    const chargingRes = await call(app.origin, '/api/energy/charging', {
      method: 'POST',
      body: { month: '2026-12', updateTime: '2026-12-30T18:00:00', isAiSmartDriving: true },
    });
    assert.equal(chargingRes.json.ok, true);
    assert.equal(chargingRes.json.step.extracted.chargeCount, 3);
    assert.equal(chargingRes.json.step.extracted.chargedKwh, 100);
    assert.equal(chargingRes.json.step.extracted.fastCount, 1);

    // 校验上游实际收到的请求（路径/方法/body）
    const energyCalls = mock.calls.slice(before);
    const byPath = (p) => energyCalls.filter((c) => c.path === p);
    assert.equal(byPath(`${ZONE_PATHS.energyConfigPrefix}/NHSJ/${VIN}`)[0].method, 'GET');
    assert.equal(byPath(`${ZONE_PATHS.energyAccumulatePrefix}/${VIN}`)[0].method, 'GET');
    const summaryCall = byPath(ZONE_PATHS.energySummary)[0];
    assert.equal(summaryCall.method, 'POST');
    assert.deepEqual(JSON.parse(summaryCall.body), SUMMARY_BODY);
    const trendCall = byPath(ZONE_PATHS.energyTrend)[0];
    assert.equal(trendCall.method, 'POST');
    assert.deepEqual(JSON.parse(trendCall.body), SUMMARY_BODY);
    const drivingCall = byPath(ZONE_PATHS.drivingBehavior)[0];
    assert.equal(drivingCall.method, 'POST');
    const drivingBody = JSON.parse(drivingCall.body);
    assert.deepEqual(drivingBody, {
      vin: VIN,
      code: 'XYZ',
      mm: '202612',
      pt: expectedPt,
      updateTime: '2026-12-30T18:00:00',
      isAiSmartDriving: true,
    });
    const chargingCall = byPath(ZONE_PATHS.chargingBehavior)[0];
    const chargingBody = JSON.parse(chargingCall.body);
    assert.equal(chargingBody.code, 'NHSJ');
    assert.equal(chargingBody.mm, '202612');
    assert.equal(chargingBody.pt, expectedPt);
    assert.equal(chargingBody.updateTime, '2026-12-30T18:00:00');
    assert.equal('isAiSmartDriving' in chargingBody, false);

    // 历史月份：pt 取当月末 23:59:59；month 支持 YYYYMM
    const history = await call(app.origin, '/api/energy/summary', { method: 'POST', body: { month: '2026-11' } });
    assert.equal(history.json.ok, true);
    assert.equal(history.json.step.meta.mm, '202611');
    assert.equal(history.json.step.meta.pt, '2026-11-30T23:59:59');
    const historyCalls = mock.calls.slice(before).filter((c) => c.path === ZONE_PATHS.energySummary);
    assert.equal(JSON.parse(historyCalls[1].body).pt, '2026-11-30T23:59:59');
    const compactMonth = await call(app.origin, '/api/energy/summary', { method: 'POST', body: { month: '202612' } });
    assert.equal(compactMonth.json.ok, true);
    assert.equal(compactMonth.json.step.meta.mm, '202612');

    // 响应脱敏：不出现完整 VIN / token；请求摘要 VIN 遮罩
    for (const res of [configRes, accumulateRes, summaryRes, trendRes, drivingRes, chargingRes, history, compactMonth]) {
      assertNoSecrets(res.text, secrets);
      assert.ok(!res.text.includes(VIN));
    }
    assert.equal(summaryRes.json.step.request.body.vin, 'LSJ******0001');
    assert.equal(summaryRes.json.step.request.headers['x-token'], '[已隐藏]');
    assert.ok(summaryRes.json.step.response.text.includes('sumMileage'));

    // 状态摘要
    const state = (await call(app.origin, '/api/state')).json.state;
    assert.equal(state.phase, 'energy');
    assert.equal(state.steps.energy.summary.status, 'ok');
    assert.equal(state.steps.energy.charging.status, 'ok');
    assert.equal(state.loginAttemptsRemaining, 0);
    assertNoSecrets(JSON.stringify(state), [...secrets, ZONE_PRESETS.mg_app.appKey, ZONE_PRESETS.mg_app.appSecret]);

    // 重置：清会话/车辆，不返还登录次数
    const reset = await call(app.origin, '/api/reset', { method: 'POST', body: {} });
    assert.equal(reset.status, 200);
    assert.equal(reset.json.ok, true);
    assert.equal(reset.json.state.phase, 'idle');
    assert.equal(reset.json.state.session.loggedIn, false);
    assert.equal(reset.json.state.vehicles.length, 0);
    assert.equal(reset.json.state.loginAttemptsRemaining, 0);
    assert.equal(reset.json.state.steps.login.status, 'pending');
    assert.equal(reset.json.state.steps.energy.config.status, 'pending');
    // 重置后交换/车辆均 409，且不请求上游
    const callsAfterReset = mock.calls.length;
    const exchangeAfter = await call(app.origin, '/api/exchange', { method: 'POST', body: {} });
    assert.equal(exchangeAfter.status, 409);
    assert.equal(mock.calls.length, callsAfterReset);
  } finally {
    await app.stop();
    await mock.stop();
  }
});

// ---------------------------------------------------------------------------
// 9. 车图资源（旧版 mp 只读）：纯函数 / 上游 / API
// ---------------------------------------------------------------------------

test('车图资源纯函数：buildVehicleImagePayload 字段/trim/校验；parseVehicleImageUrl 只取 data.url', () => {
  assert.deepEqual(
    buildVehicleImagePayload({ vin: `  ${VIN}  `, swapToken: ` ${SWAP_TOKEN} `, timestamp: NOW_MS }),
    {
      vin: VIN,
      ostype: 'IOS',
      appVersion: '2.0',
      appId: 'MG',
      timestamp: String(NOW_MS),
      token: SWAP_TOKEN,
    },
  );
  assert.throws(
    () => buildVehicleImagePayload({ vin: '   ', swapToken: SWAP_TOKEN, timestamp: NOW_MS }),
    (error) => error instanceof InputError && /VIN/.test(error.message),
  );
  assert.throws(
    () => buildVehicleImagePayload({ vin: VIN, swapToken: ' ', timestamp: NOW_MS }),
    (error) => error instanceof InputError && /swapToken/.test(error.message),
  );
  assert.throws(
    () => buildVehicleImagePayload({ vin: VIN, swapToken: SWAP_TOKEN, timestamp: ' ' }),
    (error) => error instanceof InputError && /timestamp/.test(error.message),
  );

  assert.equal(parseVehicleImageUrl({ resultCode: 0, data: { url: ` ${IMAGE_URL} ` } }), IMAGE_URL);
  assert.equal(parseVehicleImageUrl({ data: { result: { url: IMAGE_URL } } }), IMAGE_URL);
  assert.equal(parseVehicleImageUrl({ data: { data: { url: IMAGE_URL } } }), IMAGE_URL);
  for (const raw of [
    null,
    undefined,
    [],
    {},
    { data: null },
    { data: [] },
    { data: {} },
    { data: { url: '' } },
    { data: { url: '   ' } },
    { data: { url: null } },
    { data: { url: {} } },
    { data: { result: {} } },
  ]) {
    assert.equal(parseVehicleImageUrl(raw), '', JSON.stringify(raw));
  }
});

test('上游 vehicleImage（本地 mock）：GET + data query + 旧版头/token+userid/无 sign；displayUrl 与摘要不含 token', async () => {
  const mock = await createMockUpstream().start();
  try {
    installVehicleImageRoute(mock);
    const config = resolveConfig({ env: { MG_DEVICE_ID: DEVICE } });
    const upstream = createUpstream({
      config,
      baseUrls: { banmaApi: mock.base, legacyMp: mock.base, zone: mock.base },
      allowInsecureUpstream: true,
      deviceId: DEVICE,
      now: () => NOW,
    });
    const result = await upstream.vehicleImage({
      swapToken: ` ${SWAP_TOKEN} `,
      saicUserId: ` ${SAIC_USER} `,
      vin: ` ${VIN} `,
    });
    assert.equal(mock.calls.length, 1);
    assertVehicleImageRequest(mock.calls[0]);
    assert.equal(result.analysis.ok, true, JSON.stringify(result.analysis));
    assert.equal(result.analysis.code, '0');
    assert.equal(result.rawJson.data.url, IMAGE_URL);
    assert.equal(result.request.method, 'GET');
    assert.equal(result.request.url, `${mock.base}${IMAGE_PATH}?data=[已隐藏]`);
    assert.ok(!result.request.url.includes(SWAP_TOKEN));
    assert.ok(!result.request.url.includes('data=%7B'));
    assert.deepEqual(result.request.body, {
      vin: 'LSJ******0001',
      ostype: 'IOS',
      appVersion: '2.0',
      appId: 'MG',
      timestamp: String(NOW_MS),
      token: '[已隐藏]',
    });
    assert.equal(result.request.headers.token, '[已隐藏]');
    assert.equal(result.request.headers.userid, '[已隐藏]');
    assert.equal(result.request.headers.sign, undefined);
    assert.ok(!JSON.stringify(result.request).includes(SWAP_TOKEN));
    assert.ok(!JSON.stringify(result.request).includes(SAIC_USER));
    assert.ok(!JSON.stringify(result.request).includes(VIN));
    // 原始响应展示文本经脱敏：OSS 链接主机可见，32 位 hash 与 token 不出现。
    assert.ok(result.response.text.includes('oss.example.invalid'));
    assert.ok(result.response.text.includes('carbody-img'));
    assert.ok(!result.response.text.includes('0123456789abcdef0123456789abcdef'));
    assert.ok(!result.response.text.includes(SWAP_TOKEN));
  } finally {
    await mock.stop();
  }
});

test('上游 vehicleImage：缺 swapToken/VIN 本地报错且不发请求；saicUserId 为空时不带 userid 头', async () => {
  const mock = await createMockUpstream().start();
  try {
    mock.setRoute('GET', IMAGE_PATH, async (entry) => {
      assertVehicleImageRequest(entry, { userid: null });
      return { body: imageOkBody() };
    });
    const config = resolveConfig({ env: { MG_DEVICE_ID: DEVICE } });
    const upstream = createUpstream({
      config,
      baseUrls: { banmaApi: mock.base, legacyMp: mock.base, zone: mock.base },
      allowInsecureUpstream: true,
      deviceId: DEVICE,
      now: () => NOW,
    });
    await assert.rejects(
      () => upstream.vehicleImage({ swapToken: '  ', saicUserId: SAIC_USER, vin: VIN }),
      (error) => error instanceof InputError && /swapToken/.test(error.message),
    );
    await assert.rejects(
      () => upstream.vehicleImage({ swapToken: SWAP_TOKEN, saicUserId: SAIC_USER, vin: ' ' }),
      (error) => error instanceof InputError && /VIN/.test(error.message),
    );
    assert.equal(mock.calls.length, 0, '本地校验失败不应请求上游');
    const result = await upstream.vehicleImage({ swapToken: SWAP_TOKEN, vin: VIN });
    assert.equal(result.analysis.ok, true);
    assert.equal(mock.calls.length, 1);
    assert.equal(mock.calls[0].headers.userid, undefined);
    assert.equal(mock.calls[0].headers.token, SWAP_TOKEN);
  } finally {
    await mock.stop();
  }
});

test('车图资源前置条件：未登录/未交换/未选车 → 409 且不请求上游', async () => {
  const mock = await createMockUpstream().start();
  installHappyRoutes(mock);
  installVehicleImageRoute(mock);
  const app = await startApp(mock);
  try {
    const before = mock.calls.length;
    const noLogin = await call(app.origin, '/api/vehicle-image', { method: 'POST', body: {} });
    assert.equal(noLogin.status, 409);
    assert.equal(noLogin.json.error.code, 'LOGIN_REQUIRED');
    assert.equal(mock.calls.length, before);

    const login = await call(app.origin, '/api/login', {
      method: 'POST',
      body: { phone: PHONE, password: PASSWORD, variant: 'default', allowLiveLogin: true },
    });
    assert.equal(login.json.ok, true);
    const afterLogin = mock.calls.length;
    const noExchange = await call(app.origin, '/api/vehicle-image', { method: 'POST', body: {} });
    assert.equal(noExchange.status, 409);
    assert.equal(noExchange.json.error.code, 'EXCHANGE_REQUIRED');
    assert.equal(mock.calls.length, afterLogin);

    const exchange = await call(app.origin, '/api/exchange', { method: 'POST', body: {} });
    assert.equal(exchange.json.ok, true);
    const afterExchange = mock.calls.length;
    const noVehicle = await call(app.origin, '/api/vehicle-image', { method: 'POST', body: {} });
    assert.equal(noVehicle.status, 409);
    assert.equal(noVehicle.json.error.code, 'VEHICLE_REQUIRED');
    assert.equal(mock.calls.length, afterExchange);
    assert.equal(noVehicle.json.state.steps.vehicleImage.status, 'pending');
    assert.equal(mock.calls.some((c) => c.path === IMAGE_PATH), false, '前置条件失败不应请求车图接口');
  } finally {
    await app.stop();
    await mock.stop();
  }
});

test('车图资源成功（本地 mock）：url/host、请求头与脱敏、响应/状态不含 token/VIN；重置后清空', async () => {
  const mock = await createMockUpstream().start();
  installHappyRoutes(mock);
  installVehicleImageRoute(mock);
  const app = await startApp(mock);
  const secrets = [LOGIN_TOKEN, SWAP_TOKEN, ZONE_TOKEN, SAIC_USER, ZONE_USER, USER_ID, PASSWORD, PHONE, VIN];
  try {
    await fullLoginToVehicles(app.origin);
    const before = mock.calls.length;
    const res = await call(app.origin, '/api/vehicle-image', { method: 'POST', body: {} });
    assert.equal(res.status, 200);
    assert.equal(res.json.ok, true, JSON.stringify(res.json));
    assert.equal(mock.calls.length, before + 1);
    const entry = mock.calls.at(-1);
    const upstreamPayload = assertVehicleImageRequest(entry);
    assert.equal(upstreamPayload.token, SWAP_TOKEN, '上游 query data 携带 swapToken（仅服务端↔上游）');
    assert.equal(entry.path.includes(VIN), false);
    assert.equal(entry.search.includes(SWAP_TOKEN), true);

    const step = res.json.step;
    assert.equal(step.id, 'vehicleImage');
    assert.equal(step.status, 'ok');
    assert.equal(step.ok, true);
    assert.equal(step.url, IMAGE_URL);
    assert.equal(step.host, 'oss.example.invalid');
    assert.equal(step.httpStatus, 200);
    assert.equal(step.errorKind, null);
    assert.match(step.diagnosis, /官方车图资源链接/);
    assert.match(step.diagnosis, /oss\.example\.invalid/);
    assert.equal(step.request.method, 'GET');
    assert.equal(step.request.url, `${mock.base}${IMAGE_PATH}?data=[已隐藏]`);
    assert.equal(step.request.body.token, '[已隐藏]');
    assert.equal(step.request.body.vin, 'LSJ******0001');
    assert.equal(step.request.headers.token, '[已隐藏]');
    assert.equal(step.request.headers.userid, '[已隐藏]');
    assert.equal(step.request.headers.sign, undefined);
    assert.ok(!JSON.stringify(step.request).includes(SWAP_TOKEN));
    assert.ok(!JSON.stringify(step.request).includes(SAIC_USER));
    assert.ok(!JSON.stringify(step.request).includes(VIN));
    assert.equal(res.json.state.steps.vehicleImage.status, 'ok');
    assert.equal(res.json.state.steps.vehicleImage.url, IMAGE_URL);
    assert.equal(res.json.state.steps.vehicleImage.host, 'oss.example.invalid');
    assertNoSecrets(res.text, secrets);
    assert.ok(!res.text.includes(SAIC_USER));
    assertNoSecrets(JSON.stringify(res.json.state), secrets);
    assert.match(res.json.state.diagnosisText, /车图资源：成功/);
    assert.match(res.json.state.diagnosisText, /oss\.example\.invalid/);
    assert.ok(!res.json.state.diagnosisText.includes(IMAGE_URL), '诊断摘要不应展开完整 OSS 链接');
    const stateRes = await call(app.origin, '/api/state');
    assert.equal(stateRes.json.state.steps.vehicleImage.status, 'ok');
    assertNoSecrets(stateRes.text, secrets);

    // 重置：清会话/车辆/步骤，车图状态回到 pending；之后 409 且不再请求上游
    const callsBeforeReset = mock.calls.length;
    const reset = await call(app.origin, '/api/reset', { method: 'POST', body: {} });
    assert.equal(reset.status, 200);
    assert.equal(reset.json.state.phase, 'idle');
    assert.equal(reset.json.state.session.loggedIn, false);
    assert.equal(reset.json.state.vehicles.length, 0);
    assert.equal(reset.json.state.selectedVehicleId, null);
    assert.equal(reset.json.state.steps.vehicleImage.status, 'pending');
    assert.equal(reset.json.state.steps.vehicleImage.url, undefined);
    assert.match(reset.json.state.diagnosisText, /车图资源：未执行/);
    assertNoSecrets(reset.text, secrets);
    const afterReset = await call(app.origin, '/api/vehicle-image', { method: 'POST', body: {} });
    assert.equal(afterReset.status, 409);
    assert.equal(afterReset.json.error.code, 'LOGIN_REQUIRED');
    assert.equal(mock.calls.length, callsBeforeReset, '重置后车图请求不应触达上游');
  } finally {
    await app.stop();
    await mock.stop();
  }
});

test('车图资源缺失/非法 data.url：ok=false、errorKind=protocol 与诊断提示；不返回 url/host', async () => {
  const mock = await createMockUpstream().start();
  installHappyRoutes(mock);
  let mode = 'missing';
  installVehicleImageRoute(mock, async () => {
    if (mode === 'missing') return { body: { resultCode: 0, resultMsg: 'success', data: {} } };
    if (mode === 'invalid') return { body: imageOkBody('ftp://oss.example.invalid/carbody-img/x.zip') };
    return { body: imageOkBody('javascript:alert(1)') };
  });
  const app = await startApp(mock);
  const secrets = [LOGIN_TOKEN, SWAP_TOKEN, ZONE_TOKEN, SAIC_USER, VIN];
  try {
    await fullLoginToVehicles(app.origin);
    const missing = await call(app.origin, '/api/vehicle-image', { method: 'POST', body: {} });
    assert.equal(missing.status, 200);
    assert.equal(missing.json.ok, false);
    assert.equal(missing.json.step.status, 'error');
    assert.equal(missing.json.step.errorKind, 'protocol');
    assert.equal(missing.json.step.url, null);
    assert.equal(missing.json.step.host, null);
    assert.equal(missing.json.step.httpStatus, 200);
    assert.match(missing.json.step.message, /data\.url/);
    assert.match(missing.json.step.diagnosis, /未找到 data\.url/);
    assert.equal(missing.json.state.steps.vehicleImage.status, 'error');
    assert.match(missing.json.state.diagnosisText, /车图资源：失败/);
    assertNoSecrets(missing.text, secrets);

    mode = 'invalid';
    const invalid = await call(app.origin, '/api/vehicle-image', { method: 'POST', body: {} });
    assert.equal(invalid.status, 200);
    assert.equal(invalid.json.ok, false);
    assert.equal(invalid.json.step.status, 'error');
    assert.equal(invalid.json.step.errorKind, 'protocol');
    assert.equal(invalid.json.step.url, null);
    assert.equal(invalid.json.step.host, null);
    assert.match(invalid.json.step.message, /http\/https/);
    assert.match(invalid.json.step.diagnosis, /http\/https/);
    assertNoSecrets(invalid.text, secrets);

    mode = 'script';
    const script = await call(app.origin, '/api/vehicle-image', { method: 'POST', body: {} });
    assert.equal(script.status, 200);
    assert.equal(script.json.ok, false);
    assert.equal(script.json.step.errorKind, 'protocol');
    assert.equal(script.json.step.url, null);
    assert.equal(script.json.step.host, null);
    assertNoSecrets(script.text, secrets);
    assert.equal(mock.calls.filter((c) => c.path === IMAGE_PATH).length, 3, '每次点击只请求一次上游');
  } finally {
    await app.stop();
    await mock.stop();
  }
});

test('车图资源上游失败（业务 14101 / HTTP 401）：auth 分类、不自动刷新/重试、响应不含 token', async () => {
  const mock = await createMockUpstream().start();
  installHappyRoutes(mock);
  let mode = 'business';
  installVehicleImageRoute(mock, async () => {
    if (mode === 'business') {
      return { body: { err_resp: { code: '14101', msg: '账号已失效，请重新登录' } } };
    }
    return { status: 401, body: { msg: '未授权' } };
  });
  const app = await startApp(mock);
  const secrets = [LOGIN_TOKEN, SWAP_TOKEN, ZONE_TOKEN, SAIC_USER, VIN];
  try {
    await fullLoginToVehicles(app.origin);
    const exchangePath = `/app-mp/${BANMA_PATHS.outsideServiceToken}`;
    const exchangesBefore = mock.calls.filter((c) => c.path === exchangePath).length;
    const first = await call(app.origin, '/api/vehicle-image', { method: 'POST', body: {} });
    assert.equal(first.status, 200);
    assert.equal(first.json.ok, false);
    assert.equal(first.json.step.status, 'error');
    assert.equal(first.json.step.errorKind, 'auth');
    assert.equal(first.json.step.code, '14101');
    assert.equal(first.json.step.url, null);
    assert.match(first.json.step.diagnosis, /登录失效|重新登录/);
    assertNoSecrets(first.text, secrets);
    assert.equal(mock.calls.filter((c) => c.path === IMAGE_PATH).length, 1);
    assert.equal(
      mock.calls.filter((c) => c.path === exchangePath).length,
      exchangesBefore,
      '车图失败不自动刷新/重试',
    );

    mode = 'http401';
    const second = await call(app.origin, '/api/vehicle-image', { method: 'POST', body: {} });
    assert.equal(second.status, 200);
    assert.equal(second.json.ok, false);
    assert.equal(second.json.step.errorKind, 'auth');
    assert.equal(second.json.step.httpStatus, 401);
    assert.equal(second.json.step.code, '401');
    assert.equal(second.json.step.url, null);
    assert.match(second.json.step.diagnosis, /登录失效|重新登录/);
    assertNoSecrets(second.text, secrets);
    assert.equal(mock.calls.filter((c) => c.path === IMAGE_PATH).length, 2);
    assert.equal(mock.calls.filter((c) => c.path === exchangePath).length, exchangesBefore);
  } finally {
    await app.stop();
    await mock.stop();
  }
});

test('--env 覆盖：MG_ZONE_PRESET=mg_live + MG_ZONE_TOKEN_STYLE=bearer 时使用 MG Live 常量与 Bearer x-token', async () => {
  const mock = await createMockUpstream().start();
  installHappyRoutes(mock, {
    appKey: ZONE_PRESETS.mg_live.appKey,
    appSecret: ZONE_PRESETS.mg_live.appSecret,
    nonceLength: 20,
    tokenStyle: 'bearer',
  });
  const app = await startApp(mock, { overrides: { MG_ZONE_PRESET: 'mg_live', MG_ZONE_TOKEN_STYLE: 'bearer' } });
  try {
    const state = (await call(app.origin, '/api/state')).json.state;
    assert.equal(state.config.zonePreset, 'MG Live');
    assert.equal(state.config.tokenStyle, 'bearer');
    assert.equal(state.config.nonceLength, 20);
    const login = await call(app.origin, '/api/login', {
      method: 'POST',
      body: { phone: PHONE, password: PASSWORD, variant: 'default', allowLiveLogin: true },
    });
    assert.equal(login.json.ok, true);
    const exchange = await call(app.origin, '/api/exchange', { method: 'POST', body: {} });
    assert.equal(exchange.json.ok, true);
    const vehicles = await call(app.origin, '/api/vehicles', { method: 'POST', body: {} });
    assert.equal(vehicles.json.ok, true, JSON.stringify(vehicles.json));
    const zoneCall = mock.calls.find((c) => c.path === ZONE_PATHS.currentVehicle);
    assert.equal(zoneCall.headers['x-appkey'], ZONE_PRESETS.mg_live.appKey);
    assert.equal(zoneCall.headers['x-token'], `Bearer ${ZONE_TOKEN}`);
    assert.equal(zoneCall.headers['x-nonce'].length, String(NOW_MS).length + 20);
  } finally {
    await app.stop();
    await mock.stop();
  }
});

// ---------------------------------------------------------------------------
// 10. HTTP 防护 / 静态页 / 自检
// ---------------------------------------------------------------------------

test('HTTP 防护与静态页：首页可打开、安全头、静态白名单、Origin/Content-Type/大小限制、404/405', async () => {
  const mock = await createMockUpstream().start();
  installHappyRoutes(mock);
  const app = await startApp(mock);
  try {
    // 首页与静态资源
    const index = await call(app.origin, '/');
    assert.equal(index.status, 200);
    assert.match(index.headers.get('content-type'), /text\/html/);
    assert.ok(index.text.includes('MG Go 本机网页验证台'));
    assert.ok(index.text.includes('允许本次真实登录'));
    assert.ok(index.text.includes('诊断摘要'));
    assert.ok(index.text.includes('mobile'));
    assert.match(index.headers.get('content-security-policy'), /default-src 'self'/);
    assert.equal(index.headers.get('x-content-type-options'), 'nosniff');
    assert.equal(index.headers.get('x-frame-options'), 'DENY');
    assert.equal(index.headers.get('cache-control'), 'no-store');
    // 首页不引用外部资源
    assert.equal(/<(?:script|link|img)[^>]+(?:src|href)=["']https?:/i.test(index.text), false);
    assert.equal(index.text.includes('@import'), false);
    const css = await call(app.origin, '/styles.css');
    assert.equal(css.status, 200);
    assert.match(css.headers.get('content-type'), /text\/css/);
    const js = await call(app.origin, '/app.js');
    assert.equal(js.status, 200);
    assert.match(js.headers.get('content-type'), /javascript/);
    assert.ok(js.text.includes('/api/state'));
    // 不暴露服务端模块 / 路径遍历
    for (const bad of ['/server.mjs', '/lib/config.mjs', '/../server.mjs', '/%2e%2e/server.mjs', '/public/index.html']) {
      const res = await call(app.origin, bad);
      assert.equal(res.status, 404, bad);
    }
    // Host 校验（用原始 http 请求构造非本机 Host）
    const badHost = await rawHttp(app.port, { method: 'GET', pathname: '/api/state', headers: { Host: 'evil.example' } });
    assert.equal(badHost.status, 403);

    // Origin 校验（跨站 POST 拒绝，且不请求上游）
    const evilOrigin = await call(app.origin, '/api/login', {
      method: 'POST',
      headers: { Origin: 'http://evil.example' },
      body: { phone: PHONE, password: PASSWORD, variant: 'default', allowLiveLogin: true },
    });
    assert.equal(evilOrigin.status, 403);
    assert.equal(evilOrigin.json.error.code, 'ORIGIN_NOT_ALLOWED');
    assert.equal(mock.calls.length, 0);
    // 同源 Origin 允许（正常浏览器请求）
    const sameOrigin = await call(app.origin, '/api/login', {
      method: 'POST',
      headers: { Origin: app.origin },
      body: { phone: PHONE, password: PASSWORD, variant: 'default', allowLiveLogin: true },
    });
    assert.equal(sameOrigin.status, 200);
    assert.equal(sameOrigin.json.ok, true);
    assert.equal(mock.calls.length, 1);

    // Content-Type 校验
    const plain = await fetch(`${app.origin}/api/exchange`, {
      method: 'POST',
      headers: { 'content-type': 'text/plain' },
      body: '{}',
    });
    assert.equal(plain.status, 415);
    // body 大小限制（256KB）：超限 → 413，不消耗/不请求
    const beforeCalls = mock.calls.length;
    const huge = await fetch(`${app.origin}/api/login`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ phone: PHONE, password: PASSWORD, allowLiveLogin: true, pad: 'x'.repeat(300 * 1024) }),
    });
    assert.equal(huge.status, 413);
    assert.equal(mock.calls.length, beforeCalls);
    // 非法 JSON / 非对象
    const badJson = await fetch(`${app.origin}/api/exchange`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: '{bad',
    });
    assert.equal(badJson.status, 400);
    const arrayBody = await fetch(`${app.origin}/api/exchange`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: '[]',
    });
    assert.equal(arrayBody.status, 400);

    // 方法 / 未知路由
    assert.equal((await call(app.origin, '/api/login')).status, 405);
    assert.equal((await call(app.origin, '/api/nope')).status, 404);
    assert.equal((await call(app.origin, '/api/reset')).status, 405);
    assert.equal((await call(app.origin, '/', { method: 'POST', body: {} })).status, 405);

    // /api/state 结构自检
    const state = await call(app.origin, '/api/state');
    assert.equal(state.status, 200);
    assert.match(state.headers.get('content-type'), /application\/json/);
    assert.equal(state.headers.get('cache-control'), 'no-store');
    assert.equal(state.json.ok, true);
    for (const key of ['phase', 'loginAttemptsRemaining', 'loginAttemptsMax', 'steps', 'session', 'vehicles', 'config', 'diagnosis', 'diagnosisText']) {
      assert.ok(key in state.json.state, `state 缺少 ${key}`);
    }
    assert.equal(state.json.state.loginAttemptsRemaining, 0);
    assertNoSecrets(state.text, [PHONE, PASSWORD, LOGIN_TOKEN, ZONE_PRESETS.mg_app.appKey, ZONE_PRESETS.mg_app.appSecret, BANMA_CONFIG.privateKey]);
    // 重置不返还次数
    const reset = await call(app.origin, '/api/reset', { method: 'POST', body: {} });
    assert.equal(reset.json.state.loginAttemptsRemaining, 0);
  } finally {
    await app.stop();
    await mock.stop();
  }
});

test('静态资源文件均存在且不包含真实密钥/外部 CDN', () => {
  for (const file of ['server.mjs', 'test.mjs', 'README.md', path.join('lib', 'config.mjs')]) {
    assert.ok(fs.existsSync(path.join(__dirname, file)), `缺少 ${file}`);
  }
  for (const file of ['index.html', 'styles.css', 'app.js']) {
    const content = fs.readFileSync(path.join(STATIC_DIR, file), 'utf8');
    assert.ok(!content.includes(ZONE_PRESETS.mg_app.appKey), `${file} 不应包含 appKey`);
    assert.ok(!content.includes(ZONE_PRESETS.mg_app.appSecret), `${file} 不应包含 appSecret`);
    assert.ok(!content.includes(BANMA_CONFIG.privateKey), `${file} 不应包含 Banma key`);
    assert.ok(!/https?:\/\//.test(content), `${file} 不应引用外部 URL`);
  }
  assert.ok(PUBLIC_INDEX.includes('本机网页验证台'));
});
