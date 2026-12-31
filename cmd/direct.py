import subprocess,json,re
UA='Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1'; O='https://lisan-arabic.github.io'
def c(u,*x):
    r=subprocess.run(['curl','-sSL','--compressed','-m','40','-A',UA,'-H','Origin: '+O,'-H','Referer: '+O+'/','-H','Sec-Fetch-Mode: cors','-D','/tmp/h','-o','/tmp/b',*x,u],capture_output=True,text=True)
    h=open('/tmp/h').read(); b=open('/tmp/b','rb').read()
    return re.findall(r'HTTP/\S+ (\d+)',h),re.findall(r'(?im)^access-control-allow-origin: *(.*?)\r?$',h),re.findall(r'(?im)^content-type: *(.*?)\r?$',h)[-1:],b
def show(n,u,*x):
    try: s,a,t,b=c(u,*x); print(n,s,'CORS',a,t,len(b),b[:160]); return b
    except Exception as e: print(n,repr(e)); return b''
I='7290074173500706079'
show('oembed','https://www.tiktok.com/oembed?url=https://www.tiktok.com/@x/video/'+I)
b=show('player api','https://www.tiktok.com/player/api/v1/items?item_ids='+I+'&language=ru&aid=1284&data_channel=fp')
try:
    us=list(dict.fromkeys(re.findall(r'https://[^"\\ ]+',b.decode().replace('\\u0026','&')))); print('адресов',len(us))
    for u in us[:40]:
        if re.search('video|play|mp4',u): show('  файл',u,'-H','Range: bytes=0-99')
except Exception as e: print(e)
show('player page','https://www.tiktok.com/player/v1/'+I)
show('embed','https://www.tiktok.com/embed/v2/'+I)
show('vm','https://vm.tiktok.com/ZMrRs9oPp/')
show('page','https://www.tiktok.com/@/video/'+I)
show('insta embed','https://www.instagram.com/reel/Chunk8-jurw/embed/captioned/')
show('insta page','https://www.instagram.com/reel/Chunk8-jurw/')
