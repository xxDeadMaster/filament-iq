import bpy,math,sys,json
from mathutils import Vector
# args: json list of jobs
jobs=json.loads(sys.argv[1])
def srgb(h):
    c=[int(h[i:i+2],16)/255 for i in(1,3,5)]
    return tuple((x/12.92 if x<=.04045 else((x+.055)/1.055)**2.4) for x in c)+(1,)
def mat(n,c,rough,metal=0,coat=0,aniso=0,sheen=0,spec=.5):
    m=bpy.data.materials.new(n);m.use_nodes=True;b=m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value=c;b.inputs['Roughness'].default_value=rough;b.inputs['Metallic'].default_value=metal
    b.inputs['Coat Weight'].default_value=coat;b.inputs['Coat Roughness'].default_value=.12;return m
def lathe(name,prof,m,seg=192):
    # prof: (r,y) closed ring
    n=len(prof);v=[];f=[]
    for i in range(seg):
        a=2*math.pi*i/seg
        for r,y in prof:v.append((r*math.cos(a),y,r*math.sin(a)))
    for i in range(seg):
        for j in range(n):
            a=i*n+j;b=i*n+(j+1)%n;c=((i+1)%seg)*n+(j+1)%n;d=((i+1)%seg)*n+j;f.append((a,b,c,d))
    me=bpy.data.meshes.new(name);me.from_pydata(v,[],f);me.update()
    o=bpy.data.objects.new(name,me);bpy.context.collection.objects.link(o);me.materials.append(m)
    for p in me.polygons:p.use_smooth=True
    o.modifiers.new('b','EDGE_SPLIT').split_angle=math.radians(40)
    return o
def rr(r0,r1,y0,y1,c):
    p=[]
    for cx,cy,a0 in((r1-c,y0+c,-90),(r1-c,y1-c,0),(r0+c,y1-c,90),(r0+c,y0+c,180)):
        for k in range(5):
            a=math.radians(a0+22.5*k);p.append((cx+c*math.cos(a),cy+c*math.sin(a)))
    return p
def area(loc,size,power,col=(1,1,1),sy=None):
    l=bpy.data.lights.new('l','AREA');l.energy=power;l.color=col;l.size=size
    if sy:l.shape='RECTANGLE';l.size_y=sy
    o=bpy.data.objects.new('l',l);o.location=loc;bpy.context.collection.objects.link(o)
    o.rotation_euler=(Vector((0,0,0))-Vector(loc)).to_track_quat('-Z','Y').to_euler();return o
for J in jobs:
    bpy.ops.wm.read_factory_settings(use_empty=True);S=bpy.context.scene
    S.render.engine='CYCLES';S.cycles.device='CPU';S.cycles.samples=J.get('spp',48);S.cycles.use_denoising=True
    S.cycles.max_bounces=6;S.render.film_transparent=True
    S.render.resolution_x,S.render.resolution_y=J['size'];S.render.image_settings.color_mode='RGBA'
    S.view_settings.view_transform='AgX';S.view_settings.look=J.get('look','AgX - Medium High Contrast')
    S.view_settings.exposure=J.get('exp',0)
    fl=mat('flange',srgb(J.get('flange','#17181B')),J.get('frough',.38),J.get('fmetal',0),.25)
    fm=mat('fil',srgb(J['color']),J.get('rough',.27),J.get('metal',0),.5)
    dk=mat('hub',srgb('#0A0A0B'),.5)
    # units: 1 = 100 mm. width 66 mm
    w=.33;t=.035
    for s in(-1,1):
        y0,y1=(w-t,w) if s>0 else(-w,-w+t)
        o=lathe('fl',rr(.27,1.0,y0,y1,.012),fl)
        # recessed ring and windows
        if J.get('windows',True):
            for k in range(6):
                a=2*math.pi*k/6+.26
                bpy.ops.mesh.primitive_cylinder_add(radius=.115,depth=.3,vertices=64,location=(.635*math.cos(a),(y0+y1)/2,.635*math.sin(a)),rotation=(math.pi/2,0,0))
                c=bpy.context.object;c.hide_render=True;m=o.modifiers.new('w','BOOLEAN');m.object=c;m.operation='DIFFERENCE';m.solver='EXACT'
            b=o.modifiers.new('bv','BEVEL');b.width=.006;b.segments=3;b.limit_method='ANGLE';b.angle_limit=math.radians(50)
        if J.get('rings',True):
            lathe('lip',rr(.985,1.012,y0-.004,y1+.004,.010),fl)
            lathe('lip2',rr(.262,.300,y0-.010 if s<0 else y0,y1 if s<0 else y1+.010,.008),fl)
    lathe('hub',rr(.262,.40,-w+.01,w-.01,.01),dk)
    R=.42+.50*J['level'];fr=.0088
    lathe('core',rr(.38,R-fr*.9,-w+t+.002,w-t-.002,.004),fm)
    W=2*(w-t)-2*fr;turns=int(W/(2*fr*1.02));N=turns*150
    cu=bpy.data.curves.new('h','CURVE');cu.dimensions='3D';cu.bevel_depth=fr;cu.bevel_resolution=5;cu.use_fill_caps=True
    sp=cu.splines.new('POLY');sp.points.add(N)
    for i in range(N+1):
        a=2*math.pi*i/150;y=-W/2+W*i/N;sp.points[i].co=((R)*math.cos(a),y,(R)*math.sin(a),1)
    ho=bpy.data.objects.new('h',cu);bpy.context.collection.objects.link(ho);cu.materials.append(fm);sp.use_smooth=True
    W0=bpy.data.worlds.new('w');S.world=W0;W0.use_nodes=True;W0.node_tree.nodes['Background'].inputs[0].default_value=(1,1,1,1);W0.node_tree.nodes['Background'].inputs[1].default_value=J.get('amb',.04)
    for l in J['lights']:area(*l)
    cam=bpy.data.cameras.new('c');cam.lens=J.get('lens',95);co=bpy.data.objects.new('c',cam);bpy.context.collection.objects.link(co);S.camera=co
    az,el,d=J['cam'];az=math.radians(az);el=math.radians(el)
    co.location=(d*math.sin(az)*math.cos(el),-d*math.cos(az)*math.cos(el),d*math.sin(el))
    tg=Vector(J.get('target',(0,0,0)));co.rotation_euler=(tg-co.location).to_track_quat('-Z','Y').to_euler()
    S.render.filepath=J['out'];bpy.ops.render.render(write_still=True)
