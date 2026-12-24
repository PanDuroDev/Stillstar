# Branding

The game is called **Stillstar**: one word, a capital S only, or STILLSTAR in capitals as in the logo. The picture is the World Tree, parted by one calm star. It leans like the cuts of the interface.

Say nothing more about the star than that it is there. Texts for players must not explain it.

The repository, the project folder, and class names keep their old names.

## Colours

| Part | On dark | On light |
|---|---|---|
| Star | #FFCC40 | #F2AD0C |
| Crown, lit | #FFB3D8 | #FF97C8 |
| Crown, shade | #EE79B8 | #DC5FA6 |
| Trunk and roots | #FBF1E8 | #33245E |
| Letters | #F5F5ED | #1F1840 |

The ground is ink (#0B0B0F) or, in the icon, night violet from #221B48 to #4B3287.

## Files

All in `assets/branding/`. The drawings in `source/` are the originals, and Godot does not import them. Letters are paths, so no font is needed.

| File | For |
|---|---|
| `logo_compact.png` | The title page of the game |
| `splash.png` | The boot splash, on the ground set in project.godot |
| `icon.ico` | The Windows program; 16 to 256 pixels |
| `icon_256.png` | The window icon |
| `source/logo_wide.svg` | The first choice where there is width: tree beside one line |
| `source/logo_stacked.svg` | Tree above one line, for square or tall places |
| `source/logo_compact.svg` | Tree beside two lines |
| `source/logo_*_on_light.svg` | The same on a light ground |
| `source/logo_*_on_picture.svg` | The same with a dark edge, for pictures and bright skies |
| `source/logo_*_black.svg`, `source/logo_*_white.svg` | One colour |
| `source/icon.svg`, `source/icon_1024.png` | The icon from 32 pixels up |
| `source/icon_small.svg` | The icon below 32 pixels: larger star, no shade |

After a change to a drawing, export its PNG again: `logo_compact.png` is 1400 pixels wide, and `splash.png` is 1920x1080 with the stacked logo 620 pixels wide.

## Use

- Keep free room on every side of at least half the height of a letter.
- Smallest width: 120 pixels for the wide logo. Below that use the icon.
- Do not turn, stretch, recolour, or straighten the logo, and do not take the star out of the tree.
- Put the plain logo on calm grounds only. On a picture use the version with the edge.

## The name and saved files

Godot derives the folder of `user://` from the project name. So that settings and the map survive the new name, project.godot sets `custom_user_dir_name` to the folder that was used before, `Godot/app_userdata/Stylized Open World`. Do not change it.
