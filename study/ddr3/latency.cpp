// SPDX-License-Identifier: GPL-3.0-or-later
#include "Vt.h"
#include <deque>
#include <vector>
#include <algorithm>
#include <cstdio>
#include <cstdlib>
// CPU reads 32 bytes at random among 4 MB, one at a time, every GAP ticks; beside them others' bursts of 4 words, LOAD % of the ticks
int main(){ for(int load:{0,20,40,60}) for(int pol:{0,1}){ Vt t; t.rst=1; long c=0; auto tk=[&]{t.clk=1;t.eval();t.clk=0;t.eval();c++;}; for(int i=0;i<10;i++)tk(); t.rst=0;
 std::deque<long> q; std::vector<long> L; long at=-1; bool want=false,out=false; long next=50; int burst=0; unsigned ba=0; bool bw=false; double cred=0; unsigned ca=0;
 while(L.size()<20000){ if(!want&&!out&&c>=next){want=true;at=c;ca=rand()%(4<<15);} cred=std::min(cred+load/100.0,8.0); if(!burst&&cred>=4){burst=4;ba=rand()%(8<<15)&~3;bw=rand()%2;}
  bool cpu=want&&(pol||!(burst&&burst<4)); bool o=!cpu&&burst; t.v=cpu||o; t.we=o&&bw; t.a=cpu?ca:ba; t.eval(); if(t.v&&t.r){ if(cpu){want=false;out=true;q.push_back(at);} else {burst--;ba++;cred--;if(!bw)q.push_back(-1);} } tk();
  if(t.dv){ long x=q.front();q.pop_front(); if(x>=0){L.push_back(c-x);out=false;next=c+20+rand()%60;} } }
 std::sort(L.begin(),L.end()); double s=0;for(long x:L)s+=x; printf("others %d%% cpu first %d: mean %.1f PCLK (%.0f ns at 78 MHz, %.0f at 100) median %ld 95%% %ld\n",load,pol,s/L.size(),s/L.size()*12.8,s/L.size()*10,L[L.size()/2],L[L.size()*95/100]); } }
