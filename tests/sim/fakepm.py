#!/usr/bin/env python3
# 가짜 PresentMon(모의 실행용): v2.6.1 기본 형식 CSV 를 실제 시간에 맞춰 조금씩 씀
# (진짜처럼 UTF-8 BOM·CRLF, CRT 버퍼처럼 4KB 단위로 디스크에 나감, dwm.exe 줄도 섞음)
# 사용: fakepm.py <출력 csv> <초> <시나리오> <게임 pid>
import sys, time, random
out, secs, scen, gpid = sys.argv[1], float(sys.argv[2]), sys.argv[3], sys.argv[4]
if scen == 'pmexit':
    sys.exit(1)  # 바로 꺼짐(ETW 세션 실패 흉내)
random.seed(7)
H = ('Application,ProcessID,SwapChainAddress,PresentRuntime,SyncInterval,PresentFlags,AllowsTearing,PresentMode,TimeInSeconds,'
     'MsBetweenSimulationStart,MsBetweenPresents,MsBetweenDisplayChange,MsInPresentAPI,MsRenderPresentLatency,MsUntilDisplayed,'
     'CPUStartTimeInSeconds,MsBetweenAppStart,MsCPUBusy,MsCPUWait,MsGPULatency,MsGPUTime,MsGPUBusy,MsGPUWait,MsAnimationError,'
     'AnimationTime,MsFlipDelay,MsAllInputToPhotonLatency,MsClickToPhotonLatency')
f = open(out, 'w', encoding='utf-8-sig', newline='\r\n', buffering=4096)
f.write(H + '\n')
t0 = time.time(); st = 0.0; i = 0; dwm_next = 0.0
# 기본: 144fps 플립(창·테두리 없는 창), 수직 동기화 꺼짐, 찢김 허용, 입력 지연 25ms, 그래픽 바쁨 95%, CPU 바쁨 60%
mode, sync, tear, fps, gpu_share, cpu_share, drop_every, lat_base = 'Composed: Flip', 0, 1, 144.0, 0.95, 0.60, 0, 25.0
if scen == 'copyvsync':
    # 창 모드(복사)·수직 동기화 켜짐·50fps·4프레임마다 화면에 못 나감·입력 지연 60ms·CPU 병목
    mode, sync, tear, fps, gpu_share, cpu_share, drop_every, lat_base = 'Composed: Copy with GPU GDI', 1, 0, 50.0, 0.55, 0.92, 4, 60.0
stutter_at = {5.0, 10.0, 15.0} if scen == 'basic' else set()  # 120ms 끊김 3번
long_at, long_ms = {'pause': (8.0, 7000.0), 'hitch': (8.0, 1500.0)}.get(scen, (None, 0.0))
done_st = set()
while st < secs:
    ft = 1000.0 / fps + random.uniform(-0.4, 0.4)
    for s in stutter_at:
        if s not in done_st and st >= s:
            ft = 120.0; done_st.add(s)
    if long_at is not None and st >= long_at:
        ft = long_ms; long_at = None
    st += ft / 1000.0
    i += 1
    dropped = drop_every and i % drop_every == 0
    disp = 'NA' if dropped else '%.4f' % ft
    lat = 'NA' if i % 5 else '%.4f' % (lat_base + random.uniform(-3, 3))
    gb = ft * gpu_share; cb = ft * cpu_share
    f.write(f'TslGame.exe,{gpid},0x00000221ABCD0000,DXGI,{sync},0,{tear},{mode},{st:.9f},NA,{ft:.9f},{disp},0.150,{ft*0.8:.4f},{"NA" if dropped else "4.1000"},'
            f'{st:.4f},{ft:.4f},{cb:.4f},{ft-cb:.4f},0.5000,{gb:.4f},{gb:.4f},{ft-gb:.4f},{random.uniform(-0.3,0.3):.4f},{st*1000:.4f},NA,{lat},NA\n')
    while dwm_next <= st:
        f.write(f'dwm.exe,1234,0x0000000000000099,DXGI,1,0,0,Composed: Flip,{dwm_next:.9f},NA,16.6667,16.6667,0.05,1.0,1.0,{dwm_next:.4f},16.6667,1.0,15.6667,0.1,1.0,1.0,15.6,0.0,0.0,NA,NA,NA\n')
        dwm_next += 1 / 60
    lag = t0 + st - time.time()
    if lag > 0: time.sleep(lag)
f.close()
