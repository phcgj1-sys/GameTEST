#!/usr/bin/env python3
# 가짜 nvidia-smi: 게임 테스트가 쓰는 조회만 흉내
import sys, time, os
a = sys.argv[1:]
q = next((x.split('=', 1)[1] for x in a if x.startswith('--query-gpu=')), '')
vals = {'name': 'NVIDIA GeForce RTX 4060', 'driver_version': '581.57', 'memory.total': '8188', 'power.limit': '115.00',
        'pcie.link.gen.max': '4', 'pcie.link.width.max': '8', 'pcie.link.gen.current': '4', 'pcie.link.width.current': '8',
        'clocks_event_reasons.active': '0x0000000000000004', 'temperature.gpu': '45', 'utilization.gpu': '3', 'clocks.sm': '210',
        'clocks.max.sm': '3105', 'power.draw': '18.52', 'fan.speed': '30'}
def row(t):
    d = {'temperature.gpu': str(62 + min(t, 20)), 'utilization.gpu': {'capped': '45', 'lowhz': '40', 'hzaway': '40', 'desk60': '40', 'stretch': '40', 'qhdlink': '40'}.get(os.environ.get('GTSIM_SCEN'), '97'), 'clocks.sm': '2700', 'power.draw': '%.2f' % (105 + t % 5),
         'fan.speed': '45', 'memory.used': str(5000 + t * 10), 'clocks.mem': '8501', 'pstate': 'P0', 'clocks_event_reasons.active': '0x0000000000000004'}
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
