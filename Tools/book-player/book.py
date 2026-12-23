# The book of Book's own player, and its desks (see README.md beside this file).
#   Blender -b --factory-startup -P book.py -- book  OUT FROM TO STEP WIDTH SAMPLES
#   Blender -b --factory-startup -P book.py -- still OUT WIDTH SAMPLES          (the shut book, close)
#   Blender -b --factory-startup -P book.py -- desk  OUT NAME WIDTH SAMPLES TEXTURES
#   Blender -b --factory-startup -P book.py -- path  OUT                        (where everything is, as JSON)
# One unit is 100 points of the app's stage. x right, y away from the reader, z up; the shut cover's middle is over 0, 0.
import bpy, bmesh, json, math, os, sys
from mathutils import Matrix, Vector

A = sys.argv[sys.argv.index('--') + 1:]
FRAMES = 204                       # 3.4 seconds at 60
W, H = 4.12, 5.60                  # the cover: the player's card
PW, PH = 3.98, 5.38                # a page
T, B = 1.06, 0.085                 # all its pages; a board
TOP = T + 2 * B
X0 = -W / 2                        # the spine
N, SEG = 68, 22                    # sheets on the front half, and bits along each
AREA = (26.0, 15.0)                # what the picture shows, at rest
EYE = 24.0                         # how far over the cover the eye is, at rest
LOOKS = 5.2                        # and how far towards the reader

def clamp(x): return max(0.0, min(1.0, x))
def ease(t): t = clamp(t); return t * t * (3 - 2 * t)
def easer(t): t = clamp(t); return t * t * t * (t * (t * 6 - 15) + 10)
def mix(a, b, t): return a + (b - a) * t

# ---------------------------------------------------------------- the movement

def board_angle(u):
    """Of the front board from the desk: pi open, 0 shut."""
    q = (u - 0.13) / 0.66
    if q <= 0: return math.pi
    # Heavy to lift, over the top at its fastest, then held up by the air under it.
    lift = 0.5 * pow(min(1, q * 2), 2.0) if q < 0.5 else 0.5 + 0.5 * (1 - pow(1 - clamp(q * 2 - 1), 1.75))
    a = math.pi * (1 - mix(lift, easer(q), 0.45))
    if q >= 1:
        s = (u - 0.79) / 0.12
        a = 0.016 * abs(math.sin(clamp(s) * math.pi * 2)) * pow(1 - clamp(s), 1.6) if s < 1 else 0.0
    return max(0.0, a)

def sheet(u, a):
    """The angle and the curl of a sheet of the front half; a: 0 at the opening, 1 against the board."""
    own = board_angle(u)
    # Past the top the pages fall ahead of the board, the ones at the opening first.
    late = ease((u - 0.33) / 0.16) * (1 - ease((u - 0.74) / 0.06))
    ahead = board_angle(min(1.0, u + 0.125 * (1 - a) ** 1.25 * late))
    angle = min(own, ahead)
    speed = clamp((board_angle(max(0, u - 0.01)) - board_angle(min(1, u + 0.01))) / 0.16)
    return angle, 0.62 * math.sin(max(0.0, min(math.pi, angle))) * speed * (0.35 + 0.65 * (1 - a)) * (0.25 + 0.75 * late)

def openness(u): return ease(board_angle(u) / math.pi * 1.6 - 0.6)

def camera_at(u):
    """Where the eye is, how far it leans back, and how its picture is shifted."""
    back = easer(u / 0.62)
    lean = math.radians(27) * (easer((u - 0.03) / 0.46) - easer((u - 0.50) / 0.46))
    over = easer((u - 0.30) / 0.60)
    dist = math.exp(mix(math.log(EYE / 3.3), math.log(EYE), back))
    aim = Vector((mix(X0, 0, over), mix(0, 0.0, over), mix(B + T / 2, TOP, over)))
    look = LOOKS * over
    eye = aim + Vector((0, -dist * math.sin(lean) - look, dist * math.cos(lean)))
    return eye, lean, look / AREA[0] * (EYE / dist), dist

# ---------------------------------------------------------------- shapes

def mesh(name, verts, faces, mats, which, uvs=None, smooth=True):
    m = bpy.data.meshes.new(name); m.from_pydata(verts, [], faces)
    for x in mats: m.materials.append(x)
    for p, k in zip(m.polygons, which): p.material_index = k; p.use_smooth = smooth
    if uvs:
        layer = m.uv_layers.new(name='uv')
        for p, quad in zip(m.polygons, uvs):
            for l, uv in zip(p.loop_indices, quad): layer.data[l].uv = uv
    m.update()
    o = bpy.data.objects.new(name, m); bpy.context.collection.objects.link(o)
    return o

def slab(name, low, high, half, mats, width, flip=0):
    """A sheet or a block of them: two curves in x and z, drawn along y."""
    n = len(low); v = []; f = []; k = []; uv = []
    for c in (low, high):
        for x, z in c: v += [(x, -half, z), (x, half, z)]
    s = [0.0]
    for i in range(1, n): s.append(s[-1] + math.dist(high[i - 1], high[i]))
    s = [x / (s[-1] or 1) for x in s]
    for i in range(n - 1):
        a, b = 2 * i, 2 * (i + 1); c, d = a + 2 * n, b + 2 * n
        f.append((a, a + 1, b + 1, b)); k.append(1); uv.append([(1 - s[i], 0), (1 - s[i], 1), (1 - s[i + 1], 1), (1 - s[i + 1], 0)])
        f.append((c, d, d + 1, c + 1)); k.append(1 if not flip else 1); uv.append([(s[i], 0), (s[i + 1], 0), (s[i + 1], 1), (s[i], 1)])
        f.append((a, b, d, c)); k.append(0); uv.append([(0, 0)] * 4)
        f.append((a + 1, c + 1, d + 1, b + 1)); k.append(0); uv.append([(0, 0)] * 4)
    e = 2 * (n - 1)
    f.append((e, e + 1, e + 1 + 2 * n, e + 2 * n)); k.append(0); uv.append([(0, 0)] * 4)
    f.append((0, 2 * n, 2 * n + 1, 1)); k.append(0); uv.append([(0, 0)] * 4)
    return mesh(name, v, f, mats, k, uv)

PIVOT = (X0, B + T / 2)

def at(angle, along, deep):
    """A point of the front half: `along` a page from the spine, `deep` from the opening towards the board."""
    c, s = math.cos(angle), math.sin(angle)
    return (PIVOT[0] + along * c - deep * s, PIVOT[1] + along * s + deep * c)

def dip(x, e): return 0.24 * e * math.exp(-x / 0.20)

def curve(u, a, extra):
    angle, curl = sheet(u, a); e = openness(u); deep = a * T / 2 + extra
    base = at(angle, 0, deep); pts = []; x, z = base
    step = PW / SEG
    for i in range(SEG + 1):
        s = i / SEG
        d = dip(s * PW, e) * (1 - a)
        pts.append((x, z - d))
        way = angle + curl * ((s + 0.5 / SEG) ** 1.3 - 0.18)
        x += step * math.cos(way); z += step * math.sin(way)
    floor = B + T / 2 + deep if angle < 1.2 else -9
    return [(px, max(pz, floor + 0.0)) for px, pz in pts]

def board(name, corner, mats, face):
    """A rounded board: `corner(along, across, up)` places it; the material `mats[1]` is on its outer face."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    for v in bm.verts: v.co = Vector(((v.co.x + 0.5) * W, v.co.y * H, (v.co.z + 0.5) * B))
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=0.022, segments=3, profile=0.6, affect='EDGES')
    layer = bm.loops.layers.uv.new('uv')
    for f in bm.faces:
        outer = f.normal.z > 0.6
        f.material_index = (1 if face and outer else 2 if f.normal.z < -0.9 else 0); f.smooth = True
        for l in f.loops: l[layer].uv = (l.vert.co.x / W, l.vert.co.y / H + 0.5)
    for v in bm.verts: v.co = Vector(corner(v.co.x, v.co.y, v.co.z))
    m = bpy.data.meshes.new(name); bm.to_mesh(m); bm.free()
    for x in mats: m.materials.append(x)
    o = bpy.data.objects.new(name, m); bpy.context.collection.objects.link(o)
    return o

def spine(u, cloth):
    """The cloth round the back, always as long, from one board to the other."""
    a = board_angle(u); q = at(a, 0, T / 2 + B); p = (X0, 0.0); long = TOP * 1.07
    end = (-math.cos(a), -math.sin(a))
    def path(k):
        c0, c1 = (p[0] - k, p[1] + 0.05), (q[0] + end[0] * k, q[1] + end[1] * k)
        out = []
        for i in range(25):
            t = i / 24; r = 1 - t
            out.append(tuple(r ** 3 * p[j] + 3 * r * r * t * c0[j] + 3 * r * t * t * c1[j] + t ** 3 * q[j] for j in (0, 1)))
        return out
    lo, hi = 0.0, 2.0
    for _ in range(24):
        k = (lo + hi) / 2; pts = path(k)
        if sum(math.dist(pts[i], pts[i + 1]) for i in range(24)) < long: lo = k
        else: hi = k
    outer = [(x, max(z, 0.004)) for x, z in path((lo + hi) / 2)]
    inner = []
    for i, (x, z) in enumerate(outer):
        n0, n1 = outer[max(0, i - 1)], outer[min(24, i + 1)]
        dx, dz = n1[0] - n0[0], n1[1] - n0[1]; d = math.hypot(dx, dz) or 1
        inner.append((x + dz / d * 0.05, z - dx / d * 0.05))
    return slab('spine', outer, inner, H / 2 - 0.01, [cloth, cloth], long)

def build(u, m):
    for o in [o for o in bpy.context.collection.objects if o.get('book')]: 
        d = o.data; bpy.data.objects.remove(o); bpy.data.meshes.remove(d)
    before = set(bpy.data.objects)
    e = openness(u)
    # The back half: it lies still, and only its curve down into the spine flattens.
    xs = [PW * (i / 60) ** 1.6 for i in range(61)]
    slab('back', [(X0 + x, B) for x in xs], [(X0 + x, B + T / 2 - dip(x, e)) for x in xs], PH / 2, [m['edge'], m['page']], PW)
    for i in range(N):
        a0, a1 = i / N, (i + 1) / N
        slab(f'sheet{i}', curve(u, a0, 0), curve(u, a0, T / 2 / N * 0.96), PH / 2, [m['edge'], m['page' if i % 2 else 'page2']], PW)
    board('backboard', lambda x, y, z: (X0 + x, y, B - z), [m['cloth'], m['cloth'], m['end']], False)
    angle = board_angle(u)
    def place(x, y, z):
        px, pz = at(angle, x, T / 2 + z); return (px, y, pz)
    board('front', place, [m['cloth'], m['front'], m['end']], True)
    spine(u, m['cloth'])
    for o in set(bpy.data.objects) - before: o['book'] = 1

# ---------------------------------------------------------------- what it is made of

def material(name, colour, rough, build=None, mask=None):
    m = bpy.data.materials.new(name); m.use_nodes = True
    t = m.node_tree; b = t.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = (*colour, 1); b.inputs['Roughness'].default_value = rough
    b.inputs['Specular IOR Level'].default_value = 0.25
    if build: build(t, b)
    for aov in ('cloth', 'cover', 'rest'):
        n = t.nodes.new('ShaderNodeOutputAOV'); n.aov_name = aov
        n.inputs['Value'].default_value = 1.0 if (mask or 'rest') == aov else 0.0
    return m

def materials():
    def woven(t, b):
        c = t.nodes.new('ShaderNodeTexCoord'); w = []
        for axis in ('X', 'Y'):
            n = t.nodes.new('ShaderNodeTexWave'); n.bands_direction = axis; n.inputs['Scale'].default_value = 16; n.inputs['Distortion'].default_value = 0.5; n.inputs['Detail'].default_value = 1
            t.links.new(c.outputs['Object'], n.inputs['Vector']); w.append(n)
        a = t.nodes.new('ShaderNodeMath'); a.operation = 'MULTIPLY'; t.links.new(w[0].outputs['Fac'], a.inputs[0]); t.links.new(w[1].outputs['Fac'], a.inputs[1])
        p = t.nodes.new('ShaderNodeBump'); p.inputs['Strength'].default_value = 0.35; p.inputs['Distance'].default_value = 0.01
        t.links.new(a.outputs[0], p.inputs['Height']); t.links.new(p.outputs[0], b.inputs['Normal'])
    def edges(t, b):
        # The pages' edges: hundreds of fine lines, not quite even.
        c = t.nodes.new('ShaderNodeTexCoord'); s = t.nodes.new('ShaderNodeMapping'); s.inputs['Scale'].default_value = (0.6, 0.6, 95)
        n = t.nodes.new('ShaderNodeTexNoise'); n.inputs['Scale'].default_value = 1.0; n.inputs['Detail'].default_value = 3
        r = t.nodes.new('ShaderNodeValToRGB'); r.color_ramp.elements[0].position = 0.36; r.color_ramp.elements[0].color = (0.40, 0.34, 0.25, 1); r.color_ramp.elements[1].position = 0.60; r.color_ramp.elements[1].color = (0.74, 0.67, 0.54, 1)
        t.links.new(c.outputs['Object'], s.inputs[0]); t.links.new(s.outputs[0], n.inputs['Vector']); t.links.new(n.outputs[0], r.inputs[0]); t.links.new(r.outputs[0], b.inputs['Base Color'])
    def printed(which):
        def f(t, b):
            path = os.environ.get('BOOK_PRINT')
            if not path: return
            path = path.replace('.png', f'{which}.png')
            i = t.nodes.new('ShaderNodeTexImage'); i.image = bpy.data.images.load(path); i.image.colorspace_settings.name = 'Non-Color'; i.extension = 'EXTEND'
            u = t.nodes.new('ShaderNodeUVMap'); u.uv_map = 'uv'; s = t.nodes.new('ShaderNodeMapping'); s.inputs['Location'].default_value = (0, 0, 0)
            x = t.nodes.new('ShaderNodeMix'); x.data_type = 'RGBA'
            x.inputs[6].default_value = (0.76, 0.70, 0.57, 1); x.inputs[7].default_value = (0.055, 0.045, 0.036, 1)
            g = t.nodes.new('ShaderNodeMath'); g.operation = 'MULTIPLY'; g.inputs[1].default_value = 0.86
            t.links.new(u.outputs[0], s.inputs[0]); t.links.new(s.outputs[0], i.inputs[0]); t.links.new(i.outputs[0], g.inputs[0]); t.links.new(g.outputs[0], x.inputs[0]); t.links.new(x.outputs[2], b.inputs['Base Color'])
        return f
    return {'cloth': material('cloth', (0.5, 0.5, 0.5), 0.85, woven, 'cloth'), 'front': material('front', (0.5, 0.5, 0.5), 0.8, None, 'cover'),
            'end': material('end', (0.70, 0.64, 0.52), 0.9), 'edge': material('edge', (0.72, 0.65, 0.52), 0.95, edges),
            'page': material('page', (0.76, 0.70, 0.57), 0.95, printed(1)), 'page2': material('page2', (0.76, 0.70, 0.57), 0.95, printed(2))}

# ---------------------------------------------------------------- light, camera, pictures

def light(name, at_, to, size, watts, colour):
    l = bpy.data.lights.new(name, 'AREA'); l.shape = 'RECTANGLE'; l.size, l.size_y = size; l.energy = watts; l.color = colour
    o = bpy.data.objects.new(name, l); bpy.context.collection.objects.link(o)
    o.visible_glossy = name == 'window'
    o.location = at_; o.rotation_euler = (Vector(to) - Vector(at_)).to_track_quat('-Z', 'Y').to_euler()

def room():
    # A window up on the left, and what the room gives back.
    light('window', (-13, 10, 15), (0, 0, 0), (8, 10), 4300, (1.0, 0.97, 0.93))
    light('room', (12, -9, 14), (0, 0, 0), (16, 16), 1250, (1.0, 0.94, 0.88))
    w = bpy.data.worlds.new('w'); bpy.context.scene.world = w; w.use_nodes = True
    w.node_tree.nodes['Background'].inputs[0].default_value = (0.95, 0.97, 1.0, 1); w.node_tree.nodes['Background'].inputs[1].default_value = 0.24

def setup(width, high, samples):
    s = bpy.context.scene
    for o in list(bpy.data.objects): bpy.data.objects.remove(o)
    s.render.engine = 'CYCLES'; p = bpy.context.preferences.addons['cycles'].preferences
    p.compute_device_type = 'METAL'; p.get_devices()
    for d in p.devices: d.use = d.type == 'METAL'
    s.cycles.device = 'GPU'; s.cycles.samples = samples; s.cycles.use_adaptive_sampling = True; s.cycles.adaptive_threshold = 0.02
    s.cycles.use_denoising = True; s.cycles.denoiser = 'OPENIMAGEDENOISE'; s.cycles.denoising_use_gpu = True; s.cycles.max_bounces = 6; s.cycles.caustics_reflective = s.cycles.caustics_refractive = False
    s.render.use_persistent_data = False
    s.view_settings.view_transform = 'Standard'; s.view_settings.look = 'None'
    s.render.resolution_x, s.render.resolution_y, s.render.resolution_percentage = width, high, 100
    s.render.image_settings.media_type = 'MULTI_LAYER_IMAGE'; s.render.image_settings.file_format = 'OPEN_EXR_MULTILAYER'; s.render.image_settings.color_depth = '16'; s.render.image_settings.exr_codec = 'DWAA'
    c = bpy.data.cameras.new('eye'); o = bpy.data.objects.new('eye', c); bpy.context.collection.objects.link(o); s.camera = o
    c.sensor_fit = 'HORIZONTAL'; c.sensor_width = 36; c.lens = 36 * EYE / AREA[0]; c.clip_end = 500
    room()
    return s, o

def aim(o, u):
    eye, lean, shift, _ = camera_at(u)
    o.location = eye; o.rotation_euler = (lean, 0, 0); o.data.shift_y = shift; o.data.shift_x = 0
    return o

def seen(u, point):
    """Where a point is on the stage, from its middle, in points."""
    eye, lean, shift, _ = camera_at(u)
    v = Vector(point) - eye; c, s = math.cos(lean), math.sin(lean)
    x, y, z = v.x, v.y * c + v.z * s, -v.y * s + v.z * c
    k = EYE / -z
    return (x * k * 100, -(y * k - shift * AREA[0]) * 100)

def catcher():
    bpy.ops.mesh.primitive_plane_add(size=200); o = bpy.context.object; o.name = 'table'; o.is_shadow_catcher = True
    m = material('table', (0.16, 0.10, 0.07), 0.6); o.data.materials.append(m)
    for n in m.node_tree.nodes:
        if n.type == 'OUTPUT_AOV': n.inputs['Value'].default_value = 0.0

def aovs(s):
    for n in ('cloth', 'cover', 'rest'):
        a = s.view_layers[0].aovs.add(); a.name = n; a.type = 'VALUE'

mode, out = A[0], A[1]
if mode == 'path':
    rows = []
    for f in range(FRAMES + 1):
        u = f / FRAMES; a = board_angle(u)
        def face(x, y): px, pz = at(a, x, T / 2 + B); return seen(u, (px, y, pz))
        near = camera_at(0)[3] / camera_at(u)[3]
        rows.append({'cover': [face(0, H / 2), face(W, H / 2), face(W, -H / 2), face(0, -H / 2)], 'angle': a, 'near': near,
                     'desk': [seen(u, p) for p in ((-10, 8, 0), (10, 8, 0), (10, -8, 0), (-10, -8, 0))]})
    json.dump(rows, open(out, 'w'))
elif mode == 'book':
    first, last, step, width, samples = map(int, A[2:7])
    s, o = setup(width, round(width * AREA[1] / AREA[0] / 8) * 8, samples); s.render.film_transparent = True; catcher(); aovs(s); m = materials()
    for f in range(first, last + 1, step):
        name = f'{out}{f:03d}'
        if os.path.exists(name + '.exr'): continue
        build(f / FRAMES, m); aim(o, f / FRAMES)
        s.render.filepath = name; bpy.ops.render.render(write_still=True)
elif mode == 'still':
    width, samples = int(A[2]), int(A[3])
    # The shut book and its shadow, close: 7.6 by 8.4 units about the cover.
    s, o = setup(width, round(width * 8.4 / 7.6), samples); s.render.film_transparent = True; catcher(); aovs(s); m = materials()
    build(1.0, m); aim(o, 1.0); o.data.lens = 36 * EYE / 7.6; o.data.shift_y = LOOKS / 7.6
    s.render.filepath = out; bpy.ops.render.render(write_still=True)
elif mode == 'desk':
    name, width, samples, tex = A[2], int(A[3]), int(A[4]), A[5]
    # wood, how many units its picture is wide, turned, its saturation and brightness, and its stain
    woods = {'ember': ('dark_wood', 30, 0, 0.95, 0.62, (1.08, 0.95, 0.80)), 'rose': ('rosewood_veneer1', 40, 90, 0.72, 0.40, (1.0, 0.80, 0.92)),
             'grove': ('oak_veneer_01', 30, 90, 0.80, 0.27, (0.95, 1.0, 0.80)), 'night': ('wood_table_001', 26, 90, 0.10, 0.85, (0.52, 0.74, 1.22)),
             'noir': ('wood_table_001', 26, 90, 0.10, 0.72, (1.0, 0.97, 0.94))}
    wood, wide, turn, strong, bright, stain = woods[name]
    s, o = setup(width, round(width * 24 / 34), samples); s.render.image_settings.media_type = 'IMAGE'; s.render.image_settings.file_format = 'OPEN_EXR'
    def grain(t, b):
        c = t.nodes.new('ShaderNodeTexCoord'); p = t.nodes.new('ShaderNodeMapping'); p.inputs['Scale'].default_value = (1 / wide,) * 3; p.inputs['Rotation'].default_value = (0, 0, math.radians(turn)); p.inputs['Location'].default_value = (0.37, 0.23, 0)
        t.links.new(c.outputs['Object'], p.inputs[0])
        def picture(kind, data):
            i = t.nodes.new('ShaderNodeTexImage'); i.image = bpy.data.images.load(f'{tex}/{wood}_{kind}.jpg')
            if data: i.image.colorspace_settings.name = 'Non-Color'
            t.links.new(p.outputs[0], i.inputs[0]); return i
        d = picture('Diffuse', False); h = t.nodes.new('ShaderNodeHueSaturation'); g = t.nodes.new('ShaderNodeMix')
        h.inputs['Saturation'].default_value, h.inputs['Value'].default_value = strong, bright; g.data_type = 'RGBA'; g.blend_type = 'MULTIPLY'; g.inputs[0].default_value = 1; g.inputs[7].default_value = (*stain, 1)
        t.links.new(d.outputs[0], h.inputs['Color']); t.links.new(h.outputs[0], g.inputs[6]); t.links.new(g.outputs[2], b.inputs['Base Color'])
        t.links.new(picture('Rough', True).outputs[0], b.inputs['Roughness'])
        n = t.nodes.new('ShaderNodeNormalMap'); n.inputs['Strength'].default_value = 0.6; t.links.new(picture('nor_gl', True).outputs[0], n.inputs['Color']); t.links.new(n.outputs[0], b.inputs['Normal'])
        b.inputs['Specular IOR Level'].default_value = 0.17
    bpy.ops.mesh.primitive_plane_add(size=200); bpy.context.object.data.materials.append(material('wood', (0.2, 0.1, 0.05), 0.5, grain))
    # Straight down: the camera's own moves are laid on it afterwards, as it is flat.
    o.data.type = 'ORTHO'; o.data.ortho_scale = 34; o.location = (0, 0, 40); o.rotation_euler = (0, 0, 0); o.data.shift_y = 0
    s.render.filepath = out; bpy.ops.render.render(write_still=True)
