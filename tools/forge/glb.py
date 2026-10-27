"""Minimal binary glTF 2.0 writer: one skinned mesh with several primitives
and a joint hierarchy with identity rest rotations, or one static mesh."""
import json
import struct

import numpy as np

FLOAT, USHORT, UBYTE, UINT = 5126, 5123, 5121, 5125


class GlbWriter:
    def __init__(self):
        self.bin = bytearray()
        self.views = []
        self.accessors = []

    def _add(self, arr, comp, typ, normalized=False, target=None, minmax=False):
        arr = np.ascontiguousarray(arr)
        while len(self.bin) % 4:
            self.bin += b"\0"
        off = len(self.bin)
        self.bin += arr.tobytes()
        view = {"buffer": 0, "byteOffset": off, "byteLength": arr.nbytes}
        if target:
            view["target"] = target
        self.views.append(view)
        count = arr.shape[0]
        acc = {"bufferView": len(self.views) - 1, "componentType": comp, "count": int(count), "type": typ}
        if normalized:
            acc["normalized"] = True
        if minmax:
            acc["min"] = arr.min(axis=0).tolist()
            acc["max"] = arr.max(axis=0).tolist()
        self.accessors.append(acc)
        return len(self.accessors) - 1

    def write_static(self, path, parts, name="Prop"):
        """parts: list of dicts {name, positions, normals, colors(u8 rgba), indices}."""
        materials = []
        prims = []
        for part in parts:
            attrs = {
                "POSITION": self._add(part["positions"].astype(np.float32), FLOAT, "VEC3", target=34962, minmax=True),
                "NORMAL": self._add(part["normals"].astype(np.float32), FLOAT, "VEC3", target=34962),
                "COLOR_0": self._add(part["colors"].astype(np.uint8), UBYTE, "VEC4", normalized=True, target=34962),
            }
            idx = self._add(part["indices"].astype(np.uint32).ravel(), UINT, "SCALAR", target=34963)
            materials.append({"name": part["name"], "pbrMetallicRoughness": {"baseColorFactor": [1, 1, 1, 1]}})
            prims.append({"attributes": attrs, "indices": idx, "material": len(materials) - 1})
        doc = {
            "asset": {"version": "2.0", "generator": "Primal Rift prop forge"},
            "scene": 0,
            "scenes": [{"nodes": [0]}],
            "nodes": [{"name": name, "mesh": 0}],
            "meshes": [{"name": name, "primitives": prims}],
            "materials": materials,
            "accessors": self.accessors,
            "bufferViews": self.views,
            "buffers": [{"byteLength": len(self.bin)}],
        }
        self._finish(path, doc)

    def _finish(self, path, doc):
        js = json.dumps(doc, separators=(",", ":")).encode()
        while len(js) % 4:
            js += b" "
        while len(self.bin) % 4:
            self.bin += b"\0"
        total = 12 + 8 + len(js) + 8 + len(self.bin)
        with open(path, "wb") as f:
            f.write(struct.pack("<III", 0x46546C67, 2, total))
            f.write(struct.pack("<II", len(js), 0x4E4F534A))
            f.write(js)
            f.write(struct.pack("<II", len(self.bin), 0x004E4942))
            f.write(self.bin)

    def write(self, path, bones, parts, name="Creature"):
        """bones: list of (name, parent_index or -1, world_position).
        parts: list of dicts {name, positions, normals, colors(u8 rgba),
        uvs (optional), joints (u16 x4), weights (u8 x4 normalized), indices}."""
        nodes = []
        world = [np.asarray(b[2], float) for b in bones]
        for i, (bname, parent, pos) in enumerate(bones):
            local = world[i] - (world[parent] if parent >= 0 else 0.0)
            nodes.append({"name": bname, "translation": [float(x) for x in local]})
        for i, (_, parent, _) in enumerate(bones):
            if parent >= 0:
                nodes[parent].setdefault("children", []).append(i)
        ibm = np.zeros((len(bones), 4, 4), np.float32)
        for i, w in enumerate(world):
            m = np.eye(4, dtype=np.float32)
            m[:3, 3] = -w
            ibm[i] = m.T  # column-major
        ibm_acc = self._add(ibm.reshape(len(bones), 16), FLOAT, "MAT4")

        materials = []
        prims = []
        for part in parts:
            attrs = {
                "POSITION": self._add(part["positions"].astype(np.float32), FLOAT, "VEC3", target=34962, minmax=True),
                "NORMAL": self._add(part["normals"].astype(np.float32), FLOAT, "VEC3", target=34962),
                "COLOR_0": self._add(part["colors"].astype(np.uint8), UBYTE, "VEC4", normalized=True, target=34962),
                "JOINTS_0": self._add(part["joints"].astype(np.uint16), USHORT, "VEC4", target=34962),
                "WEIGHTS_0": self._add(part["weights"].astype(np.uint8), UBYTE, "VEC4", normalized=True, target=34962),
            }
            if part.get("uvs") is not None:
                attrs["TEXCOORD_0"] = self._add(part["uvs"].astype(np.float32), FLOAT, "VEC2", target=34962)
            idx = self._add(part["indices"].astype(np.uint32).ravel(), UINT, "SCALAR", target=34963)
            materials.append({"name": part["name"], "pbrMetallicRoughness": {"baseColorFactor": [1, 1, 1, 1]}})
            prims.append({"attributes": attrs, "indices": idx, "material": len(materials) - 1})

        mesh_node = len(nodes)
        nodes.append({"name": name + "Mesh", "mesh": 0, "skin": 0})
        root = len(nodes)
        nodes.append({"name": name, "children": [0, mesh_node]})
        doc = {
            "asset": {"version": "2.0", "generator": "Primal Rift creature forge"},
            "scene": 0,
            "scenes": [{"nodes": [root]}],
            "nodes": nodes,
            "meshes": [{"name": name + "Mesh", "primitives": prims}],
            "materials": materials,
            "skins": [{"joints": list(range(len(bones))), "inverseBindMatrices": ibm_acc, "skeleton": 0}],
            "accessors": self.accessors,
            "bufferViews": self.views,
            "buffers": [{"byteLength": len(self.bin)}],
        }
        self._finish(path, doc)
