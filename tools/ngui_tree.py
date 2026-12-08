import json,sys
def p(n,d=0,maxd=9):
    w=n.get('widget'); s=''
    if w:
        s=' [%s %dx%d d%d p%d %s]'%(w['type'][2:],w['w'],w['h'],w['depth'],w['pivot'], (w.get('atlas'),w.get('sprite')) if w['type']=='UISprite' else repr(w.get('text',''))[:40])
    if 'panel' in n: s+=' {panel d%d clip%d}'%(n['panel']['depth'],n['panel']['clipping'])
    if 'ui_anchor' in n: s+=' {anchor side%d}'%n['ui_anchor']['side']
    if 'stretch' in n: s+=' {stretch}'
    if 'collider' in n: s+=' {btn}'
    sc=[x for x in n.get('scripts',[]) if x not in('UIPlaySoundEx','UIPlaySound','UIButtonColor','UIEventTrigger')]
    if sc: s+=' '+','.join(sc)
    print('  '*d+('' if n['active'] else '#')+n['name']+' @%s'%n['pos']+s)
    if d<maxd:
        for c in n.get('children',[]): p(c,d+1,maxd)
for r in json.load(open(sys.argv[1])): p(r, 0, int(sys.argv[2]) if len(sys.argv)>2 else 9)
