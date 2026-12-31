"""Команда «Лови» для iPhone (приложение «Команды»). Файл собирается с нуля, без сторонних команд."""
import plistlib, uuid, sys
UA='Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/605.1.15'
A=[]; P='is.workflow.actions.'
def ref(u,name='Результат'): return {'Type':'ActionOutput','OutputUUID':u,'OutputName':name}
def var(n): return {'Type':'Variable','VariableName':n}
INPUT={'Type':'ExtensionInput'}; ITEM=var('Repeat Item')
def att(r): return {'Value':r,'WFSerializationType':'WFTextTokenAttachment'}
def tok(*parts):
    s='';m={}
    for p in parts:
        if isinstance(p,str): s+=p
        else: m['{%d, 1}'%len(s)]=p; s+='\ufffc'
    return {'Value':{'string':s,'attachmentsByRange':m},'WFSerializationType':'WFTextTokenString'}
def do(i,**k):
    u=str(uuid.uuid4()).upper(); k['UUID']=u; A.append({'WFWorkflowActionIdentifier':P+i,'WFWorkflowActionParameters':k}); return ref(u)
def setv(n,r): do('setvariable',WFVariableName=n,WFInput=att(r))
class If:
    def __init__(s,r,cond,**k): s.r,s.c,s.k=r,cond,k
    def __enter__(s):
        s.g=str(uuid.uuid4()).upper(); A.append({'WFWorkflowActionIdentifier':P+'conditional','WFWorkflowActionParameters':dict(GroupingIdentifier=s.g,WFControlFlowMode=0,WFCondition=s.c,WFInput={'Type':'Variable','Variable':att(s.r)},**s.k)})
    def __exit__(s,*a): A.append({'WFWorkflowActionIdentifier':P+'conditional','WFWorkflowActionParameters':dict(GroupingIdentifier=s.g,WFControlFlowMode=2,UUID=str(uuid.uuid4()).upper())})
class Each:
    def __init__(s,r): s.r=r
    def __enter__(s):
        s.g=str(uuid.uuid4()).upper(); A.append({'WFWorkflowActionIdentifier':P+'repeat.each','WFWorkflowActionParameters':dict(GroupingIdentifier=s.g,WFControlFlowMode=0,WFInput=att(s.r))})
    def __exit__(s,*a): A.append({'WFWorkflowActionIdentifier':P+'repeat.each','WFWorkflowActionParameters':dict(GroupingIdentifier=s.g,WFControlFlowMode=2,UUID=str(uuid.uuid4()).upper())})
def headers(**h): return {'Value':{'WFDictionaryFieldValueItems':[{'WFItemType':0,'WFKey':tok(k.replace('_','-')),'WFValue':tok(v)} for k,v in h.items()]},'WFSerializationType':'WFDictionaryFieldValue'}
def get(r,ref='https://www.tiktok.com/',**extra): return do('downloadurl',WFURL=tok(r),WFHTTPMethod='GET',ShowHeaders=True,WFHTTPHeaders=headers(User_Agent=UA,Referer=ref,Accept_Language='ru,en;q=0.8',Accept='text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',Sec_Fetch_Mode='navigate',Sec_Fetch_Dest='document',Sec_Fetch_Site='none',**extra))
def value(r,key): return do('getvalueforkey',WFInput=att(r),WFDictionaryKey=key,WFGetDictionaryValueType='Value')
def first(r,w='First Item'): return do('getitemfromlist',WFInput=att(r),WFItemSpecifier=w)
def stop(t): do('alert',WFAlertActionTitle='Лови',WFAlertActionMessage=t,WFAlertActionCancelButtonShown=False); do('exit')
HAS,NONE,CONTAINS,NOTCONTAINS,GREATER=100,101,99,999,2

src=do('gettext',WFTextActionText=tok(INPUT,'\n',do('getclipboard')))
# Кнопка «Разрешить всё» на странице: сразу вызывает все запросы iPhone, чтобы потом он не спрашивал
with If(src,CONTAINS,WFConditionalActionString='lovi-allow'):
    get('https://www.tiktok.com/robots.txt'); get('https://www.instagram.com/robots.txt')
    do('savetocameraroll',WFInput=att(get('https://lisan-arabic.github.io/lisan/lovi/ios/ready.jpg')))
    do('notification',WFNotificationActionTitle='Лови готова',WFNotificationActionBody='Скопируйте ссылку в TikTok или Instagram.'); do('exit')
link=do('gettext',WFTextActionText=tok(first(do('detect.link',WFInput=att(src)))))
# Автозапуск срабатывает при каждом выходе из TikTok, поэтому без ссылки молча заканчиваем
ours=do('text.match',WFMatchTextPattern='https?://\\S*(tiktok|instagram)\\.com\\S*/(video|photo|reel|reels|p|tv|share|t)/\\S+|https?://(vm|vt)\\.tiktok\\.com/\\S+',text=tok(link))
with If(ours,NONE): do('exit')
def page_text(r): return do('gettext',WFTextActionText=tok(do('setitemname',WFInput=att(r),WFName='page.txt',WFDontIncludeFileExtension=True)))
def finish(what):
    do('setclipboard',WFInput=att(do('gettext',WFTextActionText=' ')))  # чтобы не скачать то же самое второй раз
    do('notification',WFNotificationActionTitle='Поймал!',WFNotificationActionBody=what+' уже в приложении «Фото».')
def fail(t): do('notification',WFNotificationActionTitle='Лови',WFNotificationActionBody=t); do('exit')

with If(link,CONTAINS,WFConditionalActionString='instagram.com'):
    html=page_text(get(link,ref='https://www.instagram.com/'))
    m=do('text.match',WFMatchTextPattern='"video_versions":\\[\\{[^\\]]*?"url":"([^"]+)"',text=tok(html))
    with If(m,NONE): fail('Instagram не отдал видео. Возможно, это фото или закрытый аккаунт.')
    # адрес записан с экранированием, словарь его расшифрует
    d=do('detect.dictionary',WFInput=att(do('gettext',WFTextActionText=tok('{"u":"',do('text.match.getgroup',matches=att(first(m)),WFGroupIndex=1),'"}'))))
    do('savetocameraroll',WFInput=att(do('setitemname',WFInput=att(get(value(d,'u'),ref='https://www.instagram.com/')),WFName='Lovi.mp4',WFDontIncludeFileExtension=True)))
    finish('Видео'); do('exit')

full=do('gettext',WFTextActionText=tok(do('url.expand',URL=tok(link))))
page=get(do('text.replace',WFInput=tok(full),WFReplaceTextFind='/photo/',WFReplaceTextReplace='/video/'))
html=page_text(page)
m=do('text.match',WFMatchTextPattern='__UNIVERSAL_DATA_FOR_REHYDRATION__"[^>]*>([\\s\\S]*?)</script>',text=tok(html))
with If(m,NONE): fail('TikTok не ответил. Скопируйте ссылку ещё раз.')
raw=do('text.match.getgroup',matches=att(m),WFGroupIndex=1)
data=do('detect.dictionary',WFInput=att(do('text.replace',WFInput=tok(raw),WFReplaceTextFind='"webapp.video-detail"',WFReplaceTextReplace='"vd"')))
item=value(data,'__DEFAULT_SCOPE__.vd.itemInfo.itemStruct')
with If(item,NONE): fail('TikTok не показывает этот ролик: он удалён, закрыт или доступен только после входа.')
setv('Ширина',do('number',WFNumberActionNumber='0'))
pics=value(item,'imagePost.images')
with If(pics,HAS):
    with Each(pics): do('savetocameraroll',WFInput=att(get(first(value(ITEM,'imageURL.urlList')))))
    finish('Фото'); do('exit')
with Each(value(item,'video.bitrateInfo')):
    w=value(ITEM,'PlayAddr.Width')
    with If(w,GREATER,WFNumberValue=att(var('Ширина'))): setv('Ширина',w); setv('Адреса',value(ITEM,'PlayAddr.UrlList'))
# У ролика несколько адресов, и часть отвечает отказом. Берём начало файла: mp4 начинается с трёх нулей, в base64 это AAAA
def probe(r):
    with If(var('Адрес'),NONE):
        t=do('base64encode',WFInput=att(get(r,Range='bytes=0-99')),WFEncodeMode='Encode',WFBase64LineBreakMode='None')
        with If(do('text.match',WFMatchTextPattern='^AAAA',text=tok(t)),HAS): setv('Адрес',r)
with If(var('Адреса'),HAS):
    probe(first(var('Адреса'),'Last Item'))
    with Each(var('Адреса')): probe(ITEM)
probe(value(item,'video.playAddr'))
with If(var('Адрес'),NONE): fail('TikTok не отдал файл. Скопируйте ссылку ещё раз.')
do('savetocameraroll',WFInput=att(do('setitemname',WFInput=att(get(var('Адрес'))),WFName='Lovi.mp4',WFDontIncludeFileExtension=True)))
finish('Видео')
W={'WFWorkflowActions':A,'WFWorkflowIcon':{'WFWorkflowIconStartColor':4274264319,'WFWorkflowIconGlyphNumber':59693},'WFWorkflowClientVersion':'2607.0.2','WFWorkflowMinimumClientVersion':900,'WFWorkflowMinimumClientVersionString':'900','WFWorkflowImportQuestions':[],'WFWorkflowTypes':['ActionExtension','WFWorkflowTypeShowInSearch'],'WFWorkflowInputContentItemClasses':['WFURLContentItem','WFStringContentItem','WFSafariWebPageContentItem'],'WFWorkflowOutputContentItemClasses':[],'WFWorkflowHasShortcutInputVariables':True,'WFWorkflowHasOutputFallback':False,'WFWorkflowNoInputBehavior':{'Name':'WFWorkflowNoInputBehaviorGetClipboard','Parameters':{}},'WFQuickActionSurfaces':[]}
plistlib.dump(W,open('Lovi_unsigned.shortcut','wb'),fmt=plistlib.FMT_BINARY); print(len(A),'действий')

# iOS 27: автозапуск вложен в саму команду, человеку остаётся включить переключатель
W['WFWorkflowTriggers']=[{'WFTriggerIdentifier':'WFAppInFocusTrigger','WFTriggerSerializedParameters':{'WFSelectedApps':{'BundleIdentifier':b,'Name':n},'WFAppState':'closed'},'WFTriggerUUID':str(uuid.uuid4()).upper()} for b,n in (('com.zhiliaoapp.musically','TikTok'),('com.burbn.instagram','Instagram'))]
plistlib.dump(W,open('Lovi27_unsigned.shortcut','wb'),fmt=plistlib.FMT_BINARY)
