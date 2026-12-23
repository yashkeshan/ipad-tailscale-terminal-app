import math,json
def o2l(L,C,h):
    a,b=C*math.cos(math.radians(h)),C*math.sin(math.radians(h))
    l,m,s=(L+.3963377774*a+.2158037573*b)**3,(L-.1055613458*a-.0638541728*b)**3,(L-.0894841775*a-1.291485548*b)**3
    return [4.0767416621*l-3.3077115913*m+.2309699292*s,-1.2684380046*l+2.6097574011*m-.3413193965*s,-.0041960863*l-.7034186147*m+1.707614701*s]
enc=lambda x:12.92*x if x<=.0031308 else 1.055*x**(1/2.4)-.055
dec=lambda x:x/12.92 if x<=.04045 else((x+.055)/1.055)**2.4
def ok(L,C,h):
    while True:
        r=o2l(L,C,h)
        if all(-1e-4<=x<=1.0001 for x in r) or C<=0: break
        C-=.002
    return '#%02x%02x%02x'%tuple(round(255*enc(min(1,max(0,x)))) for x in r)
rgb=lambda h:[int(h[i:i+2],16)/255 for i in(1,3,5)]
lin=lambda h:[dec(x) for x in rgb(h)]
lum=lambda h:sum(a*b for a,b in zip((.2126,.7152,.0722),lin(h)))
def cr(a,b):
    a,b=sorted((lum(a),lum(b)),reverse=True);return (a+.05)/(b+.05)
def lab(h):
    r,g,b=lin(h);l,m,s=[max(0,x)**(1/3) for x in(.4122214708*r+.5363325363*g+.0514459929*b,.2119034982*r+.6806995451*g+.1073969566*b,.0883024619*r+.2817188376*g+.6299787005*b)]
    return(.2104542553*l+.793617785*m-.0040720468*s,1.9779984951*l-2.428592205*m+.4505937099*s,.0259040371*l+.7827717662*m-.808675766*s)
H=[28,158,82,248,335,200]
def mk(name,dark,bg,fg,nL,nC,bL,bC,acc,sel,sep,blk,gry,wht,brt):
    n=[ok(nL,nC,h) for h in H]; b=[ok(bL,bC,h) for h in H]
    return dict(name=name,dark=dark,bg=ok(*bg),fg=ok(*fg),acc=ok(*acc),sel=ok(*sel),sep=ok(*sep),ansi=[ok(*blk)]+n+[ok(*wht)]+[ok(*gry)]+b+[ok(*brt)])
T={
'dawn':mk('Dawn',0,(.968,.018,82),(.375,.045,250),.505,.105,.565,.115,(.53,.115,55),(.90,.05,78),(.815,.035,78),(.375,.045,250),(.55,.03,250),(.50,.03,250),(.30,.045,250)),
'linen':mk('Linen',0,(.958,.006,95),(.37,.018,250),.50,.095,.56,.105,(.53,.10,55),(.885,.02,230),(.80,.008,95),(.37,.018,250),(.55,.012,250),(.50,.012,250),(.30,.018,250)),
'dusk':mk('Dusk',1,(.245,.036,248),(.895,.026,84),.755,.095,.82,.085,(.80,.115,72),(.36,.055,248),(.42,.045,248),(.33,.04,248),(.64,.03,248),(.84,.024,84),(.94,.02,84)),
'moss':mk('Moss',1,(.255,.018,165),(.885,.022,105),.755,.085,.82,.075,(.80,.10,85),(.37,.035,165),(.425,.022,165),(.34,.02,165),(.645,.02,150),(.835,.02,105),(.93,.018,105)),
'ember':mk('Ember',1,(.225,.014,55),(.855,.038,78),.735,.085,.80,.08,(.775,.115,65),(.35,.035,50),(.40,.022,55),(.32,.018,55),(.625,.025,65),(.80,.034,78),(.90,.034,80)),
}
def polar(c,h): r=math.radians(h);return c*math.cos(r),c*math.sin(r)
def back(L,a,b): return ok(L,math.hypot(a,b),math.degrees(math.atan2(b,a)))
def drift(h,w,dL,to=None,add=(0,0)):
    """Mix a colour's tint towards a warm one, keeping its lightness but for a small drop."""
    if w<=0:return h
    L,a,b=lab(h)
    if to:a,b=a+(to[0]-a)*w,b+(to[1]-b)*w
    return back(L-dL*w,a+add[0]*w,b+add[1]*w)
def fix(c,bg,ratio):
    t=ok(1,0,0) if lum(bg)<.18 else '#000000'
    for s in range(21):
        k='#%02x%02x%02x'%tuple(round(255*(a+(b-a)*s/20)) for a,b in zip(rgb(c),rgb(t)))
        if cr(k,bg)>=ratio:return k
    return k
def warmed(t,w):
    f=dict(t);dark=t['dark']
    ground=polar(.016,55) if dark else polar(.034,78)
    f['bg']=drift(t['bg'],w,.018 if dark else .035,ground)
    f['fg']=fix(drift(t['fg'],w,.03 if dark else -.01,polar(.038,78) if dark else polar(.03,60)),f['bg'],7)
    f['sel']=drift(t['sel'],w,.01,polar(.035,50) if dark else polar(.055,75))
    f['sep']=drift(t['sep'],w,.01 if dark else .035,polar(.022,55) if dark else polar(.038,75))
    f['acc']=fix(drift(t['acc'],w,.02 if dark else .01),f['bg'],4.5)
    f['ansi']=[fix(drift(c,w,.02 if dark else .012,add=(.006,.016)),f['bg'],1 if i==0 else 4 if i==8 else 4.5) for i,c in enumerate(t['ansi'])]
    return f
if __name__=='__main__':
    for k,t in T.items():
        print(k,t['bg'],t['fg'],'acc',t['acc'],'sel',t['sel'],'sep',t['sep'],'\n   ',' '.join(t['ansi']))
        for K in(0,.3,.6,1):
            w=warmed(t,K);c=[cr(x,w['bg']) for x in w['ansi'][1:7]]
            L=[lab(x) for x in w['ansi'][1:7]];d=min(math.dist(a,b) for i,a in enumerate(L) for b in L[i+1:])
            print('   %.1f fg %.1f colours %.1f-%.1f grey %.1f accent %.1f sel %.1f sep %.2f closest %.3f'%(K,cr(w['fg'],w['bg']),min(c),max(c),cr(w['ansi'][8],w['bg']),cr(w['acc'],w['bg']),cr(w['fg'],w['sel']),cr(w['sep'],w['bg']),d))
