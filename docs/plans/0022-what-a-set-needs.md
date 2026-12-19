# 0022 What a project needs from a set: a task, the finish, one photo, the colors of the clothes

Status: In progress (2026-12-19: approved by the owner).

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
