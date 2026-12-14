#!/usr/bin/env python3
# 가짜 nvidia-smi: 게임 테스트가 쓰는 조회만 흉내
import sys, time, os
a = sys.argv[1:]
q = next((x.split('=', 1)[1] for x in a if x.startswith('--query-gpu=')), '')
vals = {'name': 'NVIDIA GeForce RTX 4060', 'driver_version': '581.57', 'memory.total': '8188', 'power.limit': '115.00',
        'pcie.link.gen.max': '4', 'pcie.link.width.max': '8', 'pcie.link.gen.current': '4', 'pcie.link.width.current': '8',
        'clocks_event_reasons.active': '0x0000000000000004', 'temperature.gpu': '45', 'utilization.gpu': '3', 'clocks.sm': '210',
        'clocks.max.sm': '3105', 'power.draw': '18.52', 'fan.speed': '30'}
# away·awaybg: 게임 창을 내려 둔 동안(측정 시작부터 초 - run-sim 의 FgPid 와 같은 구간, 측정 시작 = GTSIM_T0 의 Stopwatch 값 =
#  time.monotonic_ns 와 같은 시계)은 게임이 거의 안 그려 그래픽 12%·전력 38W대·클럭 낮음·클럭 제한 이유 유휴(전력 한도 아님).
#  점검 프로그램은 사용률·전력 평균·전력 한도 시간을 게임 창이 맨 앞이던 때만으로 내야 함
AWAY = {'away': [(2.6, 5.6), (13.6, 15.6)], 'awaybg': [(2.6, 8.6)]}.get(os.environ.get('GTSIM_SCEN'), [])
m0 = [None]
def away_now():
    if not AWAY:
        return False
    if m0[0] is None:
        try:
            m0[0] = int(open(os.environ['GTSIM_T0']).read().strip())
        except Exception:
            return False
    el = (time.monotonic_ns() - m0[0]) / 1e9
    return any(a <= el < b for a, b in AWAY)
def row(t):
    d = {'temperature.gpu': str(62 + min(t, 20)), 'utilization.gpu': {'capped': '45', 'lowhz': '40', 'hzaway': '40', 'desk60': '40', 'stretch': '40', 'qhdlink': '40'}.get(os.environ.get('GTSIM_SCEN'), '97'), 'clocks.sm': '2700', 'power.draw': '%.2f' % (105 + t % 5),
         'fan.speed': '45', 'memory.used': str(5000 + t * 10), 'clocks.mem': '8501', 'pstate': 'P0', 'clocks_event_reasons.active': '0x0000000000000004'}
    if away_now():
        d.update({'utilization.gpu': '12', 'power.draw': '%.2f' % (38 + t % 3), 'clocks.sm': '1200', 'clocks_event_reasons.active': '0x0000000000000001'})
    if t == 3: d['power.draw'] = '[N/A]'
    return ', '.join(d.get(k, vals.get(k, '[N/A]')) for k in q.split(','))
if '-l' in a and '-f' in a:
    path = a[a.index('-f') + 1].strip('"'); t = 0
    while True:
        with open(path, 'a') as fh: fh.write(row(t) + '\n')
        t += 1; time.sleep(1)
if 'clocks_throttle_reasons.active' in q:
    print('Field "clocks_throttle_reasons.active" is not a valid field to query.'); sys.exit(2)
print(', '.join(vals.get(k, '[N/A]') for k in q.split(',')))
