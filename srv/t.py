import subprocess,json,urllib.request as R,urllib.error,time,hashlib
B='http://127.0.0.1:8000'; O={'Origin':'https://lisan-arabic.github.io','Content-Type':'application/json'}
def q(p,b=None,h=O):
    try: r=R.urlopen(R.Request(B+p,data=b and json.dumps(b).encode(),headers=h),timeout=90); return r.status,r.read(),r.headers
    except urllib.error.HTTPError as e: return e.code,e.read(),e.headers
print(q('/ping')[:2], 'чужой', q('/find',{'url':'x'},{'Origin':'https://evil.com'})[0], 'подделка', q('/file?t=abc.def')[0])
for u in ['Смотри https://vm.tiktok.com/ZMrRs9oPp/ !','https://www.tiktok.com/@tiktok/video/7106594312292453675','https://www.tiktok.com/@scout2015/video/6718335390845095173','https://www.tiktok.com/@vexaro.4k/video/7695439146944400660','https://www.tiktok.com/@x/video/1','https://www.instagram.com/reel/Chunk8-jurw/','https://youtu.be/jNQXAC9IVRw','http://169.254.169.254/']:
    t=time.time(); s,b,_=q('/find',{'url':u}); j=json.loads(b); print(u[-34:],s,round(time.time()-t,1),'с',j.get('error') or [(i['kind'],i['q'],i['title'][:20],i['size']) for i in j['items'][:2]],len(j.get('items',[])))
    if j.get('ok'):
        s,b,h=q('/file?t='+j['items'][0]['file']); print('   файл',s,len(b),b[4:8],h['Content-Type'],h['Access-Control-Allow-Origin'])
