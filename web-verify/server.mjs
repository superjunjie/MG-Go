#!/usr/bin/env node
// MG Go 本机网页验证台 · 服务端（Node.js 20+，零 npm 依赖）
//
// 职责：
// - 仅监听 127.0.0.1：静态页面 + 本机 JSON API；
// - 会话/token 只保存在 Node 进程内存，不落盘、不写日志；Ctrl+C 即清空；
// - 每次启动最多 1 次 loginV2 请求（无论成败）；不自动重试、不自动切换字段；
// - 默认登录体字段 mobile（不是 mobilePhone），默认 Zone 预设 MG_APP + x-token raw；
// - 所有返回浏览器的响应/请求摘要/原始响应/诊断摘要均先脱敏（token/密码/sign/cookie 隐藏；VIN/手机号部分遮罩）。

import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

import {
  BANMA_LEGACY_HOST,
  BANMA_API_HOST,
  MAX_BODY_BYTES,
  UPSTREAM_TIMEOUT_MS,
  ZONE_HOST,
  parseCliArgs,
  resolveConfig,
  summarizeConfig,
  usageText,
} from './lib/config.mjs';
import {
  ENERGY_KINDS,
  ENERGY_KIND_META,
  EXCHANGE_VARIANTS,
  LOGIN_VARIANTS,
  PayloadError,
  TemplateError,
  InputError,
  buildExchangePayload,
  buildLoginPayload,
  makeBanmaNonce,
} from './lib/protocol.mjs';
import { createUpstream } from './lib/upstream.mjs';
import {
  parseExchangeFields,
  parseLoginFields,
  parseVehicleImageUrl,
  parseVehicles,
} from './lib/parse.mjs';
import { extractEnergy, extractStatus } from './lib/extract.mjs';
import {
  maskDeviceId,
  maskName,
  maskPhone,
  maskPlate,
  maskTokenInfo,
  maskVin,
  redactText,
  sanitizeMessage,
} from './lib/redact.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PUBLIC_DIR = path.join(__dirname, 'public');
const MAX_BODY_LIMIT = MAX_BODY_BYTES;
const JSON_TYPE = 'application/json; charset=utf-8';
const STATIC_ROUTES = new Map([
  ['/', { file: 'index.html', type: 'text/html; charset=utf-8' }],
  ['/index.html', { file: 'index.html', type: 'text/html; charset=utf-8' }],
  ['/styles.css', { file: 'styles.css', type: 'text/css; charset=utf-8' }],
  ['/app.js', { file: 'app.js', type: 'text/javascript; charset=utf-8' }],
]);
const SECURITY_HEADERS = Object.freeze({
  'X-Content-Type-Options': 'nosniff',
  'Referrer-Policy': 'no-referrer',
  'X-Frame-Options': 'DENY',
  'Cross-Origin-Opener-Policy': 'same-origin',
  'Permissions-Policy': 'camera=(), microphone=(), geolocation=()',
  'Content-Security-Policy':
    "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; font-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
});

const STATUS_LABEL = { ok: '成功', error: '失败', pending: '未执行' };

function pad2(n) {
  return String(n).padStart(2, '0');
}

function localMonth(date) {
  return `${date.getFullYear()}-${pad2(date.getMonth() + 1)}`;
}

function makeEnergySteps() {
  return Object.fromEntries(ENERGY_KINDS.map((k) => [k, { status: 'pending', energyKind: k }]));
}

function makeInitialSteps() {
  return {
    login: { status: 'pending' },
    exchange: { status: 'pending' },
    vehicles: { status: 'pending' },
    status: { status: 'pending' },
    energy: makeEnergySteps(),
    vehicleImage: { status: 'pending' },
  };
}

function relationLabel(relation) {
  if (relation === '1') return '车主';
  if (relation === '2') return '授权车辆';
  return '已绑定';
}

function fallbackResult(label) {
  return {
    request: null,
    response: null,
    rawJson: null,
    meta: undefined,
    analysis: {
      ok: false,
      kind: 'protocol',
      code: null,
      message: `${label}执行异常（已脱敏）`,
      httpStatus: null,
      elapsedMs: 0,
    },
  };
}

function describeAnalysis(analysis) {
  const a = analysis || {};
  const code = a.code ? `，code ${a.code}` : '';
  const message = a.message ? sanitizeMessage(a.message) : '';
  return `${a.kind || 'error'}${a.httpStatus ? ` HTTP ${a.httpStatus}` : ''}${code}${message ? `：${message}` : ''}`;
}

function statusSummary(values) {
  const parts = [];
  if (values.batteryPercent !== undefined) parts.push(`电量 ${values.batteryPercent}%`);
  if (values.rangeKm !== undefined) parts.push(`续航 ${values.rangeKm} km`);
  if (values.odometerKm !== undefined) parts.push(`里程 ${values.odometerKm} km`);
  if (values.isLocked !== undefined) parts.push(`门锁 ${values.isLocked ? '已锁' : '未锁'}`);
  if (values.isCharging !== undefined) parts.push(`充电 ${values.isCharging ? '中' : '未充电'}`);
  if (values.tires) {
    const t = values.tires;
    const vals = ['frontLeftBar', 'frontRightBar', 'rearLeftBar', 'rearRightBar']
      .map((k) => (t[k] !== undefined ? `${t[k]} bar` : '—'))
      .join(' / ');
    parts.push(`胎压 ${vals}`);
  }
  if (values.exteriorTempC !== undefined) parts.push(`车外 ${values.exteriorTempC}℃`);
  return parts;
}

function energySummaryParts(kind, values) {
  const parts = [];
  const add = (label, value, unit = '') => {
    if (value !== undefined && value !== null) parts.push(`${label} ${value}${unit ? ` ${unit}` : ''}`);
  };
  if (kind === 'config') {
    add('energyType', values.energyType);
    add('isAiSmartDriving', values.isAiSmartDriving);
    add('dataSource', values.dataSource);
  } else if (kind === 'accumulate') {
    add('累计里程', values.totalDistanceKm, 'km');
    add('累计耗电', values.totalEnergyKwh, 'kWh');
    add('累计充电', values.totalChargeKwh, 'kWh');
    add('平均电耗', values.avgConsumptionKwhPer100Km, 'kWh/100km');
    add('更新时间', values.updatedAt);
  } else if (kind === 'summary') {
    add('里程', values.distanceKm, 'km');
    add('总耗电', values.energyKwh, 'kWh');
    add('平均电耗', values.avgConsumptionKwhPer100Km, 'kWh/100km');
    add('充电量', values.chargeKwh, 'kWh');
    add('充电次数', values.chargeCount);
    add('均速', values.avgSpeedKmh, 'km/h');
    add('最高速', values.maxSpeedKmh, 'km/h');
    add('急加速', values.rapidAccelCount);
    add('急减速', values.rapidDecelCount);
    add('急转弯', values.rapidTurnCount);
  } else if (kind === 'trend') {
    add('天数', values.dayCount);
    add('首日', values.firstDay);
    add('末日', values.lastDay);
    add('合计耗电', values.totalEnergyKwh, 'kWh');
  } else if (kind === 'driving') {
    add('里程', values.distanceKm, 'km');
    add('均速', values.avgSpeedKmh, 'km/h');
    add('最高速', values.maxSpeedKmh, 'km/h');
    add('急加速', values.rapidAccelCount);
    add('急减速', values.rapidDecelCount);
    add('急转弯', values.rapidTurnCount);
    add('超速', values.overspeedCount);
    add('AI 里程', values.aiDrivingKm, 'km');
  } else if (kind === 'charging') {
    add('充电次数', values.chargeCount);
    add('充电量', values.chargedKwh, 'kWh');
    add('快充', values.fastCount);
    add('慢充', values.slowCount);
    add('充电天数', values.chargeDays);
    add('平均功率', values.avgPowerKw, 'kW');
    add('最大功率', values.maxPowerKw, 'kW');
  }
  return parts;
}

function readRequestBody(req, limit) {
  return new Promise((resolve) => {
    const declared = Number(req.headers['content-length'] ?? 0);
    if (Number.isFinite(declared) && declared > limit) {
      req.resume();
      resolve({ ok: false, reason: 'too_large' });
      return;
    }
    let size = 0;
    let settled = false;
    const chunks = [];
    req.on('data', (chunk) => {
      if (settled) return;
      size += chunk.length;
      if (size > limit) {
        settled = true;
        chunks.length = 0;
        req.resume();
        resolve({ ok: false, reason: 'too_large' });
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', () => {
      if (settled) return;
      settled = true;
      resolve({ ok: true, buffer: Buffer.concat(chunks) });
    });
    req.on('error', () => {
      if (settled) return;
      settled = true;
      resolve({ ok: false, reason: 'read_error' });
    });
  });
}

/**
 * 创建验证台应用（不自动监听；便于测试 `createWebVerifyApp` + http.createServer(app.handler)）。
 * options:
 * - config?: resolveConfig() 结果
 * - env?, overrides?: 未传 config 时用于 resolveConfig
 * - deviceId?: 覆盖 deviceId
 * - now?: () => Date（测试用固定时钟；影响 pt 回退与诊断时间）
 * - upstream?: 注入上游客户端（测试用）
 * - upstreamOptions?: 传给 createUpstream 的选项（baseUrls/fetchImpl/timeoutMs/allowInsecureUpstream 等）
 */
export function createWebVerifyApp(options = {}) {
  const resolved =
    options.config ??
    resolveConfig({ env: options.env ?? process.env, overrides: options.overrides ?? {} });
  const deviceId = String(options.deviceId ?? resolved.deviceId ?? '').trim();
  if (!deviceId) throw new Error('deviceId 不能为空');
  const config = {
    ...resolved,
    deviceId,
    timeoutMs: Number.isFinite(resolved.timeoutMs) ? resolved.timeoutMs : UPSTREAM_TIMEOUT_MS,
    maxBodyBytes: Number.isFinite(resolved.maxBodyBytes) ? resolved.maxBodyBytes : MAX_BODY_LIMIT,
  };
  const nowFn = typeof options.now === 'function' ? options.now : () => new Date();
  const upstream =
    options.upstream ??
    createUpstream({
      config,
      deviceId: config.deviceId,
      now: nowFn,
      ...(options.upstreamOptions ?? {}),
    });

  // 静态页面在启动时读入内存（仅 allowlist 文件，不提供目录遍历 / lib 访问）。
  const staticAssets = new Map();
  for (const [route, meta] of STATIC_ROUTES) {
    const filePath = path.join(PUBLIC_DIR, meta.file);
    staticAssets.set(route, {
      type: meta.type,
      body: fs.readFileSync(filePath),
    });
  }

  const state = {
    loginAttemptsUsed: 0,
    loginAttemptsMax: 1,
    session: null,
    vehicles: [],
    selectedVehicleId: null,
    steps: makeInitialSteps(),
    startedAt: nowFn().toISOString(),
    updatedAt: nowFn().toISOString(),
  };

  function touch() {
    state.updatedAt = nowFn().toISOString();
  }

  function phase() {
    if (!state.session?.loginToken) return 'idle';
    if (!state.session.zoneAccessToken) return 'logged_in';
    if (state.steps.energy && ENERGY_KINDS.some((k) => state.steps.energy[k].status !== 'pending')) {
      return 'energy';
    }
    if (state.steps.status.status !== 'pending') return 'status';
    if (state.vehicles.length > 0) return 'vehicles';
    return 'exchanged';
  }

  function publicVehicle(v) {
    return {
      id: v.id,
      vinMasked: maskVin(v.vin),
      modelName: v.modelName ?? null,
      seriesName: v.seriesName ?? null,
      plateMasked: v.plateNumber ? maskPlate(v.plateNumber) : null,
      relation: v.relation ?? null,
      relationLabel: relationLabel(v.relation),
      source: v.source,
    };
  }

  function publicVehicles() {
    return state.vehicles.map(publicVehicle);
  }

  function selectedVehicleInternal() {
    if (!state.selectedVehicleId) return null;
    return state.vehicles.find((v) => v.id === state.selectedVehicleId) ?? null;
  }

  function publicSession() {
    const s = state.session;
    const empty = { present: false, length: 0, prefix: '' };
    if (!s) {
      return {
        loggedIn: false,
        exchanged: false,
        loginToken: empty,
        swapToken: empty,
        saicUserId: empty,
        zoneAccessToken: empty,
        zoneUserId: empty,
        userId: empty,
        phoneMasked: '',
        nicknameMasked: null,
        expiresAt: null,
      };
    }
    return {
      loggedIn: Boolean(s.loginToken),
      exchanged: Boolean(s.zoneAccessToken),
      loginToken: maskTokenInfo(s.loginToken),
      swapToken: maskTokenInfo(s.swapToken),
      saicUserId: maskTokenInfo(s.saicUserId),
      zoneAccessToken: maskTokenInfo(s.zoneAccessToken),
      zoneUserId: maskTokenInfo(s.zoneUserId),
      userId: maskTokenInfo(s.userId),
      phoneMasked: s.phoneMasked || '',
      nicknameMasked: s.nickname || null,
      expiresAt: s.expiresAt || null,
    };
  }

  function configPublic() {
    const now = nowFn();
    return {
      ...summarizeConfig(config),
      loginVariants: LOGIN_VARIANTS,
      exchangeVariants: EXCHANGE_VARIANTS,
      energyKinds: ENERGY_KINDS.map((k) => ({ ...ENERGY_KIND_META[k] })),
      currentMonth: localMonth(now),
      defaultLoginVariant: 'default',
      defaultExchangeVariant: 'default',
      maxBodyBytes: config.maxBodyBytes,
    };
  }

  function sanitizeEnergyValues(kind, values) {
    if (!values || typeof values !== 'object') return {};
    const out = {};
    for (const [k, v] of Object.entries(values)) {
      if (typeof v === 'string') out[k] = redactText(v);
      else if (typeof v === 'number' || typeof v === 'boolean' || v === null) out[k] = v;
      else if (typeof v === 'object') {
        // 仅 status.tires 这类简单对象；逐值脱敏。
        out[k] = Object.fromEntries(
          Object.entries(v).map(([ik, iv]) => [ik, typeof iv === 'string' ? redactText(iv) : iv]),
        );
      }
    }
    return out;
  }

  function buildDiagnosisLines() {
    const sessionPublic = publicSession();
    const lines = [];
    const used = state.loginAttemptsUsed;
    const remaining = Math.max(0, state.loginAttemptsMax - used);
    const cfg = summarizeConfig(config);
    lines.push('MG Go 本机网页验证台 · 诊断摘要');
    lines.push(`生成时间：${nowFn().toISOString()}`);
    lines.push(`阶段：${phase()}；登录尝试：已用 ${used}/${state.loginAttemptsMax}，剩余 ${remaining}`);
    lines.push(
      `配置：Zone 预设 ${cfg.zonePreset}；x-token ${cfg.tokenStyle}；nonce 后缀 ${cfg.nonceLength} 位；appKey ${cfg.appKeyMasked}；appSecret 已配置（长度 ${cfg.appSecret.length}）；deviceId ${cfg.deviceIdMasked}；上游超时 ${Math.round(cfg.timeoutMs / 1000)}s`,
    );
    lines.push(
      `上游：Banma ${BANMA_API_HOST}；旧版 ${BANMA_LEGACY_HOST}；Zone ${ZONE_HOST}（仅 HTTPS）`,
    );
    if (!state.session) {
      lines.push('会话：未登录（无内存令牌）');
    } else {
      lines.push(
        `会话：已登录；手机号 ${sessionPublic.phoneMasked || '—'}；${[
          ['loginToken', sessionPublic.loginToken],
          ['swapToken', sessionPublic.swapToken],
          ['saicUserId', sessionPublic.saicUserId],
          ['zoneAccessToken', sessionPublic.zoneAccessToken],
          ['zoneUserId', sessionPublic.zoneUserId],
        ]
          .map(([label, info]) =>
            info.present ? `${label}=已取得(长度 ${info.length}，前缀 ${info.prefix})` : `${label}=无`,
          )
          .join('；')}`,
      );
    }

    const stepLine = (title, step) => {
      const s = step || { status: 'pending' };
      const status = STATUS_LABEL[s.status] || s.status || '未执行';
      const bits = [];
      if (s.httpStatus !== null && s.httpStatus !== undefined) bits.push(`HTTP ${s.httpStatus}`);
      if (s.code) bits.push(`code ${s.code}`);
      if (s.errorKind) bits.push(`kind ${s.errorKind}`);
      if (s.message) bits.push(`message ${sanitizeMessage(s.message)}`);
      if (s.diagnosis) bits.push(s.diagnosis);
      lines.push(`${title}：${status}${bits.length ? `；${bits.join('；')}` : ''}`);
    };

    stepLine('登录', state.steps.login);
    if (state.steps.login.status !== 'pending') {
      const t = state.steps.login.tokens || {};
      lines.push(
        `  登录令牌：loginToken=${t.loginToken?.present ? `有(长度 ${t.loginToken.length}，前缀 ${t.loginToken.prefix})` : '无'}；userId=${t.userId?.present ? `有(长度 ${t.userId.length})` : '无'}`,
      );
    }
    stepLine('令牌交换', state.steps.exchange);
    if (state.steps.exchange.status !== 'pending') {
      const t = state.steps.exchange.tokens || {};
      lines.push(
        `  交换令牌：swapToken=${t.swapToken?.present ? `有(长度 ${t.swapToken.length})` : '无'}；saicUserId=${t.saicUserId?.present ? `有(长度 ${t.saicUserId.length})` : '无'}；zoneAccessToken=${t.zoneAccessToken?.present ? `有(长度 ${t.zoneAccessToken.length}，前缀 ${t.zoneAccessToken.prefix})` : '无'}；zoneUserId=${t.zoneUserId?.present ? `有(长度 ${t.zoneUserId.length})` : '无'}`,
      );
    }
    stepLine('车辆', state.steps.vehicles);
    if (state.vehicles.length > 0) {
      const list = publicVehicles()
        .map((v) => `${v.vinMasked}${v.modelName ? `(${v.modelName})` : ''}${v.source === 'legacy' ? '[旧版]' : '[Zone]'}`)
        .join('，');
      lines.push(`  车辆（${state.vehicles.length}）：${list}；当前选中 ${state.selectedVehicleId || '—'}`);
    }
    stepLine('车况', state.steps.status);
    if (state.steps.status.status === 'ok' && state.steps.status.extracted) {
      const parts = statusSummary(state.steps.status.extracted);
      if (parts.length) lines.push(`  车况提取：${parts.join('；')}`);
    }
    const energyParts = [];
    for (const kind of ENERGY_KINDS) {
      const step = state.steps.energy[kind];
      if (!step || step.status === 'pending') continue;
      const label = `${ENERGY_KIND_META[kind].label}(${kind})`;
      const bits = [STATUS_LABEL[step.status] || step.status];
      if (step.httpStatus !== null && step.httpStatus !== undefined) bits.push(`HTTP ${step.httpStatus}`);
      if (step.code) bits.push(`code ${step.code}`);
      if (step.errorKind) bits.push(`kind ${step.errorKind}`);
      if (step.message) bits.push(sanitizeMessage(step.message));
      if (step.status === 'ok') {
        if (step.hasData === false) bits.push('data 为空（正常空态）');
        else {
          const main = energySummaryParts(kind, sanitizeEnergyValues(kind, step.extracted));
          if (main.length) bits.push(main.join('，'));
        }
      }
      energyParts.push(`${label}=${bits.join('；')}`);
    }
    if (energyParts.length) lines.push(`能耗：${energyParts.join(' | ')}`);
    else lines.push('能耗：未执行');
    stepLine('车图资源', state.steps.vehicleImage);
    if (state.steps.vehicleImage.status === 'ok') {
      lines.push(
        `  车图资源：已取得链接（主机 ${state.steps.vehicleImage.host || '未知'}；链接仅在本机页面展示，不在摘要中展开）`,
      );
    }

    lines.push('说明：本摘要已脱敏（token/密码/sign/cookie 隐藏；VIN/手机号部分遮罩）；会话仅存于本机 Node 进程内存，不落盘不写日志，Ctrl+C 即清空。');
    const text = redactText(lines.join('\n'));
    return { lines: text.split('\n'), text };
  }

  function publicState() {
    const diagnosis = buildDiagnosisLines();
    const vehicles = publicVehicles();
    return {
      phase: phase(),
      loginAttemptsUsed: state.loginAttemptsUsed,
      loginAttemptsMax: state.loginAttemptsMax,
      loginAttemptsRemaining: Math.max(0, state.loginAttemptsMax - state.loginAttemptsUsed),
      steps: state.steps,
      session: publicSession(),
      vehicles,
      selectedVehicleId: state.selectedVehicleId,
      selectedVehicle: vehicles.find((v) => v.id === state.selectedVehicleId) ?? null,
      config: configPublic(),
      diagnosis: diagnosis.lines,
      diagnosisText: diagnosis.text,
      startedAt: state.startedAt,
      updatedAt: state.updatedAt,
    };
  }

  // -------------------------------------------------------------------------
  // 动作：登录 / 交换 / 车辆 / 车况 / 能耗 / 重置
  // -------------------------------------------------------------------------

  function summarizeStep(step) {
    const { request, response, ...summary } = step;
    return summary;
  }

  function diagnoseLogin({ analysis, success, variant, tokens }) {
    const msg = sanitizeMessage(analysis.message || '');
    const code = analysis.code || '';
    if (success) {
      return `登录成功：已取得 loginToken（长度 ${tokens.loginToken.length}）。接下来执行「令牌交换」（仍需同一内存会话，不会再次请求 loginV2）。`;
    }
    if (analysis.kind === 'timeout') {
      return '上游请求超时（本次登录机会已消耗）。请检查网络/代理后重启服务再试；本工具不会自动重试。';
    }
    if (analysis.kind === 'network') {
      return `上游网络请求失败${code ? `（${code}）` : ''}（本次登录机会已消耗）。请检查网络/代理后重启服务再试；本工具不会自动重试。`;
    }
    if (code === '14034' || /手机号为空|账号为空|手机号不能为空|账号不能为空|手机号不能|账号不能/.test(msg)) {
      return `账号字段未被识别（${code ? `业务码 ${code}，` : ''}提示「${msg || '手机号为空'}」）：loginV2 的账号字段应为 mobile（不是 mobilePhone）。请使用「默认（App 对齐：mobile）」变体；若当前已是默认变体，请检查自定义模板/请求体（参见 docs/PROTOCOL.md）。注意：本次登录机会已消耗，修改字段后需重启服务再试。`;
    }
    if (code === '14030' || /未注册/.test(msg)) {
      return `字段已被识别：服务端已解析到手机号（${code ? `业务码 ${code}，` : ''}提示「${msg || '该手机号未注册'}」）。mobile 字段名没有问题；请确认该手机号已注册 MG Live / 是否为本人账号；本次登录机会已用尽，重启服务后可重试（不会自动重试）。`;
    }
    if (analysis.kind === 'auth') {
      return `登录返回登录态/令牌错误${code ? `（${code}）` : ''}：${msg || '登录已失效'}。请查看脱敏原始响应判断是否为账号/风控问题；本次登录机会已消耗，重启服务后可重试。`;
    }
    if (!analysis.ok) {
      const status = analysis.httpStatus ? `HTTP ${analysis.httpStatus}` : '无 HTTP 状态';
      return `登录未成功（${status}${code ? `，业务码 ${code}` : ''}）：${msg || '上游未返回可读消息'}。请根据该信息判断是字段、密码、风控还是账号问题；本次登录机会已消耗，不会自动重试。`;
    }
    return '登录响应成功但缺少 loginToken，无法建立会话。请查看脱敏原始响应；本次登录机会已消耗，重启服务后可重试。';
  }

  async function actionLogin(body) {
    if (state.loginAttemptsUsed >= state.loginAttemptsMax) {
      return {
        status: 409,
        body: {
          ok: false,
          error: {
            code: 'LOGIN_ATTEMPTS_EXHAUSTED',
            message: '本次服务启动的 1 次真实登录机会已用完。请重启服务（Ctrl+C 后重新启动）再试。',
          },
          state: publicState(),
        },
      };
    }
    if (body.allowLiveLogin !== true) {
      return {
        status: 403,
        body: {
          ok: false,
          error: {
            code: 'CONFIRM_REQUIRED',
            message: '请先勾选「允许本次真实登录」；登录可能挤掉同一账号的手机 MG Live。',
          },
          state: publicState(),
        },
      };
    }
    const phone = typeof body.phone === 'string' ? body.phone.trim() : '';
    const password = typeof body.password === 'string' ? body.password : '';
    if (!phone || !password) {
      return {
        status: 400,
        body: {
          ok: false,
          error: { code: 'PHONE_PASSWORD_REQUIRED', message: '请输入手机号和密码' },
          state: publicState(),
        },
      };
    }
    const variant =
      typeof body.variant === 'string' && body.variant.trim() ? body.variant.trim() : 'default';
    if (!LOGIN_VARIANTS.some((v) => v.id === variant)) {
      return {
        status: 400,
        body: {
          ok: false,
          error: { code: 'UNKNOWN_LOGIN_VARIANT', message: '未知登录字段变体' },
          state: publicState(),
        },
      };
    }
    let payload;
    try {
      payload = buildLoginPayload({
        variant,
        phone,
        password,
        deviceId: config.deviceId,
        nonce: makeBanmaNonce(),
        customJson: typeof body.customJson === 'string' ? body.customJson : '',
      });
    } catch (error) {
      if (error instanceof TemplateError || error instanceof PayloadError) {
        return {
          status: 400,
          body: {
            ok: false,
            error: { code: 'INVALID_LOGIN_TEMPLATE', message: sanitizeMessage(error.message) },
            state: publicState(),
          },
        };
      }
      throw error;
    }

    // 校验通过：正式消耗唯一一次 loginV2 机会（无论上游/网络成败）。
    state.loginAttemptsUsed = Math.min(state.loginAttemptsMax, state.loginAttemptsUsed + 1);
    state.session = null;
    state.vehicles = [];
    state.selectedVehicleId = null;
    state.steps.exchange = { status: 'pending' };
    state.steps.vehicles = { status: 'pending' };
    state.steps.status = { status: 'pending' };
    state.steps.energy = makeEnergySteps();
    touch();

    const at = nowFn().toISOString();
    let result;
    try {
      result = await upstream.login(payload);
    } catch {
      result = fallbackResult('登录请求');
    }
    const parsed = parseLoginFields(result.rawJson);
    let analysis = result.analysis || {
      ok: false,
      kind: 'protocol',
      code: null,
      message: '登录请求执行异常（已脱敏）',
      httpStatus: null,
      elapsedMs: 0,
    };
    let success = Boolean(analysis.ok && parsed.loginToken);
    if (analysis.ok && !parsed.loginToken) {
      analysis = {
        ...analysis,
        ok: false,
        kind: 'protocol',
        code: 'login_token_missing',
        message: '登录响应缺少令牌（token/loginToken）',
      };
    }
    if (success) {
      state.session = {
        loginToken: parsed.loginToken,
        userId: parsed.userId || '',
        phoneMasked: maskPhone(parsed.phone || phone),
        nickname: parsed.nickname ? maskName(parsed.nickname) : null,
        expiresAt: parsed.expiresAt ? parsed.expiresAt.toISOString() : null,
        swapToken: '',
        saicUserId: '',
        zoneAccessToken: '',
        zoneUserId: '',
      };
    }
    const tokens = {
      loginToken: maskTokenInfo(success ? parsed.loginToken : ''),
      userId: maskTokenInfo(parsed.userId || ''),
    };
    const diagnosis = diagnoseLogin({ analysis, success, variant, tokens });
    const step = {
      id: 'login',
      status: success ? 'ok' : 'error',
      variant,
      httpStatus: analysis.httpStatus ?? null,
      code: analysis.code ?? null,
      errorKind: analysis.kind ?? null,
      elapsedMs: analysis.elapsedMs ?? null,
      message: analysis.message ? sanitizeMessage(analysis.message) : null,
      tokens,
      account: success
        ? {
            phoneMasked: state.session.phoneMasked,
            nicknameMasked: state.session.nickname,
            expiresAt: state.session.expiresAt,
          }
        : { phoneMasked: maskPhone(phone) },
      diagnosis,
      at,
      request: result.request ?? null,
      response: result.response ?? null,
    };
    state.steps.login = summarizeStep(step);
    touch();
    return { status: 200, body: { ok: success, step, state: publicState() } };
  }

  function diagnoseExchange({ analysis, success, tokens }) {
    const msg = sanitizeMessage(analysis.message || '');
    const code = analysis.code || '';
    if (success) {
      const missing = [];
      if (!tokens.swapToken.present) missing.push('swapToken');
      if (!tokens.saicUserId.present) missing.push('saicUserId');
      if (!tokens.zoneUserId.present) missing.push('zoneUserId');
      return `令牌交换成功：已取得 zoneAccessToken（长度 ${tokens.zoneAccessToken.length}）。${missing.length ? `未取得 ${missing.join('、')}（旧版列表可能被跳过/受限，仍可走 Zone 车辆与能耗）。` : 'swapToken / saicUserId / zoneUserId 均已取得。'}可继续查询车辆。`;
    }
    if (analysis.kind === 'auth') {
      return `令牌交换返回登录态失效（${code || 'auth'}）：${msg || '登录已失效'}。常见原因：loginToken 未被服务端接受/已失效、登录步骤并未真正成功，或账号被手机端挤下线。请确认登录步骤成功；本工具不会自动重试或自动重登，必要时重启服务重新登录。`;
    }
    if (analysis.kind === 'timeout' || analysis.kind === 'network') {
      return `令牌交换上游${analysis.kind === 'timeout' ? '超时' : '网络失败'}${code ? `（${code}）` : ''}：${msg || '请求失败'}。这不是登录机会的消耗；可稍后手动重试本步骤。`;
    }
    if (!analysis.ok) {
      const status = analysis.httpStatus ? `HTTP ${analysis.httpStatus}` : '无 HTTP 状态';
      return `令牌交换失败（${status}${code ? `，业务码 ${code}` : ''}）：${msg || '上游未返回可读消息'}。请展开脱敏原始响应检查字段；若业务码为 14101/14102，通常表示 loginToken 无效或登录态已被挤下线。`;
    }
    return '令牌交换响应成功，但未找到 zoneAccessToken 字段（zoneAccessToken / zone_token / data.zone.accessToken 等）。请展开脱敏原始响应核对字段名；后续车辆/能耗步骤暂时无法执行。';
  }

  async function actionExchange(body) {
    if (!state.session?.loginToken) {
      return {
        status: 409,
        body: {
          ok: false,
          error: { code: 'LOGIN_REQUIRED', message: '请先完成登录步骤，再进行令牌交换。' },
          state: publicState(),
        },
      };
    }
    const variant =
      typeof body.variant === 'string' && body.variant.trim() ? body.variant.trim() : 'default';
    if (!EXCHANGE_VARIANTS.some((v) => v.id === variant)) {
      return {
        status: 400,
        body: {
          ok: false,
          error: { code: 'UNKNOWN_EXCHANGE_VARIANT', message: '未知令牌交换变体' },
          state: publicState(),
        },
      };
    }
    let payload;
    try {
      payload = buildExchangePayload({
        variant,
        loginToken: state.session.loginToken,
        deviceId: config.deviceId,
        nonce: makeBanmaNonce(),
        customJson: typeof body.customJson === 'string' ? body.customJson : '',
      });
    } catch (error) {
      if (error instanceof TemplateError || error instanceof PayloadError) {
        return {
          status: 400,
          body: {
            ok: false,
            error: { code: 'INVALID_EXCHANGE_TEMPLATE', message: sanitizeMessage(error.message) },
            state: publicState(),
          },
        };
      }
      throw error;
    }

    const at = nowFn().toISOString();
    let result;
    try {
      result = await upstream.exchange(payload);
    } catch {
      result = fallbackResult('令牌交换请求');
    }
    const parsed = parseExchangeFields(result.rawJson);
    let analysis = result.analysis || {
      ok: false,
      kind: 'protocol',
      code: null,
      message: '令牌交换执行异常（已脱敏）',
      httpStatus: null,
      elapsedMs: 0,
    };
    let success = Boolean(analysis.ok && parsed.zoneAccessToken);
    if (analysis.ok && !parsed.zoneAccessToken) {
      analysis = {
        ...analysis,
        ok: false,
        kind: 'protocol',
        code: 'zone_token_missing',
        message: '令牌交换响应缺少 zoneAccessToken 字段',
      };
    }
    if (success) {
      state.session = {
        ...state.session,
        swapToken: parsed.swapToken || '',
        saicUserId: parsed.saicUserId || state.session.saicUserId || '',
        zoneAccessToken: parsed.zoneAccessToken,
        zoneUserId: parsed.zoneUserId || '',
        userId: state.session.userId || parsed.userId || '',
        expiresAt: parsed.expiresAt ? parsed.expiresAt.toISOString() : state.session.expiresAt,
      };
      state.vehicles = [];
      state.selectedVehicleId = null;
      state.steps.vehicles = { status: 'pending' };
      state.steps.status = { status: 'pending' };
      state.steps.energy = makeEnergySteps();
      state.steps.vehicleImage = { status: 'pending' };
    }
    const tokens = {
      loginToken: maskTokenInfo(state.session.loginToken),
      swapToken: maskTokenInfo(success ? parsed.swapToken : ''),
      saicUserId: maskTokenInfo(success ? parsed.saicUserId : ''),
      zoneAccessToken: maskTokenInfo(success ? parsed.zoneAccessToken : ''),
      zoneUserId: maskTokenInfo(success ? parsed.zoneUserId : ''),
    };
    const diagnosis = diagnoseExchange({ analysis, success, tokens });
    const step = {
      id: 'exchange',
      status: success ? 'ok' : 'error',
      variant,
      httpStatus: analysis.httpStatus ?? null,
      code: analysis.code ?? null,
      errorKind: analysis.kind ?? null,
      elapsedMs: analysis.elapsedMs ?? null,
      message: analysis.message ? sanitizeMessage(analysis.message) : null,
      tokens,
      diagnosis,
      at,
      request: result.request ?? null,
      response: result.response ?? null,
    };
    state.steps.exchange = summarizeStep(step);
    touch();
    return { status: 200, body: { ok: success, step, state: publicState() } };
  }

  function attemptSummary(result, vehicleCount) {
    const a = result?.analysis || {};
    return {
      ok: Boolean(a.ok),
      httpStatus: a.httpStatus ?? null,
      code: a.code ?? null,
      errorKind: a.kind ?? null,
      elapsedMs: a.elapsedMs ?? null,
      message: a.message ? sanitizeMessage(a.message) : null,
      vehicleCount,
      request: result?.request ?? null,
      response: result?.response ?? null,
    };
  }

  function compactAttempt(attempt) {
    if (!attempt) return null;
    return {
      ok: attempt.ok,
      httpStatus: attempt.httpStatus,
      code: attempt.code,
      errorKind: attempt.errorKind,
      message: attempt.message,
      vehicleCount: attempt.vehicleCount,
    };
  }

  async function actionVehicles() {
    if (!state.session?.loginToken) {
      return {
        status: 409,
        body: {
          ok: false,
          error: { code: 'LOGIN_REQUIRED', message: '请先完成登录步骤。' },
          state: publicState(),
        },
      };
    }
    if (!state.session.zoneAccessToken) {
      return {
        status: 409,
        body: {
          ok: false,
          error: { code: 'EXCHANGE_REQUIRED', message: '请先完成令牌交换（取得 zoneAccessToken），再查询车辆。' },
          state: publicState(),
        },
      };
    }
    const at = nowFn().toISOString();
    state.vehicles = [];
    state.selectedVehicleId = null;
    state.steps.status = { status: 'pending' };
    state.steps.energy = makeEnergySteps();
    state.steps.vehicleImage = { status: 'pending' };

    const notes = [];
    let legacyAttempt = null;
    let zoneAttempt = null;
    let vehicles = [];
    let source = null;

    if (state.session.swapToken) {
      let legacyResult;
      try {
        legacyResult = await upstream.findBoundVehicles({
          swapToken: state.session.swapToken,
          saicUserId: state.session.saicUserId || '',
        });
      } catch {
        legacyResult = fallbackResult('旧版车辆列表请求');
      }
      const legacyVehicles = legacyResult.analysis?.ok
        ? parseVehicles(legacyResult.rawJson, 'legacy')
        : [];
      legacyAttempt = attemptSummary(legacyResult, legacyVehicles.length);
      if (legacyResult.analysis?.ok && legacyVehicles.length > 0) {
        vehicles = legacyVehicles;
        source = 'legacy';
      } else if (legacyResult.analysis?.ok) {
        notes.push('旧版 findBoundVehicleList 返回 0 辆，已回退 Zone currentVehicle。');
      } else {
        notes.push(`旧版 findBoundVehicleList 失败（${describeAnalysis(legacyResult.analysis)}），已回退 Zone currentVehicle。`);
      }
    } else {
      notes.push('会话无 swapToken，跳过旧版列表，直接请求 Zone currentVehicle。');
    }

    if (vehicles.length === 0) {
      let zoneResult;
      try {
        zoneResult = await upstream.currentVehicle({ zoneAccessToken: state.session.zoneAccessToken });
      } catch {
        zoneResult = fallbackResult('Zone 车辆列表请求');
      }
      const zoneVehicles = zoneResult.analysis?.ok
        ? parseVehicles(zoneResult.rawJson, 'zone')
        : [];
      zoneAttempt = attemptSummary(zoneResult, zoneVehicles.length);
      if (zoneResult.analysis?.ok && zoneVehicles.length > 0) {
        vehicles = zoneVehicles;
        source = 'zone';
      } else if (zoneResult.analysis?.ok) {
        notes.push('Zone currentVehicle 返回成功，但未解析到车辆（data 为空或字段形态未知）。');
      } else {
        notes.push(`Zone currentVehicle 失败（${describeAnalysis(zoneResult.analysis)}）。`);
      }
    }

    const success = vehicles.length > 0;
    if (success) {
      state.vehicles = vehicles.map((v, index) => ({ id: `v${index + 1}`, ...v }));
      state.selectedVehicleId = state.vehicles[0].id;
    }
    const publicList = publicVehicles();
    let diagnosis;
    if (success) {
      if (source === 'legacy') {
        diagnosis = `旧版 findBoundVehicleList 返回 ${vehicles.length} 辆车辆（未调用 Zone）。请在车辆卡选择 VIN。`;
      } else {
        diagnosis = `${notes.length ? `${notes.join(' ')} ` : ''}Zone currentVehicle 取得 ${vehicles.length} 辆车辆（回退结果仅保留 Zone 车辆）。请在车辆卡选择 VIN。`;
      }
    } else {
      diagnosis = `${notes.join(' ')} 未取得可用车辆：请确认账号已获授权、查看脱敏原始响应中的字段/错误；不要反复点击（旧版/Zone 各只尝试一次）。`;
    }
    const finalAttempt = source === 'legacy' ? legacyAttempt : zoneAttempt;
    const step = {
      id: 'vehicles',
      status: success ? 'ok' : 'error',
      source,
      count: vehicles.length,
      httpStatus: finalAttempt?.httpStatus ?? null,
      code: finalAttempt?.code ?? null,
      errorKind: finalAttempt?.errorKind ?? null,
      message: finalAttempt?.message ?? null,
      diagnosis,
      vehicles: publicList,
      legacy: legacyAttempt,
      zone: zoneAttempt,
      at,
    };
    state.steps.vehicles = {
      id: 'vehicles',
      status: success ? 'ok' : 'error',
      source,
      count: vehicles.length,
      httpStatus: step.httpStatus,
      code: step.code,
      errorKind: step.errorKind,
      message: step.message,
      diagnosis,
      at,
      legacy: compactAttempt(legacyAttempt),
      zone: compactAttempt(zoneAttempt),
    };
    touch();
    return { status: 200, body: { ok: success, step, state: publicState() } };
  }

  function actionSelectVehicle(body) {
    const vehicleId = typeof body.vehicleId === 'string' ? body.vehicleId.trim() : '';
    if (!vehicleId) {
      return {
        status: 400,
        body: {
          ok: false,
          error: { code: 'VEHICLE_ID_REQUIRED', message: '缺少 vehicleId' },
          state: publicState(),
        },
      };
    }
    const target = state.vehicles.find((v) => v.id === vehicleId);
    if (!target) {
      return {
        status: 400,
        body: {
          ok: false,
          error: { code: 'UNKNOWN_VEHICLE', message: '车辆不存在，请重新查询车辆列表' },
          state: publicState(),
        },
      };
    }
    if (state.selectedVehicleId !== vehicleId) {
      state.selectedVehicleId = vehicleId;
      state.steps.status = { status: 'pending' };
      state.steps.energy = makeEnergySteps();
      state.steps.vehicleImage = { status: 'pending' };
      touch();
    }
    return { status: 200, body: { ok: true, state: publicState() } };
  }

  async function actionVehicleImage() {
    if (!state.session?.loginToken) {
      return {
        status: 409,
        body: {
          ok: false,
          error: { code: 'LOGIN_REQUIRED', message: '请先完成登录步骤。' },
          state: publicState(),
        },
      };
    }
    if (!state.session.swapToken) {
      return {
        status: 409,
        body: {
          ok: false,
          error: { code: 'EXCHANGE_REQUIRED', message: '请先完成令牌交换（取得 swapToken），再读取车图资源。' },
          state: publicState(),
        },
      };
    }
    const selected = selectedVehicleInternal();
    if (!selected?.vin) {
      return {
        status: 409,
        body: {
          ok: false,
          error: { code: 'VEHICLE_REQUIRED', message: '请先查询车辆列表并选择一辆车。' },
          state: publicState(),
        },
      };
    }
    const at = nowFn().toISOString();
    let result;
    try {
      result = await upstream.vehicleImage({
        swapToken: state.session.swapToken,
        saicUserId: state.session.saicUserId || '',
        vin: selected.vin,
      });
    } catch (error) {
      result = fallbackResult('旧版车图资源请求', error);
    }
    const analysis = result.analysis || {};
    let url = '';
    // 上游 envelope 成功但 data.url 缺失/非法时，按协议错误归类（与 App 的
    // image_url_missing / image_url_invalid 对齐），不影响 analysis 的 HTTP/code 信息。
    let imageIssue = null;
    if (analysis.ok) {
      const parsed = parseVehicleImageUrl(result.rawJson);
      if (/^https?:\/\//i.test(parsed)) {
        url = parsed;
      } else {
        imageIssue = parsed ? 'invalid' : 'missing';
      }
    }
    let host = '';
    if (url) {
      try {
        host = new URL(url).host;
      } catch {
        host = '';
      }
    }
    const success = Boolean(analysis.ok && url);
    let diagnosis;
    if (success) {
      diagnosis = `已读取官方车图资源链接（${host || '未知主机'}）。这是只读资源包链接：请在下方打开或复制链接，下载 zip 后解压查看车图。`;
    } else if (!analysis.ok) {
      diagnosis = `车图资源请求失败（${describeAnalysis(analysis)}）。该接口为旧版 mp 只读接口；若为登录失效（HTTP 401/业务码 14101 等），请重新登录并完成令牌交换后再试。`;
    } else if (imageIssue === 'missing') {
      diagnosis = '车图资源响应成功，但未找到 data.url（可能该车型暂无车图资源，或字段形态与参考实现不同）。请展开脱敏响应查看。';
    } else {
      diagnosis = '响应中的 data.url 不是可用的 http/https 链接，已按协议错误处理。请展开脱敏响应查看。';
    }
    const imageMessage =
      imageIssue === 'missing'
        ? '响应缺少 data.url'
        : imageIssue === 'invalid'
          ? '响应中的 data.url 不是 http/https 链接'
          : null;
    const step = {
      id: 'vehicleImage',
      status: success ? 'ok' : 'error',
      ok: success,
      url: url || null,
      host: host || null,
      httpStatus: analysis.httpStatus ?? null,
      code: analysis.code ?? null,
      errorKind: analysis.ok ? (imageIssue ? 'protocol' : null) : (analysis.kind ?? null),
      elapsedMs: analysis.elapsedMs ?? null,
      message: analysis.message ? sanitizeMessage(analysis.message) : imageMessage,
      diagnosis,
      at,
      request: result.request ?? null,
      response: result.response ?? null,
    };
    state.steps.vehicleImage = summarizeStep(step);
    touch();
    return { status: 200, body: { ok: success, step, state: publicState() } };
  }

  async function actionStatus() {
    if (!state.session?.loginToken) {
      return {
        status: 409,
        body: {
          ok: false,
          error: { code: 'LOGIN_REQUIRED', message: '请先完成登录步骤。' },
          state: publicState(),
        },
      };
    }
    if (!state.session.zoneAccessToken) {
      return {
        status: 409,
        body: {
          ok: false,
          error: { code: 'EXCHANGE_REQUIRED', message: '请先完成令牌交换。' },
          state: publicState(),
        },
      };
    }
    const selected = selectedVehicleInternal();
    if (!selected) {
      return {
        status: 409,
        body: {
          ok: false,
          error: { code: 'VEHICLE_REQUIRED', message: '请先查询车辆列表并选择一辆车。' },
          state: publicState(),
        },
      };
    }
    const at = nowFn().toISOString();
    let result;
    try {
      result = await upstream.vehicleStatus({
        zoneAccessToken: state.session.zoneAccessToken,
        vin: selected.vin,
      });
    } catch {
      result = fallbackResult('车况查询请求');
    }
    const analysis = result.analysis || {
      ok: false,
      kind: 'protocol',
      code: null,
      message: '车况查询执行异常（已脱敏）',
      httpStatus: null,
      elapsedMs: 0,
    };
    let status = 'error';
    let diagnosis;
    let finalAnalysis = analysis;
    let extracted = { hasData: false, values: {}, dataKeys: [] };
    if (!analysis.ok) {
      diagnosis = `车况查询失败（${describeAnalysis(analysis)}）。可展开脱敏原始响应查看错误/字段；本工具不会自动重试。`;
    } else {
      extracted = extractStatus(result.rawJson);
      if (!extracted.hasData) {
        finalAnalysis = {
          ...analysis,
          ok: false,
          kind: 'business',
          code: analysis.code || null,
          message: '车况接口返回成功，但 data 为空（isHasData=0）或缺失',
        };
        diagnosis = '车况接口返回成功，但 data 为空（isHasData=0）或缺失：可能车辆未上报/无数据。请查看脱敏原始响应；不要把空响应当作有效车况。';
      } else {
        status = 'ok';
        const values = sanitizeEnergyValues('status', extracted.values);
        const parts = statusSummary(values);
        if (parts.length === 0) {
          diagnosis = '车况接口成功，但未识别到常见字段（电量/续航/里程/胎压/门锁等）；请展开脱敏原始响应核对字段名。提取层只做展示，不替代 App 归一化。';
        } else {
          diagnosis = `车况查询成功：识别到 ${Object.keys(values).length} 组主字段（${parts.join('，')}）；完整字段见脱敏原始响应。`;
        }
      }
    }
    const safeValues = sanitizeEnergyValues('status', extracted.values);
    const step = {
      id: 'status',
      status,
      vehicleId: selected.id,
      httpStatus: finalAnalysis.httpStatus ?? null,
      code: finalAnalysis.code ?? null,
      errorKind: finalAnalysis.kind ?? null,
      elapsedMs: finalAnalysis.elapsedMs ?? null,
      message: finalAnalysis.message ? sanitizeMessage(finalAnalysis.message) : null,
      hasData: extracted.hasData,
      extracted: safeValues,
      dataKeys: extracted.dataKeys,
      diagnosis,
      at,
      request: result.request ?? null,
      response: result.response ?? null,
    };
    state.steps.status = summarizeStep(step);
    touch();
    return { status: 200, body: { ok: status === 'ok', step, state: publicState() } };
  }

  async function actionEnergy(kind, body) {
    if (!ENERGY_KINDS.includes(kind)) {
      return {
        status: 400,
        body: {
          ok: false,
          error: { code: 'UNKNOWN_ENERGY_KIND', message: '未知能耗接口类型' },
          state: publicState(),
        },
      };
    }
    if (!state.session?.loginToken) {
      return {
        status: 409,
        body: {
          ok: false,
          error: { code: 'LOGIN_REQUIRED', message: '请先完成登录步骤。' },
          state: publicState(),
        },
      };
    }
    if (!state.session.zoneAccessToken) {
      return {
        status: 409,
        body: {
          ok: false,
          error: { code: 'EXCHANGE_REQUIRED', message: '请先完成令牌交换。' },
          state: publicState(),
        },
      };
    }
    const selected = selectedVehicleInternal();
    if (!selected) {
      return {
        status: 409,
        body: {
          ok: false,
          error: { code: 'VEHICLE_REQUIRED', message: '请先查询车辆列表并选择一辆车。' },
          state: publicState(),
        },
      };
    }
    const at = nowFn().toISOString();
    let result;
    try {
      result = await upstream.energy({
        zoneAccessToken: state.session.zoneAccessToken,
        kind,
        vin: selected.vin,
        month: body.month,
        pt: body.pt,
        code: typeof body.code === 'string' ? body.code : undefined,
        updateTime: typeof body.updateTime === 'string' ? body.updateTime : undefined,
        isAiSmartDriving:
          typeof body.isAiSmartDriving === 'boolean' ? body.isAiSmartDriving : undefined,
      });
    } catch (error) {
      if (error instanceof InputError) {
        return {
          status: 400,
          body: {
            ok: false,
            error: { code: 'INVALID_ENERGY_PARAMS', message: sanitizeMessage(error.message) },
            state: publicState(),
          },
        };
      }
      result = fallbackResult(`能耗接口 ${kind} 请求`);
    }
    const analysis = result.analysis || {
      ok: false,
      kind: 'protocol',
      code: null,
      message: `能耗接口 ${kind} 执行异常（已脱敏）`,
      httpStatus: null,
      elapsedMs: 0,
    };
    const meta = result.meta || { month: null, mm: null, pt: null, code: null };
    let status = 'error';
    let diagnosis;
    let extracted = { hasData: false, values: {}, dataKeys: [] };
    if (!analysis.ok) {
      diagnosis = `能耗接口 ${kind} 失败（${describeAnalysis(analysis)}）。可展开脱敏原始响应查看 code/消息；本工具不会自动重试。`;
    } else {
      status = 'ok';
      extracted = extractEnergy(kind, result.rawJson);
      if (!extracted.hasData) {
        diagnosis = `能耗接口 ${kind} 返回成功，但 data 为空（isHasData=0 / data null）：属于正常空态，不要当作 0。`;
      } else {
        const safeValues = sanitizeEnergyValues(kind, extracted.values);
        const parts = energySummaryParts(kind, safeValues);
        if (parts.length === 0) {
          diagnosis = `能耗接口 ${kind} 成功（HTTP ${analysis.httpStatus ?? 200}），但未识别到常见主字段；请展开脱敏原始响应核对字段名（提取层只做展示，不替代 App 归一化）。`;
        } else {
          diagnosis = `能耗接口 ${kind} 成功（HTTP ${analysis.httpStatus ?? 200}）：${parts.join('，')}。`;
        }
      }
    }
    const safeValues = sanitizeEnergyValues(kind, extracted.values);
    const step = {
      id: `energy.${kind}`,
      energyKind: kind,
      status,
      vehicleId: selected.id,
      httpStatus: analysis.httpStatus ?? null,
      code: analysis.code ?? null,
      errorKind: analysis.kind ?? null,
      elapsedMs: analysis.elapsedMs ?? null,
      message: analysis.message ? sanitizeMessage(analysis.message) : null,
      meta,
      hasData: extracted.hasData,
      extracted: safeValues,
      dataKeys: extracted.dataKeys,
      diagnosis,
      at,
      request: result.request ?? null,
      response: result.response ?? null,
    };
    state.steps.energy[kind] = summarizeStep(step);
    touch();
    return { status: 200, body: { ok: status === 'ok', step, state: publicState() } };
  }

  function actionReset() {
    state.session = null;
    state.vehicles = [];
    state.selectedVehicleId = null;
    state.steps = makeInitialSteps();
    touch();
    return { status: 200, body: { ok: true, state: publicState() } };
  }

  // -------------------------------------------------------------------------
  // HTTP 基础
  // -------------------------------------------------------------------------

  function sendJson(res, status, payload, extraHeaders = {}) {
    const body = JSON.stringify(payload);
    res.writeHead(status, {
      ...SECURITY_HEADERS,
      'Content-Type': JSON_TYPE,
      'Cache-Control': 'no-store',
      'Content-Length': Buffer.byteLength(body),
      ...extraHeaders,
    });
    res.end(body);
  }

  function sendText(res, status, text, extraHeaders = {}) {
    const body = String(text ?? '');
    res.writeHead(status, {
      ...SECURITY_HEADERS,
      'Content-Type': 'text/plain; charset=utf-8',
      'Cache-Control': 'no-store',
      'Content-Length': Buffer.byteLength(body),
      ...extraHeaders,
    });
    res.end(body);
  }

  function sendApiError(res, status, code, message, { close = false } = {}) {
    sendJson(
      res,
      status,
      { ok: false, error: { code, message: sanitizeMessage(message) || '请求失败' } },
      close ? { Connection: 'close' } : {},
    );
  }

  function hostAllowed(req) {
    const host = String(req.headers.host ?? '').toLowerCase();
    if (!host) return false;
    return (
      host === '127.0.0.1' ||
      host === 'localhost' ||
      host.startsWith('127.0.0.1:') ||
      host.startsWith('localhost:')
    );
  }

  function originAllowed(req) {
    const origin = req.headers.origin;
    if (origin === undefined) return true; // curl / 本机脚本
    let parsed;
    try {
      parsed = new URL(String(origin));
    } catch {
      return false;
    }
    if (parsed.protocol !== 'http:') return false;
    return parsed.host.toLowerCase() === String(req.headers.host ?? '').toLowerCase();
  }

  function contentTypeIsJson(req) {
    const ct = String(req.headers['content-type'] ?? '').toLowerCase();
    return ct.startsWith('application/json');
  }

  async function readPostBody(req, res) {
    if (!originAllowed(req)) {
      sendApiError(res, 403, 'ORIGIN_NOT_ALLOWED', '仅允许来自本机页面的请求');
      return null;
    }
    if (!contentTypeIsJson(req)) {
      sendApiError(res, 415, 'UNSUPPORTED_MEDIA_TYPE', '请求必须使用 application/json');
      return null;
    }
    const read = await readRequestBody(req, config.maxBodyBytes);
    if (!read.ok) {
      if (read.reason === 'too_large') {
        sendApiError(res, 413, 'BODY_TOO_LARGE', `请求体超过限制（${Math.round(config.maxBodyBytes / 1024)}KB）`, { close: true });
      } else {
        sendApiError(res, 400, 'BODY_READ_ERROR', '无法读取请求体');
      }
      return null;
    }
    if (read.buffer.length === 0) return { value: {} };
    let parsed;
    try {
      parsed = JSON.parse(read.buffer.toString('utf8'));
    } catch {
      sendApiError(res, 400, 'INVALID_JSON', '请求体不是合法 JSON');
      return null;
    }
    if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
      sendApiError(res, 400, 'INVALID_BODY', '请求体必须是 JSON 对象');
      return null;
    }
    return { value: parsed };
  }

  async function handleApi(req, res, pathname) {
    if (pathname === '/api/state') {
      if (req.method !== 'GET') {
        sendApiError(res, 405, 'METHOD_NOT_ALLOWED', '仅支持 GET');
        return;
      }
      sendJson(res, 200, { ok: true, state: publicState() });
      return;
    }
    if (pathname === '/api/reset') {
      if (req.method !== 'POST') {
        sendApiError(res, 405, 'METHOD_NOT_ALLOWED', '仅支持 POST');
        return;
      }
      const body = await readPostBody(req, res);
      if (!body) return;
      const result = actionReset();
      sendJson(res, result.status, result.body);
      return;
    }

    const actionMap = {
      '/api/login': () => actionLogin,
      '/api/exchange': () => actionExchange,
      '/api/vehicles': () => actionVehicles,
      '/api/select-vehicle': () => actionSelectVehicle,
      '/api/status': () => actionStatus,
      '/api/vehicle-image': () => actionVehicleImage,
    };
    let energyKind = null;
    const energyMatch = pathname.match(/^\/api\/energy\/([a-z]+)$/);
    if (energyMatch) energyKind = energyMatch[1];
    const isKnown =
      Object.prototype.hasOwnProperty.call(actionMap, pathname) ||
      (energyMatch && ENERGY_KINDS.includes(energyKind));

    if (!isKnown && pathname.startsWith('/api/energy/')) {
      if (req.method !== 'POST') {
        sendApiError(res, 405, 'METHOD_NOT_ALLOWED', '仅支持 POST');
        return;
      }
      sendApiError(res, 400, 'UNKNOWN_ENERGY_KIND', '未知能耗接口类型');
      return;
    }
    if (!isKnown) {
      sendApiError(res, 404, 'NOT_FOUND', '接口不存在');
      return;
    }
    if (req.method !== 'POST') {
      sendApiError(res, 405, 'METHOD_NOT_ALLOWED', '仅支持 POST');
      return;
    }
    const body = await readPostBody(req, res);
    if (!body) return;
    let result;
    if (energyMatch) {
      result = await actionEnergy(energyKind, body.value);
    } else {
      const factory = actionMap[pathname];
      const action = factory();
      result = await action(body.value);
    }
    sendJson(res, result.status, result.body);
  }

  async function handle(req, res) {
    let parsedUrl;
    try {
      parsedUrl = new URL(req.url || '/', 'http://127.0.0.1');
    } catch {
      sendText(res, 400, 'Bad Request');
      return;
    }
    const pathname = parsedUrl.pathname;
    if (!hostAllowed(req)) {
      if (pathname.startsWith('/api/')) sendApiError(res, 403, 'HOST_NOT_ALLOWED', 'Host 不被允许');
      else sendText(res, 403, 'Forbidden');
      return;
    }
    if (pathname === '/favicon.ico') {
      res.writeHead(204, { ...SECURITY_HEADERS, 'Cache-Control': 'no-store' });
      res.end();
      return;
    }
    if (pathname.startsWith('/api/')) {
      await handleApi(req, res, pathname);
      return;
    }
    if (req.method !== 'GET' && req.method !== 'HEAD') {
      sendText(res, 405, 'Method Not Allowed', { Allow: 'GET, HEAD' });
      return;
    }
    const asset = staticAssets.get(pathname);
    if (!asset) {
      sendText(res, 404, 'Not Found');
      return;
    }
    res.writeHead(200, {
      ...SECURITY_HEADERS,
      'Content-Type': asset.type,
      'Content-Length': asset.body.length,
      'Cache-Control': 'no-store',
    });
    if (req.method === 'HEAD') res.end();
    else res.end(asset.body);
  }

  function handler(req, res) {
    const startedPath = (() => {
      try {
        return new URL(req.url || '/', 'http://127.0.0.1').pathname;
      } catch {
        return '/';
      }
    })();
    res.on('finish', () => {
      // 仅记录方法/路径/状态码；不记录查询串、请求体、响应体、请求头或上游错误。
      console.log(`[web-verify] ${req.method || '-'} ${startedPath} -> ${res.statusCode}`);
    });
    Promise.resolve()
      .then(() => handle(req, res))
      .catch((error) => {
        const safeMessage = sanitizeMessage(error?.message || error?.name || 'unknown');
        console.error(`[web-verify] internal error: ${safeMessage}`);
        if (!res.headersSent) {
          sendJson(res, 500, {
            ok: false,
            error: { code: 'INTERNAL_ERROR', message: '服务内部错误（详情已脱敏，请查看服务端终端）' },
          });
        } else {
          try {
            res.destroy();
          } catch {
            // ignore
          }
        }
      });
  }

  return { handler, config, upstream };
}

function isMainModule() {
  try {
    if (!process.argv[1]) return false;
    const self = fs.realpathSync(fileURLToPath(import.meta.url));
    const entry = fs.realpathSync(process.argv[1]);
    return pathToFileURL(self).href === pathToFileURL(entry).href;
  } catch {
    return false;
  }
}

function main(argv = process.argv.slice(2)) {
  const nodeMajor = Number(String(process.versions.node).split('.')[0]);
  if (!Number.isFinite(nodeMajor) || nodeMajor < 20) {
    console.error(`[web-verify] 需要 Node.js 20+（当前 ${process.versions.node}）。`);
    process.exitCode = 1;
    return;
  }
  let args;
  try {
    args = parseCliArgs(argv);
  } catch (error) {
    console.error(`[web-verify] ${error.message}`);
    console.error('运行 node web-verify/server.mjs --help 查看用法。');
    process.exitCode = 1;
    return;
  }
  if (args.help) {
    console.log(usageText());
    return;
  }
  let config;
  try {
    config = resolveConfig({ env: process.env, overrides: args.overrides });
  } catch (error) {
    console.error(`[web-verify] 配置错误：${error.message}`);
    process.exitCode = 1;
    return;
  }
  let app;
  try {
    app = createWebVerifyApp({ config });
  } catch (error) {
    console.error(`[web-verify] 初始化失败：${sanitizeMessage(error?.message || error?.name || 'unknown')}`);
    process.exitCode = 1;
    return;
  }
  const server = http.createServer(app.handler);
  server.on('error', (error) => {
    if (error?.code === 'EADDRINUSE') {
      console.error(`[web-verify] 端口 ${config.port} 已被占用；请使用 --port 或 PORT 指定其它端口。`);
    } else {
      console.error(`[web-verify] 启动失败：${redactText(error?.code || error?.name || 'unknown')}`);
    }
    process.exitCode = 1;
  });
  server.listen(config.port, config.host, () => {
    const addr = server.address();
    const port = typeof addr === 'object' && addr ? addr.port : config.port;
    console.log('MG Go 本机网页验证台已启动');
    console.log(`地址：http://${config.host}:${port}`);
    console.log(
      `配置：Zone 预设 ${config.presetName}；x-token ${config.tokenStyle}；nonce 后缀 ${config.nonceLength} 位；appKey ${summarizeConfig(config).appKeyMasked}；deviceId ${maskDeviceId(config.deviceId)}；上游超时 ${Math.round(config.timeoutMs / 1000)}s`,
    );
    console.log('登录：每次启动最多 1 次 loginV2 真实请求（无论成败）；默认账号字段 mobile；失败/用完需重启服务。');
    console.log('安全：仅监听 127.0.0.1；真实登录可能挤掉手机 MG Live；仅使用本人账号；只读；风险自担。');
    console.log('会话/token 仅保存在本 Node 进程内存，不落盘、不写敏感日志（仅输出方法/路径/状态）；Ctrl+C 即清空。');
  });
  const shutdown = () => {
    try {
      server.close();
      server.closeAllConnections?.();
    } catch {
      // ignore
    }
    process.exit(0);
  };
  process.on('SIGINT', shutdown);
  process.on('SIGTERM', shutdown);
}

if (isMainModule()) {
  main();
}

export { main };
