"""1:1 voice call state machine. No network, audio I/O, or account data here.

Wire semantics adapted from VN-Linux-Family/zalo-for-linux, BSD-3-Clause.
This is experimental; group/video calls are deliberately not advertised.
"""
import json
import os
import struct
import time
from q10media import AudioOpenError

CODEC='[{"dynamicFptime":0,"frmPtime":20,"name":"opus/16000/1","payload":112}]\n'


def obj(value):
    if isinstance(value,str):
        try:
            value=json.loads(value)
        except ValueError:
            return {}
    return value if isinstance(value,dict) else {}


def srtp_mode_from(d):
    # srtpMode of the call set-up (0 = the other side sends plain RTP). None when it is not stated.
    d=obj(d);p=obj(d.get('params'))
    for holder in (obj(p.get('extendData')),obj(d.get('extendData')),p,d):
        if 'srtpMode' in holder:
            try:return int(holder['srtpMode'])
            except (ValueError,TypeError):return None
    return None


def extend_data(server,video=False):
    return {"callType":int(video),"fecTP":0,"gccAudio":1,"gccEarlyCall":0,"gccMode":1,"gccSVLR":1,
        "maxFT":60,"newZrtc":1,"p2p":[],"packetMode":2,"platform":2,"sP2P":0,
        "serverAddr":[{"rtcp":server["rtcpaddr"],"rtcpIPv6":server.get("rtcpIPv6",""),
            "rtp":server["rtpaddr"],"rtpIPv6":server.get("rtpIPv6",""),"tpType":0}],
        "spTcp":0,"srtcp":0,"srtpMode":1,"supportCallBusy":1,"supportHevcDecode":0,"tpType":0,
        "video":{"codec":[{"name":"h264","payload":97}]}}


SECRET_NAMES=('sess','addr','ip','name','avatar','token','key','phone','uid','secret','pass')


def show_diag(tag,obj_,depth=0):
    # Settings of the call set-up for the diagnosis log: names, numbers and sizes only, never secrets
    out=[]
    if not isinstance(obj_,dict):return '%s:%s' % (tag,type(obj_).__name__)
    for k in sorted(obj_.keys()):
        v=obj_[k];low=str(k).lower()
        if any(x in low for x in SECRET_NAMES):
            out.append('%s=<%s>' % (k,type(v).__name__ if not isinstance(v,str) else 'len%d' % len(v)));continue
        if isinstance(v,bool) or isinstance(v,int) or isinstance(v,float):out.append('%s=%s' % (k,v))
        elif isinstance(v,str):
            if k in ('codec',) or len(v)<=24:out.append('%s=%s' % (k,v.strip()[:200]))
            else:
                inner=obj(v)
                if inner and depth<2:out.append('%s={%s}' % (k,show_diag(k,inner,depth+1)))
                else:out.append('%s=<len%d>' % (k,len(v)))
        elif isinstance(v,dict) and depth<2:out.append('%s={%s}' % (k,show_diag(k,v,depth+1)))
        elif isinstance(v,list):out.append('%s=[%d %s]' % (k,len(v),type(v[0]).__name__ if v else ''))
        else:out.append('%s=<%s>' % (k,type(v).__name__))
    return ' '.join(out)


def diag_log(text):
    try:
        d='/accounts/1000/shared/documents/zalo10/log'
        if not os.path.isdir(d):os.makedirs(d)
        p=os.path.join(d,'zalo_diag.txt')
        if os.path.exists(p) and os.stat(p).st_size>200000:os.rename(p,p+'.old')
        with open(p,'a') as f:f.write(time.strftime('%d/%m %H:%M:%S ')+text+'\n')
    except (OSError,IOError):pass


def srtp_key_from(*objs):
    # Newer Zalo apps may send a separate voice key (srtpKey) instead of using the first 30 bytes of the session id.
    # RelayMedia tries it first and falls back to the session id if the other side does not authenticate with it.
    for o in objs:
        o=obj(o)
        for holder in (o,obj(o.get('params')),obj(o.get('zrtc_config')),obj(obj(o.get('params')).get('zrtc_config'))):
            k=holder.get('srtpKey') if isinstance(holder,dict) else None
            if isinstance(k,str) and len(k.encode('utf-8'))>=30:
                return k
    return None


class CallCore:
    def __init__(self, send, event, prepare, start, stop, clock=time.time):
        self.send,self.event,self.prepare,self.start,self.stop=send,event,prepare,start,stop
        self.clock=clock
        self.call=None
        self.ended={}

    def status(self,state,reason=None):
        if self.call:
            self.call["state"]=state
        value={"event":"state","state":state}
        if self.call and state=='incoming':
            value['name']=self.call.get('name','')
            value['peer']=self.call.get('peer','')
            value['callId']=str(self.call['id'])
        if self.call:value['video']=bool(self.call.get('video'))
        if reason:
            value["reason"]=reason
        if state=='idle' and getattr(self,'end_log',None):   # connected call -> logendcall
            value['log']=self.end_log;self.end_log=None
        if state=='idle' and getattr(self,'pc_self',None):   # tell our own other devices (Zalo PC/Mac) too
            value['pcself']=self.pc_self;self.pc_self=None
        if state=='idle' and getattr(self,'pc_end',None):    # Zalo PC's own endcall
            value['pcend']=self.pc_end;self.pc_end=None
        self.event(value)

    def make_call(self,peer,video=False):
        if self.call:
            raise ValueError("A call is already active")
        if not isinstance(peer,str) or not peer.isdigit() or not 1 <= len(peer) <= 24:
            raise ValueError("Invalid peer account identifier")
        call_id=1000000000+struct.unpack("<I",os.urandom(4))[0] % (0x7fffffff-1000000000)
        self.call={"id":call_id,"peer":peer,"role":"caller","state":"calling","deadline":self.clock()+25,'video':bool(video)}
        self.status("calling")
        self.send(401,{"callId":call_id,"calleeId":peer,"codec":"[]\n","type":3 if video else 1})

    def api_reply(self,command,data,ok=True,error=0):
        c=self.call
        if not c or command==12006:
            return
        if not ok:
            self.finish("api_error_%s" % error,signal=(command!=401))
            return
        if command in (401,402,416):
            try:diag_log('api %d reply: %s' % (command,show_diag('r',data if isinstance(data,dict) else {})))
            except Exception as e:diag_log('api show error %s' % type(e).__name__)
        if command==401 and c["state"]=="calling":
            if data.get("status") or not data.get("servers") or not data.get("sessId"):
                self.finish("call_setup_refused",False)
                return
            c["session"]=data["sessId"]
            k=srtp_key_from(data)
            if k:c["srtp_key"]=k
            c["local_uid"],c["peer_uid"]=int(data.get("fromId",0)),int(data.get("toId",0))
            if not 0 < c["local_uid"] <= 0xffffffff or not 0 < c["peer_uid"] <= 0xffffffff:
                self.finish("invalid_media_identifiers",True)
                return
            if len(c["session"].encode("utf-8")) < 30:
                self.finish("invalid_media_session",True)
                return
            self.status("negotiating")
            self.prepare(c,data["servers"])
        elif command==416 and c["state"]=="negotiating":
            self.status("calling")
            c["deadline"]=self.clock()+45
        elif command==402 and c["state"]=="answering":
            self.connect()

    def media_ready(self,server):
        c=self.call
        if not c or c["state"] not in ("negotiating","answering"):
            return
        c["server"]=server
        params=extend_data(server,c.get('video',False))
        if c["role"]=="callee" and c.get('plain_rtp'):params["srtpMode"]=0
        if c["role"]=="callee" and c.get("video"):
            params.update({"numServers":0,"select2side":1,"supportCallBusy":0})
        data={"callId":c["id"],"codec":CODEC,"extendData":json.dumps(params,sort_keys=True,separators=(',',':'))+'\n',
            "rtcpAddress":server["rtcpaddr"],"rtpAddress":server["rtpaddr"],"session":c["session"]}
        if c["role"]=="caller":
            data["calleeId"]=c["peer"]
            self.send(416,data)
        else:
            data["callerId"]=c["peer"];data["status"]=0
            self.send(402,data)

    def control(self,content):
        before=self.call['state'] if self.call else None
        try:self._control(content)
        finally:
            try:self._trace(content,before)
            except Exception:pass

    def _trace(self,content,before):
        d=obj(content.get('data'));p=obj(d.get('params'));x=obj(p.get('extendData'))
        sess=d.get('session') or p.get('sessId') or ''
        info={'t':int(time.time()),'act':content.get('act'),'keys':sorted(content.keys())[:12],'dkeys':sorted(d.keys())[:30],
            'pkeys':sorted(p.keys())[:30],'callType':x.get('callType'),'sessLen':len(str(sess)),
            'uidFrom':str(d.get('uidFrom'))[:3]+'..' if d.get('uidFrom') else None,'uidTo':bool(d.get('uidTo')),
            'tsAgeS':(time.time()-float(d['ts'])/1000) if str(d.get('ts','')).replace('.','',1).isdigit() else None,
            'before':before,'after':self.call['state'] if self.call else None}
        path='/accounts/1000/shared/documents/zalo10/incoming_call.log'
        if os.path.exists(path) and os.stat(path).st_size>65536:os.rename(path,path+'.old')
        with open(path,'a') as f:f.write(json.dumps(info)+'\n')

    def _control(self,content):
        action=content.get("act")
        d=obj(content.get("data"))
        call_id=d.get("callId",d.get("id",content.get("callId",content.get("id"))))
        self.ended=dict((k,v) for k,v in self.ended.items() if self.clock()-v < 60)
        if d.get("ts"):
            try:
                if self.clock()*1000-float(d["ts"]) > 60000:
                    diag_log('%s ignored: ts is %d s old (device clock or a late frame)' % (action,int(self.clock()-float(d["ts"])/1000)))
                    return
            except (ValueError,TypeError):
                diag_log('%s ignored: ts not a number' % action)
                return
        c=self.call
        if action=="request":
            # Z92: each of these refusals used to be silent, so a call that never rang left no trace
            if c or str(call_id) in self.ended:
                diag_log('request ignored: %s' % ('a call is already in progress (state=%s)' % c.get('state') if c else 'call id already ended'))
                return
            p=obj(d.get("params"));extra=obj(p.get("extendData"))
            if extra.get("callType",0) not in (0,1):
                diag_log('request ignored: callType=%s' % extra.get("callType"))
                return
            session=d.get("session") or p.get("sessId")
            if not session or len(session.encode("utf-8"))<30:
                diag_log('request ignored: session missing or short (%s)' % (len(session.encode("utf-8")) if session else 0))
                return
            try:
                local_uid,peer_uid=int(d.get("uidTo",0)),int(d.get("uidFrom",0))
                number=int(call_id)
            except (ValueError,TypeError):
                diag_log('request ignored: ids not numeric uidTo=%s uidFrom=%s callId=%s' % (type(d.get("uidTo")).__name__,type(d.get("uidFrom")).__name__,type(call_id).__name__))
                return
            if not 0<number<0x80000000 or not 0<local_uid<=0xffffffff or not 0<peer_uid<=0xffffffff:
                diag_log('request ignored: ids out of range number_ok=%s local_ok=%s peer_ok=%s' % (0<number<0x80000000,0<local_uid<=0xffffffff,0<peer_uid<=0xffffffff))
                return
            try:diag_log('in request data: '+show_diag('d',d)+' || params: '+show_diag('p',p)+' || extend: '+show_diag('x',extra))
            except Exception as e:diag_log('in request show error %s' % type(e).__name__)
            servers=[{"rtpaddr":d.get("rtpAddress"),"rtcpaddr":d.get("rtcpAddress")}]
            alternatives=extra.get("serverAddr")
            if isinstance(alternatives,list):
                servers.extend(s for s in alternatives if isinstance(s,dict) and s.get("rtp") and s.get("rtcp"))
            self.call={"id":number,"peer":str(d.get("uidN","")),"role":"callee","state":"incoming",
                "session":session,"local_uid":local_uid,"peer_uid":peer_uid,"deadline":self.clock()+45,
                "servers":servers,"name":p.get("Dname",""),'video':extra.get('callType',0)==1,
                "srtp_key":srtp_key_from(d,p),"plain_rtp":str(extra.get("srtpMode","")).strip()=="0"}
            self.send(407,{"callId":number,"callerId":self.call["peer"]})
            self.status("incoming")
            return
        if not c or (call_id is not None and str(call_id)!=str(c["id"])):
            if action in ("cancel","end_call","reject") and call_id is not None:
                self.ended[str(call_id)]=self.clock()
            self.unknown_z92=getattr(self,'unknown_z92',0)+1
            if self.unknown_z92<=30:
                diag_log('ignored %s: %s' % (action,'no call in progress' if not c else 'for another call id'))
            return
        if action=="ring_ring" and c["role"]=="caller" and c["state"] in ("calling","negotiating"):
            self.status("ringing");c["deadline"]=self.clock()+45
        elif action=="answer":
            try:
                k=srtp_key_from(d)
                if k and not c.get('srtp_key'):c['srtp_key']=k
            except Exception:pass
            try:
                if c["role"]=="caller" and srtp_mode_from(d)==0:c['plain_rtp']=True
            except Exception:pass
            try:diag_log('answer data: '+show_diag('d',d)+' || params: '+show_diag('p',obj(d.get('params')))+' || extend: '+show_diag('x',obj(obj(d.get('params')).get('extendData') or d.get('extendData'))))
            except Exception as e:diag_log('answer show error %s' % type(e).__name__)
            if c["role"]=="callee":
                if c['state']=='incoming':
                    self.finish("answered_on_another_device",False)
                return
            p=obj(d.get("params"))
            # Video answers may carry status as "" or another non-number: that is not a decline.
            try:status=int(d.get("status",p.get("status",0)) or 0)
            except (ValueError,TypeError):status=0
            if status:
                self.finish("recipient_declined",False)
            elif c.get("server"):
                self.connect()
        elif action in ("cancel","end_call","reject","busy"):
            self.finish("peer_"+action,c["state"]=="connected")

    def answer(self):
        c=self.call
        if not c or c["state"]!="incoming":
            return
        self.status("answering")
        c["deadline"]=self.clock()+20
        self.prepare(c,c["servers"])

    def connect(self):
        c=self.call
        if not c or c["state"]=="connected" or not c.get("server"):
            return
        # Start audio first; report a device error rather than a silent connected call.
        try:
            self.start()
        except AudioOpenError:
            self.finish('microphone_or_speaker_unavailable')
            return
        c["started"]=self.clock()
        c["deadline"]=None
        if c["role"]=="caller":
            self.send(408,{"callId":c["id"],"calleeId":c["peer"]})
        self.status("connected")

    def early_audio(self,count):
        c=self.call
        if c and c["role"]=="caller" and c.get("server") and c["state"] in ("calling","ringing","negotiating") and count>=20:
            self.connect()

    def camera_state(self,enabled):
        c=self.call
        if not c or c['state']!='connected' or not c.get('video'):return
        if c.get('camera_enabled')==enabled:return
        c['camera_enabled']=enabled
        c['camera_repeat_at']=self.clock()+2 if enabled else None
        self.send(12006,{'callId':c['id'],'calleeId':c['peer'],'data':'','isOnCam':int(enabled),'isOnMic':-1})

    def tick(self):
        c=self.call
        if c and c.get('camera_repeat_at') and self.clock()>=c['camera_repeat_at']:
            c['camera_repeat_at']=None
            self.send(12006,{'callId':c['id'],'calleeId':c['peer'],'data':'','isOnCam':1,'isOnMic':-1})
        c=self.call
        if c and c.get("deadline") and self.clock()>c["deadline"]:
            self.finish("timeout")

    def finish(self,reason="local_hangup",signal=True):
        c=self.call
        if not c:
            return
        self.ended[str(c["id"])]=self.clock()
        if c.get('started') and str(c.get('peer','')).isdigit():   # connected call: log it on Zalo (logendcall)
            self.end_log={'callId':c['id'],'partnerId':c['peer'],'duration':max(1,int(round(self.clock()-c['started']))),
                          'role':1 if c['role']=='caller' else 0,'server':str((c.get('server') or {}).get('rtpaddr') or '')}
        if len(self.ended)>256:
            self.ended.pop(min(self.ended,key=self.ended.get))
        if signal and c.get("role")=="callee":   # our own other devices keep ringing unless told the call is over
            self.pc_self={'callId':c["id"],'callType':int(bool(c.get('video')))}
        if signal:
            if c["state"]=="incoming":
                sv=(c.get("servers") or [{}])[0] or {}   # Zalo refuses (114) a decline without addresses
                self.send(402,{"callId":c["id"],"callerId":c["peer"],"status":3,"codec":"[]\n","extendData":"{}\n",
                    "rtcpAddress":str(sv.get("rtcpaddr") or ""),"rtpAddress":str(sv.get("rtpaddr") or ""),"session":c["session"]})
            else:
                command=409 if c["state"]=="connected" else 405
                data={"callId":c["id"],"toId":c["peer"],"callType":int(bool(c.get('video')))}
                if command==409 and str(c["peer"]).isdigit():   # also Zalo PC's endcall
                    self.pc_end={'uidTo':c["peer"],'callId':c["id"]}
                if command==409:   # endcall of a connected call: who it was with and how long it lasted
                    data["partnerId"]=c["peer"]
                    data["duration"]=max(1,int(round(self.clock()-c.get("started",self.clock()))))
                self.send(command,data)
        self.stop()
        self.call=None
        self.status("idle",reason)
