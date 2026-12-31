"""Z30-Z32: Zalo group functions (create, info, members, add, remove, rename, disperse, link, polls) from this phone (Python 3.2 on rooted BB10, used by phone_engine).

The request is the one Zalo Web makes (POST <group service>/api/group/create/v2, params AES-CBC encrypted with
the session key), sent with the session the Zalo app already saved (settings .conf: secretKey, imei, userAgent,
cookies, groupUrl). TLS always verifies the server certificate and host name against the bundled CA file.
Nothing is logged: no names, ids, keys or cookies.
"""
import json,os,socket,time,base64
HTTPS_OUTMAX=262144   # Z58: raised while the whole friend list is read
try:
    from urllib.parse import quote as _quote
except ImportError:
    from urllib import quote as _quote

API_VERSION=671;API_TYPE=30
DEFAULT_GROUP_URL='https://tt-group-wpa.chat.zalo.me'

# ---------------------------------------------------------------- settings (QSettings INI, Qt 4)
def _ini_value(raw):
    """One value as Qt 4 QSettings wrote it: quoted parts, backslash escapes, top-level commas = list."""
    out=[];cur=[];quoted=False;i=0;n=len(raw);any_part=False
    while i<n:
        ch=raw[i]
        if ch=='"':
            quoted=not quoted;any_part=True;i+=1;continue
        if ch=='\\' and i+1<n:
            c=raw[i+1];i+=2
            m={'a':'\a','b':'\b','f':'\f','n':'\n','r':'\r','t':'\t','v':'\v','"':'"','\\':'\\',"'":"'",'?':'?',';':';',',':','}
            if c in m:cur.append(m[c]);continue
            if c=='x':
                j=i
                while j<n and j-i<4 and raw[j] in '0123456789abcdefABCDEF':j+=1
                if j>i:cur.append(chr(int(raw[i:j],16)));i=j
                continue
            if c in '01234567':
                j=i-1
                while j<n and j-(i-1)<3 and raw[j] in '01234567':j+=1
                cur.append(chr(int(raw[i-1:j],8)));i=j;continue
            cur.append(c);continue
        if ch==',' and not quoted:
            out.append(''.join(cur).strip() if not any_part else ''.join(cur));cur=[];any_part=False;i+=1;continue
        if not quoted and ch in ' \t' and not cur:
            i+=1;continue
        cur.append(ch);i+=1
    last=''.join(cur)
    if not any_part:last=last.rstrip()
    if out:out.append(last);return out
    if last.startswith('@@'):last=last[1:]
    return last

def read_settings(path):
    vals={};section='General'
    with open(path,'rb') as f:text=f.read().decode('utf-8','replace')
    for line in text.splitlines():
        s=line.strip()
        if not s or s.startswith(';'):continue
        if s.startswith('[') and s.endswith(']'):section=s[1:-1];continue
        if '=' not in s:continue
        k,v=s.split('=',1)
        if section=='General':vals[k.strip()]=_ini_value(v.strip())
    return vals

# ---------------------------------------------------------------- AES-CBC (pure Python, zero IV, PKCS#7)
_SBOX=[0]*256;_INV=[0]*256
def _init_sbox():
    p=q=1
    while True:
        p=p^((p<<1)&0xff)^(0x1b if p&0x80 else 0)
        q^=q<<1;q^=q<<2;q^=q<<4;q&=0xff
        if q&0x80:q^=0x09
        x=q^((q<<1|q>>7)&0xff)^((q<<2|q>>6)&0xff)^((q<<3|q>>5)&0xff)^((q<<4|q>>4)&0xff)^0x63
        _SBOX[p]=x;_INV[x]=p
        if p==1:break
    _SBOX[0]=0x63;_INV[0x63]=0
_init_sbox()
def _xt(a):return ((a<<1)^0x1b)&0xff if a&0x80 else a<<1
def _mul(a,b):
    r=0
    while b:
        if b&1:r^=a
        a=_xt(a);b>>=1
    return r
_M2=[_mul(i,2) for i in range(256)];_M3=[_mul(i,3) for i in range(256)]
_M9=[_mul(i,9) for i in range(256)];_M11=[_mul(i,11) for i in range(256)]
_M13=[_mul(i,13) for i in range(256)];_M14=[_mul(i,14) for i in range(256)]

def _expand(key):
    nk=len(key)//4;nr=nk+6;w=[list(key[4*i:4*i+4]) for i in range(nk)];rc=1
    for i in range(nk,4*(nr+1)):
        t=list(w[i-1])
        if i%nk==0:
            t=t[1:]+t[:1];t=[_SBOX[b] for b in t];t[0]^=rc;rc=_xt(rc)
        elif nk>6 and i%nk==4:t=[_SBOX[b] for b in t]
        w.append([w[i-nk][j]^t[j] for j in range(4)])
    return [sum(w[4*r:4*r+4],[]) for r in range(nr+1)],nr

def _enc_block(s,rk,nr):
    s=[s[i]^rk[0][i] for i in range(16)]
    for r in range(1,nr+1):
        s=[_SBOX[b] for b in s]
        s=[s[0],s[5],s[10],s[15],s[4],s[9],s[14],s[3],s[8],s[13],s[2],s[7],s[12],s[1],s[6],s[11]]
        if r<nr:
            t=[]
            for c in range(4):
                a0,a1,a2,a3=s[4*c:4*c+4]
                t+= [_M2[a0]^_M3[a1]^a2^a3,a0^_M2[a1]^_M3[a2]^a3,a0^a1^_M2[a2]^_M3[a3],_M3[a0]^a1^a2^_M2[a3]]
            s=t
        s=[s[i]^rk[r][i] for i in range(16)]
    return s

def _dec_block(s,rk,nr):
    s=[s[i]^rk[nr][i] for i in range(16)]
    for r in range(nr-1,-1,-1):
        s=[s[0],s[13],s[10],s[7],s[4],s[1],s[14],s[11],s[8],s[5],s[2],s[15],s[12],s[9],s[6],s[3]]
        s=[_INV[b] for b in s]
        s=[s[i]^rk[r][i] for i in range(16)]
        if r>0:
            t=[]
            for c in range(4):
                a0,a1,a2,a3=s[4*c:4*c+4]
                t+=[_M14[a0]^_M11[a1]^_M13[a2]^_M9[a3],_M9[a0]^_M14[a1]^_M11[a2]^_M13[a3],
                    _M13[a0]^_M9[a1]^_M14[a2]^_M11[a3],_M11[a0]^_M13[a1]^_M9[a2]^_M14[a3]]
            s=t
    return s

def session_key(secret):
    k=base64.b64decode(secret.encode('ascii'))
    for size in (16,24,32):
        if len(k)<=size:return (k+b'\0'*size)[:size]
    return k[:32]

def aes_encrypt_b64(key,text):
    data=text.encode('utf-8');pad=16-len(data)%16;data+=bytes([pad])*pad
    rk,nr=_expand(key);prev=[0]*16;out=bytearray()
    for i in range(0,len(data),16):
        blk=_enc_block([data[i+j]^prev[j] for j in range(16)],rk,nr);out+=bytes(blk);prev=blk
    return base64.b64encode(bytes(out)).decode('ascii')

def aes_decrypt_b64(key,b64):
    raw=base64.b64decode(b64.encode('ascii'));rk,nr=_expand(key);prev=[0]*16;out=bytearray()
    for i in range(0,len(raw)-len(raw)%16,16):
        c=list(raw[i:i+16]);p=_dec_block(c,rk,nr);out+=bytes([p[j]^prev[j] for j in range(16)]);prev=c
    if out and 0<out[-1]<=16:out=out[:-out[-1]]
    return bytes(out).decode('utf-8','replace')

# ---------------------------------------------------------------- HTTPS (verified)
class HttpsError(Exception):pass

def _https_ssl_module(host,request,cafile,timeout):
    import ssl
    ctx=ssl.SSLContext(ssl.PROTOCOL_SSLv23)
    for flag in ('OP_NO_SSLv2','OP_NO_SSLv3'):
        if hasattr(ssl,flag):ctx.options|=getattr(ssl,flag)
    ctx.verify_mode=ssl.CERT_REQUIRED;ctx.load_verify_locations(cafile)
    raw=socket.create_connection((host,443),timeout)
    try:
        if hasattr(ctx,'check_hostname'):ctx.check_hostname=True   # newer Python: checked in the handshake
        s=ctx.wrap_socket(raw,server_hostname=host) if getattr(ssl,'HAS_SNI',False) else ctx.wrap_socket(raw)
        if hasattr(ssl,'match_hostname'):ssl.match_hostname(s.getpeercert(),host)   # Python 3.2 on the phone
        elif not getattr(ctx,'check_hostname',False):raise HttpsError('no_host_check')
        s.sendall(request);chunks=[]
        while True:
            d=s.recv(16384)
            if not d:break
            chunks.append(d)
        return b''.join(chunks)
    finally:
        try:raw.close()
        except Exception:pass

def _https_libssl(host,request,cafile,timeout):
    import ctypes as C
    ssl=crypto=None
    for n in ('libssl.so','libssl.so.3','libssl.so.2','libssl.so.1.1','libssl.so.1.0.0','libssl.so.1'):
        try:ssl=C.CDLL(n);break
        except OSError:pass
    if ssl is None:raise HttpsError('no_tls_library')
    for n in ('libcrypto.so','libcrypto.so.3','libcrypto.so.2','libcrypto.so.1.1','libcrypto.so.1.0.0','libcrypto.so.1'):
        try:crypto=C.CDLL(n);break
        except OSError:pass
    vp=C.c_void_p
    for name,res,args in (('SSL_CTX_new',vp,[vp]),('SSL_new',vp,[vp]),('SSL_set_fd',C.c_int,[vp,C.c_int]),
            ('SSL_connect',C.c_int,[vp]),('SSL_write',C.c_int,[vp,C.c_char_p,C.c_int]),('SSL_read',C.c_int,[vp,C.c_void_p,C.c_int]),
            ('SSL_ctrl',C.c_long,[vp,C.c_int,C.c_long,vp]),('SSL_get_verify_result',C.c_long,[vp]),
            ('SSL_CTX_load_verify_locations',C.c_int,[vp,C.c_char_p,C.c_char_p]),('SSL_CTX_set_verify',None,[vp,C.c_int,vp]),
            ('SSL_free',None,[vp]),('SSL_CTX_free',None,[vp]),('SSL_shutdown',C.c_int,[vp])):
        f=getattr(ssl,name);f.restype=res;f.argtypes=args
    if hasattr(ssl,'OPENSSL_init_ssl'):ssl.OPENSSL_init_ssl(0,None)
    elif hasattr(ssl,'SSL_library_init'):ssl.SSL_library_init()
    meth=getattr(ssl,'TLS_client_method',None) or getattr(ssl,'SSLv23_client_method')
    meth.restype=vp
    peer=getattr(ssl,'SSL_get1_peer_certificate',None) or getattr(ssl,'SSL_get_peer_certificate')
    peer.restype=vp;peer.argtypes=[vp]
    chk=None
    for lib in (crypto,ssl):
        if lib is not None and hasattr(lib,'X509_check_host'):chk=lib.X509_check_host;break
    if chk is None:raise HttpsError('no_host_check')
    chk.restype=C.c_int;chk.argtypes=[vp,C.c_char_p,C.c_size_t,C.c_uint,vp]
    ctx=ssl.SSL_CTX_new(meth())
    if not ctx:raise HttpsError('tls_ctx')
    s=None;raw=None
    try:
        if ssl.SSL_CTX_load_verify_locations(ctx,cafile.encode(),None)!=1:raise HttpsError('ca_file')
        ssl.SSL_CTX_set_verify(ctx,1,None)
        raw=socket.create_connection((host,443),timeout)
        raw.settimeout(None)   # OpenSSL needs a blocking socket; the kernel timeouts below bound each read/write
        import struct
        tv=struct.pack('ll',int(timeout),0)
        raw.setsockopt(socket.SOL_SOCKET,socket.SO_RCVTIMEO,tv);raw.setsockopt(socket.SOL_SOCKET,socket.SO_SNDTIMEO,tv)
        s=ssl.SSL_new(ctx);ssl.SSL_set_fd(s,raw.fileno())
        ssl.SSL_ctrl(s,55,0,C.c_char_p(host.encode()))   # SNI
        if ssl.SSL_connect(s)!=1:raise HttpsError('tls_handshake')
        if ssl.SSL_get_verify_result(s)!=0:raise HttpsError('tls_verify')
        cert=peer(s)
        if not cert or chk(cert,host.encode(),len(host),0,None)!=1:raise HttpsError('tls_host')
        if ssl.SSL_write(s,request,len(request))<=0:raise HttpsError('tls_write')
        buf=C.create_string_buffer(16384);chunks=[]
        while True:
            n=ssl.SSL_read(s,buf,16384)
            if n<=0:break
            chunks.append(buf.raw[:n])
        return b''.join(chunks)
    finally:
        if s:
            ssl.SSL_shutdown(s);ssl.SSL_free(s)
        ssl.SSL_CTX_free(ctx)
        if raw is not None:raw.close()

_CA_DER=None
def _ca_der(cafile):
    # DER certificates of the bundled CA file (parsed once)
    global _CA_DER
    if _CA_DER is None:
        ders=[];cur=None
        with open(cafile,'rb') as f:
            for line in f.read().decode('ascii','replace').splitlines():
                line=line.strip()
                if line=='-----BEGIN CERTIFICATE-----':cur=[]
                elif line=='-----END CERTIFICATE-----':
                    if cur is not None:
                        try:ders.append(base64.b64decode(''.join(cur).encode('ascii')))
                        except (ValueError,TypeError):pass
                    cur=None
                elif cur is not None:cur.append(line)
        _CA_DER=ders
    return _CA_DER

def _https_q10tls(host,request,cafile,timeout,outmax=None):
    if outmax is None:outmax=HTTPS_OUTMAX
    # Z31: TLS 1.2 from libq10tls.so (BearSSL), because the phone's own OpenSSL is too old for Zalo (SSLError in Z30)
    import ctypes as C,datetime,struct
    lib=C.CDLL(os.path.join(os.path.dirname(os.path.abspath(__file__)),'libq10tls.so'))
    f=lib.q10tls_exchange;f.restype=C.c_int
    ders=_ca_der(cafile)
    if not ders:raise HttpsError('no_ca')
    blob=b''.join(ders);lens=(C.c_uint*len(ders))(*[len(d) for d in ders])
    arena=C.create_string_buffer(512*1024)
    now=datetime.datetime.utcnow();days=now.date().toordinal()+365;secs=now.hour*3600+now.minute*60+now.second
    seed=os.urandom(48);out=C.create_string_buffer(outmax);outlen=C.c_int(0);err=C.c_int(0)
    raw=socket.create_connection((host,443),timeout)
    try:
        raw.settimeout(None)
        tv=struct.pack('ll',int(timeout),0)
        raw.setsockopt(socket.SOL_SOCKET,socket.SO_RCVTIMEO,tv);raw.setsockopt(socket.SOL_SOCKET,socket.SO_SNDTIMEO,tv)
        r=f(C.c_int(raw.fileno()),C.c_char_p(host.encode('ascii')),C.c_char_p(blob),lens,C.c_int(len(ders)),
            arena,C.c_int(len(arena)),C.c_uint(days),C.c_uint(secs),C.c_char_p(seed),C.c_int(len(seed)),
            C.c_char_p(request),C.c_int(len(request)),out,C.c_int(len(out)),C.byref(outlen),C.byref(err))
    finally:
        raw.close()
    if r<0 or err.value:raise HttpsError('tls%d/%d'%(r,err.value))
    return out.raw[:outlen.value]

def https(host,request,cafile,timeout=20):
    here=os.path.dirname(os.path.abspath(__file__))
    if os.path.exists(os.path.join(here,'libq10tls.so')):
        return _https_q10tls(host,request,cafile,timeout),'q10tls'
    try:
        import ssl   # noqa
        have=True
    except ImportError:
        have=False
    if have:return _https_ssl_module(host,request,cafile,timeout),'ssl'
    return _https_libssl(host,request,cafile,timeout),'libssl'

# Z39: media links (photos / videos of messages). The app's own downloader does not follow HTTP
# redirects (Qt 4.8) and keeps whatever file it got, so a redirect left an empty "video" that never played
# again. Here: follow redirects to the real file link, drop broken saved copies, and fetch photos whole.
def _split_url(u):
    u=str(u or '')
    if u.startswith('https://'):tls=True;rest=u[8:]
    elif u.startswith('http://'):tls=False;rest=u[7:]
    else:return None
    hp,sl,path=rest.partition('/');path='/'+path
    host,_,port=hp.partition(':')
    return tls,host,int(port) if port.isdigit() else (443 if tls else 80),path

def _media_get(url,cafile,ua,outmax,rng=None,timeout=25):
    sp=_split_url(url)
    if sp is None:raise HttpsError('bad_url')
    tls,host,port,path=sp
    req=('GET %s HTTP/1.1\r\nHost: %s\r\nUser-Agent: %s\r\nAccept: */*\r\nReferer: https://chat.zalo.me/\r\n%sConnection: close\r\n\r\n'
         %(path,host,ua,('Range: bytes=%s\r\n'%rng) if rng else '')).encode('utf-8')
    if tls:
        if port!=443:raise HttpsError('bad_port')
        here=os.path.dirname(os.path.abspath(__file__))
        if os.path.exists(os.path.join(here,'libq10tls.so')):raw=_https_q10tls(host,req,cafile,timeout,outmax)
        else:raw=https(host,req,cafile,timeout)[0]
    else:
        c=socket.create_connection((host,port),timeout);raw=b''
        try:
            c.sendall(req)
            while len(raw)<=outmax:
                b=c.recv(65536)
                if not b:break
                raw+=b
        finally:c.close()
    head,_,_=raw.partition(b'\r\n\r\n')
    lines=head.decode('latin-1').split('\r\n')
    hdr=dict((l.split(':',1)[0].strip().lower(),l.split(':',1)[1].strip()) for l in lines[1:] if ':' in l)
    status,body=_parse_http(raw)
    return status,hdr,body

def _join_url(base,loc):
    if loc.startswith('http://') or loc.startswith('https://'):return loc
    sp=_split_url(base)
    if sp is None:return loc
    tls,host,port,path=sp
    root=('https://' if tls else 'http://')+host+('' if port in (80,443) else ':%d'%port)
    if loc.startswith('//'):return ('https:' if tls else 'http:')+loc
    if loc.startswith('/'):return root+loc
    return root+path.rsplit('/',1)[0]+'/'+loc

def _resolve(url,cafile,ua):
    for _ in range(6):
        try:status,hdr,_b=_media_get(url,cafile,ua,65536,'0-0')
        except HttpsError:return url          # too big an answer: it is the file itself
        if status in (301,302,303,307,308) and hdr.get('location'):
            url=_join_url(url,hdr['location']);continue
        return url
    return url

_MEDIA_DIRS=['/accounts/1000/shared/downloads/zalo10/'+d for d in ('videos','misc','documents','music','voice')]

def _good_media(path):
    try:
        if os.path.getsize(path)<4096:return False
        with open(path,'rb') as f:h=f.read(16)
    except (IOError,OSError):return False
    low=path.lower()
    if low.endswith('.mp4') or low.endswith('.mov') or low.endswith('.3gp'):return h[4:8]==b'ftyp'
    return True

def _act_prepvideo(s,a):
    name=os.path.basename(str(a.get('fileName') or ''))
    removed=0
    if name:
        for d in _MEDIA_DIRS:
            p=os.path.join(d,name)
            if os.path.exists(p) and not _good_media(p):
                try:os.remove(p);removed+=1
                except OSError:pass
    url=str(a.get('url') or '')
    return {'ok':True,'url':_resolve(url,s.cafile,s.ua) if url else url,'removed':removed}

_PHOTO_DIR='/accounts/1000/shared/photos/Zalo'
def _img_ext(b):
    if b[:3]==b'\xff\xd8\xff':return 'jpg'
    if b[:8]==b'\x89PNG\r\n\x1a\n':return 'png'
    if b[:4]==b'GIF8':return 'gif'
    if b[:4]==b'RIFF' and b[8:12]==b'WEBP':return 'webp'
    if b[4:8]==b'ftyp' and b[8:12] in (b'heic',b'heix',b'mif1',b'msf1',b'hevc'):return 'heic'
    return ''

def _act_getphoto(s,a):
    mid=''.join(c for c in str(a.get('msgId') or '') if c.isalnum() or c in '_-')[:40] or str(int(time.time()))
    for ext in ('jpg','png','gif','webp','heic'):
        p=os.path.join(_PHOTO_DIR,'zalo_%s.%s'%(mid,ext))
        if os.path.exists(p) and os.path.getsize(p)>1024:return {'ok':True,'path':p,'kind':ext,'cached':True}
    url=str(a.get('url') or '')
    for _ in range(6):
        try:status,hdr,body=_media_get(url,s.cafile,s.ua,16*1024*1024)
        except HttpsError as e:return {'ok':False,'error':'network','kind':'photo','detail':str(e)[:40]}
        except (socket.error,OSError) as e:return {'ok':False,'error':'network','kind':e.__class__.__name__}
        if status in (301,302,303,307,308) and hdr.get('location'):
            url=_join_url(url,hdr['location']);continue
        break
    if status!=200:return {'ok':False,'error':'http','status':status}
    ext=_img_ext(body)
    if not ext:return {'ok':False,'error':'not_image'}
    try:
        if not os.path.isdir(_PHOTO_DIR):os.makedirs(_PHOTO_DIR)
        p=os.path.join(_PHOTO_DIR,'zalo_%s.%s'%(mid,ext))
        with open(p+'.part','wb') as f:f.write(body)
        os.rename(p+'.part',p)
    except (IOError,OSError) as e:return {'ok':False,'error':'write','kind':e.__class__.__name__}
    return {'ok':True,'path':p,'kind':ext,'cached':False}

def _parse_http(resp):
    head,_,body=resp.partition(b'\r\n\r\n')
    lines=head.decode('latin-1').split('\r\n');status=int(lines[0].split(' ')[1]) if lines and ' ' in lines[0] else 0
    hdr=dict((l.split(':',1)[0].strip().lower(),l.split(':',1)[1].strip()) for l in lines[1:] if ':' in l)
    if hdr.get('transfer-encoding','').lower()=='chunked':
        out=b'';rest=body
        while rest:
            size_line,_,rest=rest.partition(b'\r\n')
            try:size=int(size_line.split(b';')[0],16)
            except ValueError:break
            if size==0:break
            out+=rest[:size];rest=rest[size+2:]
        body=out
    return status,body

# ---------------------------------------------------------------- session + one API call
class ApiError(Exception):
    def __init__(self,info):Exception.__init__(self,info.get('error',''));self.info=info

def _str(v):
    if isinstance(v,list):return ', '.join(v)
    return v or ''

class Session(object):
    def __init__(self,settings_path,cafile):
        st=read_settings(settings_path);self.cafile=cafile
        self.dir=os.path.dirname(os.path.abspath(settings_path))   # Z35: saved group list goes next to the settings
        self.secret=_str(st.get('secretKey'));self.imei=_str(st.get('imei'));self.uid=_str(st.get('uid'))
        self.ua=_str(st.get('userAgent')) or 'Mozilla/5.0'
        if not self.secret or not self.imei:raise ApiError({'ok':False,'error':'not_logged_in'})
        cookies=st.get('cookies') or '{}'
        if isinstance(cookies,list):cookies=','.join(cookies)
        try:cmap=json.loads(cookies)
        except ValueError:cmap={}
        if not cmap:raise ApiError({'ok':False,'error':'no_cookies'})
        self.cookie='; '.join('%s=%s'%(k,v) for k,v in cmap.items())
        self.hosts={}
        for key,default in (('groupUrl',DEFAULT_GROUP_URL),('profileUrl','https://tt-profile-wpa.chat.zalo.me'),
                            ('friendUrl','https://tt-friend-wpa.chat.zalo.me'),('grpBoardUrl',''),('grpPollUrl','')):
            url=_str(st.get(key)) or default
            if url and not url.startswith('https://'):url=''
            self.hosts[key]=url
        if not self.hosts['grpBoardUrl']:self.hosts['grpBoardUrl']=self.hosts['groupUrl']
        if not self.hosts['grpPollUrl']:self.hosts['grpPollUrl']=self.hosts['groupUrl']
        self.key=session_key(self.secret)

    def call(self,host_key,path,params,method='POST',body=True):
        """One Zalo Web API call; params are AES-encrypted. Returns the decoded data, raises ApiError."""
        base=self.hosts.get(host_key) or ''
        host=base[8:].split('/')[0] if base.startswith('https://') else ''
        if not (host=='zalo.me' or host.endswith('.zalo.me')):raise ApiError({'ok':False,'error':'bad_host'})
        q='zpw_ver=%d&zpw_type=%d'%(API_VERSION,API_TYPE)
        if params is None:   # Z35: a call with only the common query (e.g. the group list)
            enc=None
        else:
            enc=_quote(aes_encrypt_b64(self.key,json.dumps(params,ensure_ascii=False,separators=(',',':'))),safe='')
        if enc is None:
            target='%s?%s'%(path,q);payload=b''
        elif method=='POST' and body:
            target='%s?%s'%(path,q);payload=('params='+enc).encode('ascii')
        else:
            target='%s?params=%s&%s'%(path,enc,q);payload=b''
        head=('%s %s HTTP/1.1\r\nHost: %s\r\nUser-Agent: %s\r\nAccept: application/json, text/plain, */*\r\n'
              'Accept-Language: vi-VN,vi;q=0.9\r\nOrigin: https://chat.zalo.me\r\nReferer: https://chat.zalo.me/\r\n'
              %(method,target,host,self.ua))
        if method=='POST':head+='Content-Type: application/x-www-form-urlencoded\r\nContent-Length: %d\r\n'%len(payload)
        req=(head+'Cookie: %s\r\nConnection: close\r\n\r\n'%self.cookie).encode('utf-8')+payload
        try:
            resp,via=https(host,req,self.cafile)
        except Exception as e:
            raise ApiError({'ok':False,'error':'network','kind':e.__class__.__name__,'detail':str(e)[:60] if isinstance(e,HttpsError) else ''})
        status,raw=_parse_http(resp)
        if status!=200:raise ApiError({'ok':False,'error':'http','status':status})
        try:outer=json.loads(raw.decode('utf-8'))
        except ValueError:raise ApiError({'ok':False,'error':'bad_reply'})
        if outer.get('error_code',0):
            raise ApiError({'ok':False,'error':'server','error_code':outer.get('error_code'),'message':str(outer.get('error_message',''))[:80]})
        data=outer.get('data')
        if isinstance(data,str) and data:
            try:data=json.loads(aes_decrypt_b64(self.key,data))
            except (ValueError,TypeError):
                raise ApiError({'ok':False,'error':'decrypt'})
        if isinstance(data,dict) and 'error_code' in data and ('data' in data or len(data)<=3):
            if data.get('error_code'):
                raise ApiError({'ok':False,'error':'server','error_code':data.get('error_code'),'message':str(data.get('error_message',''))[:80]})
            data=data.get('data')
        return data

def _ids(v):
    out=[]
    for m in (v or []):
        m=str(m)
        if m.isdigit() and m not in out:out.append(m)
    return out

def _members_names(s,ids):
    """uid -> display name, from the profile service, 50 at a time (up to 1000 people)."""
    names={}
    for i in range(0,min(len(ids),1000),50):
        part=ids[i:i+50]
        try:
            d=s.call('profileUrl','/api/social/group/members',{'friend_pversion_map':[x+'_0' for x in part]},'GET')
        except ApiError:
            continue
        for k,p in ((d or {}).get('profiles') or {}).items():
            uid=str(k).split('_')[0]
            if isinstance(p,dict):names[uid]=p.get('displayName') or p.get('zaloName') or uid
    return names

def _group_infos(s,gids):
    out={}
    for i in range(0,len(gids),20):
        part=gids[i:i+20]
        d=s.call('groupUrl','/api/group/getmg-v2',{'gridVerMap':json.dumps(dict((g,0) for g in part),separators=(',',':'))})
        for g,info in (((d or {}).get('gridInfoMap')) or {}).items():
            if isinstance(info,dict):out[str(g)]=info
    return out

# ---------------------------------------------------------------- actions (all answer a dict with "ok")
def _act_create(s,a):
    members=_ids(a.get('members'))
    if not members:return {'ok':False,'error':'no_members'}
    name=str(a.get('name') or '')[:100]
    params={'clientId':int(time.time()*1000),'gname':name if name else str(int(time.time()*1000)),'gdesc':None,
            'members':members,'membersTypes':[-1]*len(members),'nameChanged':1 if name else 0,'createLink':1,
            'clientLang':'vi','imei':s.imei,'zsource':601}
    d=s.call('groupUrl','/api/group/create/v2',params,'POST',body=False)
    gid=str((d or {}).get('groupId','')) if isinstance(d,dict) else ''
    if not gid:return {'ok':False,'error':'no_group_id'}
    return {'ok':True,'groupId':gid,'errorMembers':[str(x) for x in (d.get('errorMembers') or [])]}

def _act_info(s,a):
    gid=str(a.get('groupId') or '')
    info=_group_infos(s,[gid]).get(gid)
    if not info:return {'ok':False,'error':'no_group'}
    ids=[];names={}
    for m in info.get('currentMems') or []:
        if isinstance(m,dict) and m.get('id'):
            uid=str(m['id']);ids.append(uid);names[uid]=m.get('dName') or m.get('zaloName') or ''
    for v in info.get('memVerList') or []:
        uid=str(v).split('_')[0]
        if uid.isdigit() and uid not in ids:ids.append(uid)
    for v in info.get('memberIds') or []:
        uid=str(v)
        if uid.isdigit() and uid not in ids:ids.append(uid)
    missing=[x for x in ids if not names.get(x)]
    if missing:names.update(_members_names(s,missing))
    creator=str(info.get('creatorId') or '');admins=[str(x) for x in (info.get('adminIds') or [])]
    members=[{'id':x,'name':names.get(x) or x,'role':2 if x==creator else (1 if x in admins else 0)} for x in ids]
    members.sort(key=lambda m:(-m['role'],m['name'].lower()))
    return {'ok':True,'groupId':gid,'name':info.get('name') or '','creatorId':creator,'adminIds':admins,
            'total':info.get('totalMember') or len(ids),'members':members,'selfId':s.uid}

def _act_add(s,a):
    members=_ids(a.get('members'));gid=str(a.get('groupId') or '')
    if not members or not gid:return {'ok':False,'error':'no_members'}
    d=s.call('groupUrl','/api/group/invite/v2',{'grid':gid,'members':members,'memberTypes':[-1]*len(members),'imei':s.imei,'clientLang':'vi'})
    return {'ok':True,'errorMembers':[str(x) for x in ((d or {}).get('errorMembers') or [])] if isinstance(d,dict) else []}

def _act_kick(s,a):
    members=_ids(a.get('members'));gid=str(a.get('groupId') or '')
    if not members or not gid:return {'ok':False,'error':'no_members'}
    d=s.call('groupUrl','/api/group/kickout',{'grid':gid,'members':members,'imei':s.imei})
    return {'ok':True,'errorMembers':[str(x) for x in ((d or {}).get('errorMembers') or [])] if isinstance(d,dict) else []}

def _act_rename(s,a):
    gid=str(a.get('groupId') or '');name=str(a.get('name') or '').strip()[:100]
    if not gid or not name:return {'ok':False,'error':'no_name'}
    s.call('groupUrl','/api/group/updateinfo',{'grid':gid,'gname':name,'imei':s.imei})
    return {'ok':True,'name':name}

def _act_disperse(s,a):
    gid=str(a.get('groupId') or '')
    if not gid:return {'ok':False,'error':'no_group'}
    s.call('groupUrl','/api/group/disperse',{'grid':gid,'imei':s.imei})
    return {'ok':True}

def _link_result(d):
    d=d if isinstance(d,dict) else {}
    return {'ok':True,'enabled':1 if d.get('enabled') else 0,'link':str(d.get('link') or '')}

def _act_link(s,a):
    gid=str(a.get('groupId') or '');want=a.get('on')
    if want is None:return _link_result(s.call('groupUrl','/api/group/link/detail',{'grid':gid,'imei':s.imei},'GET'))
    if want:return _link_result(s.call('groupUrl','/api/group/link/new',{'grid':gid,'imei':s.imei},'GET'))
    s.call('groupUrl','/api/group/link/disable',{'grid':gid},'GET')
    return {'ok':True,'enabled':0,'link':''}

def _act_related(s,a):
    uid=str(a.get('userId') or '')
    d=s.call('friendUrl','/api/friend/group/related',{'friend_ids':json.dumps([uid]),'imei':s.imei})
    gids=[str(x) for x in ((((d or {}).get('groupRelateds')) or {}).get(uid) or [])] if isinstance(d,dict) else []
    infos=_group_infos(s,gids[:100]) if gids else {}
    groups=[{'id':g,'name':(infos.get(g) or {}).get('name') or g,'total':(infos.get(g) or {}).get('totalMember') or 0} for g in gids]
    groups.sort(key=lambda x:x['name'].lower())
    return {'ok':True,'groups':groups}

def _poll_out(p):
    opts=[]
    for o in p.get('options') or []:
        if isinstance(o,dict):
            opts.append({'id':o.get('option_id'),'content':str(o.get('content') or ''),'votes':int(o.get('votes') or 0),
                         'voted':bool(o.get('voted')),'voters':[str(v) for v in (o.get('voters') or [])][:50]})
    return {'id':p.get('poll_id'),'question':str(p.get('question') or ''),'closed':bool(p.get('closed')),
            'numVote':int(p.get('num_vote') or 0),'multi':bool(p.get('allow_multi_choices')),
            'anonymous':bool(p.get('is_anonymous')),'creator':str(p.get('creator') or ''),
            'created':p.get('created_time') or 0,'expired':p.get('expired_time') or 0,'options':opts}

def _act_polls(s,a):
    gid=str(a.get('groupId') or '')
    d=s.call('grpBoardUrl','/api/board/list',{'group_id':gid,'board_type':0,'page':1,'count':50,'last_id':0,'last_type':0,'imei':s.imei},'GET')
    items=(d or {}).get('items') or [] if isinstance(d,dict) else []
    polls=[]
    for it in items:
        if isinstance(it,dict) and int(it.get('boardType') or 0)==3 and isinstance(it.get('data'),dict):
            polls.append(_poll_out(it['data']))
    polls.sort(key=lambda p:-(p['created'] or 0))
    return {'ok':True,'polls':polls}

def _act_poll(s,a):
    d=s.call('groupUrl','/api/poll/detail',{'poll_id':int(a.get('pollId')),'imei':s.imei})
    if not isinstance(d,dict):return {'ok':False,'error':'no_poll'}
    return {'ok':True,'poll':_poll_out(d)}

def _act_vote(s,a):
    ids=[int(x) for x in (a.get('optionIds') or [])]
    d=s.call('groupUrl','/api/poll/vote',{'poll_id':int(a.get('pollId')),'option_ids':ids,'imei':s.imei},'GET')
    return {'ok':True}

# Z35: every group of the account (names only), for Danh bạ > Nhóm and the search in Tin nhắn.
# Without "refresh" only the saved copy is read (no network); "refresh" asks Zalo and saves the copy.
def _cache_path(s):
    return os.path.join(s.dir,'z35_groups_%s.json'%(s.uid if s.uid.isdigit() else 'me'))

def _act_allgroups(s,a):
    path=_cache_path(s)
    if not a.get('refresh'):
        try:
            with open(path,'rb') as f:c=json.loads(f.read().decode('utf-8'))
            return {'ok':True,'groups':c.get('groups') or [],'time':c.get('time') or 0,'cached':True}
        except (IOError,OSError,ValueError):
            return {'ok':True,'groups':[],'time':0,'cached':False}
    d=s.call('groupUrl','/api/group/getlg/v4',None,'GET')
    vmap=(d or {}).get('gridVerMap') if isinstance(d,dict) else None
    gids=[str(g) for g in (vmap or {}).keys() if str(g).isdigit()]
    infos={}
    i=0
    while i<len(gids):
        part=gids[i:i+50]
        d2=s.call('groupUrl','/api/group/getmg-v2',{'gridVerMap':json.dumps(dict((g,0) for g in part),separators=(',',':'))})
        for g,info in (((d2 or {}).get('gridInfoMap')) or {}).items():
            if isinstance(info,dict):infos[str(g)]=info
        i+=50
    groups=[]
    for g in gids:
        info=infos.get(g) or {}
        groups.append({'id':g,'name':str(info.get('name') or ''),'total':int(info.get('totalMember') or 0)})
    groups.sort(key=lambda x:(x['name']=='',x['name'].lower()))
    now=int(time.time())
    try:
        tmp=path+'.tmp'
        with open(tmp,'wb') as f:f.write(json.dumps({'time':now,'groups':groups},ensure_ascii=False).encode('utf-8'))
        os.rename(tmp,path)
    except (IOError,OSError):
        pass
    return {'ok':True,'groups':groups,'time':now,'cached':False}

# Z36: friend requests and finding a person by phone number (as Zalo PC does)
def _act_invites(s,a):
    d=s.call('friendUrl','/api/friend/recommendsv2/list',{'imei':s.imei},'GET')
    items=((d or {}).get('recommItems') or []) if isinstance(d,dict) else []
    out=[]
    for it in items:
        di=(it or {}).get('dataInfo') or {}
        if int(di.get('recommType') or 0)!=2:continue          # 2 = a request sent to me
        uid=str(di.get('userId') or '')
        if not uid:continue
        info=di.get('recommInfo') or {}
        out.append({'uid':uid,'name':str(di.get('displayName') or di.get('zaloName') or uid),
                    'avatar':str(di.get('avatar') or ''),'msg':str((info.get('message') if isinstance(info,dict) else '') or ''),
                    'time':int(di.get('recommTime') or 0)})
    out.sort(key=lambda x:-x['time'])
    return {'ok':True,'invites':out}

def _act_accept(s,a):
    s.call('friendUrl','/api/friend/accept',{'fid':str(a.get('userId') or ''),'language':'vi'})
    return {'ok':True}

def _act_reject(s,a):
    s.call('friendUrl','/api/friend/reject',{'fid':str(a.get('userId') or '')})
    return {'ok':True}

def _phone84(p):
    p=''.join(c for c in str(p or '') if c.isdigit())
    if p.startswith('0'):p='84'+p[1:]
    return p

def _act_findphone(s,a):
    phone=_phone84(a.get('phone'))
    if len(phone)<9:return {'ok':False,'error':'bad_phone'}
    try:
        d=s.call('friendUrl','/api/friend/profile/get',{'phone':phone,'avatar_size':240,'language':'vi','imei':s.imei},'GET')
    except ApiError as e:
        if e.info.get('error')=='server':return {'ok':True,'found':False}
        raise
    if not isinstance(d,dict) or not d.get('uid'):return {'ok':True,'found':False}
    return {'ok':True,'found':True,'uid':str(d.get('uid')),
            'name':str(d.get('display_name') or d.get('displayName') or d.get('zalo_name') or d.get('zaloName') or ''),
            'avatar':str(d.get('avatar') or '')}

def _act_sendreq(s,a):
    s.call('friendUrl','/api/friend/sendreq',{'toid':str(a.get('userId') or ''),'msg':str(a.get('msg') or '')[:150],
                                             'reqsrc':30,'imei':s.imei,'language':'vi'})
    return {'ok':True}

ACTIONS={'prepvideo':_act_prepvideo,'getphoto':_act_getphoto,'invites':_act_invites,'accept':_act_accept,'reject':_act_reject,'findphone':_act_findphone,'sendreq':_act_sendreq,
         'allgroups':_act_allgroups,'create':_act_create,'info':_act_info,'add':_act_add,'kick':_act_kick,'rename':_act_rename,
         'disperse':_act_disperse,'link':_act_link,'related':_act_related,'polls':_act_polls,'poll':_act_poll,'vote':_act_vote}

# Z58B: names from the BlackBerry phonebook, as Zalo on a phone shows them. pbdump (a small native program of
# this app) writes the phonebook (name + numbers) to a file in the app's data folder; the friends' numbers come
# from Zalo's friend list; a friend whose number is in the phonebook shows the phonebook name. Nothing of it
# is logged or sent anywhere; the result stays in pb_names.json next to the settings.
_OLD11={'0162':'032','0163':'033','0164':'034','0165':'035','0166':'036','0167':'037','0168':'038','0169':'039',
        '0120':'070','0121':'079','0122':'077','0126':'076','0128':'078','0123':'083','0124':'084','0125':'085',
        '0127':'081','0129':'082','0186':'056','0188':'058','0199':'059'}

def _pb_key(p):
    p=''.join(c for c in str(p or '') if c.isdigit())
    if p.startswith('0084'):p=p[2:]
    if p.startswith('84') and len(p)>=11:p='0'+p[2:]
    if len(p)==11 and p[:4] in _OLD11:p=_OLD11[p[:4]]+p[4:]   # numbers changed in 2018 (11 -> 10 digits)
    return p[-9:] if len(p)>=9 else ''

def _pb_dump(s):
    here=os.path.dirname(os.path.abspath(__file__))
    out=os.path.join(s.dir,'pb_contacts.txt')
    env=dict(os.environ)
    env['LD_LIBRARY_PATH']='/usr/lib/qt4/lib:'+env.get('LD_LIBRARY_PATH','/base/usr/lib:/base/lib')
    try:os.unlink(out)
    except OSError:pass
    import subprocess
    try:
        p=subprocess.Popen([os.path.join(here,'pbdump'),out],stdout=subprocess.PIPE,stderr=open(os.devnull,'wb'),env=env)
    except OSError as e:
        return None,'start_%s'%getattr(e,'errno','')
    deadline=time.time()+150
    while p.poll() is None and time.time()<deadline:time.sleep(0.3)
    if p.poll() is None:
        try:p.kill()
        except OSError:pass
        return None,'timeout'
    said=(p.stdout.read() or b'').decode('ascii','replace').strip()
    if p.returncode!=0 or not said.startswith('ok'):return None,(said or 'exit_%s'%p.returncode)[:40]
    book={}
    with open(out,'rb') as f:
        for line in f.read().decode('utf-8','replace').split('\n'):
            name,_,nums=line.partition('\t')
            name=name.strip()
            if not name:continue
            for n in nums.split(','):
                k=_pb_key(n)
                if k and k not in book:book[k]=name
    try:os.unlink(out)   # the phonebook copy is not kept
    except OSError:pass
    return book,said

def _friend_rows(d):
    if isinstance(d,dict):
        for key in ('data','friends','items'):
            if isinstance(d.get(key),list):return d.get(key)
        return []
    return d if isinstance(d,list) else []

def _act_pbnames(s,a):
    book,said=_pb_dump(s)
    if book is None:return {'ok':False,'error':'phonebook','detail':said}
    global HTTPS_OUTMAX
    old=HTTPS_OUTMAX;HTTPS_OUTMAX=3*1024*1024
    friends=[];page=1
    try:
        while page<=20:
            d=s.call('profileUrl','/api/social/friend/getfriends',{'incInvalid':1,'page':page,'count':1000,'avatar_size':120,'actiontime':0,'imei':s.imei},'GET')
            rows=_friend_rows(d)
            friends+=rows
            if len(rows)<1000:break
            page+=1
    finally:
        HTTPS_OUTMAX=old
    names={};with_phone=0
    for f in friends:
        if not isinstance(f,dict):continue
        uid=str(f.get('userId') or f.get('uid') or '')
        k=_pb_key(f.get('phoneNumber') or f.get('phone_number') or '')
        if not uid or not k:continue
        with_phone+=1
        if k in book:names[uid]=book[k]
    parts=said.split()
    stats={'contacts':int(parts[1]) if len(parts)>2 and parts[1].isdigit() else 0,
           'withPhone':int(parts[2]) if len(parts)>2 and parts[2].isdigit() else 0,
           'numbers':len(book),'friends':len(friends),'friendsWithPhone':with_phone,'matched':len(names)}
    now=int(time.time())
    try:
        path=os.path.join(s.dir,'pb_names.json')
        with open(path+'.tmp','wb') as f:f.write(json.dumps({'time':now,'names':names,'stats':stats}).encode('ascii'))
        os.rename(path+'.tmp',path)
    except (OSError,IOError):pass
    return {'ok':True,'names':names,'stats':stats,'time':now}

def _act_pbload(s,a):
    try:
        with open(os.path.join(s.dir,'pb_names.json'),'rb') as f:d=json.loads(f.read().decode('utf-8'))
    except (OSError,IOError,ValueError):
        return {'ok':True,'names':{},'time':0}
    return {'ok':True,'names':d.get('names') or {},'stats':d.get('stats') or {},'time':int(d.get('time') or 0)}

ACTIONS['pbnames']=_act_pbnames
ACTIONS['pbload']=_act_pbload

# Z60: files (PDF, Word, Excel...) checked like videos. The app's downloader does not follow redirects, so a
# file link that redirects left a small web page saved under the .pdf/.docx name ("not a valid PDF"); that copy
# was then opened again on every tap. Now a copy whose first bytes don't match its kind is deleted and the
# file is fetched again from the real address.
def _clean_name_z60(name):
    s=str(name or '')
    for ch in '/\\:*?"<>|':s=s.replace(ch,'_')
    return s.strip()

def _good_media(path):
    try:
        size=os.path.getsize(path)
        with open(path,'rb') as f:h=f.read(1024)
    except (IOError,OSError):return False
    low=path.lower()
    page=h.lstrip()[:1]==b'<'
    if low.endswith('.mp4') or low.endswith('.mov') or low.endswith('.3gp'):return size>=4096 and h[4:8]==b'ftyp'
    if low.endswith('.pdf'):return b'%PDF' in h
    if low.endswith(('.docx','.xlsx','.pptx','.zip','.apk','.bar')):return h[:2]==b'PK'
    if low.endswith(('.doc','.xls','.ppt')):return h[:4]==b'\xd0\xcf\x11\xe0' or h[:2]==b'PK' or h[:5]==b'{\\rtf'
    if low.endswith(('.mp3','.m4a','.flac','.rar','.7z')):return size>=512 and not page
    return size>0

def _act_prepvideo(s,a):
    name=_clean_name_z60(a.get('fileName'))
    removed=0
    if name:
        for d in _MEDIA_DIRS:
            p=os.path.join(d,name)
            if os.path.exists(p) and not _good_media(p):
                try:os.remove(p);removed+=1
                except OSError:pass
    url=str(a.get('url') or '')
    return {'ok':True,'url':_resolve(url,s.cafile,s.ua) if url else url,'removed':removed}

def _act_checkfile(s,a):
    p=os.path.realpath(str(a.get('path') or '').replace('file://',''))
    if not any(p.startswith(d+'/') for d in _MEDIA_DIRS):return {'ok':False,'error':'path'}
    if not os.path.exists(p):return {'ok':True,'good':False,'missing':True}
    good=_good_media(p)
    if not good:
        try:os.remove(p)
        except OSError:pass
    return {'ok':True,'good':good}

ACTIONS['prepvideo']=_act_prepvideo
ACTIONS['checkfile']=_act_checkfile

# Z62: pinned messages of a group as Zalo itself lists them (/api/board/pin/list, the list Zalo PC uses);
# /api/board/list also keeps messages that were unpinned later.
def _act_pintopics(s,a):
    gid=str(a.get('groupId') or '')
    if not gid.isdigit():return {'ok':False,'error':'bad_group'}
    d=s.call('grpBoardUrl','/api/board/pin/list',{'groupId':gid,'boardVersion':0,'imei':s.imei},'GET')
    rows=[]
    if isinstance(d,dict):rows=d.get('items') or d.get('topics') or []
    elif isinstance(d,list):rows=d
    pins=[]
    for t in rows:
        if not isinstance(t,dict):continue
        if isinstance(t.get('data'),dict):t=t['data']
        p=t.get('params')
        if isinstance(p,str):
            try:p=json.loads(p)
            except ValueError:p={}
        if not isinstance(p,dict):p={}
        pins.append({'boardType':'pin','id':str(t.get('id') or ''),'creatorId':str(t.get('creatorId') or ''),
                     'createTime':t.get('createTime') or 0,'title':str(p.get('title') or ''),'extra':str(p.get('extra') or ''),
                     'msgId':str(p.get('global_msg_id') or p.get('msgId') or '')})
    return {'ok':True,'pins':pins,'count':len(pins)}

ACTIONS['pintopics']=_act_pintopics

# Z65: endcall exactly as Zalo PC sends it (sendEndCall: uidTo, callId, status 3, imei at /api/voicecall/endcall),
# besides the one the call engine sends through session_probe, to see which one Zalo accepts.
def _act_endcall(s,a):
    s.hosts['voicecallUrl']='https://voicecall-wpa.chat.zalo.me'
    try:params={'uidTo':int(a.get('uidTo')),'callId':int(a.get('callId')),'status':3,'imei':s.imei}
    except (TypeError,ValueError):return {'ok':False,'error':'bad_args'}
    s.call('voicecallUrl','/api/voicecall/endcall',params,'GET')
    return {'ok':True}

ACTIONS['endcall']=_act_endcall

# Z66: logendcall (406). Zalo PC's builder: call_id, partner_id, status, logdata, duration, role, imei
# (/api/voicecall/logendcall). Z64's guess was refused with 114 "Tham số không hợp lệ". The value Zalo checks is
# not known, so a few forms are tried in turn, stopping at the first one Zalo accepts; the accepted form is kept
# and tried first next time. Every answer code goes to the trace.
def _act_logendcall2(s,a):
    s.hosts['voicecallUrl']='https://voicecall-wpa.chat.zalo.me'
    try:
        cid=int(a.get('callId'));pid=int(a.get('partnerId'));dur=max(0,int(a.get('duration') or 0))
        role=1 if int(a.get('role') or 0)==1 else 0
    except (TypeError,ValueError):
        return {'ok':False,'error':'bad_args'}
    srv=str(a.get('server') or '')
    stats=json.dumps([4,[[0,'BlackBerry10','caller' if role==1 else 'callee',1],['opus/16000/1',20],[srv],[3,0,0,0,1],[srv],[''],[0]]],separators=(',',':'))
    base={'call_id':cid,'partner_id':pid,'status':0,'duration':dur,'role':role,'imei':s.imei}
    def v(extra):
        d=dict(base);d.update(extra);return d
    forms=[('stats',v({'logdata':stats})),
           ('rtt',v({'logdata':json.dumps({'rtt':0,'averageRtt':0,'rtpServer':srv},separators=(',',':'))})),
           ('empty',v({'logdata':''})),
           ('camel',{'callId':cid,'logdata':'{}','imei':s.imei}),
           ('strings',v({'call_id':str(cid),'partner_id':str(pid),'logdata':'{}'})),
           ('status1',v({'status':1,'logdata':'{}'}))]
    keep=os.path.join(s.dir,'z66_logendcall.txt')
    try:
        with open(keep) as f:first=f.read().strip()
        forms.sort(key=lambda x:0 if x[0]==first else 1)
    except (IOError,OSError):pass
    codes=[]
    for name,params in forms:
        try:
            s.call('voicecallUrl','/api/voicecall/logendcall',params,'GET')
        except ApiError as e:
            codes.append('%s:%s'%(name,e.info.get('error_code') or e.info.get('error') or '?'))
            if e.info.get('error') in ('network','http'):break
            continue
        codes.append(name+':0')
        try:
            with open(keep,'w') as f:f.write(name)
        except (IOError,OSError):pass
        return {'ok':True,'variant':name,'message':','.join(codes)}
    return {'ok':False,'error':'server','message':','.join(codes)}

ACTIONS['logendcall2']=_act_logendcall2
# Z68: the MacBook (same account) keeps the call open ~20 s after PP hangs up, and answers the next call "busy".
# After PP ends or declines an incoming call, also tell Zalo about the end with OUR OWN account as the other side,
# so the server passes it to our own other devices (Zalo PC/Mac). Same builders as Zalo PC (endcall / cancel).
def _act_selfend(s,a):
    s.hosts['voicecallUrl']='https://voicecall-wpa.chat.zalo.me'
    try:params={'uidTo':int(s.uid),'callId':int(a.get('callId')),'status':3,'imei':s.imei}
    except (TypeError,ValueError):return {'ok':False,'error':'bad_args'}
    s.call('voicecallUrl','/api/voicecall/endcall',params,'GET')
    return {'ok':True}

def _act_selfcancel(s,a):
    s.hosts['voicecallUrl']='https://voicecall-wpa.chat.zalo.me'
    try:params={'callerId':int(s.uid),'callId':int(a.get('callId')),'callType':int(a.get('callType') or 0),'status':0,'imei':s.imei}
    except (TypeError,ValueError):return {'ok':False,'error':'bad_args'}
    s.call('voicecallUrl','/api/voicecall/cancel',params,'GET')
    return {'ok':True}

ACTIONS['selfend']=_act_selfend
ACTIONS['selfcancel']=_act_selfcancel

def call(action,args,settings_path,cafile):
    f=ACTIONS.get(action)
    if f is None:return {'ok':False,'error':'unknown_action'}
    try:
        return f(Session(settings_path,cafile),args or {})
    except ApiError as e:
        return e.info
    except (ValueError,TypeError,KeyError) as e:
        return {'ok':False,'error':'bad_args','kind':e.__class__.__name__}

def create_group(settings_path,cafile,name,members):   # Z30 entry point, kept
    return call('create',{'name':name,'members':members},settings_path,cafile)
