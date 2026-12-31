import plistlib,re,json
W=plistlib.load(open('Lovi_unsigned.shortcut','rb'))['WFWorkflowActions']
class Exit(Exception): pass
def run(inp,site,clip=''):
    V={};O={};log=[]
    def R(r):
        t=r['Type']; return inp if t=='ExtensionInput' else O.get(r['OutputUUID']) if t=='ActionOutput' else V.get(r['VariableName'])
    def T(x):
        if isinstance(x,str): return x
        v=x['Value']
        if 'string' not in v: return R(v)
        s=v['string']; o='';i=0
        for i,c in enumerate(s): o+=(str(R(v['attachmentsByRange']['{%d, 1}'%i]) or '') if c=='\ufffc' else c)
        return o
    def path(d,k):
        for p in k.split('.'): d=d.get(p) if isinstance(d,dict) else None
        return d
    def end(i):
        g=W[i]['WFWorkflowActionParameters']['GroupingIdentifier']; return next(j for j in range(i+1,len(W)) if W[j]['WFWorkflowActionParameters'].get('GroupingIdentifier')==g)
    def block(i,e):
        while i<e:
            n=W[i]['WFWorkflowActionIdentifier'].replace('is.workflow.actions.',''); p=W[i]['WFWorkflowActionParameters']; r=None
            if n=='conditional':
                j=end(i); x=R(p['WFInput']['Variable']['Value']); c=p['WFCondition']; emp=x in(None,'',[],{})
                ok={100:not emp,101:emp,99:p.get('WFConditionalActionString','') in str(x),999:p.get('WFConditionalActionString','') not in str(x)}.get(c)
                if c==2: ok=float(x)>float(T(p['WFNumberValue']))
                if ok: block(i+1,j)
                i=j+1; continue
            if n=='repeat.each':
                j=end(i)
                for it in T(p['WFInput']) or []: V['Repeat Item']=it; block(i+1,j)
                i=j+1; continue
            if n=='detect.link': r=re.findall(r'https?://\S+',str(T(p['WFInput'])))
            elif n=='getitemfromlist': x=T(p['WFInput']); r=x if isinstance(x,re.Match) else (x or [None])[-1 if p.get('WFItemSpecifier')=='Last Item' else 0]
            elif n=='gettext': r=T(p['WFTextActionText'])
            elif n=='url.expand': r=site['go'](T(p['URL']))
            elif n=='text.replace': r=T(p['WFInput']).replace(p['WFReplaceTextFind'],p['WFReplaceTextReplace'])
            elif n=='downloadurl': r=site['get'](T(p['WFURL']))
            elif n=='base64encode': r='AAAAIGZ0' if str(T(p['WFInput'])).startswith('ФАЙЛ') else 'PEhUTUw='
            elif n=='setitemname': r=T(p['WFInput'])
            elif n=='text.match': r=re.search(p['WFMatchTextPattern'],T(p['text']) or '')
            elif n=='text.match.getgroup': r=T(p['matches']).group(1)
            elif n=='detect.dictionary': r=json.loads(T(p['WFInput']))
            elif n=='getvalueforkey': r=path(T(p['WFInput']),p['WFDictionaryKey'])
            elif n=='getclipboard': r=clip
            elif n=='number': r=0
            elif n=='setvariable': V[p['WFVariableName']]=T(p['WFInput'])
            elif n=='savetocameraroll': log.append('сохранено '+str(T(p['WFInput'])))
            elif n=='notification': log.append(p['WFNotificationActionBody'])
            elif n=='setclipboard': log.append('буфер очищен')
            elif n=='alert': log.append('окно: '+p['WFAlertActionMessage'])
            elif n=='exit': raise Exit
            else: raise SystemExit('нет '+n)
            O[p['UUID']]=r; i+=1
    try: block(0,len(W))
    except Exit: pass
    return log
B=lambda w,u:{'PlayAddr':{'Width':w,'UrlList':['403',u]}}
def pg(s): return '<script id="__UNIVERSAL_DATA_FOR_REHYDRATION__" type="application/json">'+json.dumps({'__DEFAULT_SCOPE__':{'webapp.video-detail':s}})+'</script>'
def site(h,to='https://www.tiktok.com/@a/video/5'): return {'go':lambda u:to,'get':lambda u:h if '/video/5' in u else '<HTML>' if u in('403',None,'') else 'ФАЙЛ '+u}
it=lambda **k:pg({'itemInfo':{'itemStruct':k}})
V=dict(bitrateInfo=[B(720,'h264-720'),B(1080,'1080'),B(576,'576')],playAddr='play'); L='https://vm.tiktok.com/ZM/'
for n,i,s in [('видео',L,site(it(video=V))),('текст вокруг','Смотри '+L+' круто',site(it(video=V))),('без списка',L,site(it(video={'bitrateInfo':[],'playAddr':'play'}))),('все отказали',L,site(it(video={'bitrateInfo':[],'playAddr':'403'}))),('фото',L,site(it(imagePost={'images':[{'imageURL':{'urlList':['p1']}},{'imageURL':{'urlList':['p2']}}]},video={}),'https://www.tiktok.com/@a/photo/5')),('заглушка',L,site('<html>wait')),('удалено',L,site(pg({'statusCode':10204}))),('инста','https://www.instagram.com/reel/x/?igsh=1',dict(go=None,get=lambda u:'<a>{"video_versions":[{"type":101,"url":"https:\\/\\/x.cdn\\/v.mp4?a=1\\u0026b=2"}]}' if '/reel/' in u else 'ФАЙЛ '+u)),('инста фото','https://www.instagram.com/p/x/',site('нет')),('профиль','https://www.tiktok.com/@user',site('')),('чужая','https://ya.ru/video/1',site('')),('пусто','привет',site(''))]: print(n,'→',run(i,s))

print('из буфера →',run('',site(it(video=V)),L)); print('разрешения →',run('lovi-allow',site('')))
