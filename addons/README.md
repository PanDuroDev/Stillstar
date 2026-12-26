# Editor Add-ons

Third-party editor add-ons are installed locally and are excluded from Git because Terrain3D includes platform-specific native binaries.

From the project root, run:

```powershell
python tools/setup_editor_addons.py
```

The default command installs:

- Terrain3D 1.1.0 stable.
- Phantom Camera 0.12.1.1.
- LimboAI 1.9.0.
- ProtonScatter at the commit pinned in the setup script.

Install only Terrain3D:

```powershell
python tools/setup_editor_addons.py --only terrain3d
```

Install only ProtonScatter:

```powershell
python tools/setup_editor_addons.py --only proton-scatter
```

After installation, open Project > Project Settings > Plugins. Enable Terrain3D. ProtonScatter is optional and should remain disabled until it has been tested in the target editor build.

Do not commit downloaded add-on folders. The setup script is the reproducible source for these local dependencies.


## Procedural Terrain Generator

The in-house Procedural Terrain Generator is an enabled editor add-on under procedural_terrain_generator/. It creates deterministic low-relief Terrain3D height maps and derives grass/soil control blending from slope, curvature, and valley masks. Its dock provides numerical preview and refuses to replace loaded or non-empty terrain data. See docs/procedural_terrain_generator.md.
