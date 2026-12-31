// 上游只读客户端（服务端专用）：Banma 登录/令牌交换/旧版列表 + Zone 车辆/车况/六个能耗接口。
// 与 App 的请求构造、签名与错误分类保持一致：
// - 仅 HTTPS（测试可显式 allowInsecureUpstream 指向本机 mock）；
// - fetch 超时 20s（可注入 timeoutMs）；redirect: manual（3xx 视为协议错误，不跟随）；
// - 不自动重试、不自动切换字段；错误消息脱敏；
// - 返回 request/response 均为已脱敏摘要；原始 JSON 单独放 rawJson，由 server 解析后立即丢弃。

import { randomInt } from 'node:crypto';
import {
  BANMA_API_HOST,
  BANMA_API_PREFIX,
  BANMA_CONFIG,
  BANMA_LEGACY_HOST,
  BANMA_PATHS,
  ConfigError,
  LEGACY_MP_CONFIG,
  UPSTREAM_TIMEOUT_MS,
  ZONE_HOST,
  ZONE_PATHS,
} from './config.mjs';
import {
  InputError,
  authorizeZoneToken,
  banmaSign,
  buildEnergySpec,
  buildVehicleImagePayload,
  buildZoneHeaders,
  encodeRfc3986,
  formEncode,
  makeBanmaNonce,
  makeZoneNonce,
  zoneSign,
} from './protocol.mjs';
import {
  redactText,
  sanitizeMessage,
  sanitizeRawResponseText,
  sanitizeRequestSummary,
} from './redact.mjs';
import { parseLoginFields, parseExchangeFields, parseVehicles } from './parse.mjs';

const AUTH_CODES = new Set(['401', '14101', '14102', '14103', '14108']);
const AUTH_KEYWORDS = [
  '登录失效',
  '登录已失效',
  '登录已过期',
  '登录过期',
  '登录状态失效',
  '账号已失效',
  '请重新登录',
  '重新登录',
  '令牌失效',
  '令牌为空',
  '未登录',
  'token失效',
  'token expired',
  'token过期',
  'invalid token',
  'unauthorized',
  'session expired',
];

export function isAuthCode(code) {
  return AUTH_CODES.has(String(code ?? '').trim());
}

export function isAuthMessage(message) {
  const s = String(message ?? '').toLowerCase();
  if (!s) return false;
  return AUTH_KEYWORDS.some((k) => s.includes(k));
}

function codeString(value) {
  if (value === null || value === undefined) return '';
  if (typeof value === 'string') return value.trim();
  if (typeof value === 'number' && Number.isFinite(value)) return String(value);
  if (typeof value === 'boolean') return String(value);
  return '';
}

function firstCode(obj) {
  if (!obj || typeof obj !== 'object') return '';
  const err = obj.err_resp;
  if (err && typeof err === 'object') {
    const c = codeString(err.code);
    if (c) return c;
  }
  const c = codeString(obj.code);
  if (c) return c;
  return codeString(obj.resultCode);
}

function firstMessageFrom(obj) {
  if (!obj || typeof obj !== 'object') return '';
  const err = obj.err_resp;
  if (err && typeof err === 'object') {
    for (const key of ['msg', 'message', 'desc', 'errorMsg', 'error']) {
      const v = obj.err_resp[key];
      if (typeof v === 'string' && v.trim()) return v;
    }
  }
  for (const key of ['msg', 'message', 'resultMsg', 'desc', 'errorMsg', 'error']) {
    const v = obj[key];
    if (typeof v === 'string' && v.trim()) return v;
  }
  if (obj.data && typeof obj.data === 'object' && !Array.isArray(obj.data)) {
    for (const key of ['msg', 'message', 'resultMsg', 'desc', 'errorMsg', 'error']) {
      const v = obj.data[key];
      if (typeof v === 'string' && v.trim()) return v;
    }
  }
  return '';
}

function classify(code, rawMessage) {
  const message = sanitizeMessage(rawMessage);
  if (isAuthCode(code) || isAuthMessage(message)) {
    return {
      ok: false,
      kind: 'auth',
      code: code || null,
      message: '登录已失效，请重新登录',
    };
  }
  const fallback = code ? `请求失败（业务码 ${code}），请稍后重试` : '请求失败，请稍后重试';
  return { ok: false, kind: 'business', code: code || null, message: message || fallback };
}

/**
 * 判定响应 envelope 是否成功（与 App 一致）：
 * - Banma/旧版：err_resp；code/resultCode 允许 0/200；success/loginResult=false 视为失败。
 * - Zone/能耗：err_resp；code 若存在必须为 200（code=0 视为业务失败）；resultCode 0/200 宽容。
 * 返回 {ok, kind, code, message}（不包含 httpStatus，由调用方补充）。
 */
export function analyzeEnvelope(layer, obj) {
  if (obj === null || typeof obj !== 'object' || Array.isArray(obj)) {
    return { ok: false, kind: 'protocol', code: null, message: '响应不是 JSON 对象' };
  }
  const err = obj.err_resp;
  if (err && typeof err === 'object' && !Array.isArray(err) && Object.keys(err).length > 0) {
    const code = codeString(err.code);
    const msg =
      ['msg', 'message', 'desc', 'errorMsg', 'error']
        .map((k) => (typeof err[k] === 'string' ? err[k].trim() : ''))
        .find(Boolean) || firstMessageFrom(obj);
    if (code || msg) {
      if (code !== '0' && code !== '200') return classify(code, msg);
    }
  }

  if (layer === 'banma') {
    for (const key of ['code', 'resultCode']) {
      const code = codeString(obj[key]);
      if (!code) continue;
      if (code === '0' || code === '200') continue;
      return classify(code, firstMessageFrom(obj));
    }
    if (obj.data && typeof obj.data === 'object' && !Array.isArray(obj.data)) {
      const data = obj.data;
      if (data.loginResult === false || data.success === false || data.isSuccess === false) {
        return classify(
          codeString(data.code ?? data.errorCode),
          firstMessageFrom(data) || firstMessageFrom(obj),
        );
      }
    }
    if (obj.success === false || obj.isSuccess === false) {
      return classify(firstCode(obj), firstMessageFrom(obj));
    }
    return { ok: true, kind: null, code: firstCode(obj) || null, message: null };
  }

  // Zone / 能耗
  const code = codeString(obj.code);
  const resultCode = codeString(obj.resultCode);
  if (code && code !== '200') return classify(code, firstMessageFrom(obj));
  if (resultCode && resultCode !== '0' && resultCode !== '200') {
    return classify(resultCode, firstMessageFrom(obj));
  }
  if (obj.success === false || obj.isSuccess === false) {
    return classify(code || resultCode, firstMessageFrom(obj));
  }
  return { ok: true, kind: null, code: code || resultCode || null, message: null };
}

/** 非 2xx HTTP 状态 → 错误分类（与 App 的错误映射一致）。 */
export function httpStatusAnalysis(status, rawJson) {
  const upstreamCode = rawJson && typeof rawJson === 'object' ? firstCode(rawJson) : '';
  const code = upstreamCode || String(status);
  const upstreamMessage = sanitizeMessage(rawJson && typeof rawJson === 'object' ? firstMessageFrom(rawJson) : '');
  if (status === 401) {
    return { ok: false, kind: 'auth', code, message: '登录已失效，请重新登录' };
  }
  if (status === 408) {
    return { ok: false, kind: 'timeout', code, message: upstreamMessage || '请求超时（HTTP 408），请稍后重试' };
  }
  let kind;
  let fallback;
  if (status === 400) {
    kind = 'business';
    fallback = '请求参数有误（HTTP 400），请检查输入后重试';
  } else if (status === 403) {
    kind = 'business';
    fallback = '请求被拒绝（HTTP 403），请确认账号权限';
  } else if (status === 404) {
    kind = 'protocol';
    fallback = '接口不存在（HTTP 404），应用可能需要更新';
  } else if (status === 409) {
    kind = 'business';
    fallback = '请求冲突（HTTP 409），请稍后重试';
  } else if (status === 422) {
    kind = 'business';
    fallback = '请求参数无法处理（HTTP 422），请检查输入';
  } else if (status === 429) {
    kind = 'business';
    fallback = '请求过于频繁（HTTP 429），请稍后再试';
  } else if (status >= 500 && status < 600) {
    kind = 'protocol';
    fallback = `服务暂时不可用（HTTP ${status}），请稍后重试`;
  } else if (status >= 300 && status < 400) {
    kind = 'protocol';
    fallback = `请求被重定向（HTTP ${status}），已停止访问`;
  } else if (status >= 400 && status < 500) {
    kind = 'business';
    fallback = `请求失败（HTTP ${status}），请稍后重试`;
  } else {
    kind = 'protocol';
    fallback = `请求失败（HTTP ${status}）`;
  }
  return { ok: false, kind, code, message: upstreamMessage || fallback };
}

function safeErrorCode(error) {
  const candidates = [error?.cause?.code, error?.code, error?.name];
  for (const c of candidates) {
    if (typeof c === 'string' && /^[A-Za-z0-9_]{1,48}$/.test(c)) return c;
  }
  return '';
}

function validateBaseUrl(name, value, allowInsecureUpstream) {
  let parsed;
  try {
    parsed = new URL(String(value ?? ''));
  } catch {
    throw new ConfigError(`上游地址 ${name} 不合法`);
  }
  if (parsed.protocol !== 'https:' && !allowInsecureUpstream) {
    throw new ConfigError(`上游地址 ${name} 必须使用 HTTPS`);
  }
  if (parsed.protocol !== 'https:' && parsed.protocol !== 'http:') {
    throw new ConfigError(`上游地址 ${name} 协议不受支持`);
  }
  return parsed.toString().replace(/\/+$/, '');
}

/**
 * 创建上游只读客户端。
 * @param {object} options
 * @param {object} options.config resolveConfig() 结果
 * @param {string} options.deviceId
 * @param {() => Date} [options.now]
 * @param {Function} [options.fetchImpl]
 * @param {{banmaApi?:string, legacyMp?:string, zone?:string}} [options.baseUrls] 仅测试使用
 * @param {number} [options.timeoutMs]
 * @param {boolean} [options.allowInsecureUpstream] 仅测试使用（允许 http mock）
 * @param {(max:number)=>number} [options.randomIntFn] 仅测试使用（可确定性 nonce）
 */
export function createUpstream(options = {}) {
  const config = options.config;
  if (!config || !config.appKey || !config.appSecret) {
    throw new ConfigError('createUpstream 需要已解析的 config');
  }
  const deviceId = String(options.deviceId ?? config.deviceId ?? '').trim();
  if (!deviceId) throw new ConfigError('deviceId 不能为空');
  const now = typeof options.now === 'function' ? options.now : () => new Date();
  const fetchImpl = options.fetchImpl ?? globalThis.fetch;
  if (typeof fetchImpl !== 'function') {
    throw new ConfigError('当前 Node 环境缺少 fetch（需要 Node.js 20+）');
  }
  const allowInsecureUpstream = options.allowInsecureUpstream === true;
  const timeoutMs =
    Number.isFinite(options.timeoutMs) && options.timeoutMs > 0
      ? Math.trunc(options.timeoutMs)
      : UPSTREAM_TIMEOUT_MS;
  const randomIntFn = typeof options.randomIntFn === 'function' ? options.randomIntFn : randomInt;

  const baseUrls = {
    banmaApi: validateBaseUrl('banmaApi', options.baseUrls?.banmaApi ?? BANMA_API_HOST, allowInsecureUpstream),
    legacyMp: validateBaseUrl('legacyMp', options.baseUrls?.legacyMp ?? BANMA_LEGACY_HOST, allowInsecureUpstream),
    zone: validateBaseUrl('zone', options.baseUrls?.zone ?? ZONE_HOST, allowInsecureUpstream),
  };

  async function execute({ method, url, headers, body, displayBody, displayUrl = null, layer }) {
    const request = sanitizeRequestSummary({
      method,
      url: displayUrl ?? url,
      headers,
      body: displayBody ?? null,
    });
    let parsedUrl;
    try {
      parsedUrl = new URL(url);
    } catch {
      return {
        request,
        response: null,
        rawJson: null,
        analysis: { ok: false, kind: 'protocol', code: null, message: '请求地址不合法', httpStatus: null, elapsedMs: 0 },
      };
    }
    if (parsedUrl.protocol !== 'https:' && !allowInsecureUpstream) {
      return {
        request,
        response: null,
        rawJson: null,
        analysis: { ok: false, kind: 'protocol', code: null, message: '仅允许 HTTPS 上游请求', httpStatus: null, elapsedMs: 0 },
      };
    }

    const startedAt = Date.now();
    let response;
    try {
      response = await fetchImpl(url, {
        method,
        headers,
        body: body === null || body === undefined ? undefined : body,
        redirect: 'manual',
        signal: AbortSignal.timeout(timeoutMs),
      });
    } catch (error) {
      const elapsedMs = Date.now() - startedAt;
      const isTimeout = error?.name === 'TimeoutError' || error?.name === 'AbortError';
      if (isTimeout) {
        return {
          request,
          response: null,
          rawJson: null,
          analysis: {
            ok: false,
            kind: 'timeout',
            code: null,
            message: `请求超时（${Math.round(timeoutMs / 1000)}s）`,
            httpStatus: null,
            elapsedMs,
          },
        };
      }
      const code = safeErrorCode(error);
      return {
        request,
        response: null,
        rawJson: null,
        analysis: {
          ok: false,
          kind: 'network',
          code: code || null,
          message: `网络请求失败${code ? `（${redactText(code)}）` : ''}`,
          httpStatus: null,
          elapsedMs,
        },
      };
    }

    let rawText = '';
    try {
      rawText = await response.text();
    } catch (error) {
      const elapsedMs = Date.now() - startedAt;
      return {
        request,
        response: { httpStatus: response.status, isJson: false, text: '' },
        rawJson: null,
        analysis: {
          ok: false,
          kind: 'network',
          code: safeErrorCode(error) || null,
          message: '读取上游响应失败',
          httpStatus: response.status,
          elapsedMs,
        },
      };
    }

    const elapsedMs = Date.now() - startedAt;
    let rawJson = null;
    let parsedOk = false;
    try {
      rawJson = JSON.parse(rawText);
      parsedOk = true;
    } catch {
      rawJson = null;
    }
    const objectJson = parsedOk && rawJson !== null && typeof rawJson === 'object' && !Array.isArray(rawJson);
    const cleaned = sanitizeRawResponseText(rawText);
    const responseForBrowser = {
      httpStatus: response.status,
      isJson: cleaned.isJson,
      text: cleaned.text,
    };

    let analysis;
    if (response.status < 200 || response.status >= 300) {
      analysis = httpStatusAnalysis(response.status, objectJson ? rawJson : null);
    } else if (!objectJson) {
      analysis = {
        ok: false,
        kind: 'protocol',
        code: String(response.status),
        message: `服务端响应格式异常（HTTP ${response.status}）`,
      };
    } else {
      analysis = analyzeEnvelope(layer, rawJson);
    }
    analysis = {
      ...analysis,
      httpStatus: response.status,
      elapsedMs,
    };

    return {
      request,
      response: responseForBrowser,
      rawJson: parsedOk ? rawJson : null,
      analysis,
    };
  }

  function banmaRequest({ hostKey, path, payload, loginRequest = false, authToken = null, legacyUserId = null }) {
    if (!payload || typeof payload !== 'object' || Array.isArray(payload)) {
      throw new InputError('Banma 请求体必须是 JSON 对象');
    }
    const timestamp = String(now().getTime());
    const dataJson = JSON.stringify(payload);
    const sign = banmaSign({ path, timestamp, data: dataJson });
    const headers = {
      'Content-Type': BANMA_CONFIG.formContentType,
      timestamp,
      'app-type': BANMA_CONFIG.appType,
      sign,
      brandCode: BANMA_CONFIG.brandCode,
      appId: BANMA_CONFIG.appId,
    };
    if (loginRequest) {
      headers['X-client-id'] = 'App';
      headers['versionCode'] = BANMA_CONFIG.versionCode;
      headers['channelID'] = BANMA_CONFIG.channelId;
      headers['os'] = BANMA_CONFIG.osName;
      headers['Accept-Language'] = 'zh-cn';
      headers['Uuid'] = deviceId;
    }
    if (authToken) headers.token = String(authToken);
    if (legacyUserId) headers.userid = String(legacyUserId);
    const url = `${baseUrls[hostKey]}${BANMA_API_PREFIX}/${String(path).replace(/^\/+/, '')}`;
    const body = formEncode(dataJson);
    return execute({ method: 'POST', url, headers, body, displayBody: payload, layer: 'banma' });
  }

  function zoneRequest({ path, method, body = null, zoneAccessToken, vinHeader = null }) {
    const token = String(zoneAccessToken ?? '').trim();
    if (!token) throw new InputError('缺少 zoneAccessToken（请先完成令牌交换）');
    const httpMethod = String(method).toUpperCase();
    const timestamp = String(now().getTime());
    const nonce = makeZoneNonce(timestamp, config.nonceLength, randomIntFn);
    const sign = zoneSign({
      nonce,
      timestamp,
      method: httpMethod,
      path,
      appKey: config.appKey,
      appSecret: config.appSecret,
    });
    const headers = buildZoneHeaders({
      method: httpMethod,
      path,
      timestamp,
      nonce,
      sign,
      token: authorizeZoneToken(token, config.tokenStyle),
      appKey: config.appKey,
      deviceId,
      includeVin: vinHeader,
    });
    const url = `${baseUrls.zone}${path}`;
    const bodyText = httpMethod === 'GET' || body === null ? null : JSON.stringify(body);
    return execute({
      method: httpMethod,
      url,
      headers,
      body: bodyText,
      displayBody: body,
      layer: 'zone',
    });
  }

  return {
    config,
    deviceId,
    baseUrls,
    timeoutMs,

    /** loginV2：payload 由调用方先构造好（含 nonce），以便在消耗登录机会前完成校验。 */
    async login(payload) {
      return banmaRequest({
        hostKey: 'banmaApi',
        path: BANMA_PATHS.loginV2,
        payload,
        loginRequest: true,
      });
    },

    /** getOutSideServiceToken：payload 由调用方构造（含 loginToken 与 nonce）。 */
    async exchange(payload) {
      return banmaRequest({
        hostKey: 'banmaApi',
        path: BANMA_PATHS.outsideServiceToken,
        payload,
      });
    },

    /** 旧版 findBoundVehicleList：token=swapToken、userid=saicUserId；data 仅 nonce。 */
    async findBoundVehicles({ swapToken, saicUserId } = {}) {
      return banmaRequest({
        hostKey: 'legacyMp',
        path: BANMA_PATHS.findBoundVehicleList,
        payload: { nonce: makeBanmaNonce() },
        authToken: swapToken,
        legacyUserId: saicUserId,
      });
    },

    /**
     * 官方车图资源（旧版 mp 只读）：
     * GET vehicle/2.0/getImgResourceByVinWithOstype?data={vin,ostype,appVersion,appId,timestamp,token}
     * 认证用 swapToken（token 头）与 saicUserId（userid 头）；参考公开 morelive 实现。
     * 请求摘要的 URL 只展示 path（data 含 token，禁止进入浏览器响应）。
     */
    async vehicleImage({ swapToken, saicUserId, vin } = {}) {
      const token = String(swapToken ?? '').trim();
      if (!token) throw new InputError('缺少 swapToken（请先完成令牌交换）');
      const v = String(vin ?? '').trim();
      if (!v) throw new InputError('车辆 VIN 不能为空');
      const timestamp = String(now().getTime());
      const payload = buildVehicleImagePayload({ vin: v, swapToken: token, timestamp });
      const dataJson = JSON.stringify(payload);
      const path = BANMA_PATHS.vehicleImageResource;
      const query = `data=${encodeRfc3986(dataJson)}`;
      const url = `${baseUrls.legacyMp}${BANMA_API_PREFIX}/${path}?${query}`;
      const headers = {
        'Content-Type': LEGACY_MP_CONFIG.contentType,
        Accept: LEGACY_MP_CONFIG.accept,
        token,
        brandCode: LEGACY_MP_CONFIG.brandCode,
        appId: LEGACY_MP_CONFIG.appId,
        'app-type': LEGACY_MP_CONFIG.appType,
        versionCode: LEGACY_MP_CONFIG.versionCode,
        channelID: LEGACY_MP_CONFIG.channelID,
        os: LEGACY_MP_CONFIG.os,
        osVersion: LEGACY_MP_CONFIG.osVersion,
        Model: LEGACY_MP_CONFIG.model,
        'Accept-Language': LEGACY_MP_CONFIG.acceptLanguage,
        timestamp,
        'X-client-id': LEGACY_MP_CONFIG.clientId,
        Uuid: deviceId,
        'User-Agent': LEGACY_MP_CONFIG.userAgent,
      };
      const uid = String(saicUserId ?? '').trim();
      if (uid) headers.userid = uid;
      return execute({
        method: 'GET',
        url,
        headers,
        body: null,
        displayBody: payload,
        displayUrl: `${baseUrls.legacyMp}${BANMA_API_PREFIX}/${path}?data=[已隐藏]`,
        layer: 'banma',
      });
    },

    /** Zone currentVehicle（无 body）。 */
    async currentVehicle({ zoneAccessToken } = {}) {
      return zoneRequest({
        path: ZONE_PATHS.currentVehicle,
        method: 'POST',
        zoneAccessToken,
      });
    },

    /** Zone queryMappingData：JSON {"vin": ...}，带 vin 头。 */
    async vehicleStatus({ zoneAccessToken, vin } = {}) {
      const v = String(vin ?? '').trim();
      if (!v) throw new InputError('车辆 VIN 不能为空');
      return zoneRequest({
        path: ZONE_PATHS.vehicleStatus,
        method: 'POST',
        body: { vin: v },
        zoneAccessToken,
        vinHeader: v,
      });
    },

    /** 六个能耗只读接口（config/accumulate/summary/trend/driving/charging）。 */
    async energy({ zoneAccessToken, kind, vin, month, pt, code, updateTime, isAiSmartDriving } = {}) {
      const current = now();
      const spec = buildEnergySpec({
        kind,
        vin,
        month,
        pt,
        code,
        updateTime,
        isAiSmartDriving,
        now: current,
      });
      const result = await zoneRequest({
        path: spec.path,
        method: spec.method,
        body: spec.body,
        zoneAccessToken,
      });
      return { ...result, meta: spec.meta };
    },
  };
}

// 便于上游单元测试复用字段解析（server 也会从 parse.mjs 直接 import）。
export { parseLoginFields, parseExchangeFields, parseVehicles };
