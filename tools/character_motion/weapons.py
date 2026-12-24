"""Simple display weapons. Blade or barrel along +Y, edge or gun top along +Z, grip at the origin."""

import math

import bmesh
import bpy

COLORS = {
    "steel": ((0.62, 0.70, 0.80), 0.25), "edge": ((0.90, 0.95, 1.0), 0.2), "gold": ((0.86, 0.60, 0.20), 0.35),
    "grip": ((0.10, 0.09, 0.14), 0.8), "wood": ((0.32, 0.15, 0.09), 0.7), "cloth": ((0.70, 0.08, 0.12), 0.9),
    "gun": ((0.09, 0.10, 0.13), 0.45), "panel": ((0.80, 0.82, 0.86), 0.5), "glow": ((0.10, 0.75, 0.85), 0.3),
}


def material(name):
    found = bpy.data.materials.get("Weapon_" + name)
    if found:
        return found
    color, roughness = COLORS[name]
    made = bpy.data.materials.new("Weapon_" + name)
    made.use_nodes = True
    shader = next(node for node in made.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Roughness"].default_value = roughness
    made.diffuse_color = (*color, 1)
    return made


class Builder:
    def __init__(self, name):
        self.name, self.mesh, self.slots = name, bmesh.new(), []

    def slot(self, name):
        if name not in self.slots:
            self.slots.append(name)
        return self.slots.index(name)

    def loft(self, sections, paint, smooth=False):
        """sections: rings of (x, y, z) with equal counts; the ends are closed."""
        rings = [[self.mesh.verts.new((x, -z, y)) for x, y, z in ring] for ring in sections]
        count, faces = len(rings[0]), []
        for low, high in zip(rings, rings[1:]):
            for i in range(count):
                j = (i + 1) % count
                faces.append(self.mesh.faces.new((low[i], low[j], high[j], high[i])))
        faces += [self.mesh.faces.new(rings[0][::-1]), self.mesh.faces.new(rings[-1])]
        for face in faces:
            face.material_index = self.slot(paint)
            face.smooth = smooth

    def blade(self, outline, thickness, paint="steel"):
        """outline: (y, back z, front z) from guard to tip; a flat diamond section."""
        rings = []
        for y, back, front in outline:
            middle = (back + front) / 2
            half = thickness * min(1.0, abs(front - back) / 0.03) / 2
            rings.append([(-half, y, middle), (0, y, front), (half, y, middle), (0, y, back)])
        self.loft(rings, paint)

    def rod(self, points, paint, sides=10):
        """points: (y, radius) along the weapon."""
        self.loft([[(math.cos(math.tau * i / sides) * r, y, math.sin(math.tau * i / sides) * r) for i in range(sides)]
                   for y, r in points], paint, smooth=True)

    def box(self, x, y, z, paint, slant=0.0, cut=0.004):
        """Bevelled box from (low, high) ranges; slant moves its bottom along y."""
        def ring(inset, height):
            shift = slant * (z[1] - height)
            xs, ys = (x[0] + inset, x[1] - inset), (y[0] + inset + shift, y[1] - inset + shift)
            return [(xs[0], ys[0], height), (xs[1], ys[0], height), (xs[1], ys[1], height), (xs[0], ys[1], height)]
        self.loft([ring(cut, z[0]), ring(0, z[0] + cut), ring(0, z[1] - cut), ring(cut, z[1])], paint)

    def finish(self, forward):
        """forward: how far the weapon moves along itself, to put the right part in the hand."""
        bmesh.ops.translate(self.mesh, verts=self.mesh.verts, vec=(0, 0, forward))
        bmesh.ops.recalc_face_normals(self.mesh, faces=self.mesh.faces)
        data = bpy.data.meshes.new(self.name)
        self.mesh.to_mesh(data)
        self.mesh.free()
        for name in self.slots:
            data.materials.append(material(name))
        made = bpy.data.objects.new(self.name, data)
        bpy.context.scene.collection.objects.link(made)
        return made


def with_magazine(gun, forward, size, slant, plate):
    """The magazine is its own object, so a reload can take it out."""
    b = Builder("magazine_" + gun.name)
    b.box(*size, "gun", slant=slant)
    b.box(*plate, "panel", cut=0.002)
    b.finish(forward).parent = gun
    return gun


def sword():
    b = Builder("sword")
    b.rod([(-0.09, 0.012), (-0.085, 0.02), (-0.065, 0.02), (-0.06, 0.012)], "gold")
    b.rod([(-0.06, 0.0125), (0.0, 0.0145), (0.06, 0.0125)], "grip")
    b.box((-0.014, 0.014), (0.058, 0.08), (-0.075, 0.075), "gold")
    b.blade([(0.08, -0.021, 0.021), (0.12, -0.024, 0.024), (0.62, -0.018, 0.019), (0.76, -0.012, 0.014), (0.84, -0.001, 0.001)], 0.012)
    b.blade([(0.08, -0.006, 0.006), (0.56, -0.004, 0.004), (0.6, -0.001, 0.001)], 0.016, "glow")
    return b.finish(-0.012)


def greatsword():
    b = Builder("greatsword")
    b.rod([(-0.27, 0.014), (-0.262, 0.027), (-0.24, 0.027), (-0.23, 0.014)], "gold")
    b.rod([(-0.23, 0.0145), (0.07, 0.0155)], "grip")
    b.box((-0.022, 0.022), (0.066, 0.105), (-0.13, 0.13), "gold", cut=0.008)
    b.blade([(0.1, -0.05, 0.05), (0.2, -0.062, 0.066), (0.8, -0.055, 0.072), (1.08, -0.045, 0.08), (1.3, 0.03, 0.034)], 0.022)
    b.blade([(0.1, -0.02, 0.02), (0.92, -0.014, 0.016), (1.0, -0.001, 0.001)], 0.028, "cloth")
    return b.finish(-0.015)


def spear():
    b = Builder("spear")
    b.rod([(-0.72, 0.004), (-0.66, 0.017), (-0.6, 0.0145)], "gold")
    b.rod([(-0.6, 0.0135), (1.0, 0.0135)], "wood")
    b.rod([(0.98, 0.016), (1.0, 0.023), (1.05, 0.02), (1.08, 0.012)], "gold")
    b.rod([(0.9, 0.024), (0.94, 0.034), (0.985, 0.015)], "cloth")
    b.blade([(1.06, -0.012, 0.012), (1.13, -0.042, 0.042), (1.2, -0.03, 0.03), (1.4, -0.001, 0.001)], 0.018)
    return b.finish(0.42)


def pistol():
    b = Builder("pistol")
    b.box((-0.014, 0.014), (-0.028, 0.024), (-0.075, 0.038), "grip", slant=-0.22)
    b.box((-0.014, 0.014), (-0.04, 0.13), (0.032, 0.05), "gun")
    b.box((-0.016, 0.016), (-0.05, 0.145), (0.05, 0.08), "panel")
    b.box((-0.004, 0.004), (0.026, 0.062), (0.004, 0.01), "gun", cut=0.001)
    b.box((-0.004, 0.004), (0.058, 0.064), (0.006, 0.034), "gun", cut=0.001)
    b.box((-0.017, 0.017), (0.03, 0.09), (0.061, 0.067), "glow", cut=0.001)
    b.box((-0.003, 0.003), (0.13, 0.138), (0.08, 0.088), "gun", cut=0.001)
    b.box((-0.007, 0.007), (-0.044, -0.036), (0.08, 0.088), "gun", cut=0.001)
    return with_magazine(b.finish(0.008), 0.008, ((-0.0095, 0.0095), (-0.018, 0.014), (-0.076, 0.03)), -0.22,
                         ((-0.0125, 0.0125), (-0.049, 0.002), (-0.084, -0.0755)))


def rifle():
    b = Builder("rifle")
    b.box((-0.015, 0.015), (-0.03, 0.022), (-0.08, 0.034), "grip", slant=-0.25)
    b.box((-0.022, 0.022), (-0.09, 0.17), (0.03, 0.098), "gun")
    b.box((-0.024, 0.024), (-0.04, 0.12), (0.056, 0.094), "panel")
    b.box((-0.021, 0.021), (0.17, 0.42), (0.034, 0.088), "panel")
    b.box((-0.0225, 0.0225), (0.2, 0.38), (0.058, 0.066), "glow", cut=0.001)
    b.box((-0.009, 0.009), (0.42, 0.58), (0.056, 0.074), "gun")
    b.box((-0.013, 0.013), (0.57, 0.63), (0.051, 0.079), "gun")
    b.box((-0.014, 0.014), (-0.2, -0.085), (0.045, 0.085), "gun")
    b.box((-0.018, 0.018), (-0.28, -0.17), (-0.02, 0.092), "panel", cut=0.01)
    b.box((-0.012, 0.012), (-0.02, 0.1), (0.098, 0.106), "gun", cut=0.002)
    b.box((-0.016, 0.016), (0.0, 0.07), (0.106, 0.142), "gun", cut=0.006)
    return with_magazine(b.finish(0.008), 0.008, ((-0.013, 0.013), (0.07, 0.125), (-0.09, 0.05)), 0.18,
                         ((-0.0155, 0.0155), (0.09, 0.151), (-0.098, -0.089)))


ALL = (sword, greatsword, spear, pistol, rifle)
