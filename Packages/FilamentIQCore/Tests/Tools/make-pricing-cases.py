# Independent implementation of the documented rules, with exact fractions.
import json,random,math,uuid,sys
from fractions import Fraction as F
from decimal import Decimal
random.seed(20261223)
def hu(x): # half away from zero, x>=0
    return math.floor(x+F(1,2))
def dec(lo,hi,p): return str(Decimal(random.randint(int(lo*10**p),int(hi*10**p)))/Decimal(10**p))
PL={'USD':2,'JPY':0,'KWD':3}
def price(c,q,p,cur):
    s=10**PL[cur];cost=F(c,s);m=p['mode'];disc=F(0);exact=True
    if m in('markup','targetMargin'):
        t=cost*(1+F(p['markup'])) if m=='markup' else cost/(1-F(p['targetMargin']))
        el=[(d['minimumQuantity'],F(d['rate'])) for d in p['discounts'] if d['minimumQuantity']<=q]
        if el:disc=max(el)[1]
        u=t/q*(1-disc);r=p['rounding'];st={'upTo5Cents':F(5,100),'upTo10Cents':F(1,10),'upTo50Cents':F(1,2),'upToWhole':F(1),'upTo5Whole':F(5)}.get(r)
        v=u
        if u>0:
            if st:v=math.ceil(u/st)*st
            elif r=='endIn99' and PL[cur]>=2:v=math.ceil(u+F(1,100))-F(1,100)
        um=hu(v*s)
        if um==0 and u>0:um=1
        pm=um*q
    elif m=='fixedPiecePrice':um=hu(F(p['fixedPrice'])*s);pm=um*q
    else:pm=hu(F(p['fixedPrice'])*s);um=hu(F(p['fixedPrice'])/q*s);exact=pm%q==0
    tax=hu(F(pm)*F(p['taxRate']))
    return dict(unit=um,price=pm,profit=pm-c,tax=tax,total=pm+tax,exact=exact)
def waste(a,pol,rate):
    k={'alreadyIncluded':[],'material':['material','supports'],'materialAndMachine':['material','supports','electricity','printer'],'everything':list(a)}[pol]
    return hu(F(sum(a[x] for x in k))*F(rate))
def machine(): return dict(name='',watts=dec(0,400,0),electricityRate=dec(0,1,4),hourlyRate=dec(0,5,4),rateIncludesMaintenance=random.random()<.5)
def common(): return dict(quantity=random.choice([1,1,2,3,7,12,50,250]),basis=random.choice(['wholeJob','perPiece']),machine=machine(),printingHours=dec(0,40,2),laborRate=dec(0,80,2),wastePolicy=random.choice(['alreadyIncluded','material','materialAndMachine','everything']),wasteRate=dec(0,.3,4))
def uid():return str(uuid.UUID(int=random.getrandbits(128),version=4)).upper()
out=[]
for i in range(160):
    cur=random.choice(['USD','USD','JPY','KWD']);s=10**PL[cur];j=common();q=j['quantity'];k=q if j['basis']=='perPiece' else 1
    mach=j['machine'];h=F(j['printingHours'])*k
    a={'electricity':hu(F(mach['watts'])/1000*h*F(mach['electricityRate'])*s),'printer':hu(h*F(mach['hourlyRate'])*s)}
    kind='fdm' if i%2==0 else 'resin'
    if kind=='fdm':
        j['materials']=[];mat=F(0)
        for _ in range(random.randint(0,4)):
            u=dict(id=uid(),name='',pricePerKilogram=dec(5,90,2),unit=random.choice(['grams','grams','meters']),amount=dec(0,900,2),density=dec(1,1.4,3),diameter=random.choice(['1.75','2.85']))
            j['materials'].append(u);g=F(u['amount'])
            if u['unit']=='meters':
                pi=F('3.14159265358979323846264338327950288419');g=g*pi*(F(u['diameter'])/2)**2*F(u['density'])
            mat+=g*k/1000*F(u['pricePerKilogram'])
        for f in('designHours','slicingHours','postProcessingHours','additionalHours'):j[f]=dec(0,3,2)
        for f in('hardware','packaging','finishing','maintenance','miscellaneous'):j[f]=dec(0,12,2)
        a['material']=hu(mat*s);a['supports']=0
        a['labor']=hu((F(j['designHours'])+F(j['slicingHours'])+F(j['additionalHours'])+F(j['postProcessingHours'])*k)*F(j['laborRate'])*s)
        ex=sum(F(j[f]) for f in('hardware','packaging','finishing','miscellaneous'))+(0 if mach['rateIncludesMaintenance'] else F(j['maintenance']))
        a['consumables']=0;a['extras']=hu(ex*k*s)
    else:
        j['resins']=[];mat=vol=F(0)
        for _ in range(random.randint(0,3)):
            u=dict(id=uid(),name='',bottlePrice=dec(15,120,2),bottleMilliliters=random.choice(['500','1000','909']),unit=random.choice(['milliliters','grams']),amount=dec(0,400,2),density=dec(1.05,1.25,3))
            j['resins'].append(u);ml=F(u['amount'])/(F(u['density']) if u['unit']=='grams' else 1)*k
            mat+=ml*F(u['bottlePrice'])/F(u['bottleMilliliters']);vol+=ml
        j['supportMilliliters']=dec(0,40,1)
        for f in('designHours','slicingHours','washingHours','curingHours','finishingHours','additionalHours'):j[f]=dec(0,2,2)
        for f in('alcohol','gloves','releaseFilm','otherConsumables','cleaning','packaging','miscellaneous'):j[f]=dec(0,6,2)
        a['material']=hu(mat*s);a['supports']=hu(mat/vol*F(j['supportMilliliters'])*k*s) if vol else 0
        a['labor']=hu((F(j['designHours'])+F(j['slicingHours'])+F(j['additionalHours'])+(F(j['washingHours'])+F(j['curingHours'])+F(j['finishingHours']))*k)*F(j['laborRate'])*s)
        a['consumables']=hu(sum(F(j[f]) for f in('alcohol','gloves','releaseFilm','otherConsumables','cleaning'))*k*s)
        a['extras']=hu((F(j['packaging'])+F(j['miscellaneous']))*k*s)
    a['waste']=waste(a,j['wastePolicy'],j['wasteRate']);tot=sum(a.values())
    p=dict(mode=random.choice(['markup','markup','targetMargin','targetMargin','fixedJobPrice','fixedPiecePrice']),markup=dec(0,2,4),targetMargin=dec(0,.9,4),fixedPrice=dec(0,500,2),rounding=random.choice(['none','none','upTo5Cents','upTo10Cents','upTo50Cents','upToWhole','upTo5Whole','endIn99']),taxRate=dec(0,.25,5),discounts=[dict(id=uid(),minimumQuantity=n,rate=dec(0,.4,3)) for n in random.sample([2,5,10,50,100],random.randint(0,3))])
    out.append(dict(kind=kind,currency=cur,job=json.dumps(j),pricing=p,costs=a,cost=tot,result=price(tot,q,p,cur)))
json.dump(out,open(sys.argv[1],'w'),indent=0);print(len(out),out[0]['cost'],out[1]['result'])
