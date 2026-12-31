#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""play.py CART.z64 FILE.core...: the game on each core in turn, recorded from the capture device, until rsp.c's stop screen (WATCH),
a picture that stands still for 20 s, or SECONDS (50) of game. Run from the repository's root, with EspressoTang beside it; the recordings and
the last pictures go to build/play/NAME_TRY/. A core that never asks for the cartridge is tried twice."""
import subprocess,sys,time,os,signal
import numpy as np
from PIL import Image
sys.path.insert(0,'../EspressoTang/tools'); sys.path.insert(0,'tools'); import one_wire,run_test
LONG=int(os.environ.get('SECONDS',50))
def note(*a): print(time.strftime('%H:%M:%S'),*a,flush=True)
for core in sys.argv[2:]:
    n=os.path.basename(core)[:-5]
    for attempt in (1,2):
        d=f'build/play/{n}_{attempt}'; os.makedirs(d,exist_ok=True); now=d+'/now.bmp'
        if os.path.exists(now): os.remove(now)
        f=subprocess.Popen(['ffmpeg','-y','-loglevel','error','-f','v4l2','-input_format','mjpeg','-video_size','640x480','-framerate','60','-i','/dev/video0','-map','0','-c','copy',d+'/cap.mkv','-map','0','-vf','fps=2,scale=320:240','-update','1',now],stdin=subprocess.DEVNULL,stdout=open(d+'/ff.txt','w'),stderr=subprocess.STDOUT)
        r=subprocess.Popen([sys.executable,'-u','tools/run_test.py','--seconds','2000','--rom',sys.argv[1],core,d+'/say.txt'],stdout=open(d+'/run.txt','w'),stderr=subprocess.STDOUT)
        t0=time.time(); sent=None; first=None; last=None; moved=time.time(); blue=0; why='?'
        while True:
            time.sleep(1)
            if r.poll() is not None: why='the runner ended'; break
            if sent is None:
                if 'cartridge sent' in open(d+'/run.txt').read(): sent=time.time(); moved=sent; note(f'{n}: cartridge sent')
                elif time.time()-t0>110: why='it never asked for the cartridge'; break
                continue
            try: a=np.asarray(Image.open(now).convert('RGB')).astype(int)
            except Exception: continue
            if last is not None and np.abs(a-last).mean()>0.4: moved=time.time(); first=first or (moved if a.mean()>8 else None)
            last=a; b=((a[...,2]>90)&(a[...,2]<160)&(a[...,0]<30)&(a[...,1]<30)).mean(); blue=blue+1 if b>0.5 else 0
            if blue>=6: why='STOP SCREEN'; break
            if time.time()-moved>20: why='the picture stands still'; break
            if first and time.time()-first>LONG: why=f'{LONG} s of game without a fault'; break
        note(f'{n} try {attempt}: {why}; {time.time()-first if first else 0:.0f} s after the first picture')
        if last is not None: Image.fromarray(last.astype('uint8')).save(d+'/end.png')
        f.send_signal(signal.SIGINT); f.wait(); r.kill(); r.wait()
        subprocess.run([sys.executable,'../EspressoTang/tools/bl616.py','reload'],stdout=subprocess.DEVNULL); time.sleep(13)
        with one_wire.open_port(timeout=0.02) as s: run_test.prompt(s).run(f'rm /sd/cores/{n}.core')
        if first: break
note('ALL DONE')
