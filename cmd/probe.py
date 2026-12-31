import subprocess,json,re,secrets
UA='Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/605.1.15'
H=['-A',UA,'-H','Referer: https://www.tiktok.com/','-H','Accept-Language: ru,en;q=0.8','-H','Accept: text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8','-H','Sec-Fetch-Mode: navigate','-H','Sec-Fetch-Dest: document','-H','Sec-Fetch-Site: none']
def c(u,ck=None,*x): return subprocess.run(['curl','-sSL','--compressed','-m','60',*H,*(['-H','Cookie: '+ck] if ck else []),*x,u],capture_output=True).stdout
def best(t):
    m=re.search(r'__UNIVERSAL_DATA_FOR_REHYDRATION__"[^>]*>([\s\S]*?)</script>',t)
    if not m: return None
    i=json.loads(m[1])['__DEFAULT_SCOPE__'].get('webapp.video-detail',{}).get('itemInfo',{}).get('itemStruct')
    if not i: return None
    b=max(i['video'].get('bitrateInfo') or [],key=lambda b:b['PlayAddr']['Width'],default=None)
    return (b['PlayAddr']['UrlList'],b['PlayAddr']['DataSize'],i['video'].get('playAddr')) if b else None
def dl(u,ck=None,*x): return c(u,ck,'-o','/tmp/v','-w','%{http_code} %{size_download}',*x).decode()
def show(name,t,ck):
    b=best(t)
    if not b: print(name,'нет данных',len(t)); return
    print(name,'ждём',b[1],'|',[dl(u,ck) for u in b[0]],'playAddr',dl(b[2],ck) if b[2] else '-')
for U in ['https://www.tiktok.com/@/video/7290074173500706079']:
    t=c(U,None,'-D','/tmp/h').decode('utf8','replace'); show('A без метки',t,None)
    h=open('/tmp/h').read(); print(re.findall(r'(?i)^set-cookie: ([^=]+)=',h,re.M))
    k=re.search(r'tt_chain_token=([^;]+)',h)
    if k: show('A2 метка из ответа',t,'tt_chain_token='+k[1])
    r='tt_chain_token='+secrets.token_urlsafe(16)[:22]+'=='
    show('B своя метка',c(U,r).decode('utf8','replace'),r)
    if k: r='tt_chain_token='+k[1]; show('C метка заранее',c(U,r).decode('utf8','replace'),r)
    h2=c(U,None,'-I').decode('utf8','replace'); print('HEAD',h2[:15],'tt_chain_token' in h2)
