# 0022 What a project needs from a set: a task, the finish, one photo, the colors of the clothes

Status: Done (2026-12-19). R1 to R6 are done, with their tests (section 9, audit 1).

## 1. Goal

A project that uses a set of people (plan 0020, one atlas) gets correct files with no work of its own. It builds a set in a clone with one task. The skin and the clothes look as their orders say in each viewer of glTF. A photo that many members share is one file. A garment with a color has that color.

## 2. What I saw (the game Vũng Tàu, plan 0033, 2026-12-13 to 2026-12-14)

Vũng Tàu moved its lock to `e22e001` and put its people in two sets with an atlas. It found five things that World lacks. The full text, with the numbers, is in `docs/world/new-world.md`, section 7, of the repository `sntran/Vung_Tau` (W1 to W5). In short:

- **W1.** There is no task for a set. The game builds a set in a clone with a script that calls `World.Orders.Set.place/2` and `World.Orders.Set.files/2` (`tools/world/set.exs` of the game). These functions are not an interface of World: when they change, the script stops.
- **W2.** `World.Atlas` gives each material of an atlas `roughness` 1.0 and `metalness` 1.0 (`material/3`). The finish image of the atlas holds the finish of each member, but a level where no member has a finish image has no finish image. Then the factors are the values of the surface: each part of the atlas is a full metal. A viewer of glTF shows the skin and the clothes dark, with the reflection of the sky. The members had metalness 0.0 and roughness 0.9 before the set. The game gives these materials a material of its own.
- **W3.** A material that is not a bake (the photo of the skin) stays in the GLB of each member. The 52 level files of the two sets of the game had 6 photos in them, 4.9 MB in all, the same photo in many files. The game takes them out after the job (`set_photos()` of `tools/world/worldfiles.py`).
- **W4.** A level with no maps has colors at its points and no UVs. That is correct, but the documents do not say it. The import of Godot makes tangents by default, and it gave 572 errors ("UVs are required to generate tangents").
- **W5.** The level `mid` of `female_sportsuit01` does not have the color of its order. A red suit (`#c4362c`) has its median point at 21 % of the brightness of the order, and its brightest points at 180 %: a suit near black with red streaks. A yellow suit (`#f2c33c`) has a green top. Other garments are within 92 % to 106 %.

## 3. Out of scope

- The lock of Vũng Tàu. The game moves its lock in a plan of its own, after this plan.
- A new look of the people, new garments, new clips.
- The atlas of houses and other models: only the rules below, which apply to each set.

## 4. Decisions

| # | Decision | Why |
|---|---|---|
| D1 | A task `mix world.set SET.json DIR LEVEL...` writes the files of a set: the GLB of each member at each level given, the images of the atlas of each level, the files of D3, and the answer of `POST /sets` as `DIR/SET.json`. It prints the hash of the set, as `mix world.order` prints the hash of an order. The same set gives the same bytes with the task and with the factory. | A project with a clone and no server needs the same files as the factory, through an interface that World keeps. |
| D2 | A material of an atlas has a finish that is correct with no texture. When no member of its group has a finish image, the material takes the `roughness` and the `metalness` of its members (in one group they are the same: `groups/1` groups by the other values), and the level has no finish image. When at least one member has a finish image, the finish image of the atlas holds the finish of each member (as now), and the factors stay 1.0. | In glTF a factor with no texture is the value of the surface. |
| D3 | An image that is not in the atlas (a photo, a texture that repeats) is one file of the set: `SET.photo.SHA.EXT` next to the images of the atlas, with the SHA-256 of its bytes in the name. The GLB of each member refers to it with a URI, as it refers to the images of the atlas. The factory gives it at `/s/SET.photo.SHA.EXT`. | A set is to share its pictures. An engine that imports each GLB makes a copy of each image in it. |
| D4 | `docs/format.md`, "The levels of detail" and "The look of a level with no maps": a level with no maps has no UVs and no tangents, and an importer must not make tangents for it (in Godot: `meshes/ensure_tangents=false`). `docs/projects.md` says the same for a project. | A user must not find out from 572 errors. |
| D5 | The color of a garment in an order is the main color of the garment at each level. The pattern of the garment (its texture of MakeHuman) changes the light of the color, not its hue, and only a little: the median of the colors of the garment (at its points, or in its map) has a brightness of 80 % to 125 % of the brightness of the color of the order, and the hue of the order (within 15° when the saturation of the order is 0.2 or more). | A user orders a red suit and must get a red suit. |

## 5. Requirements

- R1. The task of D1, with its tests: the files and the hash for a set of two people at `mid` and `far`; the same bytes as `World.Orders.Set.files/2` gives the factory; an error for a set that is not valid (the errors of `POST /sets`), and for a level that is not a level.
- R2. D2 in `World.Atlas`, with tests: a group with no finish image has the factors of its members; a group with a finish image has the factors 1.0 and the image. The people of the catalog in a set: no material of an atlas has metalness 1.0 with no finish image.
- R3. D3 in `World.Atlas` and `World.Orders.Set`, and in the factory (`/s/SET.photo.SHA.EXT`), with tests: two members with the same photo have one file and two URIs; a GLB of a member has no image in it that is not in the atlas. The format in `docs/format.md` ("GLB", "One atlas") and in `docs/factory.md` (`POST /sets`).
- R4. The text of D4.
- R5. D5:
  - a. First the measure: for each garment of `World.People` with a color in an order, the median brightness and hue at `mid` and `far`, against the color of the order. The list of the garments out of the limits of D5 is the base line (write it in section 8).
  - b. The cause of each garment out of the limits (for `female_sportsuit01`, the bake of the texture of MakeHuman into the colors of the points, or the texture itself).
  - c. The correction, for each garment, in general (not one rule for one garment).
  - d. A check that a user can run (a test of `World.People`, and a line in `docs/format.md`, "A person"): each garment with a color is in the limits of D5 at each level.
- R6. A sheet of pictures for my look: `aerobics_leader` (a woman of 44, `female_sportsuit01`, `#c4362c`) and `aerobics_5` (a woman of 47, `female_sportsuit01`, `#f2c33c`) of Vũng Tàu, at `mid` and `far`, from the front and the side, before and after. The orders are in `data/world/orders.json` of `sntran/Vung_Tau`.

## 6. Steps

1. R4 and R2.
2. R5 a, then R5 b to d, and R6.
3. R3.
4. R1 (it writes the files of R3 too).

## 7. Questions

- The builder writes here each choice that the plan does not give.

The choices of the builder (2026-12-19):

- **D4.** A primitive with no image at a level with maps (a garment of World at near, a part in a plain color) also has no UVs and no tangents: the writer gives `TEXCOORD_0` only to a primitive whose material has an image, and `TANGENT` only with UVs and a normal image. The text of D4 says it for each primitive, not only for a level.
- **D2.** The groups of an atlas are made by the values of the materials with no maps (as before). A group where no member has a finish image is split by the finish of its members (`roughness`, `metalness`): a buckle of metal and a skin are two materials, each with its own factors. A group with a finish image keeps one material with the factors 1.0. The test of the catalog uses two sets: the four people with no finish image (`traveler`, `man`, `woman`, `honda_vision_110_rider`), and the two with one (`woman_non_la`, `man_helmet`). In one set of the six, the atlas had a finish image and the fault did not show. The test looks only at the materials of the atlas (`atlas`, `atlas_2`, ...): the aluminum of the scooter is a real metal.
- **The measure of D5** (`World.People.Colors`):
  - The median is the median of each channel (sRGB, 0 to 255) of the colors of the garment.
  - The brightness is the relative luminance (ITU-R BT.709) in linear light. Source: with it, the top of `aerobics_leader` (78, 37, 44) has 21 % of the brightness of `#c4362c`, and the top of `aerobics_5` (96, 135, 60) has 34 % of `#f2c33c`: the numbers of W5 (`docs/world/new-world.md` of Vũng Tàu, section 7).
  - The hue and the saturation are of HSV.
  - At mid and far, the colors are the colors at the points of the primitives of the garment (`color_ITEM`), or the color of its material at each point (a garment of World: one fabric). At near, the texels of its texture at the UVs of its points, times the color of its material in linear light (glTF). A JPEG texture gives no colors: World cannot read it.
- **The colors of the measure.** Five colors of the orders of Vũng Tàu (`data/world/orders.json`): `#c4362c` (`aerobics_leader`, W5), `#f2c33c` (`aerobics_5`, W5), `#2f72c4` (the top of `aerobics_4`), `#2b2d35` (the trousers of `aerobics_1`) and `#e8e6e0` (the polo of `aerobics_3`): a red, a yellow, a blue, a near black and a near white.
- **The people of the measure.** A woman of 44 years (the age of `aerobics_leader`), and a man for a garment with `male_` in its name (not `female_`): its fit is to the body of a man.
- **The correction (R5 c), for each item of MakeHuman with a color in its order.** The texture gives only the light: the color of a point is the color of the order in linear light, times the luminance of the texture there over the median luminance of the texture at the UVs of the item, at 0.85 to 1.2 of it, and at most 1 in each channel. So the hue is the hue of the order, and the light is in the limits of D5.
  - The reference is the median at the UVs of the item, not the mean color of the texture (`assets.json`): that mean has the empty texels round the charts (cause "base", section 8).
  - The limits are 0.85 to 1.2, 5 % in from the limits of D5 (0.8 to 1.25): a first build with 0.8 to 1.25 gave `shoes03` at mid 79.7 % (the rounding to 8 bits, and the mean of the samples at a point of mid).
  - An item with no color in its order is as before: its swatch at mid and far, its texture at near.
- **Near.** World cannot read a JPEG file, and 12 textures of the clothes are JPEG files. So a script makes a light map of each texture of an item of MakeHuman (`scripts/lights.py`, as `scripts/swatches.py`): `NAME.light.png`, gray, the light of the rule above over 1.2 (in linear light 0.708 to 1), so its median is 235 of 255. At near an item with a color in its order has its light map in place of its texture, and the factor of its material is the color of the order over 235 (at most 255), as for a gray hair; `tint_base` is 235. The light map is RGB (or RGBA with the alpha of the texture), not one gray channel: `World.KTX2` and `World.Atlas` take 3 or 4 channels. The 52 light maps are 4.8 MB.
- **The garments of World** are of one fabric (no swatch, no light map): at mid and far their material has the color of the order, at near the tint of their texture. They were in the limits before (section 8), and they do not change.
- **A hat at far.** At far the hair covered the faces of the scalp, and a hat (`fedora01`, `jujube_newsboy_cap`) had no faces: its color did not show at all. Now the hair is under the clothes (layer 0), so a hat over the hair shows at far.
- **D3, the images that are files.** In a set, each image of a material out of the atlas is a file: a photo (the skin of a person, a JPEG file), and also a texture that repeats or a map of another side. The key of a file is the SHA-256 of its bytes (64 hex digits), so the same image of two members, or of two levels, is one file. A photo keeps its type (`png`, `jpg`, or `ktx2`): the atlas makes no KTX2 file of it. The name has no level, so the factory finds a photo in the files of the first level that has it, in the order far, mid, near (the least work first), and gives 404 when no level has it. The Worker (`handler.js`) takes the name (`SET_FILE`) and gives `image/jpeg` for a `.jpg` file.
- **D1, the task.** `mix world.set SET.json DIR LEVEL... [--origin URL]`. The files go into `DIR` with the names of `/s/` (`DIR/SET/0.mid.glb`, `DIR/SET.mid.color.png`, `DIR/SET.photo.SHA.jpg`): the URLs in each GLB (`../SET.mid.color.png`) are correct in `DIR`. The answer of `POST /sets` is `DIR/SET.json`, with `SET` the hash of the set. Its URLs start with the origin, by default `https://world.mkfifo.com` (the origin of the factory, `World.Service`), so the answer of the task is the answer of the factory. The task needs `"atlas": true`: a set with no atlas has no files of its own (each order has its files, `mix world.order`), and the task stops with an error that says so. A level two times is one time.
- **The check of R5 d** is `test/world/people/colors_garments_test.exs`: each of the 65 garments, at each level, with one of the five colors in turn (each garment has three of them, one at each level). The full measure (each garment, each color, each level) is in section 8.

## 8. The colors of the clothes: the base line and the cause (R5 a, R5 b)

### The base line (R5 a)

The measure: each garment of `priv/makehuman/clothes` (65) on a person (section 7), with each of the five colors, at `mid` and `far`: 650 results, with the code of `main` (860fb81). `World.People.Colors.check/2` on the scene of the order (`World.Orders.scene/2`).

- 285 of the 650 results are out of the limits of D5. 35 of the 52 garments of MakeHuman are out of the limits with one color or more.
- The 17 other garments of MakeHuman are in the limits.
- The 13 garments of World are in the limits: at mid and far their material has the color of the order.
- Two hats (`fedora01`, `jujube_newsboy_cap`) had no faces at far (section 7, "A hat at far"): their color did not show.
- W5 again: `female_sportsuit01` at mid has the median (78, 37, 44) for `#c4362c` (21 %, hue 14° off) and (96, 134, 60) for `#f2c33c` (34 %, hue 46° off), as the game saw.

In the table, "light" is the brightness of the median over the brightness of the order, from the lowest to the highest of the 10 results. "Hue" is the largest angle to the hue of the order. "Mean" is the mean color of the texture (`assets.json`, the base of the tint). "At the points" is the median of the swatch at the UVs of the item.

| Garment | Out | Light | Hue | Mean | At the points | Cause |
|---|---|---|---|---|---|---|
| `culturalibre_sneakers` | 4 of 10 | 107 % to 165 % | 3° | (86, 71, 64) | (92, 60, 45) | parts, clip |
| `elvs_caesar_sandals1` | 9 of 10 | 123 % to 181 % | 16° | (85, 27, 12) | (86, 21, 8) | parts, clip |
| `elvs_crude_t-shirt_male` | 10 of 10 | 126 % to 226 % | 16° | (165, 165, 165) | (247, 247, 247) | base, clip |
| `elvs_hooded_sweat_jacket1` | 10 of 10 | 0 % to 2 % | 149° | (45, 45, 55) | (1, 0, 16) | base, parts |
| `elvs_jeans_straight_leg` | 7 of 10 | 76 % to 82 % | 3° | (40, 40, 53) | (36, 35, 50) | hue |
| `elvs_male_trouser_short_1` | 10 of 10 | 43 % to 52 % | 0° | (45, 45, 45) | (142, 142, 142) | base, parts |
| `female_casualsuit01` | 10 of 10 | 25 % to 51 % | 29° | (118, 138, 161) | (56, 89, 137) | base, parts |
| `female_casualsuit02` | 10 of 10 | 20 % to 45 % | 38° | (128, 143, 168) | (82, 95, 138) | base, parts |
| `female_elegantsuit01` | 8 of 10 | 50 % to 89 % | 18° | (69, 64, 62) | (68, 44, 49) | base, parts |
| `female_sportsuit01` | 10 of 10 | 22 % to 58 % | 46° | (113, 125, 141) | (51, 82, 117) | base, parts |
| `joepal_crude_t-shirt_female` | 10 of 10 | 126 % to 365 % | 20° | (132, 132, 132) | (255, 255, 255) | base, clip |
| `maciekg_leather_boots` | 5 of 10 | 115 % to 175 % | 11° | (100, 76, 62) | (126, 85, 57) | base, parts, clip |
| `male_casualsuit02` | 1 of 10 | 72 % to 96 % | 10° | (55, 90, 134) | (47, 88, 135) | hue |
| `male_casualsuit03` | 2 of 10 | 87 % to 165 % | 6° | (45, 46, 56) | (62, 43, 48) | parts, clip |
| `male_casualsuit04` | 1 of 10 | 72 % to 96 % | 6° | (63, 95, 123) | (57, 90, 129) | hue |
| `male_casualsuit05` | 10 of 10 | 126 % to 349 % | 18° | (30, 35, 38) | (60, 66, 61) | base, parts, clip |
| `male_casualsuit06` | 6 of 10 | 122 % to 154 % | 7° | (168, 177, 184) | (207, 207, 207) | base, parts, clip |
| `male_worksuit01` | 10 of 10 | 126 % to 298 % | 16° | (66, 87, 117) | (100, 143, 204) | base, parts, clip |
| `mindfront_female_trousers_1` | 6 of 10 | 42 % to 103 % | 44° | (148, 95, 61) | (84, 88, 104) | base, parts |
| `mindfront_knitted_sweater_01` | 8 of 10 | 85 % to 182 % | 43° | (208, 128, 67) | (172, 163, 152) | base, clip |
| `mindfront_male_trousers_1` | 6 of 10 | 34 % to 98 % | 69° | (163, 89, 33) | (78, 75, 67) | base, parts |
| `mindfront_shoes_biker_boots_female` | 10 of 10 | 10 % to 74 % | 56° | (127, 71, 29) | (29, 29, 27) | base, parts |
| `mindfront_shoes_biker_boots_male` | 9 of 10 | 35 % to 81 % | 36° | (127, 71, 29) | (29, 29, 27) | base, parts |
| `punkduck_comfortable_sneakers` | 10 of 10 | 3 % to 20 % | 3° | (96, 96, 94) | (18, 18, 16) | base, parts |
| `punkduck_running_shoes_01` | 10 of 10 | 32 % to 54 % | 7° | (97, 94, 86) | (54, 54, 44) | base, parts |
| `punkduck_winter_boots` | 4 of 10 | 65 % to 98 % | 8° | (175, 147, 113) | (169, 125, 80) | base, parts |
| `scailman_semitransparent_water_boots` | 10 of 10 | 126 % to 184 % | 16° | (84, 100, 113) | (107, 133, 153) | base, parts, clip |
| `shoes01` | 9 of 10 | 123 % to 330 % | 18° | (98, 62, 44) | (128, 75, 52) | base, parts, clip |
| `shoes02` | 10 of 10 | 126 % to 626 % | 33° | (62, 60, 57) | (98, 96, 89) | base, parts, clip |
| `shoes03` | 10 of 10 | 126 % to 287 % | 16° | (8, 7, 8) | (14, 13, 14) | base, parts, clip |
| `shoes04` | 10 of 10 | 126 % to 1282 % | 33° | (33, 33, 34) | (33, 33, 33) | parts, clip |
| `shoes06` | 10 of 10 | 126 % to 1112 % | 33° | (52, 55, 63) | (45, 59, 93) | parts, clip |
| `toigo_ankle_boots_male` | 10 of 10 | 32 % to 74 % | 15° | (82, 75, 69) | (80, 58, 40) | base, parts |
| `toigo_fisherman_sweater` | 10 of 10 | 126 % to 222 % | 16° | (95, 32, 32) | (141, 47, 47) | base, parts, clip |
| `toigo_gloves_short` | 10 of 10 | 27 % to 37 % | 0° | (79, 79, 79) | (44, 44, 44) | base |

### The cause (R5 b)

At mid and far a point of an item had the color of the swatch of the texture at the place of the item, times the color of the order over the mean color of the texture, channel by channel, at most 255 (`tint_factor/2` and `point_colors/4` in `World.People.Human`). At near the texture had the same factor, at most 1. So the texture kept its hues and its light, and only its mean had the color of the order. There are four causes, alone or together:

- **base**: the mean color of the texture is not the color of the cloth at the points. The mean has the empty texels round the charts of the texture, or parts that the item shows little. The light of the median at the points is out of 80 % to 125 % of the light of the mean (for example `elvs_male_trouser_short_1`: a mean of (45, 45, 45), and (142, 142, 142) at the points).
- **parts**: the texture has parts of another light or hue: a top and trousers, a sole and laces. 20 % or more of the samples at the points have less than half, or more than two times, the light of the median, or the hue of the result is more than 15° off. A tint keeps these parts.
- **clip**: a dark texture with a light order needs a factor over 1. A channel stops at 255, so the light goes up and the hue changes (`shoes04`: a light of 1282 %).
- **hue**: a texture of another hue (a blue suit with a red order). Channel by channel, the tint gives a light that is not the light of the order (72 % for `male_casualsuit02`).

`female_sportsuit01` (W5) has three causes: the bake and the texture. The texture has a blue top, near black trousers, orange and white stripes, and a light gray ground. Its mean (113, 125, 141) has the ground; the median at the points is (51, 82, 117). A red order multiplies the red of the blue top and of the black trousers by 1.7, the green by 0.43, and the blue by 0.31: the top is dark red and blue, the trousers are near black.

### The result (R5 c, R5 d)

The same measure with the correction, at `near`, `mid` and `far`: 975 results, each in the limits of D5.

- At mid and far, the light is 85 % to 121 % of the light of the order, and the hue is within 0.3°.
- At near, the light is 81 % to 103 %, and the hue is within 7.3°. The lowest are the garments of World (one fabric, as before) with a light order: their tint is at most 1, so `#e8e6e0` gives 81 % to 82 %.
- The two hats at far are in the limits now (96 % to 104 %).
- `female_sportsuit01` at mid: (204, 57, 46) for `#c4362c` (110 %, hue 0.2° off), and (252, 203, 63) for `#f2c33c` (110 %, hue 0.1° off).

### The sets of Vũng Tàu: the finish and the files (D2, D3)

The two sets of Vũng Tàu (`data/world/orders.json` of sntran/Vung_Tau at 8b647e8c, its `main` of 2026-12-19): `people` (20 members) and `riders` (6 members), each with `"atlas": true`, at mid and far. Before is `main` (860fb81), after is this plan (016c8d1), with `World.Orders.Set.place/2` and `World.Orders.Set.files/2`.

The materials of the atlas (D2). Their count does not change. Before, each one had the roughness 1.0 and the metal 1.0 with no finish image: a full metal. After, each one has the roughness 0.75 and the metal 0.0 of its members, with no finish image.

| Set | Level | Materials of the atlas | Before (roughness, metal) | After (roughness, metal) |
|---|---|---|---|---|
| `people` | mid | 8 (`atlas` to `atlas_8`) | 1.0, 1.0 | 0.75, 0.0 |
| `people` | far | 1 (`atlas_2`) | 1.0, 1.0 | 0.75, 0.0 |
| `riders` | mid | 4 (`atlas` to `atlas_4`) | 1.0, 1.0 | 0.75, 0.0 |
| `riders` | far | 1 (`atlas_2`) | 1.0, 1.0 | 0.75, 0.0 |

The bytes of the files (D3). Before, the photo of the skin was in the GLB of each member at each level (an image of its own in each GLB: 20 in the GLB files of `people` at a level, 6 in those of `riders`). After, each photo is one file of the set (`SET.photo.SHA.jpg`), the same file at mid and far, and no GLB has an image of its own. The photos are 6 files of 610,314 bytes in all for `people`, and 5 files of 487,619 bytes for `riders` (the riders have 5 of the 6 skins of the people).

| Set | Level | Files before | Bytes before (GLB, atlas images) | Files after | Bytes after (GLB, atlas images, photos) |
|---|---|---|---|---|---|
| `people` | mid | 21 | 13,061,976 (10,319,220, 2,742,756) | 27 | 11,804,498 (8,451,428, 2,742,756, 610,314) |
| `people` | far | 21 | 5,186,468 (5,055,876, 130,592) | 27 | 3,928,790 (3,187,884, 130,592, 610,314) |
| `riders` | mid | 7 | 5,361,976 (2,639,448, 2,722,528) | 12 | 5,267,847 (2,057,700, 2,722,528, 487,619) |
| `riders` | far | 7 | 1,401,073 (1,289,152, 111,921) | 12 | 1,306,792 (707,252, 111,921, 487,619) |

A level alone has each photo of the set once. For the two levels together, the photos are the same files, so a project keeps them once:

| Set | Mid and far, before | Mid and far, after | Change |
|---|---|---|---|
| `people` | 42 files, 18,248,444 bytes | 48 files, 15,122,974 bytes | −3,125,470 bytes (−17.1 %) |
| `riders` | 14 files, 6,763,049 bytes | 19 files, 6,087,020 bytes | −676,029 bytes (−10.0 %) |

### The sheets (R6)

`aerobics_leader` (`#c4362c`) and `aerobics_5` (`#f2c33c`) of Vũng Tàu (`data/world/orders.json`), at mid and far, from the front and from the side. The top row is `main` (860fb81), the bottom row is this plan. The pictures are of the review page (`scripts/shot.mjs`).

- [`aerobics_leader`](0022/sheet_aerobics_leader.jpg)
- [`aerobics_5`](0022/sheet_aerobics_5.jpg)

## 9. Audit 1 (2026-12-19)

- R1 to R5 are done, with their tests. R6 is in section 8 ("The sheets"). CI 50515907582 and the catalog check 50515856678 are green (016c8d1).
- The color of the order goes to each part of a garment of MakeHuman: the belt, the buckle, and the chain of `elvs_male_trouser_short_1`, the sole of a shoe, the stripes and the collar of `female_sportsuit01`. Vũng Tàu uses only mid and far, where these parts are small. This stays as it is in this plan: an idea in `TODO.md` ("The trim of a garment with a color").
- A patch of skin shows at the left hip of `female_sportsuit01` at mid, on `main` too: the faces that the garment covers, not its color. It is open for a later plan.
- The sets of Vũng Tàu (section 8, "The sets of Vũng Tàu: the finish and the files"): the count of the materials of the atlas does not change (8 and 1 for `people` at mid and far, 4 and 1 for `riders`), and each of them has the finish of its members (0.75, no metal), not a full metal. The files of mid and far together are 17.1 % smaller for `people` (18,248,444 to 15,122,974 bytes) and 10.0 % smaller for `riders` (6,763,049 to 6,087,020 bytes).
