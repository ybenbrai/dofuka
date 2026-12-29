"""Builds every Thornwake model and ground texture.
Run: blender -b --factory-startup -P art/src/build_art.py -- [name filter]
1 unit = 1 tile, Z up, characters face +X. Colours are painted per vertex."""
import bpy, bmesh, math, random, sys, os
import numpy as np
from mathutils import Vector, Matrix, Euler, noise
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
args = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
ONLY = args[0] if args else ''
R = random.Random(5)
TAU = math.tau

def rgb(h):
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return Vector([x / 12.92 if x <= .04045 else ((x + .055) / 1.055) ** 2.4 for x in c])
def mix(a, b, t): return a + (b - a) * max(0, min(1, t))
def C(c): return rgb(c) if isinstance(c, str) else c

class M:
    """Collects painted geometry, then becomes one mesh."""
    def __init__(s): s.v, s.f, s.c, s.smooth, s.n = [], [], [], [], {}
    def add(s, vs, fs, col, smooth=True, normals=None, shade=.3, dirt=.10):
        """shade darkens the bottom of the piece, dirt adds hand-painted variation."""
        col = C(col); o = len(s.v); zs = [v.z for v in vs]; lo, hi = min(zs), max(zs); span = max(hi - lo, 1e-4)
        for i, v in enumerate(vs):
            t = (v.z - lo) / span
            k = 1 - shade * (1 - t) ** 1.5 + dirt * noise.noise(v * 3.1) + dirt * .6 * noise.noise(v * 9)
            c = col * k
            if t > .75: c = mix(c, Vector((1, .93, .75)), .10 * (t - .75) * 4)
            s.v.append(v); s.c.append(c)
            if normals: s.n[o + i] = normals[i]
        for f in fs: s.f.append([o + i for i in f]); s.smooth.append(smooth)
    def bm(s, b, mat, col, smooth, **k):
        b.verts.index_update()
        s.add([mat @ v.co for v in b.verts], [[v.index for v in f.verts] for f in b.faces], col, smooth, **k); b.free()
    def box(s, p, d, col, rot=(0, 0, 0), bevel=.03, wob=.0, taper=1.0, **k):
        b = bmesh.new(); bmesh.ops.create_cube(b, size=1)
        for v in b.verts:
            v.co = Vector((v.co.x * d[0], v.co.y * d[1], v.co.z * d[2]))
            if v.co.z > 0: v.co.x *= taper; v.co.y *= taper
            v.co += Vector([R.uniform(-wob, wob) for _ in 'xyz'])
        if bevel: bmesh.ops.bevel(b, geom=b.edges[:], offset=min(bevel, min(d) * .3), segments=1, affect='EDGES')
        s.bm(b, Matrix.Translation(p) @ Euler(rot).to_matrix().to_4x4(), col, False, **k)
    def ball(s, p, d, col, rot=(0, 0, 0), lump=0, sub=2, smooth=True, freq=1.5, flat=None, **k):
        b = bmesh.new(); bmesh.ops.create_icosphere(b, subdivisions=sub, radius=.5); sd = Vector((R.random() * 99, 0, 0))
        for v in b.verts:
            if lump: v.co *= 1 + lump * noise.noise(v.co * freq * 2 + sd)
            v.co = Vector((v.co.x * d[0], v.co.y * d[1], v.co.z * d[2]))
            if flat is not None: v.co.z = max(v.co.z, flat * d[2])
        s.bm(b, Matrix.Translation(p) @ Euler(rot).to_matrix().to_4x4(), col, smooth, **k)
    def lathe(s, prof, col, p=(0, 0, 0), seg=20, rot=(0, 0, 0), fold=0, nf=7, sx=1, sy=1, smooth=True, cap=True, **k):
        """prof: [(radius, height)] bottom to top. fold makes cloth folds that fade upward."""
        m = Matrix.Translation(p) @ Euler(rot).to_matrix().to_4x4(); vs, fs = [], []; z0, z1 = prof[0][1], prof[-1][1]
        for r, z in prof:
            t = 1 - (z - z0) / ((z1 - z0) or 1)
            for i in range(seg):
                a = TAU * i / seg; q = r * (1 + fold * t * math.sin(a * nf + z * 2)); vs.append(m @ Vector((math.cos(a) * q * sx, math.sin(a) * q * sy, z)))
        for j in range(len(prof) - 1):
            for i in range(seg): a, b = j * seg + i, j * seg + (i + 1) % seg; fs.append((a, b, b + seg, a + seg))
        if cap: fs += [tuple(reversed(range(seg))), tuple(range(len(vs) - seg, len(vs)))]
        s.add(vs, fs, col, smooth, **k)
    def tube(s, pts, rad, col, seg=8, **k):
        pts = [Vector(p) for p in pts]; vs, fs = [], []
        for j, p in enumerate(pts):
            t = (pts[min(j + 1, len(pts) - 1)] - pts[max(j - 1, 0)]).normalized(); u = t.cross(Vector((.13, .97, .2))).normalized(); w = t.cross(u)
            r = rad[j] if isinstance(rad, (list, tuple)) else rad
            for i in range(seg): a = TAU * i / seg; vs.append(p + (u * math.cos(a) + w * math.sin(a)) * r)
        for j in range(len(pts) - 1):
            for i in range(seg): a, b = j * seg + i, j * seg + (i + 1) % seg; fs.append((a, b, b + seg, a + seg))
        fs += [tuple(reversed(range(seg))), tuple(range(len(vs) - seg, len(vs)))]
        s.add(vs, fs, col, True, **k)
    def leaf(s, p, n, size, col, centre=None, wide=.55, droop=0.0, roll=None):
        """One folded leaf lying roughly on the surface with normal n."""
        n = n.normalized(); u = n.cross(Vector((0, 0, 1)))
        if u.length < .1: u = Vector((1, 0, 0))
        u.normalize(); w = n.cross(u); a = R.random() * TAU if roll is None else roll
        d = (u * math.cos(a) + w * math.sin(a) + n * R.uniform(-.1, .45)).normalized(); d.z -= droop; side = d.cross(n).normalized() * size * wide * .5
        mid = p + d * size * .45 + n * size * .1
        vs = [p, mid + side, p + d * size, mid - side]; nn = (p - centre).normalized() if centre else n
        o = len(s.v); col = C(col)
        for i, v in enumerate(vs): s.v.append(v); s.c.append(col * (.82 if i == 0 else 1.12 if i == 2 else 1)); s.n[o + i] = nn
        s.f += [[o, o + 1, o + 2, o + 3]]; s.smooth.append(True)
    def fur(s, p, d, cols, count, size, down=.5, wide=.5, zmin=-1):
        """Shaggy leaves, petals or feathers over an ellipsoid."""
        p = Vector(p)
        for i in range(count):
            z = 1 - 2 * (i + .5) / count; a = i * 2.39996
            if z < zmin: continue
            q = Vector((math.cos(a) * math.sqrt(1 - z * z), math.sin(a) * math.sqrt(1 - z * z), z)); c = mix(C(cols[0]), C(cols[1]), (z + 1) / 2 + R.uniform(-.25, .25))
            s.leaf(p + Vector((q.x * d[0], q.y * d[1], q.z * d[2])) * .5, q, size * R.uniform(.8, 1.25), c, p, wide, down, math.pi / 2 * 3 + R.uniform(-.4, .4) if down > .6 else None)
    def canopy(s, p, d, dark, light, count, size):
        p = Vector(p); s.ball(p, [x * .86 for x in d], mix(C(dark), C(light), .22), lump=.12, sub=2, shade=.45); s.fur(p, d, (dark, light), int(count * 1.5), size, .12, .72)
    def obj(s, name, loc=(0, 0, 0), parent=None):
        me = bpy.data.meshes.new(name); me.from_pydata(s.v, [], s.f); me.polygons.foreach_set('use_smooth', s.smooth)
        at = me.color_attributes.new('Col', 'FLOAT_COLOR', 'POINT'); at.data.foreach_set('color', [x for c in s.c for x in (max(0, min(1, c[0])), max(0, min(1, c[1])), max(0, min(1, c[2])), 1)])
        me.color_attributes.active_color = at; me.update()
        if s.n:
            base = [Vector(n.vector) for n in me.corner_normals]
            me.normals_split_custom_set([s.n.get(l.vertex_index, base[i]) for i, l in enumerate(me.loops)])
        o = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(o); o.parent = parent; o.location = loc; return o

def clear():
    for o in list(bpy.data.objects): bpy.data.objects.remove(o)
    for m in list(bpy.data.meshes): bpy.data.meshes.remove(m)
def export(name):
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, name + '.glb'), export_format='GLB', export_vertex_color='ACTIVE', export_all_vertex_colors=False, export_materials='NONE', export_animations=False, export_yup=True)
ASSETS = {}
def asset(name):
    def w(f): ASSETS[name] = f; return f
    return w
def single(name, f):
    def g(): m = M(); f(m); m.obj(name)
    ASSETS[name] = g

# ------------------------------------------------------------------ plants and rocks
def trunk(m, h, r, col, lean=.12, roots=5):
    m.tube([(0, 0, -.1), (lean * .3, 0, h * .3), (-lean * .4, lean * .5, h * .65), (lean * .3, 0, h)], [r * 1.35, r, r * .8, r * .6], col, 9)
    for i in range(roots): a = TAU * i / roots + R.uniform(-.3, .3); m.tube([(math.cos(a) * r * .5, math.sin(a) * r * .5, .28), (math.cos(a) * r * 1.6, math.sin(a) * r * 1.6, .08), (math.cos(a) * r * 2.7, math.sin(a) * r * 2.7, -.06)], [r * .55, r * .4, r * .12], col, 6)
def tree0(m, tall): # Tealmead: tiered sea-green crowns
    h = 1.5 + tall * .5; trunk(m, h, .15, '7a5238')
    for a in (0.6, 2.8, 4.7): m.tube([(0, 0, h * .7), (math.cos(a) * .35, math.sin(a) * .35, h * .95), (math.cos(a) * .6, math.sin(a) * .6, h * 1.12)], [.07, .05, .03], '7a5238', 6)
    m.canopy((0, 0, h + .75), (1.5, 1.5, 1.15), '1f6d5c', '8fce62', 260, .30)
    for i, a in enumerate((.5, 2.5, 4.6)): m.canopy((math.cos(a) * .55, math.sin(a) * .55, h + .32 + i * .1), (1.1, 1.1, .8), '1c6456', '6fbb5c', 130, .28)
def tree1(m, tall): # Coralwood: flat flaming parasols on bent limbs
    h = 1.2 + tall * .4; trunk(m, h, .16, '6d3a40', .25)
    for i in range(4):
        a = i * TAU / 4 + .4; r = .62 + .12 * (i % 2); z = h + .45 + .28 * i
        m.tube([(0, 0, h * .8), (math.cos(a) * r * .6, math.sin(a) * r * .6, z - .35), (math.cos(a) * r, math.sin(a) * r, z)], [.09, .06, .03], '6d3a40', 6)
        m.canopy((math.cos(a) * r, math.sin(a) * r, z + .1), (1.15, 1.15, .62), ('b8403a', 'c4562f')[tall], ('ff9a5a', 'ffc860')[tall], 135, .27)
def tree2(m, tall): # Palesalt: white bark, wispy frost leaves, crystals at the root
    h = 1.9 + tall * .4; trunk(m, h, .11, 'e9e2d6', .35)
    for i in range(4): m.ball((.05 * i - .06, .1, .4 + i * .4), (.13, .08, .06), '5b5560', sub=1)
    for i in range(5): a = i * 1.26; z = h * .75 + i * .22; m.canopy((math.cos(a) * .42, math.sin(a) * .42, z + .2), (.8, .8, .6), '7fb4bd', 'f3fbf2', 70, .24)
    for i in range(4): a = i * 1.7; m.lathe([(.09, -.05), (.1, .25 + .1 * i), (0.005, .42 + .12 * i)], 'bfe6ea', (math.cos(a) * .3, math.sin(a) * .3, 0), 5, (math.sin(a) * -.35, math.cos(a) * .35, 0), smooth=False)
def tree3(m, tall): # Cinderfen: scorched, with ember leaves
    h = 1.6 + tall * .5; trunk(m, h, .19, '3b3040', .4, 6)
    for i in range(5):
        a = i * 1.35; z = h * .55 + i * .24; q = Vector((math.cos(a), math.sin(a), 0))
        m.tube([(0, 0, z), q * .42 + Vector((0, 0, z + .3)), q * .75 + Vector((0, 0, z + .42)), q * .85 + Vector((0, 0, z + .75))], [.09, .06, .04, .01], '3b3040', 6)
        m.fur(q * .72 + Vector((0, 0, z + .55)), (.62, .62, .42), ('a8352c', 'ffb347'), 38, .22, .1, .6)
for i, f in enumerate((tree0, tree1, tree2, tree3)):
    for k in (0, 1): single(f'tree_{i}{"ab"[k]}', lambda m, f=f, k=k: f(m, k))
for i, (a, b) in enumerate((('256f58', '8cc95f'), ('a5423c', 'f59a5e'), ('86aeb0', 'e8f1e4'), ('4a2f45', 'd9653c'))):
    single(f'bush_{i}', lambda m, a=a, b=b: (m.canopy((0, 0, .28), (.95, .85, .7), a, b, 95, .24), m.canopy((.35, .2, .2), (.6, .6, .5), a, b, 45, .22)))
def rock(m, tall): # greyscale: tinted per biome in the game
    n = 5 if tall else 3
    for i in range(n):
        a = i * 2.4; r = 0 if i == 0 else .42; d = 1.15 if i == 0 else R.uniform(.45, .7); hh = (1.6 if tall else .75) * (1 if i == 0 else R.uniform(.35, .7))
        b = bmesh.new(); bmesh.ops.create_icosphere(b, subdivisions=2, radius=.5); sd = Vector((R.random() * 90, i, 0))
        for v in b.verts:
            v.co *= 1 + .38 * noise.noise(v.co * 2.2 + sd)
            v.co.z = round(v.co.z * 4) / 4 * .55 + v.co.z * .45 if tall else v.co.z # layered shelves
            v.co = Vector((v.co.x * d, v.co.y * d, min(v.co.z, .4) * hh * 1.25))
        m.bm(b, Matrix.Translation((math.cos(a) * r, math.sin(a) * r, hh * .42)), 'd8d4ce', False, shade=.5, dirt=.14)
    if tall: m.fur((0, 0, .74), (1.0, 1.0, .3), ('9fae80', 'd6df9c'), 40, .2, .3, .5, .15)
for k in 'ab': single('cliff_' + k, lambda m: rock(m, True)); single('rock_' + k, lambda m: rock(m, False))
def tuft(m, n=9, h=.34): # white: tinted in the game
    for i in range(n):
        a = i * 2.4; r = .02 + .013 * i; q = Vector((math.cos(a), math.sin(a), 0)); hh = h * R.uniform(.6, 1.15); s = q.cross(Vector((0, 0, 1))) * .024
        o = len(m.v); m.v += [q * r - s, q * r + s, q * (r + .05) + Vector((0, 0, hh * .6)) + s * .8, q * (r + .05) + Vector((0, 0, hh * .6)) - s * .8, q * (r + .15) + Vector((0, 0, hh))]
        m.c += [Vector((.42,) * 3)] * 2 + [Vector((.75,) * 3)] * 2 + [Vector((1, 1, .9))]
        for j in range(5): m.n[o + j] = Vector((0, 0, 1))
        m.f += [[o, o + 1, o + 2, o + 3], [o + 3, o + 2, o + 4]]; m.smooth += [True, True]
single('tuft', tuft)
def flower(m):
    for i in range(3):
        a = i * 2.2; q = Vector((math.cos(a) * .13, math.sin(a) * .13, 0)); h = .24 + .06 * i; m.tube([q, q * 1.2 + Vector((0, 0, h))], .009, '5f8f4a', 4)
        for k in range(5): b = k * TAU / 5; m.leaf(q * 1.2 + Vector((0, 0, h)), Vector((math.cos(b) * .5, math.sin(b) * .5, 1)), .085, 'ffffff', None, .9, 0, b)
        m.ball(q * 1.2 + Vector((0, 0, h + .015)), (.045, .045, .035), 'ffc94d', sub=1)
single('flower', flower)
def reeds(m):
    for i in range(9):
        a = i * 2.4; q = Vector((math.cos(a), math.sin(a), 0)) * (.06 + .025 * i); h = R.uniform(.55, 1.0); m.tube([q, q * 1.15 + Vector((0, 0, h * .6)), q * 1.6 + Vector((0, 0, h))], [.015, .012, .004], '6f9a56', 4)
        if i % 3 == 0: m.lathe([(.02, 0), (.035, .03), (.035, .16), (.015, .19)], '7d4b30', q * 1.5 + Vector((0, 0, h * .85)), 7)
single('reeds', reeds)

# ------------------------------------------------------------------ town
def shingles(m, L, W, z, H, cols, over=.35):
    """Two sagging slopes of individually placed shingles. Ridge runs along X."""
    rows = 9; n = int(L / .42)
    for side in (-1, 1):
        for r in range(rows + 1):
            t = r / rows; y = (W / 2 + over) * (1 - t); zz = z + H * t ** .82 - .10 * math.sin(t * math.pi); t2 = t + .08; sl = math.atan2(H * .95, W / 2 + over) * (.72 + .5 * t)
            for i in range(n + (r % 2)):
                x = -L / 2 + (i + (0 if r % 2 else .5)) * L / n; lift = .12 * (abs(x) / (L / 2)) ** 3
                m.box((x, side * y, zz + lift), (L / n * .98, .5, .07), mix(rgb(cols[0]), rgb(cols[1]), R.random()), (-side * sl + R.uniform(-.05, .05), 0, R.uniform(-.05, .05)), .02, .012, shade=.25)
    for i in range(int(L / .4) + 1): x = -L / 2 + i * .4; m.lathe([(.13, 0), (.16, .2), (.14, .42)], cols[1], (x, 0, z + H + .02 + .12 * (abs(x) / (L / 2)) ** 3), 8, (0, math.pi / 2, 0))
def house(m, style):
    wall = ('f0dfbd', 'e8d9c4', 'f3e3c0', 'e6d3cf')[style]; roof = (('b9472f', 'e07a45'), ('2c6a72', '58a39a'), ('b07a28', 'e8b14c'), ('5d4478', '9877b0'))[style]; wood = '6b4630'
    # Door faces -Y. Footprint is 5 x 5 tiles.
    for i in range(16): # rough stone footing
        for s in (-1, 1):
            t = -2.35 + i * .313
            m.box((t, s * 2.3, .22), (.34, .34, R.uniform(.42, .6)), mix(rgb('8f8a8c'), rgb('b9ab98'), R.random()), (0, 0, R.uniform(-.1, .1)), .06, .03); m.box((s * 2.3, t, .22), (.34, .34, R.uniform(.42, .6)), mix(rgb('8f8a8c'), rgb('b9ab98'), R.random()), (0, 0, R.uniform(-.1, .1)), .06, .03)
    m.box((0, 0, 1.5), (4.4, 4.3, 2.6), wall, bevel=.08, shade=.28)
    H = 2.4; z = 2.65 # gable ends
    for sx in (-1, 1):
        vs = [Vector((sx * 2.2, -2.2, z)), Vector((sx * 2.2, 2.2, z)), Vector((sx * 2.2, 1.1, z + H * .52)), Vector((sx * 2.2, 0, z + H * .97)), Vector((sx * 2.2, -1.1, z + H * .52))]
        m.add(vs, [(0, 1, 2, 3, 4) if sx > 0 else (4, 3, 2, 1, 0)], wall, False)
        for s in (-1, 1): m.box((sx * 2.25, s * 1.05, z + 1.1), (.14, .16, 2.9), wood, (s * .78, 0, 0), .03, .02)
        m.box((sx * 2.27, 0, z), (.16, 4.6, .2), wood, bevel=.03, wob=.02); m.box((sx * 2.27, 0, z + 1.1), (.14, .16, 2.1), wood, bevel=.03)
        m.lathe([(.36, 0), (.36, .1)], wood, (sx * 2.24, 0, z + .75), 14, (0, sx * math.pi / 2, 0), smooth=False); m.lathe([(.26, 0), (.26, .06)], 'ffe39a', (sx * 2.3, 0, z + .75), 14, (0, sx * math.pi / 2, 0), smooth=False, shade=0)
    for x in (-2.15, -.85, .85, 2.15): # crooked timber frame
        for s in (-1, 1): m.box((x, s * 2.17, 1.5), (.2, .16, 2.7), wood, (0, R.uniform(-.03, .03), 0), .03, .02)
    for s in (-1, 1):
        m.box((0, s * 2.19, 2.7), (4.7, .2, .2), wood, bevel=.03, wob=.02); m.box((-1.5, s * 2.17, 1.0), (1.5, .12, .13), wood, (0, .5, 0), .03); m.box((1.5, s * 2.17, 1.0), (1.5, .12, .13), wood, (0, -.5, 0), .03)
        for y in (-2.1, 0, 2.1): m.box((s * 2.22, y, 1.5), (.16, .2, 2.7), wood, (R.uniform(-.03, .03), 0, 0), .03, .02)
        for x in (-1.5, 1.5) if s < 0 else (-1.5, 0, 1.5): window(m, (x, s * 2.2, 1.85), s, 0, wood)
        for y in (-1.05, 1.05): window(m, (s * 2.25, y, 1.75), s, 1, wood)
    # arched door, step and hood
    m.box((0, -2.2, 1.0), (1.05, .16, 1.75), '8f4a33', bevel=.04); m.lathe([(.525, -.08), (.525, .08)], '8f4a33', (0, -2.2, 1.85), 18, (math.pi / 2, 0, 0), smooth=False)
    for i in range(9): a = math.pi * i / 8; m.box((math.cos(a) * .66, -2.27, 1.85 + math.sin(a) * .66), (.24, .22, .22), 'a89c92', (0, -a, 0), .04, .02)
    for s in (-1, 1): [m.box((s * .66, -2.27, .3 + i * .27), (.24, .22, .25), 'a89c92', (0, 0, 0), .04, .02) for i in range(6)]
    for zz in (.6, 1.4): m.box((-.05, -2.31, zz), (.8, .04, .09), '3d3840', bevel=.01)
    m.ball((.34, -2.34, 1.0), (.1, .1, .1), 'e8b14c', sub=1); m.box((0, -2.65, .1), (1.5, .6, .2), 'a89c92', bevel=.05, wob=.03)
    shingles(m, 5.4, 4.6, z - .05, H, roof)
    m.box((1.3, .9, z + 2.0), (.62, .62, 1.9), 'a08c84', bevel=.06, wob=.03); m.box((1.3, .9, z + 2.95), (.8, .8, .16), '7d6f70', bevel=.04); m.lathe([(.16, 0), (.2, .32)], 'c2694a', (1.3, .9, z + 3.0), 10)
    # each house carries a different trade
    if style == 0: # chandler: a giant candle lantern over the door
        m.box((0, -2.75, 2.85), (.12, 1.1, .12), wood); m.lathe([(.05, .0), (.26, .05), (.3, .12), (.3, .6), (.2, .75), (.03, .9)], '3d3840', (0, -3.15, 1.95), 8, smooth=False); m.lathe([(.25, .1), (.32, .3), (.25, .58)], 'ffd36b', (0, -3.15, 1.96), 8, shade=0)
    if style == 1: # weaver: striped cloth hung to dry
        for i in range(8): m.box((-1.75 + i * .5, -2.85, 2.38 - .02 * (i % 2)), (.5, 1.25, .05), ('f4ead6', '3f8f92')[i % 2], (.42, 0, 0), .01); m.ball((-1.75 + i * .5, -3.42, 2.1), (.5, .08, .26), ('f4ead6', '3f8f92')[i % 2], sub=1)
        for x in (-2, 2): m.tube([(x, -3.35, 0), (x, -3.35, 2.15)], .06, wood)
    if style == 2: # brewer: kettle on the ridge, barrels by the door
        m.lathe([(.2, 0), (.62, .12), (.78, .5), (.6, .9), (.3, 1.05), (.34, 1.12), (.08, 1.25)], 'c07a3c', (-1.0, 0, z + H - .02), 18); m.tube([(-1.6, 0, z + H + .4), (-2.1, 0, z + H + .6), (-2.25, 0, z + H + 1.0)], [.16, .11, .09], 'c07a3c')
        for x, y in ((1.55, -2.75), (2.15, -2.7)): barrel(m, (x, y, 0))
    if style == 3: # bellfounder: a small bell cote
        for x in (-1.5, -.7):
            for y in (-.35, .35): m.box((x, y, z + H + .35), (.1, .1, 1.1), wood)
        m.lathe([(.8, 0), (.45, .28), (.05, .7)], '9877b0', (-1.1, 0, z + H + .88), 4, (0, 0, math.pi / 4), smooth=False); m.lathe([(.3, 0), (.24, .12), (.2, .34), (.06, .44)], 'd9a441', (-1.1, 0, z + H + .3), 14)
    for x in (-1.5, 1.5): # flower boxes
        m.box((x, -2.42, 1.32), (.85, .24, .18), wood, bevel=.02); m.fur((x, -2.44, 1.46), (.8, .3, .26), ('3f8a4e', '8ccf62'), 26, .15, .2); [m.ball((x - .3 + i * .15, -2.5 - .05 * (i % 2), 1.58), (.1, .1, .09), ('ff7a5a', 'ffd45e', 'f6a8c8')[i % 3], sub=1) for i in range(5)]
    for i in range(3): m.canopy((2.45, 1.9 - i * .5, .4 + i * .45), (.5, .8, .8), '2b6a50', '83bd5a', 45, .2)
def window(m, p, s, side, wood):
    r = (0, 0, 0) if not side else (0, 0, math.pi / 2); d = Vector((0, s, 0)) if not side else Vector((s, 0, 0)); p = Vector(p)
    m.box(p, (.74, .12, .84), wood, r, .03, .012); m.box(p + d * .05, (.56, .1, .66), 'ffe08a', r, .01, shade=.12); m.box(p + d * .1, (.05, .06, .66), wood, r, 0); m.box(p + d * .1, (.56, .06, .05), wood, r, 0)
    u = Vector((1, 0, 0)) if not side else Vector((0, 1, 0))
    for q in (-1, 1): m.box(p + u * q * .52 + d * .07, (.27, .07, .84), '4f8f86', r, .02, .012)
def barrel(m, p):
    m.lathe([(.24, 0), (.31, .2), (.33, .38), (.31, .56), (.24, .76)], '9a6238', p, 14, smooth=False)
    for z in (.14, .56): m.lathe([(.305, 0), (.315, .07)], '4a4550', Vector(p) + Vector((0, 0, z)), 14)
for i in range(4): single(f'house_{i}', lambda m, i=i: house(m, i))
def spring(m): # a stone moth cups the town spring
    for ring, (r, n, h) in enumerate(((1.25, 18, .5), (1.05, 14, .2))):
        for i in range(n): a = TAU * i / n; m.box((math.cos(a) * r, math.sin(a) * r, h / 2), (.3, TAU * r / n * .96, h), mix(rgb('a39a94'), rgb('cbbda6'), R.random()), (0, 0, a), .05, .02)
    m.lathe([(1.0, .3), (1.0, .36)], '64d0d4', seg=24, shade=0, dirt=.04); m.lathe([(.42, .2), (.3, .5), (.2, .9), (.34, 1.2), (.42, 1.26)], 'b3a89c', seg=12, smooth=False)
    m.ball((0, 0, 1.62), (.34, .34, .62), 'c9bdae'); m.ball((0, 0, 2.02), (.3, .3, .3), 'c9bdae')
    for s in (-1, 1): m.ball((0, s * .45, 1.85), (.12, .85, .62), 'd8cdbb', (s * .45, 0, 0)); m.ball((0, s * .32, 1.45), (.1, .55, .42), 'c2b6a6', (-s * .4, 0, 0)); m.tube([(.05, s * .06, 2.12), (.12, s * .2, 2.4), (.2, s * .3, 2.45)], [.03, .02, .03], 'c9bdae', 5)
    m.ball((.12, 0, 1.55), (.3, .3, .3), '9ff3ec', shade=0)
single('spring', spring)
def lantern(m):
    m.lathe([(.2, 0), (.16, .16), (.08, .22)], '8f8a8c', seg=8, smooth=False); m.tube([(0, 0, .1), (.03, 0, 1.0), (0, 0, 1.9), (.16, 0, 2.2), (.42, 0, 2.15)], [.07, .055, .05, .045, .03], '5a4238'); m.lathe([(.03, 0), (.15, .05), (.16, .1), (.13, .42), (.2, .46), (.02, .62)], '3d3840', (.42, 0, 1.5), 6, smooth=False); m.lathe([(.14, .1), (.17, .2), (.15, .4)], 'ffd36b', (.42, 0, 1.5), 8, shade=0)
single('lantern', lantern)
def waystone(m): # two roots grown into a hook, holding a bell over a lit slab
    for i in range(7): a = TAU * i / 7; m.box((math.cos(a) * .62, math.sin(a) * .62, .1), (.5, .5, .24), mix(rgb('8f8a98'), rgb('b9b0b8'), R.random()), (0, 0, a), .06, .03)
    m.lathe([(.5, .16), (.46, .25)], '7ff0e0', seg=20, shade=0, dirt=.03); m.lathe([(.3, .2), (.27, .28)], '4a4458', seg=20)
    for s in (-1, 1): m.tube([(0, s * .72, -.1), (0, s * .8, .7), (0, s * .66, 1.6), (0, s * .3, 2.25), (0, s * -.12, 2.45)], [.2, .15, .12, .09, .03], '6b4a3c', 9); m.fur((0, s * .55, 1.95), (.5, .7, .6), ('2f7a5c', '9cd676'), 38, .2, .4, .6)
    m.tube([(0, 0, 2.4), (0, 0, 2.0)], .02, '3d3840', 5); m.lathe([(.3, 1.45), (.27, 1.52), (.2, 1.72), (.15, 1.9), (.04, 2.0)], 'e0a83f', seg=20, shade=.4); m.ball((0, 0, 1.42), (.15, .15, .17), '7ff0e0', shade=0)
single('waystone', waystone)
single('barrels', lambda m: (barrel(m, (0, 0, 0)), barrel(m, (.6, .25, 0)), m.box((.1, .72, .27), (.55, .55, .54), 'a8743f', (0, 0, .3), .03, .01), m.box((.1, .72, .27), (.6, .1, .58), '7a5230', (0, 0, .3), .02)))
def menhir(m):
    m.box((0, 0, 1.15), (.72, .5, 2.5), '9b93a0', (.05, .04, 0), .12, .08, .72, shade=.45); m.lathe([(.3, 0), (.32, .05), (.26, .14)], 'e9b04a', (.02, -.24, 1.35), 14, (math.pi / 2, 0, 0)); m.fur((0, 0, .15), (.9, .7, .4), ('4d7a4a', '9cc46a'), 40, .17, .2, .5, 0)
single('stone', menhir)

# ------------------------------------------------------------------ characters: node names are what the game animates
def rig(kind, body, limbs):
    b = M(); body(b); o = b.obj('body')
    for name, loc, f, child in limbs: m = M(); f(m); m.obj(name, loc, o if child else None)
def wayfarer(kind, coat, trim, mask, hair, extra_head, extra_body, right, left, wide=1.0):
    def body(m):
        w = wide
        m.lathe([(.40, .30), (.385, .42), (.30, .66), (.215, .90), (.225, 1.02), (.17, 1.13)], coat, seg=36, fold=.10, nf=9, sy=w, shade=.4) # coat with folds
        m.lathe([(.415, .285), (.42, .33), (.40, .375)], trim, seg=36, fold=.10, nf=9, sy=w); m.lathe([(.245, .82), (.25, .86), (.235, .905)], '5a3b2c', seg=20, sy=w) # hem, belt
        m.box((.235, 0, .862), (.05, .11, .1), 'e8b14c', bevel=.02); m.ball((.17, .2 * w, .80), (.14, .1, .16), '7d5238') # buckle, pouch
        m.lathe([(.10, 1.1), (.27, 1.05), (.29, 1.11), (.21, 1.2), (.12, 1.21)], trim, seg=22, fold=.07, nf=6, sy=w) # scarf
        m.tube([(-.2, .06, 1.12), (-.33, .1, .98), (-.40, .16, .78), (-.46, .14, .62)], [.07, .075, .065, .03], trim, 7)
        for s in (-1, 1): m.ball((0, s * .235 * w, 1.03), (.25, .2, .2), C(coat) * 1.15)
        extra_body(m)
    def head(m):
        m.ball((0, 0, .02), (.44, .44, .47), hair, lump=.05); m.ball((.085, 0, 0), (.35, .385, .435), mask, shade=.18, dirt=.04)
        for s in (-1, 1): m.ball((.245, s * .085, .025), (.045, .075, .115), '20222f', shade=0); m.ball((.268, s * .073, .055), (.014, .026, .034), 'ffffff', sub=1, shade=0); m.ball((.225, s * .135, -.075), (.04, .07, .045), mix(C(mask), rgb('e8735c'), .5), shade=0)
        m.box((.262, 0, -.095), (.012, .07, .014), '6b4630', bevel=0)
        extra_head(m)
    def leg(m): m.tube([(0, 0, .02), (0, 0, -.2)], [.085, .075], '4a3c40', 8); m.lathe([(.09, -.33), (.1, -.24), (.115, -.17), (.1, -.15)], '6b4630', seg=10); m.ball((.055, 0, -.335), (.29, .165, .15), '6b4630', flat=-.35)
    def arm(extra):
        def f(m): m.tube([(0, 0, .02), (.03, 0, -.17), (.09, 0, -.34)], [.085, .095, .115], C(coat) * 1.1, 9); m.tube([(.082, 0, -.32), (.095, 0, -.37)], [.122, .115], trim, 9); m.ball((.115, 0, -.43), (.135, .12, .14), mask); extra(m)
        return f
    ASSETS[kind] = lambda: rig(kind, body, [('head', (0, 0, 1.38), head, True), ('legl', (0, .13 * wide, .4), leg, False), ('legr', (0, -.13 * wide, .4), leg, False), ('arml', (0, .27 * wide, 1.04), arm(left), True), ('armr', (0, -.27 * wide, 1.04), arm(right), True)])
none = lambda m: None
def cinder_head(m): m.lathe([(.33, .1), (.36, .13), (.25, .2), (.2, .34), (.13, .5), (.02, .62)], '8c3436', (-.03, 0, 0), 18, (0, -.28, 0), .06, 5); m.lathe([(.262, .17), (.255, .235)], 'ff9d57', (-.03, 0, 0), 18, (0, -.28, 0)); m.fur((-.12, 0, -.08), (.38, .46, .36), ('6e2a26', 'e0703f'), 34, .2, .8, .5)
def staff(m): m.tube([(.14, 0, -.98), (.15, 0, -.2), (.13, 0, .28)], [.028, .032, .036], '5a4238', 7); [m.tube([(.13, 0, .25), (.13 + math.cos(a) * .13, math.sin(a) * .13, .36), (.13 + math.cos(a) * .06, math.sin(a) * .06, .56)], [.03, .028, .008], '3d3840', 5) for a in (0, 2.1, 4.2)]; m.ball((.13, 0, .42), (.17, .17, .2), 'ffb04d', shade=0)
wayfarer('cinderwright', 'a03c3c', 'ff9d57', 'f6e2c4', '6e2a26', cinder_head, none, staff, none)
def root_head(m):
    m.fur((-.08, 0, .06), (.5, .56, .56), ('2f6a40', '9cd062'), 85, .2, .5, .6, -.35)
    for s in (-1, 1): m.tube([(-.02, s * .15, .2), (-.05, s * .28, .4), (.03, s * .33, .58)], [.045, .035, .008], 'a87a4c', 6); m.tube([(-.05, s * .27, .38), (-.12, s * .38, .47)], [.03, .006], 'a87a4c', 5)
def shield(m): m.lathe([(.40, 0), (.42, .04), (.36, .09), (.1, .14)], 'a87a4c', (.2, .1, -.32), 16, (-math.pi / 2, 0, 0), smooth=False); m.lathe([(.43, .0), (.44, .06)], '6b4630', (.2, .1, -.32), 16, (-math.pi / 2, 0, 0)); [m.leaf(Vector((.2, .25, -.32)), Vector((0, 1, 0)), .26, '8fce5a', None, .5, 0, k * TAU / 5) for k in range(5)]
def club(m): m.tube([(.12, 0, -.62), (.15, 0, -.2), (.17, 0, .3)], [.035, .06, .14], '7d5238', 9); m.ball((.17, 0, .32), (.32, .32, .3), '8a5c3c', lump=.25); [m.lathe([(.035, 0), (.003, .13)], 'e9e2d6', (.17 + math.cos(a) * .13, math.sin(a) * .13, .32), 5, (-math.sin(a) * 1.3, math.cos(a) * 1.3, 0)) for a in (0, 1.25, 2.5, 3.8, 5)]
wayfarer('rootwarden', '4d7348', 'd0a060', 'd9b184', '2f6a40', root_head, lambda m: m.fur((0, 0, 1.06), (.62, .84, .3), ('3a7043', '8fce5a'), 40, .2, .6, .6), club, shield, 1.28)
def gale_head(m): m.fur((-.07, 0, .07), (.48, .5, .5), ('2f7f86', 'bfe8dc'), 70, .22, .75, .45, -.3); [m.leaf(Vector((-.12, .1 * s, .22)), Vector((-.3, s, .3)), .5 + .06 * s, c, None, .28, -.45, 1.57) for s, c in ((-1, 'f7f1e1'), (1, 'ff9d57'))]
def bow(m): m.tube([(.0, 0, -1.02), (.16, 0, -.84), (.2, 0, -.62), (.13, 0, -.43), (.2, 0, -.24), (.16, 0, -.02), (.0, 0, .16)], [.012, .025, .032, .036, .032, .025, .012], '8a5a36', 7); m.tube([(.0, 0, -1.02), (-.02, 0, -.43), (.0, 0, .16)], .006, 'f7f1e1', 4)
wayfarer('galestring', 'ece4cf', '3f9a9c', 'fbf4e4', '2f7f86', gale_head, lambda m: (m.lathe([(.075, 0), (.1, .5)], '8a5a36', (-.27, -.1, .72), 10, (.35, -.12, 0)), [m.leaf(Vector((-.3 - .02 * k, -.28 + .035 * k, 1.2)), Vector((1, 0, 0)), .22, ('ff9d57', 'f7f1e1')[k % 2], None, .4, 0, 4.7) for k in range(4)]), bow, none)
def brine_head(m): m.lathe([(.46, .13), (.47, .155), (.27, .21), (.22, .33), (.13, .42), (.02, .45)], '2f6fa0', (-.02, 0, 0), 24, (0, -.08, 0), .05, 8); m.lathe([(.27, .2), (.26, .255)], '8fe0e6', (-.02, 0, 0), 20, (0, -.08, 0)); m.fur((-.1, 0, -.12), (.4, .48, .4), ('2a5c74', '8fe0e6'), 36, .24, .85, .42)
def dipper(m): m.tube([(.12, 0, -.75), (.15, 0, .1), (.22, 0, .3), (.34, 0, .3)], [.026, .03, .026, .02], '5a4238', 7); m.lathe([(.04, 0), (.13, .06), (.15, .18), (.13, .2)], 'd9a441', (.36, 0, .1), 12); m.ball((.36, 0, .3), (.22, .22, .25), 'a6f0f2', shade=.1)
wayfarer('brinekeeper', '3a75a8', '8fe0e6', 'eaf7f2', '2a5c74', brine_head, none, dipper, none)
wayfarer('odile', '6c5788', 'f2b84b', 'ecc9a0', '4a3550', lambda m: (m.lathe([(.44, .12), (.45, .15), (.25, .2), (.22, .34), (.03, .38)], 'f2b84b', seg=22), m.fur((-.1, 0, -.05), (.4, .48, .45), ('3a2842', '7a5a86'), 40, .22, .85, .4)), none, lambda m: m.tube([(.13, 0, -1.0), (.13, 0, .35)], .03, '5a4238'), none)
wayfarer('isk', 'b06f3f', '6fc0b0', 'dcb48c', '7a3f2a', lambda m: (m.fur((-.05, 0, .08), (.48, .5, .5), ('7a3f2a', 'd97a45'), 60, .18, .3, .6, -.2), [m.lathe([(.075, 0), (.08, .05)], '3d3840', (.2, s * .09, .17), 12, (0, math.pi / 2 - .4, 0)) for s in (-1, 1)]), lambda m: (m.ball((-.36, 0, .92), (.46, .6, .66), '8a5c3c', lump=.12), m.lathe([(.1, 0), (.16, .1), (.13, .25), (.04, .3)], 'c07a3c', (-.42, .2, 1.18), 12)), none, none)

def eyes(m, x, y, z, s=1.0, col='20222f'):
    for q in (-1, 1): m.ball((x, q * y, z), (.07 * s, .12 * s, .17 * s), col, shade=0); m.ball((x + .032 * s, q * y * .88, z + .045 * s), (.02 * s, .04 * s, .05 * s), 'ffffff', sub=1, shade=0)
def dripling(m): # a puddle that borrowed a lily pad
    m.lathe([(.44, .0), (.47, .06), (.45, .2), (.36, .42), (.24, .58), (.1, .72), (.02, .8)], '4ab3dc', seg=26, fold=.07, nf=5, shade=.35); m.lathe([(.50, .0), (.53, .025), (.44, .07)], 'a6e8f2', seg=26, fold=.09, nf=7)
    eyes(m, .375, .13, .34); m.ball((.41, 0, .2), (.05, .12, .06), '256a8c', shade=0)
    m.lathe([(.34, 0), (.36, .02), (.04, .05)], '5fa858', (-.04, 0, .74), 18, (.1, -.15, 0), .1, 2); m.tube([(-.04, 0, .74), (-.1, 0, .92), (-.02, 0, 1.02)], [.02, .015, .01], '4a8a4a', 5); [m.leaf(Vector((-.02, 0, 1.0)), Vector((math.cos(k * 1.05) * .8, math.sin(k * 1.05) * .8, .8)), .16, 'ffb3cf', None, .6, 0, k * 1.05) for k in range(6)]
    for a in (1.2, 2.6, 4.4): m.ball((math.cos(a) * .55, math.sin(a) * .55, .04), (.14, .14, .09), '7fd0ea')
ASSETS['dripling'] = lambda: rig('dripling', dripling, [])
def lampwing(m):
    m.ball((.04, 0, 1.06), (.38, .36, .34), '7a5570'); m.fur((-.02, 0, 1.0), (.44, .46, .36), ('c99a86', 'fbe6cc'), 60, .15, .5, .6); eyes(m, .215, .09, 1.1, .8)
    m.lathe([(.03, 0), (.13, .06), (.2, .2), (.19, .36), (.1, .46)], 'ffc44f', (-.13, 0, .5), 14, (0, .25, 0), shade=0); [m.lathe([(.125 + .07 * math.sin((i + 1) * .75), 0), (.13 + .07 * math.sin((i + 1) * .75), .025)], '7a5570', (-.1 - .0 * i, 0, .58 + i * .11), 14, (0, .25, 0)) for i in range(3)]
    for s in (-1, 1): m.tube([(.13, s * .06, 1.2), (.26, s * .15, 1.4), (.4, s * .2, 1.42)], [.018, .014, .01], '4a3550', 5); [m.leaf(Vector((.26 + .035 * k, s * (.15 + .012 * k), 1.4)), Vector((0, s, .4)), .11, 'fbe6cc', None, .3, 0, 1.57 + s * .2) for k in range(4)]
def moth(s):
    def f(m):
        for (x, y, dx, dy, c, z) in ((.08, .42, .62, .86, 'e08a5c', 0), (-.24, .3, .46, .58, 'b5606c', -.03)):
            m.ball((x, s * y, z), (dx, dy, .045), c, lump=.12, shade=0, dirt=.22); m.ball((x, s * (y + .1), z + .024), (dx * .42, dy * .36, .02), 'ffe0a0', shade=0); m.ball((x, s * (y + .1), z + .034), (dx * .2, dy * .17, .02), '4a3550', shade=0)
    return f
ASSETS['lampwing'] = lambda: rig('lampwing', lampwing, [('wingl', (-.02, .12, 1.08), moth(1), True), ('wingr', (-.02, -.12, 1.08), moth(-1), True)])
def thistle(m):
    m.ball((0, 0, .8), (.6, .6, .56), '6f9a4a', lump=.05); m.fur((0, 0, .78), (.62, .62, .6), ('41703c', '9cc45c'), 70, .17, -.2, .55, -1); m.fur((0, 0, 1.12), (.5, .5, .42), ('a1488f', 'ffb8e6'), 85, .3, -.55, .24, .0)
    m.ball((.24, 0, .82), (.2, .4, .3), 'e9e6b0', shade=.1); eyes(m, .335, .1, .84, .75); m.box((.345, 0, .73), (.02, .16, .03), '41703c', (0, 0, 0), .0)
    for s in (-1, 1): m.tube([(0, s * .27, .8), (.08, s * .42, .7), (.16, s * .45, .85)], [.03, .025, .02], '56733f', 6); m.leaf(Vector((.16, s * .45, .85)), Vector((.4, s, .3)), .2, '8fbf55', None, .6)
sl = lambda m: (m.tube([(0, 0, .05), (.03, 0, -.22), (-.01, 0, -.48)], [.03, .028, .03], '56733f', 6), m.ball((.05, 0, -.5), (.2, .13, .09), '41703c'))
ASSETS['thistlejack'] = lambda: rig('thistlejack', thistle, [('legl', (0, .13, .55), sl, False), ('legr', (0, -.13, .55), sl, False)])
def shardback(m):
    m.ball((-.04, 0, .52), (1.35, 1.08, .78), '6d7888', lump=.16, smooth=False, shade=.45, freq=2.2); m.ball((.66, 0, .42), (.52, .5, .42), '8c98a6', lump=.1); m.ball((.86, 0, .33), (.24, .38, .2), 'aab4bd'); eyes(m, .845, .15, .5, .7, '1f5f66')
    for x in (-.36, .3):
        for s in (-1, 1): m.lathe([(.19, 0), (.17, .08), (.13, .26), (.17, .42)], '5b6472', (x, s * .38, 0), 10); [m.ball((x + .15, s * .38 + k * .09, .05), (.1, .08, .08), 'c9d2d6', sub=1) for k in (-1, 0, 1)]
    for i, (x, y, h, r) in enumerate(((.25, .1, .62, .13), (.05, -.16, .85, .16), (-.16, .14, 1.0, .18), (-.36, -.12, .78, .15), (-.55, .06, .5, .12), (.08, .32, .45, .1), (-.2, -.36, .5, .11), (-.4, .32, .42, .1))): m.lathe([(r * .7, -.1), (r, h * .55), (.005, h)], mix(rgb('3f9fb8'), rgb('b5fff0'), i % 3 / 2), (x, y, .72), 6, (-y * 1.1, x * .5 - .15, 0), smooth=False, shade=.5)
    m.fur((-.1, 0, .72), (1.0, .95, .4), ('4d7a4a', '9cc46a'), 36, .16, .3, .6, .2)
ASSETS['shardback'] = lambda: rig('shardback', shardback, [])
def tollmaw(m): # a cracked bronze bell with a mouth where the rim should be
    B = 'c08a3a'; m.lathe([(1.16, .85), (1.2, .95), (1.04, 1.15), (.9, 1.6), (.8, 2.05), (.66, 2.4), (.38, 2.66), (.05, 2.74)], B, seg=36, shade=.45, dirt=.2); m.lathe([(1.05, .87), (.95, 1.2)], '3a2030', seg=30, cap=False)
    for z, r in ((1.12, 1.09), (1.62, .925), (2.2, .775)): m.lathe([(r, -.05), (r + .05, 0), (r, .05)], 'e8b85a', (0, 0, z), 36)
    for i in range(18): a = TAU * i / 18; m.lathe([(.085, 0), (.005, -.26 - .1 * (i % 2))][::-1], 'f0e4c8', (math.cos(a) * 1.08, math.sin(a) * 1.08, .9), 6)
    for s in (-1, 1):
        m.ball((.74, s * .3, 1.93), (.2, .36, .34), '3a2030', shade=0); m.ball((.81, s * .3, 1.92), (.12, .22, .22), 'ff8a4a', shade=0); m.box((.8, s * .32, 2.14), (.16, .46, .12), '8a5f2a', (s * .35, 0, 0), .04)
        m.tube([(0, s * .72, 2.1), (.1, s * 1.18, 1.85), (.3, s * 1.32, 1.35)], [.13, .15, .19], '5a4658', 9); m.ball((.36, s * 1.33, 1.2), (.46, .42, .44), '6d5569', lump=.1); [m.ball((.56, s * 1.33 + k * .13, 1.08), (.2, .13, .16), '6d5569') for k in (-1, 0, 1)]
    m.tube([(-.18, 0, 2.7), (-.16, 0, 2.95), (0, 0, 3.04), (.16, 0, 2.95), (.18, 0, 2.7)], .075, 'e8b85a', 8); m.tube([(.9, -.12, 1.62), (.96, .0, 1.42), (.98, -.1, 1.28), (1.08, .02, 1.1)], [.012, .03, .03, .015], '3a2030', 5)
    m.fur((0, 0, 2.55), (1.15, 1.15, .6), ('3f6f48', 'a4c868'), 60, .28, .5, .55, .1)
tl = lambda m: (m.tube([(0, 0, .15), (.05, 0, -.3), (0, 0, -.62)], [.22, .19, .24], '5a4658', 10), m.ball((.14, 0, -.7), (.82, .58, .3), '6d5569', flat=-.3), [m.ball((.5, k * .17, -.72), (.22, .16, .18), 'e9dcc4') for k in (-1, 0, 1)])
ASSETS['tollmaw'] = lambda: rig('tollmaw', tollmaw, [('legl', (0, .5, .8), tl, False), ('legr', (0, -.5, .8), tl, False), ('tongue', (.2, 0, 1.15), lambda m: (m.tube([(0, 0, .3), (.1, 0, -.1), (.3, 0, -.32)], [.2, .24, .3], 'c4495a', 10), m.ball((.36, 0, -.38), (.72, .62, .5), 'd9606c')), True)])

# ------------------------------------------------------------------ tileable ground textures
def textures():
    n = 512; g = np.random.default_rng(3)
    def fbm(beta, stretch=1.0): # periodic noise straight from the frequency domain
        fx, fy = np.meshgrid(np.fft.fftfreq(n) * n, np.fft.fftfreq(n) * n); f = np.hypot(fx * stretch, fy); f[0, 0] = 1
        a = np.fft.ifft2(np.fft.fft2(g.normal(size=(n, n))) * (f ** -beta) * (f > 1.5)).real; r = np.argsort(np.argsort(a.ravel())).reshape(n, n) / (n * n); return .5 + (r - .5) * .98
    def cobbles(k):
        px, py = np.meshgrid((np.arange(n) + .5) / n * k, (np.arange(n) + .5) / n * k); w = fbm(1.8); px = px + (w - .5) * .25; py = py + (np.roll(w, 99) - .5) * .25
        jx, jy, tone = g.uniform(.2, .8, (k, k)), g.uniform(.25, .75, (k, k)), g.uniform(0, 1, (k, k)); d1 = np.full((n, n), 9.); d2 = d1.copy(); idc = np.zeros((n, n))
        cx, cy = np.floor(px).astype(int), np.floor(py).astype(int)
        for oy in range(-2, 3):
            for ox in range(-2, 3):
                ix, iy = cx + ox, cy + oy; a, b = np.abs(px - ix - jx[iy % k, ix % k]), np.abs(py - iy - jy[iy % k, ix % k]); d = (a ** 3 + b ** 3) ** (1 / 3) # squarish stones
                near = d < d1; d2 = np.where(near, d1, np.minimum(d2, d)); idc = np.where(near, tone[iy % k, ix % k], idc); d1 = np.where(near, d, d1)
        return np.clip((d2 - d1) * 2.2, 0, 1), idc
    def save(name, chans):
        a = np.ones((n, n, 4), np.float32); 
        for i, c in enumerate(chans): a[..., i] = c
        im = bpy.data.images.new(name, n, n, alpha=False); im.colorspace_settings.name = 'Non-Color'; im.pixels.foreach_set(a.ravel()); im.filepath_raw = os.path.join(OUT, name + '.png'); im.file_format = 'PNG'; im.save()
    save('noise', [fbm(1.9), fbm(1.0), fbm(1.25, 3.5)]); e, t = cobbles(11); save('cobble', [e, t, fbm(.9)])

if not ONLY or ONLY in 'textures': textures()
for name, f in ASSETS.items():
    if ONLY and ONLY not in name: continue
    R.seed(name); clear(); f(); tris = sum(len(p.vertices) - 2 for o in bpy.data.objects if o.type == 'MESH' for p in o.data.polygons); export(name); print(f'[art] {name}: {tris} triangles')
