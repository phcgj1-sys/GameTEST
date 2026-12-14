// PC방 게임 점검 앱 기본 점검 (Playwright)
// 실행: node tests/smoke.js   (playwright 가 설치된 환경)
// 페이지 오류, 부품 이름 매칭, 게임 판정, 결과 코드 불러오기, 매장 현황·실전 테스트 흐름을 확인하고
// 하나라도 틀리면 종료 코드 1로 끝납니다.
const { chromium } = require('playwright');
const path = require('path');
const URL = 'file://' + path.resolve(__dirname, '..', 'index.html');
const b64 = o => Buffer.from(JSON.stringify(o), 'utf8').toString('base64');
let fails = 0;
const ok = (cond, msg) => { console.log((cond ? 'ok   ' : 'FAIL ') + msg); if (!cond) fails++; };

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1280, height: 900 } });
  const errs = [];
  page.on('pageerror', e => errs.push(e.message));
  page.on('dialog', d => d.accept());
  await page.goto(URL); await page.waitForTimeout(500);

  // 1. 부품 이름 매칭
  const m = await page.evaluate(() => {
    const P = window.__pcbang;
    const g = x => (P.matchGpu(x) || {}).name || null, c = x => (P.matchCpu(x) || {}).name || null;
    return {
      g1: g('ANGLE (NVIDIA, NVIDIA GeForce RTX 3060 (0x00002504) Direct3D11 vs_5_0 ps_5_0, D3D11)'),
      g2: g('ANGLE (NVIDIA, NVIDIA GeForce GTX 1060 3GB Direct3D11 vs_5_0 ps_5_0, D3D11)'),
      g3: g('NVIDIA GeForce GTX 680M'), g4: g('AMD Radeon 780M Graphics'), g5: g('NVIDIA GeForce RTX 3050 6GB'),
      c1: c('Intel(R) Core(TM) i7-14700F'), c2: c('AMD Ryzen 7 7800X3D 8-Core Processor'), c3: c('12th Gen Intel(R) Core(TM) i7-12700H'), c4: c('AMD Ryzen 7 5800H with Radeon Graphics'), c5: c('AMD Ryzen 9 9950X3D 16-Core Processor'), c6: c('Intel(R) Core(TM) Ultra 7 265F')
    };
  });
  ok(m.g1 === 'RTX 3060', '그래픽: ANGLE 문자열 → RTX 3060');
  ok(m.g2 === 'GTX 1060 3GB', '그래픽: 1060 3GB 구분');
  ok(m.g3 === null, '그래픽: GTX 680M 이 Radeon 680M 으로 잡히지 않음');
  ok(m.g4 === 'Radeon 780M', '그래픽: Radeon 780M');
  ok(m.g5 === 'RTX 3050 6GB', '그래픽: RTX 3050 6GB 구분');
  ok(m.c1 === 'i7-14700', 'CPU: i7-14700F');
  ok(m.c2 === 'Ryzen 7 7800X3D', 'CPU: 7800X3D');
  ok(m.c3 === 'i7-12700H', 'CPU: 노트북 i7-12700H 가 데스크톱으로 잡히지 않음');
  ok(m.c4 === 'Ryzen 7 5800H', 'CPU: 노트북 5800H');
  ok(m.c5 === 'Ryzen 9 9950X3D', 'CPU: 9950X3D 가 9950X 로 잡히지 않음(X3D 보정 유지)');
  ok(m.c6 === 'Core Ultra 7 265', 'CPU: Ultra 7 265F 가 265K 로 잡히지 않음');

  // 1-2. 윈도우 장치 이름·시리즈 이름·새 모델·펜티엄
  const m2 = await page.evaluate(() => {
    const P = window.__pcbang, g = x => (P.matchGpu(x) || {}).name || null, c = x => (P.matchCpu(x) || {}).name || null;
    return [g('AMD Radeon R7 200 Series'), g('AMD Radeon RX 9070 GRE'), g('Intel(R) HD Graphics 630'), g('NVIDIA GeForce RTX 3060 8GB'), g('NVIDIA GeForce RTX 4050 Laptop GPU'),
      c('Intel(R) Pentium(R) Gold G6400 CPU @ 4.00GHz'), c('AMD Ryzen 5 5600G with Radeon Graphics'), c('Intel(R) Core(TM) i3-14100F')];
  });
  ok(JSON.stringify(m2) === JSON.stringify(['R7 240', 'RX 9070 GRE', 'Intel HD 630', 'RTX 3060 8GB', 'RTX 4050 Laptop', 'Pentium Gold G6400', 'Ryzen 5 5600G', 'i3-14100']), '부품: 시리즈 이름·새 모델·펜티엄 인식 ' + JSON.stringify(m2));

  // 1-3. 이름 없는 내장 그래픽을 CPU 로 추정
  const ig = await page.evaluate(() => {
    const P = window.__pcbang, sp = (cpu, gpu) => { const o = P.spec({ manual: {}, det: {}, bench: {}, dev: {}, native: { cpu, gpus: [{ name: gpu }] } }); return o.gpu ? o.gpu.name : null; };
    return [sp('AMD Ryzen 5 5600G with Radeon Graphics', 'AMD Radeon(TM) Graphics'), sp('Intel(R) Core(TM) i5-12400', 'Intel(R) UHD Graphics'), sp('Intel(R) Core(TM) i5-12400F', 'Intel(R) UHD Graphics'), sp('AMD Ryzen 5 5600X', 'AMD Radeon(TM) Graphics'), sp('Intel(R) Core(TM) i5-12400', 'NVIDIA GeForce RTX 3060')];
  });
  // 1-4. 점검 프로그램 VRAM: 내장 그래픽은 VRAM 판정 안 함, 같은 이름의 VRAM 변형 구분
  const vr = await page.evaluate(() => {
    const P = window.__pcbang, opt = { res: '1080', preset: 'mid', target: 'auto' };
    const sp = (gpu, vram) => P.spec({ manual: {}, det: {}, bench: {}, dev: {}, native: { cpu: 'Intel(R) Core(TM) i7-8700', ramGB: 16, os: 'win10', gpus: [{ name: gpu, vram }] } });
    const u = sp('Intel(R) UHD Graphics 630', 0.1);
    return [P.judge(window.GAMES[0], u, opt).level, sp('NVIDIA GeForce RTX 3060', 8).gpu.name, sp('NVIDIA GeForce RTX 3060', 12).gpu.name, sp('NVIDIA GeForce RTX 3060 Ti', 8).gpu.name];
  });
  ok(JSON.stringify(vr) === JSON.stringify(['rec', 'RTX 3060 8GB', 'RTX 3060', 'RTX 3060 Ti']), 'VRAM: UHD 630 롤 권장(작은 전용 메모리로 오판 안 함), 3060 8GB/12GB·3060 Ti 구분 ' + JSON.stringify(vr));
  ok(/Vega 7/.test(ig[0]) && /UHD 730/.test(ig[1]) && ig[2] === null && ig[3] === null && ig[4] === 'RTX 3060', '내장 그래픽 추정: 5600G·i5-12400 추정, F·X 모델은 안 함, 외장 우선 ' + JSON.stringify(ig));

  // 2. 게임 판정
  const j = await page.evaluate(() => {
    const P = window.__pcbang, opt = { res: '1080', preset: 'mid', target: 'auto' };
    const strong = { gpu: P.matchGpu('RTX 3060'), cpu: P.matchCpu('i5-12400'), ram: 16, os: 'win11', src: {}, nat: {} };
    const weak = { gpu: P.matchGpu('Intel UHD 630'), cpu: P.matchCpu('i5-8400'), ram: 8, os: 'win10', src: {}, nat: {} };
    const blocked = Object.assign({}, strong, { nat: { secureBoot: '꺼짐' } });
    return window.GAMES.map(g => [g.id, P.judge(g, strong, opt).level, P.judge(g, weak, opt).level, P.judge(g, blocked, opt).level, P.judge(g, strong, opt).fps]);
  });
  ok(j.every(x => x[1] === 'rec'), '판정: RTX 3060 + i5-12400 + 16GB 는 10개 게임 모두 권장 충족');
  ok(j.find(x => x[0] === 'pubg')[2] === 'fail', '판정: UHD 630 + 8GB 는 배그 사양 부족');
  ok(j.find(x => x[0] === 'val')[3] === 'block' && j.find(x => x[0] === 'lol')[3] === 'block' && j.find(x => x[0] === 'pubg')[3] === 'rec', '판정: Win11 보안 부팅 꺼짐 → 롤·발로란트만 설정 때문에 실행 불가(배그는 그대로)');
  ok(j.every(x => x[4] === undefined), '판정: 예상 FPS 계산 없음(실측 데이터만 사용)');

  // 3. 점검 프로그램 결과 붙여넣기(악성 HTML 차단 포함)
  const nat = { v: 2, seat: 23, computer: 'PC-023', time: '2026-11-20 10:00', cpu: 'Intel(R) Core(TM) i5-12400F', cores: '<img src=x onerror=alert(1)>', gpus: [{ name: 'NVIDIA GeForce RTX 3060', vram: 12 }], hz: 60, monitorMaxHz: 144, ramGB: 16, os: 'win11', power: '균형 조정', pings: [{ name: 'gw', host: '192.168.0.1', isGateway: true, sent: 20, recv: 20, loss: 0, avg: 0.5 }] };
  await page.click('[data-tab="spec"]');
  await page.fill('#nativeIn', 'PCBANG1:' + b64(nat)); await page.click('#nativeApply'); await page.waitForTimeout(200);
  ok(/적용/.test(await page.textContent('#nativeMsg')), '점검 결과: 적용됨');
  ok(await page.evaluate(() => document.querySelectorAll('img').length) === 0, '점검 결과: HTML 끼어들기 차단');
  await page.click('[data-tab="home"]'); await page.waitForTimeout(200);
  const sum = await page.innerText('#summary');
  ok(/60Hz/.test(sum) && /전원/.test(sum), '홈 요약: 60Hz·전원 옵션 문제 표시');
  ok(!/undefined|NaN|null회/.test(sum), '홈 요약: undefined/NaN 없음');

  // 4. 매장 현황
  await page.click('[data-tab="log"]'); await page.click('#shopAddThis'); await page.waitForTimeout(200);
  ok(/1\/1석/.test(await page.textContent('#shopCount')), '매장 현황: 이 PC 결과 넣기');

  // 5. 실전 테스트 결과
  const g = { v: 1, kind: 'game', seat: 23, computer: 'PC-023', time: '2026-11-20 11:00', durationS: 60, app: 'TslGame.exe', admin: true, pmUsed: true, cpuName: 'Intel(R) Core(TM) i5-12400F', gpuName: 'NVIDIA GeForce RTX 3060', ramGB: 16, hz: 144, fps: { frames: 9000, avg: 150, low1: 90, low01: 60, p50ms: 6.5, p99ms: 11, maxms: 40, stutters: 2, stutterPerMin: 2 }, bottleneck: '그래픽', cpu: { avg: 40, coreAvg: 80 }, gpu: { utilAvg: 97, tempMax: 75 }, mem: { max: 60 }, ping: { gw: { n: 60, loss: 0, avg: 0.6, max: 2, jitter: 0.2, spikes: 0 }, ext: { n: 60, loss: 100 } }, tl: { fps: [150, 149], ftMax: [9, 12], cpu: [40, 41], gpu: [97, 96], mem: [60, 60], gw: [1, 1], ext: [-1, -1] }, verdicts: [] };
  await page.click('[data-tab="game"]');
  await page.click('[data-panel="game"] details > summary'); // 붙여넣기 칸은 접힌 메뉴 안에 있음
  await page.fill('#gtPaste', 'PCBANGG1:' + b64(g)); await page.click('#gtImport'); await page.waitForTimeout(300);
  const det = await page.innerText('#gtDetail');
  ok(/150/.test(det) && /응답 없음/.test(det), '실전 테스트: FPS 표시, 핑 100% 손실은 응답 없음');
  ok(!/undefined|NaN|null회/.test(det), '실전 테스트: undefined/NaN 없음');

  // 5-2. 검토 3차 회귀: 잘못된 경보·집계·빠진 칸
  const r3 = await page.evaluate(() => {
    const P = window.__pcbang, S = P.S;
    const base = { manual: {}, det: {}, bench: {}, dev: {}, net: null, opt: { res: '1080', preset: 'mid', target: 'auto' } };
    // 디스크 OK/Unknown 은 정상, Warning 만 이상
    const nat1 = { cpu: 'Intel(R) Core(TM) i5-12400F', gpus: [{ name: 'NVIDIA GeForce RTX 3060', vram: 12 }], ramGB: 16, os: 'win11', physDisks: [{ name: 'A', health: 'OK' }, { name: 'B', health: 'Unknown' }, { name: 'C', health: 'Warning' }], pings: [{ name: 'gw', host: '1', isGateway: true, recv: 0, loss: 100 }] };
    // problems 는 내부 함수라 홈 요약 대신 spec+판정 경로로 확인할 수 없어 화면 문구로 확인
    return { nat1 };
  });
  await page.click('[data-tab="spec"]'); await page.click('#nativeClear').catch(() => {});
  await page.fill('#nativeIn', 'PCBANG1:' + b64(Object.assign({ v: 2, time: '2026-11-19 10:00', hz: 60, monitorMaxHz: 144, cores: 4 }, r3.nat1))); await page.click('#nativeApply'); await page.waitForTimeout(150);
  ok(!/undefined|null/.test(await page.innerText('#detKv')), '빠진 칸: 내 사양에 undefined/null 없음(스레드 없음)');
  await page.click('[data-tab="home"]'); await page.waitForTimeout(150);
  const h3 = await page.innerText('#summary');
  ok(/디스크 상태 이상: C/.test(h3) && !/디스크 상태 이상: A|디스크 상태 이상: B/.test(h3), '디스크: OK·Unknown 은 정상, Warning 만 이상');
  ok(await page.$$eval('#summary .badbox', e => !e.some(x => /게이트웨이/.test(x.textContent))), '게이트웨이 핑 차단은 고칠 것(빨강)이 아님');
  ok(/60Hz로 동작/.test(h3), '주사율: 점검 결과 60Hz 경고');
  await page.evaluate(() => { const S = window.__pcbang.S; S.dev.hz = 144; S.dev.hzInfo = { hz: 144, at: Date.now() }; });
  await page.click('[data-tab="games"]'); await page.click('[data-tab="home"]'); await page.waitForTimeout(150);
  ok(!/60Hz로 동작/.test(await page.innerText('#summary')), '주사율: 나중에 다시 잰 144Hz 가 우선');
  await page.click('[data-tab="log"]');
  await page.click('#shopAddThis'); await page.waitForTimeout(150);
  const before = await page.textContent('#shopCount'); // 한 번 넣은 뒤 개수 (같은 PC 를 다시 넣어도 그대로여야 함)
  await page.click('#shopAddThis'); await page.click('#shopAddThis'); await page.waitForTimeout(150);
  ok(await page.textContent('#shopCount') === before, '매장 현황: 같은 PC 결과를 다시 넣어도 줄이 늘지 않음 (' + before + ')');

  // 5-3. 실전 테스트: CPU 클럭 저하(PL1) 판정, 해상도 기준 예상치
  const g2 = Object.assign({}, g, { seat: 31, computer: 'PC-031', time: '2026-11-20 12:00', cpuName: 'Intel(R) Core(TM) i7-14700F', gpuName: 'NVIDIA GeForce RTX 5080', resW: 2560, resH: 1440, cpu: { avg: 35, coreAvg: 90, clockStart: 5300, clockEnd: 3600 }, tl: { clk: Array.from({ length: 60 }, (_, i) => i < 28 ? 5300 : 3600), fps: [200, 190] } });
  await page.click('[data-tab="game"]');
  await page.evaluate(c => { document.querySelector('#gtPaste').value = c; document.querySelector('#gtImport').click(); }, 'PCBANGG1:' + b64(g2)); await page.waitForTimeout(300);
  const d2 = await page.innerText('#gtDetail');
  ok(/CPU 클럭 저하 \(5,300→3,600MHz\)/.test(d2) && await page.$('#gtcClk') !== null, '실전 테스트: CPU 클럭 저하 판정·클럭 그래프');
  ok(!/예상/.test(d2), '실전 테스트: 계산한 예상치 없이 실측만 표시');

  // 빈 실전 결과는 목록에서 '정상'이 아니라 '판단 불가'
  await page.evaluate(c => { document.querySelector('#gtPaste').value = c; document.querySelector('#gtImport').click(); }, 'PCBANGG1:' + b64({ v: 1, kind: 'game', time: '2026-11-20 14:05' }));
  await page.waitForTimeout(200);
  ok(/판단 불가/.test(await page.innerText('#gtList')), '실전 테스트: 측정값 없는 결과는 판단 불가로 표시');

  // 깨진 결과 코드(틀린 자료형·null·큰 배열·스크립트 문자열)를 넣어도 오류·스크립트 실행 없음 (고정 시드)
  {
    let seed = 7; const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) / 0x7fffffff;
    const weird = () => [null, true, 0, -1, 1e308, '', '<img src=x onerror=window.__xss=1>', 'x'.repeat(3000), [], [null], {}, [1, 'a', {}], '2026-13-45 99:99', Array(3000).fill(3)][Math.floor(rnd() * 14)];
    const mutate = o => Array.isArray(o) ? (rnd() < 0.3 ? weird() : o.map(mutate)) : o && typeof o === 'object' ? Object.fromEntries(Object.keys(o).map(k => [k, rnd() < 0.25 ? weird() : mutate(o[k])])) : rnd() < 0.2 ? weird() : o;
    const NAT = { v: 2, time: '2026-11-20 10:00', seat: 5, computer: 'PC-005', cpu: 'Intel(R) Core(TM) i5-12400F', gpus: [{ name: 'NVIDIA GeForce RTX 4060', vram: 8 }], ramGB: 16, os: 'win11', hz: 144, displays: [{ name: 'M', res: '1920x1080', hz: 144, maxHz: 144, primary: true }], pings: [{ name: '게이트웨이', isGateway: true, avg: 1, loss: 0, recv: 20 }], disks: [{ name: 'C', freeGB: 50 }] };
    const GAME = { v: 1, kind: 'game', seat: 5, time: '2026-11-20 13:00', app: 'TslGame.exe', fps: { avg: 150, low1: 90 }, cpu: { avg: 50, clockStart: 4000, clockEnd: 3900 }, gpu: { utilAvg: 95 }, ping: { gw: { avg: 1, loss: 0 } }, tl: { fps: [150], gw: [1, -1] } };
    const codes = []; for (let i = 0; i < 20; i++) codes.push('PCBANG1:' + b64(mutate(NAT)), 'PCBANGG1:' + b64(mutate(GAME)));
    const before = errs.length;
    await page.evaluate(c => { document.querySelector('#shopPaste').value = c; document.querySelector('#shopImportBtn').click(); }, codes.join('\n')); await page.waitForTimeout(400);
    await page.click('[data-tab="log"]'); await page.waitForTimeout(150); await page.click('[data-tab="game"]'); await page.waitForTimeout(150);
    ok(errs.length === before && !(await page.evaluate(() => window.__xss)), '깨진 결과 코드 40개: 페이지 오류·스크립트 실행 없음');
  }

  // 6. 모바일 폭 가로 넘침
  await page.setViewportSize({ width: 390, height: 844 });
  for (const t of ['home', 'game', 'games', 'log', 'dev', 'fix']) { await page.click(`[data-tab="${t}"]`); await page.waitForTimeout(100); }
  ok(await page.evaluate(() => document.documentElement.scrollWidth) <= 390, '모바일: 가로 넘침 없음');

  const fl = await page.evaluate(() => [window.__pcbang.fpsLabel(58, 144), window.__pcbang.fpsLabel(150, 144), window.__pcbang.fpsLabel(25, 60)].map(x => x[0]));
  ok(fl.join() === 'warn,ok,bad', '실측 fps 표시: 목표 미만 보통·이상 정상·30 미만 나쁨 (' + fl.join() + ')');







  const hzC = await page.evaluate(() => { const P = window.__pcbang; return [P.chkHz({ hz: 60 }, { monitorMaxHz: 60 })[0], P.chkHz({ hz: 60 }, { monitorMaxHz: 144 })[0], P.chkHz({}, { hz: 144 })[0], P.chkHz({ hz: 60 }, {})[0]]; });
  ok(hzC.join() === 'ok,bad,ok,', '체크리스트 주사율: 원래 60Hz 정상·144Hz 모니터 60Hz 불량·점검 프로그램 Hz 사용·모르면 직접 확인 (' + hzC.join() + ')');

  const fx = await page.evaluate(() => { const t = q => (window.__pcbang.fixSearch(q)[0] || {}).t || ''; return { pubg: t('pubg'), ow: t('overwatch'), on: t('안켜짐'), snd: t('소리 안나요'), fr: t('배그 프레임'), van: t('van9003'), v81: t('VAN81') }; });
  ok(/BattlEye/.test(fx.pubg) && /배틀넷/.test(fx.ow) && /실행|시작/.test(fx.on) && /헤드셋/.test(fx.snd) && /프레임/.test(fx.fr) && /9003/.test(fx.van) && /-81/.test(fx.v81), '문제 해결 검색: 영어 게임 이름·일상 표현·게임+증상 (' + Object.values(fx).map(x => x.slice(0, 8)).join(' / ') + ')');

  const lab = await page.evaluate(() => { const P = window.__pcbang, G = window.GAMES; return [P.levelOf(G.find(g => g.id === 'val'), { level: 'rec' })[1]]; });
  ok(/고사양/.test(lab[0]), '판정 문구 공용: 발로란트 고사양 충족 (' + lab[0] + ')');

  const igc = await page.evaluate(() => { const f = c => (window.__pcbang.igpuFromCpu(c) || {}).name || null; return [f('Intel(R) Core(TM) Ultra 5 245K'), f('Intel(R) Core(TM) Ultra 5 245KF'), f('AMD Ryzen 5 7500F 6-Core Processor'), f('AMD Ryzen 5 7600 6-Core Processor')]; });
  ok(/울트라 245/.test(igc[0]) && igc[1] === null && igc[2] === null && /2CU/.test(igc[3]), '내장 그래픽 추정: 코어 울트라 245K 있음·245KF·7500F 없음·7600 2CU');




  // 7. 웹 결과 파일 이름이 점검 프로그램 결과(seat-23.txt)와 겹치지 않음
  const ctx2 = await browser.newContext({ acceptDownloads: true }); const p3 = await ctx2.newPage();
  p3.on('pageerror', e => errs.push(e.message));
  await p3.goto(URL + '?seat=23'); await p3.waitForTimeout(300);
  const [dl] = await Promise.all([p3.waitForEvent('download'), p3.click('#codeSave')]);
  ok(dl.suggestedFilename() === 'seat-23-web.txt', '결과 파일 저장: seat-23-web.txt (점검 프로그램 파일을 덮어쓰지 않음)');
  await ctx2.close();

  // 8. 마우스 테스트: 새로 고침 후 저장값 표시, 다음 클릭에 채터링 기록이 0으로 덮이지 않음, 초기화는 지움
  const p4 = await (await browser.newContext()).newPage(); p4.on('pageerror', e => errs.push(e.message));
  await p4.goto(URL); await p4.waitForTimeout(300);
  // 이전에 측정한 결과가 저장돼 있는 상태 (좌석 입력 change 가 save() 를 부름)
  await p4.evaluate(() => { const S = window.__pcbang.S; S.dev.chatter = 2; S.dev.mBtns = [5, 1, 3, 0, 0]; S.dev.pollMax = 998; S.dev.pollAvg = 990; document.querySelector('#seatIn').dispatchEvent(new Event('change')); });
  await p4.reload(); await p4.waitForTimeout(300); await p4.click('[data-tab="dev"]');
  const mv1 = await p4.innerText('#mouseVerdict');
  await p4.click('#mousePad', { button: 'right' }); await p4.waitForTimeout(200);
  const md = await p4.evaluate(() => ({ c: window.__pcbang.S.dev.chatter, b: window.__pcbang.S.dev.mBtns }));
  ok(/채터링\) 의심 2회/.test(mv1) && md.c === 2 && md.b[0] === 5 && md.b[2] === 4, '마우스: 새로 고침 후 이전 기록 표시·이어서 셈 (채터링 ' + md.c + ', 버튼 ' + md.b + ')');
  await p4.click('#mouseReset'); const md2 = await p4.evaluate(() => window.__pcbang.S.dev.chatter);
  ok(!md2 && (await p4.innerText('#mouseVerdict')).trim() === '', '마우스: 초기화하면 기록 지움');
  await p4.context().close();

  // 9. 마이크: 탭을 떠나면 꺼짐, 두 번 눌러도 하나만, 정상 결과는 새로 고침 후에도 남음 (큰 소리 가짜 마이크)
  {
    const p5 = await (await browser.newContext()).newPage(); p5.on('pageerror', e => errs.push(e.message));
    await p5.addInitScript(() => { window.__tracks = []; navigator.mediaDevices.getUserMedia = async () => { await new Promise(r => setTimeout(r, 100)); const c = new AudioContext(); const o = c.createOscillator(); const d = c.createMediaStreamDestination(); o.connect(d); o.start(); await c.resume(); d.stream.getTracks().forEach(t => window.__tracks.push(t)); return d.stream; }; });
    await p5.goto(URL + '#dev'); await p5.waitForTimeout(300);
    await p5.evaluate(() => { document.querySelector('#micRun').click(); document.querySelector('#micRun').click(); }); await p5.waitForTimeout(700);
    const t1 = await p5.evaluate(() => window.__tracks.map(t => t.readyState).join());
    await p5.click('[data-tab="home"]'); await p5.waitForTimeout(150);
    const t2 = await p5.evaluate(() => window.__tracks.map(t => t.readyState).join());
    await p5.reload(); await p5.waitForTimeout(300);
    const mic = await p5.evaluate(() => window.__pcbang.S.dev.mic);
    ok(t1 === 'live' && t2 === 'ended' && mic === 'ok', '마이크: 두 번 눌러도 1개·탭 떠나면 꺼짐·정상 결과 저장 (' + t1 + ' → ' + t2 + ', ' + mic + ')');
    await p5.context().close();
  }

  // 반응 속도: 시작 후 탭을 떠나면 취소, Space 반복 입력은 '너무 빨랐어요'가 아님
  {
    const p7 = await (await browser.newContext()).newPage(); p7.on('pageerror', e => errs.push(e.message));
    await p7.goto(URL + '#dev'); await p7.waitForTimeout(200);
    await p7.click('#react'); await p7.click('[data-tab="home"]'); await p7.click('[data-tab="dev"]');
    const r1 = await p7.innerText('#react');
    await p7.focus('#react');
    await p7.evaluate(() => { const el = document.querySelector('#react'); el.dispatchEvent(new KeyboardEvent('keydown', { key: ' ', bubbles: true })); el.dispatchEvent(new KeyboardEvent('keydown', { key: ' ', repeat: true, bubbles: true })); });
    const r2 = await p7.innerText('#react');
    ok(/눌러 시작/.test(r1) && !/너무 빨랐/.test(r2), '반응 속도: 탭 떠나면 취소·Space 반복 무시 (' + r1.trim() + ' / ' + r2.trim().slice(0, 20) + ')');
    await p7.context().close();
  }

  // 키보드: 한/영 키(code 없음)가 계속 눌린 상태로 남지 않음, 새로 고침 뒤 누른 키 수 유지
  {
    const p8 = await (await browser.newContext()).newPage(); p8.on('pageerror', e => errs.push(e.message));
    await p8.goto(URL + '#dev'); await p8.waitForTimeout(200); await p8.click('#kb'); await p8.focus('#kb');
    await p8.evaluate(() => { document.dispatchEvent(new KeyboardEvent('keydown', { key: 'HangulMode', code: '', bubbles: true })); document.dispatchEvent(new KeyboardEvent('keyup', { key: 'HangulMode', code: '', bubbles: true })); });
    for (const k of ['KeyA', 'KeyB', 'KeyC', 'KeyD', 'KeyE', 'KeyF']) await p8.keyboard.press(k);
    const kmax = await p8.innerText('#kbMax'), c1 = +(await p8.innerText('#kbCount'));
    await p8.reload(); await p8.waitForTimeout(200); await p8.click('[data-tab="dev"]'); await p8.click('#kb'); await p8.focus('#kb'); await p8.keyboard.press('KeyQ');
    const c2 = +(await p8.innerText('#kbCount'));
    ok(kmax === '1' && c2 === c1 + 1, '키보드: 한/영 키 안 남음(최대 동시 ' + kmax + ')·새로 고침 뒤 키 수 ' + c1 + ' → ' + c2);
    await p8.context().close();
  }

  // 점검 프로그램: 게이트웨이 정상·외부 핑 전부 무응답 → TCP 도 실패면 '외부 인터넷 응답 없음', TCP 성공이면 '핑만 막힘'
  {
    const pr = await page.evaluate(() => { const P = window.__pcbang; const pings = [{ name: 'gw', isGateway: true, avg: 1, loss: 0, recv: 20 }, { name: 'KT', avg: null, loss: 100, recv: 0 }];
      const run = tcp => P.problems ? P.problems({ det: {}, dev: {}, bench: {}, manual: {}, opt: P.S.opt, native: { pings, tcp } }).map(x => x.id) : null; return [run([{ name: 'n', ok: false }]), run([{ name: 'n', ok: true }])]; });
    ok(pr[0] && pr[0].indexOf('extdead') >= 0 && pr[1].indexOf('extping') >= 0 && pr[1].indexOf('extdead') < 0, '점검 프로그램: 외부 핑 전부 무응답 판정 (' + (pr[0] || []).filter(x => /ext/.test(x)) + ' / ' + (pr[1] || []).filter(x => /ext/.test(x)) + ')');
  }

  // 실전 테스트: 60fps 상한 + 144Hz 모니터면 '묶여 있음' 안내, 서든 200(엔진 상한)은 안내 없음
  {
    const cp = await page.evaluate(() => { const P = window.__pcbang; return null; });
    const mk = (seat, app, avg, hz) => 'PCBANGG1:' + b64({ v: 1, kind: 'game', seat, time: '2026-11-21 11:0' + seat, app, hz, fps: { avg, low1: avg * 0.8 }, cpu: { avg: 40 }, gpu: { utilAvg: 50 }, tl: {} });
    await page.click('[data-tab="game"]');
    await page.evaluate(c => { document.querySelector('#gtPaste').value = c; document.querySelector('#gtImport').click(); }, [mk(71, 'TslGame.exe', 60.1, 144), mk(72, 'SuddenAttack.exe', 199.6, 240)].join('\n'));
    await page.waitForTimeout(200);
    const t = await page.innerText('#gtList');
    const i71 = await page.$$eval('[data-gt]', (els) => els.findIndex(e => /71번/.test(e.innerText))), i72 = await page.$$eval('[data-gt]', (els) => els.findIndex(e => /72번/.test(e.innerText)));
    await page.click('[data-gt="' + i71 + '"]'); const d71 = await page.innerText('#gtDetail');
    await page.click('[data-gt="' + i72 + '"]'); const d72 = await page.innerText('#gtDetail');
    ok(/60에 묶여/.test(d71) && !/묶여/.test(d72), '실전 테스트: 60fps 상한은 안내·서든 200 은 안내 없음');
  }

  // 매장 현황: 오래된 점검 결과를 나중에 넣어도 최신 결과 유지, 이력 방향·중복
  {
    const p9 = await (await browser.newContext()).newPage(); p9.on('pageerror', e => errs.push(e.message));
    await p9.goto(URL); await p9.waitForTimeout(200);
    const nat = (time, drv) => 'PCBANG1:' + b64({ v: 2, time, seat: 61, computer: 'PC-061', cpu: 'Intel(R) Core(TM) i5-12400F', gpus: [{ name: 'NVIDIA GeForce RTX 4060', vram: 8, driver: drv }], ramGB: 16, os: 'win11' });
    const imp = async t => { await p9.evaluate(t => { document.querySelector('#shopPaste').value = t; document.querySelector('#shopImportBtn').click(); }, t); await p9.waitForTimeout(150); };
    const A = nat('2026-11-20 10:00', '566.03'), B = nat('2026-11-21 09:00', '572.16');
    await imp(B); await imp(A); await imp(B); await imp(A);
    const e = await p9.evaluate(() => JSON.parse(localStorage.getItem('pcbang_store_v1'))['seat:61']);
    ok(e.native.gpus[0].driver === '572.16' && e.history.length === 1 && e.history[0].from === '2026-11-20 10:00', '매장 현황: 오래된 결과가 최신을 덮지 않음·이력 1개 방향 맞음 (' + e.native.gpus[0].driver + ', 이력 ' + e.history.length + ')');
    await p9.context().close();
  }

  // 부품 우선순위: 점검 프로그램 값이 직접 입력보다 우선, 무시된 직접 입력은 알림
  {
    const sp = await page.evaluate(() => { const P = window.__pcbang, S = P.S; const base = { det: {}, dev: {}, bench: {}, opt: S.opt, manual: { gpu: 'RTX 3060', ram: '8' } };
      const a = P.spec(Object.assign({}, base, { native: {} })), b = P.spec(Object.assign({}, base, { native: { gpus: [{ name: 'NVIDIA GeForce RTX 4060', vram: 8 }], ramGB: 16 } }));
      return [a.gpu && a.gpu.name, a.ram, b.gpu && b.gpu.name, b.ram, b.manualIgnored.length]; });
    ok(sp.join() === 'RTX 3060,8,RTX 4060,16,2', '부품 우선순위: 점검 프로그램 > 직접 입력, 무시된 직접 입력 알림 (' + sp.join() + ')');
  }

  // 매장 현황: 같은 PC 가 'PC 이름' 줄과 '좌석' 줄로 갈라지지 않음 (양쪽 순서)
  {
    const pA = await (await browser.newContext()).newPage(); pA.on('pageerror', e => errs.push(e.message));
    await pA.goto(URL); await pA.waitForTimeout(200);
    const nat = (seat, comp, time) => 'PCBANG1:' + b64({ v: 2, time, seat, computer: comp, cpu: 'Intel(R) Core(TM) i5-12400F', gpus: [{ name: 'NVIDIA GeForce RTX 4060', vram: 8 }], ramGB: 16, os: 'win11' });
    const imp = async t => { await pA.evaluate(t => { document.querySelector('#shopPaste').value = t; document.querySelector('#shopImportBtn').click(); }, t); await pA.waitForTimeout(150); };
    await imp(nat(null, 'PC-030', '2026-11-20 10:00')); await imp(nat(30, 'PC-030', '2026-11-21 10:00'));   // 이름 줄 먼저 → 좌석 줄로 합침
    await imp(nat(40, 'PC-040', '2026-11-20 10:00')); await imp(nat(null, 'PC-040', '2026-11-21 10:00')); // 좌석 줄 먼저 → 이름만 온 결과도 그 줄로
    const keys = await pA.evaluate(() => Object.keys(JSON.parse(localStorage.getItem('pcbang_store_v1'))).sort().join());
    const t40 = await pA.evaluate(() => JSON.parse(localStorage.getItem('pcbang_store_v1'))['seat:40'].native.time);
    ok(keys === 'seat:30,seat:40' && t40 === '2026-11-21 10:00', '매장 현황: 같은 PC 는 한 줄 (' + keys + ', 40번 최신 ' + t40 + ')');
    await pA.context().close();
  }

  // 매장 현황 CSV·RAM: 빈 값은 빈 칸('- 아님), 게이트웨이 0.1 단위, 브라우저 '8+'보다 실전 테스트의 정확한 RAM 우선
  {
    const pB = await (await browser.newContext({ acceptDownloads: true })).newPage(); pB.on('pageerror', e => errs.push(e.message));
    await pB.goto(URL); await pB.waitForTimeout(200);
    const web = 'PCBANGW1:' + b64({ v: 1, seat: '81', at: Date.now(), det: { renderer: '', threads: 8, memGB: 8 }, manual: {}, bench: {}, dev: {} });
    const game = 'PCBANGG1:' + b64({ v: 1, kind: 'game', seat: 81, time: '2026-11-21 12:00', app: 'TslGame.exe', ramGB: 16, fps: { avg: 100, low1: 70 }, cpu: {}, gpu: {}, tl: {} });
    const nat = 'PCBANG1:' + b64({ v: 2, time: '2026-11-21 10:00', seat: 82, cpu: 'Intel(R) Core(TM) i5-12400F', gpus: [{ name: 'NVIDIA GeForce RTX 4060', vram: 8 }], ramGB: 16, os: 'win11', pings: [{ name: 'gw', isGateway: true, avg: 1.234, loss: 0, recv: 20 }] });
    await pB.evaluate(t => { document.querySelector('#shopPaste').value = t; document.querySelector('#shopImportBtn').click(); }, [web, game, nat].join('\n')); await pB.waitForTimeout(300);
    await pB.click('[data-tab="log"]'); await pB.waitForTimeout(150);
    const [dl] = await Promise.all([pB.waitForEvent('download'), pB.click('#shopCsv')]);
    const csv = require('fs').readFileSync(await dl.path(), 'utf8').split('\r\n');
    const r81 = csv.find(l => l.startsWith('81,')) || '', r82 = csv.find(l => l.startsWith('82,')) || '';
    ok(!/'-/.test(r81) && r81.split(',')[5] === '16' && r82.split(',')[7] === '1.2', 'CSV: 빈 칸·RAM 16(실전 테스트 우선)·게이트웨이 1.2 (' + r81.split(',').slice(3, 6).join('|') + ' / ' + r82.split(',')[7] + ')');
    await pB.context().close();
  }

  // XMP: 메모리 오버클럭이 막힌 칩셋(H610M·B460M)은 경고 대신 참고, B760 은 그대로 경고
  {
    const xm = await page.evaluate(() => { const P = window.__pcbang; const run = board => P.problems({ det: {}, dev: {}, bench: {}, manual: {}, opt: P.S.opt, native: { board, ramXmpOff: true, ramSpeed: 2666, ramRated: 3200 } }).filter(x => /^xmp/.test(x.id)).map(x => x.id).join(); return [run('ASUS PRIME H610M-E D4'), run('MSI B460M PRO'), run('ASUS PRIME B760M-K')]; });
    ok(xm.join('/') === 'xmplock/xmplock/xmp', 'XMP: H610M·B460M 은 참고, B760 은 경고 (' + xm.join('/') + ')');
  }

  // 전원 관리: 듀얼 CCD X3D 는 균형 조정이 정상, 일반 CPU 는 균형 조정 경고
  {
    const pw = await page.evaluate(() => { const P = window.__pcbang; const run = (cpu, power) => P.problems({ det: {}, dev: {}, bench: {}, manual: {}, opt: P.S.opt, native: { cpu, power } }).filter(x => x.id === 'power').map(x => x.lv).join() || '-'; return [run('AMD Ryzen 9 7950X3D 16-Core Processor', '균형 조정'), run('AMD Ryzen 9 7950X3D 16-Core Processor', '고성능'), run('AMD Ryzen 7 7800X3D 8-Core Processor', '균형 조정')]; });
    ok(pw.join('/') === '-/info/warn', '전원 관리: 7950X3D 균형 정상·고성능 참고, 7800X3D 균형 경고 (' + pw.join('/') + ')');
  }

  // 모니터가 내장 그래픽 단자에 연결: 외장 그래픽이 있으면 '고칠 것', 내장 그래픽만 있는 PC 는 아님
  {
    const ig = await page.evaluate(() => { const P = window.__pcbang; const run = (gpus, adapter) => P.problems({ det: {}, dev: {}, bench: {}, manual: {}, opt: P.S.opt, native: { hz: 60, monitorMaxHz: 60, gpus, displays: [{ name: 'M', res: '1920x1080', hz: 60, maxHz: 60, primary: true, adapter }] } }).some(x => x.id === 'igport');
      return [run([{ name: 'NVIDIA GeForce RTX 4060' }, { name: 'Intel(R) UHD Graphics 730' }], 'Intel(R) UHD Graphics 730'), run([{ name: 'NVIDIA GeForce RTX 4060' }], 'NVIDIA GeForce RTX 4060'), run([{ name: 'Intel(R) UHD Graphics 730' }], 'Intel(R) UHD Graphics 730')]; });
    ok(ig.join() === 'true,false,false', '모니터 단자: 외장 그래픽 있는데 내장 단자면 경고, 정상 연결·내장만 있는 PC 는 아님 (' + ig.join() + ')');
  }

  // 주사율: 240Hz 모니터를 144Hz 로 쓰면 경고·체크리스트 불량, 143/144 는 정상
  {
    const hl = await page.evaluate(() => { const P = window.__pcbang; const run = (hz, mx) => P.problems({ det: {}, dev: {}, bench: {}, manual: {}, opt: P.S.opt, native: { hz, monitorMaxHz: mx } }).some(x => x.id === 'hzlow') + ':' + P.chkHz({}, { hz, monitorMaxHz: mx })[0]; return [run(144, 240), run(143, 144)]; });
    ok(hl.join('/') === 'true:bad/false:ok', '주사율: 최대보다 낮은 설정(144/240) 경고, 143/144 정상 (' + hl.join('/') + ')');
  }

  // 네트워크: 와이파이 867Mbps 에 '랜 연결 속도' 경고 안 함, 유선 100Mbps 는 경고
  {
    const nw = await page.evaluate(() => { const P = window.__pcbang; const run = a => P.problems({ det: {}, dev: {}, bench: {}, manual: {}, opt: P.S.opt, native: { adapter: a } }).filter(x => /wifi|link/.test(x.id)).map(x => x.id).join() || '-'; return [run('무선(와이파이) · Intel(R) Wi-Fi 6 AX201 867Mbps'), run('유선 · Realtek PCIe GbE Family Controller 100Mbps')]; });
    ok(nw.join('/') === 'wifi/link', '네트워크: 와이파이는 와이파이 경고만, 유선 100Mbps 는 속도 경고 (' + nw.join('/') + ')');
  }

  // TPM 1.2 는 Win11 뱅가드 실행 불가, 노하드 PC 보안 부팅 안내는 PXE 주의
  {
    const tp = await page.evaluate(() => { const P = window.__pcbang; const run = nat => P.problems({ det: {}, dev: {}, bench: {}, manual: {}, opt: P.S.opt, native: Object.assign({ os: 'win11' }, nat) }); return [run({ tpm: '있음 (1.2)', secureBoot: '켜짐' }).some(x => x.id === 'tpm'), /노하드/.test((run({ tpm: '있음 (2.0)', secureBoot: '꺼짐', diskless: true }).find(x => x.id === 'sb') || {}).fix || '')]; });
    ok(tp.join() === 'true,true', 'TPM 1.2 경고·노하드 보안 부팅 안내 (' + tp.join() + ')');
  }

  // 게이트웨이 핑: 1번 손실·한 번 튐은 참고, 2/20 손실·계속 느림은 고칠 것
  {
    const gg = await page.evaluate(() => { const P = window.__pcbang; const run = g => P.problems({ det: {}, dev: {}, bench: {}, manual: {}, opt: P.S.opt, native: { pings: [Object.assign({ name: 'gw', isGateway: true, recv: 20 }, g)] } }).filter(x => /^gw/.test(x.id)).map(x => x.lv).join() || '-';
      return [run({ loss: 5, recv: 19, avg: 0.9, med: 1, min: 0 }), run({ loss: 0, avg: 3.9, med: 1, min: 0, max: 60 }), run({ loss: 10, recv: 18, avg: 1, med: 1 }), run({ loss: 0, avg: 8.2, med: 8, min: 6 })]; });
    ok(gg.join('/') === 'info/info/bad/bad', '게이트웨이 핑: 1번 손실·한 번 튐 참고, 2번 손실·계속 느림 고칠 것 (' + gg.join('/') + ')');
  }

  // 노하드 PC: 디스크 여유 공간·재부팅 대기는 참고(서버 이미지에서), 일반 PC 는 경고
  {
    const dk = await page.evaluate(() => { const P = window.__pcbang; const run = dl => P.problems({ det: {}, dev: {}, bench: {}, manual: {}, opt: P.S.opt, native: { diskless: dl, rebootPending: true, disks: [{ name: 'C:', size: 100, free: 5 }] } }).filter(x => /^(disk|reboot)$/.test(x.id)).map(x => x.lv).join(); return [run(false), run(true)]; });
    ok(dk.join('/') === 'warn,warn/info,info', '노하드: 디스크·재부팅 대기는 참고, 일반 PC 는 경고 (' + dk.join('/') + ')');
  }

  // NVIDIA 드라이버 표시: 32.0.15.6603 → 566.03, AMD 는 그대로
  {
    const dv = await page.evaluate(() => [window.__pcbang.drvText({ name: 'NVIDIA GeForce RTX 4060', driver: '32.0.15.6603' }), window.__pcbang.drvText({ name: 'AMD Radeon RX 7600', driver: '31.0.24027.1012' })]);
    ok(/^566\.03/.test(dv[0]) && dv[1] === '31.0.24027.1012', '드라이버 표시: NVIDIA 566.03, AMD 그대로 (' + dv.join(' / ') + ')');
  }

  // 실측 FPS 데이터: 같은 그래픽+CPU 기록 중간값을 먼저, 없으면 같은 그래픽(CPU 다름), 없으면 없음
  {
    const pD = await (await browser.newContext()).newPage(); pD.on('pageerror', e => errs.push(e.message));
    await pD.goto(URL + '#game'); await pD.waitForTimeout(200);
    const mk = (seat, cpu, avg) => 'PCBANGG1:' + b64({ v: 1, kind: 'game', seat, time: '2026-12-09 12:0' + seat, app: 'TslGame.exe', cpuName: cpu, gpuName: 'NVIDIA GeForce RTX 4060', resH: 1080, fps: { avg, low1: avg * 0.6 }, cpu: {}, gpu: {}, tl: {} });
    await pD.evaluate(c => { document.querySelector('#gtPaste').value = c; document.querySelector('#gtImport').click(); }, [mk(1, 'Intel(R) Core(TM) i5-12400F', 180), mk(2, 'Intel(R) Core(TM) i5-12400F', 205), mk(3, 'Intel(R) Core(TM) i5-12400F', 190), mk(4, 'Intel(R) Core(TM) i7-14700F', 260)].join('\n'));
    await pD.waitForTimeout(250);
    const lk = await pD.evaluate(() => { const P = window.__pcbang; const sp = c => ({ gpu: P.matchGpu('RTX 4060'), cpu: P.matchCpu(c) }); const a = P.fpsLookup('pubg', sp('i5-12400'), '1080'), b2 = P.fpsLookup('pubg', sp('Ryzen 5 5600X'), '1080'), c2 = P.fpsLookup('val', sp('i5-12400'), '1080'); return [a && a.avg, a && a.exact, b2 && b2.n, b2 && b2.exact, c2]; });
    ok(lk[0] === 190 && lk[1] === true && lk[2] === 4 && lk[3] === false && lk[4] === null, '실측 FPS: 같은 그래픽+CPU 중간값 190, CPU 다르면 같은 그래픽 4회, 기록 없으면 없음 (' + lk.join() + ')');
    await pD.context().close();
  }

  // 실측 FPS: VRAM 만 다른 모델(RTX 3060 8GB/12GB) — nvidia-smi VRAM 으로 정확한 모델 기록, 없으면 같은 계열로 찾기
  {
    const pV = await (await browser.newContext()).newPage(); pV.on('pageerror', e => errs.push(e.message));
    await pV.goto(URL + '#game'); await pV.waitForTimeout(200);
    await pV.evaluate(c => { document.querySelector('#gtPaste').value = c; document.querySelector('#gtImport').click(); }, 'PCBANGG1:' + b64({ v: 1, kind: 'game', seat: 1, time: '2026-12-09 14:01', app: 'TslGame.exe', gpuName: 'NVIDIA GeForce RTX 3060', cpuName: 'Intel(R) Core(TM) i5-12400F', resH: 1080, fps: { avg: 150, low1: 90 }, cpu: {}, gpu: { vramTotal: 8188 }, tl: {} }));
    await pV.waitForTimeout(200);
    const v = await pV.evaluate(() => { const P = window.__pcbang; const sp = n => ({ gpu: P.matchGpu(n), cpu: P.matchCpu('i5-12400') }); const a = P.fpsLookup('pubg', sp('RTX 3060 8GB'), '1080'), c = P.fpsLookup('pubg', sp('RTX 3060'), '1080'); return [P.fpsDb()[0].gpu, a && a.exact, c && c.family]; });
    ok(v.join() === 'RTX 3060 8GB,true,true', '실측 FPS: RTX 3060 8GB 정확히 기록, 12GB PC 는 같은 계열로 표시 (' + v.join() + ')');
    await pV.context().close();
  }

  // PresentMon 표시 정보·CapFrameX 식 프레임 품질: 창 모드(복사)·수직 동기화·입력 지연·끊긴 시간·불균일 판정, 이상한 표시 방식 문자열은 버림
  {
    const pP = await (await browser.newContext()).newPage(); pP.on('pageerror', e => errs.push(e.message));
    await pP.goto(URL + '#game'); await pP.waitForTimeout(200);
    const mk = (seat, mode) => 'PCBANGG1:' + b64({ v: 1, kind: 'game', seat, time: '2026-12-13 10:0' + seat, app: 'TslGame.exe', hz: 144, fps: { avg: 90, low1: 60, stutters: 2, stutterPerMin: 1, stutterTimePct: 3.2, below60Pct: 4, smoothPct: 70, roughPct: 12 }, gpuBusyPct: 60, cpuBusyPct: 95, present: { mode, vsync: true, tearing: false, droppedPct: 15, displayedFps: 76 }, latency: { n: 300, med: 62, p95: 90 }, cpu: {}, gpu: {}, tl: {} });
    await pP.evaluate(c => { document.querySelector('#gtPaste').value = c; document.querySelector('#gtImport').click(); }, mk(1, 'Composed: Copy with GPU GDI'));
    await pP.waitForTimeout(250);
    const d = await pP.innerText('#gtDetail');
    const want = ['프레임 품질', '창 모드(복사, 느림)', '창 모드(복사 방식)', '수직 동기화(V-Sync) 켜짐', '입력 지연(마우스·키보드→화면) 중간 62ms', '끊긴 프레임이 전체 시간의 3.2%', '프레임 시간이 고르지 않음', '화면에 못 나간 프레임 15%'];
    const miss = want.filter(w => d.indexOf(w) < 0);
    ok(!miss.length, 'PresentMon 표시 정보·프레임 품질 표시와 판정' + (miss.length ? ' (없음: ' + miss.join(' / ') + ')' : ''));
    await pP.evaluate(c => { document.querySelector('#gtPaste').value = c; document.querySelector('#gtImport').click(); }, mk(2, '<img src=x onerror=alert(1)>'));
    await pP.waitForTimeout(250);
    const bad = await pP.evaluate(() => JSON.parse(localStorage.getItem('pcbang_games_v1')).filter(g => g.seat === '2').map(g => g.present.mode)[0]);
    ok(bad === '', 'PresentMon 표시 방식: 허용 안 된 문자열은 버림 (' + bad + ')');
    await pP.context().close();
  }

  // 화면 멈춤(1초 넘는 프레임)·게임 창이 뒤에 있던 시간: 판정·표시, 15% 넘게 뒤에 있었으면 실측 FPS 데이터에서 뺌
  {
    const pF = await (await browser.newContext()).newPage(); pF.on('pageerror', e => errs.push(e.message));
    await pF.goto(URL + '#game'); await pF.waitForTimeout(200);
    const mk = (seat, awayS, exS) => 'PCBANGG1:' + b64({ v: 1, kind: 'game', seat, time: '2026-12-13 11:0' + seat, app: 'TslGame.exe', gpuName: 'NVIDIA GeForce RTX 4060', cpuName: 'Intel(R) Core(TM) i5-12400F', resH: 1080, hz: 144, durationS: 60, awayS, fps: Object.assign({ avg: 140, low1: 90, freezeN: 2, freezeMaxMs: 3200, pauseS: 0 }, exS != null ? { exS } : {}), cpu: {}, gpu: {}, tl: {} });
    const imp = async c => { await pF.evaluate(x => { document.querySelector('#gtPaste').value = x; document.querySelector('#gtImport').click(); }, c); await pF.waitForTimeout(250); };
    await imp(mk(3, 0));
    let d = await pF.innerText('#gtDetail');
    const st = await pF.evaluate(() => { const li = [...document.querySelectorAll('#gtDetail .fixlist li')].find(x => /1초 넘게 멈춤/.test(x.textContent)); return li ? li.querySelector('.pill').textContent : ''; });
    ok(d.indexOf('게임 화면이 1초 넘게 멈춤 2번 (가장 길게 3.2초)') >= 0 && d.indexOf('화면 멈춤 1초 이상') >= 0 && st === '고칠 것' && d.indexOf('맨 앞에 없었음') < 0, '화면 멈춤: 고칠 것으로 표시 (' + st + ')');
    await imp(mk(4, 12));
    d = await pF.innerText('#gtDetail');
    const st2 = await pF.evaluate(() => { const li = [...document.querySelectorAll('#gtDetail .fixlist li')].find(x => /1초 넘게 멈춤/.test(x.textContent)); return li ? li.querySelector('.pill').textContent : ''; });
    const db = await pF.evaluate(() => JSON.parse(localStorage.getItem('pcbang_fpsdb_v1') || '[]').map(r => r.id));
    ok(d.indexOf('측정 중 12초 동안 게임 창이 맨 앞에 없었음') >= 0 && d.indexOf('실측 FPS 데이터에 넣지 않았어요') >= 0 && st2 === '확인', '게임 창이 뒤에 있던 시간: 판정·멈춤은 확인으로 낮춤 (' + st2 + ')');
    ok(db.some(id => /11:03/.test(id)) && !db.some(id => /11:04/.test(id)), '측정 시간 15% 넘게 다른 창이면 실측 FPS 데이터에 안 넣음 (' + db.join(' , ') + ')');
    // 점검 프로그램이 게임 창을 내려 둔 때의 프레임을 빼고 계산한 결과(fps.exS)는 측정 시간의 절반까지 넣음(뺀 시간 안내), 절반을 넘으면 안 넣음
    await imp(mk(5, 12, 12)); const d5 = await pF.innerText('#gtDetail');
    await imp(mk(6, 40, 40)); const d6 = await pF.innerText('#gtDetail');
    const db2 = await pF.evaluate(() => JSON.parse(localStorage.getItem('pcbang_fpsdb_v1') || '[]').map(r => r.id));
    ok(db2.some(id => /11:05/.test(id)) && !db2.some(id => /11:06/.test(id)) && /게임 창을 내려 둔\(Alt\+Tab\) 때를 앞뒤로 넉넉히 잡아 12(\.0)?초는 FPS·1% 최저·끊김 계산에서 뺐어요/.test(d5) && !/넣지 않았어요/.test(d5) && /실측 FPS 데이터에 넣지 않았어요/.test(d6),
      'Alt+Tab 때를 뺀 결과: 절반까지 실측 FPS 데이터에 넣음·뺀 시간 안내 (' + db2.join(' , ') + ')');
    // 이전 테스트와 비교: 한쪽만 게임 창을 내려 둔 때를 빼고 계산했고 다른 쪽(예전 점검 프로그램 결과)에 다른 창 시간이 있으면 그대로 비교하기 어렵다고 알림
    const mkT = (time, awayS, exS, low1) => 'PCBANGG1:' + b64(Object.assign(JSON.parse(Buffer.from(mk(8, awayS, exS).slice(9), 'base64').toString('utf8')), { time, fps: Object.assign({ avg: 140, low1, freezeN: 0, pauseS: 0 }, exS != null ? { exS } : {}) }));
    await imp(mkT('2026-12-13 12:01', 8, null, 9)); await imp(mkT('2026-12-13 12:02', 8, 2.5, 120)); const d8 = await pF.innerText('#gtDetail');
    await imp(mkT('2026-12-13 12:03', 0, null, 118)); await imp(mkT('2026-12-13 12:04', 0, 0, 119)); const d9 = await pF.innerText('#gtDetail');
    const cmpTxt = /한쪽만 게임 창을 내려 둔\(Alt\+Tab\) 때를 빼고 계산한 결과라 평균·1% 최저·끊김은 그대로 비교하기 어려워요/;
    ok(/이전 테스트\(2026-12-13 12:01\)와 비교/.test(d8) && cmpTxt.test(d8) && /이전 테스트\(2026-12-13 12:03\)와 비교/.test(d9) && !cmpTxt.test(d9), '이전 테스트와 비교: 한쪽만 Alt+Tab 때를 빼고 계산했고 다른 쪽에 다른 창 시간이 있으면 알림 (' + cmpTxt.test(d8) + ', ' + cmpTxt.test(d9) + ')');
    // 다른 창 시간은 빼지 않은 쪽 것만 봄: 뺀 쪽(이전)에 다른 창 시간이 있고 빼지 않은 쪽(지금)에 없으면 알리지 않음(12:05~06),
    //  빼지 않은 쪽(지금)에 있으면 알림(12:07~08), 빼지 않은 쪽이 이전이고 거기에 있으면 지금(뺀 쪽)에 없어도 알림(12:09~10)
    await imp(mkT('2026-12-13 12:05', 8, 2.5, 120)); await imp(mkT('2026-12-13 12:06', 0, null, 121)); const dA = await pF.innerText('#gtDetail');
    await imp(mkT('2026-12-13 12:07', 0, 1.0, 120)); await imp(mkT('2026-12-13 12:08', 8, null, 60)); const dB = await pF.innerText('#gtDetail');
    await imp(mkT('2026-12-13 12:09', 8, null, 60)); await imp(mkT('2026-12-13 12:10', 0, 1.0, 120)); const dC = await pF.innerText('#gtDetail');
    ok(/이전 테스트\(2026-12-13 12:05\)와 비교/.test(dA) && !cmpTxt.test(dA) && /이전 테스트\(2026-12-13 12:07\)와 비교/.test(dB) && cmpTxt.test(dB) && /이전 테스트\(2026-12-13 12:09\)와 비교/.test(dC) && cmpTxt.test(dC), '이전 테스트와 비교: 다른 창 시간은 Alt+Tab 때를 빼지 않은 쪽 것으로 봄 (' + cmpTxt.test(dA) + ', ' + cmpTxt.test(dB) + ', ' + cmpTxt.test(dC) + ')');
    // 다른 프로그램 창이 잠깐 앞에 온(알림·팝업 창) 때의 1초 넘는 멈춤: Alt+Tab 때와 섞이면 섞인 문구(확인), 게임 멈춤이 더 있으면 '게임 창이 뒤에 있던 때 N번은 뺌'
    //  (고칠 것), 알림 창 줄은 흐리게 하지 않음. 1초 기록이 본 알림 창 때(awayPopS)를 뺀 다른 창 시간이 3초 아래면 '측정 중 다른 창' 없음. 안티치트는 이름에 표시·알림 설정만
    const mkP = (seat, time, ex) => 'PCBANGG1:' + b64(Object.assign(JSON.parse(Buffer.from(mk(seat, 0).slice(9), 'base64').toString('utf8')), {
      time, fps: { avg: 140, low1: 90, freezeN: 2, freezeMaxMs: 1500, pauseS: 0, exS: 2 }, fgSw: 2, fgBrief: 1, fgApps: [{ n: 'KakaoTalk', c: 1, s: 0.4, b: 1 }, { n: '점검 프로그램 창', c: 1, s: 3, b: 0 }],
      frzN: 2, frzAwN: 2, frz1N: 0, frz1Pop: 1, frz: [{ t: 3, ms: 1500, why: ['away'], fg: '점검 프로그램 창' }, { t: 10, ms: 1500, why: ['away'], fg: 'KakaoTalk', pop: 'KakaoTalk' }] }, ex || {}));
    const fzPill = () => pF.evaluate(() => { const li = [...document.querySelectorAll('#gtDetail .fixlist li')].find(x => /1초 넘게 멈춤/.test(x.textContent)); return li ? li.querySelector('.pill').textContent : ''; });
    const fzRows = () => pF.evaluate(() => [...document.querySelectorAll('#gtDetail .frztbl tbody tr')].map(tr => tr.cells[0].textContent + (tr.classList.contains('muted') ? ' 흐림' : '') + ' ' + tr.cells[2].textContent).join(' / '));
    await imp(mkP(21, '2026-12-13 13:21')); const dP1 = await pF.innerText('#gtDetail'), pl1 = await fzPill(), rw1 = await fzRows();
    ok(dP1.indexOf('게임 화면이 1초 넘게 멈춤 2번 (가장 길게 1.5초)') >= 0 && dP1.indexOf('1초 넘게 멈춘 때는 모두 게임 창이 뒤에 있던 때예요. 그중 1번은 다른 프로그램 창이 잠깐 게임 창 앞에 온 때라, 직접 바꾼 게 아니면 아래 확인에 나온 프로그램의 알림을 끄거나 시작 프로그램에서 빼세요(안티치트·PC방 관리 프로그램은 알림 설정만). 나머지는 게임 창을 내려 둔(Alt+Tab) 때라 문제 아니에요.') >= 0 && pl1 === '확인'
      && rw1 === '0:03 흐림 게임 창이 뒤에 있었음(맨 앞: 점검 프로그램 창) / 0:10 다른 프로그램 창이 잠깐 앞에 옴(맨 앞: KakaoTalk)' && dP1.indexOf('측정 중 다른 프로그램 창이 잠깐 게임 창 앞에 옴 (KakaoTalk 1번)') >= 0,
      '알림 창·Alt+Tab 이 섞인 1초 넘는 멈춤: 섞인 문구·확인, 알림 창 줄은 안 흐림 (' + pl1 + ' | ' + rw1 + ')');
    await imp(mkP(22, '2026-12-13 13:22', { fps: { avg: 140, low1: 90, freezeN: 3, freezeMaxMs: 1500, pauseS: 0, exS: 2 }, frzN: 3, frz1N: 1, frz1Ms: 1200,
      frz: [{ t: 3, ms: 1500, why: ['away'], fg: '점검 프로그램 창' }, { t: 10, ms: 1500, why: ['away'], fg: 'KakaoTalk', pop: 'KakaoTalk' }, { t: 16, ms: 1200, why: [] }] }));
    const dP2 = await pF.innerText('#gtDetail'), pl2 = await fzPill();
    ok(dP2.indexOf('게임 화면이 1초 넘게 멈춤 1번 (가장 길게 1.2초, 게임 창이 뒤에 있던 때 2번은 뺌)') >= 0 && pl2 === '고칠 것', '알림 창 멈춤과 게임 멈춤: 게임 멈춤만 세고 뒤에 있던 때는 뺌·고칠 것 (' + pl2 + ')');
    await imp(mkP(23, '2026-12-13 13:23', { awayS: 4, awayPopS: 4 })); const dP3 = await pF.innerText('#gtDetail');
    await imp(mkP(24, '2026-12-13 13:24', { awayS: 6, awayPopS: 2 })); const dP4 = await pF.innerText('#gtDetail');
    ok(!/게임 창이 맨 앞에 없었음/.test(dP3) && dP4.indexOf('측정 중 6초 동안 게임 창이 맨 앞에 없었음') >= 0, '1초 기록이 본 알림 창 때(awayPopS)를 빼고 3초 이상일 때만 측정 중 다른 창 (4초 중 4초 뺌 ' + /맨 앞에 없었음/.test(dP3) + ', 6초 중 2초 뺌 ' + /6초 동안/.test(dP4) + ')');
    await imp(mkP(25, '2026-12-13 13:25', { fps: { avg: 140, low1: 90, freezeN: 1, freezeMaxMs: 1500, pauseS: 0, exS: 2 }, fgApps: [{ n: 'vgtray', c: 1, s: 0.3, b: 1 }, { n: 'explorer', c: 1, s: 0.2, b: 0 }],
      frzN: 1, frzAwN: 1, frz: [{ t: 10, ms: 1500, why: ['away'], fg: 'vgtray', pop: 'vgtray' }] }));
    const dP5 = await pF.innerText('#gtDetail');
    ok(dP5.indexOf('측정 중 다른 프로그램 창이 잠깐 게임 창 앞에 옴 (vgtray(안티치트) 1번)') >= 0 && dP5.indexOf('안티치트·PC방 관리 프로그램은 빼지 말고 그 프로그램의 알림 설정만 확인하세요.') >= 0 && dP5.indexOf('vgtray(안티치트) 1번 0.3초, explorer(바탕 화면·작업 표시줄) 1번 0.2초') >= 0,
      '알림 창이 안티치트면 이름에 표시·빼지 말고 알림 설정만, 윈도우 셸은 쉬운 이름');
    // 알림 창 차례: 1초 넘는 멈춤을 낸 프로그램(점검 프로그램이 모든 멈춤으로 표시한 pb - 멈춤 기록은 12개까지만 옴) 먼저, 횟수가 적어도.
    //  pb 가 없던 예전 결과는 멈춤 기록의 pop 으로. 매장 현황 좌석에 붙여도(저장할 때 줄인 결과) 차례가 같음
    const fgP6 = [{ n: 'Discord', c: 3, s: 0.9, b: 3 }, { n: 'NVIDIA Share', c: 2, s: 0.6, b: 2 }, { n: 'Steam', c: 2, s: 0.5, b: 2 }, { n: 'KakaoTalk', c: 1, s: 1.2, b: 1 }];
    const p6Txt = '측정 중 다른 프로그램 창이 잠깐 게임 창 앞에 옴 (KakaoTalk 1번, Discord 3번, NVIDIA Share 2번)';
    await imp(mkP(26, '2026-12-13 13:26', { fps: { avg: 140, low1: 90, freezeN: 1, freezeMaxMs: 1500, pauseS: 0, exS: 2 }, fgSw: 8, fgBrief: 8, fgApps: fgP6.map(x => x.n === 'KakaoTalk' ? Object.assign({ pb: 1 }, x) : x), frzN: 0, frzAwN: 0, frz1Pop: 1, frz: [] }));
    const dP6 = await pF.innerText('#gtDetail'); await pF.click('#gtToShop'); await pF.waitForTimeout(150);
    await imp(mkP(27, '2026-12-13 13:27', { fps: { avg: 140, low1: 90, freezeN: 1, freezeMaxMs: 1500, pauseS: 0, exS: 2 }, fgSw: 8, fgBrief: 8, fgApps: fgP6, frzN: 1, frzAwN: 1, frz1Pop: 1, frz: [{ t: 10, ms: 1500, why: ['away'], fg: 'KakaoTalk', pop: 'KakaoTalk' }] }));
    const dP7 = await pF.innerText('#gtDetail'); await pF.click('#gtToShop'); await pF.waitForTimeout(150);
    const shP = await pF.evaluate(() => { const P = window.__pcbang, o = {}; P.shopRows().forEach(r => { if (r.seat == 26 || r.seat == 27) { const p = r.pr.find(x => x.id === 'gt-fgsteal'); o[r.seat] = (p ? p.t : '') + ' | ' + (/잠깐 게임 창 앞에 옴 \(KakaoTalk 1번, Discord 3번/.test(P.seatReportHTML(r.e.key)) ? '보고서 같음' : '보고서 다름'); } }); return o; });
    ok(dP6.indexOf(p6Txt) >= 0 && dP7.indexOf(p6Txt) >= 0 && shP[26] === p6Txt + ' | 보고서 같음' && shP[27] === p6Txt + ' | 보고서 같음',
      '알림 창 차례: 1초 넘게 멈춘 프로그램 먼저(pb·예전 결과는 멈춤 기록), 매장 현황·좌석 보고서도 같음 (' + JSON.stringify(shP) + ')');
    await pF.context().close();
  }

  // 게임 인식: 실제 실행 파일 이름 → 게임 (리니지W·2M 은 리니지 클래식과 다른 게임)
  {
    const gi = await page.evaluate(() => ['League of Legends.exe', 'VALORANT-Win64-Shipping.exe', 'TslGame.exe', 'Overwatch.exe', 'SuddenAttack.exe', 'fczf.exe', 'RobloxPlayerBeta.exe', 'MapleStory.exe', 'LOSTARK.exe', 'Lineage.exe', 'LineageW.exe', 'Lineage2M.exe'].map(x => window.__pcbang.gameIdOf(x)));
    ok(gi.join() === 'lol,val,pubg,ow,sa,fco,rbx,maple,la,lin,,', '게임 인식: 실행 파일 10개 게임 + 리니지W·2M 제외 (' + gi.join() + ')');
  }

  // 표시 방식 'Hardware: Legacy Copy to front buffer'(전체 화면, DWM 안 거침)는 창 모드 경고 아님 · 1% 최저 < 평균 절반은 순간 급락(점검 프로그램과 같은 기준) · 판정 원문 · 프레임 시간이 일정한 FPS 제한(capFps)
  {
    const pL = await (await browser.newContext()).newPage(); pL.on('pageerror', e => errs.push(e.message));
    await pL.goto(URL + '#game'); await pL.waitForTimeout(200);
    const imp = async c => { await pL.evaluate(x => { document.querySelector('#gtPaste').value = x; document.querySelector('#gtImport').click(); }, c); await pL.waitForTimeout(250); };
    const g = { v: 1, kind: 'game', seat: 5, time: '2026-12-13 15:01', app: 'TslGame.exe', hz: 144, durationS: 60, fps: { avg: 180, low1: 60, stutters: 2, stutterPerMin: 2 }, present: { mode: 'Hardware: Legacy Copy to front buffer', vsync: false }, cpu: {}, gpu: { utilAvg: 95 }, tl: {}, verdicts: ['1% 최저 60fps가 평균의 절반 미만 - 순간 프레임 급락'] };
    await imp('PCBANGG1:' + b64(g));
    const d = await pL.innerText('#gtDetail');
    ok(/전체 화면/.test(d) && !/창 모드\(복사 방식\)/.test(d) && /1% 최저 60fps가 평균\(180fps\)의 절반 미만/.test(d) && /점검 프로그램 판정 원문 1줄/.test(d), '실전 테스트: 전체 화면 복사(Legacy)는 창 모드 아님·순간 급락 판정·판정 원문');
    await imp('PCBANGG1:' + b64(Object.assign({}, g, { seat: 6, time: '2026-12-13 15:02', fps: { avg: 117.2, low1: 100, capFps: 117 }, present: null, gpu: { utilAvg: 60 }, gpuBusyPct: 50, verdicts: [] })));
    ok(/FPS가 117에 묶여 있음 \(모니터 144Hz\)/.test(await pL.innerText('#gtDetail')), '실전 테스트: 목록에 없는 FPS 제한(117)도 프레임 시간이 일정하면 묶임 안내');
    const cp = await pL.evaluate(() => { const c = window.__pcbang.capOf; return [c({ fps: { avg: 138.4 }, hz: 144, gpu: {} }), c({ fps: { avg: 117, capFps: 117 }, gpuBusyPct: 90, hz: 144, gpu: {} }), c({ fps: { avg: 141 }, hz: 144, gpu: { utilAvg: 95 } }), c({ fps: { avg: 224.5 }, hz: 240, gpu: {} }), c({ fps: { avg: 143.9 }, hz: 144, gpu: { utilAvg: 60 }, gpuBusyPct: 92 }), c({ fps: { avg: 60 }, hz: 144, gpu: { utilAvg: 82 }, gpuBusyPct: 87 }), c({ fps: { avg: 117, capFps: 117 }, gpuBusyPct: 87, hz: 144, gpu: {} })]; });
    ok(cp.join() === '138,,,224,,60,117', 'FPS 제한 판정: 리플렉스 자동 제한 138·GPU Busy 90% 이상이면 그래픽 한계(목록 값 144 에 맞아도)·그래픽 꽉 참·240Hz 자동 제한 224·GPU Busy 85~90% 는 여유가 있어 제한(60·117) (' + cp.join() + ')');
    await pL.context().close();
  }

  // 게임 중 화면 주사율(모니터 최고보다 낮으면 고칠 것)·측정 중 함께 돈 프로그램(표·판정, 안티치트는 끄라고 안 함, 이름은 글자로만)
  {
    const pH = await (await browser.newContext()).newPage(); pH.on('pageerror', e => errs.push(e.message));
    await pH.goto(URL + '#game'); await pH.waitForTimeout(200);
    const imp = async c => { await pH.evaluate(x => { document.querySelector('#gtPaste').value = x; document.querySelector('#gtImport').click(); }, c); await pH.waitForTimeout(250); };
    const g = { v: 1, kind: 'game', seat: 8, time: '2026-12-13 16:01', app: 'TslGame.exe', hz: 60, hzMax: 144, hzMaxAny: 144, resW: 1920, resH: 1080, durationS: 60, fps: { avg: 60, low1: 55, stutters: 0, stutterPerMin: 0 }, present: { mode: 'Hardware: Independent Flip', vsync: true }, cpu: {}, gpu: { utilAvg: 40 }, tl: {} };
    await imp('PCBANGG1:' + b64(g));
    let d = await pH.innerText('#gtDetail');
    ok(/고칠 것 게임 화면이 60Hz로 나옴 \(모니터 최고 144Hz\)/.test(d) && /게임 화면 \(모니터 최고 144Hz\)/.test(d) && !/FPS가 60에 묶여/.test(d), '실전 테스트: 게임 화면 60Hz(모니터 최고 144Hz)는 고칠 것, FPS 제한으로 따로 안 알림');
    await imp('PCBANGG1:' + b64(Object.assign({}, g, { seat: 9, time: '2026-12-13 16:02', hz: 60, hzMax: 60, hzMaxAny: 144, resW: 1280, resH: 960 })));
    d = await pH.innerText('#gtDetail');
    ok(/게임 해상도 1280x960에서는 60Hz까지만 나옴 \(모니터 최고 144Hz\)/.test(d) && /게임 화면 \(이 해상도 최고 60Hz · 모니터 최고 144Hz\)/.test(d) && !/모니터 최고 60Hz/.test(d), '실전 테스트: 모니터 기본이 아닌 게임 해상도에서 주사율이 묶이면 안내(모니터 최고는 144Hz 로)');
    await imp('PCBANGG1:' + b64(Object.assign({}, g, { seat: 10, time: '2026-12-13 16:03', hz: 144, hzMax: 144, fps: { avg: 120, low1: 40, stutters: 9, stutterPerMin: 9 }, present: { mode: 'Composed: Flip', vsync: false }, gpu: { utilAvg: 95 },
      bg: [{ name: 'MsMpEng', label: 'Windows 보안 검사', cpu: 25 }, { name: 'NVIDIA Share', label: 'NVIDIA 앱 오버레이·녹화', cpu: 1, enc: 8 }, { name: 'chrome', label: '웹 브라우저', cpu: 6, fps: 30 }, { name: 'vgc', label: '라이엇 뱅가드 안티치트', ac: true, cpu: 12 }, { name: '<img src=x onerror=alert(1)>', label: '<img src=y onerror=alert(2)>', cpu: 15, enc: 5, fps: 40 }, 'junk', null] })));
    d = await pH.innerText('#gtDetail');
    const imgN = await pH.$$eval('#gtDetail img', x => x.length);
    ok(/측정 중 함께 돈 프로그램/.test(d) && /확인 측정 중 다른 프로그램이 CPU를 많이 씀: MsMpEng\(Windows 보안 검사\) 25%/.test(d) && !/CPU를 많이 씀:[^\n]*vgc/.test(d)
      && /확인 그래픽카드 영상 인코더\(녹화·방송\) 사용: NVIDIA Share\(NVIDIA 앱 오버레이·녹화\) 8%/.test(d) && /확인 게임 말고 화면을 계속 그린 프로그램: chrome\(웹 브라우저\) 약 30fps/.test(d)
      && /측정 중 CPU를 쓴 다른 프로그램: MsMpEng\(Windows 보안 검사\) 25%, chrome\(웹 브라우저\) 6%/.test(d) && /<img src=x/.test(d) && /<img src=y/.test(d) && imgN === 0 && !/고칠 것 게임 화면이/.test(d),
      '실전 테스트: 함께 돈 프로그램 표·CPU·녹화·화면 그리기 판정, 끊김 조언에 이름, 안티치트 제외, 이름·설명은 글자로만 (img ' + imgN + ')');
    // 같은 결과를 매장 현황 좌석에 붙여도 좌석 보고서·매장 표에 태그로 들어가지 않음
    await pH.click('#gtToShop'); await pH.waitForTimeout(150);
    const rep10 = await pH.evaluate(() => { const P = window.__pcbang, r = P.shopRows().filter(x => String(x.seat) === '10')[0]; return r ? P.seatReportHTML(r.e.key) : ''; });
    await pH.click('[data-tab="log"]'); await pH.waitForTimeout(200);
    const shopImg = await pH.$$eval('#shopTbl img', x => x.length);
    ok(rep10 && !/<img/i.test(rep10) && /&lt;img src=x/.test(rep10) && /&lt;img src=y/.test(rep10) && shopImg === 0, '매장 현황: 함께 돈 프로그램의 악성 이름·설명은 좌석 보고서·매장 표에 글자로만 (img ' + shopImg + ')');
    await pH.click('[data-tab="game"]'); await pH.waitForTimeout(150);
    await imp('PCBANGG1:' + b64(Object.assign({}, g, { seat: 8, time: '2026-12-13 16:30', hz: 144, hzMax: 144, fps: { avg: 140, low1: 120, stutters: 0, stutterPerMin: 0 } })));
    d = await pH.innerText('#gtDetail');
    ok(/게임 화면 60→144Hz/.test(d) && !/고칠 것/.test(d), '실전 테스트: 이전 테스트와 비교에 게임 화면 주사율 변화(60→144Hz)');
    await imp('PCBANGG1:' + b64(Object.assign({}, g, { seat: 11, time: '2026-12-13 16:40', hz: 60, hzMax: null, hzMaxAny: null, fps: { avg: 140, low1: 120, stutters: 0, stutterPerMin: 0 } })));
    await imp('PCBANGG1:' + b64(Object.assign({}, g, { seat: 11, time: '2026-12-13 16:45', hz: 144, hzMax: 144, fps: { avg: 141, low1: 121, stutters: 0, stutterPerMin: 0 } })));
    d = await pH.innerText('#gtDetail');
    ok(!/게임 화면 \d+→\d+Hz/.test(d), '실전 테스트: 게임 중 주사율이 없는 옛 결과(바탕 화면 값)와는 주사율 변화를 비교하지 않음');
    await pH.context().close();
  }

  // 매장 현황: 게임 테스트의 '바탕 화면 주사율 낮음'은 PC 점검의 같은 판정과 겹치면 하나만(값이 다르면 둘 다), 게임 여러 개의 같은 문제는 한 번만 더 심한 단계로
  {
    const pS = await (await browser.newContext()).newPage(); pS.on('pageerror', e => errs.push(e.message));
    await pS.goto(URL + '#log'); await pS.waitForTimeout(200);
    const nat = (seat, hz, maxHz) => 'PCBANG1:' + b64({ v: 2, time: '2026-12-13 17:00', seat: seat, cpu: 'Intel(R) Core(TM) i5-12400F', gpus: [{ name: 'NVIDIA GeForce RTX 4060', vram: 8 }], ramGB: 16, os: 'win11', hz: hz, displays: [{ name: 'Mon', res: '1920x1080', hz: hz, maxHz: maxHz, primary: true }] });
    const gm = (seat, app, t, hz, hzDesk, hzMax) => 'PCBANGG1:' + b64({ v: 1, kind: 'game', seat: seat, time: '2026-12-13 ' + t, app: app, hz: hz, hzMax: hzMax, hzMaxAny: hzMax, hzDesk: hzDesk, deskW: 1920, deskH: 1080, resW: 1920, resH: 1080, durationS: 60, fps: { avg: hz, low1: hz - 5, stutters: 0, stutterPerMin: 0 }, cpu: {}, gpu: { utilAvg: 40 }, tl: {} });
    const codesS = [nat(21, 60, 144), gm(21, 'TslGame.exe', '17:01', 60, 60, 144), nat(22, 144, 165), gm(22, 'TslGame.exe', '17:02', 60, 60, 165), gm(23, 'TslGame.exe', '17:03', 144, 144, 165), gm(23, 'VALORANT-Win64-Shipping.exe', '17:04', 60, 60, 165)];
    await pS.evaluate(t => { document.querySelector('#shopPaste').value = t; document.querySelector('#shopImportBtn').click(); }, codesS.join('\n')); await pS.waitForTimeout(300);
    const rs = await pS.evaluate(() => { const o = {}; window.__pcbang.shopRows().forEach(r => { o[r.seat] = r.pr.map(p => p.id + ':' + p.lv); }); return o; });
    const has = (s2, x) => (rs[s2] || []).indexOf(x) >= 0, cnt = (s2, id) => (rs[s2] || []).filter(x => x.split(':')[0] === id).length;
    ok(has('21', 'hz60:bad') && !cnt('21', 'gt-hzdesk') && has('22', 'hzlow:warn') && has('22', 'gt-hzdesk:bad') && cnt('23', 'gt-hzdesk') === 1 && has('23', 'gt-hzdesk:bad'),
      '매장 현황: 바탕 화면 주사율은 PC 점검과 같으면 한 번만·다르면 둘 다·게임 두 개의 같은 문제는 한 번만 심한 쪽(고칠 것)으로 (' + JSON.stringify(rs) + ')');
    await pS.context().close();
  }

  // 결과 코드 사이에 좌석 번호 줄(12번 등)을 적어 붙여 넣어도 모두 읽힘, 점검 프로그램 결과 뒤에 '5번 자리'가 붙어도 적용
  {
    const pC = await (await browser.newContext()).newPage(); pC.on('pageerror', e => errs.push(e.message));
    await pC.goto(URL + '#game'); await pC.waitForTimeout(200);
    const mk = s => 'PCBANGG1:' + b64({ v: 1, kind: 'game', seat: s, time: '2026-12-13 16:0' + (s - 10), app: 'TslGame.exe', fps: { avg: 150, low1: 100 }, cpu: {}, gpu: {}, tl: {} });
    await pC.evaluate(c => { document.querySelector('#gtPaste').value = c; document.querySelector('#gtImport').click(); }, ['12번', mk(12), '13번', mk(13), '14번', mk(14), '15번'].join('\n'));
    await pC.waitForTimeout(300);
    const n = await pC.$$eval('#gtList [data-gt]', x => x.length), t = await pC.textContent('#toast');
    await pC.click('[data-tab="spec"]');
    await pC.fill('#nativeIn', 'PCBANG1:' + b64({ v: 2, time: '2026-12-13 16:10', seat: 5, cpu: 'Intel(R) Core(TM) i5-12400F', gpus: [{ name: 'NVIDIA GeForce RTX 4060', vram: 8 }], ramGB: 16, os: 'win11' }) + '\n5번 자리'); await pC.click('#nativeApply'); await pC.waitForTimeout(150);
    const m1 = await pC.textContent('#nativeMsg');
    await pC.fill('#nativeIn', 'PCBANG1:eyJ2Ijoy'); await pC.click('#nativeApply'); await pC.waitForTimeout(150);
    const m2 = await pC.textContent('#nativeMsg');
    const dl = await pC.evaluate(() => { const f = window.__pcbang.decodeLoose; return [f('eyJhIjoxfQ==13').a, f('eyJhIjox\nfQ==\n13').a]; });
    ok(n === 3 && !/실패/.test(t) && /적용/.test(m1) && /잘렸거나/.test(m2) && !/atob|Failed/.test(m2) && dl.join() === '1,1', '결과 코드: 좌석 번호 줄이 섞여도 3개 모두·점검 결과 뒤 글자 무시·잘린 코드는 한국어 안내 (' + n + ', ' + t + ', ' + m2 + ', ' + dl.join() + ')');
    await pC.context().close();
  }

  // 매장 현황: 게임마다 최근 테스트의 문제를 모두 보여 줌(나중에 다른 게임을 재도 앞 게임 문제가 남음), 오래된 결과를 나중에 넣어도 최신 테스트 유지, 좌석 줄에는 시간별 그래프를 저장하지 않음
  {
    const pS = await (await browser.newContext()).newPage(); pS.on('pageerror', e => errs.push(e.message));
    await pS.goto(URL + '#log'); await pS.waitForTimeout(200);
    const mk = (time, app, o) => 'PCBANGG1:' + b64(Object.assign({ v: 1, kind: 'game', seat: 9, computer: 'PC-009', time, app, hz: 144, durationS: 60, fps: { avg: 150, low1: 100, stutterPerMin: 1 }, cpu: {}, gpu: { utilAvg: 97, tempMax: 70 }, ping: {}, tl: { fps: [150, 150], cpu: [40, 40] }, verdicts: ['x'] }, o));
    const imp = async t => { await pS.evaluate(t => { document.querySelector('#shopPaste').value = t; document.querySelector('#shopImportBtn').click(); }, t); await pS.waitForTimeout(200); };
    await imp(mk('2026-12-10 10:00', 'TslGame.exe', { gpu: { utilAvg: 97, tempMax: 88, thermalPct: 35 } }));
    await imp(mk('2026-12-12 10:00', 'League of Legends.exe', {}));
    await imp(mk('2026-12-01 10:00', 'TslGame.exe', { fps: { avg: 90, low1: 60 }, present: { mode: 'Composed: Copy with GPU GDI', vsync: true } }));
    const r = await pS.evaluate(() => { const row = window.__pcbang.shopRows().find(x => x.e.key === 'seat:9'); const st = JSON.parse(localStorage.getItem('pcbang_store_v1'))['seat:9']; return { pr: row.pr.map(p => p.id).join(), t: row.pr.map(p => p.t).join(' / '), last: row.game.time, order: st.games.map(g => g.time.slice(5, 10)).join(), lite: st.games.every(g => !('tl' in g) && !('verdicts' in g)) }; });
    ok(/gt-therm/.test(r.pr) && /gt-hot/.test(r.pr) && !/gt-winmode/.test(r.pr) && r.last === '2026-12-12 10:00' && r.order === '12-01,12-10,12-12' && r.lite, '매장 현황: 게임별 최근 테스트 문제 유지·시각 순서·최신 유지·그래프 안 저장 (' + r.pr + ' | ' + r.last + ' | ' + r.order + ' | ' + r.lite + ')');
    await pS.context().close();
  }

  // 실측 FPS: 해상도가 다른 기록뿐이면 '다른 해상도'로 알리고 '낮음' 경고 안 함 · FPS 제한·수직 동기화 기록은 제한 없는 기록이 있으면 빼고, 그것뿐이면 '제한 걸린 기록' · 좌석 보고서는 그 좌석 모니터 기준
  {
    const pR = await (await browser.newContext()).newPage(); pR.on('pageerror', e => errs.push(e.message));
    await pR.goto(URL + '#game'); await pR.waitForTimeout(200);
    const base = { v: 1, kind: 'game', app: 'TslGame.exe', cpuName: 'Intel(R) Core(TM) i5-12400F', gpuName: 'NVIDIA GeForce RTX 4060', durationS: 60, cpu: {}, gpu: { utilAvg: 97 }, tl: {} };
    const mk = (seat, o) => 'PCBANGG1:' + b64(Object.assign({}, base, { seat, time: '2026-12-13 17:' + String(seat).padStart(2, '0') }, o));
    await pR.evaluate(c => { document.querySelector('#gtPaste').value = c; document.querySelector('#gtImport').click(); }, [mk(1, { resH: 1080, hz: 144, fps: { avg: 205, low1: 150 } }), mk(2, { resH: 1080, hz: 144, fps: { avg: 195, low1: 150 } }), mk(3, { resH: 1080, hz: 144, fps: { avg: 210, low1: 150 } }), mk(4, { resH: 1440, hz: 144, fps: { avg: 140, low1: 100 } }),
      mk(5, { app: 'VALORANT-Win64-Shipping.exe', resH: 1080, hz: 144, fps: { avg: 143.9, low1: 120 }, gpu: { utilAvg: 60 }, present: { mode: 'Composed: Flip', vsync: true } }), mk(6, { app: 'VALORANT-Win64-Shipping.exe', resH: 1080, hz: 144, fps: { avg: 143.7, low1: 120 }, gpu: { utilAvg: 60 }, present: { mode: 'Composed: Flip', vsync: true } }),
      mk(7, { app: 'Overwatch.exe', resH: 1080, hz: 144, fps: { avg: 143.8, low1: 120 }, gpu: { utilAvg: 60 } }), mk(8, { app: 'Overwatch.exe', resH: 1080, hz: 240, fps: { avg: 380, low1: 250 } })].join('\n'));
    await pR.waitForTimeout(300);
    const i4 = await pR.$$eval('[data-gt]', els => els.findIndex(e => /4번/.test(e.innerText)));
    await pR.click('[data-gt="' + i4 + '"]'); const d4 = await pR.innerText('#gtDetail');
    const lk = await pR.evaluate(() => { const P = window.__pcbang, sp = { gpu: P.matchGpu('RTX 4060'), cpu: P.matchCpu('i5-12400F') }; const a = P.fpsLookup('pubg', sp, '2160'), v = P.fpsLookup('val', sp, '1080'), o = P.fpsLookup('ow', sp, '1080'); return [a.resMatch, a.resList.join('/'), v.capped, v.capMax, o.avg, o.n, o.capped]; });
    ok(!/같은 부품 실측보다 많이 낮음/.test(d4) && lk.join() === 'false,1080/1440,true,144,380,1,false', '실측 FPS: 다른 해상도 표시·QHD 좌석 오경보 없음·제한 기록은 빼거나 표시 (' + lk.join() + ')');
    // 좌석 보고서: 21번(240Hz) 좌석을 60Hz 카운터 PC 에서 열어도 240fps 기준
    await pR.click('[data-tab="log"]');
    await pR.evaluate(t => { document.querySelector('#shopPaste').value = t; document.querySelector('#shopImportBtn').click(); }, 'PCBANG1:' + b64({ v: 2, time: '2026-12-13 18:00', seat: 21, cpu: 'Intel(R) Core(TM) i5-12400F', gpus: [{ name: 'NVIDIA GeForce RTX 4060', vram: 8 }], ramGB: 16, os: 'win11', hz: 240, displays: [{ name: 'M', res: '1920x1080', hz: 240, maxHz: 240, primary: true, adapter: 'NVIDIA GeForce RTX 4060' }] }));
    await pR.waitForTimeout(200);
    const rep = await pR.evaluate(() => window.__pcbang.seatReportHTML('seat:21'));
    ok(/240fps 미만/.test(rep) && /1080p · 240fps 기준/.test(rep) && /제한 걸린 기록\(최대 144fps\)/.test(rep), '좌석 보고서: 그 좌석 모니터(240Hz)·해상도 기준, 제한 걸린 기록 표시');
    await pR.context().close();
  }

  // 실측 FPS 데이터 '모두 지우기'는 새로 고침 뒤에도 그대로, 큰 데이터 파일을 합쳐도 이 매장 기록은 남고 뺀 개수를 알림
  {
    const pX = await (await browser.newContext()).newPage(); pX.on('pageerror', e => errs.push(e.message)); pX.on('dialog', d => d.accept());
    await pX.goto(URL + '#game'); await pX.waitForTimeout(200);
    await pX.evaluate(c => { document.querySelector('#gtPaste').value = c; document.querySelector('#gtImport').click(); }, 'PCBANGG1:' + b64({ v: 1, kind: 'game', seat: 3, time: '2026-12-13 19:00', app: 'TslGame.exe', gpuName: 'NVIDIA GeForce RTX 4060', cpuName: 'Intel(R) Core(TM) i5-12400F', resH: 1080, fps: { avg: 170, low1: 110 }, cpu: {}, gpu: {}, tl: {} }));
    await pX.waitForTimeout(250);
    const recs = Array.from({ length: 5000 }, (_, i) => ({ id: 'x' + i, game: 'pubg', app: 'TslGame.exe', gpu: 'RTX 3060 12GB', cpu: 'i5-12400F', res: '1080', avg: 120 + (i % 30), low1: 80, hz: 144, t: '2026-11-' + String(1 + (i % 28)).padStart(2, '0') + ' 10:00', s: 60, cap: null }));
    await pX.setInputFiles('#fpsDbImport', { name: 'fps.json', mimeType: 'application/json', buffer: Buffer.from(JSON.stringify({ kind: 'pcbang-fps', v: 1, recs })) });
    await pX.waitForTimeout(500);
    const t1 = await pX.textContent('#toast'), a = await pX.evaluate(() => { const d = window.__pcbang.fpsDb(); return [d.length, d.filter(r => r.src === 'local').length]; });
    await pX.click('#fpsDbClear'); await pX.waitForTimeout(150);
    await pX.reload(); await pX.waitForTimeout(300);
    const b = await pX.evaluate(() => window.__pcbang.fpsDb().length);
    ok(a.join() === '5000,1' && /4999개를 합쳤어요/.test(t1) && /다른 매장 기록 1개는 뺐어요/.test(t1) && b === 0, '실측 FPS 데이터: 이 매장 기록 유지·뺀 개수 알림·모두 지우기 유지 (' + a.join() + ', ' + t1 + ', 새로 고침 뒤 ' + b + ')');
    await pX.context().close();
  }

  // 저장 공간이 꽉 차면 불러오기 성공 문구만 보이지 않고 저장 못 한 것을 알림(매장 현황에도 계속 표시)
  {
    const pQ = await (await browser.newContext()).newPage(); pQ.on('pageerror', e => errs.push(e.message));
    await pQ.goto(URL + '#log'); await pQ.waitForTimeout(200);
    await pQ.evaluate(() => { const o = Storage.prototype.setItem; Storage.prototype.setItem = function (k, v) { if (k === 'pcbang_store_v1') throw new DOMException('full', 'QuotaExceededError'); return o.call(this, k, v); }; });
    await pQ.evaluate(t => { document.querySelector('#shopPaste').value = t; document.querySelector('#shopImportBtn').click(); }, 'PCBANG1:' + b64({ v: 2, time: '2026-12-13 20:00', seat: 31, cpu: 'Intel(R) Core(TM) i5-12400F', gpus: [{ name: 'NVIDIA GeForce RTX 4060', vram: 8 }], ramGB: 16, os: 'win11' }));
    await pQ.waitForTimeout(250);
    const t = await pQ.textContent('#toast'), box = await pQ.$$eval('#shopSum .badbox', x => x.map(e => e.textContent).join(''));
    ok(/불러왔어요 · 하지만 브라우저 저장 공간이 부족해 저장하지 못했어요\(매장 현황\)/.test(t) && /저장하지 못했어요/.test(box), '저장 공간 부족: 불러오기 알림·매장 현황 경고 (' + t.slice(0, 60) + ')');
    await pQ.context().close();
  }

  // 이전 테스트와 비교: 길이가 달라도 분당 끊김으로, 입력 지연·표시 방식·수직 동기화 변화 표시
  {
    const pK = await (await browser.newContext()).newPage(); pK.on('pageerror', e => errs.push(e.message));
    await pK.goto(URL + '#game'); await pK.waitForTimeout(200);
    const mk = (time, o) => 'PCBANGG1:' + b64(Object.assign({ v: 1, kind: 'game', seat: 44, time, app: 'TslGame.exe', hz: 144, cpu: {}, gpu: { utilAvg: 97 }, tl: {} }, o));
    await pK.evaluate(c => { document.querySelector('#gtPaste').value = c; document.querySelector('#gtImport').click(); }, [mk('2026-12-12 10:00', { durationS: 300, fps: { avg: 120, low1: 80, stutters: 10, stutterPerMin: 2 }, latency: { med: 62 }, present: { mode: 'Composed: Copy with GPU GDI', vsync: true } }), mk('2026-12-13 10:00', { durationS: 60, fps: { avg: 150, low1: 100, stutters: 4, stutterPerMin: 4 }, latency: { med: 21 }, present: { mode: 'Hardware Composed: Independent Flip', vsync: false } })].join('\n'));
    await pK.waitForTimeout(300);
    const i = await pK.$$eval('[data-gt]', els => els.findIndex(e => /12-13 10:00/.test(e.innerText)));
    await pK.click('[data-gt="' + i + '"]');
    const d = await pK.innerText('#gtDetail'), foc = await pK.evaluate(() => document.activeElement && document.activeElement.dataset.gt);
    const want = ['5분 → 이번 1분', '분당 끊김 2.0→4.0', '입력 지연 62→21ms', '표시 방식 창 모드(복사, 느림) → 전체 화면급(독립 플립)', '수직 동기화 켜짐 → 꺼짐'];
    const miss = want.filter(w => d.indexOf(w) < 0);
    ok(!miss.length && foc === String(i), '이전 테스트와 비교: 분당 끊김·입력 지연·표시 방식·수직 동기화, 목록 초점 유지' + (miss.length ? ' (없음: ' + miss.join(' / ') + ')' : '') + ' (초점 ' + foc + ')');
    // 360px 폰: 게임 중 핑 표가 있어도 가로로 넘치지 않음
    await pK.evaluate(c => { document.querySelector('#gtPaste').value = c; document.querySelector('#gtImport').click(); }, mk('2026-12-13 11:00', { durationS: 60, fps: { avg: 150, low1: 100 }, ping: { gwHost: '192.168.0.1', extHost: '168.126.63.1', gsHost: 'very-long-game-server-host-name.example.com', gw: { n: 60, loss: 0, avg: 0.5, max: 2, jitter: 0.1, spikes: 0 }, ext: { n: 60, loss: 0, avg: 8, max: 20, jitter: 1, spikes: 0 }, gs: { n: 60, loss: 0, avg: 30, max: 50, jitter: 2, spikes: 1 } } }));
    await pK.waitForTimeout(300);
    await pK.setViewportSize({ width: 360, height: 780 }); await pK.waitForTimeout(150);
    const sw = await pK.evaluate(() => document.documentElement.scrollWidth);
    ok(sw <= 360, '360px 폰: 실전 테스트 탭 가로 넘침 없음 (' + sw + ')');
    await pK.context().close();
  }

  // 파일 고르기 입력칸은 키보드로 닿음(hidden 아님) · 노트북 내장 화면은 '내장 그래픽 단자' 아님 · 라이젠 APU 내장 그래픽 이름 · XMP 없는 램은 정상 표시
  {
    const fin = await page.evaluate(() => ['gtFile', 'fpsDbImport', 'shopRestore', 'shopFile'].map(id => { const e = document.getElementById(id); return e && !e.hidden && getComputedStyle(e).display !== 'none' && e.classList.contains('vh'); }));
    ok(fin.every(Boolean), '파일 고르기 입력칸 4개: 키보드로 닿음 (' + fin.join() + ')');
    const mo = await page.evaluate(() => { const f = window.__pcbang.monOnIgpu, lap = [{ name: 'NVIDIA GeForce RTX 4060 Laptop GPU' }, { name: 'Intel(R) Iris(R) Xe Graphics' }];
      return [f({ gpus: lap, displays: [{ primary: true, internal: true, adapter: 'Intel(R) Iris(R) Xe Graphics' }] }), f({ gpus: lap, displays: [{ primary: true, adapter: 'Intel(R) Iris(R) Xe Graphics' }] }), f({ gpus: [{ name: 'AMD Radeon(TM) RX Vega 11 Graphics' }], displays: [{ primary: true, adapter: 'AMD Radeon(TM) RX Vega 11 Graphics' }] }), f({ gpus: [{ name: 'AMD Radeon RX 6600' }, { name: 'AMD Radeon(TM) Vega 8 Graphics' }], displays: [{ primary: true, adapter: 'AMD Radeon(TM) Vega 8 Graphics' }] })]; });
    ok(mo.join() === 'false,true,false,true', '모니터 단자: 노트북 내장 화면 제외·외장 모니터는 판정·APU 만 있으면 아님·APU+RX 6600 이면 판정 (' + mo.join() + ')');
    const pM = await (await browser.newContext()).newPage(); pM.on('pageerror', e => errs.push(e.message));
    await pM.goto(URL + '#spec'); await pM.waitForTimeout(200);
    await pM.fill('#nativeIn', 'PCBANG1:' + b64({ v: 2, time: '2026-12-13 21:00', cpu: 'Intel(R) Core(TM) i5-13400F', gpus: [{ name: 'NVIDIA GeForce RTX 4060', vram: 8 }], ramGB: 32, ramSpeed: 4800, ramRated: 5600, ramRatedSrc: 'spd', ramXmpOff: false, os: 'win11' })); await pM.click('#nativeApply'); await pM.waitForTimeout(150);
    const kv = await pM.innerText('#detKv');
    ok(/5600MT\/s \(램 기본 규격\)/.test(kv) && /XMP 없는 램 · CPU 규격 속도로 동작\(정상\)/.test(kv) && !/XMP 꺼짐 의심/.test(kv), '램 정격: XMP 없는 램은 정상 표시');
    await pM.context().close();
  }

  // PowerShell 스크립트 괄호·따옴표 짝 (주석 # 이 줄 중간에서 코드를 지워 문법 오류가 나는 실수 방지)
  {
    const fs = require('fs');
    const check = f => { const t = fs.readFileSync(path.resolve(__dirname, '..', f), 'utf8').replace(/@'[\s\S]*?'@|@"[\s\S]*?"@/g, ''); const st = []; let ins = null;
      for (let i = 0; i < t.length; i++) { const c = t[i];
        if (ins) { if (c === ins) { if (t[i + 1] === ins) { i++; continue; } ins = null; } else if (ins === '"' && c === '`') i++; continue; }
        if (c === '#') { const j = t.indexOf('\n', i); i = j < 0 ? t.length : j; continue; }
        if (c === "'" || c === '"') { ins = c; continue; }
        if ('({['.includes(c)) st.push(c); else if (')}]'.includes(c)) { if (st.pop() !== '({['[')}]'.indexOf(c)]) return false; } }
      return !st.length && !ins; };
    ok(check('pc-check.ps1') && check('game-test.ps1'), 'PowerShell: pc-check.ps1·game-test.ps1 괄호·따옴표 짝 맞음');
    // bat·ps1 은 CRLF 여야 함(LF 만 있으면 cmd 가 줄을 잘못 읽을 수 있음), ps1 은 BOM(한글 깨짐 방지)
    var crlfOk = ['pc-check.bat', 'game-test.bat', 'pc-check.ps1', 'game-test.ps1'].every(function (n) {
      var s = require('fs').readFileSync(require('path').join(__dirname, '..', n), 'latin1');
      return s.split('\n').length - 1 === s.split('\r\n').length - 1 && (!/\.ps1$/.test(n) || s.charCodeAt(0) === 0xEF);
    });
    ok(crlfOk, 'bat·ps1 줄바꿈 CRLF, ps1 BOM');
    // pwsh 가 있으면(PATH 또는 PWSH 환경 변수) 진짜 PowerShell 파서로 문법 검사
    const cp = require('child_process'); const pw = process.env.PWSH || 'pwsh';
    const r = cp.spawnSync(pw, ['-NoProfile', '-File', require('path').join(__dirname, 'ps-parse.ps1')], { encoding: 'utf8' });
    if (r.error) console.log('skip PowerShell 파서 검사 (pwsh 없음)');
    else ok(r.status === 0, 'PowerShell 파서: 문법 오류 없음' + (r.status ? ' — ' + (r.stdout || '').trim().slice(0, 300) : ''));
    // 두 프로그램 안의 C# 코드(Add-Type)가 윈도우 PowerShell 5.1 의 C# 5 컴파일러로도 되는지
    // (.NET Framework 4.5 참조 어셈블리 폴더가 PCB_NETFX·NuGet 캐시에 있으면 5.1 과 같은 참조·경고 처리까지)
    if (!r.error) {
      const rc = cp.spawnSync(pw, ['-NoProfile', '-File', require('path').join(__dirname, 'cs5-check.ps1')], { encoding: 'utf8', timeout: 120000 });
      const oc = ((rc.stdout || '') + (rc.stderr || '')).trim();
      ok(rc.status === 0, 'C# 코드(Add-Type): ' + (rc.status === 0 ? oc.split('\n').pop().replace(/ \(.*$/, '') : oc.slice(0, 600)));
      // 모의 실행은 pwsh 7 이라 7 에만 있는 문법·명령 옵션이 섞여도 통과 → PSScriptAnalyzer 로 윈도우 PowerShell 5.1 기준 검사(없으면 skip)
      const ra = cp.spawnSync(pw, ['-NoProfile', '-File', require('path').join(__dirname, 'ps51-compat.ps1')], { encoding: 'utf8', timeout: 180000 });
      const oa = ((ra.stdout || '') + (ra.stderr || '')).trim();
      if (/^skip/.test(oa)) console.log(oa.split('\n')[0]);
      else ok(ra.status === 0, ra.status === 0 ? oa.split('\n').pop() : '윈도우 PowerShell 5.1 호환: ' + oa.slice(0, 600));
    }

    // 프로그램 모의 실행(가짜 PresentMon·nvidia-smi·윈도우 명령으로 game-test.ps1·pc-check.ps1 을 끝까지 실행, 시나리오 44개 - 기록 시각이 중요한 12개를 먼저 따로, 나머지는 동시)
    // → 그 결과 코드를 웹 앱에 그대로 넣어 보기(프로그램 → 웹 앱 끝까지). PCB_SKIP_SIM=1 이면 건너뜀
    if (!r.error && !process.env.PCB_SKIP_SIM) {
      const fs = require('fs'), codesF = path.join(require('os').tmpdir(), 'pcb_simcodes_' + process.pid + '.json');
      const rs = cp.spawnSync(pw, ['-NoProfile', '-File', path.join(__dirname, 'sim', 'check-sim.ps1'), '-CodesOut', codesF], { encoding: 'utf8', timeout: 420000, env: Object.assign({}, process.env, { POWERSHELL_TELEMETRY_OPTOUT: '1' }) });
      const outS = ((rs.stdout || '') + (rs.stderr || '')).trim();
      let codes = {}; try { codes = JSON.parse(fs.readFileSync(codesF, 'utf8')); } catch (e) {} try { fs.unlinkSync(codesF); } catch (e) {}
      if (/^skip/m.test(outS)) console.log(outS.split('\n')[0]);
      else {
        let hd = ''; const bad = [];
        outS.split('\n').forEach(l => { if (/^\[/.test(l)) hd = l.trim(); else if (/FAIL/.test(l)) bad.push(hd + ' ' + l.trim()); });
        ok(rs.status === 0, '프로그램 모의 실행(게임 테스트·PC 점검): ' + (rs.status === 0 ? outS.split('\n').pop() : (bad.join(' / ') || outS.slice(-400)).slice(0, 900)));
        ok(Object.keys(codes).length === 41, '모의 실행 결과 코드 41개 (' + Object.keys(codes).join(',') + ')');
        // 게임 테스트 결과 코드 → 실전 테스트 화면(판정 문구·FPS 못 잰 까닭)
        const GT = {
          // 알림 창 셋(KakaoTalk 4.6~5.8초 - 1초 기록도 봄, KakaoTalk 10.3~10.7초·Discord 15.3초 - 맨 앞 창 감시만 봄, Discord 를 닫고 바탕 화면을 거쳐 돌아옴):
          //  그때 멈춤은 다른 프로그램 창이 잠깐 앞에 온 때(흐리게 하지 않음), 알림을 끄라는 확인(먼저 앞에 온 프로그램 - explorer 아님, 1초 넘게 멈춘 것 먼저),
          //  1초 넘는 멈춤은 '문제 아니에요'가 아니라 그 확인을 가리킴, 1초 기록이 본 알림 창 때는 '측정 중 다른 창'이 아님, 맨 앞에 온 프로그램(횟수·시간 - 윈도우 셸은 쉬운 이름)
          focus: { has: [/확인 측정 중 다른 프로그램 창이 잠깐 게임 창 앞에 옴 \(KakaoTalk 2번, Discord 1번\)/,
            /확인 게임 화면이 1초 넘게 멈춤 2번 \(가장 길게 1\.5초\)\n1초 넘게 멈춘 때는 다른 프로그램 창이 잠깐 게임 창 앞에 온 때예요\. 직접 바꾼 게 아니면 아래 확인에 나온 프로그램의 알림을 끄거나 시작 프로그램에서 빼세요\(안티치트·PC방 관리 프로그램은 알림 설정만\)\./,
            /0:04\s+1\.2초\s+다른 프로그램 창이 잠깐 앞에 옴\(맨 앞: KakaoTalk\)/, /0:10\s+\d{3}ms\s+다른 프로그램 창이 잠깐 앞에 옴\(맨 앞: KakaoTalk\)/, /0:15\s+1\.5초\s+다른 프로그램 창이 잠깐 앞에 옴\(맨 앞: Discord\)/,
            /KakaoTalk 2번 1\.6초, explorer\(바탕 화면·작업 표시줄\) 1번 0\.2초, Discord 1번 0\.1초\s*게임 창 대신 맨 앞에 온 프로그램 \(0\.05초마다 확인 · 게임 창이 아닌 때 모두 3번\)/, /0\.2초 넘게 멈춘 때 \(게임 창이 뒤에 있던 때 3번 포함\)/,
            /게임 창이 뒤에 있던\(Alt\+Tab·다른 프로그램 창\) 때를 앞뒤로 넉넉히 잡아 [\d.]+초는 FPS·1% 최저·끊김 계산에서 뺐어요/, /맨 앞 창은 0\.05초마다 봐서 알림 창처럼 잠깐 앞에 온 것도 잡아요\('다른 프로그램 창이 잠깐 앞에 옴'은 Alt\+Tab 과 달리 알릴 것이라 흐리게 하지 않아요\)/],
            not: [/측정 중 \d+초 동안 게임 창이 맨 앞에 없었음/, /끊김 분당/, /순간 프레임 급락/, /게임 창이 뒤에 있었음\(/, /문제 아니에요/, /게임 창을 내려 둔 때/, /explorer \d+번[,)]/] },
          basic: { has: [/끊김 분당/, /평균 fps/, /0번\s*0\.2초 넘게 멈춘 때/, /측정하는 동안 게임 화면이 0\.2초 넘게 멈춘 적이 없어요/, /측정하는 동안 게임 멈춤과 관련된 경고·오류가 없었어요/, /3\.0ms\s*저장 장치 응답 평균 \(최고 3ms\)/], not: [/고칠 것/, /윈도우 이벤트\)/, /일부만 읽었어요|읽지 못했어요|일부만 읽어서|읽지 못해서/] },
          // 멈춤 기록·윈도우 이벤트: 시각·길이·원인·그때 상태 표, 종류별 판정(드라이버·노하드는 고칠 것), 멈춤과 겹친 저장 장치, 끊김 조언에 겹친 원인
          freezelog: { has: [/멈춤 기록 — 게임 화면이 0\.2초 넘게 멈춘 때 3번 \(게임 창을 내려 둔 때 1번 포함\)/, /0:04\s+1\.5초\s+그래픽 드라이버 오류, 저장 장치 느림·오류\s+CPU 45% · 메모리 56% · 저장 장치 900ms/, /0:11\s+600ms\s+노하드 연결 오류, 저장 장치 느림·오류/, /0:17\s+2\d\dms\s+게임 창이 뒤에 있었음\(맨 앞: 점검 프로그램 창\), 프로그램 응답 없음, 메모리 부족, CPU 꽉 참/,
            // '1초 넘게 멈춤'에는 1초 넘게 멈춘 때(0:04) 본 것만, 끊김·급락 조언에는 게임 창이 맨 앞이던 멈춤 전체(0:04·0:11)에서 본 것
            /고칠 것 게임 화면이 1초 넘게 멈춤 1번 \(가장 길게 1\.5초\)\n[^\n]*멈춤 기록에서 같은 때 본 것: 그래픽 드라이버 오류 1번, 저장 장치 느림·오류 1번\./, /게임 중 끊김 분당 [\d.]+회\n[^\n]*멈춤 기록에서 같은 때 본 것: 저장 장치 느림·오류 2번, 그래픽 드라이버 오류 1번, 노하드 연결 오류 1번\./,
            // 종류별 횟수는 같은 초에 여러 줄 남은 것을 한 번으로(드라이버 2줄·WHEA 3줄·CPU 속도 제한 8줄이 각각 같은 초), USB 디스크·관련 없는 이벤트·측정 밖 이벤트는 뺌
            /고칠 것 측정 중 그래픽 드라이버 오류·응답 중지 1번 \(윈도우 이벤트\)/, /고칠 것 측정 중 노하드\(iSCSI\) 연결 오류 2번 \(윈도우 이벤트\)/, /확인 측정 중 저장 장치 오류 1번 \(윈도우 이벤트\)/, /확인 측정 중 하드웨어 오류 보고\(WHEA\) 1번 \(윈도우 이벤트\)/, /확인 측정 중 프로그램 응답 없음·오류 종료 2번: TslGame\.exe, AdHelper\.exe \(윈도우 이벤트\)/, /확인 측정 중 바이오스\(펌웨어\)가 CPU 속도를 제한함 1번 \(윈도우 이벤트\)/,
            /확인 게임 화면이 0\.2초 넘게 멈춘 때 1번이 저장 장치 응답이 느려진 때\(최고 900ms\)와 겹침/, /측정 중 윈도우 이벤트 \(게임 멈춤 관련 경고·오류\)/, /0:00\s+하드웨어 오류\(WHEA\)\s*Microsoft-Windows-WHEA-Logger 17 · 경고\s+1\s+A corrected hardware error has occurred\.\n/, /0:01\s+CPU 속도 제한\s*Microsoft-Windows-Kernel-Processor-Power 37 · 경고\s+1\s/, /0:04\s+그래픽 드라이버\s*nvlddmkm 153 · 오류\s+1\s+-/, /0:11\s+노하드\(iSCSI\) 연결\s*iScsiPrt 9 · 오류\s+2\s+Target did not respond/, /0:11\s+저장 장치\s*disk 153 · 경고\s+1\s+The IO operation at logical block address 0x1d0 for Disk 1 /, /저장 장치 응답 평균 \(최고 900ms\)/,
            // 프로그램 응답 없음은 프로그램별 줄(각자 내용), 게이트웨이가 핑에 답하지 않으면 그것만 알리고 멈춤 원인·상태에는 안 넣음
            /0:00\s+프로그램 응답 없음·오류\s*Application Hang 1002 · 오류\s+1\s+The program AdHelper\.exe/, /0:18\s+프로그램 응답 없음·오류\s*Application Hang 1002 · 오류\s+1\s+The program TslGame\.exe/,
            /확인 게임 중 게이트웨이 핑 응답 없음/, /게이트웨이가 핑에 답하지 않아\(공유기·스위치의 핑 차단\) 게이트웨이 핑 손실은 원인으로 보지 않았어요/],
            not: [/게이트웨이 핑 손실(?!은)/, /CPU 사용률 95% 넘은 때와 겹침/, /DistributedCOM/, /0:09\s+저장 장치/, /0:2\d\s+그래픽 드라이버/, /disk 51/, /일부만 읽었어요|읽지 못했어요|일부만 읽어서|읽지 못해서/] },
          // 멈춤이 많을 때(20번): Alt+Tab 이 아닌 것부터 긴 것 12개, 1초 넘게 멈춘 것 중 Alt+Tab 이 아닌 3초가 있으면 고칠 것, 이벤트를 일부만 읽었으면 알림
          frzmany: { has: [/고칠 것 게임 화면이 1초 넘게 멈춤 1번 \(가장 길게 3\.0초, 게임 창을 내려 둔 때 1번은 뺌\)\n[^\n]*멈춤 기록에서 같은 때 본 것: 그래픽 드라이버 오류 1번, 프로그램 응답 없음 1번, 저장 장치 느림·오류 1번\./, /게임 중 끊김 분당 [\d.]+회\n[^\n]*멈춤 기록에서 같은 때 본 것: 그래픽 드라이버 오류 3번, 프로그램 응답 없음 3번, 저장 장치 느림·오류 2번\./,
            /확인 측정 중 \d+초 동안 게임 창이 맨 앞에 없었음/, /확인 측정 중 랜카드 연결 끊김·재설정 7번 \(윈도우 이벤트\)/, /고칠 것 측정 중 그래픽 드라이버 오류·응답 중지 1번 \(윈도우 이벤트\)/, /확인 측정 중 바이오스\(펌웨어\)가 CPU 속도를 제한함 1번 \(윈도우 이벤트\)/, /확인 측정 중 프로그램 응답 없음·오류 종료 1번: TslGame\.exe \(윈도우 이벤트\)/, /확인 게임 화면이 0\.2초 넘게 멈춘 때 2번이 저장 장치 응답이 느려진 때\(최고 [\d,]+ms\)와 겹침/,
            /멈춤 기록 — 게임 화면이 0\.2초 넘게 멈춘 때 20번 \(게임 창을 내려 둔 때 4번 포함\) — Alt\+Tab 이 아닌 것부터 긴 것 12개/, /0:05\s+4\.0초\s+게임 창이 뒤에 있었음\(맨 앞: 점검 프로그램 창\)\s+CPU/, /0:15\s+3\.0초\s+그래픽 드라이버 오류, 프로그램 응답 없음, 저장 장치 느림·오류\s+CPU 45% · 메모리 56% · 저장 장치 [\d,]+ms/, /0:26\s+300ms\s+겹친 원인 못 찾음/,
            /이벤트 로그 서비스가 늦게 답해 윈도우 이벤트 기록을 일부만 읽었어요/, /윈도우 이벤트 기록을 일부만 읽어서/, /0:21\s+랜카드\s*ixgbn 23 · 오류/, /0:25\s+CPU 속도 제한/, /0:18\s+프로그램 응답 없음·오류\s*Application Hang 1002 · 오류/],
            not: [/확인 게임 화면이 1초 넘게 멈춤/, /Alt\+Tab\) 시간이 있어요/, /0:(0[5-9]|1\d)\s+랜카드/, /Application Error/, /0:1[3-4]\s+\d+ms/] },
          untilstop: { has: [/\(멈출 때까지\)/, /측정을 끝내려고 게임에서 나온 마지막 \d초는 빼고 계산했어요/, /3초마다 평균 FPS/, /평균 fps/, /멈춤 기록 — 게임 화면이 0\.2초 넘게 멈춘 때 1번 \(게임 창을 내려 둔 때 1번 포함\)/], not: [/넉넉히 잡아/, /끊김\(스터터\)|절반 미만/] },
          // 곧바로 끝냄: 잘라 낸 기록이 없어도 마지막 게임 창 기록 뒤(끝내려고 나간 때의 20fps)는 빼서 끊김·급락 판정 없음
          untilquick: { has: [/\(멈출 때까지\)/, /평균 fps/], not: [/넉넉히 잡아/, /끊김\(스터터\)|절반 미만/, /끝내려고 게임에서 나온 마지막/, /게임 창이 맨 앞에 없었음/] },
          // 게임이 먼저 꺼짐: 꺼진 게임(TslGame)으로 결과, 런처를 보던 마지막 몇 초는 뺌
          gameexit: { has: [/\(멈출 때까지\)/, /측정을 끝내려고 게임에서 나온 마지막 \d초는 빼고 계산했어요/, /평균 fps/], not: [/GameLauncher/, /게임 창이 맨 앞에 없었음/, /넉넉히 잡아/, /잠깐 게임 창 앞에/] },
          // 멈출 때까지 측정 중 예기치 않은 오류: 그때까지 잰 21초로 결과(측정 시간이 60분이 아님)
          untilerr: { has: [/\(멈출 때까지\) \(측정 중 오류로 일찍 끝남\)/, /평균 fps/], not: [/60분/, /끝내려고 게임에서 나온 마지막/, /게임 창이 맨 앞에 없었음/, /잠깐 게임 창 앞에/] },
          copyvsync: { has: [/창 모드\(복사 방식\)로 실행됨/, /수직 동기화\(V-Sync\) 켜짐/, /화면에 못 나간 프레임 2\d%/, /입력 지연\(마우스·키보드→화면\) 중간 \d+ms/] },
          pause: { has: [/5초 넘는 7\.0초는 FPS 계산에서 뺌/, /고칠 것 게임 화면이 1초 넘게 멈춤 1번 \(가장 길게 7\.0초\)/] },
          hitch: { has: [/게임 화면이 1초 넘게 멈춤 1번 \(가장 길게 1\.5초\)/] },
          longfreeze: { has: [/고칠 것 게임 화면이 1초 넘게 멈춤 1번 \(가장 길게 6\.\d초\)/, /5초 넘는 6\.\d초는 FPS 계산에서 뺌/] },
          capped: { has: [/확인 FPS가 117에 묶여 있음 \(게임 화면 144Hz\)/, /프레임 제한 117fps/], not: [/고칠 것/] },
          // 옛 PresentMon 1.3·1.9·2.0: 6초의 1.5초 멈춤(시각을 측정 시작에 맞춤), 2.0 은 DisplayedTime 0 을 화면에 못 나간 프레임으로
          legacy: { has: [/평균 fps/, /끊김 분당 [\d.]+회/, /점검 프로그램 판정 원문 \d+줄/, /게임 화면이 1초 넘게 멈춤 1번 \(가장 길게 1\.5초\)/, /0:06\s+1\.5초\s+겹친 원인 못 찾음/] },
          pm19: { has: [/평균 fps/, /게임 화면이 1초 넘게 멈춤 1번 \(가장 길게 1\.5초\)/, /0:06\s+1\.5초\s+겹친 원인 못 찾음/] },
          pm20: { has: [/평균 fps/, /화면에 못 나간 프레임 (19|20)(\.\d)?%/, /화면에 못 나간 프레임 \(표시 1[01]\dfps\)/, /0:06\s+1\.5초\s+겹친 원인 못 찾음/] },
          lowhz: { has: [/고칠 것 게임 화면이 60Hz로 나옴 \(바탕 화면 144Hz, 모니터 최고 144Hz\)/, /게임 화면 \(모니터 최고 144Hz · 바탕 화면 144Hz\)/, /선호하는 재생 빈도/], not: [/FPS가 60에 묶여/, /바탕 화면 주사율이/] },
          // 측정 대부분 다른 창: 그 시간을 빼고 계산했어도 절반이 넘어 실측 FPS 데이터에는 안 넣음
          hzaway: { has: [/고칠 것 게임 화면이 60Hz로 나옴 \(바탕 화면 144Hz, 모니터 최고 144Hz\)/, /측정 중 \d+초 동안 게임 창이 맨 앞에 없었음/, /게임 창을 내려 둔\(Alt\+Tab\) 때를 앞뒤로 넉넉히 잡아 [\d.]+초는 FPS·1% 최저·끊김 계산에서 뺐어요/, /실측 FPS 데이터에 넣지 않았어요/, /FPS·1% 최저·끊김 계산에서 뺐지만 사용률·온도에는 섞였을 수 있어요/], not: [/FPS가 60에 묶여/, /게임 창이 맨 앞이던 때만으로 계산했어요/] },
          desk60: { has: [/고칠 것 바탕 화면 주사율이 60Hz로 되어 있음 \(모니터 최고 144Hz\)/, /새로 고침 빈도를 144Hz로/, /게임 화면 \(모니터 최고 144Hz\)/], not: [/게임 화면이 60Hz로 나옴/, /선호하는 재생 빈도/, /FPS가 60에 묶여/] },
          stretch: { has: [/고칠 것 게임 해상도 1280x960에서는 60Hz까지만 나옴 \(모니터 최고 144Hz\)/, /크기 조정 수행: GPU/, /게임 화면 \(이 해상도 최고 60Hz · 모니터 최고 144Hz · 바탕 화면 144Hz\)/], not: [/모니터 최고 60Hz/, /FPS가 60에 묶여/] },
          qhdlink: { has: [/고칠 것 바탕 화면과 같은 해상도 2560x1440에서 60Hz까지만 나옴 \(다른 해상도는 144Hz까지\)/, /DP 케이블/, /게임 화면 \(이 해상도 최고 60Hz · 모니터 최고 144Hz\)/], not: [/크기 조정 수행/, /FPS가 60에 묶여/] },
          bgload: { has: [/측정 중 함께 돈 프로그램/, /CPU를 많이 씀: MsMpEng\(Windows 보안 검사\) 25%/, /영상 인코더\(녹화·방송\) 사용: NVIDIA Share/, /화면을 계속 그린 프로그램: chrome\(웹 브라우저\) 약 30fps/, /BlackCipher64\.aes/, /넥슨 게임 보안 안티치트/], not: [/CPU를 많이 씀:[^\n]*(vgc|BlackCipher|GameMon)/, /프로세스 목록으로/] },
          procfail: { has: [/CPU를 많이 씀: MsMpEng\(Windows 보안 검사\) 2\d%/, /프로세스 목록으로 셌어요/, /윈도우 이벤트 기록을 읽지 못했어요\(이벤트 로그 서비스가 꺼져 있거나 응답 없음\)/], not: [/CPU를 많이 씀:[^\n]*(vgc|TslGame|sleep|BlackCipher|GameMon)/, /게임 멈춤과 관련된 경고·오류가 없었어요/] },
          nogame: { has: [/FPS는 측정되지 않았어요: FPS 측정 도구\(PresentMon\)를 내려받지 못함/, /sleep/], not: [/CPU를 많이 씀/, /TslGame/] },
          // 돌아온 뒤 첫 프레임 전까지 이어진 4.9초 멈춤도 Alt+Tab(점검 프로그램이 멈추고 처음 잰 기록으로 봄) → 확인·문제 아님, 멈춤 기록은 흐리게
          // 그 시간의 프레임을 빼고 계산했으므로(fps.exS) 측정 시간의 절반까지는 실측 FPS 데이터에 넣음, 끊긴 시간·1% 최저 판정 없음
          away: { has: [/측정 중 \d+초 동안 게임 창이 맨 앞에 없었음/, /게임 창을 내려 둔\(Alt\+Tab\) 때를 앞뒤로 넉넉히 잡아 [\d.]+초는 FPS·1% 최저·끊김 계산에서 뺐어요/, /Alt\+Tab 등으로 다른 창을 본 동안은 FPS·1% 최저·끊김·사용률·전력 계산에서 뺐어요\(그래프에는 그대로 나와요\)/, /CPU·그래픽 사용률과 그래픽 클럭\(처음·끝\), 그래픽 온도·전력 평균, 클럭 제한 시간도 게임 창이 맨 앞이던 때만으로 계산했어요/, /\n9[5-9]%\n그래픽 사용률/, /\n그래픽\n병목\n/, /확인 게임 화면이 1초 넘게 멈춤 1번 \(가장 길게 4\.9초\)\n[^\n]*1초 넘게 멈춘 때는 모두 게임 창을 내려 둔\(Alt\+Tab\) 때라 문제 아니에요/,
            /멈춤 기록 — 게임 화면이 0\.2초 넘게 멈춘 때 1번 \(게임 창을 내려 둔 때 1번 포함\)/, /0:02\s+4\.9초\s+게임 창이 뒤에 있었음\(맨 앞: 점검 프로그램 창\)/], not: [/고칠 것 게임 화면이 1초 넘게 멈춤/, /멈춤 기록에서 같은 때 본 것/, /실측 FPS 데이터에 넣지 않았어요/, /끊긴 프레임이 전체 시간의/, /순간 프레임 급락/] },
          // 창 모드 게임이 다른 창 동안 20fps 로 계속 그린 프레임은 빼고 계산 → 프레임 급락·끊김 판정 없음, 실측 FPS 데이터에 넣음
          awaybg: { has: [/측정 중 \d+초 동안 게임 창이 맨 앞에 없었음/, /멈춤 기록 — 게임 화면이 0\.2초 넘게 멈춘 때 0번\n/, /측정하는 동안 게임 화면이 0\.2초 넘게 멈춘 적이 없어요/, /게임 창을 내려 둔\(Alt\+Tab\) 때를 앞뒤로 넉넉히 잡아 [\d.]+초는 FPS·1% 최저·끊김 계산에서 뺐어요/, /Alt\+Tab 등으로 다른 창을 본 동안은 FPS·1% 최저·끊김·사용률·전력 계산에서 뺐어요\(그래프에는 그대로 나와요\)/, /CPU·그래픽 사용률과 그래픽 클럭\(처음·끝\), 그래픽 온도·전력 평균, 클럭 제한 시간도 게임 창이 맨 앞이던 때만으로 계산했어요/, /\n9[5-9]%\n그래픽 사용률/, /\n그래픽\n병목\n/, /CPU 평균 \(바쁜 코어 92%\)/],
            not: [/순간 프레임 급락/, /끊긴 프레임이 전체 시간의/, /실측 FPS 데이터에 넣지 않았어요/, /게임 중 끊김 분당/, /멈춤 기록에서 같은 때 본 것/] },
          noadmin: { has: [/FPS는 측정되지 않았어요: 관리자 권한이 아님/] },
          nopm: { has: [/FPS는 측정되지 않았어요: FPS 측정 도구\(PresentMon\)를 내려받지 못함/] },
          pmfail: { has: [/FPS는 측정되지 않았어요: PresentMon 을 실행하지 못함/] },
          pmexit: { has: [/FPS는 측정되지 않았어요: PresentMon 이 바로 꺼짐\(종료 코드 1\)/] },
          nonv: { has: [/그래픽 사용률/, /평균 fps/], not: [/nvidia-smi\)/] }
        };
        for (const k of Object.keys(codes).filter(x => !/^pc-/.test(x))) {
          let exp = GT[k.replace(/-ps$/, '')] || { has: [] };
          // hzaway: 1초 기록이 크게 밀려 다른 창 구간 밖으로 남는 게임 프레임이 2초 아래면 FPS 는 전체 프레임으로(fps.exS 없음) - 그때는 뺀 시간 줄 대신
          //  그동안 낮게 기록됐을 수 있다는 안내(모의 실행 검사도 같은 경우를 받아들임)
          if (k === 'hzaway') { const hj = JSON.parse(Buffer.from(codes[k].slice(9), 'base64').toString('utf8')); if (!(hj.fps && hj.fps.exS != null)) exp = { has: exp.has.filter(re => !/넉넉히|뺐지만/.test(re.source)).concat([/그동안 FPS·사용률이 낮게 기록돼요/]), not: exp.not }; }
          // untilquick: 마지막 1초 기록이 크게 밀려 끝에 빈 칸이 생기면 그 빈 칸만 잘림(trimS - 모의 실행 검사가 밀린 빈 칸 수까지 받아들임) - 그때는 뺀 시간 줄이 맞음
          if (k === 'untilquick') { const uj = JSON.parse(Buffer.from(codes[k].slice(9), 'base64').toString('utf8')); if (uj.trimS > 0) exp = { has: exp.has.concat([new RegExp('측정을 끝내려고 게임에서 나온 마지막 ' + uj.trimS + '초는 빼고 계산했어요')]), not: exp.not.filter(re => !/끝내려고 게임에서 나온 마지막/.test(re.source)) }; }
          const pg = await (await browser.newContext()).newPage(); pg.on('pageerror', e => errs.push(k + ': ' + e.message));
          await pg.goto(URL + '#game'); await pg.waitForTimeout(150);
          await pg.evaluate(c => { document.querySelector('#gtPaste').value = c; document.querySelector('#gtImport').click(); }, codes[k]); await pg.waitForTimeout(250);
          const d = await pg.innerText('#gtDetail'), li = await pg.innerText('#gtList');
          const miss = exp.has.filter(re => !re.test(d)).map(re => re.source).concat((exp.not || []).filter(re => re.test(d)).map(re => '!' + re.source));
          if (/undefined|NaN|null회|\[object/.test(d + li)) miss.push('undefined/NaN');
          if (!/7번/.test(li)) miss.push('좌석 7번');
          ok(!miss.length, '모의 결과 → 웹 앱 실전 테스트: ' + k + (miss.length ? ' — 안 맞음: ' + miss.join(' , ') : ''));
          await pg.context().close();
        }
        // 예전 판 웹 앱으로 저장한 결과(맨 앞 창 감시 전 - 저장할 때 정리해서 fgSw·fgBrief·fgApps·frz1Pop·awayPopS·멈춤의 fg·pop 이 없음)를 #game 으로 다시 열어도
        //  상세 화면이 그려지고 시작 처리(서비스 워커 등록·window.__pcbang 등)가 끝까지 됨
        if (codes.focus) {
          const po = await (await browser.newContext()).newPage(); const oe = []; po.on('pageerror', e => { oe.push(e.message); errs.push('예전 판 저장 결과: ' + e.message); });
          await po.goto(URL + '#game'); await po.waitForTimeout(150);
          await po.evaluate(c => { document.querySelector('#gtPaste').value = c; document.querySelector('#gtImport').click(); }, codes.focus); await po.waitForTimeout(250);
          const d0 = await po.innerText('#gtDetail');
          await po.evaluate(() => { const key = 'pcbang_games_v1'; const gs = JSON.parse(localStorage.getItem(key) || '[]'); gs.forEach(g => { ['fgSw', 'fgBrief', 'fgApps', 'frz1Pop', 'awayPopS'].forEach(f => { delete g[f]; }); (g.frz || []).forEach(z => { delete z.fg; delete z.pop; }); }); localStorage.setItem(key, JSON.stringify(gs)); });
          await po.reload(); await po.waitForTimeout(300);
          const d1 = await po.innerText('#gtDetail'), api = await po.evaluate(() => typeof window.__pcbang);
          const o1 = /다른 프로그램 창이 잠깐 게임 창 앞에 온 때예요/.test(d0) && /KakaoTalk 2번 1\.6초/.test(d0);
          const o2 = !oe.length && d1.length > 100 && /멈춤 기록/.test(d1) && !/게임 창 대신 맨 앞에 온 프로그램|맨 앞: |잠깐 앞에 옴/.test(d1) && api === 'object';
          ok(o1 && o2, '예전 판으로 저장한 결과(맨 앞 창 감시 값 없음)도 #game 에서 열림 (' + (o1 ? '' : '새 결과 문구 안 맞음 | ') + (o2 ? '' : '오류 ' + oe.join(';') + ' · 상세 ' + d1.length + '자 · __pcbang ' + api + ' | ') + 'ok)');
          await po.context().close();
        }
        // 예전 점검 프로그램 결과는 게이트웨이가 핑에 답하지 않아도(핑 차단) 멈춤마다 '게이트웨이 핑 손실'(원인·그때 상태)을 붙였음 → 웹 앱이 그릴 때 뺌.
        // 게이트웨이가 핑에 답한 측정의 손실은 그대로
        if (codes.freezelog) {
          const old = JSON.parse(Buffer.from(codes.freezelog.slice(9), 'base64').toString('utf8'));
          (old.frz || []).forEach(z => { z.why = (z.why || []).concat('net'); z.gw = -1; });
          const live = JSON.parse(JSON.stringify(old)); live.seat = 8; live.ping.gw = { n: 20, loss: 5, avg: 1, max: 3, jitter: 0.5, spikes: 0 };
          const det = async o => { const pg = await (await browser.newContext()).newPage(); pg.on('pageerror', e => errs.push('예전 freezelog: ' + e.message)); await pg.goto(URL + '#game'); await pg.waitForTimeout(150);
            await pg.evaluate(c => { document.querySelector('#gtPaste').value = c; document.querySelector('#gtImport').click(); }, 'PCBANGG1:' + b64(o)); await pg.waitForTimeout(250); const d = await pg.innerText('#gtDetail'); await pg.context().close(); return d; };
          const d1 = await det(old), d2 = await det(live);
          const g1 = old.ping.gw.loss >= 100 && !/게이트웨이 핑 손실(?!은)/.test(d1) && /0:04\s+1\.5초\s+그래픽 드라이버 오류, 저장 장치 느림·오류\s+CPU 45% · 메모리 56% · 저장 장치 900ms/.test(d1) && /고칠 것 게임 화면이 1초 넘게 멈춤 1번 \(가장 길게 1\.5초\)\n[^\n]*멈춤 기록에서 같은 때 본 것: 그래픽 드라이버 오류 1번, 저장 장치 느림·오류 1번\./.test(d1);
          const g2 = /0:04\s+1\.5초\s+그래픽 드라이버 오류, 저장 장치 느림·오류, 게이트웨이 핑 손실\s+CPU 45% · 메모리 56% · 저장 장치 900ms · 게이트웨이 핑 손실/.test(d2) && /멈춤 기록에서 같은 때 본 것: [^\n]*게이트웨이 핑 손실 1번/.test(d2) && !/원인으로 보지 않았어요/.test(d2);
          ok(g1 && g2, '예전 결과: 핑에 답하지 않는 게이트웨이의 손실은 멈춤 원인·상태에서 뺌, 답한 게이트웨이의 손실은 그대로 (' + (g1 ? '' : '차단 때 남음 | ') + (g2 ? '' : '답할 때 빠짐 | ') + 'ok)');
        }
        // 사용률만 게임 창이 앞이던 때로 계산한 결과(FPS 를 못 쟀거나 FPS 는 전체 프레임으로 계산) — 안내 문구가 그에 맞게
        if (codes.awaybg) {
          const base = JSON.parse(Buffer.from(codes.awaybg.slice(9), 'base64').toString('utf8'));
          const nf = JSON.parse(JSON.stringify(base)); delete nf.fps; nf.seat = 8;
          const fx = JSON.parse(JSON.stringify(base)); delete fx.fps.exS; fx.seat = 9;
          const detU = async o => { const pg = await (await browser.newContext()).newPage(); pg.on('pageerror', e => errs.push('사용률만 뺀 결과: ' + e.message)); await pg.goto(URL + '#game'); await pg.waitForTimeout(150);
            await pg.evaluate(c => { document.querySelector('#gtPaste').value = c; document.querySelector('#gtImport').click(); }, 'PCBANGG1:' + b64(o)); await pg.waitForTimeout(250); const d = await pg.innerText('#gtDetail'); await pg.context().close(); return d; };
          const dn = await detU(nf), dx = await detU(fx);
          const u1 = base.usageExS > 0 && /다른 창을 본 동안은 사용률·전력 계산에서 뺐어요\./.test(dn) && !/FPS는 그동안/.test(dn) && /클럭 제한 시간은 게임 창이 맨 앞이던 때만으로 계산했어요/.test(dn);
          const u2 = /다른 창을 본 동안은 사용률·전력 계산에서 뺐어요\(FPS는 그동안 낮게 기록됐을 수 있어요\)\./.test(dx) && !/FPS·1% 최저·끊김 계산에서 뺐어요/.test(dx) && /클럭 제한 시간은 게임 창이 맨 앞이던 때만으로 계산했어요/.test(dx);
          ok(u1 && u2, '사용률만 게임 창이 앞이던 때로 계산한 결과의 안내: FPS 없음·FPS 는 전체 (' + (u1 ? '' : 'FPS 없음 안 맞음 | ') + (u2 ? '' : 'FPS 전체 안 맞음 | ') + 'ok)');
          // 다시 낸 것만 안내(usageExK): NVIDIA 가 아니면 사용률과 CPU 클럭만(온도·전력·클럭 제한 없음, 다른 창 안내도 '사용률'만),
          //  그래픽 사용률을 못 다시 냈으면 'CPU 사용률'과 그래픽 클럭, 전력 값이 없는 그래픽카드(nvidia-smi 전력 [N/A])는 온도만(다른 창 안내도 '사용률'만)
          const nn = JSON.parse(JSON.stringify(base)); nn.seat = 10; nn.usageExK = ['gu', 'cclk']; nn.cpu.clockStart = 4400; nn.cpu.clockEnd = 4390;
          ['tempAvg', 'tempMax', 'powerAvg', 'powerMax', 'powerLimit', 'fanMax', 'clockStart', 'clockEnd', 'vramUsedMax', 'vramUsedAvg', 'vramTotal', 'memClockAvg', 'powerCapPct', 'thermalPct', 'hwSlowPct'].forEach(k => { delete nn.gpu[k]; });
          const ng = JSON.parse(JSON.stringify(base)); ng.seat = 11; ng.usageExK = ['tmp', 'pw', 'gclk', 'rsn'];
          const np = JSON.parse(JSON.stringify(base)); np.seat = 12; np.usageExK = ['gu', 'tmp', 'gclk', 'rsn']; delete np.gpu.powerAvg; delete np.gpu.powerMax;
          const noteOf = d => (d.match(/[^\n]*게임 창이 맨 앞이던 때만으로 계산했어요[^\n]*/) || [''])[0];
          const dnn = await detU(nn), dng = await detU(ng), dnp = await detU(np);
          const u3 = noteOf(dnn) === 'CPU·그래픽 사용률과 CPU 클럭(처음·끝)도 게임 창이 맨 앞이던 때만으로 계산했어요(최고값·그래프는 전체).' && /다른 창을 본 동안은 FPS·1% 최저·끊김·사용률 계산에서 뺐어요/.test(dnn);
          const u4 = noteOf(dng) === 'CPU 사용률과 그래픽 클럭(처음·끝), 그래픽 온도·전력 평균, 클럭 제한 시간도 게임 창이 맨 앞이던 때만으로 계산했어요(최고값·그래프는 전체).' && /다른 창을 본 동안은 FPS·1% 최저·끊김·사용률·전력 계산에서 뺐어요/.test(dng);
          const u5 = noteOf(dnp) === 'CPU·그래픽 사용률과 그래픽 클럭(처음·끝), 그래픽 온도 평균, 클럭 제한 시간도 게임 창이 맨 앞이던 때만으로 계산했어요(최고값·그래프는 전체).' && /다른 창을 본 동안은 FPS·1% 최저·끊김·사용률 계산에서 뺐어요/.test(dnp);
          ok(u3 && u4 && u5, '다시 낸 것만 안내: NVIDIA 아님(사용률·CPU 클럭만)·그래픽 사용률 못 냄·전력 값 없음(온도만) (' + (u3 ? '' : noteOf(dnn) + ' | ') + (u4 ? '' : noteOf(dng) + ' | ') + (u5 ? '' : noteOf(dnp) + ' | ') + 'ok)');
        }
        // 매장 현황 좌석 줄(시간별 그래프를 뺀 저장 공간 절약본)에서도 멈춤 기록·윈도우 이벤트 판정이 그대로, 새로 고침 뒤에도
        if (codes.freezelog) {
          const ps = await (await browser.newContext()).newPage(); ps.on('pageerror', e => errs.push('매장 현황 freezelog: ' + e.message));
          await ps.goto(URL + '#log'); await ps.waitForTimeout(150);
          await ps.evaluate(c => { document.querySelector('#shopPaste').value = c; document.querySelector('#shopImportBtn').click(); }, codes.freezelog); await ps.waitForTimeout(250);
          const prOf = () => ps.evaluate(() => { const r = window.__pcbang.shopRows().find(x => String(x.seat) === '7'); const st = JSON.parse(localStorage.getItem('pcbang_store_v1') || '{}')['seat:7']; const g = st && st.games && st.games[0]; return { pr: r ? r.pr.map(p => p.id + ':' + p.lv).sort().join() : '', lite: !!g && !('tl' in g) && Array.isArray(g.frz) && g.frz.length === 3 && Array.isArray(g.ev) && g.ev.filter(x => x.k === 'app').length === 2 && g.ev.every(x => x.k === 'app' ? x.msg === '' && /^(AdHelper|TslGame)\.exe$/.test(x.exe) : x.msg === '' && !('exe' in x)) }; });
          const a1 = await prOf(); await ps.reload(); await ps.waitForTimeout(300); const a2 = await prOf();
          const miss = ['gt-freeze:bad', 'gt-ev-drv:bad', 'gt-ev-iscsi:bad', 'gt-ev-disk:warn', 'gt-ev-whea:warn', 'gt-ev-app:warn', 'gt-ev-cpu:warn', 'gt-frz-disk:warn', 'gt-gwnone:warn'].filter(x => a1.pr.split(',').indexOf(x) < 0);
          ok(!miss.length && a1.lite && a1.pr === a2.pr, '매장 현황: 멈춤 기록·윈도우 이벤트 판정이 좌석 줄에도·새로 고침 뒤에도 그대로 (' + (miss.length ? '빠짐 ' + miss.join(' ') + ' | ' : '') + (a1.lite ? '' : '저장본 이상 | ') + a1.pr + (a1.pr === a2.pr ? '' : ' → ' + a2.pr) + ')');
          await ps.context().close();
        }
        // PC 점검 결과 코드 → 내 사양 적용·홈 요약. 노하드의 재부팅·디스크는 참고(note), pc-basic 은 게임 테스트 basic 을 먼저 넣어 같은 그래픽카드 실측 FPS 가 표에 나오는지도
        const PC = {
          'pc-basic': { has: [/모니터가 60Hz로 동작/, /전원 관리 옵션: 균형 조정/, /XMP/, /재부팅 대기 중인 업데이트가 있음/, /C: 드라이브 여유 공간 40GB \(8%\)/, /백그라운드 프로그램이 CPU를 많이 씀: xmrig/, /PL1/, /포인터 정확도 향상/, /블루스크린 2번 \(최근 14일: 0x116 VIDEO_TDR_FAILURE 2번\)/, /배그\(TslGame\.exe\) 오류로 꺼짐 2번 \(오류 모듈 nvwgf2umx\.dll, c0000005\)/, /그래픽 드라이버 응답 중지 3번/, /뱅가드 오류 코드: VAN 57\(재부팅·다시 설치\)/, /테스트 서명/, /안티치트 서비스 시작 실패: BEService/, /발로란트 게임 기록: 그래픽 장치 제거/], not: [/notepad/, /롤·롤토체스 게임 기록/] },
          'pc-good': { has: [/권장 충족 10개/], not: [/60Hz로 동작|전원 관리 옵션|XMP|재부팅|여유 공간|백그라운드 프로그램|PL1|포인터 정확도|게이트웨이|드라이버가 오래됨|블루스크린|오류로 꺼짐|게임 기록|이벤트 로그/] },
          'pc-diskless': { has: [/노하드\(디스크리스\) 환경: iSCSI/, /모니터가 메인보드\(내장 그래픽\) 단자에 연결됨/, /노하드 연결 오류 3번/, /FC 온라인\(fczf\.exe\) 오류로 꺼짐 1번/, /페이지 파일 없음/], note: [/오류 기록은 .*부터만 남아 있음/, /재부팅 대기 중인 업데이트가 있음/, /C: 드라이브 여유 공간 6GB \(1%\)/] },
          'pc-amd': { has: [/게이트웨이 핑 이상 \(중간값 [\d.]+ms, 손실 25%\)/, /외부 인터넷 응답 없음 \(매장 안 게이트웨이도 불안정\)/, /Windows 10 빌드 18363/, /랜 연결 속도 100Mbps/], note: [/윈도우 이벤트 로그를 읽지 못함/], not: [/그래픽 드라이버가 오래됨/, /게이트웨이는 정상/, /블루스크린 \d+번/] },
          // 노트북 내장 화면은 내장 그래픽 연결이 정상 — 손볼 곳은 와이파이뿐(브라우저 그래픽 가속은 이 테스트 브라우저 탓이라 뺌)
          'pc-laptop': { has: [/와이파이로 연결됨/], not: [/내장 그래픽\) 단자/, /60Hz로 동작/, /전원 관리 옵션/, /XMP/, /PL1/, /재부팅/, /여유 공간/, /게이트웨이/, /드라이버가 오래됨/] }
        };
        for (const k of Object.keys(PC)) {
          if (!codes[k]) { ok(false, '모의 결과 코드 없음: ' + k); continue; }
          const pc = await (await browser.newContext()).newPage(); pc.on('pageerror', e => errs.push(k + ': ' + e.message));
          await pc.goto(URL + '#game'); await pc.waitForTimeout(150);
          if (k === 'pc-basic' && codes.basic) { await pc.evaluate(c => { document.querySelector('#gtPaste').value = c; document.querySelector('#gtImport').click(); }, codes.basic); await pc.waitForTimeout(250); }
          await pc.click('[data-tab="spec"]'); await pc.fill('#nativeIn', codes[k]); await pc.click('#nativeApply'); await pc.waitForTimeout(200);
          const msg = await pc.textContent('#nativeMsg');
          await pc.click('[data-tab="home"]'); await pc.waitForTimeout(200);
          const sm = await pc.innerText('#summary');
          const boxes = await pc.$$eval('#summary .badbox, #summary .warnbox, #summary .note', ds => ds.map(x => [x.className, x.textContent]));
          const miss = PC[k].has.filter(re => !re.test(sm)).map(re => re.source).concat((PC[k].not || []).filter(re => re.test(sm)).map(re => '!' + re.source));
          (PC[k].note || []).forEach(re => { const b = boxes.find(x => re.test(x[1])); if (!b || b[0] !== 'note') miss.push('참고 아님: ' + re.source + ' (' + (b ? b[0] : '없음') + ')'); });
          if (!/적용/.test(msg)) miss.push('적용 안 됨: ' + msg);
          if (/undefined|NaN|null회|\[object/.test(sm)) miss.push('undefined/NaN');
          if (k === 'pc-basic' && codes.basic) { const row = sm.split('\n').find(l => /배틀그라운드/.test(l) && /\t/.test(l)) || ''; if (!/실측 1[34]\d/.test(row) || !/CPU 다름/.test(row)) miss.push('배틀그라운드 실측(게임 테스트 basic): ' + row); }
          ok(!miss.length, '모의 결과 → 웹 앱 내 사양·홈 요약: ' + k + (miss.length ? ' — 안 맞음: ' + miss.join(' , ') : ''));
          await pc.context().close();
        }
      }
    }
  }


  // 10. 웹 인터넷 측정: 전부 503(차단 페이지)이면 '좋아요'가 아님, 1.1.1.1 하나만 막혀도 '불안정'이 아님
  for (const [label, handler, expectOk] of [
    ['503', r => r.fulfill({ status: 503, headers: { 'access-control-allow-origin': '*' }, body: 'blocked' }), false],
    ['1.1.1.1 차단', r => r.request().url().includes('1.1.1.1') ? r.abort() : r.fulfill({ status: 200, headers: { 'access-control-allow-origin': '*' }, body: 'ok' }), true]
  ]) {
    const p6 = await (await browser.newContext()).newPage(); p6.on('pageerror', e => errs.push(e.message));
    await p6.route(/^https:/, handler); await p6.goto(URL + '#net'); await p6.waitForTimeout(200);
    await p6.click('#netRun'); await p6.waitForFunction(() => !document.querySelector('#netRun').disabled, null, { timeout: 60000 });
    const isOk = !!(await p6.$('#netVerdict .okbox'));
    ok(isOk === expectOk, '인터넷 측정(' + label + '): ' + (expectOk ? '좋아요' : '좋아요 아님') + ' — ' + (await p6.innerText('#netVerdict')).slice(0, 40));
    await p6.context().close();
  }

  ok(errs.length === 0, '페이지 오류 없음' + (errs.length ? ': ' + errs.join(' / ') : ''));
  await browser.close();
  console.log(fails ? `\n${fails}개 실패` : '\n모두 통과');
  process.exit(fails ? 1 : 0);
})();
