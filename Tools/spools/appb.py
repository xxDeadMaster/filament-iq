import json,sys
D=[[(-3,-1.5,3.2),1.0,260,(1,1,1),3.5],[(3.8,.6,2.4),.8,300,(1,1,1),3.5],[(3,-3.5,.2),1.4,45,(1,1,1),2.5]]
J=[]
for i in list(range(10,-1,-1)):
    for c,h in(('b','#000000'),('w','#FFFFFF')):
        J.append(dict(size=[920,920],spp=20,color=h,rough=.24,level=i/10,cam=[30,9,6.4],lights=D,out=f'app/r{c}{i}.png'))
print(json.dumps(J))
