"""Pure native-V2 left-Shift event join and wall leaf scope; no CPU attribution."""
import struct

H=struct.Struct('<8s32s6I3Q')
R=struct.Struct('<Q2q12I')
S=struct.Struct('<2q9I')
W=struct.Struct('<q8I')
P=struct.Struct('<3qI')
SIZE=R.size+S.size+W.size+6*P.size
PLAY,NONMAIN,LOW,SCENE,DIALOG,ATTEMPT,OK,EKNOWN,EFFECT,REENTRY,EPOCH,OTHER,OWNED=(1<<i for i in range(13))
BADS=PLAY|NONMAIN|DIALOG|REENTRY|EPOCH|OTHER

def need(c,s):
 if not c:raise ValueError(s)

def decode(blob,nonce,actor):
 need(len(blob)>=H.size+SIZE+8 and blob[-8:]==b'DTDVBEND','unsealed')
 magic,n,pid,tid,count,overflow,lost,size,hz,pb,tb=H.unpack_from(blob)
 need(magic==b'DTDVBP02' and n==nonce and n!=b'0'*32 and
      len(n)==32 and all(c in b'0123456789abcdef' for c in n) and (pid,tid,pb,tb)==actor and
      all(x>0 for x in actor),'native generation')
 need(not overflow and not lost and size==SIZE and 0<count<=160000 and
      len(blob)==H.size+SIZE*count+8 and 1000<=hz<=10**9,'incomplete actor tape')
 rows=[]; previous=0
 for i in range(count):
  base=H.size+i*SIZE
  seq,beg,end,*fields=R.unpack_from(blob,base);base+=R.size
  need(seq==i+1 and previous<=beg<end and end>0,'non-contiguous native transcript')
  shift=S.unpack_from(blob,base);base+=S.size
  wnd=W.unpack_from(blob,base);base+=W.size
  parts=tuple(P.unpack_from(blob,base+j*P.size) for j in range(6))
  rows.append((seq,beg,end,*fields,shift,wnd,parts));previous=end
 return hz,rows

def collect(rows,arm,epochs,*,verified_fixture_and_route):
 need(verified_fixture_and_route is True,'external scope absent')
 start,stop=arm
 need(0<start<stop and len(epochs)==2 and min(epochs)>0,'arm/epochs')
 output=[]
 for r in rows:
  seq,beg,end,flags,msg,frame,me,de,updates,n,uv,main,edge,hint,edge_bits,sh,wnd,parts=r
  if end<=start or beg>=stop:continue
  need(start<=beg<end<=stop,'native loop straddles fixed arm')
  need(flags&OWNED and flags&SCENE and not(flags&BADS) and flags<8192 and
       (me,de)==tuple(epochs) and msg in (0,1,2,3),'native loop not ordinary same-owned state')
  need(not(flags&OK) or bool(flags&ATTEMPT),'unwitnessed successful Present')
  sq,fq,count,old,new,down,gb,ga,other,rearms,fg=sh
  need(count==1 and beg<=sq<=fq<=end and 0<=old<=3 and 0<=new<=3 and down in (0,1) and
       fg==1 and other==rearms==0 and 0<=gb<=3 and 0<=ga<=3,'actual stock bare/focused key poll absent')
  expect=(1 if old==0 else 3) if down else (2 if old in (1,3) else 0)
  need(new==expect and ga==(1 if new in (1,2) else gb),'stock branch truth')
  wq,kind,wg0,wg1,queue_other,wnd_other,paint,during,dup=wnd
  need(queue_other==wnd_other==paint==during==dup==0 and kind in (0,1,2),'unrelated pending WndProc or repaint')
  if kind:
   need(start<=wq<=beg<=sq and 0<=wg0<=3 and wg1==1,'WndProc latch not actually observed')
   if output:need(output[-1]['qpc'][1]<=wq,'WndProc event was not between these owner loops')
  else:need(wq==wg0==wg1==0,'a partial WndProc ticket')
  if msg==0:need(updates==n==uv==main==edge==0 and not(flags&(ATTEMPT|EKNOWN|EFFECT)),'unqualified zero gate')
  else:
   need(updates==1 and n==24576 and uv<=4 and (main,edge)==((32+16*uv)*n,16*n),'admitted model work not fully tagged')
  tail=fq;leaves=[];all_success=True
  for j,(a,b,cpu,status) in enumerate(parts):
   need(cpu==-1,'no UI or worker attribution allowed')
   if a==b==0:
    need(status==0,'absent phase reported successful');all_success=False;continue
   need(status in (0,1) and tail<=a<=b<=end,'overlapping or escaped phase')
   if j in (0,3):leaves.append((('morph' if j==0 else 'skin'),a,b))
   tail=b;all_success=all_success and status==1
  if msg==0:need(not leaves and all(p==(0,0,-1,0) for p in parts),'zero gate executed a native stage')
  else:
   present=[a!=0 or b!=0 for a,b,_,_ in parts]
   need(present[0] and parts[0][3]==1 and present[1],'morph/main-lock coverage')
   if parts[1][3]==0:need(not any(present[2:]),'execution escaped failed main lock')
   else:
    need(present[2],'missing edge lock after successful main lock')
    if parts[2][3]==0:need(not any(present[3:]),'execution escaped failed edge lock')
    else:need(all(present[3:]),'skin/unlock coverage missing after successful locks')
  output.append(dict(seq=seq,qpc=(beg,end),frame=frame,low_power=bool(flags&LOW),
      gate=msg, present_s_ok=bool(flags&OK),all_update_phases_s_ok=all_success,
      wnd=(kind,wq,wg0,wg1),poll=(new if new in (1,2) else 0,sq,gb,ga),
      shift_stock_state=new, shift_raw_observed=bool(down),input_hint_id=hint,edge_scale_bits=edge_bits,
      exact_inputs_verified=False,morph_skin_wall_leaf_qpc=leaves,ui_cpu_100ns=None,worker_cpu_100ns=None))
 need(bool(output) and all(b['seq']==a['seq']+1 for a,b in zip(output,output[1:])) and
      len({(x['frame'],x['low_power']) for x in output})==1,'missing/unstable arm coverage')
 return output

def correlate(rows,accepted_os_edges,budget_ticks):
 # Caller supplies trusted held-clock accepted OS input brackets and data only.
 need(type(budget_ticks) is int and budget_ticks>0,'predeclared event matching tolerance')
 events=[(i,r) for i,r in enumerate(rows) if r['wnd'][0]]
 polls=[(i,r) for i,r in enumerate(rows) if r['poll'][0]]
 need(len(events)==len(polls)==len(accepted_os_edges),'unmatched native message or stock edge')
 result=[]; previous_end=0
 for (i,w),(j,p),(kind,lo,hi) in zip(events,polls,accepted_os_edges):
  need(type(lo) is int and type(hi) is int and 0<lo<=hi and previous_end<lo,'invalid OS stimulus bracket')
  previous_end=hi
  k,wq,wg0,wg1=w['wnd']; k2,pq,gb,ga=p['poll']
  need(kind==(1 if len(result)%2==0 else 2)==k==k2 and lo<=wq<=hi+budget_ticks and
       wq<=pq<=hi+budget_ticks and i<=j<=i+1,'queued Shift message and stock poll not joined')
  need(i>0 and rows[i-1]['gate']==0 and rows[i-1]['shift_stock_state'] in ((0,2) if k==1 else (1,3)) and
       rows[i-1]['shift_raw_observed']==(k==2) and
       p['gate']!=0 and p['all_update_phases_s_ok'] and p['present_s_ok'],
       'no independently quiet predecessor or actual admitted PMX/Present')
  result.append(dict(queued_row=w['seq'],stock_row=p['seq'],kind=kind,
                     wnd_effect='zero_to_nonzero' if wg0==0 else 'reinforced_nonzero',
                     stock_poll_effect='zero_to_nonzero' if gb==0 else 'reinforced_nonzero'))
 need(len(result)%2==0 and rows[-1]['shift_stock_state']==0 and not rows[-1]['shift_raw_observed'],
      'final native release not independently observed')
 return result
