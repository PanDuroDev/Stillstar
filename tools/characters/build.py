"""Builds the original characters: meshes, weights, and textures.

blender --background --factory-startup --python tools/characters/build.py -- maren [more names]

Writes <name>.json, <name>.bin and three textures to .asset_cache/cast, for tools/build_cast.gd.
"""

import importlib
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True

OUTPUT = os.path.join(HERE, "..", "..", ".asset_cache", "cast")

if __name__ == "__main__":
    os.makedirs(OUTPUT, exist_ok=True)
    for name in sys.argv[sys.argv.index("--") + 1:]:
        importlib.import_module("cast_" + name).build(os.path.join(OUTPUT, name))
