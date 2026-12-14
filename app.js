/* PC방 게임 점검 — 브라우저만으로 동작. data.js(GAMES, GPU_TABLE, CPU_TABLE)를 먼저 불러와야 함. */
(function () {
'use strict';
var $ = function (s, r) { return (r || document).querySelector(s); };
var $$ = function (s, r) { return Array.prototype.slice.call((r || document).querySelectorAll(s)); };
var esc = function (s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]; }); };
var fmt = function (n, d) { if (n == null || !isFinite(n)) return '-'; return Number(n).toLocaleString('ko-KR', { maximumFractionDigits: d == null ? 0 : d, minimumFractionDigits: d || 0 }); };
var median = function (a) { if (!a.length) return NaN; var b = a.slice().sort(function (x, y) { return x - y; }); var m = b.length >> 1; return b.length % 2 ? b[m] : (b[m - 1] + b[m]) / 2; };
var sleep = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); };
var store = {
  get: function (k, d) { try { var v = localStorage.getItem(k); return v == null ? d : JSON.parse(v); } catch (e) { return d; } },
  set: function (k, v) { try { localStorage.setItem(k, JSON.stringify(v)); return true; } catch (e) { return false; } }
};
var KEY = 'pcbang_check_v1';
var toastT;
function toast(msg, ms) { var t = $('#toast'); t.textContent = msg; t.classList.add('show'); clearTimeout(toastT); toastT = setTimeout(function () { t.classList.remove('show'); }, ms || Math.max(2200, Math.min(7000, String(msg).length * 60))); }
// 저장 실패(브라우저 저장 공간 부족): 묶음마다 마지막 저장 결과를 기억했다가, 불러오기가 끝날 때 성공 문구만 보이지 않게 함께 알림
var saveFail = {};
function saveKey(name, key, val) { var ok = store.set(key, val); saveFail[name] = !ok; return ok; }
function saveFailText() {
  var nm = { shop: '매장 현황', games: '실전 테스트 기록', fps: '실측 FPS 데이터' }, f = Object.keys(nm).filter(function (k) { return saveFail[k]; }).map(function (k) { return nm[k]; });
  return f.length ? '브라우저 저장 공간이 부족해 저장하지 못했어요(' + f.join('·') + '). 새로 고치면 사라질 수 있어요 — 매장 현황 백업을 받고 오래된 좌석·실전 테스트 기록을 지우세요.' : '';
}
function doneToast(msg) { var w = saveFailText(); if (w) toast(msg + ' · 하지만 ' + w, 9000); else toast(msg); }

/* ---------------- 상태 ---------------- */
var S = store.get(KEY, null) || {};
S.manual = S.manual || {};      // 직접 고른 값 {cpu, gpu, ram, os}
S.det = S.det || {};            // 자동 감지
S.bench = S.bench || {};        // {cpuSingle, cpuMulti, gpu}
S.net = S.net || null;          // 브라우저 인터넷 측정
S.native = S.native || null;    // 윈도우 점검 프로그램 결과 (불러온 뒤 sanitizeNative로 다시 정리)
S.dev = S.dev || {};            // {hz, pollMax, pollAvg, chatter, kbMax, kbChat, react}
S.seat = S.seat || '';
S.opt = Object.assign({ res: '1080', preset: 'mid', target: 'auto' }, S.opt || {});
if (['1080', '1440', '2160'].indexOf(S.opt.res) < 0) S.opt.res = '1080';
if (['low', 'mid', 'high'].indexOf(S.opt.preset) < 0) S.opt.preset = 'mid';
if (['auto', '60', '144', '240'].indexOf(String(S.opt.target)) < 0) S.opt.target = 'auto';
var saveWarned = false;
function save() { var c = {}; for (var k in S) if (k !== 'records') c[k] = S[k]; if (!store.set(KEY, c) && !saveWarned) { saveWarned = true; setTimeout(function () { toast('브라우저 저장 공간이 부족해 점검 결과를 저장하지 못했어요'); }, 0); } }

/* ---------------- 테마 ---------------- */
function applyTheme() {
  var t = store.get('pcbang_theme', null);
  if (!t) t = (window.matchMedia && matchMedia('(prefers-color-scheme: dark)').matches) ? 'dark' : 'light';
  document.documentElement.setAttribute('data-theme', t);
  $('#themeBtn').textContent = t === 'dark' ? '밝은 화면' : '어두운 화면';
  var m = document.querySelector('meta[name=theme-color]'); if (m) m.content = t === 'dark' ? '#0E1116' : '#F5F6F8';
}
// 테마가 바뀌면 그래프처럼 색을 직접 칠한 부분도 다시 그림
function themeChanged() { applyTheme(); var gp = $('[data-panel="game"]'); if (gp && !gp.hidden && typeof renderGameDetail === 'function') renderGameDetail(); }
$('#themeBtn').addEventListener('click', function () { var cur = document.documentElement.getAttribute('data-theme'); store.set('pcbang_theme', cur === 'dark' ? 'light' : 'dark'); themeChanged(); });
// 직접 고른 적이 없으면 윈도우·휴대폰의 다크 모드 전환을 바로 따라감
try { var mqDark = window.matchMedia('(prefers-color-scheme: dark)'); var onMq = function () { if (!store.get('pcbang_theme', null)) themeChanged(); }; if (mqDark.addEventListener) mqDark.addEventListener('change', onMq); else if (mqDark.addListener) mqDark.addListener(onMq); } catch (e) {}
applyTheme();

/* ---------------- 탭 ---------------- */
function showTab(name) {
  $$('.tabs button').forEach(function (b) { var on = b.dataset.tab === name; b.setAttribute('aria-selected', on ? 'true' : 'false'); b.tabIndex = on ? 0 : -1; });
  $$('[data-panel]').forEach(function (p) { p.hidden = p.dataset.panel !== name; });
  if (name === 'home') renderSummary();
  if (name === 'games') renderGames();
  if (name === 'log') renderShop();
  if (name === 'game') renderGameTests();
  if (name === 'fix') renderFixes();
  if (name === 'spec') renderSpec();
  if (name === 'dev') { buildKeyboard(); renderChk(); }
  // 장비 테스트를 떠나면 마이크·반응 속도 타이머 같은 진행 중인 장치 테스트를 멈춤
  if (name !== 'dev') document.dispatchEvent(new Event('pcbang:leavedev'));
  try { history.replaceState(null, '', '#' + name); } catch (e) {}
  window.scrollTo(0, 0);
}
$$('.tabs button').forEach(function (b) { b.addEventListener('click', function () { showTab(b.dataset.tab); }); });
// 탭 접근성(WAI-ARIA 탭 패턴): 탭과 내용 연결, 왼쪽·오른쪽 화살표와 Home·End 로 이동
$$('.tabs button').forEach(function (b) {
  b.id = 'tab-' + b.dataset.tab; b.setAttribute('aria-controls', 'panel-' + b.dataset.tab);
  var pn = $('[data-panel="' + b.dataset.tab + '"]'); if (pn) { pn.id = 'panel-' + b.dataset.tab; pn.setAttribute('role', 'tabpanel'); pn.setAttribute('aria-labelledby', b.id); }
});
$('.tabs').addEventListener('keydown', function (e) {
  var tabs = $$('.tabs button'), i = tabs.indexOf(document.activeElement); if (i < 0) return;
  var n = e.key === 'ArrowRight' ? i + 1 : e.key === 'ArrowLeft' ? i - 1 : e.key === 'Home' ? 0 : e.key === 'End' ? tabs.length - 1 : null;
  if (n === null) return;
  e.preventDefault(); n = (n + tabs.length) % tabs.length;
  showTab(tabs[n].dataset.tab); tabs[n].focus();
});
document.addEventListener('click', function (e) { var g = e.target.closest && e.target.closest('[data-goto]'); if (g) { e.preventDefault(); showTab(g.dataset.goto); } });

/* ---------------- 부품 표 ---------------- */
function parseTable(txt, kind) {
  return txt.trim().split('\n').map(function (line) {
    var p = line.split('|').map(function (s) { return s.trim(); });
    var o = { name: p[0] };
    if (kind === 'gpu') { o.score = +p[1]; o.vram = p[2] ? +p[2] : null; o.alias = (p[3] || '').split(',').filter(Boolean); }
    else { o.multi = +p[1]; o.single = +p[2]; o.threads = p[3] ? +p[3] : null; o.alias = (p[4] || '').split(',').filter(Boolean); }
    return o;
  });
}
var GPUS = parseTable(window.GPU_TABLE, 'gpu');
var CPUS = parseTable(window.CPU_TABLE, 'cpu');
var GAMES = window.GAMES;

// 그래픽 이름 정규화: detect-gpu(pmndrs)의 cleanRenderer 방식을 참고해 ANGLE 껍질, Direct3D 꼬리, (R)(TM) 등을 걷어 냄
function cleanRenderer(r) {
  r = String(r || '').toLowerCase();
  r = r.replace(/, or similar$/, '');
  r = r.replace(/.*angle ?\((.+)\)(?: on vulkan [0-9.]+)?$/i, '$1');
  r = r.replace(/\s(\d{1,2}gb|direct3d.+$)|\(r\)|\(tm\)| \([^)]+\)$/g, '');
  r = r.replace(/\(0x[0-9a-f]+\)/g, '');
  r = r.replace(/(?:vulkan|opengl) \d+\.\d+(?:\.\d+)?(?: \((.*)\))?/, '$1');
  r = r.replace(/,\s*(d3d\d+|opengl|vulkan|metal).*$/, '');
  // 'nvidia, nvidia geforce rtx 3060' → 마지막 쉼표 뒤가 모델
  if (r.indexOf(',') >= 0) r = r.split(',').slice(1).join(',');
  return r.replace(/\s+/g, ' ').trim();
}
function gkey(s) {
  return String(s).toLowerCase()
    .replace(/\(r\)|\(tm\)|®|™/g, '')
    .replace(/\b(nvidia|geforce|amd|ati|radeon|intel|graphics|series|gpu|corporation|technologies|inc\.?)\b/g, '')
    .replace(/[^a-z0-9]/g, '');
}
GPUS.forEach(function (g) { g.keys = [gkey(g.name)].concat(g.alias.map(gkey)).filter(Boolean); });
function matchGpu(raw) {
  if (!raw) return null;
  var lower = String(raw).toLowerCase();
  var k = gkey(cleanRenderer(raw)) || gkey(raw);
  var best = null, bestLen = 0;
  GPUS.forEach(function (g) {
    g.keys.forEach(function (key) {
      if (/^\d{3}m$/.test(key) && !/radeon/.test(lower)) return; // 'GTX 680M' 이 'Radeon 680M' 으로 잡히지 않게
      var i = k.indexOf(key);
      while (i >= 0) {
        var next = k.charAt(i + key.length);
        var prev = i > 0 ? k.charAt(i - 1) : '';
        var okNext = !/[0-9]/.test(next);
        var okPrev = !(/[0-9]/.test(prev) && /^[0-9]/.test(key));
        if (okNext && okPrev && key.length > bestLen) { best = g; bestLen = key.length; }
        i = k.indexOf(key, i + 1);
      }
    });
  });
  if (!best) return null;
  // 메모리 용량만 다른 모델(GTX 1060 3GB/6GB 등): 원래 문자열의 용량으로 고름
  var gbm = lower.match(/(\d{1,2})\s?gb/);
  if (gbm) {
    var alt = GPUS.filter(function (g) { return g !== best && g.name.replace(/ \d+GB$/i, '') === best.name.replace(/ \d+GB$/i, '') && g.name.toLowerCase().slice(-(gbm[1].length + 3)) === ' ' + gbm[1] + 'gb'; })[0];
    if (alt) best = alt;
  }
  var mobile = /laptop|mobile|max-q|\bmx\d|notebook/.test(lower) || /\d{3,4}m\b/.test(lower.replace(/radeon \d{3}m/, ''));
  var isIgpuName = /^(radeon)?\d{3}m$/.test(best.keys[0]) || /laptop|내장/i.test(best.name);
  return { name: best.name + (mobile && !isIgpuName ? ' (노트북)' : ''), score: Math.round(best.score * (mobile && !isIgpuName ? 0.72 : 1)), vram: best.vram, base: best };
}
// AMD APU·라이젠 내장 그래픽(이름이 'Radeon Graphics'로만 보일 때) — PassMark 근사치
function isIgpu(name) { return /^intel (hd|uhd|iris)|intel arc \(내장|내장|^radeon (vega|\d{3}m)|radeon \d{3}m|radeon 2cu/i.test(String(name || '')); }
function igpuFromCpu(cpu) {
  var c = String(cpu).toLowerCase(), m;
  var g = function (n, sc) { return { name: n, score: sc, vram: null }; };
  if ((m = c.match(/ryzen\s*[3579]\s*(?:pro\s*)?(\d{4})(g|ge)\b/))) {
    var n = +m[1];
    if (n >= 8700) return g('Radeon 780M (8700G 내장)', 7400);
    if (n >= 8600) return g('Radeon 760M (8600G 내장)', 6000);
    if (n >= 8500) return g('Radeon 740M (8500G 내장)', 4000);
    if (n >= 5700) return g('Radeon Vega 8 (5700G 내장)', 2200);
    if (n >= 5600 || (n >= 4600 && n < 5000)) return g('Radeon Vega 7 (' + n + 'G 내장)', 1700);
    if (n === 3400 || n === 2400) return g('Radeon Vega 11 (' + n + 'G 내장)', 2400);
    if (n === 3200 || n === 2200) return g('Radeon Vega 8 (' + n + 'G 내장)', 1900);
  }
  // 인텔 11세대 이후: 이름이 'Intel(R) UHD Graphics'로만 보이는 경우가 많음 (F 모델은 내장 그래픽 없음)
  if ((m = c.match(/\bi[3579][\s-]*(1[1-4])\d{2}(u|h|p|g\d)/))) return g('Intel UHD (노트북 ' + m[1] + '세대 내장)', 1000); // 예: i5-1235U
  if ((m = c.match(/\bi([3579])[\s-]*(1[1-4])(\d{3})([a-z]*)/))) {
    var tier = +m[1], gen = +m[2], num = +(m[2] + m[3]), suf = m[4] || '';
    if (/f/.test(suf)) return null;
    if (/^(h|u|p|g\d)/.test(suf)) return g('Intel UHD (노트북 ' + gen + '세대 내장)', 1000);
    if (gen === 11) return tier >= 7 ? g('Intel UHD 750 (11세대 내장)', 1500) : g('Intel UHD 730 (11세대 내장)', 1300);
    if (tier >= 7 || (tier === 5 && (num % 1000 >= 500 || /k/.test(suf)))) return g('Intel UHD 770 (' + gen + '세대 내장)', 1700);
    return g('Intel UHD 730 (' + gen + '세대 내장)', 1300);
  }
  // 코어 울트라 200S 데스크톱(225~285, K 포함): 'Intel(R) Graphics'(Xe-LPG 4코어, GTX 1050 Ti 근처). F·KF는 내장 그래픽 없음, 노트북(H·V·U)은 다름
  if ((m = c.match(/ultra\s*[579]\s*(2[2-8]\d)([a-z]*)/))) { if (/f/.test(m[2]) || !/^k?$/.test(m[2])) return null; return g('Intel Graphics (코어 울트라 ' + m[1] + ' 내장)', 5000); }
  // 라이젠 7000·9000 데스크톱(G 아님): 최소 화면 출력용 2CU 내장 그래픽 (F 모델은 내장 그래픽 없음)
  if ((m = c.match(/ryzen\s*[3579]\s*(\d{4})(x3d|x|f)?\b/)) && m[2] === 'f') return null;
  if ((m = c.match(/ryzen\s*[3579]\s*(\d{4})(x3d|x|f)?\b/)) && /^[79]\d{3}$/.test(m[1])) return g('Radeon 2CU (라이젠 ' + m[1] + ' 내장)', 1200);
  return null;
}
function ckey(s) {
  s = String(s).toLowerCase().replace(/\(r\)|\(tm\)|®|™/g, '').replace(/\s+/g, ' ');
  s = s.replace(/라이젠/g, 'ryzen ').replace(/코어/g, 'core ').replace(/인텔/g, '').replace(/울트라/g, 'ultra ');
  var m;
  if ((m = s.match(/core\s*ultra\s*([3579])\s*(?:processor\s*)?(\d{3})([a-z]*)/)) || (m = s.match(/\bultra\s*([3579])\s*(\d{3})([a-z]*)/))) return 'ultra' + m[1] + m[2] + (m[3].indexOf('k') >= 0 ? 'k' : '');
  if ((m = s.match(/\bi([3579])[\s-]*(\d{4,5})([a-z]*)/))) return 'i' + m[1] + m[2] + (/^(h|u|p|y|g\d)/.test(m[3]) ? 'm' + m[3] : m[3].indexOf('k') >= 0 ? 'k' : '');
  if ((m = s.match(/ryzen\s*([3579])?\s*(?:pro\s*)?(\d{4})([a-z0-9]*)/)) || (m = s.match(/^\s*()(\d{4})(x3d|xt|x|g|ge|f)?\s*$/))) {
 var suf = m[3] || ''; if (/^(h|hs|hx|u|hk)/.test(suf)) return 'r' + m[2] + 'm' + suf; suf = /x3d/.test(suf) ? 'x3d' : /xt/.test(suf) ? 'xt' : /x/.test(suf) ? 'x' : /g/.test(suf) ? 'g' : '';
    return 'r' + m[2] + suf;
  }
  if ((m = s.match(/fx[\s-]*(\d{4})/))) return 'fx' + m[1];
  if ((m = s.match(/phenom.*?(\d{3,4})/))) return 'phenom' + m[1];
  if ((m = s.match(/athlon.*?(\d{3,4})(ge|g)?/))) return 'athlon' + m[1] + (m[2] || '');
  if ((m = s.match(/(e\d{4}|q\d{4})/))) return m[1];
  if ((m = s.match(/(?:pentium|celeron).*?\b(g\d{4})\b/))) return m[1]; // 펜티엄·셀러론 G5400 등
  return s.replace(/[^a-z0-9]/g, '');
}
CPUS.forEach(function (c) { c.keys = [ckey(c.name)].concat(c.alias.map(ckey)); });
function matchCpu(raw) {
  if (!raw) return null;
  var k = ckey(raw);
  if (!k) return null;
  var hit = null;
  CPUS.forEach(function (c) { if (!hit && c.keys.indexOf(k) >= 0) hit = c; });
  if (!hit && /^r\d{4}/.test(k)) { // 접미사만 다른 라이젠(예: 5600G → 5600 근사)
    var base = k.replace(/(x3d|xt|x|g)$/, ''); if (/m/.test(k.slice(5))) base = '-';
    CPUS.forEach(function (c) { if (!hit && c.keys[0].replace(/(x3d|xt|x|g)$/, '') === base) hit = c; });
  }
  if (!hit && /^i\d\d{4,5}k$/.test(k)) { var nk = k.slice(0, -1); CPUS.forEach(function (c) { if (!hit && c.keys.indexOf(nk) >= 0) hit = c; }); }
  if (!hit && /^i\d\d{4,5}$/.test(k)) { CPUS.forEach(function (c) { if (!hit && c.keys.indexOf(k + 'k') >= 0) hit = c; }); }
  return hit ? { name: hit.name, multi: hit.multi, single: hit.single, threads: hit.threads } : null;
}
function gpuScoreOfList(list) {
  var sc = (list || []).map(function (n) { var m = matchGpu(n); return m ? m.score : null; }).filter(function (x) { return x; });
  return sc.length ? Math.min.apply(null, sc) : null;
}
function cpuOfList(list) {
  var c = (list || []).map(matchCpu).filter(Boolean);
  if (!c.length) return null;
  return { multi: Math.min.apply(null, c.map(function (x) { return x.multi; })), single: Math.min.apply(null, c.map(function (x) { return x.single; })) };
}
// 게임용 CPU 지수: 단일 코어 60% + 전체 40% (게임은 단일 코어 영향이 큼)
function cpuIndex(c) { return c ? 0.6 * (c.single / 2500) + 0.4 * (c.multi / 10000) : null; }
// 게임 fps용: 게임은 8코어(16스레드) 넘게 거의 못 씀 → 멀티 점수를 8코어 수준(32000)에서 자름. 기준 CPU(i5-12400, 19500)는 영향 없음
/* ---------------- 자동 감지 ---------------- */
async function detect() {
  var d = { at: Date.now() };
  try {
    var cv = document.createElement('canvas');
    var gl = cv.getContext('webgl2', { powerPreference: 'high-performance' }) || cv.getContext('webgl', { powerPreference: 'high-performance' });
    if (gl) {
      var ext = /firefox/i.test(navigator.userAgent) ? null : gl.getExtension('WEBGL_debug_renderer_info');
      d.renderer = ext ? gl.getParameter(ext.UNMASKED_RENDERER_WEBGL) : gl.getParameter(gl.RENDERER);
      d.vendor = ext ? gl.getParameter(ext.UNMASKED_VENDOR_WEBGL) : gl.getParameter(gl.VENDOR);
      d.webgl = (typeof WebGL2RenderingContext !== 'undefined' && gl instanceof WebGL2RenderingContext) ? 2 : 1;
      var lose = gl.getExtension('WEBGL_lose_context'); if (lose) lose.loseContext();
    } else d.webgl = 0;
  } catch (e) { d.webgl = 0; }
  try {
    if (navigator.gpu) {
      var ad = await Promise.race([navigator.gpu.requestAdapter({ powerPreference: 'high-performance' }), sleep(1500).then(function () { return null; })]);
      if (ad) { var info = ad.info || (ad.requestAdapterInfo ? await ad.requestAdapterInfo() : null); if (info) d.webgpu = [info.vendor, info.architecture, info.description].filter(Boolean).join(' / ') || '지원'; else d.webgpu = '지원'; }
    }
  } catch (e) {}
  d.threads = navigator.hardwareConcurrency || null;
  d.memGB = navigator.deviceMemory || null;
  d.screen = { w: screen.width, h: screen.height, dpr: window.devicePixelRatio || 1 };
  d.ua = navigator.userAgent;
  d.os = /Windows/.test(navigator.userAgent) ? 'win' : /Mac OS X/.test(navigator.userAgent) ? 'mac' : /Android/.test(navigator.userAgent) ? 'android' : /Linux/.test(navigator.userAgent) ? 'linux' : 'other';
  d.osName = { win: 'Windows', mac: 'macOS', android: 'Android', linux: 'Linux', other: '알 수 없음' }[d.os];
  try {
    if (navigator.userAgentData && navigator.userAgentData.getHighEntropyValues) {
      var hv = await navigator.userAgentData.getHighEntropyValues(['platformVersion', 'architecture', 'bitness']);
      d.bitness = hv.bitness; d.arch = hv.architecture;
      if (navigator.userAgentData.platform === 'Windows') {
        // UA-CH platformVersion: 13 이상 = Win11, 1~12 = Win10(1903 이후), '0.0.0' = Win10 1809 이하, 0.1~0.3 = Win7/8/8.1
        var pv = String(hv.platformVersion || ''), parts = pv.split('.'), major = parseInt(parts[0], 10), minor = parseInt(parts[1] || '0', 10);
        if (!pv || isNaN(major)) d.win = null;
        else d.win = major >= 13 ? 'win11' : major > 0 ? 'win10' : (minor >= 1 ? 'win7' : 'win10');
        d.winOld = d.win === 'win10' && major === 0; // 1809 이하 → 롤·발로란트(빌드 19041 필요) 불가
        if (d.win) d.osName = d.win === 'win11' ? 'Windows 11' : d.win === 'win10' ? (major === 0 ? 'Windows 10 (1809 이하)' : 'Windows 10') : 'Windows 7/8.1';
      }
    } else if (d.os === 'win') d.osName = 'Windows 10 또는 11';
  } catch (e) {}
  if (/WOW64|Win64|x64/.test(navigator.userAgent) || d.bitness === '64') d.is64 = true;
  S.det = d; save();
  return d;
}
function softwareRenderer(r) { return /swiftshader|llvmpipe|basic render|microsoft basic|softpipe|software/i.test(r || ''); }

/* ---------------- 최종 사양 ---------------- */
function spec(st) {
  st = st || S;
  var o = { src: {} };
  var nat = st.native || {};
  o.nat = nat;
  // 우선순위: 점검 프로그램(윈도우가 읽은 실제 부품) > 직접 입력(브라우저가 못 읽는 부품 보충용) > 자동 감지
  // 점검 프로그램 값이 있어 직접 입력을 안 쓰면 manualIgnored 에 남겨 화면에 알림
  o.manualIgnored = [];
  var gm = null;
  if (nat.gpus && nat.gpus.length) {
    // 윈도우는 RTX 3060 8GB/12GB 를 같은 이름으로 보여 주므로 VRAM 을 붙여 변형을 고름(그런 변형이 표에 있을 때만 바뀜)
    var cands = nat.gpus.map(function (g) { var m = matchGpu(g.name + (g.vram >= 1 ? ' ' + Math.round(g.vram) + 'GB' : '')) || matchGpu(g.name); if (m && g.vram) m.vramReal = g.vram; return m; }).filter(Boolean).sort(function (a, b) { return b.score - a.score; });
    if (cands.length) { gm = cands[0]; o.src.gpu = '점검 프로그램'; }
  }
  if (gm && st.manual.gpu) { var mg = matchGpu(st.manual.gpu); if (!mg || mg.name !== gm.name) o.manualIgnored.push('그래픽 ' + (mg ? mg.name : st.manual.gpu)); }
  if (!gm && st.manual.gpu) { gm = matchGpu(st.manual.gpu); if (gm) o.src.gpu = '직접 입력'; }
  if (!gm && st.det.renderer) { gm = matchGpu(st.det.renderer); if (gm) o.src.gpu = '자동 감지'; }
  // 'AMD Radeon(TM) Graphics'처럼 이름 없는 AMD 내장 그래픽은 CPU 모델로 추정
  if (!gm) {
    var rawG = (nat.gpus || []).map(function (x) { return x.name; }).join(' ') || st.manual.gpu || st.det.renderer || '';
    var cpuN = nat.cpu || st.manual.cpu || '';
    if ((/radeon(\(tm\))? graphics|radeon\(tm\) graphics/i.test(rawG) || /intel(\(r\))? (uhd )?graphics\s*$/i.test(rawG)) && cpuN) { gm = igpuFromCpu(cpuN); if (gm) o.src.gpu = 'CPU 내장 그래픽 추정'; }
  }
  o.gpu = gm;
  o.gpuRaw = (nat.gpus && nat.gpus[0] && nat.gpus[0].name) || st.manual.gpu || st.det.renderer || '';
  // 내장 그래픽은 시스템 메모리를 나눠 쓰므로 보고된 전용 메모리(0.1~0.5GB)로 VRAM 판정을 하지 않음
  o.igpu = !!gm && isIgpu(gm.name);
  o.vram = o.igpu ? null : (gm && (gm.vramReal || gm.vram) || null);
  // CPU
  var cm = null;
  if (nat.cpu) { cm = matchCpu(nat.cpu); if (cm) o.src.cpu = '점검 프로그램'; }
  if (cm && st.manual.cpu) { var mc = matchCpu(st.manual.cpu); if (!mc || mc.name !== cm.name) o.manualIgnored.push('CPU ' + (mc ? mc.name : st.manual.cpu)); }
  if (!cm && st.manual.cpu) { cm = matchCpu(st.manual.cpu); if (cm) o.src.cpu = '직접 입력'; }
  if (!cm && st.bench.cpuSingle) { // 브라우저 측정값으로 대략 추정
    cm = { name: '측정 기반 추정', single: Math.round(st.bench.cpuSingle * BENCH_TO_ST), multi: Math.round((st.bench.cpuMulti || st.bench.cpuSingle) * BENCH_TO_ST * 0.75), estimated: true };
    o.src.cpu = '벤치마크 추정';
  }
  o.cpu = cm;
  o.cpuRaw = nat.cpu || st.manual.cpu || '';
  // RAM
  o.ram = nat.ramGB ? Math.round(nat.ramGB) : st.manual.ram ? +st.manual.ram : null;
  o.src.ram = nat.ramGB ? '점검 프로그램' : st.manual.ram ? '직접 입력' : null;
  if (nat.ramGB && st.manual.ram && +st.manual.ram !== Math.round(nat.ramGB)) o.manualIgnored.push('RAM ' + st.manual.ram + 'GB');
  if (!o.ram && st.det.memGB) { o.ramAtLeast = st.det.memGB; }
  // OS
  o.os = st.manual.os || nat.os || st.det.win || null;
  o.winOld = !nat.osBuild && !st.manual.os && !!st.det.winOld;
  o.threads = (nat.threads) || st.det.threads || (cm && cm.threads) || null;
  // 주사율: 점검 프로그램 값과 브라우저 측정값 중 더 최근 것(설정을 고친 뒤 다시 잰 값이 이기도록)
  var natAt = Date.parse(String(nat.time || '').replace(' ', 'T')) || 0, devAt = st.dev.hzInfo && st.dev.hzInfo.at || 0;
  o.hz = (nat.hz && st.dev.hz ? (devAt > natAt ? st.dev.hz : nat.hz) : (nat.hz || st.dev.hz)) || null;
  return o;
}
// 브라우저 CPU 점수 → PassMark 단일 코어 근사 환산 계수 (요구 사양 비교용 CPU 추정에만 씀)
var BENCH_TO_ST = 1.0;

/* ---------------- 게임 판정 ---------------- */
function judge(game, sp, opt) {
  var r = { comps: [], issues: [], level: 'ok' };
  var minG = gpuScoreOfList(game.min.gpu), recG = gpuScoreOfList(game.rec.gpu);
  var minC = cpuOfList(game.min.cpu), recC = cpuOfList(game.rec.cpu);
  function lvl(v, mn, rc) { if (v == null || mn == null) return 'unk'; if (v >= (rc || mn)) return 'rec'; if (v >= mn * 0.95) return 'min'; return 'fail'; }
  // GPU
  var gL = sp.gpu ? lvl(sp.gpu.score, minG, recG) : 'unk';
  r.comps.push({ k: '그래픽', v: sp.gpu ? sp.gpu.score : null, mn: minG, rc: recG, l: gL });
  // CPU
  var ci = cpuIndex(sp.cpu), cmi = cpuIndex(minC), cri = cpuIndex(recC);
  var cL = sp.cpu ? lvl(ci, cmi, cri) : 'unk';
  r.comps.push({ k: 'CPU', v: ci, mn: cmi, rc: cri, l: cL, est: sp.cpu && sp.cpu.estimated });
  // RAM
  var ram = sp.ram || null;
  var rL = 'unk';
  if (ram) rL = lvl(ram, game.min.ram, game.rec.ram);
  else if (sp.ramAtLeast) { // 브라우저 값은 2의 거듭제곱 근사값(반올림 방식은 브라우저마다 다름, 크롬은 8GB 근처에서 멈춤). 대략 al 근처~al*2 미만으로 보고, 8 이상이면 상한 모름
    var al = sp.ramAtLeast, hi = al >= 8 ? Infinity : al * 2;
    rL = al >= game.rec.ram ? 'rec' : al >= game.min.ram ? (hi > game.rec.ram ? 'unk' : 'min') : (hi <= game.min.ram ? 'fail' : 'unk');
  }
  r.comps.push({ k: 'RAM', v: ram || sp.ramAtLeast, mn: game.min.ram, rc: game.rec.ram, l: rL, atLeast: !ram && sp.ramAtLeast });
  // VRAM
  if (game.rec.vram && sp.vram) {
    var vL = lvl(sp.vram, game.min.vram || 1, game.rec.vram);
    r.comps.push({ k: 'VRAM', v: sp.vram, mn: game.min.vram || 1, rc: game.rec.vram, l: vL });
  }
  // OS
  if (sp.os) {
    var need = game.min.os || 'win10';
    var osOk = sp.os === 'win11' || (sp.os === 'win10' && need !== 'win11') || (sp.os === 'win7' && need === 'win7');
    if (sp.os === 'win10-32') osOk = false;
    if (!osOk) r.issues.push({ l: 'fail', spec: true, t: '운영체제: ' + (need === 'win11' ? 'Windows 11' : 'Windows 10 64비트 이상') + ' 필요' });
  }
  // 발로란트: Windows 11에서는 TPM 2.0 + 보안 부팅이 꺼져 있으면 실행 안 됨
  var nat = sp.nat || {};
  // 롤·발로란트(라이엇 뱅가드): Windows 11 에서는 TPM 2.0 + 보안 부팅이 켜져 있어야 실행됨
  if ((game.id === 'val' || game.id === 'lol') && sp.os === 'win11') {
    if (/꺼짐/.test(nat.secureBoot || '')) r.issues.push({ l: 'fail', t: '보안 부팅(Secure Boot)이 꺼져 있어 실행 안 됨(VAN9003) — BIOS에서 켜야 함' });
    if (/없음|\b1\.2\b/.test(nat.tpm || '')) r.issues.push({ l: 'fail', t: (/1\.2/.test(nat.tpm) ? 'TPM 1.2라' : 'TPM 2.0이 없거나 꺼져 있어') + ' 실행 안 됨(VAN9001) — ' + (/1\.2/.test(nat.tpm) ? 'TPM 2.0 필요(BIOS의 fTPM/PTT 또는 TPM 2.0 모듈)' : 'BIOS에서 fTPM/PTT 켜기') });
  }
  if ((game.id === 'lol' || game.id === 'val') && sp.winOld) r.issues.push({ l: 'fail', spec: true, t: 'Windows 10 1809 이하로 보여요 — 빌드 19041 이상으로 업데이트 필요(VAN 9004). 정확한 빌드는 점검 프로그램으로 확인' });
  if ((game.id === 'lol' || game.id === 'val') && nat.osBuild && nat.osBuild < 19041) r.issues.push({ l: 'fail', t: 'Windows 10 빌드 ' + nat.osBuild + ' — 19041 이상으로 업데이트 필요(VAN 9004)' });
  (game.checks || []).forEach(function (c) { r.issues.push({ l: 'info', t: c }); });
  var ls = r.comps.map(function (c) { return c.l; });
  if (ls.indexOf('fail') >= 0 || r.issues.some(function (i) { return i.l === 'fail' && i.spec; })) r.level = 'fail';
  else if (r.issues.some(function (i) { return i.l === 'fail'; })) r.level = 'block';
  else if (ls.indexOf('unk') >= 0 && !(sp.gpu)) r.level = 'unk';
  else if (ls.indexOf('min') >= 0) r.level = 'min';
  else if (ls.indexOf('unk') >= 0) r.level = 'partial';
  else r.level = 'rec';
  return r;
}
var LV = { rec: ['ok', '권장 사양 충족'], min: ['warn', '최소 사양만 충족'], fail: ['bad', '사양 부족'], block: ['bad', '설정 때문에 실행 불가'], unk: ['', '정보 부족'], partial: ['info', '일부 확인 필요'] };
// 판정 문구·fps 표기를 카드·홈 요약·좌석 보고서·글 복사에서 똑같이 (발로란트 '고사양(144fps) 충족', 서든 '200+')
function levelOf(g, j) { return j.level === 'rec' && g.recLabel ? ['ok', g.recLabel + ' 충족'] : LV[j.level]; }
function targetFps(opt) { if (opt.target !== 'auto') return +opt.target; var hz = spec().hz; return hz ? Math.min(hz, 240) : 60; }
// 실측 fps 를 목표 프레임(모니터 주사율 등)과 비교한 표시
function fpsLabel(fps, tgt) {
  if (fps >= tgt) return ['ok', tgt + 'fps 이상'];
  if (fps >= 60) return ['warn', '60fps 이상 · ' + tgt + 'fps 미만'];
  if (fps >= 30) return ['warn', '30~60fps'];
  return ['bad', '30fps 미만'];
}
function renderGames() {
  var sp = spec(), opt = S.opt;
  $('#optRes').value = opt.res; $('#optTarget').value = opt.target;
  $('#rankSrc').textContent = window.RANK_SOURCE || '';
  var w = [];
  if (!sp.gpu) w.push('<div class="warnbox">그래픽카드를 알아내지 못했어요. <a href="#spec" data-goto="spec">내 사양</a>에서 직접 고르세요.</div>');
  if (!sp.cpu) w.push('<div class="warnbox">CPU를 모르면 그래픽 기준으로만 계산해요. <a href="#spec" data-goto="spec">내 사양</a>에서 CPU를 고르거나 <a href="#bench" data-goto="bench">CPU 측정</a>을 하세요.</div>');
  else if (sp.cpu.estimated) w.push('<div class="note">CPU는 브라우저 측정값으로 대략 추정했어요. 정확히 하려면 <a href="#spec" data-goto="spec">내 사양</a>에서 CPU 모델을 고르세요.</div>');
  if (S.det.renderer && softwareRenderer(S.det.renderer)) {
    if (sp.gpu && sp.src.gpu !== '자동 감지') w.push('<div class="note">브라우저가 그래픽카드를 쓰지 않고 있어요(하드웨어 가속 꺼짐). 판정은 ' + esc(sp.src.gpu) + ' 값(' + esc(sp.gpu.name) + ')으로 했지만, 그래픽 드라이버가 제대로 설치됐는지 확인하세요.</div>');
    else w.push('<div class="badbox">그래픽 가속이 꺼져 있거나 그래픽 드라이버가 없어요(' + esc(S.det.renderer) + '). 실제 게임도 매우 느릴 수 있어요. 드라이버 설치와 브라우저의 하드웨어 가속 설정을 확인하세요.</div>');
  }
  $('#gameWarn').innerHTML = w.join('');
  var tgt = targetFps(opt);
  $('#gameGrid').innerHTML = GAMES.map(function (g) {
    var j = judge(g, sp, opt), lv = levelOf(g, j);
    var fpsHtml = fpsCardHtml(g.id, sp, tgt);
    var comps = j.comps.map(function (c) {
      var col = c.l === 'rec' ? 'var(--ok)' : c.l === 'min' ? 'var(--warn)' : c.l === 'fail' ? 'var(--bad)' : 'var(--line)';
      var pct = c.v != null && c.rc ? Math.min(100, Math.round(c.v / c.rc * 100)) : 0;
      var txt = c.l === 'unk' ? '모름' : c.l === 'rec' ? (g.recLabel ? '고사양 ✓' : '권장 ✓') : c.l === 'min' ? '최소 ✓' : '부족 ✗';
      if (c.atLeast && c.l !== 'unk') txt = c.atLeast + 'GB 이상 · ' + txt;
      return '<span>' + c.k + '</span><span class="meter" title="권장 대비 ' + pct + '%"><i style="width:' + pct + '%;background:' + col + '"></i></span><span>' + txt + '</span>';
    }).join('');
    var issues = j.issues.map(function (i) { return '<div class="xs ' + (i.l === 'fail' ? 'badbox' : 'muted') + '">' + (i.l === 'fail' ? '' : '· ') + esc(i.t) + '</div>'; }).join('');
    return '<article class="card game"><div class="gh"><span class="rank">' + g.rank + '</span><span class="gn">' + esc(g.name) + (g.share ? ' <span class="xs muted">' + esc(g.share) + '</span>' : '') + '</span><span class="pill ' + lv[0] + '">' + lv[1] + '</span></div>' +
      fpsHtml + '<div class="comp">' + comps + '</div>' + issues +
      '<details><summary>공식 요구 사양 보기</summary>' + reqTable(g) + '</details></article>';
  }).join('');
}
function reqTable(g) {
  function row(k, a, b) { return '<tr><th>' + k + '</th><td>' + esc(a || '-') + '</td><td>' + esc(b || '-') + '</td></tr>'; }
  var m = g.min, r = g.rec;
  var osN = function (o) { return o === 'win11' ? 'Windows 11' : o === 'win7' ? 'Windows 7 64비트 이상' : 'Windows 10 64비트'; };
  return '<div class="tblwrap"><table><thead><tr><th></th><th>최소</th><th>' + esc(g.recLabel || '권장') + '</th></tr></thead><tbody>' +
    row('CPU', (m.cpu || []).join(' / '), (r.cpu || []).join(' / ')) +
    row('그래픽', (m.gpu || []).join(' / '), (r.gpu || []).join(' / ')) +
    row('RAM', m.ram + 'GB', r.ram + 'GB') +
    (m.vram || r.vram ? row('VRAM', m.vram ? m.vram + 'GB' : '', r.vram ? r.vram + 'GB' : '') : '') +
    row('운영체제', osN(m.os), osN(r.os || m.os)) +
    (m.storage ? row('저장 공간', m.storage, r.storage || m.storage) : '') +
    '</tbody></table></div>' + (g.tiers ? '<div class="xs">' + esc(g.tiers) + '</div>' : '') + (g.src ? '<div class="xs muted">출처: ' + esc(g.src) + '</div>' : '');
}
['#optRes', '#optTarget'].forEach(function (id) {
  $(id).addEventListener('change', function () { S.opt = { res: $('#optRes').value, preset: 'mid', target: $('#optTarget').value }; save(); renderGames(); });
});

/* ---------------- 내 사양 탭 ---------------- */
function fillLists() {
  $('#cpuList').innerHTML = CPUS.map(function (c) { return '<option value="' + esc(c.name) + '">'; }).join('');
  $('#gpuList').innerHTML = GPUS.map(function (g) { return '<option value="' + esc(g.name) + '">'; }).join('');
}
function renderSpec() {
  var d = S.det, sp = spec(), nat = S.native;
  var rows = [];
  function kv(k, v) { rows.push('<dt>' + k + '</dt><dd>' + v + '</dd>'); }
  kv('그래픽(브라우저)', d.renderer ? esc(d.renderer) + (sp.gpu && sp.src.gpu === '자동 감지' ? ' <span class="pill ok">' + esc(sp.gpu.name) + ' · 점수 ' + fmt(sp.gpu.score) + '</span>' : (matchGpu(d.renderer) ? '' : ' <span class="pill warn">표에 없음</span>')) : '<span class="muted">못 읽음</span>');
  if (d.webgpu) kv('WebGPU', esc(d.webgpu));
  kv('CPU 스레드', d.threads ? d.threads + '개 (논리 코어)' : '-');
  kv('메모리(브라우저)', d.memGB ? '약 ' + d.memGB + 'GB (브라우저는 2의 거듭제곱으로 맞춘 근사값만 알려 주고 크롬은 8GB 근처에서 멈춰요. 예: 16GB·32GB → 8GB. 정확한 용량은 윈도우 점검 프로그램으로)' : '<span class="muted">못 읽음 (크롬·엣지만 지원)</span>');
  kv('운영체제', esc(d.osName || '-') + (d.is64 ? ' · 64비트' : ''));
  kv('화면', d.screen ? d.screen.w + '×' + d.screen.h + ' (배율 ' + d.screen.dpr + ') → 실제 ' + Math.round(d.screen.w * d.screen.dpr) + '×' + Math.round(d.screen.h * d.screen.dpr) : '-');
  kv('모니터 주사율', S.dev.hz ? S.dev.hz + 'Hz' : '<a href="#dev" data-goto="dev">측정하기</a>');
  if (nat) {
    kv('점검 프로그램', '<span class="pill ok">적용됨 ' + esc(nat.time || '') + '</span>');
    kv('· CPU', esc(nat.cpu || '-') + (nat.cores ? ' (' + nat.cores + '코어' + (nat.threads ? ' ' + nat.threads + '스레드' : '') + ')' : ''));
    kv('· 그래픽', (nat.gpus || []).map(function (g) { return esc(g.name) + (g.vram ? ' ' + g.vram + 'GB' : '') + (g.driver ? ' · 드라이버 ' + esc(drvText(g)) : ''); }).join('<br>') || '-');
    kv('· RAM', nat.ramGB ? nat.ramGB + 'GB' + (nat.ramSpeed ? ' · ' + nat.ramSpeed + 'MHz' : '') + (nat.ramSticks ? ' · ' + nat.ramSticks + '개' : '') : '-');
    kv('· 운영체제', esc(nat.osName || '-'));
    if (nat.power) kv('· 전원 관리', esc(nat.power));
    if (nat.secureBoot || nat.tpm) kv('· 보안 부팅 / TPM', esc(nat.secureBoot || '-') + ' / ' + esc(nat.tpm || '-'));
    devKv(nat, kv);
    if (nat.disks) kv('· 저장 장치', nat.disks.map(function (x) { return esc(x.name) + (x.free != null && x.size ? ' 남은 ' + x.free + '/' + x.size + 'GB' : x.free != null ? ' 남은 ' + x.free + 'GB' : ''); }).join('<br>'));
  }
  $('#detKv').innerHTML = rows.join('');
  var w = [];
  if (d.renderer && softwareRenderer(d.renderer)) w.push('<div class="badbox">소프트웨어 렌더링 중이에요. 그래픽 드라이버가 없거나 브라우저 하드웨어 가속이 꺼져 있어요.</div>');
  if (d.renderer && /intel|uhd|iris/i.test(d.renderer) && nat && nat.gpus && nat.gpus.length > 1) w.push('<div class="warnbox">브라우저가 내장 그래픽을 쓰고 있어요. 게임은 외장 그래픽으로 돌아가는지 그래픽 설정에서 확인하세요.</div>');
  if (/firefox/i.test(navigator.userAgent)) w.push('<div class="note">파이어폭스는 그래픽카드 이름을 비슷한 모델로 바꿔서 알려 줘요. 정확한 판정은 크롬이나 엣지에서 하세요.</div>');
  if (sp.hz && S.det.screen && sp.hz <= 61 && S.dev.hzMax && S.dev.hzMax > 61) w.push('');
  if (nat && nat.power && /절전|power saver|balanced|균형/i.test(nat.power)) w.push('<div class="warnbox">전원 관리 옵션이 \'' + esc(nat.power) + '\'예요. PC방은 \'고성능\'으로 두는 게 좋아요.</div>');
  if (sp.manualIgnored && sp.manualIgnored.length) w.push('<div class="note">직접 입력한 ' + esc(sp.manualIgnored.join(', ')) + '은(는) 판정에 쓰지 않아요. 윈도우 점검 프로그램이 읽은 실제 부품을 우선해요. 필요 없으면 아래 직접 입력 칸을 비우세요.</div>');
  $('#detWarn').innerHTML = w.join('');
  $('#cpuIn').value = S.manual.cpu || ''; $('#gpuIn').value = S.manual.gpu || ''; $('#ramIn').value = S.manual.ram || ''; $('#osIn').value = S.manual.os || '';
  showMatch();
}
// 점검 프로그램이 읽은 장치 정보 (내 사양 탭·좌석 보고서 공용)
function devKv(nat, kv) {
  if (nat.board) kv('· 메인보드', esc(nat.board));
  if (nat.computer || nat.seat) kv('· PC 이름', esc(nat.computer || '-') + (nat.seat ? ' (좌석 ' + esc(nat.seat) + ')' : ''));
  if (nat.displays && nat.displays.length) kv('· 모니터', nat.displays.map(function (d) { return esc(d.name || '모니터') + ' ' + esc(d.res) + ' ' + (d.hz || '-') + 'Hz' + (d.maxHz ? ' / 최대 ' + d.maxHz + 'Hz' : '') + (d.primary ? ' (주 모니터)' : '') + (d.adapter ? ' · ' + esc(d.adapter) : ''); }).join('<br>'));
  else if (nat.monitors && nat.monitors.length) kv('· 모니터', nat.monitors.map(esc).join(', ') + (nat.monitorMaxHz ? ' · 최대 ' + nat.monitorMaxHz + 'Hz' : ''));
  if (nat.gpuLive) { var g = nat.gpuLive; kv('· 그래픽 상태', (g.tempC != null ? g.tempC + '°C' : '') + (g.util != null ? ' · 사용률 ' + g.util + '%' : '') + (g.powerW != null ? ' · ' + fmt(g.powerW, 0) + '/' + fmt(g.powerLimitW, 0) + 'W' : '') + (g.pcieGen ? ' · PCIe ' + g.pcieGen + '.0' + (g.pcieWidth ? ' x' + g.pcieWidth : '') + (g.pcieWidthMax ? '(최대 x' + g.pcieWidthMax + ')' : '') : '') + (g.fanPct != null ? ' · 팬 ' + g.fanPct + '%' : '')); }
  if (nat.ramRated) kv('· 램 정격', nat.ramRated + 'MT/s' + (nat.ramRatedSrc === 'spd' ? ' <span class="xs muted">(램 기본 규격)</span>' : '') + (nat.ramXmpLocked || (nat.ramXmpOff && /\b(H310|B360|B365|H370|H410|B460|H470|H510|H610)M?\b/i.test(nat.board || '')) ? ' <span class="pill">보드가 XMP 미지원(정상)</span>' : nat.ramXmpOff ? ' <span class="pill warn">XMP 꺼짐 의심</span>' : nat.ramRatedSrc === 'spd' && nat.ramSpeed && nat.ramSpeed < nat.ramRated * 0.97 ? ' <span class="pill">XMP 없는 램 · CPU 규격 속도로 동작(정상)</span>' : ''));
  if (nat.memUsedPct != null) kv('· 메모리 사용', nat.memUsedPct + '%');
  if (nat.physDisks && nat.physDisks.length) kv('· 디스크', nat.physDisks.map(function (d) { return esc(d.name) + ' ' + esc(d.media) + '/' + esc(d.bus) + ' ' + (d.sizeGB || '') + 'GB · ' + esc(d.health || '-'); }).join('<br>') + (nat.diskless ? '<br><span class="pill info">노하드 환경</span>' : ''));
  if (nat.mice && nat.mice.length) kv('· 마우스', nat.mice.map(esc).join(', ') + (nat.mouseSens ? ' · 포인터 속도 ' + nat.mouseSens + '/20' : '') + (nat.mouseAccel ? ' · 가속 켜짐' : ''));
  if (nat.keyboards && nat.keyboards.length) kv('· 키보드', nat.keyboards.map(esc).join(', '));
  if (nat.audio && nat.audio.length) kv('· 오디오', nat.audio.map(esc).join(', '));
  if (nat.vgc || nat.hvci) kv('· 뱅가드 / 메모리 무결성', esc(nat.vgc || '-') + ' / ' + esc(nat.hvci || '-'));
  if (nat.gameMode || nat.hags) kv('· 게임 모드 / HAGS', esc(nat.gameMode || '-') + ' / ' + esc(nat.hags || '-'));
  if (nat.errs) kv('· 오류 기록', esc(errSummary(nat.errs)));
  if (nat.topProcs && nat.topProcs.length) kv('· CPU 많이 쓰는 프로그램', nat.topProcs.slice(0, 5).map(function (t) { return esc(t.name) + ' ' + fmt(t.pct, 0) + '%'; }).join(', '));
}
function showMatch() {
  var c = $('#cpuIn').value.trim(), g = $('#gpuIn').value.trim(), out = [];
  if (c) { var cm = matchCpu(c); out.push(cm ? '<span class="pill ok">CPU: ' + esc(cm.name) + ' · 단일 ' + fmt(cm.single) + ' / 전체 ' + fmt(cm.multi) + '</span>' : '<span class="pill warn">CPU "' + esc(c) + '"를 표에서 못 찾았어요. 목록에서 가까운 것을 고르세요.</span>'); }
  if (g) { var gm = matchGpu(g); if (!gm && (/radeon(\(tm\))? graphics/i.test(g) || /intel(\(r\))? (uhd )?graphics\s*$/i.test(g)) && c) { gm = igpuFromCpu(c); if (gm) gm = { name: gm.name + ' (CPU로 추정)', score: gm.score }; } out.push(gm ? '<span class="pill ok">그래픽: ' + esc(gm.name) + ' · 점수 ' + fmt(gm.score) + '</span>' : '<span class="pill warn">그래픽 "' + esc(g) + '"를 표에서 못 찾았어요.</span>'); }
  $('#matchInfo').innerHTML = out.join(' ');
}
$('#cpuIn').addEventListener('input', showMatch);
$('#gpuIn').addEventListener('input', showMatch);
$('#saveSpec').addEventListener('click', function () {
  S.manual = { cpu: $('#cpuIn').value.trim(), gpu: $('#gpuIn').value.trim(), ram: $('#ramIn').value, os: $('#osIn').value };
  save(); toast('저장했어요'); showTab('games');
});
$('#clearSpec').addEventListener('click', function () { S.manual = {}; save(); renderSpec(); toast('직접 고른 값을 지웠어요'); });
$('#redetect').addEventListener('click', async function () { await detect(); renderSpec(); toast('다시 감지했어요'); });

/* 윈도우 점검 프로그램 결과: "PCBANG1:" + base64(UTF-8 JSON) */
function decodeNative(txt) {
  var m = String(txt).match(/PCBANG1:([A-Za-z0-9+/=\s]+)/);
  if (!m) throw new Error('PCBANG1: 로 시작하는 코드가 없어요');
  var o = decodeLoose(m[1]);
  if (!o || typeof o !== 'object') throw new Error('형식이 달라요');
  // 형 정리 (PowerShell 결과는 단일 항목이면 배열이 아닐 수 있음)
  ['gpus', 'pings', 'tcp', 'disks'].forEach(function (k) { if (o[k] && !Array.isArray(o[k])) o[k] = [o[k]]; });
  return sanitizeNative(o);
}
// 오류 기록·게임 로그(점검 프로그램 10단계): 숫자·코드·종류만 남김(로그 글·사용자 이름은 원래 안 옴)
var ERR_KINDS = ['gpu', 'hw', 'mem', 'drv', 'disk'], CRASH_KINDS = ['gpu', 'dx', 'ovl', 'rt', 'ac', 'io', 'hw', 'ff', 'mem'], ERR_GAME_IDS = ['lol', 'val', 'pubg', 'ow', 'rbx'], LOGK = ['gpu', 'vram', 'oom', 'crash', 'hang', 'net'];
function sanitizeErrs(e) {
  if (!e || typeof e !== 'object' || Array.isArray(e)) return undefined;
  var num = function (v) { var n = +v; return v == null || v === '' || !isFinite(n) ? 0 : Math.max(0, Math.min(1e6, Math.round(n))); };
  var str = function (v, n) { return v == null || v === '' ? null : String(v).slice(0, n || 60); };
  var tm = function (v) { return /^\d{2}-\d{2} \d{2}:\d{2}$/.test(v || '') ? v : null; };
  var A = function (a, n) { return (Array.isArray(a) ? a : a == null ? [] : [a]).filter(function (x) { return x && typeof x === 'object'; }).slice(0, n); };
  var S2 = function (a, n, rx) { return (Array.isArray(a) ? a : a == null ? [] : [a]).map(function (x) { return x == null ? '' : String(x); }).filter(function (x) { return rx.test(x); }).slice(0, n); };
  var o = { days: num(e.days) || 14, sysOk: e.sysOk === true, appOk: e.appOk === true, from: /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$/.test(e.from || '') ? e.from : null };
  ['off', 'unexp', 'tdr', 'nv', 'amd', 'disk', 'ntfs', 'iscsi', 'oom', 'noDump', 'wer'].forEach(function (k) { o[k] = num(e[k]); });
  var w = e.whea && typeof e.whea === 'object' ? e.whea : {}; o.whea = { fatal: num(w.fatal), cpu: num(w.cpu), pcie: num(w.pcie), mem: num(w.mem) };
  o.memDiag = e.memDiag === 'fail' || e.memDiag === 'pass' ? e.memDiag : null;
  ['werOff', 'dumpOff', 'noPf', 'testSign', 'ngsLeft', 'vgkBoot', 'err', 'gerr'].forEach(function (k) { o[k] = e[k] === true; });
  o.bsod = A(e.bsod, 6).map(function (b) { return { c: /^0x[0-9a-f]{1,8}$/i.test(b.c || '') ? '0x' + String(b.c).slice(2).toUpperCase() : null, n: num(b.n), k: ERR_KINDS.indexOf(b.k) >= 0 ? b.k : '', nm: /^[A-Z0-9_]{1,40}$/.test(b.nm || '') ? b.nm : null }; }).filter(function (b) { return b.c && b.n; });
  o.crash = A(e.crash, 8).map(function (c) { return { exe: str(c.exe), mod: str(c.mod), code: /^[0-9a-f]{1,8}$/i.test(c.code || '') ? String(c.code).toLowerCase() : null, k: CRASH_KINDS.indexOf(c.k) >= 0 ? c.k : '', n: num(c.n), last: tm(c.last), nx: str(c.nx, 20) }; }).filter(function (c) { return c.exe && c.n; });
  o.hang = A(e.hang, 5).map(function (h) { return { exe: str(h.exe), n: num(h.n) }; }).filter(function (h) { return h.exe && h.n; });
  o.lke = A(e.lke, 5).map(function (l) { return { c: /^[0-9a-f]{1,4}$/i.test(l.c || '') ? String(l.c).toLowerCase() : null, n: num(l.n) }; }).filter(function (l) { return l.c && l.n; });
  o.acSvc = S2(e.acSvc, 6, /^[\w .-]{1,40}$/); o.van = S2(e.van, 6, /^VAN -?\d{1,5}$/);
  if (e.dmp === 'admin') o.dmp = 'admin'; else if (e.dmp && typeof e.dmp === 'object') o.dmp = { n: num(e.dmp.n), last: tm(e.dmp.last), codes: S2(e.dmp.codes, 5, /^0x[0-9A-F]{1,8}$/i) };
  o.games = A(e.games, 8).filter(function (g) { return ERR_GAME_IDS.indexOf(g.id) >= 0; }).map(function (g) { var k = {}, gk = g.k && typeof g.k === 'object' ? g.k : {}; LOGK.forEach(function (x) { if (num(gk[x])) k[x] = num(gk[x]); }); return { id: g.id, logs: num(g.logs), crash: num(g.crash), last: tm(g.last), k: k, codes: S2(g.codes, 8, /^[A-Za-z0-9]{1,20}$/) }; });
  return o;
}
var ERR_GAME_NM = { lol: '롤·롤토체스', val: '발로란트', pubg: '배그', ow: '오버워치', rbx: '로블록스' };
var ERR_LOGK_NM = { gpu: '그래픽 장치 제거·응답 없음', vram: '그래픽 메모리 부족', oom: '메모리 부족', crash: '치명적 오류', hang: '멈춤', net: '서버 연결 끊김' };
var ERR_ADV = {
  gpu: '그래픽 드라이버를 DDU로 지우고 다시 설치(모든 좌석 같은 버전)하고, 그래픽카드 오버클럭을 끄고, 온도·보조 전원 케이블·파워를 확인하세요.',
  hw: 'BIOS 기본값(XMP·오버클럭 끄기)·BIOS 업데이트(인텔 13·14세대는 마이크로코드 업데이트), CPU 온도·쿨러·파워를 확인하세요.',
  mem: 'XMP를 끄고 메모리 검사(윈도우 메모리 진단·MemTest86)를 하세요. 램을 하나씩 꽂아 보면 불량 램을 찾을 수 있어요.',
  drv: '칩셋·랜·저장 장치 드라이버를 업데이트하고, 최근 설치한 관리·보안 프로그램을 확인하세요.',
  disk: '저장 장치 상태(CrystalDiskInfo)와 케이블을 확인하세요. 노하드면 스위치·랜선·서버 디스크를 확인하세요.'
};
var CRASH_ADV = {
  gpu: '그래픽 드라이버 모듈에서 꺼졌어요. ' + ERR_ADV.gpu, dx: 'DirectX 모듈에서 꺼졌어요. 같은 때 그래픽 드라이버 응답 중지가 있으면 그래픽 문제예요. ' + ERR_ADV.gpu,
  ovl: '화면 위에 뜨는 프로그램(스팀·디스코드 오버레이, RTSS, 녹화 프로그램) 모듈에서 꺼졌어요. 그 오버레이를 끄고 다시 해 보세요.', rt: 'VC++ 재배포 패키지(x64·x86)를 다시 설치하세요.',
  ac: '안티치트 모듈에서 꺼졌어요. 게임 파일 검사를 하고, 보안·관리 프로그램에 게임 폴더를 예외로 넣으세요(안티치트는 지우지 마세요).', io: '게임 파일을 못 읽어서 꺼졌어요. 노하드면 서버·스위치·랜선, 아니면 게임 디스크를 확인하세요.',
  hw: 'CPU·램이 불안정할 때 나는 오류예요. XMP·오버클럭을 끄고 메모리 검사를 하세요.', mem: '메모리가 망가져 꺼졌어요. 오버레이를 끄고, 한 좌석만 그러면 메모리 검사를 하세요.', ff: '게임·안티치트가 스스로 끝냈어요. 게임 파일 검사를 하고 게임 로그를 확인하세요.'
};
var VAN_NM = { '9001': 'TPM 2.0 꺼짐', '9002': '익스플로잇 보호(CFG) 꺼짐', '9003': '보안 부팅 꺼짐', '9005': 'VBS 필요', '152': '하드웨어 정지 — 라이엇 고객 지원', '138': '가상 머신', '-81': '연결', '68': '연결', '84': '연결', '185': '연결', '6': '연결', '57': '재부팅·다시 설치', '0': '재부팅·다시 설치', '128': '재부팅·다시 설치', '-1': '재부팅·다시 설치', '9007': '재부팅·다시 설치', '1067': 'TPM 2.0·연결' };
var ERR_GAME_EXE = /^(league of legends|leagueclient\w*|valorant(-win64-shipping)?|tslgame\w*|execpubg|overwatch|robloxplayerbeta|maplestory|fcz\w*|suddenattack\w*|lineage\w*|riotclient\w*|battle\.net|blackcipher\w*)\.(exe|aes)$/i;
function crashGameName(exe) { var id = gameIdOf(exe); if (id === 'lol') return '롤·롤토체스'; var g = id && GAMES.filter(function (x) { return x.id === id; })[0]; return g ? g.short || g.name : null; }
function errLkeGpu(er) { return (er.lke || []).reduce(function (s, l) { return s + (/^(141|117|1a1|1b8|193)$/.test(l.c) ? l.n : 0); }, 0); }
// 오류 기록 → 손볼 곳(점검 프로그램 콘솔 요약과 같은 기준)
function errProblems(er, add) {
  if (!er) return;
  var d = er.days || 14, from = er.from ? ' (기록은 ' + er.from + '부터)' : '';
  var bsN = (er.bsod || []).reduce(function (s, b) { return s + b.n; }, 0);
  if (bsN) { var top = er.bsod[0]; add('ebsod', 'bad', '블루스크린 ' + bsN + '번 (최근 ' + d + '일' + ': ' + er.bsod.slice(0, 3).map(function (b) { return b.c + (b.nm ? ' ' + b.nm : '') + ' ' + b.n + '번'; }).join(', ') + ')', ERR_ADV[top.k] || '정지 코드로 원인을 찾아보세요. 같은 코드가 여러 좌석에서 나오면 드라이버·이미지 문제, 한 좌석만이면 부품 문제예요.', '블루스크린 ' + bsN + '번'); }
  else if (er.dmp && er.dmp.n) add('edmp', 'warn', '블루스크린 기록(덤프) ' + er.dmp.n + '개' + (er.dmp.codes.length ? ' (' + er.dmp.codes.join(', ') + ')' : ''), '정지 코드로 원인을 찾아보세요.', '블루스크린 덤프');
  if (er.off) add('eoff', er.off >= 2 ? 'bad' : 'warn', '갑자기 꺼짐 ' + er.off + '번 (블루스크린 기록 없이)', '전원 버튼을 길게 눌러 끈 때도 여기에 잡혀요. 게임 중 꺼졌다면 파워(용량·노후)·멀티탭·과열, 오버클럭·XMP를 확인하세요.', '갑자기 꺼짐');
  var tdr = er.tdr + errLkeGpu(er);
  if (tdr) add('etdr', tdr >= 3 ? 'bad' : 'warn', '그래픽 드라이버 응답 중지 ' + tdr + '번 (화면 멈춤·게임 꺼짐)', ERR_ADV.gpu, '그래픽 드라이버 멈춤 ' + tdr + '번');
  var wh = er.whea || {};
  if (wh.fatal) add('ewhea', 'bad', '치명적 하드웨어 오류(WHEA) ' + wh.fatal + '번', ERR_ADV.hw, '하드웨어 오류');
  if (wh.cpu) add('ewcpu', 'warn', 'CPU 하드웨어 오류(수정됨) ' + wh.cpu + '번', '오버클럭·언더볼트·XMP를 끄고, BIOS 업데이트, CPU 온도를 확인하세요. 계속 쌓이면 블루스크린(0x124)으로 이어질 수 있어요.', 'CPU 오류');
  if (wh.mem) add('ewmem', 'warn', '메모리 하드웨어 오류(수정됨) ' + wh.mem + '번', ERR_ADV.mem, '메모리 오류');
  if (wh.pcie >= 5) add('ewpci', 'info', 'PCIe 오류 ' + wh.pcie + '번', '그래픽카드·NVMe를 다시 꽂고, 라이저 케이블을 빼 보고, BIOS에서 슬롯 속도(Gen4·Gen3)를 고정하고, 칩셋 드라이버를 업데이트하세요.', 'PCIe 오류');
  if (er.disk) add('edisk', 'bad', '저장 장치 오류 ' + er.disk + '번', ERR_ADV.disk, '저장 장치 오류');
  if (er.iscsi) add('eiscsi', 'warn', '노하드 연결 오류 ' + er.iscsi + '번', '스위치 포트·랜선, 랜카드 절전 끄기, 사람이 많은 시간의 서버 디스크·네트워크 부하를 확인하세요.', '노하드 연결 오류');
  if (er.ntfs) add('entfs', 'warn', '파일 시스템 오류 ' + er.ntfs + '번', '게임 디스크를 검사하세요(관리자 명령 프롬프트: chkdsk). 노하드면 서버 이미지를 확인하세요.', '파일 시스템 오류');
  if (er.oom || er.noPf) add('eoom', 'warn', er.oom ? '메모리 부족(가상 메모리) ' + er.oom + '번' + (er.noPf ? ' · 페이지 파일 없음' : '') : '페이지 파일 없음', '페이지 파일을 켜세요(시스템 → 고급 → 성능 → 가상 메모리 → 시스템이 관리하는 크기). 페이지 파일이 없으면 메모리 부족으로 게임이 꺼지기 쉽고 블루스크린 기록도 안 남아요.', er.oom ? '메모리 부족' : '페이지 파일 없음');
  if (er.memDiag === 'fail') add('emdiag', 'bad', '윈도우 메모리 진단에서 오류 발견', '램을 교체하거나 다시 꽂고, 하나씩 MemTest86으로 검사하세요. XMP도 꺼 보세요.', '메모리 진단 실패');
  (er.crash || []).forEach(function (c, i) {
    var gn = crashGameName(c.exe), isG = !!gn || ERR_GAME_EXE.test(c.exe) || !!c.nx;
    if (!isG && c.n < 3) return;
    add('ecrash' + i, isG ? (c.n >= 3 ? 'bad' : 'warn') : 'info', (gn ? gn + '(' + c.exe + ')' : c.exe) + ' 오류로 꺼짐 ' + c.n + '번 (오류 모듈 ' + (c.mod || '모름') + (c.code ? ', ' + c.code : '') + ')', CRASH_ADV[c.k] || (isG ? '게임 파일 검사(복구)를 하세요. 같은 오류가 여러 좌석이면 게임·드라이버 문제, 한 좌석만이면 부품(램·그래픽) 문제를 의심하세요.' : '그 프로그램을 업데이트하거나 지우세요.'), (gn || c.exe) + ' 꺼짐');
  });
  (er.hang || []).forEach(function (h, i) { if (ERR_GAME_EXE.test(h.exe) && h.n >= 2) add('ehang' + i, 'warn', (crashGameName(h.exe) || h.exe) + ' 응답 없음 ' + h.n + '번', '저장 장치(노하드면 서버)·메모리·백그라운드 프로그램을 확인하세요.', '게임 응답 없음'); });
  if (er.acSvc.length) add('eac', 'bad', '안티치트 서비스 시작 실패: ' + er.acSvc.join(', '), '게임·안티치트를 다시 설치(복원 PC는 마스터 이미지에서)하고 재부팅하세요. 보안·관리 프로그램이 막는지도 확인하세요.', '안티치트 실패');
  if (er.testSign) add('etsign', 'bad', '테스트 서명·디버그 부팅 켜짐 — 안티치트가 막아요', '관리자 명령 프롬프트에서 bcdedit /set testsigning off 와 bcdedit /debug off 를 실행하고 재부팅하세요. 배그(배틀아이)·롤·발로란트(뱅가드)가 이 상태에서는 실행되지 않아요.', '테스트 서명');
  if (er.van.length) add('evan', 'warn', '뱅가드 오류 코드: ' + er.van.map(function (v) { var n = v.replace(/^VAN /, ''); return v + (ownKey(VAN_NM, n) ? '(' + VAN_NM[n] + ')' : ''); }).join(', '), '라이엇 클라이언트 기록에 남은 코드예요. 재부팅해도 계속되면 뱅가드·게임을 다시 설치(복원 PC는 마스터 이미지에서)하세요.' + (er.vgkBoot ? ' 같은 오류가 반복되면 C:\\Windows\\vgkbootstatus.dat 를 지우고 재부팅하세요(라이엇 안내).' : ''), '뱅가드 오류');
  if (er.ngsLeft) add('engs', 'warn', '넥슨 게임 보안 모듈(BlackCipher)만 남아 있음', '게임은 꺼졌는데 보안 모듈이 남아 있으면 다음 실행 때 NGS 오류(0xE1600301)가 나요. 작업 관리자에서 끄거나 재부팅하세요.', 'NGS 남음');
  (er.games || []).forEach(function (g) {
    var parts = LOGK.filter(function (k) { return g.k[k]; }).map(function (k) { return ERR_LOGK_NM[k] + ' ' + g.k[k] + '번'; });
    if (g.crash) parts.push('크래시 기록 ' + g.crash + '개' + (g.last ? '(마지막 ' + g.last + ')' : ''));
    var real = parts.filter(function (x) { return !/^서버 연결 끊김/.test(x); });
    if (!real.length && !(g.k.net >= 3)) return;
    var fix = g.k.gpu || g.k.vram ? ERR_ADV.gpu + (g.k.vram ? ' 그래픽 옵션(텍스처)도 낮춰 보세요.' : '') : g.k.oom ? '페이지 파일을 켜고 램을 확인하세요.' : real.length ? '게임 파일 검사(복구)를 하세요. 여러 좌석이 같으면 게임·드라이버 문제, 한 좌석만이면 부품 문제를 의심하세요.' : '매장 네트워크(공유기·방화벽)·통신사를 확인하세요.';
    add('elog-' + g.id, real.length ? 'warn' : 'info', ERR_GAME_NM[g.id] + ' 게임 기록: ' + parts.join(', ') + (g.codes.length ? ' (코드 ' + g.codes.join(', ') + ')' : ''), fix, ERR_GAME_NM[g.id] + ' 오류 기록');
  });
  if (er.werOff || er.dumpOff) add('ewoff', 'info', '오류 기록이 꺼져 있음 (' + [er.werOff ? '윈도우 오류 보고' : '', er.dumpOff ? '블루스크린 덤프' : ''].filter(Boolean).join(', ') + ')', '게임 꺼짐·블루스크린 원인을 나중에 확인할 수 없어요. 켜 두는 걸 권장해요.', '오류 기록 꺼짐');
  if (!er.sysOk) add('eread', 'info', '윈도우 이벤트 로그를 읽지 못함', '이벤트 로그 서비스(Windows Event Log)가 꺼졌거나 손상됐을 수 있어요. 블루스크린·꺼짐 기록은 확인하지 못했어요.', '이벤트 로그 못 읽음');
  else if (er.from) add('efrom', 'info', '오류 기록은 ' + er.from + '부터만 남아 있음', '재부팅하면 기록이 지워지는 PC(노하드·복원 프로그램)예요. 문제가 난 좌석은 재부팅하기 전에 점검 프로그램을 돌리세요.', '기록 짧음');
}
// 내 사양·좌석 보고서에 한 줄 요약
function errSummary(er) {
  if (!er) return null;
  if (!er.sysOk) return '이벤트 로그를 못 읽음';
  var bsN = (er.bsod || []).reduce(function (s, b) { return s + b.n; }, 0), wh = er.whea || {};
  return '최근 ' + (er.days || 14) + '일' + (er.from ? '(' + er.from + '부터)' : '') + ': 블루스크린 ' + bsN + ' · 갑자기 꺼짐 ' + er.off + ' · 그래픽 드라이버 멈춤 ' + (er.tdr + errLkeGpu(er)) + ' · 하드웨어 오류 ' + ((wh.fatal || 0) + (wh.cpu || 0) + (wh.mem || 0)) + ' · 프로그램 오류 종료 ' + (er.crash || []).length + '가지';
}
// 숫자여야 하는 칸은 숫자로 바꿔 둠(이상한 코드가 화면에 HTML로 끼어들지 않게). 글자 칸은 화면에 넣을 때 esc() 처리.
function sanitizeNative(o) {
  if (!o || typeof o !== 'object') return null;
  var num = function (v) { var n = +v; return v == null || v === '' || !isFinite(n) ? null : n; };
  var str = function (v) { return v == null ? null : String(v).slice(0, 200); };
  ['cores', 'threads', 'ramGB', 'ramSpeed', 'ramSticks', 'hz', 'osBuild', 'cpuMHz', 'cpuLoad', 'uptimeH', 'monitorMaxHz', 'ramRated', 'memUsedPct', 'sysFreePct', 'mouseSens', 'v'].forEach(function (k) { if (k in o) o[k] = num(o[k]); });
  ['cpu', 'board', 'os', 'osName', 'power', 'adapter', 'time', 'secureBoot', 'tpm', 'computer', 'disklessWhy', 'hvci', 'vgc', 'vgk', 'wuService', 'gameMode', 'hags', 'diskTypes'].forEach(function (k) { if (k in o) o[k] = str(o[k]); });
  if ('seat' in o) o.seat = o.seat == null ? null : String(o.seat).slice(0, 20);
  ['ramXmpOff', 'ramXmpLocked', 'monitorOnIgpu', 'lowDisk', 'diskless', 'rebootPending', 'mouseAccel'].forEach(function (k) { if (k in o) o[k] = o[k] === true; });
  // 램 정격 출처: pn = 부품 번호의 XMP 속도, spd = 램 기본 규격(XMP 없는 램)
  if ('ramRatedSrc' in o) o.ramRatedSrc = o.ramRatedSrc === 'pn' || o.ramRatedSrc === 'spd' ? o.ramRatedSrc : null;
  var strArr = function (a) { return (Array.isArray(a) ? a : a == null ? [] : [a]).slice(0, 20).map(str).filter(Boolean); };
  ['monitors', 'mice', 'keyboards', 'audio', 'warns'].forEach(function (k) { if (k in o) o[k] = strArr(o[k]); });
  var arr = function (a) { return Array.isArray(a) ? a.filter(function (x) { return x && typeof x === 'object'; }) : []; };
  var arr1 = function (a) { return arr(Array.isArray(a) ? a : a == null ? [] : [a]); };
  o.gpus = arr1(o.gpus).map(function (g) { return { name: str(g.name), vram: num(g.vram), driver: str(g.driver), driverDate: /^\d{4}-\d{2}-\d{2}$/.test(g.driverDate || '') ? g.driverDate : null, virtual: !!g.virtual }; });
  o.physDisks = arr1(o.physDisks).map(function (d) { return { name: str(d.name), media: str(d.media), bus: str(d.bus), health: str(d.health), status: str(d.status), sizeGB: num(d.sizeGB) }; });
  o.displays = arr1(o.displays).map(function (d) { return { name: str(d.name), res: str(d.res), hz: num(d.hz), maxHz: num(d.maxHz), primary: d.primary === true, internal: d.internal === true, adapter: str(d.adapter) }; });
  o.topProcs = arr1(o.topProcs).slice(0, 10).map(function (t) { return { name: str(t.name), pct: num(t.pct) }; });
  if (o.gpuLive && typeof o.gpuLive === 'object') { var gl = o.gpuLive, nl = { name: str(gl.name), driver: str(gl.driver) }; ['tempC', 'util', 'clockMHz', 'clockMaxMHz', 'powerW', 'powerLimitW', 'pcieGen', 'pcieWidth', 'pcieWidthMax', 'fanPct'].forEach(function (k) { nl[k] = num(gl[k]); }); o.gpuLive = nl; } else delete o.gpuLive;
  o.disks = arr(o.disks).map(function (d) { return { name: str(d.name), size: num(d.size), free: num(d.free) }; });
  o.pings = arr(o.pings).map(function (p) { return { name: str(p.name), host: str(p.host), isGateway: p.isGateway === true, sent: num(p.sent), recv: num(p.recv) || 0, loss: num(p.loss) || 0, avg: num(p.avg), med: num(p.med), min: num(p.min), max: num(p.max), jitter: num(p.jitter) }; });
  o.tcp = arr(o.tcp).map(function (t) { return { name: str(t.name), host: str(t.host), port: num(t.port), ok: t.ok === true, n: num(t.n) || 0, fail: num(t.fail) || 0, avg: num(t.avg), min: num(t.min) }; });
  // 배열은 길이를 제한(저장 공간 보호)
  if ('errs' in o) { o.errs = sanitizeErrs(o.errs); if (!o.errs) delete o.errs; }
  [['pings', 20], ['tcp', 20], ['disks', 20], ['gpus', 8], ['physDisks', 12], ['displays', 6]].forEach(function (x) { o[x[0]] = (Array.isArray(o[x[0]]) ? o[x[0]] : []).slice(0, x[1]); });
  var KEEP = ['v', 'seat', 'computer', 'time', 'cpu', 'board', 'cores', 'threads', 'cpuMHz', 'cpuLoad', 'gpus', 'gpuLive', 'hz', 'monitorMaxHz', 'displays', 'monitors', 'ramGB', 'ramSpeed', 'ramSticks', 'ramRated', 'ramRatedSrc', 'ramXmpOff', 'ramXmpLocked', 'monitorOnIgpu', 'memUsedPct', 'os', 'osBuild', 'osName', 'uptimeH', 'power', 'secureBoot', 'tpm', 'disks', 'diskTypes', 'physDisks', 'diskless', 'disklessWhy', 'sysFreePct', 'lowDisk', 'adapter', 'pings', 'tcp', 'hvci', 'vgc', 'vgk', 'wuService', 'rebootPending', 'gameMode', 'hags', 'mouseAccel', 'mouseSens', 'mice', 'keyboards', 'audio', 'topProcs', 'errs', 'warns'];
  var out = {}; KEEP.forEach(function (k) { if (o[k] !== undefined) out[k] = o[k]; });
  return out;
}
$('#nativeClear').addEventListener('click', function () {
  if (!S.native) { toast('지울 점검 프로그램 결과가 없어요'); return; }
  if (!confirm('붙여넣은 점검 프로그램 결과를 지울까요? (매장 현황에 넣은 기록은 그대로예요)')) return;
  S.native = null; if (S.seatFromNative) { S.seat = ''; S.seatFromNative = false; seatPill(); } save(); renderSpec(); $('#nativeNet').innerHTML = '<p class="small muted">아직 붙여넣은 결과가 없어요.</p>'; $('#nativeMsg').innerHTML = ''; toast('점검 프로그램 결과를 지웠어요');
});
$('#nativeApply').addEventListener('click', function () {
  try {
    var o = decodeNative($('#nativeIn').value);
    S.native = o;
    // 좌석 번호: 비어 있으면 결과의 좌석으로, 다르면 물어봄(다른 좌석 결과가 이 PC의 웹 결과와 섞여 두 줄로 갈라지지 않게)
    var ns = o.seat != null && String(o.seat) !== '' ? String(o.seat) : '';
    if (ns && !S.seat) { S.seat = ns; S.seatFromNative = true; seatPill(); }
    else if (ns && normSeat(S.seat) !== normSeat(ns) && confirm('이 결과는 ' + ns + '번 좌석 것이에요(지금 이 화면은 ' + S.seat + '번 좌석).\n좌석 번호를 ' + ns + '번으로 바꿀까요?\n\n여러 좌석 결과를 모으려면 매장 현황 탭에 넣으세요.')) { S.seat = ns; S.seatFromNative = true; seatPill(); }
    save(); renderSpec(); renderNativeNet();
    $('#nativeMsg').innerHTML = '<span class="pill ok">적용했어요</span>';
    toast('점검 프로그램 결과를 적용했어요');
  } catch (e) { $('#nativeMsg').innerHTML = '<span class="pill bad">읽지 못했어요: ' + esc(/[가-힣]/.test(e.message || '') ? e.message : '코드가 잘렸거나 다른 글자가 섞였어요. 결과 코드를 처음부터 끝까지 다시 복사해 붙여 넣으세요.') + '</span>'; }
});

/* 측정은 한 번에 하나만 (동시에 돌면 서로 점수를 망침) */
var testBusy = false;
function lockTests(on) { testBusy = on; ['#cpuRun', '#gpuRun', '#hzRun', '#netRun', '#runAll'].forEach(function (id) { $(id).disabled = on; }); }

/* ---------------- CPU 벤치마크 (Web Worker) ---------------- */
// 워커마다 JIT가 따로라서, 같은 워커 안에서 0.3초 예열한 뒤 재기 시작
var WORKER_SRC = 'onmessage=function(e){var dur=e.data.dur,t0,n=0,acc=0;' +
  'function work(){var a=new Float64Array(256),s=0,x=12345;for(var i=0;i<256;i++){x=(x*1103515245+12345)&0x7fffffff;a[i]=x/2147483647;}' +
  'for(var k=0;k<4;k++){for(var i=1;i<256;i++){s+=Math.sqrt(a[i]*a[i-1]+1)*Math.sin(a[i]);}}' +
  'var o={};for(var j=0;j<64;j++){o["k"+(j&15)]=(o["k"+(j&15)]||0)+j;}' +
  'var arr=[];for(var j=0;j<128;j++)arr.push((j*7919)%128);arr.sort(function(p,q){return p-q});' +
  'var str="";for(var j=0;j<16;j++)str+=String.fromCharCode(65+(j*7)%26);' +
  'return s+arr[5]+str.length+o.k3;}' +
  'var w0=performance.now();while(performance.now()-w0<300){acc+=work();}t0=performance.now();' +
  'while(performance.now()-t0<dur){for(var r=0;r<20;r++){acc+=work();n++;}}' +
  'postMessage({n:n,ms:performance.now()-t0,acc:acc});};';
function runWorkers(count, dur) {
  var url = URL.createObjectURL(new Blob([WORKER_SRC], { type: 'text/javascript' }));
  var ws = [];
  var ps = [];
  for (var i = 0; i < count; i++) {
    (function () {
      var w = new Worker(url); ws.push(w);
      ps.push(new Promise(function (res, rej) { w.onmessage = function (e) { res(e.data); }; w.onerror = rej; w.postMessage({ dur: dur }); }));
    })();
  }
  var done = function () { ws.forEach(function (w) { w.terminate(); }); URL.revokeObjectURL(url); };
  return Promise.all(ps).then(function (rs) { done(); return rs; }, function (e) { done(); throw e; });
}
async function benchCpu(onProg) {
  var prog = function (p) { if (onProg) onProg(p); };
  prog(5);
  prog(15);
  var single = [];
  for (var i = 0; i < 2; i++) { var r = await runWorkers(1, 1000); single.push(r[0].n / r[0].ms * 1000); prog(20 + i * 20); }
  var th = Math.max(1, Math.min(navigator.hardwareConcurrency || 4, 64));
  var rs = await runWorkers(th, 2000);
  prog(95);
  var multi = rs.reduce(function (a, r) { return a + r.n / r.ms * 1000; }, 0);
  // 점수 단위: 초당 작업 수 / 10
  var res = { cpuSingle: Math.round(Math.max.apply(null, single) / 10), cpuMulti: Math.round(multi / 10), threads: th, at: Date.now() };
  prog(100);
  return res;
}
$('#cpuRun').addEventListener('click', async function () {
  var b = this; if (testBusy) { toast('다른 측정이 끝난 뒤 눌러 주세요'); return; } lockTests(true); $('#cpuOut').innerHTML = '<span class="muted small">측정 중… 다른 창을 건드리지 마세요</span>';
  try { var r = await benchCpu(function (p) { $('#cpuBar').style.width = p + '%'; }); Object.assign(S.bench, r); save(); renderCpuOut(); }
  catch (e) { $('#cpuOut').innerHTML = '<span class="pill bad">측정 실패: ' + esc(e.message) + '</span>'; }
  lockTests(false);
});
function renderCpuOut() {
  var b = S.bench; if (!b.cpuSingle) return;
  $('#cpuOut').innerHTML = '<div class="stat"><b>' + fmt(b.cpuSingle) + '</b><span>단일 코어 점수</span></div><div class="stat"><b>' + fmt(b.cpuMulti) + '</b><span>전체 코어 점수 (' + b.threads + '스레드)</span></div><div class="stat"><b>' + fmt(b.cpuMulti / b.cpuSingle, 1) + '배</b><span>코어 확장</span></div>';
}

/* ---------------- GPU 벤치마크 (WebGL) ---------------- */
var VS = 'attribute vec2 p;void main(){gl_Position=vec4(p,0.,1.);}';
var FS = 'precision highp float;uniform vec2 res;uniform float t;' +
  'float map(vec3 p){vec3 q=fract(p)-.5;return length(q)-.25+.05*sin(p.x*3.+t)*sin(p.y*3.)*sin(p.z*3.);}' +
  'void main(){vec2 uv=(gl_FragCoord.xy*2.-res)/res.y;vec3 ro=vec3(0.,0.,t*.5),rd=normalize(vec3(uv,1.5));float d=0.;vec3 col=vec3(0.);' +
  'for(int i=0;i<64;i++){vec3 p=ro+rd*d;float h=map(p);if(h<.001)break;d+=h*.8;}' +
  'vec3 p=ro+rd*d;vec2 e=vec2(.002,0.);vec3 n=normalize(vec3(map(p+e.xyy)-map(p-e.xyy),map(p+e.yxy)-map(p-e.yxy),map(p+e.yyx)-map(p-e.yyx)));' +
  'col=(.5+.5*n)*exp(-d*.12)*(.6+.4*dot(n,normalize(vec3(.4,.8,-.4))));gl_FragColor=vec4(col,1.);}';
async function benchGpu(onProg) {
  var old = $('#gpuCanvas'), cv = old.cloneNode(false); old.parentNode.replaceChild(cv, old);
  var W = 1280, H = 720; cv.width = W; cv.height = H;
  var gl = cv.getContext('webgl', { powerPreference: 'high-performance', antialias: false, preserveDrawingBuffer: false });
  if (!gl) throw new Error('WebGL을 쓸 수 없어요');
  function sh(type, src) { var s = gl.createShader(type); gl.shaderSource(s, src); gl.compileShader(s); if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s)); return s; }
  var pr = gl.createProgram(); gl.attachShader(pr, sh(gl.VERTEX_SHADER, VS)); gl.attachShader(pr, sh(gl.FRAGMENT_SHADER, FS)); gl.linkProgram(pr); gl.useProgram(pr);
  var buf = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, buf); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  var loc = gl.getAttribLocation(pr, 'p'); gl.enableVertexAttribArray(loc); gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);
  var uRes = gl.getUniformLocation(pr, 'res'), uT = gl.getUniformLocation(pr, 't');
  gl.viewport(0, 0, W, H); gl.uniform2f(uRes, W, H);
  var px = new Uint8Array(4);
  function batch(k, t) { var t0 = performance.now(); for (var i = 0; i < k; i++) { gl.uniform1f(uT, t + i * 0.01); gl.drawArrays(gl.TRIANGLES, 0, 3); } gl.readPixels(0, 0, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, px); return performance.now() - t0; }
  var k = 1, t = 0;
  batch(1, 0); // 셰이더 컴파일·예열
  // 한 묶음이 약 50ms 걸리도록 그리기 횟수 조절
  for (var a = 0; a < 12; a++) { var ms = batch(k, t); if (ms > 40 || k >= 512) break; k = Math.min(512, k * 2); await new Promise(requestAnimationFrame); }
  var rates = [], start = performance.now(), dur = 6000;
  while (performance.now() - start < dur) {
    t += 0.05;
    if (gl.isContextLost()) throw new Error('그래픽 연결이 끊겼어요(드라이버 재설정). 다시 측정하세요');
    var ms2 = batch(k, t);
    if (ms2 > 0) rates.push(k * W * H / ms2 / 1000); // 밀리초당 화소 → 초당 백만 화소
    if (onProg) onProg(Math.min(99, (performance.now() - start) / dur * 100));
    await new Promise(requestAnimationFrame);
  }
  var lose = gl.getExtension('WEBGL_lose_context');
  var score = Math.round(median(rates.slice(Math.floor(rates.length * 0.2))));
  if (lose) lose.loseContext();
  if (!rates.length) throw new Error('측정값이 없어요');
  return { gpu: score, gpuFrames: rates.length, gpuK: k, at: Date.now() };
}
$('#gpuRun').addEventListener('click', async function () {
  var b = this; if (testBusy) { toast('다른 측정이 끝난 뒤 눌러 주세요'); return; } lockTests(true); $('#gpuOut').innerHTML = '<span class="muted small">측정 중…</span>';
  try { var r = await benchGpu(function (p) { $('#gpuBar').style.width = p + '%'; }); Object.assign(S.bench, r); save(); $('#gpuBar').style.width = '100%'; renderGpuOut(); }
  catch (e) { $('#gpuOut').innerHTML = '<span class="pill bad">측정 실패: ' + esc(e.message) + '</span>'; }
  lockTests(false);
});
function renderGpuOut() {
  var b = S.bench; if (!b.gpu) return;
  $('#gpuOut').innerHTML = '<div class="stat"><b>' + fmt(b.gpu) + '</b><span>그래픽 점수 (초당 백만 화소, 무거운 셰이더)</span></div>' +
    (S.det.renderer && softwareRenderer(S.det.renderer) ? '<span class="pill bad">소프트웨어 렌더링: 실제 그래픽카드 점수가 아님</span>' : '');
}

/* ---------------- 모니터 주사율 ---------------- */
var COMMON_HZ = [30, 50, 60, 75, 85, 90, 100, 120, 144, 160, 165, 170, 175, 180, 200, 240, 280, 300, 360, 390, 480, 500, 540];
function measureHz(ms) {
  return new Promise(function (res) {
    var ts = [], t0 = null, hidden = document.hidden, fin = false;
    // 다른 창으로 넘어가면 브라우저가 화면 갱신을 멈추거나 늦춰 값이 틀어짐 → 무효
    function onVis() { if (document.hidden) { hidden = true; finish({ invalid: true }); } }
    function finish(r) { if (fin) return; fin = true; document.removeEventListener('visibilitychange', onVis); clearTimeout(guard); res(r); }
    document.addEventListener('visibilitychange', onVis);
    var guard = setTimeout(function () { finish({ invalid: true }); }, ms + 4000); // 화면 갱신이 멈춘 경우 대비
    if (hidden) { finish({ invalid: true }); return; }
    function f(t) { if (fin) return; if (t0 == null) t0 = t; ts.push(t); if (t - t0 < ms) requestAnimationFrame(f); else done(); }
    function done() {
      if (ts.length < 20) { finish({ invalid: true }); return; }
      var d = []; for (var i = 1; i < ts.length; i++) d.push(ts[i] - ts[i - 1]);
      d = d.slice(Math.floor(d.length * 0.25)); // 앞부분 버림
      var med = median(d), hz = 1000 / med;
      var snap = COMMON_HZ.reduce(function (a, b) { return Math.abs(b - hz) < Math.abs(a - hz) ? b : a; });
      if (Math.abs(snap - hz) / hz > 0.04) snap = Math.round(hz);
      var jit = median(d.map(function (x) { return Math.abs(x - med); }));
      var drops = d.filter(function (x) { return x > med * 1.5; }).length;
      finish({ hz: snap, raw: hz, jitter: jit, drops: drops, frames: d.length });
    }
    requestAnimationFrame(f);
  });
}
$('#hzRun').addEventListener('click', async function () {
  var b = this; if (testBusy) { toast('다른 측정이 끝난 뒤 눌러 주세요'); return; } lockTests(true); $('#hzOut').innerHTML = '<span class="muted small">측정 중… 가만히 두세요</span>';
  var r = await measureHz(3000);
  if (r.invalid) $('#hzOut').innerHTML = '<div class="warnbox">측정 중에 창이 가려져서 주사율을 잴 수 없었어요. 이 창을 앞에 둔 채로 다시 측정하세요.</div>';
  else { r.at = Date.now(); S.dev.hz = r.hz; S.dev.hzInfo = r; save(); renderHz(); }
  lockTests(false);
});
function renderHz() {
  var r = S.dev.hzInfo; if (!r) return;
  var v = r.hz <= 61 ? '<div class="warnbox">60Hz로 돌고 있어요. 144Hz 이상 모니터라면 <b>바탕화면 우클릭 → 디스플레이 설정 → 고급 디스플레이 → 새로 고침 빈도</b>에서 올리고, 모니터 케이블이 DP(또는 HDMI 2.0 이상)인지 확인하세요. 노트북 절전 모드나 브라우저 절전 모드에서도 낮게 나와요.</div>' : '<div class="okbox">' + r.hz + 'Hz로 잘 돌고 있어요.</div>';
  $('#hzOut').innerHTML = '<div class="stat"><b>' + r.hz + 'Hz</b><span>측정 ' + fmt(r.raw, 1) + 'Hz · 프레임 ' + r.frames + '</span></div><div class="stat"><b>' + r.drops + '</b><span>끊긴 프레임</span></div>' + v;
}

/* ---------------- 반응 속도 ---------------- */
(function () {
  var el = $('#react'), state = 'idle', timer, t0, tries = [];
  function set(bg, txt) { el.style.background = bg; el.style.color = bg === 'var(--soft)' ? 'var(--fg)' : '#fff'; el.innerHTML = txt; }
  function arm() { state = 'wait'; t0 = null; set('#B42B23', '초록색이 되면 바로 누르세요'); timer = setTimeout(function () { state = 'go'; t0 = performance.now(); set('#127A42', '지금!'); requestAnimationFrame(function () { if (state === 'go') t0 = performance.now(); }); }, 1500 + Math.random() * 3000); }
  el.addEventListener('pointerdown', function (e) {
    e.preventDefault();
    if (state === 'idle' || state === 'result') { arm(); return; }
    if (state === 'wait') { clearTimeout(timer); state = 'result'; set('var(--soft)', '너무 빨랐어요!<br><span class="small">다시 누르면 재시작</span>'); return; }
    if (state === 'go') {
      var ms = Math.round(performance.now() - t0);
      state = 'result';
      // 1초 넘게 걸린 건 반응이 아니라 다른 일을 한 것 → 기록하지 않음
      if (ms > 1000) { set('var(--soft)', ms + 'ms — 너무 늦어 기록하지 않았어요<br><span class="small">다시 누르면 계속</span>'); return; }
      tries.push(ms);
      set('var(--soft)', ms + 'ms<br><span class="small">' + (tries.length < 5 ? (5 - tries.length) + '번 더 (누르면 계속)' : '끝! 다시 누르면 새로 시작') + '</span>');
      if (tries.length >= 5) { var m = Math.round(median(tries)); S.dev.react = m; save(); $('#reactOut').innerHTML = '<div class="stat"><b>' + m + 'ms</b><span>5회 중간값 · 보통 200~280ms</span></div><span class="small muted">' + tries.join(', ') + 'ms</span>'; tries = []; }
      else $('#reactOut').innerHTML = '<span class="small muted">' + tries.join(', ') + 'ms</span>';
    }
  });
  el.addEventListener('keydown', function (e) { if (e.key === ' ' || e.key === 'Enter') { e.preventDefault(); if (e.repeat) return; el.dispatchEvent(new PointerEvent('pointerdown')); } }); // 길게 눌러 생기는 반복 입력은 무시
  // 탭을 떠나거나 창이 가려지면 진행 중인 시도를 취소(돌아와서 누르면 몇 초짜리 값이 기록되던 문제)
  function cancelTry() { if (state === 'wait' || state === 'go') { clearTimeout(timer); state = 'idle'; t0 = null; set('var(--soft)', '여기를 눌러 시작'); } }
  document.addEventListener('pcbang:leavedev', cancelTry);
  document.addEventListener('visibilitychange', function () { if (document.hidden) cancelTry(); });
})();

/* ---------------- 마우스 ---------------- */
(function () {
  var pad = $('#mousePad');
  var BTN = [['왼쪽', 0], ['가운데(휠)', 1], ['오른쪽', 2], ['뒤로(4)', 3], ['앞으로(5)', 4]];
  var st;
  function reset(keepSaved) {
    if (!keepSaved) { delete S.dev.chatter; delete S.dev.pollMax; delete S.dev.pollAvg; delete S.dev.mBtns; delete S.dev.wheel; save(); }
    // 새로 고침해도 저장된 측정값(버튼 횟수·채터링·폴링레이트)에서 이어서 셈 → 다음 클릭에 기록이 0으로 덮이지 않음
    var sv = keepSaved ? S.dev : {};
    var cnt = Array.isArray(sv.mBtns) ? [0, 1, 2, 3, 4].map(function (i) { return +sv.mBtns[i] || 0; }) : [0, 0, 0, 0, 0];
    st = { cnt: cnt, chat: [0, 0, 0, 0, 0], chatBase: +sv.chatter || 0, last: [0, 0, 0, 0, 0], up: [0, 0, 0, 0, 0], evts: [], max: +sv.pollMax || 0, samples: sv.pollAvg ? [+sv.pollAvg] : [], clicks: [] };
    $('#mBtns').innerHTML = BTN.map(function (b) { return '<div id="mb' + b[1] + '"' + (cnt[b[1]] ? ' class="on"' : '') + '>' + b[0] + '<b>' + cnt[b[1]] + '</b><span class="xs">채터링 0</span></div>'; }).join('') ;
    ['#mHz', '#mHzMax', '#mHzAvg', '#mCps'].forEach(function (i) { $(i).textContent = '-'; });
    if (st.max) $('#mHzMax').textContent = st.max;
    if (sv.pollAvg) $('#mHzAvg').textContent = sv.pollAvg;
    $('#mouseVerdict').innerHTML = '';
    if (st.max || st.chatBase) verdict();
  }
  var useRaw = 'onpointerrawupdate' in window;
  reset(true);
  $('#mouseReset').addEventListener('click', function () { reset(false); });
  function onMove(e) {
    if (e.pointerType && e.pointerType !== 'mouse') return;
    var now = performance.now();
    var n = 1;
    if (e.getCoalescedEvents) { var c = e.getCoalescedEvents(); n = c.length || 1; }
    for (var i = 0; i < n; i++) st.evts.push(now);
  }
  pad.addEventListener(useRaw ? 'pointerrawupdate' : 'pointermove', onMove);
  setInterval(function () {
    if (!st) return;
    var now = performance.now();
    while (st.evts.length && st.evts[0] < now - 1000) st.evts.shift();
    var hz = st.evts.length;
    if (hz > 20) {
      $('#mHz').textContent = hz;
      st.samples.push(hz); if (st.samples.length > 30) st.samples.shift();
      if (hz > st.max) st.max = hz;
      $('#mHzMax').textContent = st.max;
      var top = st.samples.slice().sort(function (a, b) { return b - a; }).slice(0, 5);
      $('#mHzAvg').textContent = Math.round(median(top));
      S.dev.pollMax = st.max; S.dev.pollAvg = Math.round(median(top)); save();
      verdict();
    } else if (st.max) $('#mHz').textContent = '0';
    while (st.clicks.length && st.clicks[0] < now - 1000) st.clicks.shift();
    if (st.clicks.length) $('#mCps').textContent = st.clicks.length;
  }, 250);
  function verdict() {
    var h = [];
    var m = st.max;
    if (m) {
      var cls = m >= 900 ? 'ok' : m >= 450 ? 'ok' : m >= 200 ? 'warn' : 'bad';
      var txt = m >= 900 ? '약 1000Hz(게이밍 마우스 정상)' : m >= 450 ? '약 500Hz' : m >= 200 ? '약 250Hz (게이밍엔 낮은 편)' : '125Hz 수준 (사무용 마우스이거나 설정이 낮음)';
      h.push('<span class="pill ' + cls + '">폴링레이트: ' + txt + '</span>');
      if (!useRaw) h.push('<span class="xs muted">이 브라우저는 정밀 측정(pointerrawupdate)을 지원하지 않아 실제보다 낮게 나올 수 있어요. 크롬·엣지를 쓰세요.</span>');
    }
    var chat = st.chatBase + st.chat.reduce(function (a, b) { return a + b; }, 0);
    if (chat) h.push('<span class="pill bad">더블클릭(채터링) 의심 ' + chat + '회 — 스위치 교체 필요' + (st.chatBase ? ' (이전 측정 포함)' : '') + '</span>');
    $('#mouseVerdict').innerHTML = '<div class="row">' + h.join('') + '</div>';
    S.dev.chatter = chat; save();
  }
  pad.addEventListener('contextmenu', function (e) { e.preventDefault(); });
  pad.addEventListener('auxclick', function (e) { e.preventDefault(); });
  pad.addEventListener('mousedown', function (e) {
    e.preventDefault(); pad.classList.add('active');
    var b = e.button; if (b < 0 || b > 4) return;
    var now = performance.now();
    // 직전 버튼 뗀 뒤 아주 짧은 시간(60ms 미만)에 다시 눌림 = 채터링
    // 진짜 스위치 튐: 뗀 지 20ms도 안 돼 다시 눌림(사람이 빠르게 연타해도 보통 40ms 이상 떨어져 있음)
    if (st.last[b] && st.up[b] && st.up[b] > st.last[b] && now - st.up[b] < 20 && now - st.last[b] < 100) { st.chat[b]++; }
    st.last[b] = now; st.cnt[b]++; st.clicks.push(now);
    S.dev.mBtns = st.cnt.slice(); save();
    var el = $('#mb' + b); el.classList.add('on'); el.querySelector('b').textContent = st.cnt[b];
    el.querySelector('span').textContent = '채터링 ' + st.chat[b]; if (st.chat[b]) el.classList.add('chat');
    verdict();
  });
  window.addEventListener('mouseup', function (e) { var b = e.button; if ((b === 3 || b === 4) && !$('[data-panel="dev"]').hidden) e.preventDefault(); if (b < 0 || b > 4 || !st) return; st.up[b] = performance.now(); var el = $('#mb' + b); if (el) el.classList.remove('on'); });
  pad.addEventListener('mouseleave', function () { pad.classList.remove('active'); });
  var wheelDir = {};
  pad.addEventListener('wheel', function (e) { e.preventDefault(); wheelDir[e.deltaY < 0 ? 'up' : 'down'] = 1; if (wheelDir.up && wheelDir.down && !S.dev.wheel) { S.dev.wheel = true; save(); toast('휠 위·아래 확인됨'); } }, { passive: false });
  // 뒤로/앞으로 버튼이 페이지 이동을 일으키지 않게
  pad.addEventListener('mouseup', function (e) { if (e.button === 3 || e.button === 4) e.preventDefault(); });
})();

/* ---------------- 키보드 ---------------- */
var KB_ROWS = [
  [['Escape', 'Esc', 1], ['gap'], ['F1', 'F1'], ['F2', 'F2'], ['F3', 'F3'], ['F4', 'F4'], ['gap'], ['F5', 'F5'], ['F6', 'F6'], ['F7', 'F7'], ['F8', 'F8'], ['gap'], ['F9', 'F9'], ['F10', 'F10'], ['F11', 'F11'], ['F12', 'F12'], ['gap'], ['PrintScreen', 'PrtSc'], ['ScrollLock', 'ScrLk'], ['Pause', 'Pause']],
  [['Backquote', '`'], ['Digit1', '1'], ['Digit2', '2'], ['Digit3', '3'], ['Digit4', '4'], ['Digit5', '5'], ['Digit6', '6'], ['Digit7', '7'], ['Digit8', '8'], ['Digit9', '9'], ['Digit0', '0'], ['Minus', '-'], ['Equal', '='], ['Backspace', '← Back', 2], ['gap'], ['Insert', 'Ins'], ['Home', 'Home'], ['PageUp', 'PgUp'], ['gap'], ['NumLock', 'Num'], ['NumpadDivide', '/'], ['NumpadMultiply', '*'], ['NumpadSubtract', '-']],
  [['Tab', 'Tab', 1.5], ['KeyQ', 'Q'], ['KeyW', 'W'], ['KeyE', 'E'], ['KeyR', 'R'], ['KeyT', 'T'], ['KeyY', 'Y'], ['KeyU', 'U'], ['KeyI', 'I'], ['KeyO', 'O'], ['KeyP', 'P'], ['BracketLeft', '['], ['BracketRight', ']'], ['Backslash', '\\', 1.5], ['gap'], ['Delete', 'Del'], ['End', 'End'], ['PageDown', 'PgDn'], ['gap'], ['Numpad7', '7'], ['Numpad8', '8'], ['Numpad9', '9'], ['NumpadAdd', '+']],
  [['CapsLock', 'Caps', 1.8], ['KeyA', 'A'], ['KeyS', 'S'], ['KeyD', 'D'], ['KeyF', 'F'], ['KeyG', 'G'], ['KeyH', 'H'], ['KeyJ', 'J'], ['KeyK', 'K'], ['KeyL', 'L'], ['Semicolon', ';'], ['Quote', "'"], ['Enter', 'Enter', 2.2], ['gap'], ['gap3'], ['gap'], ['Numpad4', '4'], ['Numpad5', '5'], ['Numpad6', '6']],
  [['ShiftLeft', 'Shift', 2.4], ['KeyZ', 'Z'], ['KeyX', 'X'], ['KeyC', 'C'], ['KeyV', 'V'], ['KeyB', 'B'], ['KeyN', 'N'], ['KeyM', 'M'], ['Comma', ','], ['Period', '.'], ['Slash', '/'], ['ShiftRight', 'Shift', 2.6], ['gap'], ['gap1'], ['ArrowUp', '↑'], ['gap1'], ['gap'], ['Numpad1', '1'], ['Numpad2', '2'], ['Numpad3', '3'], ['NumpadEnter', 'Ent']],
  [['ControlLeft', 'Ctrl', 1.4], ['MetaLeft', 'Win', 1.2], ['AltLeft', 'Alt', 1.2], ['Lang2', '한자', 1.1], ['Space', 'Space', 4.2], ['Lang1', '한/영', 1.1], ['AltRight', 'Alt', 1.2], ['ContextMenu', 'Menu', 1.2], ['ControlRight', 'Ctrl', 1.4], ['gap'], ['ArrowLeft', '←'], ['ArrowDown', '↓'], ['ArrowRight', '→'], ['gap'], ['Numpad0', '0', 2.1], ['NumpadDecimal', '.']]
];
// 키 코드 별칭(한/영·한자는 키보드·드라이버마다 다르게 옴)
var CODE_ALIAS = { HangulMode: 'Lang1', HanjaMode: 'Lang2', OSLeft: 'MetaLeft', OSRight: 'MetaLeft', MetaRight: 'MetaLeft', IntlBackslash: 'Backslash' };
var kbBuilt = false, kb = null;
function buildKeyboard() {
  if (kbBuilt) return; kbBuilt = true;
  var U = 38;
  $('#kb').innerHTML = KB_ROWS.map(function (row) {
    return '<div class="kr">' + row.map(function (k) {
      if (k[0] === 'gap') return '<span class="gap"></span>';
      if (k[0] === 'gap1') return '<span class="gap" style="width:' + U + 'px"></span>';
      if (k[0] === 'gap3') return '<span class="gap" style="width:' + (U * 3 + 8) + 'px"></span>';
      var w = k[2] ? Math.round(U * k[2] + 4 * (k[2] - 1)) : U;
      return '<span class="k" data-code="' + k[0] + '" style="width:' + w + 'px">' + esc(k[1]) + '</span>';
    }).join('') + '</div>';
  }).join('');
  kbReset(true);
}
function kbReset(keepSaved) {
  if (keepSaved !== true) { delete S.dev.kbChat; delete S.dev.kbMax; delete S.dev.kbKeys; delete S.dev.kbMissing; delete S.dev.kbDone; save(); }
  kb = { done: {}, down: {}, max: S.dev.kbMax || 0, lastUp: {}, chat: S.dev.kbChat || 0 };
  $$('#kb .k').forEach(function (e) { e.className = 'k'; });
  // 저장된 결과가 있으면 확인한 키를 모두 다시 초록색으로(예전 저장값은 필수 키만 있음) → 새로 고침 뒤 다음 키에 누른 키 수가 줄어들지 않음
  if (Array.isArray(S.dev.kbDone)) S.dev.kbDone.forEach(function (k) { if (/^[A-Za-z0-9]{1,24}$/.test(k)) kb.done[k] = 1; });
  else if (S.dev.kbMissing) ESS_KEYS.forEach(function (k) { if (S.dev.kbMissing.indexOf(k) < 0) kb.done[k] = 1; });
  Object.keys(kb.done).forEach(function (k) { var el = kbEl(k); if (el) el.classList.add('done'); });
  $('#kbCount').textContent = S.dev.kbKeys || Object.keys(kb.done).length; $('#kbNow').textContent = '0'; $('#kbMax').textContent = kb.max; $('#kbChat').textContent = kb.chat;
  $('#kbLast').textContent = '마지막 키: -';
}
$('#kbReset').addEventListener('click', function () { kbReset(false); });
function kbEl(code) { return $('#kb .k[data-code="' + code + '"]'); }
// 키 이름: 한/영·한자 키는 브라우저에 따라 code 가 비어 key 로만 옴 → 누를 때·뗄 때 같은 규칙(안 그러면 계속 눌린 상태로 남음)
function kbCode(e) { return CODE_ALIAS[e.code] || e.code || (e.key === 'HangulMode' ? 'Lang1' : e.key === 'HanjaMode' ? 'Lang2' : ''); }
function kbSave() { S.dev.kbMax = kb.max; S.dev.kbChat = kb.chat; S.dev.kbDone = Object.keys(kb.done).slice(0, 200); S.dev.kbKeys = S.dev.kbDone.length; S.dev.kbMissing = ESS_KEYS.filter(function (k) { return !kb.done[k]; }); }
function kbActive() { return !$('[data-panel="dev"]').hidden && document.activeElement && document.activeElement.id === 'kb'; }
document.addEventListener('keydown', function (e) {
  if (!kb || !kbActive()) return;
  if (e.code === 'Escape' && e.shiftKey) { $('#kb').blur(); toast('키보드 테스트에서 나왔어요'); return; }
  var code = kbCode(e);
  if (!code) return;
  e.preventDefault();
  if (e.repeat) return;
  var now = performance.now();
  if (kb.lastUp[code] && now - kb.lastUp[code] < 30) { kb.chat++; var c = kbEl(code); if (c) c.classList.add('chat'); }
  kb.down[code] = 1; kb.done[code] = 1;
  var n = Object.keys(kb.down).length; if (n > kb.max) kb.max = n;
  var el = kbEl(code); if (el) { el.classList.add('down', 'done'); }
  $('#kbCount').textContent = Object.keys(kb.done).length; $('#kbNow').textContent = n; $('#kbMax').textContent = kb.max; $('#kbChat').textContent = kb.chat;
  $('#kbLast').textContent = '마지막 키: ' + code + ' (' + (e.key === ' ' ? 'Space' : e.key) + ')';
  kbSave();
});
document.addEventListener('keyup', function (e) {
  if (!kb) return;
  var code = kbCode(e); if (!code) return;
  delete kb.down[code]; kb.lastUp[code] = performance.now();
  var el = kbEl(code); if (el) el.classList.remove('down');
  if (code === 'PrintScreen') { kb.done[code] = 1; if (el) el.classList.add('done'); $('#kbCount').textContent = Object.keys(kb.done).length; kbSave(); }
  $('#kbNow').textContent = Object.keys(kb.down).length;
  save();
});
window.addEventListener('blur', function () { if (kb) { kb.down = {}; $$('#kb .k.down').forEach(function (e) { e.classList.remove('down'); }); $('#kbNow').textContent = '0'; } });
$('#kb').addEventListener('click', function () { $('#kb').focus(); });

/* ---------------- 소리·마이크 ---------------- */
var actx = null;
function ac() { if (!actx) actx = new (window.AudioContext || window.webkitAudioContext)(); if (actx.state === 'suspended') actx.resume(); return actx; }
// 버튼이 나중에 그려져도 동작하도록 문서 전체에서 받음
document.addEventListener('click', function (e) {
  var b = e.target.closest && e.target.closest('[data-tone]'); if (!b) return;
  try { (function () {
    var c = ac(), v = b.dataset.tone, now = c.currentTime;
    var o = c.createOscillator(), g = c.createGain(), p = c.createStereoPanner ? c.createStereoPanner() : null;
    o.type = 'sine'; o.frequency.value = 520;
    g.gain.setValueAtTime(0, now); g.gain.linearRampToValueAtTime(0.12, now + 0.05);
    var dur = v === 'sweep' ? 2.4 : 0.9;
    g.gain.setValueAtTime(0.12, now + dur - 0.1); g.gain.linearRampToValueAtTime(0, now + dur);
    if (p) { if (v === 'sweep') { p.pan.setValueAtTime(-1, now); p.pan.linearRampToValueAtTime(1, now + dur); } else p.pan.value = +v; o.connect(g); g.connect(p); p.connect(c.destination); }
    else { o.connect(g); g.connect(c.destination); }
    o.start(now); o.stop(now + dur + 0.05);
    var where = v === '-1' ? '왼쪽' : v === '1' ? '오른쪽' : v === '0' ? '가운데' : '왼쪽에서 오른쪽으로';
    $('#toneAsk').innerHTML = '소리가 <b>' + where + '</b>에서 들렸나요? 반대쪽에서 들리면 헤드셋 좌우가 바뀐 거예요(윈도우 소리 설정의 모노 오디오·스피커 구성 확인). 위 체크리스트에 정상/불량을 눌러 주세요.';
  })(); } catch (err) { toast('소리를 낼 수 없어요: 소리 장치를 확인하세요'); }
});
(function () {
  var stream = null, raf = 0, micSrc = null, micBusy = false;
  // 마이크 끄기: 트랙을 모두 멈춰 브라우저의 마이크 사용 표시가 꺼지게 하고, 마지막 결과를 저장
  function stopMic() {
    cancelAnimationFrame(raf); raf = 0;
    if (micSrc) { try { micSrc.disconnect(); } catch (e) {} micSrc = null; }
    if (stream) stream.getTracks().forEach(function (t) { t.stop(); }); stream = null;
    $('#micRun').hidden = false; $('#micStop').hidden = true; $('#micBar').style.width = '0';
    save();
  }
  document.addEventListener('pcbang:leavedev', function () { if (stream) stopMic(); });
  window.addEventListener('pagehide', function () { if (stream) stopMic(); });
  $('#micRun').addEventListener('click', async function () {
    if (micBusy) return; micBusy = true; this.disabled = true; // 권한 창이 떠 있는 동안 두 번 눌러 마이크가 두 개 열리지 않게
    if (stream) stopMic();
    try {
      stream = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: false, noiseSuppression: false, autoGainControl: false } });
      if ($('[data-panel="dev"]').hidden) { stopMic(); micBusy = false; $('#micRun').disabled = false; return; } // 권한 창을 기다리는 동안 탭을 떠났으면 바로 끔
      var c = ac(), src = c.createMediaStreamSource(stream), an = c.createAnalyser(); an.fftSize = 1024; src.connect(an); micSrc = src;
      var buf = new Float32Array(an.fftSize), peak = 0;
      var label = stream.getAudioTracks()[0] && stream.getAudioTracks()[0].label;
      $('#micRun').hidden = true; $('#micStop').hidden = false;
      (function loop() {
        an.getFloatTimeDomainData(buf); var s = 0; for (var i = 0; i < buf.length; i++) s += buf[i] * buf[i];
        var rms = Math.sqrt(s / buf.length), db = 20 * Math.log10(rms + 1e-8), lvl = Math.max(0, Math.min(100, (db + 60) / 60 * 100));
        if (lvl > peak) peak = lvl;
        $('#micBar').style.width = lvl + '%';
        $('#micOut').textContent = (label ? label + ' · ' : '') + '지금 ' + Math.round(db) + 'dB · 최고 ' + Math.round(peak) + '%' + (peak > 30 ? ' · 마이크 정상' : ' · 말을 해 보세요');
        var mv = peak > 30 ? 'ok' : 'low'; if (S.dev.mic !== mv) { S.dev.mic = mv; save(); } // 바뀔 때 저장(정상 결과가 새로 고침 후에도 남게)
        raf = requestAnimationFrame(loop);
      })();
    } catch (e) { $('#micOut').textContent = '마이크를 쓸 수 없어요: ' + (e.name === 'NotAllowedError' ? '권한이 거부됐어요(주소창 왼쪽 자물쇠에서 허용)' : e.name === 'NotFoundError' ? '마이크가 연결되지 않았어요' : e.message); S.dev.mic = 'none'; }
    micBusy = false; $('#micRun').disabled = false;
    save();
  });
  $('#micStop').addEventListener('click', stopMic);
})();

/* ---------------- 인터넷 (브라우저) ---------------- */
// 응답 시간 측정 대상. no-cors 요청은 내용은 못 읽지만 걸린 시간은 잴 수 있음.
var NET_TARGETS = window.NET_TARGETS || [];
async function timeFetch(url, mode) {
  var ctl = new AbortController(); var to = setTimeout(function () { ctl.abort(); }, 3000);
  var t0 = performance.now();
  try {
    var r = await fetch(url + (url.indexOf('?') >= 0 ? '&' : '?') + '_=' + Math.random().toString(36).slice(2), { mode: mode || 'no-cors', cache: 'no-store', signal: ctl.signal, credentials: 'omit', referrerPolicy: 'no-referrer' });
    clearTimeout(to);
    if (mode === 'cors' && !r.ok) return null; // 상태를 볼 수 있는 대상은 403·503 같은 오류를 실패로 셈
    return performance.now() - t0;
  } catch (e) { clearTimeout(to); return null; }
}
async function pingTarget(t, n, onEach) {
  var warm = await timeFetch(t.url, t.mode); // 첫 연결(DNS·TLS) 제외
  var rs = [], fail = 0, streak = warm == null ? 1 : 0;
  for (var i = 0; i < n; i++) {
    var ms = await timeFetch(t.url, t.mode); if (ms == null) { fail++; streak++; } else { rs.push(ms); streak = 0; } if (onEach) onEach();
    // 응답 없이 버려지는 대상은 한 번에 3초씩 기다리므로, 3번 연속 실패하면(예열 포함, 중간에 끊긴 경우도) 나머지는 실패로 치고 넘어감
    if (streak >= 3) { for (var k = i + 1; k < n; k++) { fail++; if (onEach) onEach(); } break; }
    await sleep(60);
  }
  var med = rs.length ? median(rs) : null, jit = 0;
  for (var j = 1; j < rs.length; j++) jit += Math.abs(rs[j] - rs[j - 1]);
  jit = rs.length > 1 ? jit / (rs.length - 1) : 0;
  return { name: t.name, med: med, min: rs.length ? Math.min.apply(null, rs) : null, jitter: jit, loss: fail / n, n: n, cors: t.mode === 'cors' };
}
async function speedTest(onProg) {
  // 클라우드플레어 속도 측정 서버(CORS 허용)에서 받아 보기
  var sizes = [1e6, 5e6, 10e6], best = 0;
  for (var i = 0; i < sizes.length; i++) {
    var ctl = new AbortController(), to = setTimeout(function () { ctl.abort(); }, 8000);
    try {
      var t0 = performance.now();
      var r = await fetch('https://speed.cloudflare.com/__down?bytes=' + sizes[i], { cache: 'no-store', signal: ctl.signal, credentials: 'omit' });
      if (!r.ok) throw new Error('HTTP ' + r.status);
      var b = await r.arrayBuffer();
      var sec = (performance.now() - t0) / 1000;
      var mbps = b.byteLength * 8 / sec / 1e6; if (mbps > best) best = mbps;
      clearTimeout(to);
      if (onProg) onProg(i);
      if (sec > 3) break;
    } catch (e) { clearTimeout(to); break; }
  }
  return best || null;
}
function netGrade(r) {
  if (r.med == null || r.loss >= 0.5) return ['bad', '응답 없음'];
  if (r.loss >= 0.1) return ['bad', '실패 많음'];
  if (r.med > 150 || r.jitter > 40) return ['bad', '느림'];
  if (r.med > 70 || r.jitter > 15 || r.loss > 0) return ['warn', '보통'];
  return ['ok', '좋음'];
}
async function runNet(onProg) {
  var N = 15, total = NET_TARGETS.length * N + 3, done = 0;
  var step = function () { done++; if (onProg) onProg(Math.min(99, done / total * 100)); };
  var res = [];
  // 이 앱 서버는 서비스 워커 캐시가 대신 답해 지연이 0에 가깝게 나오므로 측정 대상에서 뺌
  var all = NET_TARGETS.slice();
  total = all.length * N + 3;
  for (var i = 0; i < all.length; i++) res.push(await pingTarget(all[i], N, step));
  var sp = await speedTest(function () { step(); });
  var out = { targets: res, down: sp, at: Date.now(), conn: navigator.connection ? { type: navigator.connection.effectiveType, rtt: navigator.connection.rtt, downlink: navigator.connection.downlink } : null };
  return out;
}
// 브라우저 인터넷 측정 요약(화면·문제 목록 공용)
// - 한 번도 응답 없는 대상(매장 방화벽이 막은 곳 등)은 dead 로 따로 모으고, 실패율·지터는 응답한 대상에서만 계산
// - verified: 상태를 확인할 수 있는 대상(CORS)이 정상 응답했거나 다운로드가 됐을 때만 '진짜 인터넷 연결'로 봄
function netSummary(n) {
  var t = (n && n.targets) || [];
  var ok = t.filter(function (r) { return r.med != null; }), dead = t.filter(function (r) { return r.med == null; });
  return {
    ok: ok, dead: dead,
    loss: ok.reduce(function (a, r) { return Math.max(a, r.loss || 0); }, 0),
    jit: ok.reduce(function (a, r) { return Math.max(a, r.jitter || 0); }, 0),
    bestMed: ok.length ? Math.min.apply(null, ok.map(function (r) { return r.min != null ? r.min : r.med; })) : null,
    verified: ok.some(function (r) { return r.cors; }) || n.down != null
  };
}
function renderNet() {
  var n = S.net; if (!n) return;
  $('#netTbl tbody').innerHTML = n.targets.map(function (r) {
    var g = netGrade(r);
    return '<tr><td>' + esc(r.name) + '</td><td class="num">' + (r.med != null ? fmt(r.med) + 'ms' : '-') + '</td><td class="num">' + (r.min != null ? fmt(r.min) + 'ms' : '-') + '</td><td class="num">' + fmt(r.jitter) + 'ms</td><td class="num">' + Math.round(r.loss * 100) + '%</td><td><span class="pill ' + g[0] + '">' + g[1] + '</span></td></tr>';
  }).join('');
  $('#netSpeed').innerHTML = '<div class="stat"><b>' + (n.down ? fmt(n.down, 0) + ' Mbps' : '-') + '</b><span>다운로드 (브라우저 1회 측정, 실제 회선보다 낮을 수 있음)</span></div>' + (n.conn && n.conn.type ? '<div class="stat"><b>' + esc(n.conn.type) + '</b><span>브라우저가 보는 연결 등급</span></div>' : '');
  var ns = netSummary(n), ok = ns.ok, worst = ns.jit, loss = ns.loss, bestMed = ns.bestMed;
  var deadTxt = ns.dead.length && ok.length ? ' 응답 없는 곳: ' + ns.dead.map(function (r) { return esc(r.name); }).join(', ') + '(매장 방화벽이 막았을 수 있어요).' : '';
  var v;
  if (!ok.length) v = '<div class="badbox">인터넷 응답이 없어요. 랜선·공유기를 확인하세요.</div>';
  else if (loss >= 0.1 || worst > 40) v = '<div class="badbox">응답이 들쭉날쭉하거나 실패가 있어요(지터 ' + fmt(worst) + 'ms, 실패 ' + Math.round(loss * 100) + '%). 게임에서 순간이동·끊김이 생길 수 있어요. 윈도우 점검 프로그램으로 게이트웨이 핑을 확인해 PC~공유기 구간 문제인지 가려 보세요.</div>';
  else if (bestMed > 60) v = '<div class="warnbox">응답이 다소 느려요(최소 ' + fmt(bestMed) + 'ms). 와이파이라면 유선으로 바꿔 보세요.</div>';
  else if (!ns.verified) v = '<div class="warnbox">응답은 왔지만 실제 인터넷에 연결됐는지 확인하지 못했어요. 와이파이 로그인 화면·방화벽 차단 페이지도 응답으로 보일 수 있어요. 브라우저로 아무 사이트나 열어 보고, 윈도우 점검 프로그램의 외부 핑도 확인하세요.</div>';
  else v = '<div class="okbox">인터넷 상태 좋아요 (최소 ' + fmt(bestMed) + 'ms, 지터 ' + fmt(worst) + 'ms).' + deadTxt + '</div>';
  if (deadTxt && !/okbox/.test(v) && ok.length) v = v.replace('</div>', deadTxt + '</div>');
  $('#netVerdict').innerHTML = v;
}
$('#netRun').addEventListener('click', async function () {
  var b = this; if (testBusy) { toast('다른 측정이 끝난 뒤 눌러 주세요'); return; } lockTests(true); $('#netVerdict').innerHTML = '<span class="muted small">측정 중…</span>';
  S.net = await runNet(function (p) { $('#netBar').style.width = p + '%'; }); $('#netBar').style.width = '100%'; save(); renderNet(); lockTests(false);
});
function renderNativeNet() {
  var n = S.native; if (!n) return;
  var rows = (n.pings || []).map(function (p) {
    var g = p.recv === 0 ? (p.isGateway ? ['warn', '응답 없음(핑 차단?)'] : ['bad', '응답 없음']) : (p.isGateway ? ({ bad: ['bad', '내부망 문제'], warn: ['warn', '가끔 튐'], ok: ['ok', '좋음'] })[gwGrade(p)] : netGrade({ med: p.avg, jitter: p.jitter, loss: p.loss / 100 }));
    return '<tr><td>' + esc(p.name) + (p.isGateway ? ' <span class="pill info">게이트웨이</span>' : '') + '<div class="xs muted mono">' + esc(p.host) + '</div></td><td class="num">' + (p.recv ? fmt(p.avg, p.avg < 10 ? 1 : 0) + 'ms' : '-') + '</td><td class="num">' + (p.recv ? fmt(p.min) + '/' + fmt(p.max) : '-') + '</td><td class="num">' + (p.recv ? fmt(p.jitter, 1) + 'ms' : '-') + '</td><td class="num">' + fmt(p.loss) + '%</td><td><span class="pill ' + g[0] + '">' + g[1] + '</span></td></tr>';
  }).join('');
  var tcp = (n.tcp || []).map(function (p) {
    var g = p.ok ? netGrade({ med: p.avg, jitter: 0, loss: p.fail / Math.max(1, p.n) }) : ['bad', '접속 실패'];
    return '<tr><td>' + esc(p.name) + '<div class="xs muted mono">' + esc(p.host) + (p.port ? ':' + p.port : '') + '</div></td><td class="num">' + (p.ok ? fmt(p.avg) + 'ms' : '-') + '</td><td class="num">' + (p.ok ? fmt(p.min) + 'ms' : '-') + '</td><td><span class="pill ' + g[0] + '">' + g[1] + '</span></td></tr>';
  }).join('');
  var gw = (n.pings || []).filter(function (p) { return p.isGateway; })[0];
  var ext = (n.pings || []).filter(function (p) { return !p.isGateway && p.recv; });
  var extAvg = ext.length ? median(ext.map(function (p) { return p.avg; })) : null;
  var v = '';
  if (gw && !gw.recv) v = '<div class="warnbox">게이트웨이(공유기/스위치)가 핑에 응답하지 않았어요. 장비가 핑을 막아 둔 경우가 많아요. 외부 핑이 정상이면 인터넷은 문제없어요.</div>';
  else if (gw && gwGrade(gw) === 'bad') v = '<div class="badbox">게이트웨이(공유기/스위치)까지 ' + (gw.loss > 0 ? '손실 ' + gw.loss + '%' : fmt(gw.avg) + 'ms') + ' — 매장 안 네트워크 문제예요. 랜선 교체, 허브 포트 변경, 랜카드 드라이버를 확인하세요.</div>';
  else if (gw && extAvg != null && extAvg > 40) v = '<div class="warnbox">매장 안은 정상인데 외부가 느려요(중간값 ' + fmt(extAvg) + 'ms). 통신사 회선이나 공유기 바깥쪽 문제예요.</div>';
  else if (ext.some(function (p) { return p.loss >= 5; }) || (n.pings || []).some(function (p) { return !p.isGateway && !p.recv; })) v = '<div class="warnbox">매장 안(게이트웨이)은 정상인데 일부 외부 대상에서 손실이 있어요. 한 곳만 응답이 없으면 그 서버가 핑을 막은 것일 수 있어요. 여러 곳에서 손실이 나면 통신사 회선을 확인하세요.</div>';
  else if (gw && extAvg != null) v = '<div class="okbox">게이트웨이 ' + fmt(gw.avg, 1) + 'ms, 외부 ' + fmt(extAvg) + 'ms — 정상이에요.</div>';
  if (n.adapter) v += '<div class="small muted">연결: ' + esc(n.adapter) + '</div>';
  $('#nativeNet').innerHTML = (rows ? '<div class="tblwrap"><table><thead><tr><th>핑(ICMP) 대상</th><th>평균</th><th>최소/최대</th><th>지터</th><th>손실</th><th>판정</th></tr></thead><tbody>' + rows + '</tbody></table></div>' : '') +
    (tcp ? '<div class="tblwrap"><table><thead><tr><th>게임사 웹 서버 접속(TCP)</th><th>평균</th><th>최소</th><th>판정</th></tr></thead><tbody>' + tcp + '</tbody></table></div>' : '') + v +
    '<div class="xs muted">측정 시각: ' + esc(n.time || '') + '</div>';
}

/* ---------------- 전체 자동 점검 ---------------- */
var STEPS = [['detect', '사양 감지'], ['hz', '모니터 주사율'], ['cpu', 'CPU 측정'], ['gpu', '그래픽 측정'], ['net', '인터넷 지연·속도']];
function drawSteps(state) {
  $('#allSteps').innerHTML = STEPS.map(function (s) { var v = state[s[0]] || ''; return '<div class="st"><span class="ic">' + (v === 'done' ? '✓' : v === 'run' ? '…' : v === 'err' ? '✗' : '·') + '</span><span' + (v === 'run' ? ' style="font-weight:700"' : v === 'done' ? '' : ' class="muted"') + '>' + s[1] + '</span></div>'; }).join('');
}
$('#runAll').addEventListener('click', async function () {
  var b = this; if (testBusy) { toast('다른 측정이 끝난 뒤 눌러 주세요'); return; } lockTests(true);
  S.seat = $('#seatIn').value.trim(); S.seatFromNative = false; save(); seatPill();
  var st = {}, bar = $('#allBar');
  var setP = function (base, span) { return function (p) { bar.style.width = (base + span * p / 100) + '%'; }; };
  async function step(key, base, span, fn) { st[key] = 'run'; drawSteps(st); try { await fn(setP(base, span)); st[key] = 'done'; } catch (e) { st[key] = 'err'; console.error(e); } bar.style.width = (base + span) + '%'; drawSteps(st); }
  await step('detect', 0, 5, async function () { await detect(); });
  await step('hz', 5, 10, async function () { var r = await measureHz(2500); if (r.invalid) { toast('창이 가려져 주사율을 못 쟀어요. 장비 테스트에서 다시 재세요'); throw new Error('hidden'); } r.at = Date.now(); S.dev.hz = r.hz; S.dev.hzInfo = r; save(); });
  await step('cpu', 15, 25, async function (p) { Object.assign(S.bench, await benchCpu(p)); save(); });
  await step('gpu', 40, 30, async function (p) { Object.assign(S.bench, await benchGpu(p)); save(); });
  await step('net', 70, 30, async function (p) { S.net = await runNet(p); save(); });
  lockTests(false);
  renderAllOut();
  renderSummary();
  toast('점검이 끝났어요');
});
function renderAllOut() { renderCpuOut(); renderGpuOut(); renderHz(); renderNet(); renderNativeNet(); }
// 문제 목록: {id, t(설명), short(짧은 이름), lv('bad' 바로 고칠 것 | 'warn' 확인 | 'info' 참고), fix(조치 방법)}
function problems(st) {
  st = st || S;
  var p = [], sp = spec(st), det = st.det || {}, dev = st.dev || {}, nat = st.native || {};
  var add = function (id, lv, t, fix, short) { p.push({ id: id, lv: lv, t: t, fix: fix, short: short || t }); };
  if (det.renderer && softwareRenderer(det.renderer)) add('swr', nat.gpus && nat.gpus.length ? 'warn' : 'bad', '브라우저 그래픽 가속 꺼짐/드라이버 없음', '그래픽카드 제조사(NVIDIA·AMD·Intel) 최신 드라이버를 설치하고, 브라우저 설정 → 시스템 → "가능한 경우 그래픽 가속 사용"을 켜세요.', '그래픽 가속 꺼짐');
  if (!sp.gpu && (det.renderer || (nat.gpus && nat.gpus.length))) add('gpuunk', 'info', '그래픽카드 모델을 표에서 못 찾음', '내 사양 탭에서 그래픽카드를 직접 고르면 판정이 정확해져요.', '그래픽 미확인');
  // 모니터
  var maxHz = monMaxHz(nat), onIg = monOnIgpu(nat);
  if (onIg) add('igport', 'bad', '모니터가 메인보드(내장 그래픽) 단자에 연결됨', '모니터 케이블을 그래픽카드 단자(PC 뒷면 아래쪽 가로로 놓인 단자)로 옮기세요. 지금은 게임이 CPU 내장 그래픽으로 돌아 프레임이 크게 떨어지고, 주사율도 60Hz로 묶일 수 있어요.', '내장 그래픽 단자');
  // 60Hz 를 넘어도 최대보다 낮게 설정된 경우(240Hz 모니터를 144Hz 로 등) — 1~2Hz 차이(143.98 등)는 무시
  if (!onIg && sp.hz && sp.hz > 61 && maxHz && maxHz >= sp.hz + 10) add('hzlow', 'warn', '모니터가 ' + sp.hz + 'Hz로 설정됨 (최대 ' + maxHz + 'Hz 지원)', '바탕화면 우클릭 → 디스플레이 설정 → 고급 디스플레이 → 새로 고침 빈도를 ' + maxHz + 'Hz로. 목록에 없으면 DP 케이블(또는 HDMI 2.1)·그래픽카드 단자를 확인하세요.', sp.hz + '/' + maxHz + 'Hz');
  if (!onIg && sp.hz && sp.hz <= 61 && (dev.hzInfo || nat.hz) && maxHz && maxHz <= 61) add('hz60', 'info', '60Hz 모니터 (원래 60Hz) — 경쟁 게임엔 144Hz 이상 권장', '고장은 아니에요. 배그·발로란트·오버워치 같은 FPS 게임을 주로 하는 좌석이면 144Hz 이상 모니터로 바꾸면 체감이 크게 좋아져요.', '60Hz 모니터');
  else if (sp.hz && sp.hz <= 61 && (dev.hzInfo || nat.hz)) add('hz60', maxHz && maxHz > 61 ? 'bad' : 'warn', '모니터가 ' + sp.hz + 'Hz로 동작' + (maxHz > 61 ? ' (모니터는 ' + maxHz + 'Hz 지원)' : ''), '바탕화면 우클릭 → 디스플레이 설정 → 고급 디스플레이 → 새로 고침 빈도를 최대로. 안 보이면 케이블을 DP(또는 HDMI 2.0 이상)로 바꾸고, 그래픽카드 단자에 꽂혔는지(메인보드 단자 아님) 확인하세요.', '60Hz 동작');
  // 마우스·키보드·마이크
  if (dev.chatter) add('mchat', 'bad', '마우스 더블클릭(채터링) ' + dev.chatter + '회', '마우스 스위치 고장이에요. 마우스를 교체하거나 스위치를 교체하세요. 임시로는 마우스 소프트웨어에서 디바운스 시간을 늘리세요.', '마우스 채터링');
  if (dev.kbChat) add('kchat', 'bad', '키보드 채터링 의심 ' + dev.kbChat + '회', '키를 한 번 눌렀는데 두 번 입력돼요. 해당 키캡을 빼고 청소하거나 스위치/키보드를 교체하세요.', '키보드 채터링');
  if (dev.pollMax && dev.pollMax < 200) add('poll', 'warn', '마우스 폴링레이트 낮음 (최고 ' + dev.pollMax + 'Hz)', '게이밍 마우스라면 마우스 소프트웨어에서 1000Hz로 설정하세요. 사무용 마우스(125Hz)는 FPS 게임에 불리해요.', '마우스 폴링 낮음');
  chkState(dev, nat).forEach(function (x) {
    // 자동 판정만으로 불량인 항목(주사율·폴링·버튼·키·마이크)은 아래 전용 항목에서 다룸
    if (x.st !== 'bad' || (!(dev.chk || {})[x.c.id] && ['hz', 'poll', 'mbtn', 'keys', 'mic'].indexOf(x.c.id) >= 0)) return;
    var fixes = { hz: '디스플레이 설정 → 고급 디스플레이에서 새로 고침 빈도를 최대로 하고, 안 되면 DP 케이블·그래픽카드 단자 연결을 확인하세요.', screen: '불량 화소·빛샘이 눈에 띄면 모니터 A/S(무결점 보증 기간 확인) 또는 교체하세요.', audL: '단자를 끝까지 꽂고, 다른 헤드셋으로 바꿔 보세요. 같으면 PC 사운드 단자·드라이버, 다르면 헤드셋 고장이에요.', audR: '단자를 끝까지 꽂고, 다른 헤드셋으로 바꿔 보세요. 같으면 PC 사운드 단자·드라이버, 다르면 헤드셋 고장이에요.', mic: '마이크 단자·음소거 스위치·윈도우 입력 장치를 확인하세요.', mbtn: '버튼 스위치 고장이에요. 마우스를 교체하세요.', wheel: '휠 인코더 고장이에요. 청소해 보고 안 되면 교체하세요.', keys: '안 눌리는 키는 키캡을 빼고 청소하고, 그래도 안 되면 키보드를 교체하세요.' };
    add('chk-' + x.c.id, 'bad', x.c.n + ' 불량', fixes[x.c.id] || '', x.c.n + ' 불량');
  });
  if (dev.note) add('note', 'info', '메모: ' + dev.note, '', '메모');
  if (dev.mic === 'none' && !((dev.chk || {}).mic === 'bad')) add('mic', 'warn', '마이크가 연결되지 않았거나 권한 없음', '헤드셋 마이크 단자(분홍색)를 확인하고, 윈도우 소리 설정 → 입력 장치를 확인하세요.', '마이크 없음');
  // 인터넷(브라우저)
  if (st.net && st.net.targets) {
    var nsm = netSummary(st.net), ok = nsm.ok, loss = nsm.loss, jit = nsm.jit;
    if (!ok.length) add('netnone', 'bad', '인터넷 응답 없음', '랜선 연결, 공유기/허브 전원, 윈도우 네트워크 어댑터 상태를 확인하세요.', '인터넷 안 됨');
    else if (loss >= 0.1 || jit > 40) add('netbad', 'bad', '인터넷 불안정 (지터 ' + fmt(jit) + 'ms, 실패 ' + Math.round(loss * 100) + '%)', '윈도우 점검 프로그램으로 게이트웨이 핑을 확인해 매장 안 문제인지 통신사 문제인지 가려 보세요.', '인터넷 불안정');
    else if (!nsm.verified) add('netunv', 'warn', '실제 인터넷 연결을 확인하지 못함 (차단·로그인 페이지일 수 있음)', '브라우저로 아무 사이트나 열어 보세요. 와이파이·방화벽 로그인 화면이 뜨면 통과 후 다시 재세요. 윈도우 점검 프로그램의 외부 핑으로도 확인할 수 있어요.', '인터넷 확인 불가');
  }
  // 윈도우 점검 프로그램 결과
  var gw = (nat.pings || []).filter(function (x) { return x.isGateway; })[0];
  if (gw && !gw.recv) add('gwdead', 'warn', '게이트웨이(공유기) 응답 없음', '랜선·허브 포트·랜카드를 확인하세요. 공유기가 핑을 막아 둔 경우도 있으니 인터넷이 되는지 함께 보세요.', '게이트웨이 무응답');
  else if (gw && gwGrade(gw) === 'warn') add('gwwarn', 'info', '게이트웨이 핑이 가끔 튐 (평균 ' + fmt(gw.avg, 1) + 'ms, 최대 ' + fmt(gw.max) + 'ms, 손실 ' + gw.loss + '%)', '공유기·스위치는 자기 앞으로 온 핑에 늦게 답하기도 해서 한두 번은 정상일 수 있어요. 게임 중 끊김이 있으면 실전 테스트로 게임 중 핑을 확인하세요.', '게이트웨이 가끔 튐');
  else if (gw && gwGrade(gw) === 'bad') add('gw', 'bad', '게이트웨이 핑 이상 (' + (gw.med != null ? '중간값 ' + fmt(gw.med, 1) : '평균 ' + fmt(gw.avg, 1)) + 'ms, 손실 ' + gw.loss + '%)', '매장 안 네트워크 문제예요. 랜선 교체(Cat5e 이상), 허브 포트 변경, 랜카드 드라이버 업데이트 순서로 확인하세요.', '게이트웨이 핑');
  var ext = (nat.pings || []).filter(function (x) { return !x.isGateway && x.recv; });
  var extAll = (nat.pings || []).filter(function (x) { return !x.isGateway; });
  if (extAll.length && !ext.length) {
    var tcpOk = (nat.tcp || []).some(function (t) { return t.ok; });
    if (tcpOk) add('extping', 'info', '외부 핑이 모두 막힘 (게임사 서버 접속은 정상)', '인터넷은 되고 있어요. 매장 방화벽·공유기가 외부 핑(ICMP)을 막아 둔 경우라 게임에는 보통 문제없어요.', '외부 핑 차단');
    else {
      // 게이트웨이가 답은 해도 손실·지연이 크면(위 '게이트웨이 핑 이상') '매장 안은 정상'이라고 하지 않음 (pc-check.ps1 의 gwFine 과 같은 기준)
      var gwFine = gw && gw.recv && gwGrade(gw) !== 'bad';
      add('extdead', 'bad', '외부 인터넷 응답 없음' + (gwFine ? ' (매장 안 게이트웨이는 정상)' : gw && gw.recv ? ' (매장 안 게이트웨이도 불안정)' : ''), gwFine ? '매장 안 네트워크는 정상이고 공유기 바깥(통신사 회선)이 끊겼을 수 있어요. 공유기·모뎀 WAN 표시등, 통신사 장애 공지를 확인하고, 공유기를 껐다 켜 보세요.' : gw && gw.recv ? '매장 안(랜선·허브 포트·랜카드)부터 고친 뒤 다시 재 보세요. 그래도 외부가 안 되면 공유기·모뎀 WAN 표시등과 통신사 장애 공지를 확인하세요.' : '랜선·공유기·모뎀 전원과 연결을 확인하세요.', '외부 인터넷 끊김');
    }
  }
  if (gw && gw.recv && gwGrade(gw) !== 'bad' && ext.length && median(ext.map(function (x) { return x.avg; })) > 40) add('ext', 'warn', '외부 핑이 높음 (중간값 ' + fmt(median(ext.map(function (x) { return x.avg; }))) + 'ms)', '매장 안은 정상이에요. 통신사 회선 상태를 문의하세요.', '외부 핑 높음');
  if (nat.adapter) {
    var isWifi = /무선|wi-?fi|wireless|wlan|802\.11/i.test(nat.adapter);
    if (isWifi) add('wifi', 'warn', '와이파이로 연결됨', '게임용 좌석은 유선 랜 연결을 권장해요.', '와이파이');
    // 와이파이 속도(867Mbps 등)는 무선 연결 속도라 랜선 안내가 맞지 않음
    var lm = nat.adapter.match(/(\d+)\s*Mbps/); if (!isWifi && lm && +lm[1] > 0 && +lm[1] < 1000) add('link', 'warn', '랜 연결 속도 ' + lm[1] + 'Mbps', '1Gbps가 아니에요. 랜선(8가닥 모두 연결된 Cat5e 이상)과 허브 포트를 확인하세요.', '랜 ' + lm[1] + 'Mbps');
  }
  // 전원 관리: 고성능·최고의 성능(복제본이나 영문 이름 포함)은 정상, 절전·균형은 경고, 그 밖의 사용자 지정 계획은 참고
  var pwGood = /고성능|최고|high performance|ultimate/i, pwBad = /절전|균형|power saver|balanced/i;
  // 듀얼 CCD X3D 는 AMD 칩셋 드라이버의 코어 파킹(게임을 캐시 많은 코어로)이 '균형 조정'에서만 동작 → 균형이 정상, 고성능이면 오히려 손해
  var dualX3d = /(7900|7950|9900|9950)X3D/i.test(nat.cpu || '');
  if (dualX3d && nat.power && /균형|balanced/i.test(nat.power)) { /* 정상 */ }
  else if (dualX3d && nat.power && pwGood.test(nat.power)) add('power', 'info', '전원 관리 ' + nat.power + ' — 이 CPU(듀얼 CCD X3D)는 균형 조정 권장', 'AMD 칩셋 드라이버의 코어 파킹이 균형 조정에서 게임을 3D V-Cache 코어로 보내요. 고성능이면 이 기능이 꺼져 게임 프레임이 떨어질 수 있어요. AMD 칩셋 드라이버 설치·Xbox Game Bar 최신 버전도 확인하세요.', '전원(X3D)');
  else if (nat.power && pwBad.test(nat.power)) add('power', 'warn', '전원 관리 옵션: ' + nat.power, '제어판 → 전원 옵션 → 고성능을 고르세요. 명령 프롬프트: powercfg /setactive SCHEME_MIN', '전원 ' + nat.power);
  else if (nat.power && !pwGood.test(nat.power)) add('power', 'info', '사용자 지정 전원 관리: ' + nat.power, '매장 관리 프로그램이 만든 전원 계획일 수 있어요. 제어판 → 전원 옵션에서 고성능 계열인지 확인하세요(최소 프로세서 상태 100%).', '전원 ' + nat.power);
  if (nat.os === 'win11' && /꺼짐/.test(nat.secureBoot || '')) add('sb', 'bad', '보안 부팅 꺼짐 — 롤·발로란트 실행 불가(VAN9003)', nat.diskless ? '노하드 PC는 바로 CSM을 끄면 네트워크 부팅(PXE)이 안 될 수 있어요. 먼저 노하드 업체에 UEFI·보안 부팅 지원(서버 이미지·부팅 설정)을 확인한 뒤, BIOS → Boot → CSM 끄기·Secure Boot 켜기를 하세요.' : 'BIOS(부팅 때 Del/F2) → Boot → Secure Boot 켜기. CSM이 켜져 있으면 끄고 UEFI 모드로 바꿔야 해요.', '보안 부팅 꺼짐');
  if (nat.os === 'win11' && /없음|\b1\.2\b/.test(nat.tpm || '')) add('tpm', 'bad', (/1\.2/.test(nat.tpm) ? 'TPM 1.2 — 롤·발로란트는 TPM 2.0 필요(VAN9001)' : 'TPM 2.0 없음/꺼짐 — 롤·발로란트 실행 불가(VAN9001)'), 'BIOS에서 인텔은 PTT, AMD는 fTPM을 켜세요(켜면 TPM 2.0으로 잡혀요). 메인보드에 단 TPM 1.2 모듈이 있으면 빼거나 BIOS에서 펌웨어 TPM으로 바꾸세요.', 'TPM ' + (/1\.2/.test(nat.tpm) ? '1.2' : '꺼짐'));
  if (nat.osBuild && nat.osBuild < 19041) add('build', 'bad', 'Windows 10 빌드 ' + nat.osBuild + ' — 롤·발로란트 실행 불가(VAN 9004)', '윈도우 업데이트로 최신 버전(22H2 이상)으로 올리세요.', '윈도우 구버전');
  if (nat.os === 'win10-32') add('os32', 'bad', '32비트 윈도우', '인기 게임은 모두 64비트 전용이에요. 64비트 윈도우를 새로 설치해야 해요.', '32비트 윈도우');
  if (nat.cpu && nat.board && /i[579]-1[234]\d{3}f?\b/i.test(nat.cpu) && !/i[579]-1[234]\d{3}kf?\b/i.test(nat.cpu) && /\b[bh][67]\d0/i.test(nat.board)) add('pl1', 'info', 'K 없는 인텔 CPU + ' + nat.board.replace(/^.*?\b([BH][67]\d0)/i, '$1') + ' 보드: 장기 전력(PL1)이 65W로 묶였을 수 있어요', 'HWiNFO의 "CPU 전력 제한 PL1"이 65W면 BIOS(ASUS: Ai Tweaker → Internal CPU Power Management → Long Duration Package Power Limit)에서 쿨러에 맞게 95~150W로 올리세요. 실전 테스트의 "CPU 클럭 저하"로도 확인할 수 있어요.', 'PL1 65W 의심');
  // XMP 가 막힌 인텔 칩셋 보드는 켤 수 없으므로 경고 대신 참고 (예전 점검 프로그램 결과도 보드 이름으로 거름)
  var xmpLocked = nat.ramXmpLocked || (nat.ramXmpOff && /\b(H310|B360|B365|H370|H410|B460|H470|H510|H610)M?\b/i.test(nat.board || ''));
  if (xmpLocked) add('xmplock', 'info', '램이 기본 속도로 동작 (' + (nat.board || '').replace(/^.*?\b(H310|B360|B365|H370|H410|B460|H470|H510|H610)M?\b.*$/i, '$1') + ' 보드는 XMP 미지원)', '이 칩셋은 메모리 오버클럭을 지원하지 않아 정상이에요. 더 빠른 램 속도가 필요하면 B·Z 계열 보드가 필요해요.', '램 기본 속도');
  else if (nat.ramXmpOff) add('xmp', 'warn', '램이 정격 속도보다 느리게 동작 (XMP/EXPO 꺼짐 의심)', 'BIOS에서 XMP(인텔)/EXPO(AMD) 프로필을 켜면 CPU 병목 게임(롤·발로란트·서든)의 프레임이 올라요.', 'XMP 꺼짐');
  // DDR5 기본 속도(4800 이하)인데 그래픽이 강하면 CPU 병목 게임(배그 교전·롤·발로란트)에서 램 속도가 1% 최저 프레임을 깎음
  else if (nat.ramSpeed >= 4000 && nat.ramSpeed <= 4800 && sp.gpu && sp.gpu.score >= 20000) add('ram48', 'info', '램이 DDR5-' + nat.ramSpeed + '(기본 속도)로 동작', '그래픽이 강한 PC는 교전처럼 CPU 부담이 큰 장면에서 램 속도가 1% 최저 프레임을 깎아요. 램이 6000 지원이면 BIOS에서 XMP를 켜고, 4800 램이면 DDR5-6000 CL30~32로 바꾸는 걸 검토하세요.', 'DDR5 기본 속도');
  if (nat.rebootPending) add('reboot', nat.diskless ? 'info' : 'warn', '재부팅 대기 중인 업데이트가 있음', nat.diskless ? '노하드 PC는 재부팅하면 서버 이미지로 돌아가 이 표시가 계속 남을 수 있어요. 업데이트는 서버 이미지(수퍼 PC)에서 적용·재부팅하세요.' : '영업 전 재부팅하세요. 게임 중 업데이트 재시작을 막을 수 있어요.', '재부팅 필요');
  var now = Date.now();
  // 드라이버 날짜는 실제로 게임에 쓰는 주 그래픽(점수가 가장 높은 실물 그래픽)만 봄 — 안 쓰는 내장 그래픽 드라이버는 무시
  var mainG = (nat.gpus || []).filter(function (g) { return !g.virtual; }).map(function (g) { return { g: g, m: matchGpu(g.name) }; }).sort(function (a, b) { return ((b.m && b.m.score) || 0) - ((a.m && a.m.score) || 0); })[0];
  if (mainG && mainG.g.driverDate) { var age = (now - Date.parse(mainG.g.driverDate)) / 864e5; if (age > 365) add('drv', 'warn', '그래픽 드라이버가 오래됨 (' + mainG.g.driverDate + ')', '최신 게임 패치는 새 드라이버를 기준으로 맞춰요. NVIDIA 앱/AMD Adrenalin으로 업데이트하세요.', '드라이버 오래됨'); }
  var temp = nat.gpuLive ? nat.gpuLive.tempC : null;
  if (temp != null && temp >= 85) add('hot', 'bad', '그래픽카드 온도 ' + temp + '°C', '먼지 청소, 케이스 팬 동작, 그래픽카드 팬을 확인하세요. 계속 높으면 서멀 그리스를 다시 바르세요.', 'GPU 과열');
  // 노하드 PC의 C:·D: 는 서버 이미지·공유 게임 디스크라 좌석에서 고칠 수 없음 → 참고로, 서버에서 정리하라고 안내
  (nat.disks || []).forEach(function (d) { if (d.size && d.free != null && d.free / d.size < 0.1) add('disk', nat.diskless ? 'info' : 'warn', d.name + ' 드라이브 여유 공간 ' + d.free + 'GB (' + Math.round(d.free / d.size * 100) + '%)', (nat.diskless ? '노하드 PC의 드라이브는 서버 이미지·게임 디스크예요. 좌석에서 지우지 말고 노하드 서버에서 정리·용량을 늘리세요. ' : '') + '게임 패치가 실패할 수 있어요. 필요 없는 파일과 게임을 정리하세요.', '디스크 부족'); });
  if (nat.memUsedPct >= 85) add('mem', 'warn', '메모리 사용량 ' + nat.memUsedPct + '% (점검 시점)', '백그라운드 프로그램을 확인하세요. 게임 중 끊김의 원인이 돼요.' + (nat.topProcs && nat.topProcs.length ? ' CPU를 많이 쓰는 프로그램: ' + nat.topProcs.slice(0, 3).map(function (t) { return t.name; }).join(', ') : ''), '메모리 부족');
  if (nat.topProcs && nat.topProcs.length && nat.topProcs[0].pct >= 25) add('bgcpu', 'warn', '백그라운드 프로그램이 CPU를 많이 씀: ' + nat.topProcs[0].name + ' ' + Math.round(nat.topProcs[0].pct) + '%', '모르는 프로그램이면 채굴·광고 프로그램일 수 있어요. 작업 관리자에서 확인하고 이미지에서 지우세요.', '백그라운드 CPU');
  if (/켜짐/.test(nat.hvci || '')) add('hvci', 'info', '메모리 무결성(HVCI) 켜짐', '보안 기능이지만 게임 성능이 몇 % 떨어질 수 있어요. Windows 보안 → 장치 보안 → 코어 격리에서 바꿀 수 있어요(발로란트 등은 꺼도 실행돼요).', 'HVCI 켜짐');
  if (nat.diskless) add('dl', 'info', '노하드(디스크리스) 환경' + (nat.disklessWhy ? ': ' + nat.disklessWhy : ''), '재부팅하면 좌석의 기록이 지워져요. 결과는 공유 폴더(-Share)로 모으세요. 설정 변경(전원·주사율 등)은 서버 이미지에 해야 유지돼요.', '노하드');
  (nat.physDisks || []).forEach(function (d) { if (d.health && !/^(healthy|ok|unknown|정상)$/i.test(String(d.health).trim())) add('diskh', 'bad', '디스크 상태 이상: ' + (d.name || '') + ' (' + d.health + ')', '곧 고장 날 수 있어요. 데이터를 백업하고 교체를 준비하세요.', '디스크 이상'); });
  if (nat.mouseAccel) add('accel', 'info', '포인터 정확도 향상(마우스 가속) 켜짐', '제어판 → 마우스 → 포인터 옵션 → "포인터 정확도 향상" 끄기 (FPS 게임 조준이 일정해져요).', '마우스 가속');
  errProblems(nat.errs, add);
  // 사양 부족 게임
  var fails = GAMES.filter(function (g) { return judge(g, sp, st.opt || S.opt).level === 'fail'; }).map(function (g) { return g.short || g.name; });
  if (fails.length) add('spec', 'warn', '사양 부족: ' + fails.join(', '), '게임 판정의 "부족" 부품(그래픽/CPU/RAM)부터 업그레이드하세요.', '사양 부족 ' + fails.length + '개');
  var ord = { bad: 0, warn: 1, info: 2 };
  return p.sort(function (a, b) { return ord[a.lv] - ord[b.lv]; });
}
function renderSummary() {
  var sp = spec();
  if (!S.det.at) { $('#summary').innerHTML = ''; return; }
  var tgt = targetFps(S.opt);
  var games = GAMES.map(function (g) { var j = judge(g, sp, S.opt); return { g: g, j: j }; });
  var cnt = { rec: 0, min: 0, fail: 0 };
  games.forEach(function (x) { var l = x.j.level === 'block' ? 'fail' : x.j.level; if (cnt[l] != null) cnt[l]++; });
  var pr = problems();
  var html = '<div class="card stack"><div class="row between"><div class="h2">점검 결과' + (S.seat ? ' · ' + esc(S.seat) + '번 좌석' : '') + '</div><div class="row"><button class="btn sm" data-goto="games" type="button">게임별 자세히</button><button class="btn sm" id="sumSave" type="button">매장 현황에 넣기</button></div></div>' +
    '<div class="row sumrow"><div class="stat"><b>' + esc(sp.gpu ? sp.gpu.name : '그래픽 모름') + '</b><span>그래픽 · ' + esc(sp.src.gpu || '') + '</span></div>' +
    '<div class="stat"><b>' + esc(sp.cpu ? sp.cpu.name : 'CPU 모름') + '</b><span>CPU · ' + esc(sp.src.cpu || '내 사양 탭에서 고르기') + '</span></div>' +
    '<div class="stat"><b>' + (sp.ram ? sp.ram + 'GB' : sp.ramAtLeast ? sp.ramAtLeast + 'GB+' : '-') + '</b><span>RAM</span></div>' +
    '<div class="stat"><b>' + (sp.hz ? sp.hz + 'Hz' : '-') + '</b><span>모니터</span></div></div>' +
    '<div class="row"><span class="pill ok">권장 충족 ' + cnt.rec + '개</span><span class="pill warn">최소만 ' + cnt.min + '개</span><span class="pill bad">부족·실행 불가 ' + cnt.fail + '개</span></div>' +
    (pr.length ? '<div class="stack">' + pr.map(function (p) { return '<div class="' + (p.lv === 'bad' ? 'badbox' : p.lv === 'warn' ? 'warnbox' : 'note') + '">' + esc(p.t) + (p.fix ? '<div class="small" style="font-weight:500;margin-top:2px">' + esc(p.fix) + '</div>' : '') + '</div>'; }).join('') + '</div>' : '<div class="okbox">눈에 띄는 문제가 없어요.</div>') +
    '<div class="tblwrap"><table><thead><tr><th>게임</th><th>판정</th><th>실측 fps (같은 부품 실전 테스트)</th></tr></thead><tbody>' +
    games.map(function (x) { var lv = levelOf(x.g, x.j); return '<tr><td>' + x.g.rank + '. ' + esc(x.g.name) + '</td><td><span class="pill ' + lv[0] + '">' + lv[1] + '</span></td><td class="num">' + fpsCell(x.g.id, sp, tgt) + '</td></tr>'; }).join('') +
    '</tbody></table></div>' +
    (function () { var cl = chkState(S.dev, S.native), ok = cl.filter(function (x) { return x.st === 'ok'; }).length; return '<div class="note"><b>다음 단계: 장비 체크리스트 ' + ok + '/' + cl.length + '</b> — 모니터 화면·헤드셋 좌우·마우스·키보드는 <a href="#dev" data-goto="dev">장비 테스트</a>에서 눌러 확인하세요. ' + (S.native ? '윈도우 점검 프로그램 결과(' + esc(S.native.time || '') + ')도 반영했어요.' : '게이트웨이·외부 핑과 보안 부팅·TPM은 <a href="#spec" data-goto="spec">윈도우 점검 프로그램</a>이 필요해요.') + '</div>'; })() + '</div>';
  $('#summary').innerHTML = html;
  $('#sumSave').addEventListener('click', function () { $('#shopAddThis').click(); });
}

/* ---------------- 문제 해결 안내 ---------------- */
// 문제 해결 검색: 게임 영어 이름·줄임말, 일상 표현(안켜짐·튕김·소리 안나요) → 같은 뜻 낱말로 넓혀 찾고, 제목에 맞을수록 위로
var FIX_GAMES = [['배그', '배틀그라운드', 'pubg', 'battleground', 'battlegrounds'], ['롤', '리그 오브 레전드', '리그오브레전드', 'lol', 'league'], ['발로란트', '발로', 'valorant', 'val'], ['오버워치', '옵치', 'overwatch', 'ow', 'ow2'], ['서든', '서든어택', 'sudden', 'suddenattack'], ['메이플', '메이플스토리', 'maple', 'maplestory'], ['fc 온라인', 'fc온라인', 'fc', '피파', 'fifa'], ['로스트아크', '로아', 'lostark', 'lost ark'], ['로블록스', '로블', 'roblox'], ['리니지', 'lineage']];
var FIX_SYN = [
  [['안켜짐', '안켜져요', '안켜져', '안켜요', '안 켜짐', '실행안됨', '실행 안됨', '안열림', '안 열림', '시작안됨', '안됨', '안돼요', '안돼'], ['실행', '시작', '안 됨', '안됨', '오류']],
  [['튕김', '튕겨요', '튕겨', '팅김', '팅겨요', '꺼져요', '꺼짐', '크래시', 'crash', '강종', '강제종료'], ['꺼짐', '재부팅', '블루스크린', '다운', '튕']],
  [['소리', '사운드', 'sound', '음성'], ['소리', '헤드셋', '들림', '마이크', '발소리']],
  [['안나요', '안나와요', '안나옴', '안남', '안들려요', '안들림', '안 들림'], ['안들림', '안 들림', '안됨', '인식']],
  [['렉', '랙', 'lag', '버벅', '버벅임', '버벅여요', '끊겨요', '끊김', '뚝뚝'], ['렉', '버벅', '끊김', '핑', '프레임']],
  [['프레임', '프레임드랍', 'fps', '프레임 드랍', '드랍'], ['프레임', 'fps']],
  [['핑', 'ping', '인터넷', '와이파이', '랜', '패킷'], ['핑', '인터넷', '렉', '패킷']],
  [['키보드', '키', '자판'], ['키', '키보드']],
  [['블스', '블루스크린', 'bsod', '재부팅'], ['블루스크린', '재부팅']],
  [['모니터', '화면', '주사율', 'hz'], ['모니터', '화면', '주사율', 'hz']]
];
function fixSearch(q) {
  q = String(q || '').trim().toLowerCase().replace(/\s+/g, ' ');
  var words = q ? q.split(' ').filter(Boolean) : [];
  // 붙여 쓴 표현('소리안나요')도 통째로 한 번 더 봄
  if (words.length > 1) { var joined = words.join(''); FIX_SYN.forEach(function (g) { if (g[0].indexOf(joined) >= 0) words = [joined]; }); }
  var alts = words.map(function (w) {
    var game = FIX_GAMES.filter(function (g) { return g.indexOf(w) >= 0; })[0];
    if (game) return { game: true, list: game.filter(function (x) { return ['ow', 'ow2', 'val'].indexOf(x) < 0; }) }; // 짧은 영문 줄임말은 다른 낱말 속(windows 등)에 섞여 잘못 맞음
    var syn = FIX_SYN.filter(function (g) { return g[0].indexOf(w) >= 0; })[0];
    return { list: syn ? [w].concat(syn[1]) : [w] };
  });
  var scored = (window.FIXES || []).map(function (f) {
    var title = (f.t + ' ' + f.k).toLowerCase(), hay = (f.k + ' ' + f.t + ' ' + f.g + ' ' + f.steps.join(' ')).toLowerCase(), hayNs = hay.replace(/[\s-]/g, ''); // 'VAN81'·'van-81' 도 'VAN -81' 에 맞게 띄어쓰기·하이픈 무시
    var score = 0;
    var all = alts.every(function (a) {
      var hit = a.list.some(function (x) { return hay.indexOf(x) >= 0 || hayNs.indexOf(x.replace(/[\s-]/g, '')) >= 0; });
      if (a.game && !hit && /모든/.test(f.g)) { score += 1; return true; } // '배그 프레임' → 모든 게임 공통 항목도
      if (!hit) return false;
      score += a.list.some(function (x) { return title.indexOf(x) >= 0 || title.replace(/\s/g, '').indexOf(x.replace(/\s/g, '')) >= 0; }) ? 3 : 1;
      if (title.indexOf(a.list[0]) >= 0) score += 2; // 입력한 말 그대로 제목에 있으면 더 위로
      return true;
    });
    return all ? { f: f, s: score } : null;
  }).filter(Boolean);
  if (words.length) scored.sort(function (a, b) { return b.s - a.s; });
  return scored.map(function (x) { return x.f; });
}
function renderFixes() {
  var q = ($('#fixSearch').value || '').trim().toLowerCase().replace(/\s+/g, ' ');
  var list = fixSearch(q);
  $('#fixList').innerHTML = list.length ? list.map(function (f) {
    return '<article class="card stack"><div class="row between"><div class="h3">' + esc(f.t) + '</div>' + (f.conf === 'high' ? '' : '<span class="pill" title="공식 문서로 확인하지 못한 일반적인 조치">경향</span>') + '</div><div class="xs muted">' + esc(f.g) + '</div><ol class="fixlist">' + f.steps.map(function (s) { return '<li class="small">' + esc(s) + '</li>'; }).join('') + '</ol></article>';
  }).join('') : '<div class="card muted">찾는 내용이 없어요. 다른 말로 찾아보세요.</div>';
}
$('#fixSearch').addEventListener('input', renderFixes);

/* ---------------- 좌석 장비 체크리스트 ---------------- */
// 게임에 꼭 필요한 키(이게 안 눌리면 바로 불만이 나옴)
var ESS_KEYS = ['Escape', 'Tab', 'CapsLock', 'ShiftLeft', 'ControlLeft', 'AltLeft', 'Space', 'Enter', 'Backspace', 'KeyQ', 'KeyW', 'KeyE', 'KeyR', 'KeyT', 'KeyA', 'KeyS', 'KeyD', 'KeyF', 'KeyG', 'KeyZ', 'KeyX', 'KeyC', 'KeyV', 'KeyB', 'Digit1', 'Digit2', 'Digit3', 'Digit4', 'Digit5', 'F1', 'ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight'];
var KEY_NAME = function (c) { return c.replace(/^Key|^Digit/, '').replace('ShiftLeft', '왼Shift').replace('ControlLeft', '왼Ctrl').replace('AltLeft', '왼Alt').replace('Arrow', '방향').replace('Escape', 'Esc'); };
// 항목: auto(st)는 'ok'|'bad'|null(아직 모름) 과 설명을 돌려줌. manual 항목은 사람이 누름.
var CHK = [
  { id: 'screen', n: '모니터 화면', d: '불량 화소·얼룩·빛샘', manual: true, tool: 'color' },
  // 주사율: 웹 측정값이 없으면 점검 프로그램 값. 60Hz여도 모니터가 원래 60Hz면 고장이 아님(최대 Hz로 구분), 모르면 직접 확인
  { id: 'hz', n: '모니터 주사율', manual: true, auto: function (d, nat) {
    nat = nat || {}; var hz = d.hz || nat.hz || null, mx = monMaxHz(nat), src = d.hz ? '' : ' (점검 프로그램)';
    if (monOnIgpu(nat)) return ['bad', '메인보드(내장 그래픽) 단자에 연결됨'];
    if (!hz) return [null, '주사율 측정 필요'];
    if (hz > 61) return mx && mx >= hz + 10 ? ['bad', hz + 'Hz로 설정 (모니터는 ' + mx + 'Hz 지원)' + src] : ['ok', hz + 'Hz' + src];
    if (mx && mx > 61) return ['bad', hz + 'Hz로 동작 (모니터는 ' + mx + 'Hz 지원)'];
    if (mx) return ['ok', hz + 'Hz 모니터 (원래 60Hz)'];
    return [null, hz + 'Hz — 모니터가 원래 60Hz면 정상, 직접 확인'];
  } },
  { id: 'audL', n: '헤드셋 왼쪽 소리', manual: true, tool: 'L' },
  { id: 'audR', n: '헤드셋 오른쪽 소리', manual: true, tool: 'R' },
  { id: 'mic', n: '마이크', manual: true, auto: function (d) { return d.mic === 'ok' ? ['ok', '소리 감지됨'] : d.mic === 'none' ? ['bad', '연결 안 됨/권한 없음'] : d.mic === 'low' ? [null, '소리가 작음: 말해 보세요'] : [null, '마이크 켜기로 확인']; } },
  { id: 'mbtn', n: '마우스 버튼', manual: true, auto: function (d) { var c = d.mBtns || []; if (d.chatter) return ['bad', '채터링 ' + d.chatter + '회']; var miss = ['왼쪽', '가운데', '오른쪽'].filter(function (x, i) { return !(c[i] > 0); }); return miss.length ? [null, '안 누른 버튼: ' + miss.join(', ')] : ['ok', '왼쪽·가운데·오른쪽 확인' + (c[3] > 0 || c[4] > 0 ? ' + 옆 버튼' : '')]; } },
  { id: 'wheel', n: '마우스 휠 굴리기', manual: true, auto: function (d) { return d.wheel ? ['ok', '위·아래 확인'] : [null, '마우스 영역에서 휠을 굴려 보세요']; } },
  { id: 'poll', n: '마우스 폴링레이트', auto: function (d) { return d.pollMax ? [d.pollMax >= 200 ? 'ok' : 'bad', '최고 ' + d.pollMax + 'Hz'] : [null, '마우스 영역에서 빠르게 움직이기']; } },
  { id: 'keys', n: '게임 필수 키 ' + ESS_KEYS.length + '개', manual: true, auto: function (d) { if (d.kbChat) return ['bad', '채터링 의심 ' + d.kbChat + '회']; var m = d.kbMissing; if (!m) return [null, '키보드 그림을 누르고 키를 눌러 보세요']; return m.length ? [null, '남은 키: ' + m.slice(0, 8).map(KEY_NAME).join(' ') + (m.length > 8 ? ' 외 ' + (m.length - 8) + '개' : '')] : ['ok', '모두 입력됨']; } }
];
// 주 모니터가 메인보드(내장 그래픽) 단자에 연결됐는지 (점검 프로그램 판정, 또는 디스플레이 어댑터 이름 + 외장 그래픽 유무로)
// 게이트웨이 핑(점검 프로그램 20회) 판정: 'dead' 응답 없음 | 'bad' 손실 2/20 이상 또는 중간값 3ms 초과 | 'warn' 손실 1번·가끔 튐 | 'ok'
// (공유기·스위치는 자기 앞으로 온 핑에 늦게·가끔 안 답하기도 해서 한두 번은 고장으로 보지 않음. 예전 결과엔 중간값이 없어 최소값으로 튐 여부 추정)
function gwGrade(p) {
  if (!p || !p.recv) return 'dead';
  var base = p.med != null ? p.med : (p.min != null && p.min <= 2 && p.avg <= 6 ? Math.min(p.avg, 3) : p.avg);
  if (p.loss >= 10 || base > 3) return 'bad';
  if (p.loss > 0 || p.avg > 3) return 'warn';
  return 'ok';
}
// NVIDIA 드라이버: 윈도우가 보여 주는 32.0.15.6603 의 뒤 두 칸을 이어 끝 5자리 → 566.03 (NVIDIA 앱·홈페이지에 나오는 번호)
function drvText(g) {
  var v = String((g && g.driver) || ''), m = v.match(/^\d+\.\d+\.(\d+)\.(\d+)$/);
  if (!m || !/nvidia/i.test((g && g.name) || '')) return v;
  var d = (m[1] + ('0000' + m[2]).slice(-4)).slice(-5);
  return d.slice(0, 3) + '.' + d.slice(3) + ' (' + v + ')';
}
function monOnIgpu(nat) {
  if (!nat) return false; if (nat.monitorOnIgpu) return true;
  var p = (nat.displays || []).filter(function (x) { return x.primary; })[0];
  // 노트북 내장 화면(eDP 등)은 원래 내장 그래픽에 붙어 있어 정상 → 판정하지 않음
  if (!p || !p.adapter || p.internal) return false;
  // 'Radeon RX Vega 11 Graphics'(라이젠 APU 내장)는 외장 그래픽이 아님
  var dg = (nat.gpus || []).some(function (g) { return /nvidia|radeon rx|radeon pro|arc\(tm\) [ab]|intel\(r\) arc/i.test(g.name || '') && !/virtual|parsec|basic|remote|vega \d+ graphics/i.test(g.name || ''); });
  return dg && /intel\(r\) (uhd|hd|iris)|intel\(r\) graphics|radeon\(tm\)( rx)? vega|radeon (rx )?vega \d+ graphics|radeon\(tm\) graphics/i.test(p.adapter) && !/arc/i.test(p.adapter);
}
function monMaxHz(nat) { if (!nat) return null; if (nat.monitorMaxHz) return nat.monitorMaxHz; var p = (nat.displays || []).filter(function (x) { return x.primary; })[0] || (nat.displays || [])[0]; return (p && p.maxHz) || null; }
function chkState(d, nat) {
  var chk = d.chk || {};
  return CHK.map(function (c) {
    var a = c.auto ? c.auto(d, nat) : [null, c.d || ''];
    var st = chk[c.id] || a[0];
    return { c: c, st: st, desc: chk[c.id] ? (chk[c.id] === 'ok' ? '직접 확인: 정상' : '직접 확인: 불량') + (a[1] && c.auto ? ' · ' + a[1] : '') : a[1] };
  });
}
var lastChkHtml = '';
function renderChk() {
  var d = S.dev, list = chkState(d, S.native);
  var html = list.map(function (x) {
    var c = x.c, man = (d.chk || {})[c.id];
    var tool = c.tool === 'color' ? '<button class="btn sm" type="button" data-color-test>화면 색 검사</button>' : c.tool ? '<button class="btn sm" type="button" data-tone="' + (c.tool === 'L' ? '-1' : '1') + '">소리 내기</button>' : '';
    var pill = x.st === 'ok' ? '<span class="pill ok">정상</span>' : x.st === 'bad' ? '<span class="pill bad">불량</span>' : '<span class="pill">확인 전</span>';
    return '<div class="ci"><div><div class="cn">' + esc(c.n) + ' ' + pill + '</div><div class="cd">' + esc(x.desc || '') + '</div></div><div class="ca">' + tool +
      (c.manual ? '<button class="btn sm' + (man === 'ok' ? ' sel-ok' : '') + '" type="button" data-chk="' + c.id + '" data-v="ok" aria-pressed="' + (man === 'ok') + '">정상</button><button class="btn sm' + (man === 'bad' ? ' sel-bad' : '') + '" type="button" data-chk="' + c.id + '" data-v="bad" aria-pressed="' + (man === 'bad') + '">불량</button>' : '') + '</div></div>';
  }).join('');
  if (html !== lastChkHtml) {
    // 다시 그려도 키보드 초점이 방금 누른 버튼에 남게(버튼 순서는 그대로)
    var cl = $('#chkList'), fi = Array.prototype.indexOf.call(cl.querySelectorAll('button'), document.activeElement);
    lastChkHtml = html; cl.innerHTML = html;
    if (fi >= 0) { var nb = cl.querySelectorAll('button')[fi]; if (nb) nb.focus(); }
  }
  var ok = list.filter(function (x) { return x.st === 'ok'; }).length, bad = list.filter(function (x) { return x.st === 'bad'; }).length;
  var sum = $('#chkSum'), txt = ok + '/' + list.length + ' 정상' + (bad ? ' · 불량 ' + bad : ''), cls = 'pill ' + (bad ? 'bad' : ok === list.length ? 'ok' : '');
  if (sum.textContent !== txt) sum.textContent = txt;
  if (sum.className !== cls) sum.className = cls;
  if (document.activeElement !== $('#chkNote')) $('#chkNote').value = d.note || '';
}
$('#chkList').addEventListener('click', function (e) {
  var b = e.target.closest('[data-chk]');
  if (b) { S.dev.chk = S.dev.chk || {}; var id = b.dataset.chk; S.dev.chk[id] = S.dev.chk[id] === b.dataset.v ? undefined : b.dataset.v; if (!S.dev.chk[id]) delete S.dev.chk[id]; save(); renderChk(); return; }
  if (e.target.closest('[data-color-test]')) colorTest();
});
$('#chkNote').addEventListener('input', function () { S.dev.note = this.value.trim().slice(0, 120); save(); });
// 장비 테스트 값이 바뀌면 체크리스트도 갱신(내용이 같으면 화면을 건드리지 않아 클릭·포커스가 유지됨)
setInterval(function () { if (!$('[data-panel="dev"]').hidden) renderChk(); }, 500);

/* 화면 색 검사: 전체 화면 단색 → 불량 화소·빛샘 확인 */
function colorTest() {
  var el = $('#colorTest'), hint = $('#colorHint');
  var colors = ['#000000', '#FFFFFF', '#FF0000', '#00FF00', '#0000FF', '#808080'], i = 0;
  el.hidden = false; el.style.background = colors[0]; hint.hidden = false; el.focus();
  if (el.requestFullscreen) el.requestFullscreen().catch(function () {});
  var t = setTimeout(function () { hint.hidden = true; }, 2500);
  function next() { i++; hint.hidden = true; if (i >= colors.length) return end(); el.style.background = colors[i]; }
  function fc() { if (!document.fullscreenElement && !el.hidden) end(); }
  function end() {
    clearTimeout(t); el.hidden = true; el.removeEventListener('click', next); document.removeEventListener('keydown', key, true); document.removeEventListener('fullscreenchange', fc);
    var opener = $('[data-color-test]'); if (opener) opener.focus();
    if (document.fullscreenElement && document.exitFullscreen) document.exitFullscreen().catch(function () {});
    toast('화면에 이상이 있었으면 "불량", 없었으면 "정상"을 눌러 주세요');
  }
  function key(e) { if (el.hidden) return; e.preventDefault(); e.stopPropagation(); if (e.key === 'Escape') end(); else if (e.key === ' ' || e.key === 'Enter' || e.key === 'ArrowRight') next(); }
  el.addEventListener('click', next); document.addEventListener('keydown', key, true);
  document.addEventListener('fullscreenchange', fc);
}

/* ---------------- 좌석 결과 코드·매장 현황 ---------------- */
function seatPill() { $('#seatPill').textContent = S.seat ? S.seat + '번 좌석' : '좌석 미지정'; $('#seatIn').value = S.seat || ''; }
function b64enc(obj) { var bytes = new TextEncoder().encode(JSON.stringify(obj)), bin = ''; for (var i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]); return btoa(bin); }
// 결과 코드 다음 줄에 적은 좌석 번호(13번 등)나 끝에 붙은 글자가 있어도 읽히게: 공백으로 나뉜 조각을 끝에서부터 하나씩 빼며 다시 풀어 봄
function decodeLoose(s) {
  var parts = String(s).trim().split(/\s+/);
  for (var k = parts.length; k >= 1; k--) {
    var c = parts.slice(0, k).join('');
    try { return b64dec(c); } catch (e) {}
    var pad = c.match(/^[A-Za-z0-9+/]+=+/); // 끝 '=' 뒤에 바로 붙은 글자(==13 등)는 버림
    if (pad && pad[0] !== c) { try { return b64dec(pad[0]); } catch (e) {} }
  }
  throw new Error('코드가 잘렸거나 다른 글자가 섞였어요. 결과 코드를 처음부터 끝까지 다시 복사해 붙여 넣으세요.');
}
function b64dec(b64) { var bin = atob(b64.replace(/\s+/g, '')), bytes = new Uint8Array(bin.length); for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i); return JSON.parse(new TextDecoder('utf-8').decode(bytes).replace(/^﻿/, '')); }
// 이 좌석에서 브라우저로 잰 결과(PCBANGW1) + 붙여넣은 점검 프로그램 결과(PCBANG1)
function webPayload() {
  var n = S.net;
  return {
    v: 1, seat: S.seat || '', at: Date.now(),
    det: { renderer: S.det.renderer || '', threads: S.det.threads || null, memGB: S.det.memGB || null, win: S.det.win || null, winOld: !!S.det.winOld, osName: S.det.osName || '' },
    manual: S.manual || {},
    bench: { cpuSingle: S.bench.cpuSingle || null, cpuMulti: S.bench.cpuMulti || null, gpu: S.bench.gpu || null },
    dev: { chk: S.dev.chk || {}, note: S.dev.note || '', mBtns: S.dev.mBtns || null, wheel: !!S.dev.wheel, kbMissing: S.dev.kbMissing || null, hz: S.dev.hz || null, measuredHz: !!S.dev.hzInfo, hzAt: (S.dev.hzInfo && S.dev.hzInfo.at) || null, pollMax: S.dev.pollMax || null, pollAvg: S.dev.pollAvg || null, chatter: S.dev.chatter || 0, kbChat: S.dev.kbChat || 0, kbMax: S.dev.kbMax || null, kbKeys: S.dev.kbKeys || null, react: S.dev.react || null, mic: S.dev.mic || null },
    net: n ? { targets: n.targets.map(function (t) { return { name: t.name, med: t.med, min: t.min, jitter: t.jitter, loss: t.loss, cors: !!t.cors }; }), down: n.down } : null
  };
}
function seatCodes() {
  var lines = ['PCBANGW1:' + b64enc(webPayload())];
  if (S.native) lines.push('PCBANG1:' + b64enc(S.native));
  return lines.join('\n');
}
function sanitizeWeb(o) {
  if (!o || typeof o !== 'object') return null;
  var num = function (v) { var n = +v; return v == null || v === '' || !isFinite(n) ? null : n; };
  var str = function (v) { return v == null ? '' : String(v).slice(0, 200); };
  var d = o.det || {}, m = o.manual || {}, b = o.bench || {}, v = o.dev || {}, n = o.net;
  return {
    seat: str(o.seat).slice(0, 20), at: num(o.at) || Date.now(),
    det: { renderer: str(d.renderer), threads: num(d.threads), memGB: num(d.memGB), win: ['win11', 'win10', 'win7'].indexOf(d.win) >= 0 ? d.win : null, winOld: d.winOld === true, osName: str(d.osName), at: 1 },
    manual: { cpu: str(m.cpu), gpu: str(m.gpu), ram: num(m.ram) ? String(num(m.ram)) : '', os: str(m.os) },
    bench: { cpuSingle: num(b.cpuSingle), cpuMulti: num(b.cpuMulti), gpu: num(b.gpu) },
    dev: { chk: (function (c) { var o = {}; if (c && typeof c === 'object') CHK.forEach(function (x) { if (c[x.id] === 'ok' || c[x.id] === 'bad') o[x.id] = c[x.id]; }); return o; })(v.chk), note: str(v.note).slice(0, 120), mBtns: Array.isArray(v.mBtns) ? v.mBtns.slice(0, 5).map(function (n) { return num(n) || 0; }) : null, wheel: v.wheel === true, kbMissing: Array.isArray(v.kbMissing) ? v.kbMissing.filter(function (k) { return ESS_KEYS.indexOf(k) >= 0; }) : null, hz: num(v.hz), hzInfo: (v.measuredHz || (v.hzInfo && v.hzInfo.hz)) ? { hz: num(v.hz), at: num(v.hzAt) || (v.hzInfo && num(v.hzInfo.at)) || null } : null, pollMax: num(v.pollMax), pollAvg: num(v.pollAvg), chatter: num(v.chatter) || 0, kbChat: num(v.kbChat) || 0, kbMax: num(v.kbMax), kbKeys: num(v.kbKeys), react: num(v.react), mic: ['ok', 'low', 'none'].indexOf(v.mic) >= 0 ? v.mic : null },
    net: n && Array.isArray(n.targets) ? { targets: n.targets.slice(0, 20).map(function (t) { return { name: str(t.name), med: num(t.med), min: num(t.min), jitter: num(t.jitter) || 0, loss: num(t.loss) || 0, cors: t.cors === true }; }), down: num(n.down) } : null
  };
}
// 글 안의 모든 결과 코드를 찾아 [{kind, data}]로
function parseCodes(text) {
  var out = [], re = /(PCBANGW?1):([A-Za-z0-9+/=\s]+?)(?=PCBANG|[^A-Za-z0-9+/=\s]|$)/g, m;
  while ((m = re.exec(text))) {
    try {
      var o = decodeLoose(m[2]);
      if (m[1] === 'PCBANG1') { ['gpus', 'pings', 'tcp', 'disks'].forEach(function (k) { if (o[k] && !Array.isArray(o[k])) o[k] = [o[k]]; }); var nat = sanitizeNative(o); if (nat) out.push({ kind: 'native', data: nat }); }
      else { var w = sanitizeWeb(o); if (w) out.push({ kind: 'web', data: w }); }
    } catch (e) { out.push({ kind: 'error', data: e.message }); }
  }
  return out;
}
var STORE_KEY = 'pcbang_store_v1';
var shop = store.get(STORE_KEY, {});
function saveShop() { return saveKey('shop', STORE_KEY, shop); }
function normSeat(v) { v = String(v == null ? '' : v).trim().slice(0, 20); return /^\d+$/.test(v) ? String(parseInt(v, 10)) : v; }
// 매장 현황 줄 키: 좌석 번호가 있으면 'seat:N'(같은 PC 이름만 있는 줄 'pc:이름'은 여기로 합침),
// 좌석 번호 없이 PC 이름만 있으면 그 PC 이름을 가진 기존 줄(좌석 줄 포함)을 찾아 씀 → 한 PC 가 두 줄로 갈라지지 않음
function shopKey(seat, comp) {
  var has = function (k) { return Object.prototype.hasOwnProperty.call(shop, k); };
  if (seat) {
    var k = 'seat:' + seat;
    if (comp && has('pc:' + comp)) shopMerge(k, 'pc:' + comp, seat);
    return k;
  }
  if (!comp) return null;
  var found = null; Object.keys(shop).forEach(function (k) { if (!found && shop[k] && shop[k].computer === comp) found = k; });
  return found || 'pc:' + comp;
}
function shopMerge(dstKey, srcKey, seat) {
  var src = shop[srcKey]; if (!src) return;
  var dst = Object.prototype.hasOwnProperty.call(shop, dstKey) ? shop[dstKey] : { key: dstKey, seat: seat || '', computer: src.computer || '', at: 0 };
  if (src.native && (!dst.native || natTime(src.native) > natTime(dst.native))) dst.native = src.native;
  if (src.web && (!dst.web || (+src.web.at || 0) > (+dst.web.at || 0))) dst.web = src.web;
  var gs = (dst.games || []).concat(src.games || []), seen = {};
  dst.games = gs.filter(function (g) { var id = gtId(g); if (seen[id]) return false; seen[id] = 1; return true; }).sort(gtByTime).slice(-5);
  if (src.history && src.history.length) dst.history = (dst.history || []).concat(src.history).slice(-10);
  dst.computer = dst.computer || src.computer; dst.at = Math.max(dst.at || 0, src.at || 0);
  shop[dstKey] = dst; delete shop[srcKey];
}
function addToShop(items, fileSeat) {
  var errors = 0, keys = {};
  items = items.filter(function (it) { if (it.kind === 'error') { errors++; return false; } return true; });
  var seatOf = function (it) { return normSeat(it.kind === 'web' ? it.data.seat : it.data.seat); };
  // 바로 붙어 있는 웹 결과 + 점검 프로그램 결과(순서 무관)는 같은 좌석으로 묶음. 좌석 번호가 서로 다르면 묶지 않음.
  items.forEach(function (it, i) {
    if (it.pair != null) return;
    var nx = items[i + 1];
    if (nx && nx.pair == null && nx.kind !== it.kind) { var a = seatOf(it), b = seatOf(nx); if (!a || !b || a === b) { it.pair = i + 1; nx.pair = i; } }
  });
  var groups = [];
  items.forEach(function (it, i) { if (it.pair != null && it.pair < i) return; groups.push(it.pair != null ? [it, items[it.pair]] : [it]); });
  groups.forEach(function (g) {
    var w = g.filter(function (x) { return x.kind === 'web'; })[0], n = g.filter(function (x) { return x.kind === 'native'; })[0];
    var seat = (w && seatOf(w)) || (n && seatOf(n)) || '';
    var comp = n && n.data.computer ? String(n.data.computer).trim().toUpperCase().slice(0, 40) : '';
    if (!seat && !comp && fileSeat && /^\d{1,4}$/.test(fileSeat)) seat = normSeat(fileSeat);
    // 좌석·PC 이름이 모두 없으면 측정 시각+부품으로 고정 키(같은 파일을 다시 넣어도 중복 안 됨)
    // 좌석·PC 이름이 모두 없으면 그 PC를 나타내는 바뀌지 않는 값(브라우저가 본 그래픽·스레드·메모리)으로 키를 만듦 → 같은 PC를 다시 넣어도 줄이 늘지 않음
    var fp = w ? [w.data.det && w.data.det.renderer, w.data.det && w.data.det.threads, w.data.det && w.data.det.memGB].map(function (x) { return x == null ? '' : String(x); }).join('|') : String(n && n.data.cpu || '') + '|' + String(n && n.data.time || '');
    var key = shopKey(seat, comp) || 'x:' + fp.slice(0, 120);
    var e = Object.prototype.hasOwnProperty.call(shop, key) ? shop[key] : { key: key, seat: seat, computer: '', at: 0 };
    if (n) {
      // 측정 시각으로 비교: 더 오래된 결과를 나중에 넣어도 최신 결과를 덮지 않고, 이력 방향(이전 → 이후)이 뒤집히지 않게
      var tNew = natTime(n.data), tCur = e.native ? natTime(e.native) : 0;
      var addHist = function (from, to) { var ch = diffNative(from, to); if (!ch.length) return; var hh = (e.history || []).filter(function (x) { return !(x.from === (from.time || '') && x.at === (to.time || '')); }); hh.push({ at: to.time || '', from: from.time || '', ch: ch }); hh.sort(function (x, y) { return (Date.parse(String(x.at).replace(' ', 'T')) || 0) - (Date.parse(String(y.at).replace(' ', 'T')) || 0); }); e.history = hh.slice(-10); };
      if (!e.native || !(tNew && tCur && tNew < tCur)) {
        if (e.native && e.native.time !== n.data.time) addHist(e.native, n.data);
        e.native = n.data; e.computer = comp || e.computer;
      } else if (e.native.time !== n.data.time && !(e.history || []).length) addHist(n.data, e.native); // 오래된 결과: 저장은 안 하고, 이력이 비어 있을 때만 '그때 → 지금' 변화 기록
    }
    if (w) e.web = w.data;
    e.seat = e.seat || seat;
    var t = Math.max(w ? +w.data.at || 0 : 0, n ? Date.parse(String(n.data.time || '').replace(' ', 'T')) || 0 : 0);
    e.at = Math.max(e.at || 0, t || Date.now());
    shop[key] = e; keys[key] = 1;
  });
  saveShop();
  return { added: Object.keys(keys).length, errors: errors };
}
function natTime(n) { return Date.parse(String((n && n.time) || '').replace(' ', 'T')) || 0; }
// 같은 좌석의 이전 점검과 비교해 바뀐 것 (드라이버·윈도우·주사율·전원·램·부품)
function diffNative(a, b) {
  var out = [];
  var cmp = function (label, x, y) { x = x == null ? '' : String(x); y = y == null ? '' : String(y); if (x !== y && (x || y)) out.push(label + ': ' + (x || '없음') + ' → ' + (y || '없음')); };
  cmp('CPU', a.cpu, b.cpu);
  cmp('그래픽', (a.gpus || []).map(function (g) { return g.name; }).join(', '), (b.gpus || []).map(function (g) { return g.name; }).join(', '));
  cmp('그래픽 드라이버', (a.gpus || [])[0] && drvText(a.gpus[0]), (b.gpus || [])[0] && drvText(b.gpus[0]));
  cmp('RAM(GB)', a.ramGB, b.ramGB); cmp('램 속도', a.ramSpeed, b.ramSpeed);
  cmp('윈도우 빌드', a.osBuild, b.osBuild); cmp('주사율(Hz)', a.hz, b.hz); cmp('전원 관리', a.power, b.power);
  cmp('보안 부팅', a.secureBoot, b.secureBoot); cmp('TPM', a.tpm, b.tpm); cmp('네트워크', a.adapter, b.adapter);
  return out;
}
function stateOf(e) {
  var w = e.web || {};
  var manual = w.manual || {};
  // 실전 테스트 결과만 있는 좌석은 그 결과에 적힌 부품으로 게임 판정
  if (!e.web && !e.native && e.games && e.games.length) { var lg = lastGame(e); manual = { cpu: lg.cpuName || '', gpu: lg.gpuName || '', ram: lg.ramGB ? String(lg.ramGB) : '', os: '' }; }
  return { manual: manual, det: w.det || {}, bench: w.bench || {}, dev: w.dev || {}, net: w.net || null, native: e.native || null, opt: S.opt, seat: e.seat };
}
// 좌석의 실전 테스트: 측정 시각이 가장 늦은 것(예전에 넣은 순서가 섞여 있어도)
function lastGame(e) { var b = null; (e.games || []).forEach(function (g) { if (g && (!b || String(g.time) >= String(b.time))) b = g; }); return b; }
function gtByTime(a, b) { return String(a.time).localeCompare(String(b.time)); }
// 게임마다 가장 최근 테스트(최근 것부터)
function gtLatestPerGame(e) {
  var latest = {};
  (e.games || []).forEach(function (g) { if (!g) return; var k = gameIdOf(g.app) || String(g.app || '').toLowerCase(); if (!latest[k] || String(g.time) > String(latest[k].time)) latest[k] = g; });
  return Object.keys(latest).map(function (k) { return latest[k]; }).sort(function (a, b) { return gtByTime(b, a); });
}
function gtGame(g) { var gid = gameIdOf(g.app); return GAMES.filter(function (x) { return x.id === gid; })[0] || null; }
function gtShortName(g) { var gm = gtGame(g); return gm ? (gm.short || gm.name) : String(g.app || '게임').replace(/\.exe$/i, '').slice(0, 20); }
// 분당 끊김: 테스트 길이(1·2·5분·멈출 때까지)가 달라도 비교되게
function gtSpm(g) { if (!g || !g.fps) return null; if (g.fps.stutterPerMin != null) return g.fps.stutterPerMin; return g.fps.stutters != null && g.durationS > 0 ? Math.round(g.fps.stutters / g.durationS * 600) / 10 : null; }
// 매장 현황에는 실전 테스트의 숫자 결과만(시간별 그래프·판정 원문은 실전 테스트 탭에) — 저장 공간 절약
// 측정 시간 표시: 45 → '45초', 120 → '2분', 754 → '12분 34초'
function durTxt(v) { var t = Math.round(+v || 0); if (!(t > 0)) return '-'; if (t < 60) return t + '초'; var m = Math.floor(t / 60), r = t % 60; return m + '분' + (r ? ' ' + r + '초' : ''); }
function gtLite(g) {
  var c = {}; Object.keys(g).forEach(function (k) { if (k !== 'tl' && k !== 'verdicts' && k !== 'tlCut') c[k] = g[k]; });
  // 멈춤 기록·윈도우 이벤트는 매장 현황 판정에 쓰는 값만(저장 공간. 응답 없음 이벤트는 프로그램 이름 - 이름이 없던 예전 결과는 이름을 찾을 내용 글 - 만 남김)
  if (Array.isArray(g.frz)) c.frz = g.frz.map(function (z) { var r = { t: z.t, ms: z.ms, why: z.why, dlat: z.dlat, cpu: z.cpu }; if (z.pop) r.pop = z.pop; return r; });
  if (Array.isArray(g.ev)) c.ev = g.ev.map(function (x) { var r = { k: x.k, lv: x.lv, t: x.t, n: x.n, msg: x.k === 'app' && !x.exe ? x.msg : '' }; if (x.exe) r.exe = x.exe; return r; });
  return c;
}
// 좌석의 게임 해상도: 최근 실전 테스트 → 점검 프로그램의 주 모니터 → 이 화면의 설정
function seatResOf(e) {
  var lg = lastGame(e); if (lg && lg.resH) return resKeyOf(lg.resH);
  var ds = (e.native && e.native.displays) || [], p = ds.filter(function (d) { return d.primary; })[0] || ds[0], m = p && /^(\d+)x(\d+)$/.exec(p.res || '');
  return m ? resKeyOf(+m[2]) : S.opt.res;
}
// 실전 테스트를 매장 현황 좌석 줄에 붙임: 측정 시각 순으로 최근 5개만(오래된 결과를 나중에 넣어도 최신을 밀어내지 않음)
// onlyExisting 이면 그 좌석(또는 PC) 줄이 이미 있을 때만. 붙인 줄의 키를 돌려줌
function attachGame(g, fileSeat, onlyExisting) {
  var has = function (k) { return Object.prototype.hasOwnProperty.call(shop, k); };
  var seat = normSeat(g.seat), comp = g.computer ? String(g.computer).trim().toUpperCase().slice(0, 40) : '';
  if (!seat && !comp && fileSeat && /^\d{1,4}$/.test(fileSeat)) seat = normSeat(fileSeat);
  if (onlyExisting && !(seat ? has('seat:' + seat) || (comp && has('pc:' + comp)) : comp && Object.keys(shop).some(function (k) { return shop[k] && shop[k].computer === comp; }))) return null;
  var key = shopKey(seat, comp); if (!key) return null;
  var e2 = has(key) ? shop[key] : { key: key, seat: seat, computer: comp, at: 0 }, id = gtId(g);
  e2.games = (e2.games || []).filter(function (x) { return x && gtId(x) !== id; }).concat([gtLite(g)]).sort(gtByTime).slice(-5);
  if (!e2.computer && comp) e2.computer = comp;
  e2.at = Math.max(e2.at || 0, Date.parse(String(g.time).replace(' ', 'T')) || Date.now());
  shop[key] = e2; return key;
}
function shopRows() {
  var all = Object.keys(shop).map(function (k) {
    var e = shop[k], st = stateOf(e), sp = spec(st), pr = problems(st);
    var n = e.native || {}, gw = (n.pings || []).filter(function (x) { return x.isGateway; })[0];
    var ext = (n.pings || []).filter(function (x) { return !x.isGateway && x.recv; });
    var webOk = st.net ? st.net.targets.filter(function (t) { return t.med != null; }) : [];
    var games = GAMES.map(function (g) { return judge(g, sp, S.opt); });
    return {
      e: e, st: st, sp: sp, pr: pr, games: games,
      seat: e.seat || e.computer || '-', at: e.at,
      cpu: sp.cpu ? sp.cpu.name : (sp.cpuRaw || (lastGame(e) && (matchCpu(lastGame(e).cpuName) || {}).name) || '-').slice(0, 40),
      gpu: sp.gpu ? sp.gpu.name : (!sp.gpuRaw && lastGame(e)) ? ((matchGpu(lastGame(e).gpuName) || {}).name || lastGame(e).gpuName || '-').slice(0, 40) : softwareRenderer(sp.gpuRaw) ? '그래픽 가속 꺼짐' : (cleanRenderer(sp.gpuRaw) || '-').slice(0, 40),
      ram: sp.ram || (lastGame(e) && lastGame(e).ramGB) || (sp.ramAtLeast ? sp.ramAtLeast + '+' : null) || null, hz: sp.hz || (lastGame(e) && (lastGame(e).hzDesk || lastGame(e).hz)) || null,
      gw: gw && gw.recv ? gw.avg : null, gwLoss: gw ? gw.loss : null,
      ext: ext.length ? median(ext.map(function (x) { return x.avg; })) : webOk.length ? median(webOk.map(function (t) { return t.med; })) : null,
      cpuB: st.bench.cpuSingle || null, gpuB: st.bench.gpu || null, game: lastGame(e),
      fails: games.filter(function (j) { return j.level === 'fail'; }).length,
      bad: pr.filter(function (p) { return p.lv === 'bad'; }).length, warn: pr.filter(function (p) { return p.lv === 'warn'; }).length
    };
  }).sort(function (a, b) { return String(a.seat).localeCompare(String(b.seat), 'ko', { numeric: true }); });
  // 같은 그래픽카드 좌석보다 측정 점수가 20% 이상 낮으면 성능 저하 의심
  all.forEach(function (r) {
    // 게임마다 가장 최근 실전 테스트의 문제를 모두 모음(나중에 다른 게임을 재도 앞 게임에서 찾은 문제가 사라지지 않게). 같은 문제는 한 번만, 더 심한 단계로
    var gl = gtLatestPerGame(r.e), gp = {};
    gl.forEach(function (g) {
      var nm = gl.length > 1 ? gtShortName(g) : '';
      gtProblems(g).forEach(function (p) {
        // 바탕 화면 주사율이 낮다는 게임 테스트 판정은 PC 점검의 같은 판정(모니터 Hz·내장 그래픽 단자)이 있으면 하나만
        if (p.id === 'gt-hzdesk' && r.pr.some(function (x) { return x.id === 'igport' || ((x.id === 'hz60' || x.id === 'hzlow') && (!r.sp.hz || !g.hzDesk || Math.abs(r.sp.hz - g.hzDesk) <= 2)); })) return;
        var q = gp[p.id];
        if (!q) { q = gp[p.id] = { id: p.id, lv: p.lv, t: p.t, short: p.short, fix: p.fix, gs: [] }; r.pr.push(q); }
        else if (p.lv === 'bad') q.lv = 'bad';
        if (nm && q.gs.indexOf(nm) < 0) q.gs.push(nm);
      });
    });
    Object.keys(gp).forEach(function (k) { var q = gp[k]; if (q.gs.length) q.t += ' (' + q.gs.join('·') + ')'; delete q.gs; });
    r.bad = r.pr.filter(function (p) { return p.lv === 'bad'; }).length; r.warn = r.pr.filter(function (p) { return p.lv === 'warn'; }).length;
    var slow = [];
    [['cpuB', 'CPU'], ['gpuB', '그래픽']].forEach(function (kk) {
      var grp = kk[0] === 'cpuB' ? 'cpu' : 'gpu';
      if (!r[grp] || r[grp] === '-' || r[grp] === '그래픽 가속 꺼짐' || /추정/.test(r[grp])) return;
      var same = all.filter(function (x) { return x[grp] === r[grp] && x[kk[0]]; }).map(function (x) { return x[kk[0]]; });
      if (same.length >= 3 && r[kk[0]] && r[kk[0]] < median(same) * 0.8) slow.push(kk[1] + ' ' + Math.round((1 - r[kk[0]] / median(same)) * 100) + '%');
    });
    if (slow.length) { r.pr.push({ id: 'slow', lv: 'warn', t: '같은 사양 좌석보다 측정 점수 낮음 (' + slow.join(', ') + ')', short: '성능 저하', fix: '발열(먼지·팬), 전원 관리 옵션, 백그라운드 프로그램, 그래픽 드라이버, 램 XMP 설정을 확인하세요.' }); r.warn++; }
  });
  return all;
}
var shopFilter = 'all', shopQuery = '', shopSort = 'seat';
function renderShop() {
  var rows = shopRows();
  $('#shopEmpty').hidden = rows.length > 0;
  $('#shopMain').hidden = rows.length === 0;
  if (!rows.length) return;
  // 요약
  var probCount = {};
  // 같은 좌석에 같은 종류 문제가 여러 개(디스크 2개 등)여도 좌석 하나로 셈
  rows.forEach(function (r) { var seen = {}; r.pr.forEach(function (p) { var k = p.id; if (seen[k]) return; seen[k] = 1; probCount[k] = probCount[k] || { t: p.short || p.t, lv: p.lv, n: 0 }; if (p.lv === 'bad') probCount[k].lv = 'bad'; probCount[k].n++; }); });
  var top = Object.keys(probCount).map(function (k) { return probCount[k]; }).sort(function (a, b) { return (b.lv === 'bad') - (a.lv === 'bad') || b.n - a.n; }).slice(0, 8);
  var badSeats = rows.filter(function (r) { return r.bad; }).length, warnSeats = rows.filter(function (r) { return !r.bad && r.warn; }).length;
  var gpuDist = {}; rows.forEach(function (r) { gpuDist[r.gpu] = (gpuDist[r.gpu] || 0) + 1; });
  var gameFail = GAMES.map(function (g, i) { return { g: g, n: rows.filter(function (r) { return r.games[i].level === 'fail'; }).length }; }).filter(function (x) { return x.n; });
  $('#shopSum').innerHTML = (saveFail.shop ? '<div class="badbox noprint">' + esc(saveFailText()) + '</div>' : '') +
    '<div class="row sumrow"><div class="stat"><b>' + rows.length + '</b><span>좌석</span></div><div class="stat"><b style="color:var(--bad)">' + badSeats + '</b><span>바로 고칠 좌석</span></div><div class="stat"><b style="color:var(--warn)">' + warnSeats + '</b><span>확인 권장 좌석</span></div><div class="stat"><b style="color:var(--ok)">' + (rows.length - badSeats - warnSeats) + '</b><span>정상 좌석</span></div></div>' +
    (top.length ? '<div class="row">' + top.map(function (p) { return '<span class="pill ' + p.lv + '">' + esc(p.t) + ' ' + p.n + '석</span>'; }).join('') + '</div>' : '') +
    (gameFail.length ? '<div class="small">사양 부족 좌석: ' + gameFail.map(function (x) { return esc(x.g.short || x.g.name) + ' ' + x.n + '석'; }).join(' · ') + '</div>' : '<div class="small muted">모든 좌석이 인기 10개 게임 최소 사양 이상이에요.</div>') +
    '<div class="xs muted">그래픽카드 구성: ' + Object.keys(gpuDist).map(function (k) { return esc(k) + ' ' + gpuDist[k]; }).join(' · ') + '</div>';
  // 같은 그래픽 좌석 사이에서 중간값보다 20% 이상 낮으면 표시
  function low(r, key) {
    var grp = key === 'cpuB' ? 'cpu' : 'gpu';
    if (!r[grp] || r[grp] === '-' || r[grp] === '그래픽 가속 꺼짐') return '';
    var same = rows.filter(function (x) { return x[grp] === r[grp] && x[key]; }).map(function (x) { return x[key]; });
    if (same.length < 3 || !r[key]) return '';
    return r[key] < median(same) * 0.8 ? ' class="num lowv" title="같은 그래픽 좌석 중간값보다 20% 이상 낮음"' : '';
  }
  if (shopSort === 'sev') rows = rows.slice().sort(function (a, b) { return (b.bad - a.bad) || (b.warn - a.warn) || String(a.seat).localeCompare(String(b.seat), 'ko', { numeric: true }); });
  var q = shopQuery.toLowerCase();
  var shown = rows.filter(function (r) {
    if (shopFilter === 'bad' && !r.bad) return false;
    if (shopFilter === 'issue' && !r.bad && !r.warn) return false;
    if (q && (String(r.seat) + ' ' + r.cpu + ' ' + r.gpu + ' ' + r.pr.map(function (p) { return p.t; }).join(' ')).toLowerCase().indexOf(q) < 0) return false;
    return true;
  });
  $('#shopTbl tbody').innerHTML = shown.map(function (r) {
    var d = new Date(r.at || Date.now());
    var status = r.bad ? '<span class="pill bad">고칠 것 ' + r.bad + '</span>' : r.warn ? '<span class="pill warn">확인 ' + r.warn + '</span>' : '<span class="pill ok">정상</span>';
    var src = (r.e.native ? '<span class="pill info" title="윈도우 점검 프로그램 결과 있음">PC</span>' : '') + (r.e.web ? '<span class="pill" title="브라우저 측정 결과 있음">웹</span>' : '');
    return '<tr data-key="' + esc(r.e.key) + '"><td><button class="linkbtn" type="button" data-open="' + esc(r.e.key) + '"><b>' + esc(r.seat) + '</b></button></td><td>' + status + '</td><td class="xs">' + (d.getMonth() + 1) + '/' + d.getDate() + ' ' + String(d.getHours()).padStart(2, '0') + ':' + String(d.getMinutes()).padStart(2, '0') + ' ' + src + '</td>' +
      '<td class="xs">' + esc(r.cpu) + '</td><td class="xs">' + esc(r.gpu) + '</td><td class="num">' + (r.ram ? esc(r.ram) : '-') + '</td>' +
      '<td class="num' + (r.hz && r.hz <= 61 ? ' badv' : '') + '">' + (r.hz || '-') + '</td>' +
      '<td class="num' + (r.gw != null && (r.gw > 3 || r.gwLoss > 0) ? ' badv' : '') + '">' + (r.gw != null ? fmt(r.gw, 1) + 'ms' + (r.gwLoss ? ' (' + r.gwLoss + '%)' : '') : '-') + '</td>' +
      '<td class="num">' + (r.ext != null ? fmt(r.ext) + 'ms' : '-') + '</td>' +
      '<td' + (low(r, 'cpuB') || ' class="num"') + '>' + fmt(r.cpuB) + '</td><td' + (low(r, 'gpuB') || ' class="num"') + '>' + fmt(r.gpuB) + '</td>' +
      '<td class="num">' + (r.game && r.game.fps ? fmt(r.game.fps.avg) + ' <span class="xs muted">(1% ' + fmt(r.game.fps.low1) + ')</span><div class="xs muted">' + esc((gtExpect(r.game) || {}).game ? gtExpect(r.game).game.short : r.game.app) + '</div>' : '-') + '</td>' +
      '<td class="xs">' + r.pr.slice(0, 4).map(function (p) { return '<span class="pill ' + p.lv + '">' + esc(p.short || p.t) + '</span>'; }).join(' ') + (r.pr.length > 4 ? ' +' + (r.pr.length - 4) : '') + '</td>' +
      '<td class="noprint"><button class="btn sm" type="button" data-del="' + esc(r.e.key) + '" aria-label="' + esc(r.seat) + ' 삭제">삭제</button></td></tr>';
  }).join('');
  $('#shopCount').textContent = shown.length + '/' + rows.length + '석 표시';
}
function seatReportHTML(r) {
  // 목표 fps·해상도는 이 좌석의 모니터·게임 해상도 기준(보고서를 여는 카운터 PC 의 모니터가 아니라)
  var tgt = S.opt.target !== 'auto' ? +S.opt.target : (r.hz ? Math.min(r.hz, 240) : 60), n = r.e.native || {}, seatRes = seatResOf(r.e);
  var d = new Date(r.at || Date.now());
  var h = '<div class="stack"><div class="row between"><div class="h2">' + esc(r.seat) + (/^\d+$/.test(String(r.seat)) ? '번 좌석' : '') + '</div><span class="small muted">' + d.toLocaleString('ko-KR') + '</span></div>' +
    '<dl class="kv"><dt>CPU</dt><dd>' + esc(r.cpu) + (n.cores ? ' · ' + n.cores + '코어' + (n.threads ? ' ' + n.threads + '스레드' : '') : '') + '</dd><dt>그래픽</dt><dd>' + esc(r.gpu) + (r.sp.vram ? ' · ' + fmt(r.sp.vram, 0) + 'GB' : '') + '</dd><dt>RAM</dt><dd>' + (r.ram ? esc(r.ram) + 'GB' : '-') + (n.ramSpeed ? ' · ' + n.ramSpeed + 'MT/s' : '') + '</dd><dt>운영체제</dt><dd>' + esc(n.osName || (r.st.det && r.st.det.osName) || '-') + '</dd><dt>모니터</dt><dd>' + (r.hz ? r.hz + 'Hz' : '-') + '</dd>' +
    (n.adapter ? '<dt>네트워크</dt><dd>' + esc(n.adapter) + '</dd>' : '') + (r.gw != null ? '<dt>게이트웨이</dt><dd>' + fmt(r.gw, 1) + 'ms · 손실 ' + (r.gwLoss || 0) + '%</dd>' : '') + (r.ext != null ? '<dt>외부 지연</dt><dd>' + fmt(r.ext) + 'ms</dd>' : '') + (function () { var x = []; devKv(n, function (k, v) { x.push('<dt>' + k.replace(/^· /, '') + '</dt><dd>' + v + '</dd>'); }); return x.join(''); })() + '</dl>';
  if (r.e.games && r.e.games.length) h += '<div class="h3">실전 게임 테스트</div><ul class="fixlist small">' + r.e.games.slice().reverse().map(function (g) { var ex = gtExpect(g); return '<li><b>' + esc(ex ? ex.game.name : g.app) + '</b> ' + esc(g.time) + ' — ' + (g.fps ? '평균 ' + fmt(g.fps.avg) + 'fps · 1% 최저 ' + fmt(g.fps.low1) + 'fps · 끊김 분당 ' + fmt(gtSpm(g), 1) + '회' : 'FPS 없음') + (g.gpu.tempMax != null ? ' · 그래픽 최고 ' + g.gpu.tempMax + '°C' : '') + (g.ping.gw ? ' · 게이트웨이 ' + fmt(g.ping.gw.avg, 1) + 'ms' : '') + ' · 병목 ' + esc(g.bottleneck || '-') + '</li>'; }).join('') + '</ul>';
  if (r.e.history && r.e.history.length) h += '<div class="h3">지난 점검과 달라진 점</div><ul class="fixlist small">' + r.e.history.slice().reverse().map(function (x) { return '<li><b>' + esc(x.from) + ' → ' + esc(x.at) + '</b><br>' + x.ch.map(esc).join('<br>') + '</li>'; }).join('') + '</ul>';
  h += r.pr.length ? '<div class="h3">조치할 것</div><ol class="fixlist">' + r.pr.map(function (p) { return '<li><span class="pill ' + p.lv + '">' + (p.lv === 'bad' ? '고칠 것' : p.lv === 'warn' ? '확인' : '참고') + '</span> <b>' + esc(p.t) + '</b>' + (p.fix ? '<div class="small muted">' + esc(p.fix) + '</div>' : '') + '</li>'; }).join('') + '</ol>' : '<div class="okbox">문제가 없어요.</div>';
  h += '<div class="h3">게임별 판정 · 실측 fps</div><div class="tblwrap"><table><tbody>' + GAMES.map(function (g, i) { var j = r.games[i], lv = levelOf(g, j); return '<tr><td>' + g.rank + '. ' + esc(g.name) + '</td><td><span class="pill ' + lv[0] + '">' + lv[1] + '</span></td><td class="num">' + fpsCell(g.id, r.sp, tgt, seatRes) + '</td></tr>'; }).join('') + '</tbody></table></div><div class="xs muted">실측 fps 는 ' + (seatRes ? seatRes + 'p · ' : '') + tgt + 'fps 기준</div></div>';
  return h;
}
function openSeat(key) {
  var r = shopRows().filter(function (x) { return x.e.key === key; })[0]; if (!r) return;
  $('#seatDlgBody').innerHTML = seatReportHTML(r);
  var dl = $('#seatDlg'); dl.dataset.key = key;
  if (dl.showModal) dl.showModal(); else dl.setAttribute('open', '');
}
function printHTML(html, title) {
  var pa = $('#printArea'); pa.innerHTML = '<h1 style="font-size:20px;margin:0 0 8px">' + esc(title) + '</h1>' + html;
  document.body.classList.add('printing');
  var done = function () { document.body.classList.remove('printing'); pa.innerHTML = ''; window.removeEventListener('afterprint', done); };
  window.addEventListener('afterprint', done);
  window.print();
  if (!('onafterprint' in window)) setTimeout(done, 1500);
}
// 가져오기
async function importText(text, fileSeat) {
  var items = parseCodes(text);
  var gr = await importGameText(text), gadded = 0;
  if (gr.list.length) {
    addGameTests(gr.list);
    gr.list.forEach(function (g) { if (attachGame(g, fileSeat)) gadded++; });
    saveShop();
  }
  if (!items.length) return { added: gadded, errors: gr.bad || (gadded || gr.list.length ? 0 : 1), bad: gr.bad };
  var r = addToShop(items, fileSeat); r.added += gadded; r.errors += gr.bad; r.bad = r.errors; return r;
}
$('#shopImportBtn').addEventListener('click', async function () {
  var r = await importText($('#shopPaste').value); $('#shopPaste').value = '';
  doneToast(r.added ? '좌석 ' + r.added + '개 결과를 불러왔어요' + (r.errors ? ' (' + r.errors + '개 실패)' : '') : r.bad ? '결과 코드 ' + r.bad + '개를 읽지 못했어요(잘렸거나 다른 글자가 섞임)' : '결과 코드를 찾지 못했어요'); renderShop();
});
async function importFiles(files) {
  var added = 0, errors = 0;
  for (var i = 0; i < files.length; i++) {
    var f = files[i]; if (f.size > 2e6) { errors++; continue; }
    var m = f.name.match(/seat[-_ ]?(\d{1,4})\b/i);
    var r = await importText(await f.text(), m ? m[1] : ''); added += r.added; errors += r.errors;
  }
  doneToast(added ? '좌석 ' + added + '개 결과를 불러왔어요' + (errors ? ' (' + errors + '개 실패)' : '') : '결과 코드를 찾지 못했어요');
  renderShop();
}
$('#shopFile').addEventListener('change', function () { var f = Array.prototype.slice.call(this.files); this.value = ''; importFiles(f); });
(function () {
  var dz = $('#shopDrop');
  ['dragenter', 'dragover'].forEach(function (ev) { dz.addEventListener(ev, function (e) { e.preventDefault(); dz.classList.add('active'); }); });
  ['dragleave', 'drop'].forEach(function (ev) { dz.addEventListener(ev, function (e) { e.preventDefault(); dz.classList.remove('active'); }); });
  dz.addEventListener('drop', function (e) { if (e.dataTransfer && e.dataTransfer.files.length) importFiles(Array.prototype.slice.call(e.dataTransfer.files)); });
})();
$('#shopAddThis').addEventListener('click', function () {
  if (!S.bench.cpuSingle && !S.bench.gpu && !S.dev.hzInfo && !S.native && !Object.keys(S.dev.chk || {}).length && !S.net) { toast('먼저 점검 시작이나 장비 테스트를 하세요'); return; }
  addToShop(parseCodes(seatCodes())); doneToast(S.seat ? S.seat + '번 좌석 결과를 매장 현황에 넣었어요' : '넣었어요. 점검 시작 탭에서 좌석 번호를 정하면 좌석별로 구분돼요'); renderShop();
});
$('#shopFilter').addEventListener('change', function () { shopFilter = this.value; renderShop(); });
$('#shopSort').addEventListener('change', function () { shopSort = this.value; renderShop(); });
$('#shopSearch').addEventListener('input', function () { shopQuery = this.value.trim(); renderShop(); });
$('#shopTbl').addEventListener('click', function (e) {
  var o = e.target.closest('[data-open]'); if (o) { openSeat(o.dataset.open); return; }
  var d = e.target.closest('[data-del]');
  if (d && confirm('이 좌석 결과를 지울까요?')) { delete shop[d.dataset.del]; if (!saveShop()) toast(saveFailText()); renderShop(); }
});
$('#shopBackup').addEventListener('click', function () {
  var n = Object.keys(shop).length; if (!n) { toast('백업할 좌석이 없어요'); return; }
  downloadText('pc방-매장현황-백업-' + new Date().toISOString().slice(0, 10) + '.json', JSON.stringify({ kind: 'pcbang-shop', v: 1, at: Date.now(), shop: shop }), 'application/json');
});
$('#shopRestore').addEventListener('change', async function () {
  var f = this.files[0]; this.value = ''; if (!f) return;
  try {
    var o = JSON.parse(await f.text()); if (!o || o.kind !== 'pcbang-shop' || !o.shop || typeof o.shop !== 'object' || Array.isArray(o.shop)) throw new Error('매장 현황 백업 파일이 아니에요');
    var n = 0, rg = [];
    Object.keys(o.shop).forEach(function (k) {
      if (!/^(seat|pc|x):/.test(k)) return;
      var e = o.shop[k]; if (!e || typeof e !== 'object') return;
      var clean = { key: String(k).slice(0, 60), seat: String(e.seat || '').slice(0, 20), computer: String(e.computer || '').slice(0, 40), at: +e.at || Date.now(), native: e.native ? sanitizeNative(e.native) : undefined, web: e.web ? sanitizeWeb(e.web) : undefined,
        history: Array.isArray(e.history) ? e.history.slice(-10).map(function (h) { return { at: String(h.at || '').slice(0, 30), from: String(h.from || '').slice(0, 30), ch: Array.isArray(h.ch) ? h.ch.slice(0, 20).map(function (x) { return String(x).slice(0, 200); }) : [] }; }) : undefined };
      if (Array.isArray(e.games)) { clean.games = e.games.slice(0, 50).map(sanitizeGame).filter(Boolean).sort(gtByTime).slice(-5).map(gtLite); rg = rg.concat(clean.games); }
      if (!clean.native && !clean.web && !(clean.games && clean.games.length)) return;
      var cur = shop[clean.key]; if (!cur || (cur.at || 0) <= clean.at) { shop[clean.key] = clean; n++; }
    });
    fpsAddTests(rg); // 백업 속 실전 테스트도 실측 FPS 데이터로(중복은 빠짐)
    saveShop(); renderShop(); renderFpsDb(); doneToast('좌석 ' + n + '개를 백업에서 불러왔어요');
  } catch (err) { toast('불러오지 못했어요: ' + err.message); }
});
$('#shopClear').addEventListener('click', function () { var n = Object.keys(shop).length; if (!n) return; if (confirm('매장 현황의 좌석 ' + n + '개를 모두 지울까요?')) { shop = {}; saveShop(); renderShop(); } });
$('#shopCsv').addEventListener('click', function () {
  var rows = shopRows();
  var head = ['좌석', '점검 시각', '상태', 'CPU', '그래픽', 'RAM(GB)', '주사율(Hz)', '게이트웨이(ms)', '게이트웨이 손실(%)', '외부 지연(ms)', 'CPU 점수', 'GPU 점수', '실전 게임', '실전 평균 FPS', '실전 1% 최저 FPS', '실전 분당 끊김(회)', '실전 그래픽 최고 온도(°C)', '사양 부족 게임 수', '문제'];
  var lines = [head].concat(rows.map(function (r) { return [r.seat, new Date(r.at || Date.now()).toLocaleString('ko-KR'), r.bad ? '고칠 것' : r.warn ? '확인' : '정상', r.cpu, r.gpu, r.ram, r.hz, r.gw != null ? Math.round(r.gw * 10) / 10 : '', r.gwLoss, r.ext != null ? Math.round(r.ext) : '', r.cpuB, r.gpuB, r.game ? (gtExpect(r.game) ? gtExpect(r.game).game.name : r.game.app) : '', r.game && r.game.fps ? r.game.fps.avg : '', r.game && r.game.fps ? r.game.fps.low1 : '', r.game && r.game.fps ? gtSpm(r.game) : '', r.game ? r.game.gpu.tempMax : '', r.fails, r.pr.map(function (p) { return p.t; }).join(' / ')]; }));
  downloadText('pc방-매장점검-' + new Date().toISOString().slice(0, 10) + '.csv', '﻿' + lines.map(function (l) { return l.map(csvCell).join(','); }).join('\r\n'), 'text/csv;charset=utf-8');
});
function csvCell(v) { v = v == null || v === '-' ? '' : String(v); if (/^\d+\+$/.test(v)) v = v.slice(0, -1) + ' 이상'; if (/^[=+\-@\t\r]/.test(v)) v = "'" + v; return /[",\r\n]/.test(v) ? '"' + v.replace(/"/g, '""') + '"' : v; }
function downloadText(name, text, type) {
  var blob = new Blob([text], { type: type || 'text/plain;charset=utf-8' });
  var a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = name; document.body.appendChild(a); a.click(); setTimeout(function () { URL.revokeObjectURL(a.href); a.remove(); }, 500);
}
$('#shopPrint').addEventListener('click', function () {
  var rows = shopRows();
  var html = $('#shopSum').innerHTML + '<table class="ptable"><thead><tr><th>좌석</th><th>CPU</th><th>그래픽</th><th>RAM</th><th>Hz</th><th>게이트웨이</th><th>실전 FPS</th><th>조치할 것</th></tr></thead><tbody>' +
    rows.map(function (r) { return '<tr><td><b>' + esc(r.seat) + '</b></td><td>' + esc(r.cpu) + '</td><td>' + esc(r.gpu) + '</td><td>' + (r.ram ? esc(r.ram) : '-') + '</td><td>' + (r.hz || '-') + '</td><td>' + (r.gw != null ? fmt(r.gw, 1) + 'ms' : '-') + '</td><td>' + (r.game && r.game.fps ? esc(gtExpect(r.game) ? gtExpect(r.game).game.short : r.game.app) + ' ' + fmt(r.game.fps.avg) + ' (1% ' + fmt(r.game.fps.low1) + ')' : '-') + '</td><td>' + (r.pr.length ? r.pr.map(function (p) { return (p.lv === 'bad' ? '■ ' : '□ ') + esc(p.t); }).join('<br>') : '정상') + '</td></tr>'; }).join('') + '</tbody></table>';
  printHTML(html, 'PC방 매장 점검 보고서 · ' + new Date().toLocaleDateString('ko-KR'));
});
$('#seatDlgClose').addEventListener('click', function () { $('#seatDlg').close ? $('#seatDlg').close() : $('#seatDlg').removeAttribute('open'); });
$('#seatDlgPrint').addEventListener('click', function () { var b = $('#seatDlgBody').innerHTML; $('#seatDlg').close && $('#seatDlg').close(); printHTML(b, 'PC방 좌석 점검 보고서'); });
// 이 좌석 결과 내보내기
$('#codeCopy').addEventListener('click', function () {
  var t = seatCodes();
  (navigator.clipboard ? navigator.clipboard.writeText(t) : Promise.reject()).then(function () { toast('결과 코드를 복사했어요'); }, function () { prompt('아래 코드를 복사하세요', t); });
});
$('#codeSave').addEventListener('click', function () {
  var nm = S.seat ? 'seat-' + S.seat.replace(/[^0-9A-Za-z가-힣_-]/g, '') + '-web' : 'pcbang-result-' + new Date().toISOString().replace(/[-:T]/g, '').slice(0, 12);
  downloadText(nm + '.txt', seatCodes() + '\r\n');
});
$('#copyRep').addEventListener('click', function () {
  var st = S, sp = spec(), pr = problems();
  var t = ['[PC방 게임 점검] ' + (S.seat ? S.seat + '번 좌석 · ' : '') + new Date().toLocaleString('ko-KR'),
    'CPU: ' + (sp.cpu ? sp.cpu.name : '-') + ' / 그래픽: ' + (sp.gpu ? sp.gpu.name : '-') + ' / RAM: ' + (sp.ram ? sp.ram + 'GB' : sp.ramAtLeast ? sp.ramAtLeast + 'GB 이상' : '-') + ' / 모니터: ' + (sp.hz ? sp.hz + 'Hz' : '-'),
    '조치할 것: ' + (pr.length ? pr.map(function (p) { return p.t; }).join(' / ') : '없음'), '게임:'].concat(GAMES.map(function (g) { var j = judge(g, sp, S.opt); return ' ' + g.rank + '. ' + g.name + ' — ' + levelOf(g, j)[1] + (function () { var m = fpsLookup(g.id, sp, S.opt.res); return m ? ' · 실측 ' + m.avg + 'fps(' + m.n + '회' + (m.capped ? '·제한 걸린 기록' : '') + (m.resMatch ? '' : '·다른 해상도') + ')' : ''; })(); })).join('\n');
  (navigator.clipboard ? navigator.clipboard.writeText(t) : Promise.reject()).then(function () { toast('복사했어요'); }, function () { prompt('아래 글을 복사하세요', t); });
});
$('#seatIn').addEventListener('change', function () { S.seat = this.value.trim(); S.seatFromNative = false; save(); seatPill(); });

/* ---------------- 실전 게임 테스트 (game-test.bat 결과) ---------------- */
var GT_KEY = 'pcbang_games_v1';
/* ---------------- 실측 FPS 데이터 ----------------
   예상 계산은 하지 않음. 실전 테스트(game-test.bat, PresentMon 실측)를 넣을 때마다 한 줄씩 쌓고,
   같은 게임·같은 그래픽카드(+같은 CPU)의 실측 중간값을 게임 판정·홈·좌석 보고서에 보여 줌.
   기록: { id, game, app, gpu, cpu, res, avg, low1, hz, t, s } — 매장끼리 JSON 으로 내보내고 가져와 합칠 수 있음 */
var FPSDB_KEY = 'pcbang_fpsdb_v1';
var fpsdb = (function () { var x = store.get(FPSDB_KEY, []); return Array.isArray(x) ? x : []; })();
function resKeyOf(h) { return h >= 2000 ? '2160' : h >= 1400 ? '1440' : h ? '1080' : ''; }
// 게임 창을 내려 둔 시간이 길면 실측 FPS 데이터에 넣지 않음. 점검 프로그램이 그 시간의 프레임을 빼고 계산한 결과(fps.exS 있음)는 절반까지 괜찮음
function fpsAway(g) { return g.awayS > 0 && g.durationS > 0 && g.awayS > g.durationS * (g.fps && g.fps.exS != null ? 0.5 : 0.15); }
function fpsRec(g) {
  if (!g || !g.fps || !(g.fps.avg > 0) || fpsAway(g)) return null;
  var gm = gtGpuMatch(g), cm = matchCpu(g.cpuName || '');
  // cap: FPS 제한·수직 동기화에 묶인 기록(그 부품이 낼 수 있는 최대가 아님), src: 이 매장에서 잰 기록(저장 한도를 넘으면 다른 매장 기록부터 뺌)
  return { id: String(gtId(g)).slice(0, 160), game: gameIdOf(g.app), app: String(g.app || '').slice(0, 60), gpu: gm ? gm.name : String(g.gpuName || '').slice(0, 60), cpu: cm ? cm.name : String(g.cpuName || '').slice(0, 60),
    res: resKeyOf(g.resH), avg: Math.round(g.fps.avg), low1: g.fps.low1 > 0 ? Math.round(g.fps.low1) : null, hz: g.hz || null, t: String(g.time || '').slice(0, 20), s: g.durationS || null,
    cap: capOf(g) || (g.present && g.present.vsync === true && g.hz > 0 ? Math.round(g.hz) : null), src: 'local' };
}
// 윈도우는 RTX 3060 8GB/12GB 를 같은 이름으로 보여 주므로 nvidia-smi 가 잰 VRAM 총량으로 정확한 모델을 고름
function gtGpuMatch(g) { var vg = g.gpu && g.gpu.vramTotal ? Math.round(g.gpu.vramTotal / 1024) : 0; return (vg ? matchGpu((g.gpuName || '') + ' ' + vg + 'GB') : null) || matchGpu(g.gpuName || ''); }
// 게임·드라이버 FPS 제한에 붙어 있는지 (game-test.ps1 판정과 같은 기준, 그래픽이 꽉 차지 않았을 때):
// 흔한 상한값·모니터 주사율·리플렉스/G-SYNC 자동 제한(주사율 - 주사율²/3600: 144Hz→138) ±2.5fps,
// 목록에 없는 값(117·141 등)이라도 점검 프로그램이 프레임 시간이 거의 일정하다고 본 값(capFps). 둘 다 GPU Busy 90% 이상이면 그래픽 한계일 수 있어 뺌
// (그래픽 병목 기준과 같게 - 85~90% 는 그래픽에 여유가 있어 제한으로 봄)
function capOf(g) {
  if (!g || !g.fps || !(g.fps.avg > 0) || (g.gpu && g.gpu.utilAvg >= 90) || g.gpuBusyPct >= 90) return null;
  var hz = g.hz > 0 ? g.hz : null, list = [60, 75, 100, 120, 144, 165, 200, 240, 300, hz];
  if (hz > 60) list.push(Math.round(hz - hz * hz / 3600));
  for (var i = 0; i < list.length; i++) if (list[i] && Math.abs(g.fps.avg - list[i]) < 2.5) return list[i];
  var cf = g.fps.capFps;
  return cf >= 20 && cf <= 1000 && !(g.gpuBusyPct >= 90) ? Math.round(cf) : null;
}
function cleanFpsRec(r) {
  if (!r || typeof r !== 'object') return null;
  var n = function (v, lo, hi) { v = +v; return isFinite(v) && v >= lo && v <= hi ? Math.round(v) : null; };
  var o = { id: String(r.id || '').slice(0, 160), game: /^[a-z]{2,6}$/.test(r.game || '') ? r.game : null, app: String(r.app || '').slice(0, 60), gpu: String(r.gpu || '').slice(0, 60), cpu: String(r.cpu || '').slice(0, 60),
    res: ['1080', '1440', '2160'].indexOf(String(r.res)) >= 0 ? String(r.res) : '', avg: n(r.avg, 1, 3000), low1: n(r.low1, 1, 3000), hz: n(r.hz, 20, 1000), t: String(r.t || '').slice(0, 20), s: n(r.s, 1, 100000) };
  // 제한 표시가 없는 예전 파일: 평균이 모니터 주사율 ±2.5 면 수직 동기화·주사율 제한으로 봄. 가져온 기록은 이 매장 기록(src)이 아님
  o.cap = r.cap != null ? n(r.cap, 20, 1000) : 'cap' in r ? null : o.hz && o.avg && Math.abs(o.avg - o.hz) < 2.5 ? o.hz : null;
  return o.id && o.gpu && o.avg ? o : null;
}
var FPS_MAX = 5000, fpsCut = 0, fpsNew = 0;
function fpsSave() {
  fpsCut = 0;
  var over = fpsdb.length - FPS_MAX;
  if (over > 0) {
    // 한도를 넘으면 다른 매장에서 가져온 기록부터(측정 시각이 오래된 것부터) 빼고, 이 매장에서 잰 기록은 마지막에
    var idx = fpsdb.map(function (r, i) { return i; }).sort(function (a, b) { return ((fpsdb[a].src === 'local') - (fpsdb[b].src === 'local')) || String(fpsdb[a].t || '').localeCompare(String(fpsdb[b].t || '')) || a - b; });
    var drop = {}; idx.slice(0, over).forEach(function (i) { drop[i] = 1; });
    fpsdb = fpsdb.filter(function (r, i) { return !drop[i]; }); fpsCut = over;
  }
  return saveKey('fps', FPSDB_KEY, fpsdb);
}
// 새 기록만 더함(같은 id 는 한 번). 돌려주는 값 = 실제로 남은 새 기록 수, fpsNew = 한도로 빼기 전 새 기록 수
function fpsAdd(recs) {
  var have = {}, add = {}, n = 0, up = false; fpsCut = 0; fpsdb.forEach(function (r) { have[r.id] = r; });
  recs.forEach(function (r) {
    if (!r) return; var h = have[r.id];
    if (h) { if (r.src === 'local' && h.src !== 'local') { h.src = 'local'; up = true; } return; }
    fpsdb.push(r); have[r.id] = r; add[r.id] = 1; n++;
  });
  fpsNew = n;
  if (n || up) { fpsSave(); if (fpsCut) n = fpsdb.filter(function (r) { return add[r.id]; }).length; }
  return n;
}
// 기록이 제한에 묶였는지: 새 기록은 cap 칸, 예전 기록(칸 없음)은 평균이 모니터 주사율 ±2.5 인지로
function recCap(r) { return r.cap != null ? r.cap : 'cap' in r ? null : r.hz && Math.abs(r.avg - r.hz) < 2.5 ? r.hz : null; }
function fpsAddTests(list) { return fpsAdd((list || []).map(fpsRec)); }
var fpsMed = function (a) { a = a.filter(function (x) { return x > 0; }); return a.length ? Math.round(median(a)) : null; };
// 이 PC(그래픽·CPU)의 실측: 같은 그래픽+같은 CPU 를 먼저, 없으면 같은 그래픽(CPU 다름). 해상도가 맞는 기록이 있으면 그것만.
function fpsLookup(gameId, sp, res, exceptId) {
  if (!sp || !sp.gpu) return null;
  // 같은 그래픽카드 모델 → 없으면 VRAM 만 다른 같은 계열(RTX 3060 8GB ↔ 12GB 등, 표시에 '같은 계열'로 알림)
  var fam = function (n) { return String(n || '').replace(/ \d+GB$/, ''); };
  var pool = fpsdb.filter(function (r) { return r.game === gameId && r.gpu === sp.gpu.name && r.id !== exceptId; }), family = false;
  if (!pool.length) { pool = fpsdb.filter(function (r) { return r.game === gameId && fam(r.gpu) === fam(sp.gpu.name) && r.id !== exceptId; }); family = pool.length > 0; }
  // 해상도가 같은 기록만(없으면 다른 해상도 기록을 쓰고 resMatch=false 로 알림)
  var resMatch = true;
  if (res) { var pr = pool.filter(function (r) { return r.res === res; }); if (pr.length) pool = pr; else if (pool.length) resMatch = false; }
  // FPS 제한·수직 동기화에 묶인 기록은 그 부품의 실력이 아니므로 제한 없는 기록이 있으면 그것만(없으면 capped=true 로 알림)
  var free = pool.filter(function (r) { return !recCap(r); }), capped = pool.length > 0 && !free.length;
  if (free.length) pool = free;
  var exact = sp.cpu ? pool.filter(function (r) { return r.cpu === sp.cpu.name; }) : [];
  var use = exact.length ? exact : pool; if (!use.length) return null;
  var uniq = function (a) { return a.filter(function (v, i) { return v && a.indexOf(v) === i; }); };
  return { n: use.length, exact: exact.length > 0 && !family, family: family, gpus: uniq(use.map(function (r) { return r.gpu; })), avg: fpsMed(use.map(function (r) { return r.avg; })), low1: fpsMed(use.map(function (r) { return r.low1; })), cpus: uniq(use.map(function (r) { return r.cpu; })),
    resMatch: resMatch, resList: uniq(use.map(function (r) { return r.res; })), capped: capped, capMax: capped ? Math.max.apply(null, use.map(recCap)) : null };
}
function renderFpsDb() {
  var tb = $('#fpsDbTbl tbody'); if (!tb) return;
  var g = {};
  fpsdb.forEach(function (r) { var k = [r.game || r.app, r.gpu, r.cpu, r.res].join('|'); (g[k] = g[k] || []).push(r); });
  var name = function (id) { var x = GAMES.filter(function (q) { return q.id === id; })[0]; return x ? x.name : id; };
  // 중간값은 제한 없는 기록으로(모두 제한 걸린 기록이면 그 값 그대로, '제한' 표시)
  var rows = Object.keys(g).map(function (k) { var a = g[k], r0 = a[0], fr = a.filter(function (r) { return !recCap(r); }), b = fr.length ? fr : a; return { game: r0.game ? name(r0.game) : r0.app, gpu: r0.gpu, cpu: r0.cpu, res: r0.res, n: a.length, capN: a.length - fr.length, avg: fpsMed(b.map(function (r) { return r.avg; })), low1: fpsMed(b.map(function (r) { return r.low1; })), t: a.map(function (r) { return r.t; }).sort().pop() }; })
    .sort(function (x, y) { return x.game.localeCompare(y.game) || x.gpu.localeCompare(y.gpu) || y.n - x.n; });
  $('#fpsDbCount').textContent = fpsdb.length + '개 기록 · ' + rows.length + '개 조합';
  tb.innerHTML = rows.length ? rows.map(function (r) { return '<tr><td>' + esc(r.game) + '</td><td>' + esc(r.gpu) + '</td><td>' + esc(r.cpu) + '</td><td>' + (r.res ? r.res + 'p' : '-') + '</td><td class="num">' + r.n + (r.capN ? ' <span class="xs muted" title="FPS 제한·수직 동기화에 묶인 기록">(제한 ' + r.capN + ')</span>' : '') + '</td><td class="num">' + fmt(r.avg) + (r.capN && r.capN === r.n ? ' <span class="xs muted">제한</span>' : '') + '</td><td class="num">' + (r.low1 ? fmt(r.low1) : '-') + '</td><td class="small muted">' + esc(r.t || '') + '</td></tr>'; }).join('')
    : '<tr><td colspan="8" class="muted">아직 실측 데이터가 없어요. 실전 테스트 결과를 넣으면 쌓여요.</td></tr>';
}
// 실측 표시 문구: 제한 걸린 기록만 있고 목표보다 낮으면 '부족'이 아니라 '제한 걸린 기록'
function fpsShowLabel(m, tgt) { return m.capped && m.avg < tgt ? ['', '제한 걸린 기록(최대 ' + fmt(m.capMax) + 'fps)'] : fpsLabel(m.avg, tgt); }
function fpsResNote(m) { return m.resMatch ? '' : '다른 해상도' + (m.resList.length ? '(' + m.resList.map(function (r) { return r + 'p'; }).join('·') + ')' : '') + ' 기록'; }
function fpsCell(gameId, sp, tgt, res) {
  var m = fpsLookup(gameId, sp, res || S.opt.res);
  if (!m) return '<span class="muted">실측 없음</span>';
  var fl = fpsShowLabel(m, tgt);
  return '실측 ' + fmt(m.avg) + (m.low1 ? ' <span class="xs muted">(1% ' + fmt(m.low1) + ')</span>' : '') + ' <span class="pill ' + fl[0] + '">' + fl[1] + '</span>' + ' <span class="xs muted">' + m.n + '회' + (m.family ? '·같은 계열' : m.exact ? '' : '·CPU 다름') + (m.resMatch ? '' : '·' + fpsResNote(m)) + '</span>';
}
function fpsCardHtml(gameId, sp, tgt) {
  var m = fpsLookup(gameId, sp, S.opt.res);
  if (!m) return '<div class="fps"><span class="muted small">실측 FPS 데이터 없음</span></div><div class="xs muted">이 그래픽카드로 실전 테스트(game-test.bat)를 하면 실제 FPS가 여기에 쌓여요.</div>';
  var fl = fpsShowLabel(m, tgt);
  return '<div class="fps"><b>' + fmt(m.avg) + '</b><span class="muted small">fps 실측 중간값</span><span class="pill ' + fl[0] + '">' + fl[1] + '</span></div>' +
    (m.low1 ? '<div class="small">1% 최저 ' + fmt(m.low1) + 'fps</div>' : '') +
    '<div class="xs muted">' + (m.family ? '같은 계열 그래픽카드(' + esc(m.gpus.join(', ')) + ') 실전 테스트 ' + m.n + '회 — VRAM 이 달라 조금 다를 수 있어요' : m.exact ? '같은 그래픽카드+CPU 실전 테스트 ' + m.n + '회' : '같은 그래픽카드 실전 테스트 ' + m.n + '회 (CPU: ' + esc(m.cpus.slice(0, 3).join(', ')) + ')') + (m.resMatch ? '' : ' · ' + fpsResNote(m) + '이라 지금 해상도(' + esc(S.opt.res) + 'p)에선 다를 수 있어요') + (m.capped ? ' · FPS 제한·수직 동기화가 걸린 기록뿐이라 더 낼 수 있어요' : '') + '</div>';
}

var gtests = store.get(GT_KEY, []);
if (!Array.isArray(gtests)) gtests = [];
var gtSel = null;
function gameIdOf(app) {
  var a = String(app || '').toLowerCase();
  var map = [[/league of legends/, 'lol'], [/valorant/, 'val'], [/tslgame|pubg/, 'pubg'], [/overwatch/, 'ow'], [/roblox/, 'rbx'], [/maplestory/, 'maple'], [/lostark/, 'la'], [/sudden/, 'sa'], [/fc ?online|fczf|fifa/, 'fco'], [/^lineage(classic)?(\.exe)?$|^lin\.bin$/, 'lin']];
  for (var i = 0; i < map.length; i++) if (map[i][0].test(a)) return map[i][1];
  return null;
}
// 안티치트(게임에 필요해서 끄라고 하지 않음) — 점검 프로그램 목록과 같게, 게임가드·넥슨 게임 보안은 .des·.aes 확장자가 붙어 보임
var GT_AC_RX = /^(vgc|vgtray|BEService|BEService_x64|EasyAntiCheat|EasyAntiCheat_EOS|GameMon|GameMon64|GameGuard|BlackCipher|BlackCipher64|BlackXchg|BlackXchg64|NGClient|NGClient64)(\.(des|aes|xem))?$/i;
// 맨 앞 창 감시로 본 프로그램 이름: 윈도우 셸(점검 프로그램이 알림 창으로 보지 않는 것)은 쉬운 이름을, 안티치트는 표시를 붙임(점검 프로그램 요약과 같게)
var FG_SHELL = { explorer: '바탕 화면·작업 표시줄', startmenuexperiencehost: '시작 메뉴', searchhost: '윈도우 검색', searchapp: '윈도우 검색', searchui: '윈도우 검색', shellexperiencehost: '윈도우 알림 센터', textinputhost: '입력기·터치 키보드', lockapp: '잠금 화면' };
function fgName(n) { n = String(n == null ? '' : n); var k = n.toLowerCase(); return ownKey(FG_SHELL, k) ? n + '(' + FG_SHELL[k] + ')' : GT_AC_RX.test(n) ? n + '(안티치트)' : n; }
// 멈춤 기록(게임 화면이 0.2초 넘게 멈춘 때)의 짐작되는 원인 — 점검 프로그램이 같은 때(앞뒤 몇 초) 본 것
var FRZ_WHY = { away: '게임 창이 뒤에 있었음(Alt+Tab)', drv: '그래픽 드라이버 오류', iscsi: '노하드 연결 오류', disk: '저장 장치 느림·오류', whea: '하드웨어 오류', app: '프로그램 응답 없음', mem: '메모리 부족', cpu: 'CPU 꽉 참', vram: 'VRAM 가득', net: '게이트웨이 핑 손실' };
// 측정 중 윈도우 이벤트 종류(점검 프로그램이 시스템·응용 프로그램 로그에서 게임 멈춤·끊김과 관련된 경고·오류만 골라 옴)
var EV_K = { drv: '그래픽 드라이버', iscsi: '노하드(iSCSI) 연결', disk: '저장 장치', whea: '하드웨어 오류(WHEA)', mem: '메모리 부족', app: '프로그램 응답 없음·오류', nic: '랜카드', cpu: 'CPU 속도 제한' };
var ownKey = function (o, k) { return typeof k === 'string' && Object.prototype.hasOwnProperty.call(o, k); };
// 측정 시작부터 초 → 분:초, 멈춘 시간 → '850ms'·'1.5초'
function mmss(s) { s = Math.max(0, Math.round(+s || 0)); return Math.floor(s / 60) + ':' + ('0' + s % 60).slice(-2); }
function frzLen(ms) { return ms >= 1000 ? fmt(ms / 1000, 1) + '초' : Math.round(ms) + 'ms'; }
function ms1(v) { return v == null || !isFinite(v) ? '-' : Number(v).toLocaleString('ko-KR', { maximumFractionDigits: v < 10 ? 1 : 0 }); }
// 응답 없음·오류 종료 이벤트 내용에서 프로그램 이름: 오류 종료(… 이름: X.exe,)·응답 없음(영문 The program X.exe version, 한글 X.exe 프로그램 버전) 모양부터,
// 아니면 .exe 로 끝나는 낱말(이름에 띄어쓰기가 있어도: League of Legends.exe) — 점검 프로그램과 같은 순서
// 프로그램 이름(실행 파일): 경로·제어 문자 없이 .exe 로 끝남
var EXE_RX = /^[^\\/:*?"<>|\x00-\x1f]{1,80}\.exe$/i;
// 게이트웨이가 측정 내내 핑에 답하지 않았는지(공유기·스위치의 핑 차단 - 손실이 매초라 모든 멈춤과 겹쳐 보임)
function gwDeadOf(g) { var w = g.ping && g.ping.gw; return !!w && (w.loss >= 100 || w.avg == null); }
// 멈춤 기록: 게이트웨이가 핑에 답하지 않았으면 '게이트웨이 핑 손실'(짐작되는 원인·그때 상태)은 뺌(점검 프로그램도 이제 안 붙이지만 예전 결과에는 붙어 있음)
function frzOf(g) {
  var l = g.frz || []; if (!gwDeadOf(g)) return l;
  return l.map(function (z) { var c = {}; Object.keys(z).forEach(function (k) { c[k] = z[k]; }); c.why = (z.why || []).filter(function (w) { return w !== 'net'; }); if (c.gw === -1) c.gw = null; return c; });
}
function evExe(msg) { msg = String(msg || ''); var m = /(?:name|이름):\s*([^,]+?\.exe)/i.exec(msg) || /program\s+(.+?\.exe)\s+version/i.exec(msg) || /^(.+?\.exe)\s+프로그램/.exec(msg) || /([^\s\\/:,"()]+\.exe)/i.exec(msg); return m ? m[1].trim() : null; }
function sanitizeGame(o) {
  if (!o || typeof o !== 'object' || o.kind !== 'game') return null;
  var num = function (v) { var n = +v; return v == null || v === '' || !isFinite(n) ? null : n; };
  var str = function (v) { return v == null ? '' : String(v).slice(0, 120); };
  var arrN = function (a, max) { return (Array.isArray(a) ? a : a == null ? [] : [a]).slice(0, max || 900).map(num); };
  var pick = function (src, keys) { var o2 = {}; src = src && typeof src === 'object' ? src : {}; keys.forEach(function (k) { o2[k] = num(src[k]); }); return o2; };
  var ps = function (x) { return x && typeof x === 'object' ? pick(x, ['n', 'loss', 'avg', 'max', 'jitter', 'spikes']) : null; };
  var p = o.ping || {}, t = o.tl || {};
  return {
    kind: 'game', seat: o.seat == null ? '' : String(o.seat).slice(0, 20), computer: str(o.computer).slice(0, 40), time: str(o.time).slice(0, 20), durationS: num(o.durationS),
    // until: 멈출 때까지 측정, trimS: 끝내려고 게임에서 나온 마지막 몇 초를 계산에서 뺀 것, tlStep: 시간별 그래프 한 칸이 몇 초인지(긴 측정은 묶어서 보냄)
    // mErr: 측정 중 오류로 일찍 끝남(그때까지 잰 것으로 낸 결과)
    until: o.until === true, mErr: o.mErr === true, trimS: num(o.trimS), tlStep: Math.max(1, Math.min(3600, Math.round(num(o.tlStep) || 1))),
    app: str(o.app), admin: o.admin === true, pmUsed: o.pmUsed === true, pmNote: str(o.pmNote), awayS: num(o.awayS), usageExS: num(o.usageExS),
    // awayPopS: 게임 창이 맨 앞에 없던 1초 기록(awayS) 중 다른 프로그램 창이 잠깐 앞에 온(알림·팝업 창) 때 찍힌 것 - '측정 중 다른 창'은 이것을 빼고 봄
    awayPopS: num(o.awayPopS),
    // usageExK: 게임 창이 맨 앞이던 때만으로 다시 낸 것(gu 그래픽 사용률, tmp·pw 그래픽 온도·전력 평균, gclk·cclk 그래픽·CPU 클럭 처음·끝, rsn 클럭 제한 시간)
    usageExK: (Array.isArray(o.usageExK) ? o.usageExK.slice(0, 12) : []).filter(function (x, i, a) { return ['gu', 'tmp', 'pw', 'gclk', 'cclk', 'rsn'].indexOf(x) >= 0 && a.indexOf(x) === i; }),
    // 맨 앞 창 감시(0.05초마다): fgSw 게임 창이 아닌 때 횟수(감시를 못 했거나 예전 결과면 null), fgBrief 그중 다른 프로그램 창이 잠깐 먼저 앞에 온 것
    //  (알림·팝업 창 - 1초마다 기록이 봤든 못 봤든), fgApps 게임 창 대신 맨 앞에 온 프로그램(n 이름, c 횟수, s 초, b 잠깐 먼저 앞에 온 횟수 - 8개까지, 초 긴 것부터)
    fgSw: num(o.fgSw), fgBrief: num(o.fgBrief),
    fgApps: (Array.isArray(o.fgApps) ? o.fgApps : o.fgApps && typeof o.fgApps === 'object' ? [o.fgApps] : []).filter(function (x) { return x && typeof x === 'object' && x.n; }).slice(0, 8).map(function (x) { var r = pick(x, ['c', 's', 'b']); r.n = String(x.n).slice(0, 40); if (x.pb === 1 || x.pb === true) r.pb = 1; return r; }),
    pmMode: o.pmMode === 'live' || o.pmMode === 'file' ? o.pmMode : null, pmCalc: o.pmCalc === 'cs' || o.pmCalc === 'ps' ? o.pmCalc : null,
    cpuName: str(o.cpuName), gpuName: str(o.gpuName), ramGB: num(o.ramGB), hz: num(o.hz), resW: num(o.resW), resH: num(o.resH),
    // hz·resW·resH: 측정 중 게임 화면 모드(전체 화면 게임이 바꾼 값), hzMax: 그 해상도에서 모니터 최고 주사율(못 찾으면 어느 해상도든 최고), hzMaxAny: 어느 해상도든 최고
    hzMax: num(o.hzMax), hzMaxAny: num(o.hzMaxAny),
    // hzDesk·deskW·deskH: 같은 모니터의 바탕 화면 모드(윈도우 디스플레이 설정에 저장된 값)
    hzDesk: num(o.hzDesk), deskW: num(o.deskW), deskH: num(o.deskH),
    // 측정 중 함께 돈 프로그램: CPU %(전체 CPU 대비)·영상 인코더 %·화면 그리기 fps, ac = 안티치트(끄라고 하지 않음)
    bg: (Array.isArray(o.bg) ? o.bg : o.bg && typeof o.bg === 'object' ? [o.bg] : []).filter(function (b) { return b && typeof b === 'object' && b.name; }).slice(0, 8).map(function (b) { var r = pick(b, ['cpu', 'enc', 'fps']); r.name = String(b.name).slice(0, 60); r.label = str(b.label).slice(0, 40); r.ac = b.ac === true || GT_AC_RX.test(r.name); return r; }),
    // 프로그램별 CPU 를 어떻게 셌는지: perf 성능 카운터, proc 프로세스 목록(성능 카운터 고장 - 보호된 프로그램이 빠질 수 있음), none 못 셈, nogame 게임을 못 찾아 안 셈
    bgCpu: ['perf', 'proc', 'none', 'nogame'].indexOf(o.bgCpu) >= 0 ? o.bgCpu : null,
    fps: o.fps && typeof o.fps === 'object' ? pick(o.fps, ['frames', 'avg', 'low1', 'low01', 'p50ms', 'p99ms', 'maxms', 'stutters', 'stutterPerMin', 'stutterTimePct', 'below60Pct', 'smoothPct', 'roughPct', 'freezeN', 'freezeMaxMs', 'pauseS', 'capFps', 'exS']) : null,
    gpuBusyPct: num(o.gpuBusyPct), cpuBusyPct: num(o.cpuBusyPct), bottleneck: str(o.bottleneck),
    // PresentMon 표시 정보: 표시 방식·수직 동기화·찢김 허용·화면에 못 나간 프레임·애니메이션 오차
    present: o.present && typeof o.present === 'object' ? (function (x) { var r = pick(x, ['modePct', 'droppedPct', 'displayedFps', 'animErrMs']); r.mode = /^[A-Za-z :]{3,60}$/.test(x.mode || '') ? x.mode : ''; r.vsync = typeof x.vsync === 'boolean' ? x.vsync : null; r.tearing = typeof x.tearing === 'boolean' ? x.tearing : null; return r; })(o.present) : null,
    latency: o.latency && typeof o.latency === 'object' ? pick(o.latency, ['n', 'med', 'p95']) : null,
    cpu: pick(o.cpu, ['avg', 'max', 'coreAvg', 'coreMax', 'clockStart', 'clockEnd']), gpu: (function () { var gg = pick(o.gpu, ['utilAvg', 'utilMax', 'tempAvg', 'tempMax', 'powerAvg', 'powerMax', 'powerLimit', 'fanMax', 'clockStart', 'clockEnd', 'vramUsedMax', 'vramUsedAvg', 'vramTotal', 'memClockAvg', 'powerCapPct', 'thermalPct', 'hwSlowPct', 'pcieWidth', 'pcieWidthMax']); var sg = o.gpu && typeof o.gpu === 'object' ? o.gpu : {}; gg.pstate = /^P\d{1,2}$/.test(sg.pstate || '') ? sg.pstate : null; gg.driver = /^[\d.]{3,20}$/.test(sg.driver || '') ? sg.driver : null; gg.nvName = str(sg.nvName).slice(0, 60); gg.pcieGen = /^\d$/.test(String(sg.pcieGen || '')) ? String(sg.pcieGen) : null; gg.pcieGenMax = /^\d$/.test(String(sg.pcieGenMax || '')) ? String(sg.pcieGenMax) : null; return gg; })(), mem: pick(o.mem, ['avg', 'max']),
    ping: { gwHost: str(p.gwHost), extHost: str(p.extHost), gsHost: str(p.gsHost), gw: ps(p.gw), ext: ps(p.ext), gs: ps(p.gs) },
    // 저장 장치 응답(ms, 읽기·쓰기 한 번에 걸린 평균 - 물리 디스크마다 구해 가장 느린 값, 하는 일이 없던 초는 빼고): 평균·최고
    disk: o.disk && typeof o.disk === 'object' ? pick(o.disk, ['latAvg', 'latMax']) : null,
    // 멈춤 기록: 게임 화면이 0.2초 넘게 멈춘 때(12개까지 - Alt+Tab 이 아닌 것부터 긴 순서로 고름, 시간순) — t 멈추기 시작한 때(측정 시작부터 초), ms 멈춘 시간,
    //  그때 상태(CPU·메모리 %, 저장 장치 응답 ms, 게이트웨이 핑 ms(-1 = 손실), 그래픽 °C), why 짐작되는 원인(FRZ_WHY). frzN: 0.2초 넘게 멈춘 횟수 전체,
    //  frzAwN: 그중 게임 창을 내려서 멈춘 것. 예전 결과·FPS 를 못 잰 결과는 null. fg: 그때 맨 앞이던 프로그램(맨 앞 창 감시), pop: 다른 프로그램 창이
    //  잠깐 앞에 온(알림·팝업 창) 때의 멈춤이면 먼저 앞에 온 프로그램
    frz: o.frz == null ? null : (Array.isArray(o.frz) ? o.frz : [o.frz]).filter(function (z) { return z && typeof z === 'object'; }).slice(0, 12).map(function (z) { var r = pick(z, ['t', 'ms', 'cpu', 'mem', 'dlat', 'gw', 'temp']); r.why = (Array.isArray(z.why) ? z.why : z.why == null ? [] : [z.why]).filter(function (w) { return ownKey(FRZ_WHY, w); }).slice(0, 10); if (z.fg) r.fg = String(z.fg).slice(0, 40); if (z.pop) r.pop = String(z.pop).slice(0, 40); return r; }).filter(function (z) { return z.t != null && z.ms > 0; }),
    frzN: num(o.frzN), frzAwN: num(o.frzAwN),
    // frz1N·frz1Ms: 1초 넘게 멈춘 때 중 게임 창을 내려 둔(Alt+Tab) 때가 아닌 것의 횟수·가장 긴 ms(fps.freezeN 은 Alt+Tab 때도 셈). 예전 결과는 null.
    //  frz1Pop: 1초 넘게 멈춘 때 중 다른 프로그램 창이 잠깐 앞에 온(알림·팝업 창 - Alt+Tab 때에 들어감) 때의 횟수
    frz1N: num(o.frz1N), frz1Ms: num(o.frz1Ms), frz1Pop: num(o.frz1Pop),
    // 측정 중 윈도우 이벤트(원본·번호별로 묶음: k 종류(EV_K), src 원본, id 번호, lv 1 위험·2 오류·3 경고, t 처음 시각(측정 시작부터 초), n 횟수, msg 첫 줄,
    //  exe 프로그램 응답 없음·오류 종료의 프로그램 이름 - 프로그램별로 따로 묶음). 못 읽었거나 예전 결과면 null
    ev: o.ev == null ? null : (Array.isArray(o.ev) ? o.ev : [o.ev]).filter(function (x) { return x && typeof x === 'object' && ownKey(EV_K, x.k); }).slice(0, 12).map(function (x) { var r = pick(x, ['id', 'lv', 't', 'n']); r.k = x.k; r.src = str(x.src).slice(0, 60); r.msg = str(x.msg); var ex = str(x.exe).trim(); if (x.k === 'app' && EXE_RX.test(ex)) r.exe = ex; return r; }),
    // evN: 종류별 횟수(종류 안의 모든 원본을 합쳐 서로 다른 초의 수 - 12묶음에서 잘린 것도 셈), evErr: 이벤트 로그를 못 읽었거나 일부만 읽음
    evN: o.evN && typeof o.evN === 'object' && !Array.isArray(o.evN) ? (function (x) { var r = {}, any = false; Object.keys(EV_K).forEach(function (k) { var n = ownKey(x, k) ? num(x[k]) : null; if (n > 0) { r[k] = Math.round(n); any = true; } }); return any ? r : null; })(o.evN) : null,
    evErr: o.evErr === true,
    tl: { vram: arrN(t.vram), power: arrN(t.power), clk: arrN(t.clk), fps: arrN(t.fps), ftMax: arrN(t.ftMax), cpu: arrN(t.cpu), core: arrN(t.core), gpu: arrN(t.gpu), temp: arrN(t.temp), mem: arrN(t.mem), gw: arrN(t.gw), ext: arrN(t.ext), disk: arrN(t.disk) },
    verdicts: (Array.isArray(o.verdicts) ? o.verdicts : o.verdicts == null ? [] : [o.verdicts]).slice(0, 24).map(function (v) { return String(v).slice(0, 300); })
  };
}
function gtId(g) { return [g.computer, g.time, g.app].join('|'); }
function addGameTests(list) {
  var n = 0;
  list.forEach(function (g) {
    var id = gtId(g);
    gtests = gtests.filter(function (x) { return gtId(x) !== id; });
    gtests.push(g); n++;
  });
  fpsAddTests(list); // 실측 FPS 데이터에도 쌓음(실전 테스트 기록을 지워도 데이터는 남음)
  gtests.sort(function (a, b) { return String(b.time).localeCompare(String(a.time)); });
  gtests = gtests.slice(0, 120);
  gtSlim();
  saveKey('games', GT_KEY, gtests);
  return n;
}
// 저장 공간: 시간별 그래프(tl)는 최근 60개 테스트, 그리고 최근 것부터 모두 합쳐 1만 8천 칸(5분 측정 60개 분량 - 멈출 때까지 측정은 한 개에 600칸까지)까지만
// 남김(오래된 기록은 숫자 결과만). 바뀌었으면 true
function gtSlim() {
  var ch = false, pts = 0;
  gtests.forEach(function (g, i) {
    if (!g || !g.tl) return;
    var n = 0; Object.keys(g.tl).forEach(function (k) { if (Array.isArray(g.tl[k]) && g.tl[k].length > n) n = g.tl[k].length; });
    pts += n;
    if (i >= 60 || pts > 18000) { g.tl = null; g.tlCut = true; ch = true; }
  });
  return ch;
}
// 이 실전 테스트가 어떤 게임인지, 같은 부품(그래픽+CPU·해상도)의 다른 실측 기록과 비교
function gtExpect(g) {
  var gid = gameIdOf(g.app), game = GAMES.filter(function (x) { return x.id === gid; })[0];
  if (!game) return null;
  var sp = { gpu: gtGpuMatch(g), cpu: matchCpu(g.cpuName || '') };
  var peer = fpsLookup(gid, sp, resKeyOf(g.resH), String(gtId(g)).slice(0, 160));
  // 같은 그래픽+CPU·같은 해상도 기록과만 비교(다른 해상도와 비교하면 QHD 좌석에 잘못된 '낮음' 경고가 남)
  return { game: game, peer: peer && peer.exact && peer.resMatch ? peer : null };
}
function gtPrev(g) {
  var who = function (x) { return x.seat ? 'seat:' + normSeat(x.seat) : 'pc:' + String(x.computer || '').toUpperCase(); };
  var gid = gameIdOf(g.app) || String(g.app).toLowerCase();
  return gtests.filter(function (x) { return x !== g && who(x) === who(g) && (gameIdOf(x.app) || String(x.app).toLowerCase()) === gid && String(x.time) < String(g.time); })
    .sort(function (a, b) { return String(b.time).localeCompare(String(a.time)); })[0] || null;
}
// FPS·CPU·그래픽 값이 하나도 없으면 '정상'이 아니라 판단 불가(목록·상세 같은 기준)
// PresentMon 표시 방식 → 쉬운 말
function presentModeKo(m) {
  if (/Hardware: Legacy/.test(m)) return '전체 화면';
  if (/Independent Flip/.test(m)) return '전체 화면급(독립 플립)';
  if (/Composed: Flip/.test(m)) return '창·테두리 없는 창';
  if (/Copy/.test(m)) return '창 모드(복사, 느림)';
  return m;
}
// 함께 돈 프로그램 이름(쉬운 이름), 조건에 맞는 것 3개까지 '이름 값단위' 로
function gtBgName(b) { return b.name + (b.label ? '(' + b.label + ')' : ''); }
function gtBgList(g, f, k, unit) { return (g.bg || []).filter(f).slice(0, 3).map(function (b) { return gtBgName(b) + ' ' + (unit === 'fps' ? '약 ' + Math.round(b[k]) + 'fps' : fmt(b[k]) + unit); }).join(', '); }
function gtNoData(g) { return !g.fps && g.cpu.avg == null && g.gpu.utilAvg == null; }
// 게임 창이 맨 앞이던 때만으로 다시 낸 것인지(usageExK) - 안내 문구가 다시 낸 것만 말하게
function ukHas(g, k) { return Array.isArray(g.usageExK) && g.usageExK.indexOf(k) >= 0; }
function gtProblems(g) {
  var out = [];
  var e = gtExpect(g);
  // 게임·드라이버 FPS 제한(흔한 값·모니터 주사율·리플렉스 자동 제한, 프레임 시간이 일정한 값)에 걸려 있으면 낮아도 정상
  var capAt = capOf(g), capped = capAt != null;
  // 게임 화면이 모니터 최고 주사율보다 낮게 나옴(점검 프로그램 판정과 같은 기준): 바탕 화면 주사율 자체가 낮음(창 모드 게임은 바탕 화면을 따라감) /
  // 바탕 화면은 높은데 전체 화면 게임이 낮은 주사율로 바꿈 / 늘려 쓰는 해상도(4:3 등)에서 모니터가 높은 주사율을 못 냄 / 바탕 화면과 같은 해상도인데 낮음(케이블·단자 한계)
  // 60Hz 대면 고칠 것, 그보다 높으면(165Hz 모니터에 144Hz 등) 확인 — PC 점검의 바탕 화면 주사율 판정과 같은 단계
  var hzLv = g.hz <= 61 ? 'bad' : 'warn';
  // 그 해상도 최고가 모니터 최고보다 낮으면(듀얼 모드 모니터 등) '이 해상도 최고'로
  var topW = g.hzMaxAny > g.hzMax ? '이 해상도 최고 ' : '모니터 최고 ';
  if (g.hz && g.hzMax >= 100 && g.hz <= g.hzMax - 10) {
    if (g.hzDesk && g.hzDesk <= g.hz + 2) out.push({ id: 'gt-hzdesk', lv: hzLv, t: '바탕 화면 주사율이 ' + g.hzDesk + 'Hz로 되어 있음 (' + topW + g.hzMax + 'Hz)', short: '바탕 화면 주사율 낮음', fix: '바탕 화면 우클릭 → 디스플레이 설정 → 고급 디스플레이 → 새로 고침 빈도를 ' + g.hzMax + 'Hz로 바꾸세요. 창 모드(테두리 없는 창) 게임은 바탕 화면 주사율을 따라가요. 노하드 매장은 서버 이미지에서 바꿔야 다음 부팅에도 남아요.' });
    else out.push({ id: 'gt-hz', lv: hzLv, t: '게임 화면이 ' + g.hz + 'Hz로 나옴 (' + (g.hzDesk ? '바탕 화면 ' + g.hzDesk + 'Hz, ' : '') + topW + g.hzMax + 'Hz)', short: '게임 주사율 낮음', fix: '전체 화면 게임이 주사율을 낮춰 실행됐어요. 게임 옵션의 화면 주사율(새로 고침 빈도)을 가장 높게 하고, NVIDIA 제어판 → 3D 설정 관리 → 선호하는 재생 빈도: 사용 가능한 최고 빈도로 바꾸세요.' + (g.hzDesk ? '' : ' 바탕 화면 주사율도 낮으면 디스플레이 설정 → 고급 디스플레이에서 최고로 바꾸세요.') });
  } else if (g.hz && g.hzMaxAny >= 100 && g.hzMax > 1 && g.hzMax < 100 && g.hz <= g.hzMaxAny - 10) {
    var resT = (g.resW || '?') + 'x' + (g.resH || '?');
    if (g.deskW && g.resW === g.deskW && g.resH === g.deskH) out.push({ id: 'gt-hzlink', lv: hzLv, t: '바탕 화면과 같은 해상도 ' + resT + '에서 ' + g.hzMax + 'Hz까지만 나옴 (다른 해상도는 ' + g.hzMaxAny + 'Hz까지)', short: '케이블·단자 주사율 제한', fix: '모니터 기본 해상도에서 높은 주사율이 안 나오면 케이블·단자 한계인 경우가 많아요. DP 케이블로 그래픽카드의 DP 단자에 연결하세요(HDMI는 2.0 이상 케이블·단자). 바탕 화면 해상도가 모니터 기본(권장) 해상도인지도 확인하세요.' });
    else out.push({ id: 'gt-hzres', lv: hzLv, t: '게임 해상도 ' + resT + '에서는 ' + g.hzMax + 'Hz까지만 나옴 (모니터 최고 ' + g.hzMaxAny + 'Hz)', short: '늘린 해상도 주사율 제한', fix: '늘려 쓰는 해상도(4:3 등)를 모니터가 직접 늘리면 60Hz까지만 되는 경우가 많아요. NVIDIA 제어판 → 바탕 화면 크기 및 위치 조정 → 크기 조정 모드: 전체 화면, 크기 조정 수행: GPU, "게임 및 프로그램에서 설정한 크기 조정 모드 무시" 체크 → 적용한 뒤 게임에서 ' + g.hzMaxAny + 'Hz를 고르세요(늘린 화면 그대로). AMD는 AMD Software → 디스플레이 → GPU 스케일링 켬, 스케일링 모드: 전체 패널. 늘려 쓰지 않는 좌석이면 게임 해상도를 모니터 기본 해상도로 바꿔도 돼요. 모니터 기본 해상도에서도 높은 주사율이 안 나오면 케이블·단자 한계예요: DP 케이블로 그래픽카드 DP 단자에 연결하세요.' });
  }
  // 60~165 에 묶이고 모니터가 더 빠르면 보통 게임 옵션 FPS 제한·수직 동기화 설정(200·240·300 은 게임 엔진 상한이라 알리지 않음)
  if (capAt && g.hz && capAt <= 165 && capAt < g.hz * 0.9) out.push({ id: 'gt-cap', lv: 'warn', t: 'FPS가 ' + capAt + '에 묶여 있음 (' + (g.hzMax ? '게임 화면 ' : '모니터 ') + g.hz + 'Hz)', short: 'FPS 제한', fix: '게임 옵션의 FPS 제한·수직 동기화(V-Sync), 그래픽 드라이버의 최대 프레임 속도 설정을 확인하세요. 모니터 주사율까지 올리면 더 부드러워요.' });
  if (g.fps && e && e.peer && e.peer.n >= 3 && g.fps.avg < e.peer.avg * 0.75 && !capped) out.push({ id: 'gt-low', lv: 'warn', t: '같은 부품 실측보다 많이 낮음 (' + Math.round(g.fps.avg) + ' / 다른 ' + e.peer.n + '회 중간값 ' + e.peer.avg + 'fps)', short: '실전 FPS 낮음', fix: '같은 그래픽카드·CPU 다른 좌석보다 낮아요. 발열·전원 옵션·그래픽 드라이버·백그라운드 프로그램·게임 옵션(해상도·그래픽 설정)을 비교해 보세요.' });
  // 표시 방식(PresentMon): 창 모드 복사 방식은 FPS·입력 지연 손해가 큼
  // 'Hardware: Legacy Copy to front buffer' 는 전체 화면(DWM 을 거치지 않음) → 창 모드 복사는 Composed: Copy 만
  if (g.present && /^Composed: Copy/.test(g.present.mode)) out.push({ id: 'gt-winmode', lv: 'warn', t: '게임이 창 모드(복사 방식)로 실행됨', short: '창 모드 실행', fix: '게임 옵션에서 화면 모드를 전체 화면으로 바꾸세요. 창 모드(복사 방식)는 FPS가 떨어지고 입력 지연이 늘어요.' });
  if (g.present && g.present.vsync && g.fps && g.hz && g.fps.avg < g.hz * 0.9) out.push({ id: 'gt-vsync', lv: 'warn', t: '수직 동기화(V-Sync) 켜짐 · FPS ' + fmt(g.fps.avg) + ' < ' + g.hz + 'Hz', short: '수직 동기화 켜짐', fix: 'FPS가 주사율보다 낮을 때 수직 동기화가 켜져 있으면 프레임이 반토막 나거나 입력 지연이 커져요. 게임 옵션과 그래픽 드라이버(수직 동기화: 끄기 또는 앱 설정)에서 끄세요.' });
  if (g.present && g.present.droppedPct >= 10 && g.fps && g.hz && g.fps.avg < g.hz) out.push({ id: 'gt-drop', lv: 'warn', t: '화면에 못 나간 프레임 ' + fmt(g.present.droppedPct) + '%', short: '표시 안 된 프레임', fix: 'FPS가 주사율보다 낮은데도 프레임이 버려지고 있어요. 전체 화면 모드, 수직 동기화 끄기, 오버레이 프로그램(녹화·메신저) 종료를 확인하세요.' });
  if (g.latency && g.latency.med >= 50) out.push({ id: 'gt-lat', lv: 'warn', t: '입력 지연(마우스·키보드→화면) 중간 ' + fmt(g.latency.med) + 'ms', short: '입력 지연 큼', fix: '게임 옵션의 저지연 모드(엔비디아 리플렉스·AMD 안티랙), 전체 화면, 수직 동기화 끄기를 확인하세요. FPS가 낮아도 지연이 커져요.' });
  if (g.fps && g.fps.stutterTimePct >= 2 && !(g.fps.stutterPerMin >= 6)) out.push({ id: 'gt-stuttime', lv: 'warn', t: '끊긴 프레임이 전체 시간의 ' + fmt(g.fps.stutterTimePct, 1) + '%', short: '큰 멈춤', fix: '횟수는 적어도 한 번에 오래 멈췄어요. 저장 장치(노하드면 서버 디스크·네트워크), 백그라운드 프로그램, 게임 첫 실행 시 셰이더 컴파일 여부를 확인하세요.' });
  // 1초 넘게 멈춘 화면(5초 넘는 공백은 FPS 계산에서 빠짐): 게임을 내려 둔 시간이 아니면 저장 장치·램·드라이버 문제
  //  (게임 창이 맨 앞에 없던 시간은 다른 프로그램 창이 잠깐 앞에 온 때 찍힌 초(awayPopS - 아래 알림 창 확인)를 빼고 3초 이상 - 점검 프로그램 판정과 같게)
  var away = g.awayS - (g.awayPopS > 0 ? g.awayPopS : 0) >= 3;
  // 멈춤 기록(0.2초 넘게 멈춘 때 - 게이트웨이가 핑에 답하지 않은 측정은 '게이트웨이 핑 손실'을 뺀 것) 중 게임 창이 맨 앞이던 때.
  // 1초 넘게 멈춘 때가 모두 게임 창을 내려 둔 때였는지: 점검 프로그램이 센 Alt+Tab 이 아닌 횟수(frz1N - 기록이 12개로 잘려도 셈),
  // 없으면 기록에 있는 1초 넘는 멈춤으로, 그것도 없으면(예전 결과) 내려 둔 시간으로
  var frzL = frzOf(g);
  var frzOn = frzL.filter(function (z) { return z.why.indexOf('away') < 0; });
  var frzBig = frzL.filter(function (z) { return z.ms >= 1000; });
  var frzAllAway = g.frz1N != null ? g.frz1N === 0 : frzBig.length ? frzBig.every(function (z) { return z.why.indexOf('away') >= 0; }) : null;
  var frzAway = frzAllAway != null ? frzAllAway : away;
  // 제목의 횟수·가장 긴 시간은 Alt+Tab 때를 빼고(뺀 게 있으면 몇 번 뺐는지 - 점검 프로그램 판정과 같은 문구)
  //  다른 프로그램 창이 잠깐 앞에 온(알림·팝업 창) 때의 멈춤(frz1Pop)이 있으면 '게임 창이 뒤에 있던 때'로 묶고 '문제 아니에요' 대신 그 프로그램을 보라고 함
  var fzN = g.fps ? g.fps.freezeN : null, fzMs = g.fps ? g.fps.freezeMaxMs : null, fzEx = '', pop1 = g.frz1Pop > 0 ? g.frz1Pop : 0;
  if (g.frz1N > 0 && fzN > g.frz1N) { fzEx = ', ' + (pop1 ? '게임 창이 뒤에 있던' : '게임 창을 내려 둔') + ' 때 ' + (fzN - g.frz1N) + '번은 뺌'; fzN = g.frz1N; if (g.frz1Ms > 0) fzMs = g.frz1Ms; }
  if (g.fps && g.fps.freezeN >= 1) out.push({ id: 'gt-freeze', lv: frzAway ? 'warn' : 'bad', t: '게임 화면이 1초 넘게 멈춤 ' + fzN + '번 (가장 길게 ' + fmt(fzMs / 1000, 1) + '초' + fzEx + ')', short: '화면 멈춤', fix: frzAllAway ? (pop1 ? (pop1 >= g.fps.freezeN ? '1초 넘게 멈춘 때는 다른 프로그램 창이 잠깐 게임 창 앞에 온 때예요. 직접 바꾼 게 아니면 아래 확인에 나온 프로그램의 알림을 끄거나 시작 프로그램에서 빼세요(안티치트·PC방 관리 프로그램은 알림 설정만).' : '1초 넘게 멈춘 때는 모두 게임 창이 뒤에 있던 때예요. 그중 ' + pop1 + '번은 다른 프로그램 창이 잠깐 게임 창 앞에 온 때라, 직접 바꾼 게 아니면 아래 확인에 나온 프로그램의 알림을 끄거나 시작 프로그램에서 빼세요(안티치트·PC방 관리 프로그램은 알림 설정만). 나머지는 게임 창을 내려 둔(Alt+Tab) 때라 문제 아니에요.') : '1초 넘게 멈춘 때는 모두 게임 창을 내려 둔(Alt+Tab) 때라 문제 아니에요. 게임만 하면서 다시 재면 확실해요.') : frzAway ? '측정 중 게임 창을 내려 둔(Alt+Tab) 시간이 있어요. 그때 멈춘 거라면 문제 아니에요. 게임만 하면서 다시 재 보세요.' : '저장 장치(노하드면 서버 디스크·네트워크), 램 부족, 그래픽 드라이버 오류를 확인하세요. 이벤트 뷰어(Windows 로그 → 시스템)에 \'디스플레이 드라이버 응답 중지\'(nvlddmkm·amdkmdag) 기록이 있으면 드라이버를 다시 설치하세요.' });
  // 다른 프로그램 창이 잠깐 게임 창 앞에 온 때(알림·팝업 창이 포커스를 뺏은 때 - 1초마다 기록이 봤든 못 봤든): 1초 넘는 멈춤을 낸 프로그램(멈춤 기록의 pop)
  //  먼저, 그다음 먼저 앞에 온 횟수가 많은 것부터(같으면 오래 앞이던 것·이름 순 - 점검 프로그램 판정과 같은 차례). 이 점검 프로그램 창은 빼고.
  //  안티치트는 이름에 표시하고, 안티치트·PC방 관리 프로그램은 빼지 말고 알림 설정만 보라고(함께 돈 프로그램 확인과 같게)
  //  점검 프로그램이 모든 멈춤으로 표시한 pb 를 먼저 씀(멈춤 기록은 12개까지만 와서 다시 세면 다를 수 있음 - pb 가 없던 예전 결과만 멈춤 기록으로)
  var popBig = Object.create(null); (g.fgApps || []).forEach(function (x) { if (x.pb) popBig[x.n] = 1; }); (g.frz || []).forEach(function (z) { if (z.pop && z.ms >= 1000) popBig[z.pop] = 1; });
  var fgB = (g.fgApps || []).filter(function (x) { return x.b > 0 && x.n !== '점검 프로그램 창'; }).sort(function (x, y) { return ((popBig[y.n] ? 1 : 0) - (popBig[x.n] ? 1 : 0)) || (y.b - x.b) || ((y.s || 0) - (x.s || 0)) || String(x.n).toLowerCase().localeCompare(String(y.n).toLowerCase()); });
  if (g.fgBrief > 0 && fgB.length) out.push({ id: 'gt-fgsteal', lv: 'warn', t: '측정 중 다른 프로그램 창이 잠깐 게임 창 앞에 옴 (' + fgB.slice(0, 3).map(function (x) { return fgName(x.n) + ' ' + fmt(x.b) + '번'; }).join(', ') + ')', short: '다른 창이 잠깐 앞에', fix: '메신저·업데이트·광고 같은 프로그램의 알림·팝업 창이 게임 창 앞에 뜨면 끊기거나 전체 화면이 풀려요. 직접 바꾼 게 아니면 그 프로그램의 알림을 끄거나 시작 프로그램에서 빼세요. 안티치트·PC방 관리 프로그램은 빼지 말고 그 프로그램의 알림 설정만 확인하세요.' + (g.fps && g.fps.exS != null ? ' 그 때는 FPS·1% 최저·끊김 계산에서 뺐어요.' : '') });
  if (away) out.push({ id: 'gt-away', lv: 'warn', t: '측정 중 ' + g.awayS + '초 동안 게임 창이 맨 앞에 없었음', short: '측정 중 다른 창', fix: (g.fps && g.fps.exS != null && g.usageExS != null ? 'Alt+Tab 등으로 다른 창을 본 동안은 FPS·1% 최저·끊김·' + (ukHas(g, 'pw') ? '사용률·전력' : '사용률') + ' 계산에서 뺐어요(그래프에는 그대로 나와요).' : g.fps && g.fps.exS != null ? 'Alt+Tab 등으로 다른 창을 본 동안의 프레임은 FPS·1% 최저·끊김 계산에서 뺐지만 사용률·온도에는 섞였을 수 있어요.' : g.usageExS != null ? 'Alt+Tab 등으로 다른 창을 본 동안은 ' + (ukHas(g, 'pw') ? '사용률·전력' : '사용률') + ' 계산에서 뺐어요' + (g.fps ? '(FPS는 그동안 낮게 기록됐을 수 있어요).' : '.') : 'Alt+Tab 등으로 다른 창을 보면 그동안 FPS·사용률이 낮게 기록돼요.') + ' 측정 중에는 게임만 하고 다시 재세요.' + (fpsAway(g) ? ' 이 기록은 실측 FPS 데이터에 넣지 않았어요.' : '') });
  if (g.fps && g.fps.roughPct >= 10) out.push({ id: 'gt-rough', lv: 'warn', t: '프레임 시간이 고르지 않음 (8ms 넘게 튄 프레임 ' + fmt(g.fps.roughPct, 1) + '%)', short: '프레임 불균일', fix: '평균 FPS가 높아도 화면이 덜컥거려 보여요. 게임 FPS 제한을 모니터 주사율 근처로 걸거나, 백그라운드 프로그램·전원 옵션(고성능)을 확인하세요.' });
  // 1% 최저가 평균의 절반 미만: 평균은 높아도 순간 급락(점검 프로그램 판정과 같은 기준)
  if (g.fps && g.fps.low1 > 0 && g.fps.avg > 0 && g.fps.low1 < g.fps.avg * 0.5) out.push({ id: 'gt-dip', lv: 'warn', t: '1% 최저 ' + fmt(g.fps.low1) + 'fps가 평균(' + fmt(g.fps.avg) + 'fps)의 절반 미만', short: '순간 프레임 급락', fix: '평균은 괜찮아도 순간적으로 프레임이 크게 떨어져요. 저장 장치(노하드면 서버 디스크·네트워크), 램 사용량, 백그라운드 프로그램, 게임을 처음 켰을 때의 셰이더 컴파일 여부를 확인하세요.' });
  if (g.fps && g.fps.stutterPerMin >= 6) out.push({ id: 'gt-stut', lv: 'warn', t: '게임 중 끊김 분당 ' + g.fps.stutterPerMin + '회', short: '게임 끊김', fix: '저장 장치 상태(노하드면 서버 디스크·네트워크 부하), 램 사용량, 백그라운드 프로그램을 확인하세요.' });
  if (g.cpu.clockStart && g.cpu.clockEnd && g.cpu.clockEnd < g.cpu.clockStart * 0.85 && !(g.cpu.coreAvg < 50)) out.push({ id: 'gt-cpuclk', lv: 'bad', t: '게임 중 CPU 클럭 저하 (' + fmt(g.cpu.clockStart) + '→' + fmt(g.cpu.clockEnd) + 'MHz)', short: 'CPU 클럭 저하', fix: 'K 없는 인텔 CPU는 BIOS 장기 전력 제한(PL1)이 65W로 묶여 있는 경우가 많아요. HWiNFO로 PL1을 확인하고 쿨러에 맞게 95~150W로 올리세요. CPU 온도가 95°C 근처면 쿨러·서멀을 점검하세요.' });
  // nvidia-smi: 클럭 제한 이유·VRAM·PCIe
  if (g.gpu.thermalPct >= 10) out.push({ id: 'gt-therm', lv: 'bad', t: '그래픽카드가 발열로 클럭을 낮춘 시간 ' + fmt(g.gpu.thermalPct) + '%', short: '그래픽 발열 제한', fix: '먼지 청소, 그래픽카드·케이스 팬 동작, 서멀 패드·그리스를 확인하세요. 실측 FPS가 같은 부품보다 낮게 나오는 흔한 원인이에요.' });
  if (g.gpu.hwSlowPct >= 5) out.push({ id: 'gt-hwslow', lv: 'bad', t: '그래픽카드 하드웨어 감속 ' + fmt(g.gpu.hwSlowPct) + '%', short: '그래픽 HW 감속', fix: '그래픽카드 보조 전원 케이블(8핀·12VHPWR)이 끝까지 꽂혔는지, 파워 용량·노후를 확인하세요. 발열이 심해도 생겨요.' });
  if (g.gpu.vramUsedMax && g.gpu.vramTotal && g.gpu.vramUsedMax >= g.gpu.vramTotal * 0.95) out.push({ id: 'gt-vram', lv: 'warn', t: '그래픽 메모리(VRAM) 거의 가득 참 (' + fmt(g.gpu.vramUsedMax) + '/' + fmt(g.gpu.vramTotal) + 'MB)', short: 'VRAM 부족', fix: '게임 옵션에서 텍스처 품질을 한 단계 낮추세요. 끊김(스터터)의 원인이 될 수 있어요.' });
  if (g.gpu.pcieWidth && g.gpu.pcieWidthMax && g.gpu.pcieWidth < g.gpu.pcieWidthMax) out.push({ id: 'gt-pcie', lv: 'warn', t: '그래픽카드 PCIe 연결 x' + g.gpu.pcieWidth + ' (최대 x' + g.gpu.pcieWidthMax + ')', short: 'PCIe 레인 부족', fix: '그래픽카드를 메인보드 첫 번째(CPU 쪽) 슬롯에 끝까지 꽂았는지, 라이저 케이블·슬롯 먼지를 확인하세요.' });
  if (g.gpu.tempMax >= 85) out.push({ id: 'gt-hot', lv: 'bad', t: '게임 중 그래픽 ' + g.gpu.tempMax + '°C', short: '게임 중 과열', fix: '먼지 청소, 그래픽카드·케이스 팬 확인, 서멀 재도포.' });
  if (g.gpu.clockStart && g.gpu.clockEnd && g.gpu.clockEnd < g.gpu.clockStart * 0.9 && g.gpu.tempMax >= 80) out.push({ id: 'gt-thr', lv: 'bad', t: '발열로 그래픽 클럭 저하(' + g.gpu.clockStart + '→' + g.gpu.clockEnd + 'MHz)', short: '스로틀링', fix: '냉각을 개선해야 해요. 먼지·팬·서멀 확인.' });
  if (g.ping.gw && (g.ping.gw.loss >= 100 || g.ping.gw.avg == null)) out.push({ id: 'gt-gwnone', lv: 'warn', t: '게임 중 게이트웨이 핑 응답 없음', short: '게이트웨이 핑 차단', fix: '공유기·스위치가 핑(ICMP)을 막아 둔 경우가 많아요. 게임이 정상이었다면 무시해도 되고, 끊김이 있었다면 랜선·허브 포트를 확인하세요.' });
  else if (g.ping.gw && (g.ping.gw.loss >= 2 || g.ping.gw.avg > 5)) out.push({ id: 'gt-gw', lv: 'bad', t: '게임 중 게이트웨이 핑 이상 (평균 ' + g.ping.gw.avg + 'ms, 손실 ' + g.ping.gw.loss + '%)', short: '게임 중 내부망', fix: '랜선·허브 포트·랜카드를 확인하세요.' });
  if (g.ping.ext && g.ping.ext.loss >= 100) out.push({ id: 'gt-extnone', lv: 'warn', t: '게임 중 외부(KT DNS) 핑 응답 없음', short: '외부 핑 응답 없음', fix: '매장 방화벽이 핑(ICMP)을 막았거나 인터넷이 끊긴 상태예요. 게임이 정상이었다면 핑 차단이니 무시해도 돼요.' });
  else if (g.ping.ext && (g.ping.ext.loss >= 2 || g.ping.ext.spikes >= 3)) out.push({ id: 'gt-ext', lv: 'warn', t: '게임 중 외부 핑 불안정 (손실 ' + g.ping.ext.loss + '%' + (g.ping.ext.spikes != null ? ', 튐 ' + g.ping.ext.spikes + '회' : '') + ')', short: '게임 중 핑 튐', fix: '매장 다른 PC의 대용량 다운로드(패치) 여부, 통신사 회선을 확인하세요.' });
  if (g.mem.max >= 90) out.push({ id: 'gt-mem', lv: 'warn', t: '게임 중 메모리 ' + g.mem.max + '%', short: '게임 중 램 부족', fix: '램 증설 또는 백그라운드 프로그램 정리.' });
  // 측정 중 윈도우 이벤트: 종류마다 한 줄. 그래픽 드라이버·노하드 연결은 바로 화면 멈춤으로 이어져 고칠 것, 저장 장치·하드웨어는 오류(위험) 수준이면 고칠 것
  if (g.ev && g.ev.length) {
    var evApps = [];
    g.ev.forEach(function (x) { var m = x.k === 'app' ? x.exe || evExe(x.msg) : null; if (m && evApps.indexOf(m) < 0) evApps.push(m); });
    // 잰 게임 이름을 맨 앞에(점검 프로그램 판정과 같게)
    var gmA = String(g.app || '').toLowerCase();
    evApps = evApps.filter(function (m) { return m.toLowerCase() === gmA; }).concat(evApps.filter(function (m) { return m.toLowerCase() !== gmA; }));
    [
      ['drv', 'bad', '그래픽 드라이버 오류·응답 중지', '그래픽 드라이버 오류', '화면 멈춤·검은 화면·게임 튕김의 흔한 원인이에요. DDU로 그래픽 드라이버를 지우고 새로 설치하고, 그래픽카드 오버클럭(애프터버너 등)을 끄고, 보조 전원 케이블·파워를 확인하세요.'],
      ['iscsi', 'bad', '노하드(iSCSI) 연결 오류', '노하드 연결 오류', '노하드 서버와의 연결이 끊기거나 늦어서 그동안 게임이 멈춰요. 노하드 서버 부하(디스크·캐시·여러 좌석이 한꺼번에 게임을 켜는 때), 이 좌석 랜 케이블·스위치 포트, 랜카드 절전 기능(에너지 효율 이더넷)을 확인하세요.'],
      ['disk', 'err', '저장 장치 오류', '저장 장치 오류', 'SSD·HDD 읽기·쓰기에 오류나 재시도가 있었어요. CrystalDiskInfo로 상태(주의·나쁨)를 보고 케이블·슬롯을 확인하세요. 노하드면 서버 디스크를 확인하세요.'],
      ['whea', 'err', '하드웨어 오류 보고(WHEA)', '하드웨어 오류', 'CPU·램·그래픽카드·메인보드가 하드웨어 오류를 보고했어요. 오버클럭·XMP를 끄고 다시 재 보고, 그래픽카드·램을 다시 꽂고, 바이오스를 업데이트하세요. 고쳐진 오류(경고)가 가끔 나오는 건 큰 문제가 아니지만 게임 중에 자주 나오면 끊김의 원인이 돼요.'],
      ['mem', 'warn', '윈도우가 메모리 부족을 알림', '메모리 부족 경고', '램이 모자라 윈도우가 경고했어요(이때 프로그램이 강제로 꺼질 수 있어요). 램을 늘리거나 가상 메모리(페이지 파일)를 자동 관리로 두고 백그라운드 프로그램을 줄이세요.'],
      ['app', 'warn', '프로그램 응답 없음·오류 종료', '프로그램 멈춤·튕김', '게임이면 런처의 게임 파일 검사(복구)와 그래픽 드라이버를 확인하세요. 다른 프로그램이면 업데이트하거나 끄세요.'],
      ['nic', 'warn', '랜카드 연결 끊김·재설정', '랜카드 끊김', '랜 연결이 끊겼다 다시 붙었어요. 랜 케이블·스위치 포트를 바꿔 보고, 장치 관리자 → 랜카드 → 고급에서 에너지 효율 이더넷(EEE)·절전 기능을 끄세요.'],
      ['cpu', 'warn', '바이오스(펌웨어)가 CPU 속도를 제한함', 'CPU 속도 제한', '발열이나 전력 제한으로 CPU 속도가 낮아졌어요. CPU 쿨러·서멀, 바이오스 전원 설정(PL1)을 확인하세요.']
    ].forEach(function (q) {
      // 횟수: 종류별 횟수(evN - 같은 초에 여러 줄 남은 것은 한 번)가 있으면 그것, 예전 결과는 묶음 횟수의 합
      var l = g.ev.filter(function (x) { return x.k === q[0]; }), nN = g.evN && g.evN[q[0]] > 0 ? g.evN[q[0]] : 0; if (!l.length && !nN) return;
      var n = nN || l.reduce(function (s, x) { return s + (x.n > 0 ? x.n : 1); }, 0), worst = l.length ? Math.min.apply(null, l.map(function (x) { return x.lv > 0 ? x.lv : 3; })) : 3;
      out.push({ id: 'gt-ev-' + q[0], lv: q[1] === 'bad' || (q[1] === 'err' && worst <= 2) ? 'bad' : 'warn', t: '측정 중 ' + q[2] + ' ' + n + '번' + (q[0] === 'app' && evApps.length ? ': ' + evApps.slice(0, 3).join(', ') : '') + ' (윈도우 이벤트)', short: q[3], fix: q[4] + ' 이벤트 뷰어(Windows 로그 → 시스템·응용 프로그램)에서 같은 시각의 기록을 볼 수 있어요.' });
    });
  }
  // 멈춤 기록과 겹친 저장 장치 응답·CPU(게임 창을 내려 둔 때는 빼고. 메모리·VRAM 은 위 판정에 이미 나옴)
  var frzD = frzOn.filter(function (z) { return z.dlat >= 50; }), frzC = frzOn.filter(function (z) { return z.cpu >= 95; });
  if (frzD.length) out.push({ id: 'gt-frz-disk', lv: 'warn', t: '게임 화면이 0.2초 넘게 멈춘 때 ' + frzD.length + '번이 저장 장치 응답이 느려진 때(최고 ' + ms1(Math.max.apply(null, frzD.map(function (z) { return z.dlat; }))) + 'ms)와 겹침', short: '멈출 때 저장 장치 느림', fix: '게임이 멈춘 순간 저장 장치(노하드면 서버 디스크·네트워크)가 늦게 답했어요. 노하드는 서버 디스크·캐시 부하와 여러 좌석이 한꺼번에 게임을 켜는 시간대를 확인하고, SSD·HDD면 CrystalDiskInfo로 상태와 남은 공간을 확인하세요.' });
  if (frzC.length) out.push({ id: 'gt-frz-cpu', lv: 'warn', t: '게임 화면이 0.2초 넘게 멈춘 때 ' + frzC.length + '번이 CPU 사용률 95% 넘은 때와 겹침', short: '멈출 때 CPU 꽉 참', fix: '게임이 멈춘 순간 CPU를 다 쓰고 있었어요. 함께 돈 프로그램(백신 검사·업데이트·녹화)을 확인하고, CPU 전력 제한(PL1)·발열도 확인하세요.' });
  // 측정 중 함께 돈 프로그램(점검 프로그램 판정과 같은 기준): 끄라고 하기보다 확인하라고, 안티치트는 빼고
  var bgC = gtBgList(g, function (b) { return b.cpu >= 10 && !b.ac; }, 'cpu', '%'), bgE = gtBgList(g, function (b) { return b.enc >= 3; }, 'enc', '%'), bgF = gtBgList(g, function (b) { return b.fps >= 20; }, 'fps', 'fps');
  if (bgC) out.push({ id: 'gt-bgcpu', lv: 'warn', t: '측정 중 다른 프로그램이 CPU를 많이 씀: ' + bgC, short: '다른 프로그램 CPU', fix: '게임과 상관없는 프로그램이면 끄거나 시작 프로그램에서 빼세요. Windows 보안 검사면 게임 폴더를 검사 제외에 넣고, Windows 업데이트는 영업시간 전에 끝내 두세요. 안티치트·PC방 관리 프로그램은 그대로 두세요.' });
  if (bgE) out.push({ id: 'gt-enc', lv: 'warn', t: '그래픽카드 영상 인코더(녹화·방송) 사용: ' + bgE, short: '녹화·방송 켜짐', fix: 'NVIDIA 앱의 인스턴트 리플레이·녹화, 디스코드 화면 공유·OBS 방송을 끄세요. 켜 두면 그래픽카드 성능·메모리를 계속 써요.' });
  if (bgF) out.push({ id: 'gt-bgfps', lv: 'warn', t: '게임 말고 화면을 계속 그린 프로그램: ' + bgF, short: '다른 화면 그리기', fix: '브라우저 영상·광고 창, 움직이는 배경화면 같은 프로그램이면 끄세요. 그래픽카드를 나눠 써서 게임 FPS가 떨어져요.' });
  // 끊김·급락·낮은 FPS 조언에 측정 중 CPU를 쓴 프로그램(5% 이상, 안티치트 빼고) 이름을 붙임
  var bgS = gtBgList(g, function (b) { return b.cpu >= 5 && !b.ac; }, 'cpu', '%');
  if (bgS) out.forEach(function (p) { if (/^gt-(stut|stuttime|dip|freeze|rough|low)$/.test(p.id)) p.fix += ' 측정 중 CPU를 쓴 다른 프로그램: ' + bgS + '.'; });
  // 같은 조언에 멈춤 기록에서 같은 때 본 것(게임 창이 맨 앞이던 때, 많은 순서로)을 붙임. '1초 넘게 멈춤'은 1초 넘게 멈춘 때에 본 것만
  // (1초 넘게 멈춘 때가 모두 게임 창을 내려 둔 때면 붙이지 않음, 기록에 1초 넘는 것이 없는 예전 결과는 전체로)
  var whyTxt = function (l) { var wc = {}; l.forEach(function (z) { z.why.forEach(function (w) { wc[w] = (wc[w] || 0) + 1; }); }); return Object.keys(wc).sort(function (a, b) { return wc[b] - wc[a]; }).slice(0, 4).map(function (w) { return FRZ_WHY[w] + ' ' + wc[w] + '번'; }).join(', '); };
  var wTxt = whyTxt(frzOn), wBig = frzBig.length ? whyTxt(frzBig.filter(function (z) { return z.why.indexOf('away') < 0; })) : wTxt;
  out.forEach(function (p) { var w = p.id === 'gt-freeze' ? wBig : wTxt; if (w && /^gt-(stut|stuttime|dip|freeze|rough|low)$/.test(p.id)) p.fix += ' 멈춤 기록에서 같은 때 본 것: ' + w + '.'; });
  return out;
}
function cssVar(n) { return getComputedStyle(document.documentElement).getPropertyValue(n).trim() || '#888'; }
// 간단한 선 그래프: series = [{data, color, label}], opt = {max, unit, ref, refLabel}
function drawChart(cv, series, opt) {
  var dpr = window.devicePixelRatio || 1, W = cv.clientWidth || 600, H = cv.clientHeight || 160;
  cv.width = W * dpr; cv.height = H * dpr;
  var c = cv.getContext('2d'); c.setTransform(dpr, 0, 0, dpr, 0, 0); c.clearRect(0, 0, W, H);
  var L = 38, Rr = 8, T = 10, B = 20, w = W - L - Rr, h = H - T - B;
  var all = []; series.forEach(function (s) { s.data.forEach(function (v) { if (v != null && v >= 0) all.push(v); }); });
  var max = opt.max || Math.max(10, Math.ceil((Math.max.apply(null, all.concat([opt.ref || 0])) * 1.1) / 10) * 10);
  var n = Math.max.apply(null, series.map(function (s) { return s.data.length; }).concat([2]));
  c.font = '11px ' + cssVar('--font'); c.fillStyle = cssVar('--muted'); c.strokeStyle = cssVar('--line'); c.lineWidth = 1;
  for (var g = 0; g <= 4; g++) { var y = T + h - h * g / 4; c.beginPath(); c.moveTo(L, y); c.lineTo(L + w, y); c.stroke(); c.fillText(Math.round(max * g / 4) + (opt.unit || ''), 2, y + 4); }
  var endLab = durTxt(n * (opt.step || 1)); c.fillText('0초', L, H - 4); c.fillText(endLab, L + w - c.measureText(endLab).width, H - 4);
  if (opt.ref) { var ry = T + h - h * Math.min(1, opt.ref / max); c.setLineDash([4, 4]); c.strokeStyle = cssVar('--warn'); c.beginPath(); c.moveTo(L, ry); c.lineTo(L + w, ry); c.stroke(); c.setLineDash([]); c.fillStyle = cssVar('--warn'); c.fillText(opt.refLabel || '', L + 4, ry - 3); }
  series.forEach(function (s) {
    c.strokeStyle = s.color; c.lineWidth = 1.8; c.beginPath(); var started = false;
    s.data.forEach(function (v, i) {
      var x = L + w * i / Math.max(1, n - 1);
      if (v == null) { started = false; return; }
      if (v < 0) { c.save(); c.fillStyle = cssVar('--bad'); c.fillRect(x - 1.5, T, 3, h); c.restore(); started = false; return; } // 손실 표시
      var y = T + h - h * Math.min(1, v / max);
      if (!started) { c.moveTo(x, y); started = true; } else c.lineTo(x, y);
    });
    c.stroke();
  });
}
function renderGameTests() {
  renderFpsDb();
  $('#gtEmpty').hidden = gtests.length > 0;
  $('#gtList').innerHTML = gtests.map(function (g, i) {
    var gm = gtExpect(g), name = gm ? gm.game.name : (g.app || '게임');
    var pr = gtProblems(g), bad = pr.filter(function (p) { return p.lv === 'bad'; }).length;
    return '<button class="item" type="button" data-gt="' + i + '"' + (gtSel === i ? ' aria-current="true"' : '') + '><span class="body"><span class="t">' + esc(g.seat ? g.seat + '번 · ' : (g.computer ? g.computer + ' · ' : '')) + esc(name) + '</span><span class="s">' + esc(g.time) + ' · ' + (g.fps ? '평균 ' + fmt(g.fps.avg) + 'fps · 1% 최저 ' + fmt(g.fps.low1) + 'fps' : 'FPS 없음') + '</span></span>' + (bad ? '<span class="pill bad">고칠 것 ' + bad + '</span>' : pr.length ? '<span class="pill warn">확인 ' + pr.length + '</span>' : gtNoData(g) ? '<span class="pill">판단 불가</span>' : '<span class="pill ok">정상</span>') + '</button>';
  }).join('');
  if (gtSel == null && gtests.length) gtSel = 0;
  renderGameDetail();
}
function renderGameDetail() {
  var box = $('#gtDetail');
  var g = gtests[gtSel];
  if (!g) { box.innerHTML = ''; return; }
  var T = function (k) { return g.tl && Array.isArray(g.tl[k]) ? g.tl[k] : []; };
  var e = gtExpect(g), name = e ? e.game.name : (g.app || '게임');
  var stat = function (v, l) { return '<div class="stat"><b>' + v + '</b><span>' + l + '</span></div>'; };
  var pr = gtProblems(g);
  var h = '<div class="card stack"><div class="row between"><div class="h2">' + esc(name) + ' <span class="small muted">' + esc(g.app) + '</span></div><span class="small muted">' + esc(g.time) + ' · ' + durTxt(g.durationS) + (g.until ? ' (멈출 때까지)' : '') + (g.mErr ? ' (측정 중 오류로 일찍 끝남)' : '') + ' · ' + esc(g.seat ? g.seat + '번 좌석' : g.computer) + '</span></div>';
  if (g.trimS > 0) h += '<div class="xs muted">측정을 끝내려고 게임에서 나온 마지막 ' + fmt(g.trimS) + '초는 빼고 계산했어요.</div>';
  if (g.fps && g.fps.exS > 0) h += '<div class="xs muted">' + (g.fgBrief > 0 ? '게임 창이 뒤에 있던(Alt+Tab·다른 프로그램 창)' : '게임 창을 내려 둔(Alt+Tab)') + ' 때를 앞뒤로 넉넉히 잡아 ' + fmt(g.fps.exS, 1) + '초는 FPS·1% 최저·끊김 계산에서 뺐어요(멈춘 횟수·그래프는 그대로).</div>';
  if (g.usageExS > 0) {
    // 실제로 다시 낸 것만(NVIDIA 가 아니면 온도·전력·클럭 제한이 없고, 남는 기록이 모자라면 클럭 처음·끝은 안 냄). 모두 받침으로 끝나 '은'
    var uU = ukHas(g, 'gu') ? 'CPU·그래픽' : 'CPU', uC = ukHas(g, 'cclk') && ukHas(g, 'gclk') ? 'CPU·그래픽' : ukHas(g, 'cclk') ? 'CPU' : ukHas(g, 'gclk') ? '그래픽' : '';
    var uT = uU + ' 사용률' + (uC ? '과 ' + (uC === uU ? '' : uC + ' ') + '클럭(처음·끝)' : '') + (ukHas(g, 'tmp') || ukHas(g, 'pw') ? ', 그래픽 ' + (ukHas(g, 'tmp') && ukHas(g, 'pw') ? '온도·전력' : ukHas(g, 'tmp') ? '온도' : '전력') + ' 평균' : '') + (ukHas(g, 'rsn') ? ', 클럭 제한 시간' : '');
    h += '<div class="xs muted">' + uT + (g.fps && g.fps.exS > 0 ? '도' : '은') + ' 게임 창이 맨 앞이던 때만으로 계산했어요(최고값·그래프는 전체).</div>';
  }
  if (g.fps) h += '<div class="row sumrow">' + stat(fmt(g.fps.avg), '평균 fps') + stat(fmt(g.fps.low1), '1% 최저 fps') + stat(fmt(g.fps.low01), '0.1% 최저 fps') + stat(fmt(g.fps.p99ms, 1) + 'ms', '상위 1% 프레임 시간') + stat(fmt(g.fps.stutters), '끊김(긴 프레임)') + (g.hz ? stat(g.hz + 'Hz', g.hzMax ? '게임 화면 (' + (g.hzMaxAny > g.hzMax ? '이 해상도 최고 ' + g.hzMax + 'Hz · 모니터 최고 ' + g.hzMaxAny : '모니터 최고 ' + g.hzMax) + 'Hz' + (g.hzDesk && g.hzDesk !== g.hz ? ' · 바탕 화면 ' + g.hzDesk + 'Hz' : '') + ')' : '모니터') : '') + '</div>';
  else h += '<div class="warnbox">FPS는 측정되지 않았어요' + (g.pmNote ? ': ' + esc(g.pmNote) : '') + (g.admin || /관리자/.test(g.pmNote) ? '' : ' (관리자 권한으로 실행해야 FPS를 잴 수 있어요)') + '</div>';
  // 같은 좌석(또는 PC)·같은 게임의 바로 이전 테스트와 비교 (설정 변경 전후 효과 확인용)
  var prev = gtPrev(g);
  if (prev && g.fps && prev.fps) {
    var d = function (now, before, unit, better, dp) { if (now == null || before == null) return '-'; var diff = now - before, pct = before ? Math.round(diff / before * 100) : 0, good = better === 'up' ? diff > 0 : diff < 0; return '<b style="color:' + (diff === 0 ? 'var(--muted)' : good ? 'var(--ok)' : 'var(--bad)') + '">' + (diff > 0 ? '+' : '') + fmt(diff, dp != null ? dp : unit === 'ms' ? 1 : 0) + unit + (pct ? ' (' + (pct > 0 ? '+' : '') + pct + '%)' : '') + '</b>'; };
    // 끊김은 테스트 길이가 달라도 비교되게 분당으로, 입력 지연·표시 방식·수직 동기화·못 나간 프레임은 둘 다 있을 때만
    // 한쪽만 게임 창을 내려 둔 때의 프레임을 빼고 계산했고(fps.exS) 다른 쪽(예전 점검 프로그램 결과)에 다른 창 시간이 있으면 그대로 비교하기 어려움
    var exMix = (prev.fps.exS != null) !== (g.fps.exS != null) && (prev.fps.exS != null ? g : prev).awayS >= 3;
    var sa = gtSpm(prev), sb = gtSpm(g), la = prev.latency ? prev.latency.med : null, lb = g.latency ? g.latency.med : null;
    var ma = prev.present && prev.present.mode ? presentModeKo(prev.present.mode) : '', mb = g.present && g.present.mode ? presentModeKo(g.present.mode) : '';
    var va = prev.present ? prev.present.vsync : null, vb = g.present ? g.present.vsync : null, da = prev.present ? prev.present.droppedPct : null, db2 = g.present ? g.present.droppedPct : null;
    var more = (sa != null && sb != null ? ' · 분당 끊김 ' + fmt(sa, 1) + '→' + fmt(sb, 1) + ' ' + d(sb, sa, '', 'down', 1) : '') +
      (la != null && lb != null ? ' · 입력 지연 ' + fmt(la) + '→' + fmt(lb) + 'ms ' + d(lb, la, 'ms', 'down', 0) : '') +
      (ma && mb && ma !== mb ? ' · 표시 방식 ' + esc(ma) + ' → ' + esc(mb) : '') +
      (va != null && vb != null && va !== vb ? ' · 수직 동기화 ' + (va ? '켜짐' : '꺼짐') + ' → ' + (vb ? '켜짐' : '꺼짐') : '') +
      (da != null && db2 != null && (da >= 1 || db2 >= 1) ? ' · 화면에 못 나간 프레임 ' + fmt(da, 1) + '→' + fmt(db2, 1) + '%' : '') +
      (prev.hz && g.hz && prev.hz !== g.hz && prev.hzMax && g.hzMax ? ' · 게임 화면 ' + prev.hz + '→' + g.hz + 'Hz' : '');
    h += '<div class="note"><b>이전 테스트(' + esc(prev.time) + (prev.durationS && g.durationS && prev.durationS !== g.durationS ? ', ' + durTxt(prev.durationS) + ' → 이번 ' + durTxt(g.durationS) : '') + ')와 비교</b> · 평균 ' + fmt(prev.fps.avg) + '→' + fmt(g.fps.avg) + 'fps ' + d(g.fps.avg, prev.fps.avg, '', 'up') + ' · 1% 최저 ' + fmt(prev.fps.low1) + '→' + fmt(g.fps.low1) + ' ' + d(g.fps.low1, prev.fps.low1, '', 'up') + more + (g.gpu.tempMax != null && prev.gpu.tempMax != null ? ' · 그래픽 최고 온도 ' + prev.gpu.tempMax + '→' + g.gpu.tempMax + '°C' : '') + '<div class="xs">' + (exMix ? '한쪽만 게임 창을 내려 둔(Alt+Tab) 때를 빼고 계산한 결과라 평균·1% 최저·끊김은 그대로 비교하기 어려워요. ' : '') + '맵·인원·교전 양이 다르면 차이가 날 수 있어요. 같은 모드에서 2판 이상 재서 비교하세요.</div></div>';
  }
  if (e && e.peer) h += '<div class="small">같은 부품(그래픽+CPU' + (g.resH ? '·' + resKeyOf(g.resH) + 'p' : '') + ') 다른 실측 ' + e.peer.n + '회 중간값 ' + fmt(e.peer.avg) + 'fps' + (e.peer.capped ? '(FPS 제한 걸린 기록)' : '') + (e.peer.low1 ? ' · 1% 최저 ' + fmt(e.peer.low1) : '') + (g.fps ? ' → 이번 ' + fmt(g.fps.avg) + 'fps' : '') + '</div>';
  h += '<div class="row sumrow">' + stat(esc(g.bottleneck || '-'), '병목') + stat((g.cpu.avg != null ? g.cpu.avg + '%' : '-'), 'CPU 평균 (바쁜 코어 ' + (g.cpu.coreAvg != null ? g.cpu.coreAvg + '%' : '-') + ')') + stat((g.gpu.utilAvg != null ? g.gpu.utilAvg + '%' : '-'), '그래픽 사용률') + (g.gpu.tempMax != null ? stat(g.gpu.tempMax + '°C', '그래픽 최고 온도') : '') + stat((g.mem.max != null ? g.mem.max + '%' : '-'), '메모리 최고') + (g.disk && g.disk.latAvg != null ? stat(fmt(g.disk.latAvg, 1) + 'ms', '저장 장치 응답 평균 (최고 ' + ms1(g.disk.latMax) + 'ms)') : '') + '</div>';
  // nvidia-smi 로 잰 그래픽카드 상태(NVIDIA 만)
  var gq = g.gpu, nv = [];
  if (gq.powerAvg != null) nv.push(stat(fmt(gq.powerAvg) + 'W', '그래픽 전력 평균' + (gq.powerMax != null ? ' (최고 ' + fmt(gq.powerMax) + 'W' + (gq.powerLimit ? ' / 한도 ' + fmt(gq.powerLimit) + 'W' : '') + ')' : '')));
  // 전력 효율(NVIDIA FrameView 의 Perf/Watt): 같은 부품끼리 비교하면 전원·발열 설정 차이가 보여요
  if (gq.powerAvg > 0 && g.fps && g.fps.avg) nv.push(stat(fmt(g.fps.avg / gq.powerAvg, 2), '전력 효율 (fps/W)'));
  if (gq.vramUsedMax != null) nv.push(stat(fmt(gq.vramUsedMax / 1024, 1) + 'GB', 'VRAM 최대 사용' + (gq.vramTotal ? ' / ' + fmt(gq.vramTotal / 1024, 0) + 'GB' : '')));
  if (gq.powerCapPct != null) nv.push(stat(fmt(gq.powerCapPct) + '% · ' + fmt(gq.thermalPct) + '% · ' + fmt(gq.hwSlowPct) + '%', '클럭 제한 시간: 전력 한도 · 발열 · HW 감속'));
  if (gq.pcieWidth) nv.push(stat('Gen' + (gq.pcieGen || '?') + ' x' + gq.pcieWidth, 'PCIe 연결 (최대 ' + (gq.pcieGenMax ? 'Gen' + gq.pcieGenMax + ' ' : '') + 'x' + (gq.pcieWidthMax || '?') + ')'));
  if (gq.driver || gq.pstate) nv.push(stat(esc(gq.driver || '-'), '드라이버' + (gq.pstate ? ' · 주 상태 ' + esc(gq.pstate) : '')));
  // 프레임 품질(CapFrameX 식 지표)·표시 정보(PresentMon)
  var fq = [];
  if (g.fps && g.fps.smoothPct != null) fq.push(stat(fmt(g.fps.smoothPct) + '%', '부드러운 프레임 (앞 프레임과 2ms 미만 차이)') + stat(fmt(g.fps.roughPct, 1) + '%', '덜컥거린 프레임 (8ms 이상 차이)'));
  if (g.fps && g.fps.stutterTimePct != null) fq.push(stat(fmt(g.fps.stutterTimePct, 1) + '%', '끊긴 시간') + stat(fmt(g.fps.below60Pct, 1) + '%', '60fps 아래 시간'));
  if (g.fps && g.fps.freezeN) fq.push(stat(fmt(g.fps.freezeN) + '번', '화면 멈춤 1초 이상 (가장 길게 ' + fmt(g.fps.freezeMaxMs / 1000, 1) + '초' + (g.fps.pauseS ? ', 5초 넘는 ' + fmt(g.fps.pauseS, 1) + '초는 FPS 계산에서 뺌' : '') + ')'));
  if (g.fps && g.frzN != null) fq.push(stat(fmt(g.frzN) + '번', '0.2초 넘게 멈춘 때' + (g.frzAwN > 0 ? ' (' + (g.fgBrief > 0 ? '게임 창이 뒤에 있던' : '게임 창을 내려 둔') + ' 때 ' + fmt(g.frzAwN) + '번 포함)' : '') + ' (아래 멈춤 기록)'));
  if (g.awayS) fq.push(stat(fmt(g.awayS) + '초', '게임 창이 맨 앞에 없던 시간'));
  // 예전 판으로 저장한 결과(저장할 때 정리해서 fgApps 가 없음)도 열리게
  var fgAp = g.fgApps || [];
  //  (모두 몇 번은 게임 창이 뒤로 간 횟수 - 한 번에 여러 프로그램이 차례로 앞에 올 수 있어 프로그램별 횟수의 합과 다름)
  if (fgAp.length) fq.push(stat(esc(fgAp.slice(0, 3).map(function (x) { return fgName(x.n) + ' ' + fmt(x.c) + '번' + (x.s != null ? ' ' + fmt(x.s, 1) + '초' : ''); }).join(', ')), '게임 창 대신 맨 앞에 온 프로그램 (0.05초마다 확인' + (g.fgSw != null ? ' · 게임 창이 아닌 때 모두 ' + fmt(g.fgSw) + '번' : '') + ')'));
  if (g.present && g.present.mode) fq.push(stat(esc(presentModeKo(g.present.mode)), '표시 방식'));
  if (g.present && g.present.vsync != null) fq.push(stat(g.present.vsync ? '켜짐' : '꺼짐', '수직 동기화'));
  if (g.present && g.present.droppedPct != null) {
    // 화면에 나간 FPS: 예전 결과(옛 PresentMon)는 측정 앞뒤 프레임까지 세어 평균보다 높게 적혀 있을 수 있어 평균 × 화면에 나간 비율로 보여 줌
    var dispFps = g.present.displayedFps;
    if (dispFps != null && g.fps && g.fps.avg != null && dispFps > g.fps.avg) dispFps = g.fps.avg * (100 - g.present.droppedPct) / 100;
    fq.push(stat(fmt(g.present.droppedPct, 1) + '%', '화면에 못 나간 프레임' + (dispFps != null ? ' (표시 ' + fmt(dispFps) + 'fps)' : '')));
  }
  if (g.latency) fq.push(stat(fmt(g.latency.med) + 'ms', '입력 지연 중간 (상위 5% ' + fmt(g.latency.p95) + 'ms)'));
  if (g.gpuBusyPct != null || g.cpuBusyPct != null) fq.push(stat(fmt(g.gpuBusyPct) + '% · ' + fmt(g.cpuBusyPct) + '%', '프레임 시간 중 그래픽 · CPU 작업'));
  if (fq.length) h += '<div class="h3">프레임 품질·표시 (PresentMon)</div><div class="row sumrow">' + fq.join('') + '</div>';
  if (nv.length) h += '<div class="h3">그래픽카드 상태 (nvidia-smi)</div><div class="row sumrow">' + nv.join('') + '</div>' + (gq.powerCapPct >= 50 && gq.utilAvg >= 90 ? '<div class="xs muted">전력 한도에 닿은 시간이 길어요 — 그래픽카드를 끝까지 쓰고 있다는 뜻이라 보통 정상이에요.</div>' : '');
  var ps = function (lab, x, host) { return x ? '<tr><td>' + lab + (host ? '<div class="xs muted mono">' + esc(host) + '</div>' : '') + '</td><td class="num">' + fmt(x.avg, 1) + 'ms</td><td class="num">' + fmt(x.max) + 'ms</td><td class="num">' + fmt(x.jitter, 1) + 'ms</td><td class="num">' + fmt(x.loss, 1) + '%</td><td class="num">' + fmt(x.spikes) + '</td></tr>' : ''; };
  var pt = ps('게이트웨이', g.ping.gw, g.ping.gwHost) + ps('외부(KT DNS)', g.ping.ext, g.ping.extHost) + ps('게임 서버', g.ping.gs, g.ping.gsHost);
  if (pt) h += '<div class="tblwrap"><table><thead><tr><th>게임 중 핑</th><th>평균</th><th>최대</th><th>지터</th><th>손실</th><th>튐</th></tr></thead><tbody>' + pt + '</tbody></table></div>';
  // 측정 중 함께 돈 프로그램(점검 프로그램이 측정 직전·직후 CPU 시간, 영상 인코더, PresentMon 으로 찾음)
  var bgNote = g.bgCpu === 'proc' ? '<div class="xs muted">성능 카운터를 못 읽어 프로그램별 CPU는 프로세스 목록으로 셌어요 — 백신처럼 보호된 프로그램은 빠질 수 있어요.</div>' : g.bgCpu === 'none' ? '<div class="xs muted">프로그램별 CPU 사용량은 못 읽었어요(성능 카운터 오류).</div>' : g.bgCpu === 'nogame' ? '<div class="xs muted">게임 프로그램을 못 찾아 프로그램별 CPU는 세지 않았어요(게임 자신을 다른 프로그램으로 잘못 알리지 않게).</div>' : '';
  if (g.bg && g.bg.length) h += '<div class="h3">측정 중 함께 돈 프로그램</div><div class="tblwrap"><table class="bgtbl"><thead><tr><th>프로그램</th><th>CPU</th><th>인코더</th><th>화면</th></tr></thead><tbody>' + g.bg.map(function (b) { return '<tr><td>' + esc(b.name) + (b.label || b.ac ? '<div class="xs muted">' + esc(b.label || '') + (b.ac && !/안티치트/.test(b.label || '') ? ' 안티치트' : '') + '</div>' : '') + '</td><td class="num">' + (b.cpu != null ? fmt(b.cpu, 1) + '%' : '-') + '</td><td class="num">' + (b.enc != null ? fmt(b.enc, 1) + '%' : '-') + '</td><td class="num">' + (b.fps != null ? Math.round(b.fps) + 'fps' : '-') + '</td></tr>'; }).join('') + '</tbody></table><div class="xs muted">CPU는 전체 CPU 대비(작업 관리자와 같은 기준), 인코더는 그래픽카드 영상 인코더(녹화·방송) 사용률, 화면은 게임 말고 그 프로그램이 화면을 그린 횟수(초당)예요. CPU 2% 미만이면서 인코더·화면도 안 쓴 프로그램과 윈도우 기본 프로그램은 뺐어요.</div>' + bgNote + '</div>';
  else if (bgNote) h += '<div class="h3">측정 중 함께 돈 프로그램</div>' + bgNote;
  h += pr.length ? '<ol class="fixlist">' + pr.map(function (p) { return '<li><span class="pill ' + p.lv + '">' + (p.lv === 'bad' ? '고칠 것' : '확인') + '</span> <b>' + esc(p.t) + '</b><div class="small muted">' + esc(p.fix) + '</div></li>'; }).join('') + '</ol>' : (gtNoData(g) ? '<div class="warnbox">측정값이 거의 없어 판단할 수 없어요. game-test.bat을 관리자 권한으로 다시 실행하세요.</div>' : '<div class="okbox">게임 중 문제가 없었어요.</div>');
  // 멈춤 기록: 게임 화면이 0.2초 넘게 멈춘 때마다 시각·길이·짐작되는 원인·그때 상태(게임 창을 내려 둔 때는 흐리게 - 다른 프로그램 창이 잠깐 앞에 온
  //  알림·팝업 창 때는 알릴 것이라 흐리게 하지 않음)
  if (g.frz) {
    var stTxt = function (z) { var a = []; if (z.cpu != null) a.push('CPU ' + fmt(z.cpu) + '%'); if (z.mem != null) a.push('메모리 ' + fmt(z.mem) + '%'); if (z.dlat != null) a.push('저장 장치 ' + ms1(z.dlat) + 'ms'); if (z.gw === -1) a.push('게이트웨이 핑 손실'); if (z.temp != null) a.push('그래픽 ' + fmt(z.temp) + '°C'); return a.join(' · ') || '-'; };
    var fzT = frzOf(g), fzN = g.frzN != null ? g.frzN : fzT.length;
    h += '<div class="h3">멈춤 기록 — 게임 화면이 0.2초 넘게 멈춘 때 ' + fmt(fzN) + '번' + (g.frzAwN > 0 ? ' (' + (g.fgBrief > 0 ? '게임 창이 뒤에 있던' : '게임 창을 내려 둔') + ' 때 ' + fmt(g.frzAwN) + '번 포함)' : '') + (fzN > fzT.length ? (g.frzAwN > 0 ? ' — Alt+Tab 이 아닌 것부터 긴 것 ' : ' — 긴 것 ') + fzT.length + '개' : '') + '</div>';
    h += fzT.length ? '<div class="tblwrap"><table class="frztbl"><thead><tr><th>시각</th><th>멈춘 시간</th><th>짐작되는 원인</th><th>그때 상태</th></tr></thead><tbody>' + fzT.map(function (z) { return '<tr' + (z.why.indexOf('away') >= 0 && !z.pop ? ' class="muted"' : '') + '><td class="num">' + mmss(z.t) + '</td><td class="num"><b>' + frzLen(z.ms) + '</b></td><td>' + (z.why.length ? esc(z.why.map(function (w) { return w === 'away' && z.pop ? '다른 프로그램 창이 잠깐 앞에 옴(맨 앞: ' + (z.fg || z.pop) + ')' : w === 'away' && z.fg ? '게임 창이 뒤에 있었음(맨 앞: ' + z.fg + ')' : FRZ_WHY[w]; }).join(', ')) : '<span class="muted">겹친 원인 못 찾음</span>') + '</td><td class="small">' + esc(stTxt(z)) + '</td></tr>'; }).join('') + '</tbody></table><div class="xs muted">시각은 멈추기 시작한 때(측정 시작부터)예요. 원인은 같은 때(앞뒤 몇 초) 점검 프로그램이 본 것으로 짐작한 거예요. \'게임 창이 뒤에 있었음\'은 멈추기 직전이나 멈추고 처음 잰 때 다른 창이 앞에 있던 때예요(게임 창이 앞에 있는 채로 멈췄다가 다른 창으로 간 것은 빼요). ' + (g.fgSw != null ? '맨 앞 창은 0.05초마다 봐서 알림 창처럼 잠깐 앞에 온 것도 잡아요' + (fzT.some(function (z) { return z.pop; }) ? '(\'다른 프로그램 창이 잠깐 앞에 옴\'은 Alt+Tab 과 달리 알릴 것이라 흐리게 하지 않아요)' : '') + '. ' : '') + (gwDeadOf(g) ? '게이트웨이가 핑에 답하지 않아(공유기·스위치의 핑 차단) 게이트웨이 핑 손실은 원인으로 보지 않았어요. ' : '') + (g.evErr ? '<b>윈도우 이벤트 기록을 ' + (g.ev ? '일부만' : '못') + ' 읽어서</b> 드라이버·노하드·저장 장치 이벤트로는 원인을 못 찾았을 수 있어요. ' : '겹친 원인이 없으면 게임 자체(맵 로딩·셰이더 컴파일)나 게임 서버 문제일 수 있어요. ') + '1초마다의 자세한 값은 그 PC의 <span class="mono">%TEMP%\\pcbang-game-test-log.txt</span>(진단 기록 - 공유 폴더를 정했으면 거기에도 game-…-log.txt)에 있어요.</div></div>' : '<div class="small muted">측정하는 동안 게임 화면이 0.2초 넘게 멈춘 적이 없어요.</div>';
  }
  // 측정 중 윈도우 이벤트(게임 멈춤·끊김과 관련된 것만, 원본·번호별로 묶음)
  if (g.ev || g.evErr) {
    var lvKo = function (lv) { return lv === 1 ? '위험' : lv === 2 ? '오류' : '경고'; };
    h += '<div class="h3">측정 중 윈도우 이벤트 (게임 멈춤 관련 경고·오류)</div>';
    if (g.evErr) h += '<div class="warnbox small">' + (g.ev ? '이벤트 로그 서비스가 늦게 답해 윈도우 이벤트 기록을 일부만 읽었어요' : '윈도우 이벤트 기록을 읽지 못했어요(이벤트 로그 서비스가 꺼져 있거나 응답 없음)') + ' — 멈춤 원인 짐작에 드라이버·노하드·저장 장치 이벤트가 빠졌을 수 있어요.</div>';
  }
  if (g.ev) {
    h += g.ev.length ? '<div class="tblwrap"><table class="evtbl"><thead><tr><th>시각</th><th>종류</th><th>횟수</th><th>내용</th></tr></thead><tbody>' + g.ev.map(function (x) { return '<tr><td class="num">' + (x.t != null ? mmss(x.t) : '-') + '</td><td>' + esc(EV_K[x.k]) + '<div class="xs muted mono">' + esc(x.src) + (x.id != null ? ' ' + x.id : '') + ' · ' + lvKo(x.lv) + '</div></td><td class="num">' + fmt(x.n) + '</td><td class="small">' + (x.msg ? esc(x.msg) : '<span class="muted">-</span>') + '</td></tr>'; }).join('') + '</tbody></table><div class="xs muted">시각은 처음 생긴 때(측정 시작부터)예요. 횟수는 같은 초에 여러 줄 남은 것(CPU 속도 제한은 코어마다 한 줄씩 등)을 한 번으로 센 거예요. 윈도우 이벤트 뷰어(Windows 로그 → 시스템·응용 프로그램)에서 같은 원본·번호로 자세한 내용을 볼 수 있어요.</div></div>' : '<div class="small muted">측정하는 동안 게임 멈춤과 관련된 경고·오류가 없었어요' + (g.evErr ? '(읽은 범위에서)' : '') + '.</div>';
  }
  // 점검 프로그램(game-test) 콘솔에 나온 판정 원문 — 웹 판정과 다르게 보이면 여기서 확인
  if (g.verdicts && g.verdicts.length) h += '<details class="small"><summary>점검 프로그램 판정 원문 ' + g.verdicts.length + '줄</summary><ul class="fixlist small">' + g.verdicts.map(function (v) { return '<li>' + esc(v) + '</li>'; }).join('') + '</ul></details>';
  // 값이 있는 그래프만 그림
  var has = function (a) { return a.some(function (v) { return v != null; }); };
  var showClk = has(T('clk') || []), showFps = has(T('fps')), showFt = has(T('ftMax')), showUse = has(T('cpu')) || has(T('gpu')) || has(T('mem')), showTemp = has(T('temp')), showPow = has(T('power') || []), showVram = has(T('vram') || []), showPing = has(T('gw')) || has(T('ext')), showDisk = has(T('disk') || []);
  var st = g.tlStep > 1 ? g.tlStep : 1;
  h += '<div class="stack">' + (showFps ? '<div class="h3">' + (st > 1 ? st + '초마다 평균 FPS' : '초당 FPS') + '</div><canvas class="gtc" id="gtcFps"></canvas>' : '') + (showFt ? '<div class="h3">' + (st > 1 ? st + '초 구간' : '그 초') + '에서 가장 긴 프레임(ms) — 튀는 곳이 끊김</div><canvas class="gtc" id="gtcFt"></canvas>' : '') + (showUse ? '<div class="h3">사용률 (CPU 파랑 · 바쁜 코어 보라 · 그래픽 초록 · 메모리 회색)</div><canvas class="gtc" id="gtcUse"></canvas>' : '') + (showDisk ? '<div class="h3">저장 장치 응답(ms) — 게임이 멈춘 때 함께 튀면 저장 장치·노하드 서버 문제</div><canvas class="gtc" id="gtcDisk"></canvas>' : '') + (showTemp ? '<div class="h3">그래픽 온도</div><canvas class="gtc" id="gtcTemp"></canvas>' : '') + (showPow ? '<div class="h3">그래픽 전력(W)</div><canvas class="gtc" id="gtcPow"></canvas>' : '') + (showVram ? '<div class="h3">그래픽 메모리 사용(MB)</div><canvas class="gtc" id="gtcVram"></canvas>' : '') + (showClk ? '<div class="h3">CPU 실제 클럭(MHz) — 중간에 뚝 떨어지면 전력 제한·발열</div><canvas class="gtc" id="gtcClk"></canvas>' : '') + (showPing ? '<div class="h3">핑 (게이트웨이 주황 · 외부 파랑, 빨간 줄 = 손실)</div><canvas class="gtc" id="gtcPing"></canvas>' : '') + (!showFps && !showUse && !showPing ? '<p class="small muted">' + (g.tlCut ? '오래된 기록이라 저장 공간을 아끼려고 시간별 그래프는 지웠어요(숫자 결과는 그대로).' : '기록된 시간별 값이 없어요.') + '</p>' : '') + '</div>';
  h += '<div class="row noprint"><button class="btn sm" type="button" id="gtToShop">매장 현황 좌석에 붙이기</button><button class="btn sm" type="button" id="gtDel">이 기록 지우기</button></div></div>';
  box.innerHTML = h;
  var C = { blue: '#3B82F6', purple: '#8B5CF6', green: cssVar('--ok'), gray: '#9CA3AF', orange: '#F59E0B', red: cssVar('--bad') };
  if (showFps) drawChart($('#gtcFps'), [{ data: T('fps'), color: C.green }], { step: st, ref: g.hz || null, refLabel: g.hz ? (g.hzMax ? '게임 화면 ' : '모니터 ') + g.hz + 'Hz' : '' });
  if (showFt) drawChart($('#gtcFt'), [{ data: T('ftMax'), color: C.orange }], { step: st, unit: '', ref: 33.3, refLabel: '33ms(30fps)' });
  if (showUse) drawChart($('#gtcUse'), [{ data: T('cpu'), color: C.blue }, { data: T('core'), color: C.purple }, { data: T('gpu'), color: C.green }, { data: T('mem'), color: C.gray }], { step: st, max: 100, unit: '%' });
  if (showClk) drawChart($('#gtcClk'), [{ data: T('clk'), color: C.blue }], { step: st, unit: '' });
  if (showDisk) drawChart($('#gtcDisk'), [{ data: T('disk'), color: C.purple }], { step: st, unit: '', ref: 50, refLabel: '50ms' });
  if (showPow) drawChart($('#gtcPow'), [{ data: T('power'), color: C.orange }], { step: st, unit: 'W', ref: g.gpu.powerLimit || null, refLabel: g.gpu.powerLimit ? '한도 ' + fmt(g.gpu.powerLimit) + 'W' : '' });
  if (showVram) drawChart($('#gtcVram'), [{ data: T('vram'), color: C.purple }], { step: st, unit: '', ref: g.gpu.vramTotal || null, refLabel: g.gpu.vramTotal ? '총 ' + fmt(g.gpu.vramTotal) + 'MB' : '' });
  if (showTemp) drawChart($('#gtcTemp'), [{ data: T('temp'), color: C.red }], { step: st, unit: '°', ref: 85, refLabel: '85°C' });
  if (showPing) drawChart($('#gtcPing'), [{ data: T('gw'), color: C.orange }, { data: T('ext'), color: C.blue }], { step: st, unit: 'ms' });
  $('#gtDel').addEventListener('click', function () { if (!confirm('이 실전 테스트 기록을 지울까요?')) return; gtests.splice(gtSel, 1); store.set(GT_KEY, gtests); gtSel = gtests.length ? 0 : null; renderGameTests(); });
  $('#gtToShop').addEventListener('click', function () {
    var key = attachGame(g);
    if (!key) { toast('좌석 번호나 PC 이름이 없어 붙일 수 없어요'); return; }
    saveShop(); var e2 = shop[key], kept = e2.games.some(function (x) { return gtId(x) === gtId(g); });
    doneToast((e2.seat ? e2.seat + '번 좌석' : e2.computer || '좌석') + '에 붙였어요' + (kept ? '' : ' (이 좌석엔 더 최근 테스트 5개만 남겨서 이 기록은 빠졌어요)'));
  });
}
$('#fpsDbExport').addEventListener('click', function () {
  if (!fpsdb.length) { toast('저장할 실측 데이터가 없어요'); return; }
  downloadText('pcbang-fps-data-' + new Date().toISOString().slice(0, 10) + '.json', JSON.stringify({ kind: 'pcbang-fps', v: 1, at: Date.now(), recs: fpsdb }), 'application/json');
});
$('#fpsDbImport').addEventListener('change', async function () {
  var f = this.files[0]; this.value = ''; if (!f) return;
  try {
    var o = JSON.parse(await f.text()); if (!o || o.kind !== 'pcbang-fps' || !Array.isArray(o.recs)) throw new Error('실측 FPS 데이터 파일이 아니에요');
    var n = fpsAdd(o.recs.slice(0, 20000).map(cleanFpsRec)), skip = o.recs.length - fpsNew; renderFpsDb(); renderGames();
    doneToast('실측 기록 ' + n + '개를 합쳤어요' + (skip > 0 ? ' (중복·잘못된 ' + skip + '개 제외)' : '') + (fpsCut ? ' · 저장 한도 ' + FPS_MAX + '개를 넘어 오래된 다른 매장 기록 ' + fpsCut + '개는 뺐어요(이 매장 기록은 남김)' : ''));
  } catch (err) { toast('합치지 못했어요: ' + err.message); }
});
$('#fpsDbClear').addEventListener('click', function () { if (!fpsdb.length) return; if (!confirm('실측 FPS 데이터 ' + fpsdb.length + '개를 모두 지울까요? (실전 테스트 기록은 그대로예요)')) return; fpsdb = []; fpsSave(); renderFpsDb(); });
$('#gtList').addEventListener('click', function (e) { var b = e.target.closest('[data-gt]'); if (!b) return; gtSel = +b.dataset.gt; renderGameTests(); var nb = $('#gtList [data-gt="' + gtSel + '"]'); if (nb) nb.focus(); }); // 다시 그린 뒤에도 키보드 초점 유지
async function importGameText(text) {
  var out = [], re = /PCBANGG1:([A-Za-z0-9+/=\s]+?)(?=PCBANG|[^A-Za-z0-9+/=\s]|$)/g, m, bad = 0;
  while ((m = re.exec(text))) { try { var g = sanitizeGame(decodeLoose(m[1])); if (g) out.push(g); else bad++; } catch (err) { bad++; } }
  return { list: out, bad: bad };
}
async function importGames(texts) {
  var all = [], bad = 0;
  for (var i = 0; i < texts.length; i++) { var r = await importGameText(texts[i]); all = all.concat(r.list); bad += r.bad; }
  if (!all.length) { toast(bad ? '실전 테스트 결과 코드 ' + bad + '개를 읽지 못했어요(잘렸거나 다른 글자가 섞임)' : '실전 테스트 결과 코드(PCBANGG1:)를 찾지 못했어요'); return; }
  addGameTests(all);
  // 매장 현황에 같은 좌석이 있으면 자동으로 붙임
  all.forEach(function (g) { attachGame(g, '', true); });
  saveShop();
  gtSel = 0; renderGameTests(); doneToast('실전 테스트 ' + all.length + '개를 불러왔어요' + (bad ? ' (' + bad + '개 실패)' : ''));
}
$('#gtImport').addEventListener('click', function () { importGames([$('#gtPaste').value]); $('#gtPaste').value = ''; });
$('#gtFile').addEventListener('change', async function () { var fs = Array.prototype.slice.call(this.files); this.value = ''; var t = []; for (var i = 0; i < fs.length; i++) if (fs[i].size < 3e6) t.push(await fs[i].text()); importGames(t); });
window.addEventListener('resize', function () { if (!$('[data-panel="game"]').hidden) renderGameDetail(); });

/* ---------------- 시작 ---------------- */
try { var qs = new URLSearchParams(location.search).get('seat'); if (qs) { S.seat = qs.slice(0, 20); save(); } } catch (e) {}
// zip 등으로 이 폴더만 받아 파일로 열면 상위의 하루 학습 홈이 없으므로 링크를 숨김
if (location.protocol === 'file:') { var hubA = $('.hub'); if (hubA) hubA.hidden = true; }
fillLists(); seatPill();
if (S.native) S.native = sanitizeNative(S.native);
detect().then(function () { renderSummary(); renderSpec(); var t = $('.tabs [aria-selected="true"]'); if (t && t.dataset.tab === 'games') renderGames(); });
renderAllOut();
var h = (location.hash || '').slice(1);
if (h && $('[data-panel="' + h + '"]')) showTab(h);
if ('serviceWorker' in navigator && location.protocol !== 'file:') {
  navigator.serviceWorker.register('sw.js').catch(function () {});
  // 앱 파일은 캐시에서 먼저 열리므로, 새 버전이 배포되면 이번 화면은 옛 버전 그대로이고 새 버전은 뒤에서 설치됨
  // → 설치가 끝나 새 버전이 이 화면을 넘겨받으면 알려 줌(점검 프로그램 파일도 새로 고침해야 새 것을 받음)
  var hadCtl = !!navigator.serviceWorker.controller;
  navigator.serviceWorker.addEventListener('controllerchange', function () {
    if (!hadCtl) { hadCtl = true; return; } // 처음 설치는 알릴 필요 없음
    if ($('#updBar')) return;
    var bar = document.createElement('div'); bar.id = 'updBar'; bar.className = 'updbar'; bar.setAttribute('role', 'status');
    bar.innerHTML = '<span>새 버전이 준비됐어요. 새로 고침하면 적용돼요' + (testBusy ? ' (지금 측정이 끝난 뒤 누르세요)' : '') + '.</span> <button class="btn sm primary" type="button" id="updGo">새로 고침</button> <button class="btn sm" type="button" id="updLater">나중에</button>';
    document.body.appendChild(bar);
    $('#updGo').addEventListener('click', function () { if (testBusy) { toast('측정이 끝난 뒤 눌러 주세요'); return; } location.reload(); });
    $('#updLater').addEventListener('click', function () { bar.remove(); });
  });
}
// 테스트·디버그용
// 한 번만: 이전에 넣어 둔 실전 테스트(이 브라우저·매장 현황)를 실측 데이터로 옮기고, 이 매장 기록·제한 표시를 채움
// (매번 하면 '모두 지우기'한 실측 데이터가 새로 고침 때마다 다시 생김)
try {
  if (!store.get('pcbang_fpsdb_mig', false)) {
    var mine = {}, addMine = function (g) { var rc = g && fpsRec(g); if (rc) mine[rc.id] = rc; };
    gtests.forEach(addMine); Object.keys(shop).forEach(function (k) { ((shop[k] && shop[k].games) || []).forEach(addMine); });
    var have = {}; fpsdb.forEach(function (r) { have[r.id] = 1; var rc = mine[r.id]; if (rc) { r.src = 'local'; if (!('cap' in r)) r.cap = rc.cap; } });
    Object.keys(mine).forEach(function (id) { if (!have[id]) fpsdb.push(mine[id]); });
    fpsSave(); store.set('pcbang_fpsdb_mig', true);
  }
} catch (e) {}
// 매장 현황에 들어 있던 실전 테스트의 시간별 그래프(tl)·판정 원문을 덜어 저장 공간 확보(실전 테스트 탭의 기록은 그대로), 오래된 테스트의 그래프 정리
try {
  var slim = false;
  Object.keys(shop).forEach(function (k) { var e = shop[k]; if (e && Array.isArray(e.games) && e.games.some(function (g) { return !g || g.tl || g.verdicts; })) { e.games = e.games.filter(Boolean).map(gtLite).sort(gtByTime); slim = true; } });
  if (slim) saveShop();
  if (gtSlim()) saveKey('games', GT_KEY, gtests);
} catch (e) {}
window.__pcbang = { capOf: capOf, decodeLoose: decodeLoose, monOnIgpu: monOnIgpu, shopRows: function () { return shopRows(); }, seatReportHTML: function (k) { var r = shopRows().filter(function (x) { return x.e.key === k; })[0]; return r ? seatReportHTML(r) : ''; }, igpuFromCpu: igpuFromCpu, matchGpu: matchGpu, matchCpu: matchCpu, cleanRenderer: cleanRenderer, judge: judge, gameIdOf: gameIdOf, drvText: drvText, fpsLabel: fpsLabel, levelOf: levelOf, fpsLookup: fpsLookup, fpsDb: function () { return fpsdb; }, fixSearch: fixSearch, problems: problems, chkHz: function (d, nat) { return CHK.filter(function (c) { return c.id === 'hz'; })[0].auto(d, nat); }, spec: spec, decodeNative: decodeNative, S: S };
})();
