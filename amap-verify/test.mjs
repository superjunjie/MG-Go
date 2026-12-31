import test from 'node:test';
import assert from 'node:assert/strict';
import {
  cookiesForHost,
  extractShareUrl,
  extractUrlParameter,
  fetchShareReport,
  maskName,
  maskPhone,
  naviTypeLabel,
  normalizeProbeUrl,
  resolveShareUrl,
  sanitizeForDisplay,
  summarizeRestoration,
  summarizeShareInfo,
  detectShareKind,
} from './lib.mjs';

test('extractShareUrl：从分享文案/裸短链中提取链接', () => {
  assert.equal(extractShareUrl('快来看我的行程 https://surl.amap.com/2OANTKQ61ncrE 复制打开'), 'https://surl.amap.com/2OANTKQ61ncrE');
  assert.equal(extractShareUrl('surl.amap.com/abc123'), 'https://surl.amap.com/abc123');
  assert.equal(extractShareUrl('没有链接'), '');
  assert.equal(extractShareUrl('https://example.com/x'), 'https://example.com/x');
});

test('extractUrlParameter：解析 static3 行程报告链接', () => {
  const u = 'https://static3.amap.com/activity/2020NewDriveSafeV5/index.html?from=main&urlParameter=mZ1M8m5l%2BrrsdSytEKcwa%2BTHkB&share_type=url';
  assert.equal(extractUrlParameter(u), 'mZ1M8m5l+rrsdSytEKcwa+THkB');
  assert.equal(extractUrlParameter('https://www.amap.com/'), '');
});

test('naviType 编码与脱敏工具', () => {
  assert.equal(naviTypeLabel(2), '驾车');
  assert.equal(naviTypeLabel(9), '摩托车');
  assert.equal(naviTypeLabel(1), '骑行/步行');
  assert.equal(naviTypeLabel(3), '公交');
  assert.equal(maskPhone('13800138000'), '138****8000');
  assert.equal(maskName('张三丰'), '张**');
  const safe = sanitizeForDisplay({ token: 'secret', data: { mobile: '13800138000', nickName: '张三丰', route: ['x'] } });
  assert.equal(safe.token, '[已隐藏]');
  assert.equal(safe.data.mobile, '138****8000');
  assert.equal(safe.data.nickName, '张**');
});

test('normalizeProbeUrl：只允许 HTTPS 高德域名', () => {
  assert.equal(normalizeProbeUrl('/service/getHistory?type=301'), 'https://www.amap.com/service/getHistory?type=301');
  assert.equal(normalizeProbeUrl('https://m5.amap.com/ws/share/lbs/info'), 'https://m5.amap.com/ws/share/lbs/info');
  assert.throws(() => normalizeProbeUrl('https://example.com/'), /只允许探测高德域名/);
  assert.throws(() => normalizeProbeUrl('http://www.amap.com/'), /只允许 HTTPS/);
  assert.throws(() => normalizeProbeUrl('not a url'), /URL|高德|HTTPS/);
});

test('cookiesForHost：仅取匹配域名的 Cookie', () => {
  const cookies = [
    { domain: '.amap.com', name: 'tfstk', value: 'a' },
    { domain: 'm5.amap.com', name: 'x', value: 'b' },
    { domain: '.example.com', name: 'y', value: 'c' },
  ];
  const m = cookiesForHost(cookies, 'www.amap.com');
  assert.deepEqual(m.map((c) => c.name), ['tfstk']);
});

test('resolveShareUrl：手工跟随 surl 短链，不自动跳外域', async () => {
  const final = 'https://static3.amap.com/activity/2020NewDriveSafeV5/index.html?urlParameter=abc%2Bdef%3D';
  const calls = [];
  const mockFetch = async (url, init) => {
    calls.push({ url, redirect: init.redirect });
    if (url.startsWith('https://surl.amap.com/')) {
      return { status: 302, ok: false, headers: new Headers({ location: final }), text: async () => '' };
    }
    if (url.startsWith('https://static3.amap.com/')) {
      return { status: 200, ok: true, headers: new Headers(), text: async () => '<html>ok</html>' };
    }
    throw new Error('unexpected url ' + url);
  };
  const r = await resolveShareUrl('https://surl.amap.com/xyz', { fetchImpl: mockFetch });
  assert.equal(r.urlParameter, 'abc+def=');
  assert.equal(calls[0].redirect, 'manual');
  assert.deepEqual(r.chain, ['surl.amap.com/xyz', 'static3.amap.com/activity/2020NewDriveSafeV5/index.html']);
  await assert.rejects(() => resolveShareUrl('https://example.com/a', { fetchImpl: mockFetch }), /不是高德域名/);
});

test('summarizeShareInfo：成功/过期/嵌套结构', () => {
  const expired = summarizeShareInfo({ code: '10001', data: null, message: 'url expired.' });
  assert.equal(expired.ok, false);
  assert.equal(expired.code, '10001');
  assert.match(expired.message, /expired/);
  const ok = summarizeShareInfo({
    code: '1',
    result: true,
    data: {
      shareMembers: [{
        naviType: 2,
        startName: '我的位置',
        driveInfo: { startName: '我的位置', endName: '凌宇(西门)', distance: 30000, duration: 2820 },
        endName: '凌宇(西门)',
      }],
    },
  });
  assert.equal(ok.ok, true);
  assert.equal(ok.naviType, 2);
  assert.equal(ok.naviTypeLabel, '驾车');
  assert.equal(ok.endName, '凌宇(西门)');
  assert.equal(ok.distance, 30000);
});

test('summarizeRestoration：统计轨迹点、首尾点与导航类型', () => {
  const route = { paths: [{ distance: 29800, duration: 2820, polyline: '120.1,30.2;120.3,30.4;120.5,30.6' }] };
  const raw = { code: '1', data: { naviType: 2, restorationInfo: JSON.stringify({ route }) } };
  const s = summarizeRestoration(raw);
  assert.equal(s.ok, true);
  assert.equal(s.naviType, 2);
  assert.equal(s.pointCount, 3);
  assert.deepEqual(s.firstPoint, [120.1, 30.2]);
  assert.deepEqual(s.lastPoint, [120.5, 30.6]);
  assert.equal(s.distanceMeters, 29800);
  assert.equal(s.durationSeconds, 2820);
  const expired = summarizeRestoration({ code: '1', data: { naviType: 9, restorationInfo: '{"result":10,"id_mode":1,"topo_id":[]}' } });
  assert.equal(expired.ok, true);
  assert.equal(expired.naviTypeLabel, '摩托车');
  assert.equal(expired.pointCount, 0);
});

test('fetchShareReport：用 decode 后的 param 调 m5 两接口并汇总', async () => {
  const final = 'https://static3.amap.com/activity/2020NewDriveSafeV5/index.html?urlParameter=abc%2Bdef%3D';
  const calls = [];
  const mockFetch = async (url, init) => {
    calls.push({ url, body: init.body });
    if (url.endsWith('/ws/share/lbs/info')) {
      return { status: 200, text: async () => JSON.stringify({ code: '1', data: { shareMembers: [{ naviType: 2, driveInfo: { startName: 'A', endName: 'B', distance: 1200, duration: 180 } }] } }) };
    }
    if (url.endsWith('/ws/share/lbs/route/restoration')) {
      return { status: 200, text: async () => JSON.stringify({ code: '1', data: { naviType: 2, restorationInfo: JSON.stringify({ route: { paths: [{ polyline: '120.1,30.2;120.2,30.3', distance: 1200, duration: 180 }] } }) } }) };
    }
    throw new Error('unexpected ' + url);
  };
  const r = await fetchShareReport({ finalUrl: final, fetchImpl: mockFetch });
  assert.equal(r.ok, true);
  assert.equal(r.info.naviType, 2);
  assert.equal(r.restoration.pointCount, 2);
  assert.equal(calls.length, 2);
  assert.match(calls[0].body, /param=abc%2Bdef%3D/);
  assert.match(calls[0].body, /from=0/);
  assert.match(calls[1].body, /param=abc%2Bdef%3D/);
  assert.doesNotMatch(calls[1].body, /from=0/);
  const noParam = await fetchShareReport({ finalUrl: 'https://www.amap.com/', fetchImpl: mockFetch });
  assert.equal(noParam.ok, false);
});


test('足迹分享图链接识别：amapuri://footprint/locusDetail?navi_id=…', () => {
  const final = 'https://static8.autonavi.com/activity/2020CommonLanding/index.html?schema=amapuri%3A%2F%2Ffootprint%2FlocusDetail%3Fnavi_id%3Dabc%26travel_type%3D1&gd_from=footprint';
  const kind = detectShareKind(final);
  assert.equal(kind.kind, 'footprint-image');
});

test('fetchShareReport：足迹分享图给出明确改用复制链接/行程报告的诊断', async () => {
  const final = 'https://static8.autonavi.com/activity/2020CommonLanding/index.html?schema=amapuri%3A%2F%2Ffootprint%2FlocusDetail%3Fnavi_id%3Dabc';
  const r = await fetchShareReport({ finalUrl: final });
  assert.equal(r.ok, false);
  assert.equal(r.kind, 'footprint-image');
  assert.match(r.error, /足迹分享图/);
  assert.match(r.error, /复制链接/);
});
