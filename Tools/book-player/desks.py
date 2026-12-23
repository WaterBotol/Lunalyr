# The five desks: wood, what lies on it, and the light (see README.md beside this file).
# Everything stays clear of the book open (x -6.3 to 2.2, y -3 to 3) and of the shut one's shadow.
import bmesh, bpy, math, os
from mathutils import Matrix, Vector

WOODS, MODELS = os.environ.get('BOOK_WOODS', ''), os.environ.get('BOOK_MODELS', '')
REAL = 27.5                        # units to the metre: the cover is 15 cm wide
WARM, FLAME, SUN, MOON = (1.0, 0.70, 0.42), (1.0, 0.52, 0.20), (1.0, 0.86, 0.66), (0.50, 0.68, 1.0)
kits = {}

def kit(name):
    """A model's parts, read once and kept out of sight."""
    if name not in kits:
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=os.path.join(MODELS, name, name + '.gltf'))
        kits[name] = [o for o in bpy.data.objects if o not in before]
        for o in kits[name]: o.hide_render = True
        bpy.context.view_layer.update()
    return kits[name]

def put(name, parts, at, turn=0.0, scale=1.0, lean=(0, 0), z=0.0):
    """Copies of a model's parts (names that contain one of `parts`; all if None), resting on the desk at `at`."""
    chosen = [o for o in kit(name) if o.type == 'MESH' and (parts is None or any(p in o.name for p in parts))]
    assert chosen, (name, parts)
    pose = Matrix.Rotation(math.radians(turn), 4, 'Z') @ Matrix.Rotation(math.radians(lean[0]), 4, 'X') @ Matrix.Rotation(math.radians(lean[1]), 4, 'Y') @ Matrix.Scale(REAL * scale, 4)
    points = [pose @ o.matrix_world @ v.co for o in chosen for v in o.data.vertices]
    low, high = [min(p[i] for p in points) for i in range(3)], [max(p[i] for p in points) for i in range(3)]
    move = Matrix.Translation(Vector((at[0] - (low[0] + high[0]) / 2, at[1] - (low[1] + high[1]) / 2, z - low[2] + 0.002)))
    for o in chosen:
        c = o.copy(); c.hide_render = False; c.parent = None; bpy.context.collection.objects.link(c); c.matrix_world = move @ pose @ o.matrix_world
    return Vector((at[0], at[1], z + high[2] - low[2]))

def glow(name, at, size, colour, strength):
    """Something small and lit: a bulb, a wick."""
    bpy.ops.mesh.primitive_uv_sphere_add(segments=24, ring_count=16, radius=1, location=at); o = bpy.context.object; o.scale = size
    m = bpy.data.materials.new(name); m.use_nodes = True; t = m.node_tree; t.nodes.clear()
    e = t.nodes.new('ShaderNodeEmission'); e.inputs[0].default_value = (*colour, 1); e.inputs[1].default_value = strength
    t.links.new(e.outputs[0], t.nodes.new('ShaderNodeOutputMaterial').inputs[0]); o.data.materials.append(m); o.visible_shadow = False
    for p in o.data.polygons: p.use_smooth = True

def shaded(at, book, scale=0.9, watts=230):
    """A small table lamp: one pleated shade off an old chandelier, on a brass foot."""
    whole = next(o for o in kit('Chandelier_02') if o.type == 'MESH'); me = whole.data.copy(); me.transform(whole.matrix_world)
    b = bmesh.new(); b.from_mesh(me); b.verts.ensure_lookup_table(); seen = set(); parts = []
    for v in b.verts:
        if v.index in seen: continue
        stack, part = [v], []; seen.add(v.index)
        while stack:
            x = stack.pop(); part.append(x)
            for e in x.link_edges:
                y = e.other_vert(x)
                if y.index not in seen: seen.add(y.index); stack.append(y)
        parts.append(part)
    # The arm furthest to the right: everything near its shade's middle.
    def box(p): return [(min(v.co[i] for v in p), max(v.co[i] for v in p)) for i in range(3)]
    shades = [box(p) for p in parts if all(0.09 < h - l < 0.24 for l, h in box(p)[:2])]
    k = max((q for q in shades if math.hypot(sum(q[0]) / 2, sum(q[1]) / 2) > 0.12), key=lambda q: sum(q[0])); mx, my = sum(k[0]) / 2, sum(k[1]) / 2; low = k[2][0]
    keep = {v for p in parts for q in [box(p)] if math.hypot(sum(q[0]) / 2 - mx, sum(q[1]) / 2 - my) < 0.04 and q[0][1] - q[0][0] < 0.24 and q[2][1] > low for v in p}
    bmesh.ops.delete(b, geom=[v for v in b.verts if v not in keep or any(f.material_index == 1 for f in v.link_faces)], context='VERTS'); out = bpy.data.meshes.new('shade'); b.to_mesh(out); b.free()
    # Pleated cloth with the light coming through it.
    m = me.materials[0].copy(); t = m.node_tree; p = next(n for n in t.nodes if n.type == 'BSDF_PRINCIPLED'); end = next(n for n in t.nodes if n.type == 'OUTPUT_MATERIAL')
    thin = t.nodes.new('ShaderNodeBsdfTranslucent'); mix = t.nodes.new('ShaderNodeMixShader'); mix.inputs[0].default_value = 0.55
    if p.inputs['Base Color'].links: t.links.new(p.inputs['Base Color'].links[0].from_socket, thin.inputs[0])
    t.links.new(p.outputs[0], mix.inputs[1]); t.links.new(thin.outputs[0], mix.inputs[2]); t.links.new(mix.outputs[0], end.inputs[0]); out.materials.append(m)
    k3 = REAL * scale; foot = 2.0
    out.transform(Matrix.Translation((at[0], at[1], foot)) @ Matrix.Scale(k3, 4) @ Matrix.Translation((-mx, -my, -low)))
    o = bpy.data.objects.new('shade', out); bpy.context.collection.objects.link(o)
    top = max(v.co.z for v in out.vertices)
    brass = bpy.data.materials.new('brass'); brass.use_nodes = True; n = brass.node_tree.nodes['Principled BSDF']; n.inputs['Base Color'].default_value = (0.50, 0.31, 0.11, 1); n.inputs['Metallic'].default_value = 1; n.inputs['Roughness'].default_value = 0.32
    for r1, r2, h, z in ((1.35, 1.25, 0.16, 0.08), (1.1, 0.3, 0.30, 0.31), (0.16, 0.16, foot + 0.6, 1.4)):
        bpy.ops.mesh.primitive_cone_add(vertices=72, radius1=r1, radius2=r2, depth=h, location=(at[0], at[1], z)); c = bpy.context.object; c.data.materials.append(brass)
        for p in c.data.polygons: p.use_smooth = len(p.vertices) == 4
    # Light through the cloth of the shade, and out under it and over it.
    middle = (foot + top) / 2
    book.bulb((at[0], at[1], middle), watts, WARM, 0.25)
    for k in range(3): book.bulb((at[0] + 0.7 * math.cos(k * 2.1), at[1] + 0.7 * math.sin(k * 2.1), foot + 0.1), watts * 1.6, WARM, 0.4)
    glow('lit', (at[0], at[1], middle - 0.2), (0.40, 0.40, 0.55), (1.0, 0.76, 0.46), 1.15)
    return top

def wood(book, picture, wide, turn, strong, bright, stain, shine=0.17):
    def grain(t, b):
        c = t.nodes.new('ShaderNodeTexCoord'); p = t.nodes.new('ShaderNodeMapping'); p.inputs['Scale'].default_value = (1 / wide,) * 3; p.inputs['Rotation'].default_value = (0, 0, math.radians(turn)); p.inputs['Location'].default_value = (0.37, 0.23, 0)
        t.links.new(c.outputs['Object'], p.inputs[0])
        def image(kind, data):
            i = t.nodes.new('ShaderNodeTexImage'); i.image = bpy.data.images.load(os.path.join(WOODS, f'{picture}_{kind}.jpg'))
            if data: i.image.colorspace_settings.name = 'Non-Color'
            t.links.new(p.outputs[0], i.inputs[0]); return i
        h = t.nodes.new('ShaderNodeHueSaturation'); g = t.nodes.new('ShaderNodeMix'); g.data_type = 'RGBA'; g.blend_type = 'MULTIPLY'; g.inputs[0].default_value = 1; g.inputs[7].default_value = (*stain, 1)
        h.inputs['Saturation'].default_value, h.inputs['Value'].default_value = strong, bright
        t.links.new(image('Diffuse', False).outputs[0], h.inputs['Color']); t.links.new(h.outputs[0], g.inputs[6]); t.links.new(g.outputs[2], b.inputs['Base Color'])
        t.links.new(image('Rough', True).outputs[0], b.inputs['Roughness'])
        n = t.nodes.new('ShaderNodeNormalMap'); n.inputs['Strength'].default_value = 0.6; t.links.new(image('nor_gl', True).outputs[0], n.inputs['Color']); t.links.new(n.outputs[0], b.inputs['Normal'])
        b.inputs['Specular IOR Level'].default_value = shine
    bpy.ops.mesh.primitive_plane_add(size=200); bpy.context.object.data.materials.append(book.material('wood', (0.2, 0.1, 0.05), 0.5, grain))

def black(name):
    """The model's paint, black enamel; what it lights with is left alone."""
    for o in kit(name):
        for m in (o.data.materials if o.type == 'MESH' else ()):
            if m.name.endswith('_light'): continue
            t = m.node_tree; b = next(n for n in t.nodes if n.type == 'BSDF_PRINCIPLED')
            for key, value in (('Base Color', (0.012, 0.012, 0.014, 1)), ('Metallic', 0), ('Roughness', 0.38)):
                for l in list(b.inputs[key].links): t.links.remove(l)
                b.inputs[key].default_value = value

def lantern(at, turn, scale, watts, book):
    """A storm lantern, lit. Its model calls the brass see-through, and its glass would stop the light."""
    for o in kit('Lantern_01'):
        for m in (o.data.materials if o.type == 'MESH' else ()):
            b = next((n for n in m.node_tree.nodes if n.type == 'BSDF_PRINCIPLED'), None)
            if b and 'brass' in m.name: b.inputs['Transmission Weight'].default_value = 0
        o.visible_shadow = 'glass' not in o.name
    top = put('Lantern_01', None, at, turn, scale)
    glow('wick', (*at, top.z * 0.46), (0.22, 0.22, 0.5), (1.0, 0.56, 0.18), 7); book.bulb((*at, top.z * 0.46), watts, FLAME, 0.3)

def books(at, turn, which, scale=0.8):
    """Old volumes lying one on another, not quite square."""
    z = 0.0
    for k, n in enumerate(which):
        top = put('book_encyclopedia_set_01', [f'book{n:02d}'], (at[0] + 0.12 * (k % 2), at[1] - 0.1 * (k % 3)), turn + (5, -7, 3, -4)[k % 4], scale, (0, 90), z); z = top.z

def cup(at, turn, saucer='saucer_circular_03', scale=0.92):
    top = put('tea_set_01', [saucer], at, 0, scale)
    put('tea_set_01', ['cup_small_01'], at, turn, scale, z=top.z * 0.45)
    # Tea in it.
    bpy.ops.mesh.primitive_circle_add(vertices=48, radius=1.17 * scale, fill_type='NGON', location=(at[0] + 0.0, at[1], top.z * 0.45 + 1.28 * scale)); o = bpy.context.object
    m = bpy.data.materials.new('tea'); m.use_nodes = True; b = m.node_tree.nodes['Principled BSDF']; b.inputs['Base Color'].default_value = (0.055, 0.013, 0.003, 1); b.inputs['Roughness'].default_value = 0.04; o.data.materials.append(m)
    o.location.x += 0.36 * scale * math.sin(math.radians(turn)); o.location.y -= 0.36 * scale * math.cos(math.radians(turn))

def lay(desk, book):
    light, world, bulb = book.light, book.world, book.bulb
    if desk == 'ember':
        # Evening, a lamp on: its pool of light over the desk's far left.
        wood(book, 'dark_wood', 30, 0, 0.80, 0.62, (1.04, 0.97, 0.86))
        world((1.0, 0.80, 0.62), 0.10)
        light('lamp', (-9.5, 6.5, 13), (-2, 0.5, 0), (2.6, 2.6), 1900, WARM)
        light('room', (10, -8, 15), (0, 0, 0), (14, 14), 900, (1.0, 0.80, 0.62))
        put('industrial_pipe_lamp', None, (-9.7, 4.7), 40, 0.60); bulb((-8.2, 3.2, 2.3), 620, WARM, 0.5)
        cup((6.6, 3.7), 25); books((11.0, 4.9), 12, (1, 9, 4))
        put('postcard_set_01', ['postcard_07'], (-8.6, -4.7), 14, 0.95, (-90, 0)); put('postcard_set_01', ['postcard_15'], (-7.3, -4.4), -9, 0.95, (-90, 0), z=0.02)
        put('stationery_supplies', ['pen_fancy'], (-6.4, -5.1), 38, z=0.05); put('vintage_pocket_watch', None, (5.3, -4.5), -20, 0.95, (-90, 0))
        put('postcard_set_01', ['postcard_18'], (11.3, -4.9), -14, 0.95, (-90, 0))
    elif desk == 'night':
        # Moonlight from the right, a storm lantern on the left.
        wood(book, 'wood_table_001', 26, 90, 0.10, 0.85, (0.52, 0.74, 1.22))
        world((0.45, 0.60, 1.0), 0.13)
        light('window', (11, 10, 14), (0, 0, 0), (5, 7), 2300, MOON); light('room', (-10, -9, 14), (0, 0, 0), (14, 14), 640, (0.72, 0.80, 1.0))
        lantern((-7.9, 4.5), 24, 0.66, 1500, book)
        put('portable_cassette_player', ['player'], (6.7, -3.7), 14, 1.0, (-90, 0)); put('portable_cassette_player', ['casette'], (10.0, -4.6), -24, 0.95, (-90, 0))
        put('round_spectacles', None, (6.2, 4.6), 200, 0.85); cup((10.6, 2.7), -40)
        put('office_notepads', ['a4_a'], (-10.6, -5.6), 14, 0.78); put('office_notepads', ['a4_c'], (-9.8, -5.9), -5, 0.78, z=0.02); put('stationery_supplies', ['pencil_new_b'], (-7.6, -5.0), 62, z=0.04)
        books((-11.9, 3.4), -8, (12, 2))
    elif desk == 'grove':
        # Late sun through leaves.
        wood(book, 'oak_veneer_01', 30, 90, 0.80, 0.36, (0.95, 1.0, 0.80))
        world((0.75, 0.88, 1.0), 0.24)
        l = bpy.data.lights.new('sun', 'SUN'); l.energy = 4.3; l.angle = math.radians(2.6); l.color = SUN
        o = bpy.data.objects.new('sun', l); bpy.context.collection.objects.link(o); d = Vector((9, -8, -13)); o.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler(); o.visible_glossy = False
        light('room', (6, -10, 15), (0, 0, 0), (16, 16), 560, (0.95, 0.96, 1.0))
        # The branch it comes through, out of the picture; the light on the shut cover stays whole.
        leaf = bpy.data.materials.new('leaf'); leaf.use_nodes = True; leaf.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (0.03, 0.09, 0.02, 1)
        import random; q = random.Random(7)
        for k in range(420):
            g = Vector((q.uniform(-15, 15), q.uniform(-9, 9), 0)); near = math.hypot((g.x - 0.2) / 3.6, g.y / 4.2)
            if near < 1 or q.random() > (0.35 + 0.65 * abs(math.sin(g.x * 0.42 + g.y * 0.27))): continue
            at = g - d * (13.5 / 13); size = q.uniform(0.5, 1.15)
            v = [(0, -1, 0), (0.42, -0.2, 0.05), (0.30, 0.45, 0.03), (0, 1.05, 0), (-0.30, 0.45, 0.03), (-0.42, -0.2, 0.05)]
            me = bpy.data.meshes.new('leaf'); me.from_pydata(v, [], [tuple(range(6))]); me.materials.append(leaf); e = bpy.data.objects.new('leaf', me); bpy.context.collection.objects.link(e)
            e.location = at; e.scale = (size,) * 3; e.rotation_euler = (q.uniform(-0.8, 0.8), q.uniform(-0.8, 0.8), q.uniform(0, 6.3)); e.visible_camera = False; e.visible_glossy = False
        put('potted_plant_04', None, (-8.4, 4.8), 20, 1.0); put('potted_plant_04', None, (12.2, -5.9), 130, 0.8)
        cup((9.4, 1.9), 30); put('tea_set_01', ['teapot'], (10.4, 6.2), 70, 0.9)
        put('round_spectacles', None, (5.9, -4.6), 165, 0.85)
        put('postcard_set_01', ['postcard_03'], (-9.0, -4.8), -12, 0.95, (-90, 0)); put('postcard_set_01', ['postcard_10'], (-7.4, -4.6), 9, 0.95, (-90, 0), z=0.02); put('stationery_supplies', ['pencil_new_a'], (-5.0, -5.3), 12)
    elif desk == 'rose':
        # A shaded lamp, and dusk outside.
        wood(book, 'rosewood_veneer1', 40, 90, 0.72, 0.46, (1.0, 0.80, 0.92))
        world((0.95, 0.72, 0.90), 0.12)
        light('window', (-12, 10, 15), (0, 0, 0), (7, 8), 1500, (1.0, 0.78, 0.86), False); light('room', (10, -8, 14), (0, 0, 0), (14, 14), 700, (1.0, 0.82, 0.80))
        shaded((8.0, 4.4), book)
        put('round_spectacles', None, (-7.6, 4.5), 195, 0.85)
        cup((6.3, -4.0), -30, 'plate_large_square_01'); put('vintage_pocket_watch', None, (-6.6, -4.7), 24, 0.95, (-90, 0))
        put('postcard_set_01', ['postcard_12'], (-9.8, -4.4), 10, 0.95, (-90, 0)); put('postcard_set_01', ['postcard_05'], (-8.9, -5.4), -8, 0.95, (-90, 0), z=0.02)
        books((11.6, -3.4), 18, (5, 14, 8)); put('stationery_supplies', ['pen_fancy'], (9.4, -5.6), -30)
    else:
        # One hard lamp, and grey daylight.
        wood(book, 'wood_table_001', 26, 90, 0.10, 0.72, (1.0, 0.97, 0.94))
        world((0.92, 0.95, 1.0), 0.13)
        light('lamp', (9.5, 7.5, 12), (1, 0, 0), (2.2, 2.2), 1750, (1.0, 0.90, 0.78), False); light('room', (-10, -8, 15), (0, 0, 0), (14, 14), 800, (0.90, 0.95, 1.0))
        black('desk_lamp_arm_01'); put('desk_lamp_arm_01', None, (10.2, 4.7), 118, 0.36); bulb((7.9, 3.5, 4.2), 700, (1.0, 0.85, 0.66), 0.5)
        put('Camera_01', None, (-8.7, -3.9), 28, 0.95); put('vintage_pocket_watch', None, (5.4, -4.5), 16, 0.95, (-90, 0))
        put('office_notepads', ['a4_stack'], (9.6, -6.0), -8, 0.72); put('stationery_supplies', ['pen_fancy'], (8.2, -5.0), 58, z=0.26); cup((-7.2, 4.2), 200)
        put('postcard_set_01', ['postcard_06'], (-11.4, 3.6), 12, 0.95, (-90, 0)); books((12.6, -1.2), 6, (3, 10))
