# 0023 Cheap to draw and fast to make: more models in a game, and a shorter wait for each

Status: Done (2026-12-25). R1 to R7 are done, with their tests (section 8).

## 1. Goal

A game can put more things of World on the screen at one time, and a project waits less for its files. World serves games of different kinds: a town with many people, a race with many vehicles, a game in a browser with a slow network, a game with physics.

## 2. What I measured (2026-12-20 to 2026-12-24, 4 cores)

The catalog has 209 models and 627 GLB files (near, mid, far).

- **M1. Draw calls.** A thing that moves has one mesh for each material and each joint. A person at far has 8 draw calls for about 1,600 triangles, a scooter with its rider 35 for 5,722, a van 24. 46 of the 209 files of far have 8 draw calls or more. A game for a phone has a budget of about 600 draw calls for the full screen (the level Low of Vũng Tàu).
- **M2. The far level.** 23 animals have the same triangles at far as at mid: the steps of the subdivision of their mesh cannot go under the cage.
- **M3. A set.** `World.Orders.Set.files/2` made its members one after the other: three people at mid and far took 22.3 s with `mix world.set`, on one core of four.
- **M4. The construction.** Three things made a build slow, and none of them was the work of a shape:
  - The construction looked at all its open tasks at the end of each task. `house_brick_vn` at mid has 7,594 tasks for 1,072 triangles: 9.2 s.
  - The build of a file for a request (`GET /o/HASH.glb`) waited for the days of the world clock, but nobody watched it: `ford_transit_148_camper` 5.4 s, and 0.8 s of work.
  - The motion of a person computed all its 53 bones at each step of each limb. A check of an order of an animal read and decoded the file of its clips (300 KB) for only their names.
- **M5. The size.** With `EXT_meshopt_compression` and `KHR_mesh_quantization`, the geometry and the clips of near go from 83.9 MB to 22.5 MB (gzip, with no images), of mid from 19.6 to 7.5 MB, of far from 9.5 to 4.3 MB. Godot 4.8 reads none of the two extensions.
- **M6. Collision.** 9 of the 209 models have collision shapes.

- **M7. The factory refuses each person (2026-12-24).** At the edge, an order of a person or of a traveler gets the error "needs more memory than the factory has (60 MB)", at each level. I got the same error on this computer with `wrangler dev` and beam.com 0.1.0-rc.7: a fresh VM uses 28 MB, 36 MB after a first small order, and a person at far goes over 60 MB. After that, 53 MB stay in use, and the next order of a person fails in 0.1 s. The versions 7fbb283, e22e001 and 82a4a77 do the same, so it is not new with the plans 0021 and 0022: it is the open fault F4 (`docs/factory.md`). Phượt asks for two such files on each view of its map.

## 3. Out of scope

- The files of Vũng Tàu. The game moves its lock in a plan of its own.
- New names for the roles and the joints ("the contract", `docs/factory.md`): a model with no new option has the same nodes.
- A build on more than one node.
- The fault F4 at the edge (M7). This plan only makes the peak of the first person of a VM a bit lower. Phượt takes the avatar and the vehicle from the static kit (`/kit/`), with no build; its map still asks for the full rider after that, and keeps the kit when the factory refuses it.

## 4. Decisions

| # | Decision | Why |
|---|---|---|
| D1 | The look with one draw call is an option (`"draws": "one"`), and the default files do not change. | A game that hides or colors a role needs the mesh of each role. A crowd at far does not. |
| D2 | In the look with one draw call, each joint is a bone of one skin, and the node of each joint keeps its name and its place in the tree. | The code of a game moves `front_wheel` or `door_l` by its name. It must work with each look. |
| D3 | The members of a set are made at the same time, one for each core, in processes that are linked to the caller. With one core (the edge), all is in the process of the caller. | The guard of the memory (`World.Guard`) stops the build and each process that it links. A copy of a scene to another process costs memory at the edge. |
| D4 | The construction keeps its open tasks by trade. It stops the walk of a trade at its first task with no free person. The order of the tasks does not change: no change of `specs/Build.tla`. | A mason with 7,000 bricks takes the next brick. Nobody reads the full list. |
| D5 | The build of the file `glb` of a request has the clock `fast` (plan 0007, D4). The file `log` keeps the world clock: its times are a film. | Nobody watches the build of a file. |
| D6 | The compression is an option of an order and of a set (`"compress": "meshopt"`). The encoder is in Elixir. | The factory runs with no program of another language. A viewer that does not know the extension must not get such a file by default. |
| D7 | The add-on of Godot that reads these files is in this repository (`godot/addons/world_meshopt`), in GDScript. | Each project with Godot can copy one folder. A native library needs a build for each system. |
| D8 | The collision shapes are nodes in the GLB that a project asks for (`"collision": "hulls"`), made from the parts of the model. A model with collision boxes of its own keeps them. | The physics of a game needs few shapes that are convex, not the triangles of the look. As nodes, they move with the joints and the bones, and Godot reads them with no code. |

## 5. Requirements

- **R1.** An order or a set with `"draws": "one"` gives a GLB with one skin, one mesh and one primitive for all its opaque parts (and one more for the parts with transparency, if there are any). Each joint and each clip works as in the default file.
- **R2.** Each animal has fewer triangles at far than at mid (half or less when the cage permits it), with the same bones, roles and clips.
- **R3.** The files of a set are the same bytes with one member at one time or more. The time goes down with the cores.
- **R4.** The three causes of M4 go away. The bytes of each file of the catalog do not change.
- **R5.** A file with `"compress": "meshopt"` opens in a viewer of glTF that has the two extensions, and in Godot 4.8 with the add-on. The positions are in the limits of the quantization (written in `docs/format.md`).
- **R6.** Each model can give collision shapes for a game.
- **R7.** At the end: the full suite with a coverage of 100 %, `npm test`, the validator of Khronos, the check of the shapes, and the documents.

## 6. Steps

1. R3 and R4. 2. R2. 3. R1. 4. R5. 5. R6. 6. R7.

## 7. Questions

- R2: an animal whose cage has less than 1,000 triangles keeps its cage
  at far. These are the pig (562) and the sheep (612): with half of
  that, the head lost its form in the pictures, and the model is
  already cheap.

## 8. Results

Step 1 (2026-12-24), the same bytes before and after:

| What | Before | After |
|---|---|---|
| `mix world.set`, three people, mid and far | 22.3 s | 7.1 s |
| `house_brick_vn` at mid, by the people of the node | 9.2 s | 2.0 s |
| `ford_transit_148_camper`, a request at mid | 5.4 s | 0.8 s |
| `royal_enfield_himalayan`, a request at mid | 6.2 s | 2.6 s |
| `honda_vision_110`, a request at mid | 2.2 s | 1.0 s |
| `strut_wall_rack`, a request at mid | 1.07 s | 0.16 s |

Step 2 (2026-12-24), the triangles of the animals at far. The pictures
before and after (35 degrees, the clip `walk`) show the same animals.

| What | Before | After |
|---|---|---|
| 23 animals, all together | 89,055 (12.1 MB) | 44,947 (9.6 MB) |
| `cow` | 2,450 | 1,224 |
| `street_dog` | 1,950 | 974 |
| `chicken` | 5,174 | 2,586 |
| `macaque` | 8,314 | 4,188 |
| `pig`, `sheep` | 562, 612 | the same |

Step 3 (2026-12-24), `"draws": "one"` at far. The pictures of six models
are the same but for the noise of the coat.

| What | Draw calls | In gzip |
|---|---|---|
| `honda_vision_110_rider` | 35 to 1 | 252 to 102 KB |
| `banh_mi_cart` (a seller, a dog, glass) | 25 to 2 | 267 to 68 KB |
| `ford_transit_148_camper` | 24 to 2 | 28 to 41 KB |
| `woman` | 8 to 1 | 184 to 42 KB |
| `cow` | 7 to 1 | 200 to 149 KB |
| a set of 8 people with one atlas | 64 to 8 | 576 to 354 KB |
| the 209 models of the catalog, all together | 1,053 to 226 | 12.6 to 9.7 MB |
| the same models at mid | 1,164 to 247 | 43.4 to 31.0 MB |

Step 4 (2026-12-24), `"compress": "meshopt"`. I compressed the 627 files
of the catalog, undid each of them with the decoder of meshoptimizer
1.3, and compared each list. The largest differences: a point 0.8 mm (in
a street and in a hotel; 0.05 mm in a person), a normal 0.24 degrees, a
turn of a clip 0.012 degrees. The validator of Khronos has no message
for the 627 undone files.

| Level | GLB | In gzip | In gzip, with no images |
|---|---|---|---|
| near | 284.0 to 166.5 MB | 189.7 to 145.1 MB | 72.2 to 27.5 MB |
| mid | 69.0 to 42.2 MB | 43.4 to 33.8 MB | 16.9 to 7.2 MB |
| far | 24.8 to 14.5 MB | 12.7 to 8.9 MB | 6.9 to 3.1 MB |

24 small files (13 KB or less in gzip) are 1 KB larger.

The add-on in Godot 4.8: the import in the editor and
`GLTFDocument.append_from_file` at run time give the same meshes, shapes,
bones, clips and copies as the first file (six models and the fixture).
A street with 122,574 points opens in 970 ms, and in 252 ms with no
compression; a person at near in 162 ms, and 56 ms. It reads a file of
`gltfpack -cc` too.

Step 5 (2026-12-24), `"collision": "hulls"`. Each of the 209 models has
shapes: 9 keep the boxes that they had, and 200 get hulls. At far, a
model has 9 hulls on average (6 in the middle of the list, 47 at the
most: a bicycle) with 300 triangles. In a sample of the points of each
model, 96 % or more are in a hull or at 1 % of the size of the model
from it. At far, the hulls of the six slowest models take 0.2 to 1.1 s
each (1.1 s: the wood boat); a scooter with its rider at near takes 6 s.
In Godot 4.8, the import gives one
`ConvexPolygonShape3D` for each hull, on the node or on the bone of its
part, also with `"draws": "one"` and `"compress": "meshopt"` (six
models).

Step 6 (2026-12-24), the end checks. The validator of Khronos has no
message for 40 files with hulls. The check of the shapes against `main`
has 24 changed models (the far level of the animals, step 2, and of the
cart with its dog) and no level that is worse. The full suite passes
(1,228 tests, a coverage of 100 %), and the CI and the check of the
catalog are green.
