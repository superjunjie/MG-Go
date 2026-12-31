#!/usr/bin/env node
// 高德本机验证台（仅 127.0.0.1）：无头 Chrome 展示高德官网扫码登录，
// 会话仅在本机 Chrome 临时 profile 与 Node 内存中；不记录、不返回 Cookie/Token。
//
// 用法：node amap-verify/server.mjs [--port 8792] [--debug-port 9333]
//
// 能力：
// 1) GET  /api/state        登录二维码 + 登录态（不含 Cookie）
// 2) POST /api/refresh      重新打开高德官网生成新二维码
// 3) POST /api/logout       清除浏览器 Cookie 并重新生成二维码
// 4) POST /api/amap/checklogin  用当前高德登录态调用 /service/checklogin?
// 5) POST /api/amap/history     type=search|route → /service/getHistory
// 6) POST /api/probe        自定义 GET 高德接口（带登录 Cookie，仅 amap/gaode 域名）
// 7) POST /api/share        验证高德“行程报告”分享链接（解析 urlParameter → m5 分享接口）
// 8) POST /api/check-share   仅解析分享链接（不发上游，测试用）

import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { spawn } from 'node:child_process';
import { setTimeout as sleep } from 'node:timers/promises';
import {
  cookiesForHost,
  detectShareKind,
  extractShareUrl,
  fetchShareReport,
  maskName,
  maskPhone,
  naviTypeLabel,
  normalizeProbeUrl,
  publicState,
  resolveShareUrl,
  sanitizeForDisplay,
} from './lib.mjs';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const PUBLIC_DIR = path.join(__dirname, 'public');

function arg(name, fallback) {
  const i = process.argv.indexOf('--' + name);
  if (i >= 0 && process.argv[i + 1]) return process.argv[i + 1];
  return fallback;
}

const PORT = Number(arg('port', process.env.AMAP_VERIFY_PORT || '8792'));
const CHROME_DEBUG_PORT = Number(arg('debug-port', '9333'));
const CHROME_PATH = arg(
  'chrome',
  process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
);
const PROFILE_DIR = `/tmp/mggo-amap-chrome-${process.pid}`;
const MAX_BODY = 32 * 1024;
const ALLOWED_ORIGINS = new Set([
  `http://127.0.0.1:${PORT}`,
  `http://localhost:${PORT}`,
]);

const state = {
  ok: true,
  phase: 'starting',
  error: null,
  qrDataUrl: '',
  qrUpdatedAt: null,
  statusText: '',
  scanned: false,
  loggedIn: false,
  user: null,
  cookieNames: [],
  cookieCount: 0,
  loginAt: null,
  lastCheckAt: null,
  chromeReady: false,
  note: '',
};

let chromeProc = null;
let ws = null;
let msgId = 0;
const pending = new Map();
let pollTimer = null;
let polling = false;
let loggedInSince = 0;
let qrFirstSeenAt = 0;
let lastQr = '';
let reloading = false;
let reloadAt = 0;
let shuttingDown = false;

function logStatus(message) {
  console.log(`[amap-verify] ${message}`);
}

function setPhase(phase, patch = {}) {
  Object.assign(state, patch, { phase });
}

async function launchChrome() {
  try {
    fs.rmSync(PROFILE_DIR, { recursive: true, force: true });
  } catch {}
  chromeProc = spawn(CHROME_PATH, [
    '--headless=new',
    '--disable-gpu',
    `--remote-debugging-port=${CHROME_DEBUG_PORT}`,
    `--user-data-dir=${PROFILE_DIR}`,
    '--window-size=1280,1000',
    '--lang=zh-CN',
    '--no-first-run',
    '--no-default-browser-check',
    '--disable-background-networking',
    '--disable-sync',
    'about:blank',
  ], { stdio: 'ignore' });
  chromeProc.on('exit', () => {
    if (shuttingDown) return;
    state.chromeReady = false;
    state.phase = 'error';
    state.error = '高德登录浏览器进程已退出；点击「重新生成二维码」可重新启动。';
    logStatus('chrome exited unexpectedly');
  });
  let targets = null;
  for (let i = 0; i < 60; i++) {
    try {
      const res = await fetch(`http://127.0.0.1:${CHROME_DEBUG_PORT}/json/list`);
      targets = await res.json();
      if (Array.isArray(targets) && targets.some((t) => t.type === 'page')) break;
    } catch {}
    await sleep(250);
  }
  const page = (targets || []).find((t) => t.type === 'page');
  if (!page) throw new Error('无法连接无头 Chrome（CDP）');
  await connectCdp(page.webSocketDebuggerUrl);
  await cdp('Page.enable');
  await cdp('Runtime.enable');
  await cdp('Network.enable');
  state.chromeReady = true;
  state.error = null;
  await openAmapHome();
  logStatus('chrome ready; waiting for QR scan');
}

function connectCdp(wsUrl) {
  return new Promise((resolve, reject) => {
    ws = new WebSocket(wsUrl);
    ws.addEventListener('message', (ev) => {
      let msg;
      try { msg = JSON.parse(ev.data); } catch { return; }
      if (msg.id && pending.has(msg.id)) {
        const p = pending.get(msg.id);
        pending.delete(msg.id);
        if (msg.error) p.reject(new Error(msg.error.message || JSON.stringify(msg.error)));
        else p.resolve(msg.result);
      }
    });
    ws.addEventListener('open', () => resolve());
    ws.addEventListener('error', (e) => reject(new Error('CDP WebSocket 连接失败')));
    ws.addEventListener('close', () => {
      for (const p of pending.values()) p.reject(new Error('CDP 连接已关闭'));
      pending.clear();
    });
  });
}

function cdp(method, params = {}) {
  return new Promise((resolve, reject) => {
    if (!ws || ws.readyState !== 1) {
      reject(new Error('CDP 未连接'));
      return;
    }
    const id = ++msgId;
    const timer = setTimeout(() => {
      pending.delete(id);
      reject(new Error(`CDP 超时：${method}`));
    }, 20000);
    pending.set(id, {
      resolve: (v) => { clearTimeout(timer); resolve(v); },
      reject: (e) => { clearTimeout(timer); reject(e); },
    });
    ws.send(JSON.stringify({ id, method, params }));
  });
}

async function evaluate(expression) {
  const result = await cdp('Runtime.evaluate', {
    expression,
    awaitPromise: true,
    returnByValue: true,
  });
  if (result.exceptionDetails) {
    throw new Error(result.exceptionDetails.text || '页面脚本执行失败');
  }
  return result.result ? result.result.value : undefined;
}

async function getAllCookies() {
  try {
    const r = await cdp('Network.getAllCookies');
    return Array.isArray(r.cookies) ? r.cookies : [];
  } catch {
    return [];
  }
}

async function openAmapHome() {
  if (!ws || ws.readyState !== 1) throw new Error('CDP 未连接');
  reloading = true;
  reloadAt = Date.now();
  try {
    await cdp('Page.navigate', { url: 'https://www.amap.com/' });
    await sleep(4500);
    lastQr = '';
    qrFirstSeenAt = 0;
    state.qrDataUrl = '';
    state.qrUpdatedAt = null;
    state.statusText = '正在打开高德官网…';
    state.scanned = false;
    if (!state.loggedIn) state.phase = 'waiting_scan';
  } finally {
    reloading = false;
  }
}

async function readLoginState() {
  const js = `(() => {
    const modal = document.querySelector('.amap-biz-login');
    const qrImg = document.querySelector('img.amap-qrcode-login-qrcode-img')
      || document.querySelector('.amap-qrcode-login-qrcode-wrapper img');
    const qr = qrImg && qrImg.src ? qrImg.src : '';
    const loginBox = document.querySelector('.amap-qrcode-login');
    const text = loginBox ? (loginBox.innerText || '').replace(/\\s+/g, ' ').trim().slice(0, 200) : '';
    const u = (window.amap && window.amap.userinfo) || null;
    let user = null;
    if (u && typeof u === 'object') {
      const pick = (...keys) => {
        for (const k of keys) {
          if (u[k] !== undefined && u[k] !== null && u[k] !== '') return String(u[k]);
        }
        return '';
      };
      user = { id: pick('id', 'uid', 'userId'), nick: pick('nickname', 'nick', 'name', 'userName'), mobile: pick('mobile', 'phone') };
    }
    return JSON.stringify({ modal: !!modal, qr: qr.slice(0, 200000), text, user });
  })()`;
  const raw = await evaluate(js);
  let parsed;
  try { parsed = JSON.parse(raw); } catch { parsed = null; }
  if (!parsed) return;
  const now = Date.now();
  state.lastCheckAt = new Date(now).toISOString();
  if (parsed.user) {
    const u = parsed.user;
    const cookies = await getAllCookies();
    const amapCookies = cookies.filter((c) => /(^|\.)(amap\.com|gaode\.com)$/i.test(String(c.domain || '').replace(/^\./, '')));
    state.loggedIn = true;
    state.scanned = true;
    state.phase = 'logged_in';
    state.qrDataUrl = '';
    state.statusText = '已登录高德账号';
    state.user = {
      nick: u.nick ? maskName(u.nick) : '',
      mobile: u.mobile ? maskPhone(u.mobile) : '',
      hasId: Boolean(u.id),
    };
    state.cookieNames = amapCookies.map((c) => c.name).sort();
    state.cookieCount = amapCookies.length;
    if (!state.loginAt) {
      state.loginAt = new Date(now).toISOString();
      loggedInSince = now;
      logStatus('login detected (session kept in memory only)');
    }
    return;
  }
  // 已登录后 userinfo 消失：可能退出登录或会话失效
  if (state.loggedIn && !parsed.user) {
    const cookies = await getAllCookies();
    const stillHas = cookies.some((c) => /amap\.com$/i.test(String(c.domain || '').replace(/^\./, '')) && /^(isg|_lfit|_m_h5_tk|_m_h5_tk_enc)$/i.test(c.name));
    if (!stillHas && parsed.modal) {
      state.loggedIn = false;
      state.loginAt = null;
      state.user = null;
      state.cookieNames = [];
      state.cookieCount = 0;
      loggedInSince = 0;
      logStatus('session ended; waiting for new QR scan');
    }
  }
  state.loggedIn = false;
  state.user = null;
  state.scanned = false;
  state.cookieNames = [];
  state.cookieCount = 0;
  state.loginAt = null;
  if (parsed.qr) {
    // 高德二维码失效/要求刷新时，自动重新加载获取新二维码
    if (/失效|过期|点击刷新|刷新二维码/.test(parsed.text || '') && !reloading && Date.now() - reloadAt > 5000) {
      state.statusText = '二维码已过期，正在重新生成…';
      await openAmapHome();
      return;
    }
    if (parsed.qr !== lastQr) {
      lastQr = parsed.qr;
      state.qrDataUrl = parsed.qr;
      state.qrUpdatedAt = new Date(now).toISOString();
      qrFirstSeenAt = now;
    }
    const isConfirm = /确认|扫描成功|已扫描|请在手机/.test(parsed.text || '');
    state.phase = isConfirm ? 'scanned' : 'waiting_scan';
    state.scanned = isConfirm;
    state.statusText = isConfirm
      ? (parsed.text || '已扫描，请在手机高德上确认登录')
      : '请使用高德地图 APP 扫码登录（右上角「更多」→ 扫一扫）';
    state.error = null;
    return;
  }
  // 弹窗关闭或 userinfo 未就绪时，尝试用 Web 登录态 checklogin 兜底判断
  if (!parsed.modal) {
    try {
      const res = await cdp('Runtime.evaluate', {
        expression: `fetch('/service/checklogin?', {method:'POST', credentials:'include'}).then(r=>r.text()).catch(()=> '')`,
        awaitPromise: true,
        returnByValue: true,
      });
      const txt = String(res.result?.value || '');
      if (txt && !/暂无登录/.test(txt) && !/^\s*</.test(txt)) {
        const cookies = await getAllCookies();
        const amapCookies = cookies.filter((c) => /(^|\.)(amap\.com|gaode\.com)$/i.test(String(c.domain || '').replace(/^\./, '')));
        let info = null;
        try { info = JSON.parse(txt); } catch {}
        state.loggedIn = true;
        state.scanned = true;
        state.phase = 'logged_in';
        state.qrDataUrl = '';
        state.statusText = '已登录高德账号';
        state.user = { nick: '', mobile: '', hasId: Boolean(info && info.data) };
        state.cookieNames = amapCookies.map((c) => c.name).sort();
        state.cookieCount = amapCookies.length;
        state.lastCheckAt = new Date(now).toISOString();
        if (!state.loginAt) {
          state.loginAt = new Date(now).toISOString();
          loggedInSince = now;
          logStatus('login detected via checklogin (session kept in memory only)');
        }
        return;
      }
    } catch {}
  }
  state.qrDataUrl = '';
  if (!parsed.modal && !reloading) {
    // 登录弹窗被关闭：重新加载高德首页生成新的二维码（限频）
    if (Date.now() - reloadAt > 7000) {
      state.statusText = '正在刷新高德登录二维码…';
      await openAmapHome();
    }
  } else if (!parsed.qr) {
    state.statusText = '正在生成高德登录二维码…';
    state.phase = 'starting';
  }
}

async function pollLoop() {
  if (polling || shuttingDown) return;
  polling = true;
  try {
    if (!state.chromeReady || !ws) return;
    await readLoginState();
    // 登录后每 10 次轮询做一次 checklogin 会话校验；已登录时 QR 轮询仍轻量运行
    if (state.loggedIn && Date.now() - loggedInSince > 120000) {
      try {
        const r = await callAmap('POST', 'https://www.amap.com/service/checklogin?', null);
        if (r && r.json && /暂无登录/.test(String(r.json.data || ''))) {
          state.loggedIn = false;
          state.loginAt = null;
          state.user = null;
          state.cookieNames = [];
          state.cookieCount = 0;
          loggedInSince = 0;
          await openAmapHome();
        }
      } catch {}
    }
    // QR 长时间未更新时刷新一次（高德会自行刷新；这里兜底）
    if (!state.loggedIn && state.qrDataUrl && qrFirstSeenAt && Date.now() - qrFirstSeenAt > 120000) {
      await openAmapHome();
    }
  } catch (e) {
    state.error = String(e.message || e);
  } finally {
    polling = false;
  }
}

async function callAmap(method, url, body) {
  const cookies = await getAllCookies();
  let parsedUrl;
  try { parsedUrl = new URL(url); } catch { throw new Error('URL 不合法'); }
  const matched = cookiesForHost(cookies, parsedUrl.hostname);
  const cookieHeader = matched.map((c) => `${c.name}=${c.value}`).join('; ');
  const headers = {
    'User-Agent': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
    Accept: 'application/json, text/plain, */*',
    'Accept-Language': 'zh-CN,zh;q=0.9',
    Referer: 'https://www.amap.com/',
    Origin: 'https://www.amap.com',
  };
  if (cookieHeader) headers.Cookie = cookieHeader;
  const init = { method, headers, redirect: 'follow' };
  if (body !== null && body !== undefined) {
    headers['Content-Type'] = 'application/x-www-form-urlencoded';
    init.body = typeof body === 'string' ? body : new URLSearchParams(body).toString();
  }
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 20000);
  init.signal = controller.signal;
  try {
    const res = await fetch(url, init);
    const text = await res.text();
    let json = null;
    try { json = JSON.parse(text); } catch {}
    return {
      status: res.status,
      contentType: res.headers.get('content-type') || '',
      json,
      text,
      bytes: Buffer.byteLength(text),
    };
  } finally {
    clearTimeout(timer);
  }
}

async function handleProbe(url) {
  const target = normalizeProbeUrl(url);
  const r = await callAmap('GET', target, null);
  return {
    ok: true,
    url: target,
    status: r.status,
    contentType: r.contentType,
    bytes: r.bytes,
    json: r.json ? sanitizeForDisplay(r.json) : null,
    text: r.json ? null : sanitizeForDisplay(r.text),
  };
}

async function handleHistory(kind) {
  const type = kind === 'route' ? '302,303,304' : '301';
  const r = await handleProbe(`/service/getHistory?type=${type}`);
  return { ...r, kind: kind === 'route' ? 'route' : 'search', type };
}

async function handleShare(input) {
  const resolved = await resolveShareUrl(input);
  if (!resolved.urlParameter) {
    // 交给 fetchShareReport 做类型诊断（足迹分享图 / 实时路线分享 / 行程报告）
    const report = await fetchShareReport({ finalUrl: resolved.finalUrl });
    return { ok: Boolean(report.ok), resolved, ...report };
  }
  const report = await fetchShareReport({ finalUrl: resolved.finalUrl });
  return { ok: Boolean(report.ok), resolved, ...report };
}

function sendJson(res, status, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(body),
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
    'Referrer-Policy': 'no-referrer',
  });
  res.end(body);
}

function sendText(res, status, text, type = 'text/plain; charset=utf-8') {
  res.writeHead(status, {
    'Content-Type': type,
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
  });
  res.end(text);
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    req.on('data', (chunk) => {
      size += chunk.length;
      if (size > MAX_BODY) {
        reject(new Error('请求体过大'));
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', () => {
      const raw = Buffer.concat(chunks).toString('utf8');
      if (!raw.trim()) return resolve({});
      try {
        const parsed = JSON.parse(raw);
        if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return reject(new Error('JSON 必须是对象'));
        resolve(parsed);
      } catch {
        reject(new Error('请求体不是合法 JSON'));
      }
    });
    req.on('error', reject);
  });
}

function hostAllowed(req) {
  const host = String(req.headers.host || '').toLowerCase();
  return host === `127.0.0.1:${PORT}` || host === `localhost:${PORT}` || host === '127.0.0.1' || host === 'localhost';
}

function originAllowed(req) {
  const origin = req.headers.origin;
  if (!origin) return true; // curl / 本机脚本
  return ALLOWED_ORIGINS.has(String(origin));
}

const STATIC = new Map([
  ['/', ['index.html', 'text/html; charset=utf-8']],
  ['/index.html', ['index.html', 'text/html; charset=utf-8']],
  ['/app.js', ['app.js', 'text/javascript; charset=utf-8']],
  ['/styles.css', ['styles.css', 'text/css; charset=utf-8']],
]);

async function handleApi(req, res, pathname) {
  if (req.method === 'GET' && pathname === '/api/state') {
    state.ok = state.phase !== 'error';
    sendJson(res, 200, { ok: true, state: publicState(state) });
    return;
  }
  if (req.method !== 'POST') {
    sendJson(res, 405, { ok: false, error: { code: 'METHOD_NOT_ALLOWED', message: '仅支持 POST' } });
    return;
  }
  if (!originAllowed(req)) {
    sendJson(res, 403, { ok: false, error: { code: 'ORIGIN_NOT_ALLOWED', message: 'Origin 不被允许' } });
    return;
  }
  const ct = String(req.headers['content-type'] || '');
  if (!ct.toLowerCase().includes('application/json')) {
    sendJson(res, 415, { ok: false, error: { code: 'UNSUPPORTED_MEDIA_TYPE', message: 'Content-Type 需为 application/json' } });
    return;
  }
  let body;
  try {
    body = await readBody(req);
  } catch (e) {
    sendJson(res, 400, { ok: false, error: { code: 'BAD_JSON', message: String(e.message || e) } });
    return;
  }
  try {
    switch (pathname) {
      case '/api/refresh': {
        state.error = null;
        await openAmapHome();
        sendJson(res, 200, { ok: true, state: publicState(state) });
        return;
      }
      case '/api/logout': {
        try { await cdp('Network.clearBrowserCookies'); } catch {}
        state.loggedIn = false;
        state.loginAt = null;
        state.user = null;
        state.cookieNames = [];
        state.cookieCount = 0;
        loggedInSince = 0;
        await openAmapHome();
        sendJson(res, 200, { ok: true, state: publicState(state) });
        return;
      }
      case '/api/amap/checklogin': {
        if (!state.loggedIn) {
          sendJson(res, 409, { ok: false, error: { code: 'LOGIN_REQUIRED', message: '尚未完成高德扫码登录' }, state: publicState(state) });
          return;
        }
        const r = await callAmap('POST', 'https://www.amap.com/service/checklogin?', null);
        sendJson(res, 200, { ok: true, status: r.status, json: r.json ? sanitizeForDisplay(r.json) : null, text: r.json ? null : sanitizeForDisplay(r.text), state: publicState(state) });
        return;
      }
      case '/api/amap/history': {
        if (!state.loggedIn) {
          sendJson(res, 409, { ok: false, error: { code: 'LOGIN_REQUIRED', message: '尚未完成高德扫码登录' }, state: publicState(state) });
          return;
        }
        const kind = body.kind === 'route' ? 'route' : 'search';
        const result = await handleHistory(kind);
        sendJson(res, 200, result);
        return;
      }
      case '/api/probe': {
        if (!state.loggedIn) {
          sendJson(res, 409, { ok: false, error: { code: 'LOGIN_REQUIRED', message: '尚未完成高德扫码登录' }, state: publicState(state) });
          return;
        }
        const result = await handleProbe(body.url);
        sendJson(res, 200, result);
        return;
      }
      case '/api/check-share': {
        const resolved = await resolveShareUrl(body.url);
        sendJson(res, 200, { ok: Boolean(resolved.urlParameter), resolved, kind: detectShareKind(resolved.finalUrl).kind });
        return;
      }
      case '/api/share': {
        const result = await handleShare(body.url);
        sendJson(res, 200, result);
        return;
      }
      default:
        sendJson(res, 404, { ok: false, error: { code: 'NOT_FOUND', message: '未知接口' } });
    }
  } catch (e) {
    sendJson(res, 200, { ok: false, error: { code: 'AMAP_VERIFY_ERROR', message: String(e.message || e) } });
  }
}

const server = http.createServer(async (req, res) => {
  try {
    if (!hostAllowed(req)) {
      sendText(res, 403, 'Host 不被允许');
      return;
    }
    let parsed;
    try { parsed = new URL(req.url || '/', `http://127.0.0.1:${PORT}`); } catch { sendText(res, 400, 'Bad Request'); return; }
    const pathname = parsed.pathname;
    if (pathname.startsWith('/api/')) {
      await handleApi(req, res, pathname);
      return;
    }
    if (req.method !== 'GET' && req.method !== 'HEAD') {
      sendText(res, 405, 'Method Not Allowed');
      return;
    }
    const entry = STATIC.get(pathname);
    if (!entry) {
      sendText(res, 404, 'Not Found');
      return;
    }
    const file = path.join(PUBLIC_DIR, entry[0]);
    const data = fs.readFileSync(file);
    res.writeHead(200, {
      'Content-Type': entry[1],
      'Content-Length': data.length,
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
      'Referrer-Policy': 'no-referrer',
      'X-Frame-Options': 'DENY',
      'Content-Security-Policy': "default-src 'self'; img-src 'self' data:; style-src 'self' 'unsafe-inline'; script-src 'self'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
    });
    if (req.method === 'HEAD') res.end();
    else res.end(data);
  } catch (e) {
    try { sendJson(res, 500, { ok: false, error: { code: 'INTERNAL', message: String(e.message || e) } }); } catch {}
  }
});

async function shutdown() {
  if (shuttingDown) return;
  shuttingDown = true;
  if (pollTimer) clearInterval(pollTimer);
  try { if (ws) ws.close(); } catch {}
  try { if (chromeProc && !chromeProc.killed) chromeProc.kill('SIGTERM'); } catch {}
  await sleep(300);
  try { fs.rmSync(PROFILE_DIR, { recursive: true, force: true }); } catch {}
  try { server.close(); } catch {}
}

process.on('SIGINT', async () => { await shutdown(); process.exit(0); });
process.on('SIGTERM', async () => { await shutdown(); process.exit(0); });

server.listen(PORT, '127.0.0.1', async () => {
  logStatus(`listening on http://127.0.0.1:${PORT}`);
  try {
    await launchChrome();
    pollTimer = setInterval(() => { void pollLoop(); }, 1300);
    void pollLoop();
  } catch (e) {
    state.phase = 'error';
    state.error = `启动高德登录浏览器失败：${String(e.message || e)}`;
    logStatus(state.error);
  }
});
