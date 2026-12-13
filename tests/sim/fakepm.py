#!/usr/bin/env python3
# 가짜 PresentMon(모의 실행용): 진짜 PresentMon 2.6.1 처럼 인수를 받아 v2.6.1 기본 형식 CSV 를 실제 시간에 맞춰 조금씩 씀.
#  -output_file 경로 : 진짜처럼 UTF-8 BOM·CRLF, CRT 버퍼처럼 4KB 단위로 디스크에 나감(윈도우에서는 PresentMon 이 이 파일을 잠금)
#  -output_stdout    : 표준 출력이 디스크 파일이면 진짜처럼 UTF-16LE(BOM)·CRLF 로 한 줄마다 바로 씀.
#                      윈도우의 리디렉션을 흉내 내려고 run-sim 이 GTSIM_STDOUT·GTSIM_STDERR 에 파일 경로를 넣어 줌
#  -qpc_time         : 시각 열이 TimeInQPC(리눅스 .NET Stopwatch 와 같은 CLOCK_MONOTONIC 나노초)
#  -h                : 도움말(지원하는 옵션 목록)을 표준 오류로
#  -session_name 이름 : 실행 중인 세션을 임시 폴더의 pid 파일로 표시. -stop_existing_session 이면 앞 세션을 끄고 시작,
#                      -terminate_existing_session 이면 그 세션만 끄고 바로 끝남(진짜처럼 없으면 종료 코드 7).
#                      꺼질 때는 진짜처럼 쓰던 줄을 마저 쓰고 정상 종료(SIGTERM)
# 시나리오·게임 pid 는 환경 변수 GTSIM_SCEN·GTSIM_PID. GTSIM_FAST=1 이면 기다리지 않고 한 번에 씀(계산 비교 검사용)
# dwm.exe 줄도 섞음
import sys, os, time, random, signal, tempfile

scen = os.environ.get('GTSIM_SCEN', 'basic')
gpid = os.environ.get('GTSIM_PID', '4242')
args = sys.argv[1:]


def has(o):
    return ('-' + o) in args or ('--' + o) in args


def val(o):
    for k in ('-' + o, '--' + o):
        if k in args and args.index(k) + 1 < len(args):
            return args[args.index(k) + 1]
    return None


def err_out(text):
    # 진짜 PresentMon: 표준 오류가 디스크 파일이면 UTF-16LE(BOM), 파이프면 그냥 글자
    p = os.environ.get('GTSIM_STDERR')
    if p:
        with open(p, 'ab') as f:
            if f.tell() == 0:
                f.write(b'\xff\xfe')
            f.write(text.replace('\n', '\r\n').encode('utf-16-le'))
    else:
        sys.stderr.write(text)
        sys.stderr.flush()


if scen == 'pmexit':
    sys.exit(1)  # 바로 꺼짐(백신 차단·ETW 세션 실패 흉내): 도움말도 안 나옴

legacy = scen == 'legacy'  # 옛 PresentMon(1.x): 표준 출력·QPC 시각 옵션 없음
if has('h') or has('?') or has('help'):
    if legacy:
        err_out('PresentMon 1.6.0\n\nCapture target options:\n  -process_name [exe name]\n  -output_file [path]\n  -timed [seconds]\n  -terminate_after_timed\n  -session_name [name]\n  -stop_existing_session\n')
    else:
        err_out('PresentMon 2.6.1\n\nOutput Options:\n  --output_file path  Write CSV output to the specified path.\n  --output_stdout     Write CSV output to STDOUT.\n'
                '  --qpc_time          Output the CPU start time as a performance counter value.\n  --terminate_existing_session  Terminate any existing session.\n')
    sys.exit(1)
if legacy and (has('output_stdout') or has('qpc_time')):
    err_out("error: unrecognized option '-output_stdout'.\n")
    sys.exit(1)
sess = val('session_name') or 'PresentMon'
pidf = os.path.join(tempfile.gettempdir(), 'fakepm_' + sess + '.pid')


def other_pid():
    try:
        p = int(open(pidf).read().strip())
        if p != os.getpid():
            os.kill(p, 0)
            return p
    except Exception:
        pass
    return None


def stop_other(p):
    try:
        os.kill(p, signal.SIGTERM)
    except Exception:
        return
    for _ in range(100):  # 진짜 PresentMon 도 세션이 끝날 때까지 조금 걸림
        try:
            os.kill(p, 0)
        except Exception:
            return
        time.sleep(0.05)


if has('terminate_existing_session'):
    p = other_pid()
    if p is None:
        sys.exit(7)
    stop_other(p)
    sys.exit(0)
if has('stop_existing_session'):
    p = other_pid()
    if p is not None:
        stop_other(p)
with open(pidf, 'w') as f:
    f.write(str(os.getpid()))
stopping = [False]


def on_term(sig, frm):
    stopping[0] = True


signal.signal(signal.SIGTERM, on_term)
fast = os.environ.get('GTSIM_FAST') == '1'

secs = float(val('timed') or 20)
use_qpc = has('qpc_time')
if has('output_stdout'):
    path = os.environ.get('GTSIM_STDOUT')
    raw = open(path, 'ab', buffering=0) if path else None
    if raw is not None and raw.tell() == 0:
        raw.write(b'\xff\xfe')

    def W(s):
        if raw is not None:
            raw.write(s.replace('\n', '\r\n').encode('utf-16-le'))  # fflush: 한 줄마다 바로
        else:
            sys.stdout.write(s); sys.stdout.flush()

    def close():
        if raw is not None:
            raw.close()
else:
    fo = open(val('output_file'), 'w', encoding='utf-8-sig', newline='\r\n', buffering=4096)

    def W(s):
        fo.write(s)

    def close():
        fo.close()

random.seed(7)
tcol = 'TimeInQPC' if use_qpc else 'TimeInSeconds'
H = ('Application,ProcessID,SwapChainAddress,PresentRuntime,SyncInterval,PresentFlags,AllowsTearing,PresentMode,' + tcol + ','
     'MsBetweenSimulationStart,MsBetweenPresents,MsBetweenDisplayChange,MsInPresentAPI,MsRenderPresentLatency,MsUntilDisplayed,'
     + ('CPUStartQPC' if use_qpc else 'CPUStartTimeInSeconds') + ',MsBetweenAppStart,MsCPUBusy,MsCPUWait,MsGPULatency,MsGPUTime,MsGPUBusy,MsGPUWait,MsAnimationError,'
     'AnimationTime,MsFlipDelay,MsAllInputToPhotonLatency,MsClickToPhotonLatency')
W(H + '\n')
t0 = time.time(); q0 = time.monotonic_ns(); st = 0.0; i = 0; dwm_next = 0.0
# bgload: 게임 말고 브라우저(chrome, pid 911)가 30fps 로 화면을 계속 그림(영상·광고)
web_next = 0.0 if scen == 'bgload' else None


def tval(s):
    return str(q0 + int(round(s * 1e9))) if use_qpc else '%.9f' % s


# 기본: 144fps 플립(창·테두리 없는 창), 수직 동기화 꺼짐, 찢김 허용, 입력 지연 25ms, 그래픽 바쁨 95%, CPU 바쁨 60%
mode, sync, tear, fps, gpu_share, cpu_share, drop_every, lat_base, jit = 'Composed: Flip', 0, 1, 144.0, 0.95, 0.60, 0, 25.0, 0.4
if scen == 'copyvsync':
    # 창 모드(복사)·수직 동기화 켜짐·50fps·4프레임마다 화면에 못 나감·입력 지연 60ms·CPU 병목
    mode, sync, tear, fps, gpu_share, cpu_share, drop_every, lat_base = 'Composed: Copy with GPU GDI', 1, 0, 50.0, 0.55, 0.92, 4, 60.0
if scen == 'capped':
    # 게임 안 프레임 제한 117fps(목록에 없는 값): 제한기의 대기 시간이 CPU 바쁨으로 잡혀 CPU 99%·그래픽 45% → CPU 병목이 아님
    fps, gpu_share, cpu_share, jit = 117.0, 0.45, 0.99, 0.08
if scen in ('lowhz', 'hzaway', 'desk60', 'stretch', 'qhdlink'):
    # 화면이 60Hz 로 나오고 수직 동기화로 60fps(모니터는 144Hz까지 됨): 전체 화면 게임이 바꿈·늘린 해상도·케이블 한계는 전체 화면,
    # desk60 은 바탕 화면이 60Hz 라 창 모드(테두리 없는 창) 게임이 따라감
    mode, sync, tear, fps, gpu_share, cpu_share, jit = 'Hardware: Independent Flip', 1, 0, 60.0, 0.40, 0.35, 0.1
    if scen == 'desk60':
        mode = 'Composed: Flip'
stutter_at = {5.0, 10.0, 15.0} if scen in ('basic', 'legacy') else set()  # 120ms 끊김 3번
long_at, long_ms = {'pause': (8.0, 7000.0), 'hitch': (8.0, 1500.0)}.get(scen, (None, 0.0))
# longfreeze: 8초에 6초 동안 게임 프레임이 아예 없음(진짜 PresentMon 은 4초 넘게 안 그린 창을 지웠다가 다시 잡아
# 긴 프레임 줄이 남지 않음) → 시각 열만 6초 건너뜀
hide_at = 8.0 if scen == 'longfreeze' else None
done_st = set()
while st < secs and not stopping[0]:
    ft = 1000.0 / fps + random.uniform(-jit, jit)
    for s in stutter_at:
        if s not in done_st and st >= s:
            ft = 120.0; done_st.add(s)
    if long_at is not None and st >= long_at:
        ft = long_ms; long_at = None
    if hide_at is not None and st >= hide_at:
        st += 6.0; hide_at = None
    st += ft / 1000.0
    i += 1
    dropped = drop_every and i % drop_every == 0
    disp = 'NA' if dropped else '%.4f' % ft
    lat = 'NA' if i % 5 else '%.4f' % (lat_base + random.uniform(-3, 3))
    gb = ft * gpu_share; cb = ft * cpu_share
    W(f'TslGame.exe,{gpid},0x00000221ABCD0000,DXGI,{sync},0,{tear},{mode},{tval(st)},NA,{ft:.9f},{disp},0.150,{ft*0.8:.4f},{"NA" if dropped else "4.1000"},'
      f'{tval(st - ft / 1000.0) if use_qpc else "%.4f" % (st - ft / 1000.0)},{ft:.4f},{cb:.4f},{ft-cb:.4f},0.5000,{gb:.4f},{gb:.4f},{ft-gb:.4f},{random.uniform(-0.3,0.3):.4f},{st*1000:.4f},NA,{lat},NA\n')
    while dwm_next <= st:
        W(f'dwm.exe,1234,0x0000000000000099,DXGI,1,0,0,Composed: Flip,{tval(dwm_next)},NA,16.6667,16.6667,0.05,1.0,1.0,{tval(dwm_next) if use_qpc else "%.4f" % dwm_next},16.6667,1.0,15.6667,0.1,1.0,1.0,15.6,0.0,0.0,NA,NA,NA\n')
        dwm_next += 1 / 60
    while web_next is not None and web_next <= st:
        W(f'chrome.exe,911,0x0000000000000777,DXGI,1,0,0,Composed: Flip,{tval(web_next)},NA,33.3333,33.3333,0.05,1.0,1.0,{tval(web_next) if use_qpc else "%.4f" % web_next},33.3333,2.0,31.3333,0.1,1.5,1.5,31.8,0.0,0.0,NA,NA,NA\n')
        web_next += 1 / 30
    lag = t0 + st - time.time()
    while lag > 0 and not fast and not stopping[0]:
        time.sleep(min(lag, 0.05))
        lag = t0 + st - time.time()
close()
try:
    if open(pidf).read().strip() == str(os.getpid()):
        os.remove(pidf)
except Exception:
    pass
