"""Experimental phone-local 1:1 Zalo UDP/SRTP/Opus audio transport.

Protocol adapted from VN-Linux-Family/zalo-for-linux (BSD-3-Clause).
Does not record audio, save keys, or depend on a desktop sound server.
"""
import array
import os
try:
    import audioop   # E2: RMS and gain in C; without it the (slower) Python loops below are used
except ImportError:
    audioop=None
import socket
import struct
import time
from q10media import Audio, Opus, PlainRTP, SRTP, parse_rtp, VoiceDSP, audio_header, control_header, init_packet, u16string, unwrap_relay, wrap_audio
from videowire import VideoAssembler,packetize


def trace_relay(d):
    # Readable trace of what the relay sends around the end of a call (numbers only); only while
    # Documents/zalo10/trace_on.txt exists, same file as the engine's call_trace.txt.
    try:
        import json
        if not os.path.exists('/accounts/1000/shared/documents/zalo10/trace_on.txt'):return
        p='/accounts/1000/shared/documents/zalo10/call_trace.txt';now=time.time()
        with open(p,'a') as f:f.write(time.strftime('%H:%M:%S',time.localtime(now))+'.%03d '%int((now%1)*1000)+json.dumps(d,sort_keys=True)+'\n')
    except Exception:pass


def endpoint(value):
    if not isinstance(value,str) or len(value)>255 or value.count(':')!=1:
        raise ValueError("Unsupported relay address")
    host,port=value.rsplit(':',1)
    port=int(port)
    if not host or not 0<port<65536:
        raise ValueError("Invalid relay endpoint")
    return socket.gethostbyname(host),port


def twcc_sequence(rtp):
    if len(rtp)<16 or not rtp[0]&16:
        return None
    offset=12+4*(rtp[0]&15)
    if offset+4>len(rtp) or rtp[offset:offset+2]!=b'\xbe\xde':
        return None
    end=offset+4+4*struct.unpack_from("!H",rtp,offset+2)[0]
    offset+=4
    if end>len(rtp):
        return None
    while offset<end:
        byte=rtp[offset];offset+=1
        if not byte:
            continue
        length=(byte&15)+1
        if byte>>4==15 or offset+length>end:
            return None
        if byte>>4==5 and length==2:
            return struct.unpack_from("!H",rtp,offset)[0]
        offset+=length
    return None


class Feedback:
    def __init__(self,local_uid,peer_uid):
        self.local_uid,self.peer_uid=local_uid,peer_uid
        self.arrivals={};self.tw_high=None;self.tw_next=None;self.fbcount=0
        self.base=None;self.highest=0;self.received=0;self.jitter=0;self.transit=None
        self.lsr=0;self.lsr_at=0

    def received_rtp(self,packet,index,now):
        if self.base is None:
            self.base=index
        self.highest=max(self.highest,index);self.received+=1
        timestamp=struct.unpack_from("!I",packet,4)[0]
        transit=now*16000-timestamp
        if self.transit is not None:
            self.jitter+=(abs(transit-self.transit)-self.jitter)/16
        self.transit=transit
        self.transport_received(packet,now)

    def transport_received(self,packet,now):
        seq=twcc_sequence(packet)
        if seq is None:
            return
        extended=seq
        if self.tw_high is not None:
            extended=(self.tw_high&~65535)+seq
            if extended-self.tw_high>32768: extended-=65536
            elif self.tw_high-extended>32768: extended+=65536
        if self.tw_next is None:
            self.tw_next=extended
        if extended<self.tw_next:
            return
        self.tw_high=extended if self.tw_high is None else max(self.tw_high,extended)
        if self.tw_high-self.tw_next>511:
            self.arrivals.clear();self.tw_next=extended
        self.arrivals[extended]=int(round(now*4000))

    def twcc(self):
        if not self.arrivals:
            return None
        base=self.tw_next;end=min(self.tw_high,base+199)
        entries=[(seq,self.arrivals[seq]) for seq in sorted(self.arrivals) if base<=seq<=end]
        if not entries:
            self.tw_next=end+1
            return None
        reference=entries[0][1]//256
        previous=reference*256
        symbols=[];delta=[]
        for seq in range(base,end+1):
            now=self.arrivals.pop(seq,None)
            if now is None:
                symbols.append(0)
                continue
            diff=now-previous;previous=now
            if 0<=diff<=255:
                symbols.append(1);delta.append(struct.pack('!B',diff))
            else:
                symbols.append(2);delta.append(struct.pack('!h',max(-32768,min(32767,diff))))
        chunks=[]
        for i in range(0,len(symbols),7):
            value=0xc000
            for k,symbol in enumerate(symbols[i:i+7]):
                value|=symbol<<(12-2*k)
            chunks.append(struct.pack('!H',value))
        body=struct.pack('!IIHH',self.local_uid,self.peer_uid,base&65535,len(symbols))
        body+=(reference&0xffffff).to_bytes(3,'big')+struct.pack('!B',self.fbcount&255)
        body+=b''.join(chunks)+b''.join(delta)
        body+=bytes((-len(body))%4)
        self.fbcount+=1;self.tw_next=end+1
        return struct.pack('!BBH',0x8f,205,len(body)//4)+body

    def received_rtcp(self,data,now):
        offset=0
        while offset+4<=len(data):
            length=4*(struct.unpack_from('!H',data,offset+2)[0]+1)
            if length<4 or offset+length>len(data) or data[offset]>>6!=2:
                return
            if data[offset+1]==200 and length>=28 and struct.unpack_from('!I',data,offset+4)[0]==self.peer_uid:
                seconds,fraction=struct.unpack_from('!II',data,offset+8)
                self.lsr=((seconds&65535)<<16)|(fraction>>16);self.lsr_at=now
            offset+=length

    def report(self,now,rtp_timestamp,sent_packets,sent_octets):
        blocks=b''
        if self.base is not None:
            lost=max(0,min(0x7fffff,self.highest-self.base+1-self.received))
            delay=min(0xffffffff,int(max(0,now-self.lsr_at)*65536)) if self.lsr else 0
            blocks=struct.pack('!I',self.peer_uid)+struct.pack('!I',lost)
            blocks+=struct.pack('!IIII',self.highest&0xffffffff,int(self.jitter)&0xffffffff,self.lsr,delay)
        seconds=int(now)+2208988800;fraction=int((now-int(now))*4294967296)
        body=struct.pack('!IIIIII',self.local_uid,seconds&0xffffffff,fraction&0xffffffff,
                         rtp_timestamp&0xffffffff,sent_packets&0xffffffff,sent_octets&0xffffffff)+blocks
        return struct.pack('!BBH',0x80+(1 if blocks else 0),200,len(body)//4)+body


# Earlier (playout tuning for the Q10, see the notes in audio_tick)
# E1: loudspeaker echo. The echo canceller (libq10dsp) is fed the playback frames when they are WRITTEN to the device, but
# at 48 kHz the device holds 160 ms or more, so the reference reaches it that much earlier than the sound reaches the
# microphone and it cannot cancel. While the other side is audible on the loudspeaker the microphone is attenuated
# (a simple echo suppressor); strong local speech (double talk) passes with less attenuation.
# Override in Documents/zalo10/echo_duck.txt: "off", or "gain hold_ms" (default "0.25 300").
DUCK_FAR_RMS=220         # playback RMS (16-bit scale) above which the other side counts as speaking
DUCK_HOLD=0.30           # seconds the microphone stays attenuated after the last loud playback frame
DUCK_GAIN=0.25           # microphone gain while the other side is heard (about -12 dB)
DUCK_DOUBLETALK=2.0      # local voice this many times louder than the (decaying) playback level: let it through
DUCK_TALK_MIN=900        # ... and at least this loud
DEVICE_TARGET_Z3=640*3    # Speaker buffer kept at about 60 ms
DEVICE_TARGET_MAX_Z90=640*9   # ... grown up to about 180 ms while the loop is stalling
JOIN_Z46=80               # 5 ms cross-fade (16 kHz) where the speaker stream jumps
PEAK_Z3=True
PLAYOUT_DELAY_Z2=0.16     # was 0.10
CATCHUP_AFTER_Z2=0.35     # was 0.12
STATS_DIR_Z2='/accounts/1000/shared/documents/zalo10/log'
REC_ENABLED_Z9=False      # Earlier call recorder disabled: never record call audio to disk
REC_SECONDS_Z9=15


class RelayMedia:
    def __init__(self,ready,early,failed,peer_end,clock=time.time,root=None,video_frame=None):
        self.ready,self.early,self.failed,self.peer_end=ready,early,failed,peer_end
        self.clock=clock;self.root=root or os.path.dirname(os.path.abspath(__file__))
        self.sock=None;self.capture=self.playback=self.codec=self.dsp=None
        self.prof={}   # Z90: sections of the engine loop that took 30 ms or more: name -> [count, worst seconds]
        self.call=None;self.active=False;self.candidates={};self.replies={};self.chosen=None
        self.video_frame=video_frame or (lambda key,data:None)
        self.muted=False
        self.speaker_z19=False   # False = earpiece (default each call), True = loudspeaker
        self.far_until=0.0;self.far_rms=0.0;self.duck_gain=1.0   # E1
        self.duck_on=True;self.duck_target=DUCK_GAIN;self.duck_hold=DUCK_HOLD
        self.stats={'video_input':0,'video_key_input':0,'video_no_key':0,'video_queue_drop':0,'video_sent':0,'udp_errors':0,"sent_audio_packets":0,"received_audio_packets":0,"dropped_auth_packets":0,"concealed_frames":0,"dropped_capture_frames":0}

    def prepare(self,call,servers):
        if self.sock:
            self.stop()
        self.replies={};self.chosen=None;self.active=False
        self.call=call
        self.sock=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
        self.sock.bind(('0.0.0.0',0));self.sock.setblocking(False)
        self.candidates={}
        for server in servers[:16]:
            if not isinstance(server,dict): continue
            try:
                address=endpoint(server.get('rtpaddr') or server.get('rtp') or server.get('rtpAddress'))
                raw=dict(server)
                raw['rtpaddr']=server.get('rtpaddr') or server.get('rtp') or server.get('rtpAddress')
                raw['rtcpaddr']=server.get('rtcpaddr') or server.get('rtcp') or server.get('rtcpAddress')
                if not isinstance(raw['rtcpaddr'],str): continue
                self.candidates[address]=raw
            except (ValueError,OSError,socket.error):
                continue
        if not self.candidates:
            self.failed('no_supported_ipv4_relay');return
        self.diag_n=0;self.diag_probe=False;self.drop_hist={}
        self.dev_target_z90=DEVICE_TARGET_Z3;self.calm_since_z90=0
        try:   # what the call looks like (names and sizes only, no ids or keys)
            sess=call.get('session') or ''
            kinds=''.join(sorted(set(('d' if c.isdigit() else 'a' if c.isalpha() else 'x') for c in sess)))
            self.diag_line('call keys=%s session_len=%d session_chars=%s video=%s servers=%d srtpkey=%s' % (
                ','.join(sorted(call.keys())),len(sess),kinds,call.get('video'),len(servers),bool(call.get('srtp_key'))))
        except Exception as e:
            self.diag_line('call info error %s' % type(e).__name__)
        self.nonces={} if call.get('video') else None
        self.key_locked_z84=None
        self.use_key_z84(self.key_list_z84()[0])
        self.video_assembler=VideoAssembler(self.video_frame,self.request_keyframe,self.clock)
        self.video_queue=[];self.video_sequence=0;self.video_roc=0;self.next_video=0;self.last_pli=0;self.video_key_sent=False
        self.feedback=Feedback(call['local_uid'],call['peer_uid'])
        self.packet=init_packet(call['local_uid'],call['peer_uid'],call['id'],call['session'],call['role']=='caller')
        self.attempts=0;self.next_init=0;self.ready_at=None
        self.capture_buffer=b'';self.playback_buffer=b'';self.jitter={};self.expected=None;self.play_at=None
        self.rec_done_z9=False;self.rec_t0_z9=None;self.rec_z9_parts=None;self.rx_idx_z9=None   # Earlier
        self.rx_frames=0;self.rx_interval=0;self.last_rx=self.clock();self.last_stats=self.clock()
        self.sent_octets=0;self.next_ping=self.next_status=self.next_report=self.next_twcc=0
        self.sequence=(49152+struct.unpack('!H',os.urandom(2))[0]%4096) if call.get('video') else struct.unpack('!H',os.urandom(2))[0]
        self.roc=0;self.twseq=struct.unpack('!H',os.urandom(2))[0]
        self.timestamp=struct.unpack('!I',os.urandom(4))[0];self.control_sequence=0
        self.tick()

    def send(self,packet,address=None):
        if self.sock:
            try:
                self.sock.sendto(packet,address or self.chosen)
            except socket.error:
                self.stats['udp_errors']+=1
                return False
            return True

    def handle_udp(self):
        for _ in range(12):
            try:
                packet,address=self.sock.recvfrom(8192)
            except socket.error:
                break
            p2p=False
            if len(packet)>=9 and packet[0]==127 and packet[7] in (6,7) and struct.unpack_from('<I',packet,3)[0]==self.call['id']:
                # Some phones send direct audio even when sP2P is zero. Accept
                # no untrusted signalling here: SRTP authenticates the payload
                # against this call and the fixed expected peer SSRC below.
                parsed={'kind':4 if packet[7]==6 else 14,'payload':packet[9:]};p2p=True
            else:
                if address not in self.candidates:
                    continue
                try:
                    parsed=unwrap_relay(packet)
                except (ValueError,UnicodeError,struct.error):
                    continue
            kind=parsed['kind']
            if kind==2 and parsed.get('cmd') in (11,12) and parsed.get('result')==0:
                if parsed.get('call_id')!=self.call['id'] or not parsed.get('server_token'):
                    continue
                if address not in self.replies:
                    self.replies[address]=parsed['server_token']
                    if self.ready_at is None:
                        self.chosen=address;self.ready_at=self.clock()+0.6
                continue
            if self.chosen!=address and not p2p:
                continue
            if kind==4:
                rtp=parsed['payload'];plain=self.rx.unprotect(rtp)
                if plain is None and getattr(self.rx,'why','') in ('tag','short') and not self.key_locked_z84:
                    plain=self.plain_probe_z91(rtp)
                if plain is None and getattr(self.rx,'why','')=='tag':
                    plain=self.try_keys_z84(rtp)
                elif plain is not None and not self.key_locked_z84:
                    self.key_locked_z84=self.key_name_z84;self.diag_line('key: using %s' % self.key_name_z84)
                if plain is None:
                    self.stats['dropped_auth_packets']+=1
                    try:self.diag_drop(rtp,p2p)
                    except Exception:pass
                    continue
                now=self.clock();self.last_rx=now;self.rx_frames+=1;self.rx_interval+=1
                self.stats['received_audio_packets']+=1
                self.rx_meta_z9(rtp,self.rx.last_index,plain,now)
                self.feedback.received_rtp(rtp,self.rx.last_index,now)
                if self.expected is None:
                    self.expected=self.rx.last_index;self.play_at=now+PLAYOUT_DELAY_Z2
                if self.rx.last_index<self.expected and not self.jitter and self.expected-self.rx.last_index<3000:
                    # The other phone paused sending (silence) while the play-out clock ran on; follow its
                    # numbers again instead of dropping every later packet as "too old" (was: all concealed)
                    self.stats['resyncs']=self.stats.get('resyncs',0)+1
                    self.expected=self.rx.last_index;self.play_at=now+0.04
                if self.rx.last_index>=self.expected:
                    if len(self.jitter)>=64:
                        self.jitter.clear();self.expected=self.rx.last_index;self.play_at=now+PLAYOUT_DELAY_Z2
                    self.jitter[self.rx.last_index]=plain
                self.early(self.rx_frames)
                if not self.sock:
                    return
            elif kind==14 and self.call.get('video'):
                rtp=parsed['payload'];plain=self.vrx.unprotect(rtp)
                if plain is None:
                    self.stats['dropped_auth_packets']+=1;continue
                now=self.clock();self.feedback.transport_received(rtp,now)
                self.video_assembler.push(self.vrx.last_index,struct.unpack_from('!I',rtp,4)[0],rtp[1]&127,bool(rtp[1]&128),plain)
            elif kind in (5,7,15):
                self.feedback.received_rtcp(parsed['payload'],self.clock())
            elif kind==2 and parsed.get('cmd')==3 and self.active:
                data=parsed['payload']
                trace_relay({'event':'relay_peer_end','magic':parsed.get('magic'),'subcmd':parsed.get('subcmd'),'seq':parsed.get('seq'),
                             'uid_is_peer':parsed.get('uid')==self.call.get('peer_uid'),'uid_is_me':parsed.get('uid')==self.call.get('local_uid'),
                             'token_is_ours':parsed.get('token')==self.replies.get(self.chosen),'len':len(data),'kind':kind})
                if len(data)>=4 and struct.unpack_from('<I',data)[0]==self.call['id']:
                    self.peer_end()
                    return

    def start(self):
        if self.active:
            return
        if not self.chosen or self.chosen not in self.replies:
            raise RuntimeError('No negotiated media server')
        if self.call.get('plain_rtp'):self.enable_plain_z91('srtpMode 0 in the call set-up')
        try:
            self.codec=Opus(os.path.join(self.root,'libq10opus.so'))
            self.dsp=VoiceDSP(os.path.join(self.root,'libq10dsp.so'))
            self.duck_cfg_z()
            video=bool(self.call.get('video'))
            # Video calls play through the same direct device as voice calls: the video-chat route (audio manager type 4,
            # 16 kHz, no EQ) was much quieter on the loudspeaker
            self.playback=Audio(os.path.join(self.root,'libq10audio.so'),False,speaker=self.speaker_z19,video_fallback=video)
            self.capture=Audio(os.path.join(self.root,'libq10audio.so'),True,video=video)
        except Exception:
            self.close_audio()
            raise
        self.active=True;now=self.clock();self.last_rx=now
        self.next_ping=now;self.next_status=now;self.next_report=now+1;self.next_twcc=now+0.05
        self.send(control_header(32,self.call['local_uid'],self.replies[self.chosen],subcmd=8,magic=1)+struct.pack('<II',4,0))
        for address,token in self.replies.items():
            if address!=self.chosen:
                self.send(control_header(3,self.call['local_uid'],token)+struct.pack('<I',self.call['id']),address)

    def audio_tick(self,now):
        for _ in range(8):
            data=self.capture.read()
            if isinstance(data,bytes) and data:
                self.capture_buffer+=data
            elif data in (0,-11) or data==b'':
                break
            else:
                self.failed('microphone_io_error_%d' % data);return
        # Keep normal scheduler bursts (up to 120 ms) intact; discard only
        # genuinely stale speech. Each 640-byte unit is one 20-ms Opus frame.
        if len(self.capture_buffer)>640*6:
            dropped=(len(self.capture_buffer)//640-6)*640
            self.capture_buffer=self.capture_buffer[dropped:]
            self.stats['dropped_capture_frames']+=dropped//640
            self.timestamp=(self.timestamp+(dropped//640)*320)&0xffffffff
        for _ in range(min(3,len(self.capture_buffer)//640)):
            frame=self.capture_buffer[:640];self.capture_buffer=self.capture_buffer[640:]
            if PEAK_Z3 and self.sequence%5==0:self.peak_z3('peak_mic',frame)
            self.rec_z9(b'M',frame,now)
            mic_rms=self.rms_z(frame) if self.speaker_z19 else 0.0   # E1
            frame=self.dsp.capture(frame)
            frame=self.duck_z(frame,mic_rms,now)   # E1
            if self.muted:frame=b'\x00'*640
            self.rec_z9(b'S',frame,now)
            opus=self.codec.encode(frame)
            self.rec_z9(b'E',opus,now)
            header=audio_header(self.sequence,self.timestamp,self.call['local_uid'],self.twseq)
            packet=self.tx.protect(header,opus,self.roc)
            self.twseq=(self.twseq+1)&65535
            if not getattr(self,'tx_logged_z90',False):
                self.tx_logged_z90=True
                self.diag_line('tx first len=%d opus=%d hdr=%s' % (len(packet),len(opus),''.join('%02x' % b for b in bytearray(packet[:20]))))
            self.send(wrap_audio(packet,self.replies[self.chosen]))
            self.stats['sent_audio_packets']+=1;self.sent_octets+=len(opus)
            self.sequence=(self.sequence+1)&65535
            if self.sequence==0:self.roc+=1
            self.timestamp=(self.timestamp+320)&0xffffffff
        if self.play_at is not None and now-self.play_at>CATCHUP_AFTER_Z2:
            # A delayed process must catch up to current speech, not play an
            # ever-growing tail of old packets after a scheduling pause.
            # Only after a long pause (was 0.12 s); keep 5 frames (was 3).
            self.stats['catchups']=self.stats.get('catchups',0)+1
            self.expected=max(self.expected,self.rx.highest-5)
            self.jitter=dict((index,value) for index,value in self.jitter.items() if index>=self.expected)
            self.play_at=now-0.04
            self.join_z46=True
        # Too much waiting speech (more than 12 frames = 240 ms behind) -> jump to 6 frames behind once
        if self.expected is not None and self.rx.highest-self.expected>12:
            self.stats['catchups']=self.stats.get('catchups',0)+1
            self.expected=self.rx.highest-6
            self.jitter=dict((index,value) for index,value in self.jitter.items() if index>=self.expected)
            self.join_z46=True
        for _ in range(6):   # Was 3
            if self.play_at is None or now<self.play_at:
                break
            packet=self.jitter.pop(self.expected,None)
            if packet is None and self.rx.highest<self.expected:
                # Nothing newer has arrived (the other phone is silent or late): fill this 20 ms but keep
                # waiting for the same number; short gaps get Opus concealment, longer ones plain silence
                self.stats['waits']=self.stats.get('waits',0)+1
                self.wait_run_z3=getattr(self,'wait_run_z3',0)+1
                if self.wait_run_z3==4:self.join_z46=True   # fade into the silence instead of a hard cut
                self.playback_buffer+=self.pj_z46(self.codec.decode(None) if self.wait_run_z3<=3 else b'\x00'*640)
                self.play_at+=0.02
                continue
            if getattr(self,'wait_run_z3',0)>3:self.join_z46=True   # fade back in after inserted silence
            self.wait_run_z3=0
            if packet is None:
                self.stats['concealed_frames']+=1
            try:
                if packet is None and self.expected+1 in self.jitter:
                    self.playback_buffer+=self.pj_z46(self.codec.decode(self.jitter[self.expected+1],recover_previous=True))
                else:
                    self.playback_buffer+=self.pj_z46(self.codec.decode(packet))
            except (RuntimeError,ValueError):
                self.playback_buffer+=self.pj_z46(self.codec.decode(None))
            self.expected+=1;self.play_at+=0.02
            if PEAK_Z3 and self.expected%5==0:self.peak_z3('peak_play',self.playback_buffer[-640:])
            # E2: at 48 kHz (loudspeaker) the device itself holds 160 ms, so a 240 ms limit left 80 ms for network
            # bursts and every burst cut speech ("Hello" -> "He o": trimmed_frames 5 -> 780 within 35 s). Allow 480 ms there.
            hi,lo=(12,8) if (self.playback and self.playback.rate()!=48000) else (24,14)
            n_z=len(self.playback_buffer)//640
            if n_z>self.stats.get('buffer_max',0):self.stats['buffer_max']=n_z
            if len(self.playback_buffer)>640*hi:   # Was 6 -> 4 (cut speech every short pause)
                self.stats['trimmed_frames']=self.stats.get('trimmed_frames',0)+(len(self.playback_buffer)//640-lo)
                self.stats['trim_events']=self.stats.get('trim_events',0)+1
                self.playback_buffer=self.playback_buffer[-640*lo:]
                self.playback_buffer=self.pj_z46(self.playback_buffer,getattr(self,'last_w_z46',0),True)
        if self.playback_buffer:
            # Keep the speaker buffer shallow (about 60 ms) so the echo canceller stays in step;
            # the larger device buffer only absorbs pauses
            room=3840
            q=self.playback.queued()
            if q is not None and self.playback.rate()==48000:q=None   # No 60 ms cap at 48 kHz (the device starts after 160 ms)
            if q is not None:
                room=max(0,getattr(self,'dev_target_z90',DEVICE_TARGET_Z3)-q)
                if q>getattr(self,'queued_max_z3',0):self.queued_max_z3=q
            written=self.playback.write(self.playback_buffer[:min(3840,room)]) if room>=640 else 0
            if written>0:
                self.rec_z9(b'W',self.playback_buffer[:written],now)
                self.dsp.playback(self.playback_buffer[:written])
                if written>=2:self.last_w_z46=struct.unpack('<h',self.playback_buffer[written-2:written])[0]
                self.far_note_z(self.playback_buffer[:written],now)
                self.playback_buffer=self.playback_buffer[written:]
            elif written not in (0,-11):
                self.failed('speaker_io_error_%d' % written)

    def pj_z46(self,pcm,prev=None,force=False):
        # The speaker stream jumps at a catch-up, a trim and the start/end of inserted silence, which is heard as a
        # click. Ramp the first 5 ms of the new audio from the last sample instead.
        if not (force or getattr(self,'join_z46',False)) or len(pcm)<2*JOIN_Z46:return pcm
        self.join_z46=False
        try:
            if prev is None:
                prev=struct.unpack('<h',self.playback_buffer[-2:])[0] if len(self.playback_buffer)>=2 else getattr(self,'last_w_z46',0)
            a=array.array('h');a.frombytes(pcm[:2*JOIN_Z46])
            for i in range(JOIN_Z46):
                w=(i+1)/float(JOIN_Z46+1)
                a[i]=int(prev*(1.0-w)+a[i]*w)
            self.stats['joins_z46']=self.stats.get('joins_z46',0)+1
            return a.tobytes()+pcm[2*JOIN_Z46:]
        except Exception:
            return pcm

    def duck_cfg_z(self):
        # E1: read the optional override once per call
        self.far_until=0.0;self.far_rms=0.0;self.duck_gain=1.0
        self.duck_on=True;self.duck_target=DUCK_GAIN;self.duck_hold=DUCK_HOLD
        try:
            with open('/accounts/1000/shared/documents/zalo10/echo_duck.txt') as f:
                v=f.read().split()
            if v and v[0]=='off':self.duck_on=False
            elif len(v)>=1:
                self.duck_target=max(0.0,min(1.0,float(v[0])))
                if len(v)>=2:self.duck_hold=max(0.0,min(2.0,float(v[1])/1000.0))
        except Exception:
            pass

    def rms_z(self,pcm):
        # E1: RMS of 16-bit mono PCM (0 for empty/odd input)
        try:
            pcm=pcm[:len(pcm)//2*2]
            if not pcm:return 0.0
            if audioop:return float(audioop.rms(pcm,2))
            a=array.array('h');a.frombytes(pcm[::1])
            a=a[::4]   # every 4th sample is enough for a level
            if not len(a):return 0.0
            return (sum(x*x for x in a)/float(len(a)))**0.5
        except Exception:
            return 0.0

    def far_note_z(self,pcm,now):
        # E1: what was just handed to the loudspeaker; keeps the microphone attenuated while it can still be heard
        if not self.speaker_z19 or not self.duck_on:return
        level=self.rms_z(pcm)
        if level>=DUCK_FAR_RMS:
            self.far_until=now+self.duck_hold
            self.far_rms=max(level,self.far_rms*0.9)
        else:
            self.far_rms*=0.97

    def duck_z(self,frame,mic_rms,now):
        # E1: attenuate one 20 ms microphone frame while the other side is audible on the loudspeaker
        if not self.speaker_z19 or not self.duck_on:
            self.duck_gain=1.0;return frame
        target=1.0
        if now<self.far_until:
            talking=mic_rms>=DUCK_TALK_MIN and mic_rms>self.far_rms*DUCK_DOUBLETALK
            target=0.6 if talking else self.duck_target
        # fast attack (echo must not get through), slower release (no pumping)
        self.duck_gain+=(target-self.duck_gain)*(0.5 if target<self.duck_gain else 0.3)
        if self.duck_gain>=0.98:
            self.duck_gain=1.0;return frame
        try:
            g=self.duck_gain
            self.stats['duck_frames']=self.stats.get('duck_frames',0)+1
            if audioop:return audioop.mul(frame,2,g)
            a=array.array('h');a.frombytes(frame)
            for i in range(len(a)):a[i]=int(a[i]*g)
            return a.tobytes()
        except Exception:
            return frame

    def peak_z3(self,key,pcm):
        # Loudest sample of a 20 ms frame (32767 = clipping), every 5th frame
        try:
            a=array.array('h');a.frombytes(pcm[:640])
            m=max(max(a),-min(a)) if len(a) else 0
            if m>=32700:self.stats['clip_'+key]=self.stats.get('clip_'+key,0)+1   # Frames at full scale
            if m>self.stats.get(key,0):self.stats[key]=m
        except Exception:
            pass

    def rx_meta_z9(self,rtp,index,payload,now):
        # How the other phone stamps its packets (RTP clock step per 20 ms) and what Opus mode it sends (counts only)
        try:
            ts=struct.unpack_from('!I',rtp,4)[0]
            if getattr(self,'rx_idx_z9',None) is not None and index==self.rx_idx_z9+1:
                step=(ts-self.rx_ts_z9)&0xffffffff
                c=self.stats.setdefault('ts_steps_z9',{})
                if step in c or len(c)<16:c[step]=c.get(step,0)+1
            self.rx_ts_z9=ts;self.rx_idx_z9=index
            if payload:
                self.stats['toc_z9']=payload[0]
                self.stats['rx_bytes_z9']=self.stats.get('rx_bytes_z9',0)+len(payload)
                self.stats['pt_z9']=rtp[1]&127
            self.rec_z9(b'R',struct.pack('<II',index&0xffffffff,ts)+payload,now)
        except Exception:
            pass

    def rec_z9(self,tag,data,now):
        # Earlier test build only: the first REC_SECONDS_Z9 s of the call (microphone, sent and received audio) for analysis
        if not REC_ENABLED_Z9:return
        try:
            if getattr(self,'rec_done_z9',False):return
            t0=getattr(self,'rec_t0_z9',None)
            if t0 is None:
                self.rec_t0_z9=t0=now;self.rec_z9_parts=[b'Z9REC1']
            if now-t0>REC_SECONDS_Z9:
                self.rec_flush_z9();return
            self.rec_z9_parts.append(tag+struct.pack('<IH',int((now-t0)*1000),len(data))+data)
        except Exception:
            pass

    def rec_flush_z9(self):
        try:
            if getattr(self,'rec_done_z9',False) or not getattr(self,'rec_z9_parts',None):return
            self.rec_done_z9=True
            d=STATS_DIR_Z2
            if not os.path.isdir(d):os.makedirs(d)
            with open(os.path.join(d,'z9_ghiam.bin'),'wb') as f:f.write(b''.join(self.rec_z9_parts))
            self.rec_z9_parts=None
        except Exception:
            pass

    def log_stats_z2(self,now,final=False):
        try:
            if not final and now-getattr(self,'stats_at_z2',0)<5:return
            self.stats_at_z2=now
            st=self.stats
            line='%s %s video=%d rx=%d concealed=%d waits=%d resyncs=%d catchups=%d trimmed=%d cap_drop=%d auth_drop=%d udp_err=%d play_xrun=%s cap_xrun=%s jitter=%d dev_max=%d peak_play=%d peak_mic=%d clip_play=%d clip_mic=%d ts_step=%s pt=%s toc=%s rx_avg_bytes=%s mic_type=%s mic_fix=%s spk=%s/%s/fell%s tick_max_ms=%d trim_ev=%d buf_max=%d duck=%d devt=%d slow=%s drops=%s rtp=%s engine=%s\n' % (
                time.strftime('%d/%m %H:%M:%S'),'end' if final else 'call',int(bool(self.call and self.call.get('video'))),
                st['received_audio_packets'],st['concealed_frames'],st.get('waits',0),st.get('resyncs',0),st.get('catchups',0),st.get('trimmed_frames',0),
                st['dropped_capture_frames'],st['dropped_auth_packets'],st['udp_errors'],
                self.playback.xruns() if self.playback else '-',self.capture.xruns() if self.capture else '-',
                len(getattr(self,'jitter',{})),getattr(self,'queued_max_z3',0),
                st.get('peak_play',0),st.get('peak_mic',0),st.get('clip_peak_play',0),st.get('clip_peak_mic',0),
                ','.join('%d:%d'%kv for kv in sorted(st.get('ts_steps_z9',{}).items(),key=lambda kv:-kv[1])[:3]) or '-',
                st.get('pt_z9','-'),st.get('toc_z9','-'),
                st.get('rx_bytes_z9',0)//max(1,st['received_audio_packets']),
                getattr(self.capture,'audio_type','-') if self.capture else '-',
                ('%d/%d'%(self.capture.diag(4),self.capture.diag(5))) if self.capture else '-',
                getattr(self.playback,'audio_type','-') if self.playback else '-',self.playback.rate() if self.playback else '-',self.playback.diag(3) if self.playback else '-',
                int(getattr(self,'tick_max_z2',0)*1000),st.get('trim_events',0),st.get('buffer_max',0),st.get('duck_frames',0),
                getattr(self,'dev_target_z90',DEVICE_TARGET_Z3)*1000//32000,
                ','.join('%s:%d/%d' % (k,v[0],int(v[1]*1000)) for k,v in sorted(self.prof.items())) or '-',
                ','.join('%s=%d' % kv for kv in sorted(getattr(self,'drop_hist',{}).items())) or '-',
                'plain' if getattr(self,'plain_z91',False) else 'srtp',self.root)
            self.prof={}
            self.tick_max_z2=0;self.queued_max_z3=0;st['peak_play']=0;st['peak_mic']=0;st['buffer_max']=0
            d=STATS_DIR_Z2
            if not os.path.isdir(d):os.makedirs(d)
            p=os.path.join(d,'zaloone_call.log')
            if os.path.exists(p) and os.path.getsize(p)>200000:os.rename(p,p+'.old')
            with open(p,'a') as f:f.write(line)
        except Exception:
            pass

    def tick(self):
        if not self.sock or not self.call:
            return
        now=self.clock()
        if self.active:
            gap=now-getattr(self,'tick_last_z2',now);self.tick_last_z2=now
            if gap>getattr(self,'tick_max_z2',0):self.tick_max_z2=gap
            # Z90: the speaker queue is kept near 60 ms so the echo canceller stays in step, so any loop stall longer
            # than that empties it ("Auto-filling the buffer"). After a stall the target grows by 20 ms (up to 180 ms);
            # after 15 quiet seconds it shrinks back by 20 ms. Calls without stalls keep the 60 ms target.
            if gap>0.045:
                self.calm_since_z90=now
                if self.dev_target_z90<DEVICE_TARGET_MAX_Z90:self.dev_target_z90+=640
            elif now-self.calm_since_z90>15 and self.dev_target_z90>DEVICE_TARGET_Z3:
                self.dev_target_z90-=640;self.calm_since_z90=now
            self.log_stats_z2(now)
        if self.ready_at is None and now>=self.next_init:
            # A locked handset can take several seconds to resume its Wi-Fi route.
            # Keep callee setup inside the 20-second answer deadline.
            limit=12 if self.call['role']=='callee' else 3
            if self.attempts>=limit:
                self.failed('relay_init_timeout');return
            for address in self.candidates:
                self.send(self.packet,address)
            self.attempts+=1;self.next_init=now+1
        if self.ready_at is not None and now>=self.ready_at:
            self.ready_at=float('inf')
            self.ready(self.candidates[self.chosen])
        if not self.active:
            return
        token=self.replies[self.chosen];uid=self.call['local_uid']
        if now>=self.next_ping:
            self.send(control_header(2,uid,token,subcmd=1,magic=1)+u16string(self.call['session']))
            self.next_ping=now+6
        if now>=self.next_status:
            self.control_sequence=(self.control_sequence+1)&0xffffffff
            self.send(control_header(32,uid,token,seq=self.control_sequence,subcmd=10,magic=1)+struct.pack('<6I',20,0,1,1,self.rx_interval,0))
            self.rx_interval=0;self.next_status=now+1
        if now>=self.next_twcc:
            packet=self.feedback.twcc()
            if packet:self.send(struct.pack('<BI',5,token)+packet)
            self.next_twcc=now+0.05
        if now>=self.next_report:
            packet=self.feedback.report(now,self.timestamp,self.stats['sent_audio_packets'],self.sent_octets)
            self.send(struct.pack('<BI',5,token)+packet);self.next_report=now+1
        if now-self.last_rx>20:
            self.failed('peer_audio_timeout');return
        t0=time.time()
        self.audio_tick(now)
        self.note_slow_z90('audio_tick',t0)
        if self.sock and self.call and self.call.get('video'):
            t0=time.time()
            self.video_tick(now)
            self.note_slow_z90('video_tick',t0)

    def note_slow_z90(self,name,t0):
        # Keeps the count and the worst time of engine sections that took 30 ms or more (shown as slow= in the call log)
        dt=time.time()-t0
        if dt<0.03:return
        e=self.prof.get(name)
        if e is None:self.prof[name]=[1,dt]
        else:
            e[0]+=1
            if dt>e[1]:e[1]=dt

    def request_keyframe(self):
        now=self.clock()
        if not self.chosen or now-self.last_pli<1:return
        self.last_pli=now
        pli=struct.pack('!BBHII',0x81,206,2,self.call['local_uid'],self.call['peer_uid'])
        self.send(struct.pack('<BI',15,self.replies[self.chosen])+pli)

    def send_video_frame(self,key,data):
        if not self.active or not self.call.get('video'):return
        self.stats['video_input']+=1
        if key:self.stats['video_key_input']+=1
        if not key and not self.video_key_sent:
            self.stats['video_no_key']+=1;return
        if key and len(self.video_queue)>40:
            self.video_queue=[]
        if len(self.video_queue)>40:
            self.stats['video_queue_drop']+=1;return
        chunks=packetize(data)
        if len(chunks)>80:return
        if key:self.video_key_sent=True
        timestamp=int(self.clock()*90000)&0xffffffff
        self.video_queue.extend((part,timestamp,key,i==len(chunks)-1) for i,part in enumerate(chunks))

    def video_tick(self,now):
        self.video_assembler.flush()
        if not self.video_assembler.started:self.request_keyframe()
        # Service speech first and send at most three video packets per tick.
        for _ in range(3 if now>=self.next_video else 0):
            if not self.video_queue:break
            part,timestamp,key,marker=self.video_queue.pop(0)
            header=audio_header(self.video_sequence,timestamp,self.call['local_uid'],self.twseq,marker,98 if key else 97)
            try:packet=self.vtx.protect(header,part,self.video_roc)
            except ValueError:
                self.failed('media_nonce_limit');return
            if self.send(struct.pack('<BI',13,self.replies[self.chosen])+packet):self.stats['video_sent']+=1
            self.video_sequence=(self.video_sequence+1)&65535
            if not self.video_sequence:self.video_roc+=1
            self.twseq=(self.twseq+1)&65535;self.next_video=now+.012

    def tx_avg_z90(self):
        # What we send: average Opus payload bytes per packet (0 would mean empty packets)
        n=self.stats.get('sent_audio_packets',0)
        return '%d/%d' % (self.sent_octets//max(1,n),n)

    def diag_line(self,text):
        try:
            d='/accounts/1000/shared/documents/zalo10/log'
            if not os.path.isdir(d):os.makedirs(d)
            p=os.path.join(d,'zalo_diag.txt')
            if os.path.exists(p) and os.stat(p).st_size>200000:os.rename(p,p+'.old')
            with open(p,'a') as f:f.write(time.strftime('%d/%m %H:%M:%S ')+text+'\n')
        except (OSError,IOError):pass

    def diag_drop(self,rtp,p2p):
        # Why audio packets are refused (first 10 of each call), and one probe of other key forms when the tag fails
        self.diag_n=getattr(self,'diag_n',0)+1
        # Z90: count every refusal by reason and size class, so a call that drops everything says why
        # (before this only the first 10 packets of a call were looked at).
        why=getattr(self.rx,'why','?')
        hist=self.drop_hist
        key='%s/len%s' % (why,'<=20' if len(rtp)<=20 else '<=60' if len(rtp)<=60 else '>60')
        hist[key]=hist.get(key,0)+1
        if self.diag_n>10:
            if self.diag_n in (25,100) or self.diag_n%400==0:
                seen=getattr(self.rx,'seen',(0,0,len(rtp),0))
                self.diag_line('drop %d why=%s len=%d pt=%d seq=%d hex=%s hist=%s tx_avg=%s' % (
                    self.diag_n,why,seen[2],seen[1],seen[3],''.join('%02x' % b for b in bytearray(rtp[:24])),
                    ' '.join('%s=%d' % kv for kv in sorted(hist.items())),self.tx_avg_z90()))
            return
        seen=getattr(self.rx,'seen',(0,0,len(rtp),0))
        if why!='tag':self.diag_line('drop %d hex=%s' % (self.diag_n,''.join('%02x' % b for b in bytearray(rtp[:32]))))
        self.diag_line('drop %d why=%s len=%d ssrc=%08x want=%08x pt=%d seq=%d p2p=%d first_bytes=%s' % (
            self.diag_n,getattr(self.rx,'why','?'),seen[2],seen[0]&0xffffffff,self.rx.ssrc&0xffffffff,seen[1],seen[3],int(bool(p2p)),
            ' '.join('%02x' % b for b in bytearray(rtp[:2]))))
        if getattr(self.rx,'why','')!='tag' or self.diag_probe:return
        self.diag_probe=True
        sess=self.call.get('session') or ''
        cands=[]
        try:cands.append(('first30',sess.encode('utf-8')[:30]))
        except Exception:pass
        try:cands.append(('last30',sess.encode('utf-8')[-30:]))
        except Exception:pass
        try:
            import base64
            b=base64.b64decode(sess.encode('ascii'))
            if len(b)>=30:cands.append(('b64first30',b[:30]))
        except Exception:pass
        tried=[]
        for name,m in cands:
            for sname,ssrc in (('peer',self.call['peer_uid']),('seen',seen[0]),('local',self.call['local_uid'])):
                try:ok=SRTP(m,ssrc,payload_types=(112,113)).unprotect(rtp) is not None
                except Exception:ok='err'
                tried.append('%s/%s=%s' % (name,sname,ok))
        self.diag_line('probe '+' '.join(tried))

    def key_list_z84(self):
        # Candidate voice keys, newest kind first: the separate srtpKey (when Zalo sent one), then the session id
        out=[]
        k=self.call.get('srtp_key')
        if isinstance(k,str) and len(k.encode('utf-8'))>=30:out.append(('srtpKey',k.encode('utf-8')[:30]))
        out.append(('session',self.call['session'].encode('utf-8')[:30]))
        # Z90: other forms of the session id; used only after the tag failed, and only kept if a packet authenticates
        try:
            sess=self.call['session'].encode('utf-8')
            if len(sess)>30:out.append(('session_last30',sess[-30:]))
            import base64
            b=base64.b64decode(sess)
            if len(b)>=30:out.append(('session_b64',b[:30]))
        except Exception:pass
        return out

    def use_key_z84(self,named):
        name,master=named
        call=self.call
        self.key_name_z84=name
        if getattr(self,'plain_z91',False):
            self.tx,self.rx=PlainRTP(call['local_uid']),PlainRTP(call['peer_uid'],payload_types=(112,113))
            self.vtx,self.vrx=PlainRTP(call['local_uid'],payload_types=(97,98),stream='video'),PlainRTP(call['peer_uid'],payload_types=(97,98))
            return
        self.tx,self.rx=SRTP(master,call['local_uid'],nonce_guard=self.nonces),SRTP(master,call['peer_uid'],payload_types=(112,113))
        self.vtx=SRTP(master,call['local_uid'],payload_types=(97,98),nonce_guard=self.nonces,stream='video')
        self.vrx=SRTP(master,call['peer_uid'],payload_types=(97,98))

    def try_keys_z84(self,rtp):
        # The packet failed with the current key: does another candidate open it? Then use that key both ways.
        if self.key_locked_z84 or getattr(self,'plain_z91',False):return None
        for named in self.key_list_z84():
            if named[0]==self.key_name_z84:continue
            probe=SRTP(named[1],self.call['peer_uid'],payload_types=(112,113))
            plain=probe.unprotect(rtp)
            if plain is not None:
                self.use_key_z84(named);self.rx=probe;self.key_locked_z84=named[0]
                self.diag_line('key: using %s (the other side authenticated with it)' % named[0])
                return plain
        return None

    def enable_plain_z91(self,how):
        # Z91: the other side sends plain RTP (srtpMode 0 in its answer): no SRTP either way, for audio and video
        if getattr(self,'plain_z91',False):return
        self.plain_z91=True;self.key_locked_z84='plain'
        self.use_key_z84(self.key_list_z84()[0])
        self.diag_line('rtp: plain, no SRTP (%s)' % how)

    def plain_probe_z91(self,rtp):
        # Safety net when the signalling did not say so: SRTP payloads look random, so a stream whose first payload byte
        # (the Opus TOC) never changes over 6 consecutive packets of the right SSRC is plain RTP.
        if getattr(self,'plain_z91',False) or self.key_locked_z84:return None
        try:seq,ssrc,off=parse_rtp(rtp)
        except (ValueError,struct.error):return None
        if ssrc!=self.call['peer_uid'] or (rtp[1]&127)!=112 or len(rtp)<=off or rtp[0]&16:
            self.plain_run_z91=None;return None
        st=getattr(self,'plain_run_z91',None)
        if st and seq==((st[1]+1)&65535) and rtp[off]==st[2]:
            st[0]+=1;st[1]=seq
            if st[0]>=6:
                self.enable_plain_z91('detected from the packets')
                return self.rx.unprotect(rtp)
        else:
            self.plain_run_z91=[1,seq,rtp[off]]
        return None

    def set_speaker_z19(self,on):
        # Switch the call between earpiece and loudspeaker; returns the state really in use
        on=bool(on)
        if on==self.speaker_z19:return on
        if not self.active or not self.playback or not self.call:
            self.speaker_z19=on;return on
        video=bool(self.call.get('video'))
        path=os.path.join(self.root,'libq10audio.so')
        self.playback.close();self.playback=None
        try:
            self.playback=Audio(path,False,speaker=on,video_fallback=video);self.speaker_z19=on
        except Exception:
            self.playback=Audio(path,False,speaker=self.speaker_z19,video_fallback=video)
        self.stats['speaker_switch']=self.stats.get('speaker_switch',0)+1
        return self.speaker_z19

    def close_audio(self):
        for name in ('capture','playback','codec','dsp'):
            value=getattr(self,name,None)
            if value:
                value.close();setattr(self,name,None)

    def stop(self):
        if self.active and self.call:self.log_stats_z2(self.clock(),True)
        self.rec_flush_z9()
        self.active=False;self.close_audio()
        if self.sock:
            sock,call,replies,chosen=self.sock,self.call,dict(self.replies),self.chosen
            self.sock=None
            def linger():   # end packet 3 times (one can get lost), then listen 3 s and trace what the relay answers
                try:
                    for n in range(3):
                        if call:
                            for address,token in replies.items():
                                try:sock.sendto(control_header(3,call['local_uid'],token)+struct.pack('<I',call['id']),address)
                                except socket.error:pass
                        time.sleep(0.05)
                    trace_relay({'event':'relay_end_sent','times':3,'servers':len(replies)})
                    sock.settimeout(0.3);t0=time.time();seen=0
                    while time.time()-t0<3.0 and seen<20:
                        try:pkt,addr=sock.recvfrom(8192)
                        except socket.timeout:continue
                        except socket.error:break
                        if not pkt or pkt[0] not in (1,2):continue
                        try:p=unwrap_relay(pkt)
                        except Exception:continue
                        seen+=1
                        trace_relay({'event':'relay_after_end','kind':p.get('kind'),'cmd':p.get('cmd'),'subcmd':p.get('subcmd'),'magic':p.get('magic'),
                                     'from_chosen':addr==chosen,'len':len(p.get('payload') or b'')})
                finally:
                    try:sock.close()
                    except Exception:pass
            import threading
            t=threading.Thread(target=linger);t.daemon=True;t.start()
        self.call=None
