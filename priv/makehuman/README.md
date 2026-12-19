# The data of MakeHuman

The data in this folder is from [MakeHuman](http://www.makehumancommunity.org/).
Its license is **CC0** (public domain): you can use it, change it and
share it with no conditions. The exception is some clothes of the
community with the license **CC BY**: an app that shows them names
their authors (`CREDITS.md` of World has the list; `assets.json` has
the `author` and the `license` of each item). `World.People.Human`
makes people from it.

`scripts/makehuman.py` makes this folder from these sources:

| Source | Version | SHA-256 |
|---|---|---|
| [makehumancommunity/mpfb2](https://github.com/makehumancommunity/mpfb2), `src/mpfb/data`: the base mesh, the targets of the body (`macrodetails`, the targets of each slider of `targets/target.json`, and the cup and the firmness of the breasts of a woman of each age, muscle and weight), the list of the sliders (`targets/target.json`), the units of the expressions of the face (`expression/units`: the mouth, the eyes, the brows, the nose), the skeleton `game_engine` and its weights | commit `6ff1eb358f6c1959ced77e79e6dd2406d9a71f49` | |
| The release `people-packs-1` of `sntran/Vung_Tau`: `makehuman_system_assets.zip` (skins, eyes, eyebrows, eyelashes, hair, clothes, low-poly bodies, the teeth `teeth_base` and the tongue `tongue01`) | | `b542127a8e25547c7c29c19f2d1d2adb9a664c80396ecd694095dbc8028a0107` |
| The same release: `pants01.zip` (`cortu_cargo_pants`) | | `e4e0ec60db34f279be291a83cfd7b342a7c5cf09bb7676682a5f39f4f6ac4ad9` |
| The same release: `shirts01.zip` (`elvs_crude_t-shirt_male`, `joepal_crude_t-shirt_female`) | | `a5a723b0e84a109bb190fcfeac7f1de4138d875da3e30fe5b3340eac9f38bcd3` |
| The asset packs of the community site ([static.makehumancommunity.org/assets/assetpacks.html](https://static.makehumancommunity.org/assets/assetpacks.html)), with only the chosen clothes for travelers: `shoes01`, `shirts01`, `pants01`, `hats01`, `gloves01` (CC0) and `shoes02`, `shoes03`, `shirts02`, `pants02`, `pants03` (CC BY) | downloaded 2026-11-03 | |

The packs of the release are copies of the asset packs of MakeHuman,
each with the license CC0. The clothes of the community came later, with
no change to the other files:
`python3 -I scripts/makehuman.py MPFB_DATA PACKS_DIR NAME...` (the names
of the items; the script takes their author and license from its table
`CREDITS`, from the pack pages).

The files `clothes/world_*` are not from MakeHuman: they are the
clothes that World sews from the base mesh (`World.Sewing`,
the license of World). `scripts/makehuman.py` with no names deletes the
folder first: after it, `mix run scripts/clothes.exs` writes them
again.

## The changes

- The targets of a child (10 years) and of a baby (1 year) are in their
  own file, `targets_child.bin.gz` (48 targets of `macrodetails`, of the
  mean muscle only): `python3 -I scripts/makehuman.py MPFB_DATA
  --children`. `World.People.Human` makes a person of 1 to 25 years from
  them.

- The base mesh, the skeleton, the weights, the meshes and the fit files
  of the assets are the same, in gzip.
- The targets are in a small binary format (`World.People.Data`), in
  steps of 0.25 mm: `targets.bin.gz` (the body) and `expressions.bin.gz`
  (33 units of the face, 13 of them of the mouth, for each of the three
  origins:
  `python3 scripts/makehuman.py MPFB_DATA --expressions`).
- The two targets of the chest (`breast/nipple-point-decr`,
  `breast/nipple-size-decr`) came later, at the end of `targets.bin.gz`,
  with no change to the other targets:
  `python3 -I scripts/makehuman.py MPFB_DATA --targets`. The clothes fit
  to the body with them at twice the full weight (`World.People.Human`):
  no nipples show through the clothes.
- The targets of the sliders and of the breasts came after them, at the
  end of `targets.bin.gz` (856 targets in all), with `sliders.json`,
  the file `targets/target.json` of MPFB with no spaces: the same
  command.
- The teeth and the tongue came later, with no change to the other
  files: `python3 scripts/makehuman.py MPFB_DATA PACKS_DIR teeth tongue`.
- The eye color `darkbrown` is not in MakeHuman: the script makes it
  from `brown` (its iris is red-brown) with a dark brown iris
  (`python3 scripts/makehuman.py MPFB_DATA PACKS_DIR eye_materials`).
- The textures are smaller (1024, 512 or 256 pixels), with no color
  profile.
- An asset has at most 17,000 triangles (`World.People.Thin`): `mix run
  scripts/thin.exs` makes a larger one thin after the script. The
  points that stay keep their places and their lines of the fit. These
  are thin: `elvs_caesar_sandals1` (91,704 triangles before),
  `culturalibre_male_boots` (30,768), `elvs_male_flip_flop_sandals1`
  (23,408) and `elvs_hooded_sweat_jacket1` (19,574).
- The textures of the hair are gray, made bright, so a hair can have
  any color (`docs/format.md`, "A person").
- `assets.json` lists the assets, with the mean color of each texture.
- The targets of the body are in one pack, `targets.pack`: an index of
  the names, then each target compressed alone, so a person reads only
  its targets. `scripts/makehuman.py` writes `targets.bin.gz` and
  `targets_child.bin.gz`; then `mix run scripts/targets.exs` packs them
  and deletes them. (The two tables in memory were 34 MB, and the memory
  of the edge is 128 MB: `docs/factory.md`.)
- Each item of clothes with a texture has a swatch,
  `clothes/NAME.swatch.png`: the texture at 64 by 64 texels, for the
  colors of the clothes of a person at mid and far
  (`python3 -I scripts/swatches.py`, with Pillow).
- Each item of clothes of MakeHuman with a texture has a light map,
  `clothes/NAME.light.png`: the light of the texture in gray (its
  luminance over the median at the UVs of the item, at 0.85 to 1.2, over
  1.2), for an item with a color in its order at near (plan 0022, D5;
  `python3 -I scripts/lights.py`, with Pillow).
