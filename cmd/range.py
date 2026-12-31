import subprocess,json,re
UA='Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/605.1.15'
def c(u,*x): return subprocess.run(['curl','-sSL','--compressed','-m','60','-A',UA,'-H','Referer: https://www.tiktok.com/','-H','Accept: text/html,*/*;q=0.8','-H','Sec-Fetch-Mode: navigate','-H','Sec-Fetch-Dest: document','-H','Sec-Fetch-Site: none',*x,u],capture_output=True).stdout
for jar in ([],['-b','/tmp/j','-c','/tmp/j']):
  for U in ['https://www.tiktok.com/@/video/7290074173500706079','https://www.tiktok.com/@tiktok/video/7106594312292453675','https://www.tiktok.com/@scout2015/video/6718335390845095173']:
    t=c(U,*jar).decode('utf8','replace'); m=re.search(r'__UNIVERSAL_DATA_FOR_REHYDRATION__"[^>]*>([\s\S]*?)</script>',t)
    try: v=json.loads(m[1])['__DEFAULT_SCOPE__']['webapp.video-detail']['itemInfo']['itemStruct']['video']
    except Exception as e: print(U[-12:],'нет данных',repr(e)); continue
    b=max(v['bitrateInfo'],key=lambda b:b['PlayAddr']['Width'])['PlayAddr']; got=None
    for u in b['UrlList']+[v.get('playAddr')]:
      if u and not got and c(u,*jar,'-H','Range: bytes=0-99')[:3]==b'\0\0\0': got=u
    full=c(got,*jar) if got else b''
    print('с cookie' if jar else 'без cookie',U[-12:],b['Width'],'адрес №',(b['UrlList']+[v.get('playAddr')]).index(got)+1 if got else None,len(full),'ожидали',b['DataSize'],full[4:8])
