// 服务端配置与内置常量（仅服务端模块 import；静态服务不会暴露 lib/）。
//
// 安全约定：
// - Banma / Zone 密钥只在本文件内；不写日志、不返回浏览器、不写入 README。
// - 默认 Zone 预设：MG_APP（与桌面 README 的 POC 验证一致），x-token 默认 raw。
// - 支持命令行 `--env KEY=VALUE` 与进程环境变量覆盖（CLI 优先）。
// - 上游仅 HTTPS；Web 验证台只监听 127.0.0.1。

import { randomBytes } from 'node:crypto';
import { maskDeviceId, maskSecret } from './redact.mjs';

export const BANMA_API_HOST = 'https://capi-pv.saicmotor.com';
export const BANMA_LEGACY_HOST = 'https://mp.ebanma.com';
export const ZONE_HOST = 'https://app-vc.z-onesoft.com';
export const BANMA_API_PREFIX = '/app-mp';

/** Banma 公共常量（登录/令牌交换/旧版车辆列表共用）。 */
export const BANMA_CONFIG = Object.freeze({
  appType: 'mgapp',
  brandCode: '2',
  appId: 'MG',
  versionCode: '2.3.1',
  channelId: 'MG',
  osName: 'Android',
  // Banma 签名密钥（内置，禁止输出/记录）。
  privateKey: '93721c4cc37640a29a1abf4e',
  formContentType: 'application/x-www-form-urlencoded; charset=UTF-8',
});

export const BANMA_PATHS = Object.freeze({
  loginV2: 'user/1.0/loginV2',
  outsideServiceToken: 'user/1.1/getOutSideServiceToken',
  findBoundVehicleList: 'user/2.0/findBoundVehicleList',
  // 旧版 mp 只读车图资源包（GET + query data=；返回 OSS 上的 carbody-img/<hash>.zip 链接）。
  vehicleImageResource: 'vehicle/2.0/getImgResourceByVinWithOstype',
});

/**
 * 旧版 mp.ebanma.com 只读客户端常量（参考公开 morelive iOS 复刻的
 * LiveAPIClient.send / vehicleImageResource；2026-12-25 抓包资料）。
 *
 * 车图资源接口是 GET + query `data=`，认证用 swapToken（token 头）与
 * saicUserId（userid 头），参考实现不带 sign 头。客户端头沿用参考实现的 iOS 取值；
 * Uuid 使用本服务 deviceId（参考实现为随机 UUID v4）。未在 Android 真机复测。
 */
export const LEGACY_MP_CONFIG = Object.freeze({
  appType: 'mgapp',
  brandCode: '2',
  appId: 'MG',
  versionCode: '2.2.9',
  channelID: 'MG',
  os: 'iOS',
  osVersion: '18.0',
  model: 'ehs',
  acceptLanguage: 'zh-cn',
  clientId: 'App',
  userAgent: 'MGProject_PD/2.2.9 (iPhone; iOS 18.0; Scale/3.00)',
  accept: 'application/json',
  contentType: 'application/x-www-form-urlencoded',
  imageOstype: 'IOS',
  imageAppVersion: '2.0',
});

export const ZONE_PATHS = Object.freeze({
  currentVehicle: '/car/api/app/currentVehicle',
  vehicleStatus: '/biz/cvl/digitalMapping/queryMappingData',
  energyConfigPrefix: '/cid/dict-mode-config/find-config-By-function-code-vin',
  energyAccumulatePrefix: '/cid/comprehensive-data/find-accumulate-data',
  energySummary: '/cid/comprehensive-data/query',
  energyTrend: '/cid/comprehensive-data/find-energy-consumption',
  drivingBehavior: '/cid/driving-behavior/find-performance',
  chargingBehavior: '/cid/charging-behavior-analysis/query',
});

/**
 * Zone 凭据预设（来源：公开抓包资料；完整值只存在于服务端）：
 * - mg_app：MG_APP 生产常量；桌面 README 的网页 POC 用其验证过车辆/车况/六个能耗接口。
 * - mg_live：MGLite 公开资料的 MG Live 常量；MGLite 用其对真实抓包 3/3 命中。
 * 本机均未做真车复测。
 */
export const ZONE_PRESETS = Object.freeze({
  mg_app: Object.freeze({
    key: 'mg_app',
    name: 'MG_APP',
    appKey: 'f0935eb92fb343ce822b12f7d9f32d73',
    appSecret: '4ab61ec39f374823af1b7e8e4517f78d',
    nonceLength: 16,
  }),
  mg_live: Object.freeze({
    key: 'mg_live',
    name: 'MG Live',
    appKey: 'a253c4c1a5e54a21826d1a6fa87b21b8',
    appSecret: '6a09bb55e9fe48a5a4c373c58b2f5f2b',
    nonceLength: 20,
  }),
});

export const ZONE_HEADER_VALUES = Object.freeze({
  brand: 'MG',
  tenantCode: 'R_Tenant',
  channel: 'APP',
  sdkVersionName: '1.0.0',
  sdkVersionCode: '1382',
  xVersion: '4.0.0',
  userType: '2',
  source: 'app',
  platform: 'Android',
  osVersion: '1',
  deviceVersion: '16',
  deviceType: '2',
  deviceName: '1',
  deviceScreen: '1',
  jsonContentType: 'application/json; charset=UTF-8',
});

export const DEFAULT_ZONE_PRESET = 'mg_app';
export const DEFAULT_TOKEN_STYLE = 'raw';
export const DEFAULT_PORT = 8791;
export const UPSTREAM_TIMEOUT_MS = 20000;
export const MAX_BODY_BYTES = 256 * 1024;

export const SUPPORTED_ENV_KEYS = Object.freeze([
  'MG_ZONE_PRESET',
  'MG_ZONE_APP_KEY',
  'MG_ZONE_APP_SECRET',
  'MG_ZONE_TOKEN_STYLE',
  'PORT',
  'MG_DEVICE_ID',
]);

export class ConfigError extends Error {
  constructor(message) {
    super(message);
    this.name = 'ConfigError';
    this.code = 'CONFIG_ERROR';
  }
}

export class CliError extends Error {
  constructor(message) {
    super(message);
    this.name = 'CliError';
    this.code = 'CLI_ERROR';
  }
}

function firstNonEmpty(...values) {
  for (const value of values) {
    if (value === undefined || value === null) continue;
    const s = String(value).trim();
    if (s) return s;
  }
  return '';
}

function normalizePresetKey(raw) {
  const s = String(raw ?? '').trim().toLowerCase();
  if (!s) return DEFAULT_ZONE_PRESET;
  if (['mg_app', 'mg-app', 'mgapp', 'app'].includes(s)) return 'mg_app';
  if (['mg_live', 'mg-live', 'mglive', 'live'].includes(s)) return 'mg_live';
  throw new ConfigError('MG_ZONE_PRESET 仅支持 mg_app（默认）或 mg_live');
}

function normalizeTokenStyle(raw) {
  const s = String(raw ?? '').trim().toLowerCase();
  if (!s) return DEFAULT_TOKEN_STYLE;
  if (s === 'raw' || s === 'bearer') return s;
  throw new ConfigError('MG_ZONE_TOKEN_STYLE 仅支持 raw（默认）或 bearer');
}

function normalizePort(raw, { allowZero = false } = {}) {
  const s = String(raw ?? '').trim();
  if (!s) return DEFAULT_PORT;
  if (!/^\d+$/.test(s)) throw new ConfigError('PORT 必须是整数');
  const port = Number(s);
  const min = allowZero ? 0 : 1;
  if (port < min || port > 65535) {
    throw new ConfigError(`PORT 必须在 ${min}-65535 之间`);
  }
  return port;
}

function normalizeDeviceId(raw) {
  const s = String(raw ?? '').trim();
  if (!s) return randomBytes(16).toString('hex');
  if (!/^[0-9A-Za-z_-]{8,64}$/.test(s)) {
    throw new ConfigError('MG_DEVICE_ID 必须是 8-64 位字母/数字/下划线/连字符');
  }
  return s;
}

/**
 * 解析配置：显式 overrides（CLI）> 进程环境变量 > 默认值。
 * 默认：MG_APP + raw x-token + 16 位 nonce + 20s 超时 + 127.0.0.1:8791。
 */
export function resolveConfig({ env = process.env, overrides = {} } = {}) {
  const get = (key) => {
    if (Object.prototype.hasOwnProperty.call(overrides, key)) return overrides[key];
    return env ? env[key] : undefined;
  };

  const presetKey = normalizePresetKey(get('MG_ZONE_PRESET'));
  const preset = ZONE_PRESETS[presetKey];
  const appKey = firstNonEmpty(get('MG_ZONE_APP_KEY'), preset.appKey);
  const appSecret = firstNonEmpty(get('MG_ZONE_APP_SECRET'), preset.appSecret);
  const tokenStyle = normalizeTokenStyle(get('MG_ZONE_TOKEN_STYLE'));
  const port = normalizePort(get('PORT'), { allowZero: true });
  const deviceId = normalizeDeviceId(get('MG_DEVICE_ID'));

  return {
    presetKey,
    presetName: preset.name,
    appKey,
    appSecret,
    nonceLength: preset.nonceLength,
    tokenStyle,
    port,
    host: '127.0.0.1',
    deviceId,
    timeoutMs: UPSTREAM_TIMEOUT_MS,
    maxBodyBytes: MAX_BODY_BYTES,
  };
}

/** 可安全返回浏览器的配置摘要（不含任何密钥/完整设备号）。 */
export function summarizeConfig(config) {
  return {
    zonePreset: config.presetName,
    zonePresetKey: config.presetKey,
    tokenStyle: config.tokenStyle,
    nonceLength: config.nonceLength,
    appKeyMasked: maskSecret(config.appKey),
    appSecret: {
      configured: Boolean(config.appSecret),
      length: config.appSecret ? config.appSecret.length : 0,
    },
    deviceIdMasked: maskDeviceId(config.deviceId),
    timeoutMs: config.timeoutMs,
    hosts: {
      banmaApi: BANMA_API_HOST,
      legacyMp: BANMA_LEGACY_HOST,
      zone: ZONE_HOST,
    },
    loginFieldDefault: 'mobile',
    loginAttemptsPerStart: 1,
    bind: '127.0.0.1',
  };
}

/** 解析命令行参数；未知选项只回显选项名，不回显可能含密钥的取值。 */
export function parseCliArgs(argv = []) {
  const overrides = {};
  let help = false;

  const readValue = (arg, index) => {
    if (arg.includes('=')) {
      const value = arg.slice(arg.indexOf('=') + 1);
      if (!value) throw new CliError(`参数 ${arg.slice(0, arg.indexOf('='))} 缺少取值`);
      return { value, nextIndex: index };
    }
    const value = argv[index + 1];
    if (value === undefined || value.startsWith('--')) {
      throw new CliError(`参数 ${arg} 缺少取值`);
    }
    return { value, nextIndex: index + 1 };
  };

  for (let i = 0; i < argv.length; i += 1) {
    const arg = String(argv[i]);
    if (arg === '--help' || arg === '-h') {
      help = true;
      continue;
    }
    if (arg === '--env' || arg.startsWith('--env=')) {
      const { value, nextIndex } = readValue(arg, i);
      i = nextIndex;
      const eq = value.indexOf('=');
      if (eq <= 0) throw new CliError('--env 需要 KEY=VALUE 形式');
      const key = value.slice(0, eq).trim();
      const val = value.slice(eq + 1);
      if (!/^[A-Z][A-Z0-9_]*$/.test(key)) throw new CliError('--env 的键名不合法（应为大写字母/数字/下划线）');
      if (!SUPPORTED_ENV_KEYS.includes(key)) {
        throw new CliError(`不支持的 --env 键：${key}（支持：${SUPPORTED_ENV_KEYS.join(', ')}）`);
      }
      overrides[key] = val;
      continue;
    }
    if (arg === '--port' || arg.startsWith('--port=')) {
      const { value, nextIndex } = readValue(arg, i);
      i = nextIndex;
      if (!/^\d+$/.test(value) || Number(value) < 1 || Number(value) > 65535) {
        throw new CliError('--port 必须是 1-65535 的整数');
      }
      overrides.PORT = value;
      continue;
    }
    if (arg === '--device-id' || arg.startsWith('--device-id=')) {
      const { value, nextIndex } = readValue(arg, i);
      i = nextIndex;
      if (!/^[0-9A-Za-z_-]{8,64}$/.test(value)) {
        throw new CliError('--device-id 必须是 8-64 位字母/数字/下划线/连字符');
      }
      overrides.MG_DEVICE_ID = value;
      continue;
    }
    throw new CliError(`未知参数：${arg.startsWith('-') ? arg.split('=')[0] : '位置参数'}`);
  }

  return { help, overrides };
}

export function usageText() {
  return [
    'MG Go 本机网页验证台（只读协议逐步验证）',
    '',
    '用法：',
    '  node web-verify/server.mjs [--port 8791] [--device-id <32位hex或自定义ID>] [--env KEY=VALUE]...',
    '',
    '选项：',
    '  --port <N>                 监听端口（默认 8791；仅绑定 127.0.0.1；也可用 PORT）',
    '  --device-id <ID>           固定 deviceId（8-64 位字母/数字/下划线/连字符；默认每次启动随机生成）',
    '  --env KEY=VALUE            覆盖配置，可重复：',
    '                               MG_ZONE_PRESET=mg_app|mg_live（默认 mg_app）',
    '                               MG_ZONE_APP_KEY=<key>  MG_ZONE_APP_SECRET=<secret>',
    '                               MG_ZONE_TOKEN_STYLE=raw|bearer（默认 raw）',
    '                               PORT=<port>  MG_DEVICE_ID=<id>',
    '  -h, --help                 显示本帮助',
    '',
    '环境变量：同名配置也可通过进程环境变量提供；命令行 --env/--port/--device-id 优先。',
    '',
    '安全提示：',
    '  - 服务只监听 127.0.0.1；会话与 token 仅保存在 Node 进程内存，不落盘、不写日志；Ctrl+C 即清空。',
    '  - 每次启动服务最多发起 1 次 loginV2 真实请求（无论成败）；失败后需重启服务才能再试。',
    '  - 真实登录可能挤掉同一账号的手机 MG Live；仅使用本人账号；只读；风险自担。',
    '  - 默认登录字段为 mobile（不是 mobilePhone）；默认 Zone 预设 MG_APP + x-token raw。',
    '  - 所有返回浏览器的响应与诊断摘要均已脱敏（token/密码/sign/cookie 隐藏；VIN/手机号部分遮罩）。',
  ].join('\n');
}
