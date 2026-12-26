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
    dk=mat('cap',srgb('#141416'),.42,0,.2)
    fm=mat('fil',srgb(J['color']),.16,0,.6)
    g=bpy.data.materials.new('glass');g.use_nodes=True;nt=g.node_tree;nt.nodes.clear()
    o=nt.nodes.new('ShaderNodeOutputMaterial');mx=nt.nodes.new('ShaderNodeMixShader');tr=nt.nodes.new('ShaderNodeBsdfTransparent');gl=nt.nodes.new('ShaderNodeBsdfGlossy');lw=nt.nodes.new('ShaderNodeLayerWeight')
    tr.inputs[0].default_value=(.86,.86,.88,1);gl.inputs['Roughness'].default_value=.13;lw.inputs[0].default_value=.22
    nt.links.new(lw.outputs['Fresnel'],mx.inputs[0]);nt.links.new(tr.outputs[0],mx.inputs[1]);nt.links.new(gl.outputs[0],mx.inputs[2]);nt.links.new(mx.outputs[0],o.inputs[0])
    def Z(ob):ob.rotation_euler=(math.pi/2,0,0);return ob
    def shell(R,z0,zs,zt,rn,c):
        p=[(0.001,z0)]
        for k in range(9):
            t=math.radians(-90+90*k/8);p.append((R-c+c*math.cos(t),z0+c+c*math.sin(t)))
        for k in range(17):
            u=k/16;e=u*u*(3-2*u);p.append((R+(rn-R)*e,zs+(zt-zs)*u))
        return p
    def openlathe(name,prof,m,seg=160):
        n=len(prof);v=[];f=[]
        for i in range(seg):
            q=2*math.pi*i/seg
            for r,z in prof:v.append((r*math.cos(q),r*math.sin(q),z))
        for i in range(seg):
            for j in range(n-1):
                f.append((i*n+j,((i+1)%seg)*n+j,((i+1)%seg)*n+j+1,i*n+j+1))
        me=bpy.data.meshes.new(name);me.from_pydata(v,[],f);me.update()
        ob=bpy.data.objects.new(name,me);bpy.context.collection.objects.link(ob);me.materials.append(m)
        for x in me.polygons:x.use_smooth=True
        ob.modifiers.new('b','EDGE_SPLIT').split_angle=math.radians(40);return ob
    openlathe('body',shell(.44,-1.0,.42,.68,.21,.07)+[(.21,.74)],g)
    if J['level']>0:
        top=-.955+(1.36)*J['level']
        openlathe('liq',[(r,z) for r,z in shell(.415,-.965,.40,.66,.19,.06) if z<top]+[(.4149 if top<.42 else .40,top-.006),(.405 if top<.42 else .39,top),(.001,top)],fm)
    cp=[(.001,.70),(.262,.70)]
    openlathe('cap',[(.262,.695),(.268,.70),(.268,.955),(.256,.972),(.001,.972)],dk)
    for k in range(48):
        q=2*math.pi*k/48;bpy.ops.mesh.primitive_cylinder_add(radius=.007,depth=.22,vertices=10,location=(.268*math.cos(q),.268*math.sin(q),.825));bpy.context.object.data.materials.append(dk)
    W0=bpy.data.worlds.new('w');S.world=W0;W0.use_nodes=True;W0.node_tree.nodes['Background'].inputs[0].default_value=(1,1,1,1);W0.node_tree.nodes['Background'].inputs[1].default_value=J.get('amb',.04)
    for l in J['lights']:area(*l)
    cam=bpy.data.cameras.new('c');cam.lens=J.get('lens',95);co=bpy.data.objects.new('c',cam);bpy.context.collection.objects.link(co);S.camera=co
    az,el,d=J['cam'];az=math.radians(az);el=math.radians(el)
    co.location=(d*math.sin(az)*math.cos(el),-d*math.cos(az)*math.cos(el),d*math.sin(el))
    tg=Vector(J.get('target',(0,0,0)));co.rotation_euler=(tg-co.location).to_track_quat('-Z','Y').to_euler()
    S.render.filepath=J['out'];bpy.ops.render.render(write_still=True)
