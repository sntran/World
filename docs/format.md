# The format of a model

This file tells how World describes a part, an assembly and a voxel
model, and how it writes them as files. It is a plan: the code comes in
the steps of `README.md`.

## The units and the axes

- The unit of length is the meter. An angle is in degrees.
- The axes have the right hand:
  - x goes to the right side of the model (the right of a rider),
  - y goes to its front,
  - z goes up.
- **A part** has its own origin, at a point that its standard gives: a
  bolt has its origin at the center of the bottom of its head, with its
  shank along -z.
- **A model** (the top assembly) has its origin on the ground, at the
  center of its box in x and y. A vehicle stands with its wheels on
  z = 0, with its front to +y.

## A part

```elixir
%World.Part{
  name: "bolt_m8x60",
  kind: :bolt,
  params: %{thread: "M8", length: 0.060},
  sources: ["ISO 4017: the head is 13 mm across the flats and 5.3 mm high."],
  ports: [...],
  shapes: [...],
  detail: :fastener,
  print: :keep
}
```

- `name`: the key of the part, in lower case with `_`.
- `kind`: the family of the part: `:bolt`, `:nut`, `:washer`,
  `:bearing`, `:tube`, `:sheet`, `:lumber`, `:extrusion`, `:rim`,
  `:tire`, `:shaped`, and more.
- `params`: the numbers that make the part. The same params give the
  same part, byte by byte. A part that stretches (a spring, a band) has
  `"stretch" => %{"to" => node, "from" => point, "end" => point}`: in
  the GLB it is a skinned mesh between its own node and the node `to`
  (a slide), each point with a weight from 0 at `from` to 1 at `end`
  along the line (`World.Build`), so it stretches as the slide moves.
- `sources`: where each size comes from, in words: a standard, a data
  sheet, or a measurement. A size that is a guess says so.
- `ports`: the places where the part connects to another part (below).
- `shapes`: the meshes of the part, each with its material role. The
  core of Wings makes them (`World.Mesh`). A mesh can be a `skin` of a
  thickness (a panel, a bumper: `World.Mesh.skin/3`; its mass is its
  area times the thickness, and it has no inside for `World.Check`), and
  can have a `matter` for its mass when its role is a color
  (`World.Mesh.matter/2`).
- `detail`: the class of the part for the levels of detail (below).
- `print`: `:keep`, `:skip` (not in the STL: too thin) or `:only` (only
  in the STL: a thicker stand-in).

A **standard part** is a function: `World.Materials.Fasteners.bolt("M8", 0.060)`.
Its tests compare its sizes with the tables of its standard.

A **shaped part** is a `.wings` file and a small module next to it. The
module gives the name, the sources and the ports, and reads the file
(`World.Wings.read/1`). When the Wings plugin of step 6 exists, the
ports can also come from the file.

## A port

A port is a frame on a part: a point and two directions.

```elixir
%World.Port{name: "hub", at: {0.0, 0.0, 0.0}, axis: {1.0, 0.0, 0.0}, up: {0.0, 0.0, 1.0}}
```

- `at`: the point, in the axes of the part.
- `axis`: the main direction: the axis of a hole, of a shaft, of a
  thread.
- `up`: a second direction at a right angle to `axis`. It fixes the
  turn around the axis.

Examples: a bolt has the ports `head` (under the head) and `tip` (the
end of the thread). A wheel has `hub`. A fork has `axle_left` and
`axle_right`. A hinge has `leaf_a` and `leaf_b` on one axis.

A port of a figure can be on a bone (`bone`): its point and its
directions are in the axes of the bone. A thing on such a port goes in
the node of the bone in the GLB, so it follows the bone in each pose
and each animation.

## An assembly

An assembly is a tree. The root is a part or an assembly. Each child
connects to its parent with one connection:

```elixir
%World.Connection{
  child: "rear_wheel",
  child_port: "hub",
  parent_port: "rear_axle",
  kind: :hinge,
  offset: 0.0,
  turn: 0.0,
  limits: nil
}
```

The build puts the child so that its port is on the port of its parent:
the two points are at the same place, the two axes are the same, and the
two `up` directions are the same. Then it moves the child by `offset`
along the axis and turns it by `turn` around the axis.

The kinds of a connection:

| Kind | The child can | `limits` |
|---|---|---|
| `:fixed` | not move (a bolt in a hole, a panel on a frame) | `nil` |
| `:hinge` | turn around the axis (a wheel, a door, the bars, a knee) | `nil` for a wheel, else `[min, max]` in degrees |
| `:slide` | move along the axis (a drawer, a fork tube in a shock) | `[min, max]` in meters |

Each connection that is not `:fixed` is a **joint**. A joint has a
`role` that tells an app what to do with it:

- `wheel`: it turns with the speed.
- `steer`: the bars and the front wheel, around the steering axis.
- `suspension`: a fork or a shock, a small move along its axis.
- `door`, `lid`, `drawer`: a part that opens.
- `recline`: the back of a seat that turns to the rear.
- `handle`: a handle that slides out (the trolley of a power station).
- `spin`: a part that turns when the item runs (a fan, the drum of a
  washer, a turntable).
- `knob`: a knob or a dial, and a faucet that swivels.
- `vane`: a vane that turns the flow of air (a mini split).
- `slide`: a part that a person moves along a track and locks (a
  fitting in an L-track).
- `limb`: a part of a person or of an animal.

A model has no joint for the lean of a vehicle with two wheels. An app
turns the whole model around the line on the ground under its wheels.

### A joint as in real life

A joint works as the real thing works. Before you make a joint, find
the real part that carries the turn or the slide, and which part each
piece of its hardware is fixed to. Then:

1. **The axis is the real axis.** The port of the joint is on the axis
   of the real pin, rail or track: the pin of a hinge, the axle of a
   wheel, a rail that turns in its holes.
2. **Each piece of hardware is a part of its own, on the node of the
   part that it is fixed to.** A piece that is fixed to the frame is on
   the frame; a piece that is fixed to the part that moves is on the
   node of that part, and moves with it. No piece of the hardware of a
   moving part stays on the frame.
3. **The pin goes with the member that holds it tight.** A pin is tight
   in one member and loose in the other, where it turns. It is a child
   of the member that holds it.
4. **No extra hardware.** When a part is its own axle (a rail through
   two holes), it has no pin.

The joints of the catalog:

| Joint | The real thing | The parts |
|---|---|---|
| A door, a cover on butt hinges (`World.Materials.Construction.butt_hinge/5`) | Two leaves on one pin: one leaf screwed to the jamb (or the body), one leaf screwed to the door (or the cover); the pin is in the knuckles of the fixed leaf. | The fixed half (its leaf, the knuckles 1, 3 and 5, the pin) on the frame; the moving half (its leaf, the knuckles 2 and 4) on the node of the door. Both have the port `pin` on the axis of the joint. |
| The rear legs of a folding chair of bamboo (`World.Furniture.Bamboo.folding/1`) | A pin of bamboo at each side, tight in the rear leg, loose in a hole of the post. | Each pin (`pin/2`) on the node of the rear legs, on the axis. |
| The seat of the folding chair | The rear rail of the seat goes through a hole in each post and turns in it. | The rail is a piece of the seat, on the axis; no pin. |
| A hammock, a võng, a plank swing, a porch swing on two anchors (`World.Furniture.Hanging`) | The thing swings about the line through its two anchors (the knots on the trees, the hooks in the ceiling). | One hinge of the role `:swing` on that line. The anchors (the trees, the posts, the beam, the stand), the hooks and the loops of the straps are on the root and stay; the bed, the ropes, the chains and the seat are on the node of the hinge. |
| The egg chair on its spring (`World.Furniture.Hanging.Rig.spring/3`) | The spring stretches under the weight: the chair goes down and up, and the coils part as one. | A slide of the role `:bounce` down at the middle of the spring, to the stretch at its rated load (the load over the rate of the spring, `G d^4 / (8 D^3 n)`). The spring is on the node that swings, and stretches to the slide (`"stretch"`); the chain, the swivel and the basket are on the slide. |
| The frame of a võng xếp that folds (`vong_xep_frame/1`) | A pin at the foot of each strut and of each leg; with the net off, the struts turn down onto the base, the arms turn in onto it, the crossbars come out of their notches, and the fan brace brings the two sides together (Duy Lợi). | A hinge of the role `:fold` at each pin: about y at the foot of a strut and of a leg, then across the plane of the V (the V closes); about z at the end of a crossbar and at the hub for each blade of the fan brace. The right side and the hub on slides along y (the hub half as far). The clip `fold`: folded, 1.16 by 0.23 by 0.21 m (a folded võng xếp: 1.13 by 0.19 by 0.13 m). With the net on (`vong_xep/1`) the frame is fixed: the net holds it open. |
| A person in a hammock or on a swing (`lie/4`, `sit/4`) | The person lies on the bed, or sits on the seat, and swings with it; the hands close on the ropes. | The person (`World.People`) on the node of the bed or of the seat, by its port `hips`; a hand to a point of a rope by its limb (`{:limb, "arm_l"}` in its pose). |
| A tire swing, an egg chair on one point | The thing swings in any way about its point (a ball joint), and turns on its swivel. | Two hinges at the point (about x, then about y, on mark parts `_x` and `_y`) and a hinge of the role `:spin` about z, with no limits. The top half of the swivel (`World.Furniture.Hanging.Rig.swivel/2`) is on the node that swings; the bottom half is on the node that spins. |

A test of a joint opens it and checks the rule: the pieces on the moving
node move, the pieces on the frame stay, and the pin stays on the axis.

A **pose** is the value of each joint, by its name:
`%{"rear_wheel" => 45, "steer" => -10}`. A value out of the limits
stops at the nearest limit, as a real joint stops.

`World.Joint` is the one model of a joint, for a door on a van and for
an elbow of a person: its `name`, its `kind` (`:hinge`, `:slide`, or
`:ball` with the three values `flex`, `spread` and `twist`), its
`limits`, its `role`, and for a person the `bone` that turns. The
extras of a joint node come from it.

A loop of connections (a frame with two struts to one part) is not a
tree. The build refuses it in step 3. `TODO.md` has the idea of a loop
that closes with a fixed connection.

## The levels of detail

The build writes three levels of each model:

| Level | Parts that stay | Smooth of a shaped part | Use |
|---|---|---|---|
| near | all | the level of the part (most often 2) | close views, the sheet of a vehicle |
| mid | the parts of 2 cm or more, not `inside` | one level less | a model in a scene |
| far | the parts of 10 cm or more, not `inside` | none | small or far models, the bar of Phượt |

- The size of a part is the longest side of its box.
- A part with `inside: true` (a bolt in a body, a bearing in a hub) is
  only in the near level.
- `detail` can move a part up or down a level: a light of a vehicle
  stays in the far level, because the eye looks for it.
- A model is made again for each level (`World.Detail`): at the mid
  level a round shape has half of its sides and one smooth step less,
  and the sections of a body are two times farther apart; at the far
  level, a quarter of the sides, no smooth step, and four times farther.
- The root part of a model stays at each level: a small model (a switch
  of 7 cm) keeps its body at far.
- A part with `detail: :low` is only in the mid and far levels: it
  stands in for many small parts (a solid wall for its bricks, a solid
  roof for its tiles). It is not in the list of the parts.
- The triangles of a vehicle or an item are 50,000 or fewer in the near
  level, 12,000 or fewer in the mid level, and 5,000 or fewer in the far
  level. A house can have 300,000 in the near level (one part for each
  brick and tile), 20,000 in the mid level and 12,000 in the far level.
  A monument (a statue of 32 m, seen up close and from far) can have
  100,000 in the near level, 12,000 in the mid level and 300 in the far
  level (plan 0004, D2). A test of each model checks it.
- A level with no maps (no image in its materials: "The look of a level
  with no maps" below, the flat and the light look, a far level of a
  house with no bake) has colors at its points, no UVs (`TEXCOORD_0`)
  and no tangents (`TANGENT`). So does each primitive whose material has
  no image in a level with maps (a garment with no map next to the photo
  of the skin of a person at mid). The GLB writer gives tangents only to
  a primitive with UVs and a normal image. An importer must not make
  tangents for a primitive with no UVs: they need UVs. In Godot, set
  `meshes/ensure_tangents=false` in the import of such a file (`.import`
  of the GLB, or the default of the project): the import of Godot makes
  tangents by default, and each mesh with no UVs gives the error "UVs
  are required to generate tangents" (plan 0022, D4; 572 errors in the
  game Vũng Tàu).

## A house

A house is an assembly of its materials (`World.Buildings`):

- **A wall of masonry**: units (`World.Materials.Construction`: the brick of
  Việt Nam, TCVN 1451, 220 by 105 by 60 mm; the modular brick, ASTM
  C216; the hollow concrete block of 8 in, ASTM C90) in running bond,
  with joints of mortar of 10 mm, one or two wythes. At the end of a
  course and at an opening a unit is cut: a cut unit has the name of the
  whole unit, so the list counts the units to buy. A lintel of concrete
  goes over each opening; a gable narrows to its ridge.
- **A wall of wood studs**: 2x4 at 16 in, a bottom plate (cut at each
  door), a double top plate, a king stud, a jack stud and a header of two
  2x8 at each opening, a sill and cripples under a window; OSB of 7/16 in
  (its params count the sheets of 4 by 8 ft) and lap siding.
- **A gable roof**: rafters of 2x6 at 24 in, a ridge board of 2x8, OSB,
  fascia, and clay tiles (10 to the square meter) or metal panels (PBR,
  36 in of cover; the last panel is cut to the width).
- **Doors and windows**: a prehung door (jambs, a slab on three hinges, a
  knob) that opens to the inside; a casement window that opens out, or a
  fixed window.

The axes of a wall: along x from 0 to its length, its outside face at
y = 0, z up. An opening is `{kind, x, width, z, height}` in the axes of
the wall: the rough opening.

### A house on a lot

A whole house on a lot of a town of Việt Nam (`World.Buildings.Lot`,
the blueprint `lot_house`) is one of four kinds: a tube house (nhà
ống, 1 to 8 floors), a shop house (nhà phố, 2 to 6 floors, a ground
floor of 4.5 m and a balcony on each floor), a villa (biệt thự, 1 to 3
floors, 3 m back from the street behind a yard with a low wall, iron
bars and a gate, free side walls, a roof of clay tiles and balusters on
its balconies) or a mini-hotel (khách sạn mini, 5 to 8 floors, a
balcony for each room, a vertical sign and a room on the terrace). An
option with no value has the default of the kind. It is cheaper: each wall is one closed slab of
its thickness with the holes of its windows and its doors, not a wall
of bricks. A town has thousands of them.

- **The axes.** The origin is at the center of the front of the lot, on
  the street. x is across the front (+x at the left as seen from the
  street), y goes to the street (the front of the lot is at y = depth /
  2), z is up. The balconies, the sunshades and the step go out of the
  lot, over the sidewalk, as on the real street.
- **The levels.** Near: the bars, the louvers, the ribs of the metal and
  the courses of the tiles. Mid: panels, and the glass of the windows of
  the side walls and the back wall on the wall (no holes). Far: the box
  of the walls (up to the top of the parapet of a flat terrace) with its
  roof. The limits of a whole house (W22, `World.Buildings.Lot.limits/0`):
  near 40,000, mid 3,000 and far 300 triangles; `test/world/town_limits_test.exs`
  measures each house of the catalog and the heaviest house of each
  style, roof and ground floor at each level. The roll-up shutter is a slide (the role
  `open`) at near and mid only.
- **The roles.** `plaster`, `brick_ong` (a bare side wall), `tile_granite`
  (the front of the ground floor, the step, the floor of an open ground
  floor), `tile_pattern`, `metal_shutter`, `iron`, `roof_corrugated`,
  `roof_clay`, `concrete` and `glass`, and `wood` and `aluminum` for the
  shutters, the doors and the frames. The app merges them into its own
  materials.
- **The extras.** `lot` (`width`, `depth`), `house` (the kind, the
  style, the roof, the ground floor, the finish, the floors, the sides
  and the height), `paint_age` (0 to 1, for the shader of the app: it
  changes no shape), `seed` (it picks the details) and `surface` (below,
  "GLB"), `ports` (the ports of the small parts, in the list of the
  parts: "The list of the parts") and `collision` (below).
- **The collision boxes (W20).** Each house has simple boxes in place of
  its mesh for the collision of the game: the side walls, the back wall,
  the front over the ground floor and its beam, the piers, the closed
  shutter (it moves with the node of the shutter), the gate or the wall
  round a door, the floor, the step, the ramp (a box turned to its
  slope), the room at the back, and the boxes of the front room. Each
  box is a node of its own (below, "GLB"), the same at each level.
- **The front room (W20).** With `interior: front_room` the ground floor
  is a room that a player can enter from the street (an open shop, or
  under a shutter that opens): its floor 0.2 m over the street, a
  ceiling 3 m over the floor with a hole over the top of the stairs,
  the stairs along a side wall up to the first floor (a riser of 18 cm
  and a tread of 26 cm at the most), and a wall at its back with a door
  of 0.9 by 2.1 m. The front room is at near and mid; its collision
  boxes are at each level.

### A tube house that the people build

A tube house (`priv/blueprints/tube_house.json`, the skills of
`World.Skills.House`; plan 0002, D4) is built as on a real site in Việt
Nam. The kind is `house`; the origin is on the ground at the center of
the lot, the front to +y. Its nodes, with `repeat` over the floors and
the sides:

| Node | Skill | Trade | What it makes |
|---|---|---|---|
| `plan` | `house_plan` | engineer | The sizes, the grid of the columns, the openings: data only. |
| `slab_0` | `footing` | concreter | The footings (at near), the ground beams and the ground slab: the root. |
| `col_F` | `column` | concreter | The columns of floor F, after the slab under it. |
| `slab_F` | `slab` | concreter | The beams and the slab over floor F, with the well of the stair and the balcony. |
| `wall_S_F_1` to `_3` | `course` | mason | The three bands of the infill of bricks of side S of floor F, a band after the band under it; all the walls at the same time. |
| `plaster_S_F` | `plaster` | plasterer | The render of the wall. |
| `paint_S_F` | `paint` | painter | The paint on the render. |
| `opening_S_F` | `opening` | joiner | The doors, the windows and the shutter of the wall. |
| `flight_F` | `flight` | concreter | The stair to the floor over it (at near). |
| `iron_F` | `iron` | smith | The rail of the balcony over floor F (not at far). |
| `roof` | `roof` | roofer | The parapet, and a roof of corrugated steel. |

The frame of a floor goes up while the masons lay the walls of the floor
under it. The bricks under a render and the render under the paint are
temporary: the stream shows them, and the model leaves them out. At far
the model is the faces of the walls from the ground to the roof, the
slab of the roof and the roof: at most 300 triangles for a house of
three floors.

### The street kit

The pieces of a street of Vũng Tàu (`World.Places.StreetKit`, W21), each
a model of the kind `street` in the catalog, with its ports in its list
of the parts:

- **The strips.** The sidewalk (`via_he_*`: a curb of 0.18 m, tiles of
  terrazzo of 0.4 m, its top 0.15 m over the street), the gutter
  (`muong_*`: a channel under covers and a grate of iron) and the
  paving of a hẻm (`hem_*`: cracks and a patch by its seed), each
  `straight` (2 m along x), `corner` (a square of its width with an edge
  on two sides) or `junction` (a square with an edge on one side), and
  the ramp cut (`via_he_ram`). The street side is at y = 0. A `join`
  port is at each side that the next piece meets.
- **The things on the sidewalk.** The concrete pole of 12 m
  (`cot_dien_12m`, 10 m over the ground: `wire` ports at its insulators,
  `line` `high`, and at its clamp, `line` `low`; `meter`, `transformer`
  and `lamp` ports for the things on it), the transformer
  (`may_bien_ap`) and the meter boxes (`hop_cong_to`, four `wire` ports
  with `line` `house`) that hang on it (`"site"`), the street lamp
  (`den_duong`) and the bin of 240 L (`thung_rac_240l`, its lid on a
  hinge of the role `open`).

### A house and a street from rules

A house of a street of Vũng Tàu that looks real is a drawing from
rules (`World.Town.House`; `docs/plans/0016-a-house-and-a-street.md`):
a model in parts from edits (below, "A model in parts"), with maps.
`World.Buildings.Lot` (above) stays for a town of thousands of cheap
houses.

- **The request** is a map. Each key has a default:

  | Key | Values | Default |
  |---|---|---|
  | `type` | `cap4` (one storey, a roof of steel), `pho2_flat` (two storeys, a terrace), `pho2_tile` (two storeys, red tiles), `pho3` (three storeys, a terrace) | `pho2_flat` |
  | `family` | `old` (1985 to 2000), `steel` (2000 to 2015), `modern` (2015 to now) | by the seed |
  | `use` | `home`, or `bar` (a bar, a restaurant or a shop: an open front with a counter and a shelf of light, a sign, an awning) | `home` |
  | `width`, `depth` | 3 to 8 m, 6 to 30 m | 5 and 16 |
  | `road` | The width of the road (m): it gives the reach of each balcony (TCVN 9411:2012) | 13 |
  | `seed` | A whole number | 1 |
  | `left`, `right` | `shared` (a bare wall at a neighbor) or `free` | `shared` |
  | `wall`, `ground`, `rail`, `sign`, `awning`, `vents`, `roof`, `age`, `flip` | A choice of the rules (`World.Town.House.request/1` shows each) | by the family and the seed |
  | `bake` | An object of `near`, `mid` and `far`: the side of the image of the front at that level (64 to 4096); the body and the roof have the side of the rules, at most that. A level that is not in it has no image: its parts have the look at each point ("The look of a level with no maps"). `{"near": 2048, "mid": 512}` gives a far level with no image. | the images of the rules: 2048 (1024 in a row), 512 and 128 for the front |

- **The parts.** `NAME_mat_tien` (the front: cells of 2.5 cm, an image
  of 2048, and the thin rails and the awning in a detail at near),
  `NAME_than` (the body with its side walls and its back) and
  `NAME_mai` (the roof: a terrace with its parapet, the head of the
  stair and a tank; or tiles; or steel sheet). The kind is `house`.
- **The surfaces** (plan 0020, step 3): the roof of steel sheet is one
  edit with the surface `corrugated` (square ribs of 32 mm on a pitch of
  0.25 m, down the slope; at far the sheet is 12 cm thick, not 6 cm: on a
  sheet of 1.5 cells the cut to the budget cut its corners, and a sheet of
  11 cm or more keeps them), the roll-up door one edit with round ribs of
  12 mm on a pitch of 8 cm across it, and each leaf of glass of an upper
  storey has the surface `windows`: two panes across, in frames of 5 cm,
  and the light of the room in all of them or in none (half of the
  leaves, by the seed). A leaf of wood (the family `old`) has no panes.
- **The axes.** x across the front, the front wall at y = 0, the street
  to +y, z up from the sidewalk. The floor is 0.3 m over the sidewalk.
  The balcony, the sign, the awning and the step go out over the
  sidewalk.
- **The extras.** `house` is the request with each choice made, and
  `lot` has the width and the depth.
- **A street** (`World.Town.Street`): `plan/1` gives a row of lots (each
  the request of its house, with `at`, its place along the street), and
  `drawing/2` the drawing of a row of 5 houses at the most on its
  sidewalk, with `street` (the plan) in its extras. A project makes a
  longer street lot by lot, or part by part (the option `only`, a range
  of lots). The sidewalk is 3 m wide, or `sidewalk` (2 m to 10 m): on a
  sidewalk of 4.5 m or more, a parasol with a table stands in front of
  each house with the use `bar`.
- **A real street** (`docs/plans/0018-quang-trung-street.md`): the plan
  takes `lots`, a list with what is known of each lot (keys of the
  request of a house; `number` and `name`, which the plan keeps; and
  `same`, for a lot that is one building with the lot before it). The
  seed makes each other choice. A survey (`World.Town.Survey`,
  `priv/surveys/NAME.json`) has a row for each lot of a street, with a
  mark for each value (where it comes from, or `GUESS`) and its
  sources; `lots/1` gives the lots of its rows. The street Quang Trung
  of Vũng Tàu is the first (`World.Town.QuangTrung`).
- **A building that is not a house of a row** (`World.Town.Building`;
  `docs/plans/0018-quang-trung-street.md`, section 11): a hotel, an
  office, a villa. The request is a short list of words, and `drawing/1`
  gives a model in parts from edits, as a house. The words:
  - `plan`: the corners `[x, y]` (m), counterclockwise seen from above.
    Or `size`: `[long, deep]`, a rectangle with its front (side 1) on
    y = 0 and the street at +y. Side `k` goes from corner `k` to the
    next one. The way along a side goes from the left to the right for
    a person in front of it.
  - `storeys`, `ground` (the height of the ground storey to its
    lintel), `band` (between the ground storey and the first floor) and
    `storey` (from a floor to the next one). `heights/1` gives the
    floors, the eaves and the top.
  - `colors`: `wall`, `trim`, `band`, `cornice`, `glass`, `frame`,
    `rail`, `roof`, `deck`, `ground`, `letters`.
  - `fronts`: a list. A front is a part of one side (`side`, `from`,
    `to`, `inset`) with a `style` and a count of equal `bays`:
    `windows` (a window in a hollow at each bay and each storey, or at
    `places`; `ledges` with the boxes of the air conditioners;
    `pilasters`), `loggias` (a loggia taken away at each storey over
    the ground storey, a door of glass at its back, a rail of iron
    (`cross`, `bars` or `none`) in a detail of the near level,
    pilasters, the bands, and at the ground storey openings between
    `piers`, `windows` or a `blank` wall), `glass` (a grid of glass) or
    `plain`. A front can stand `out`, and have a `paint` and a `band`.
    With `balcony` (m, 0.5 to 4), a front has a balcony at each floor
    over the ground storey, along the front between its insets: a slab
    0.2 m thick in the color `trim`, with its top at the floor, and the
    `rail` of the front along its edge (posts with a cross about each
    1.2 m, or upright bars each 12 cm, in the detail of the near level).
    `round` (`[left, right]`, each from 0 to `balcony`) puts a quarter of
    a circle of that radius at the front corners of the slab: `[1.2,
    1.2]` with `balcony` 1.2 gives round ends, and a front as long as two
    times the balcony gives a balcony of half a disc. `storeys`
    (`[first, last]`, 1 for the ground storey; all the storeys by
    default) puts a front on some storeys only: its windows, its
    loggias, its glass, its balconies, its pilasters and its paint are
    from the foot of storey `first` to the top of storey `last` (the
    eaves, or the next floor). A front over the ground storey has no
    openings, piers or band at the ground storey: a glazed second
    storey is a front of `glass` with `storeys` `[2, 2]`.
  - `cornice` (`high`, `out`), and `roof`: `flat` behind a `parapet`, or
    `tiles` on a plan of four square corners (`high`, `inset`, and
    `gables`: the short sides with a gable; each other end has a
    slope).
  - `porches`: a slab on columns with steps and a door of glass; a
    `board` on its front, or a rail round a `terrace` on it. `round`
    (`[left, right]`, each from 0 to `deep`, the two `wide` at the
    most) puts a quarter of a circle of that radius at the front corners
    of the slab: the slab and its trim are then the extrude of their
    plan, and the columns and the rail of the terrace are at equal steps
    along the curved edge. `fascia` (m, 0 to 3) adds a band 0.2 m thick
    in the color `trim` round the front and the ends of the slab, from
    0.1 m over its top down.
  - `letters`: a line of text (A to Z) from tubes, in front of a wall or
    of the cornice, or on the top of the cornice. The letters are a part
    of their own, with small cells. `high` is the height of a letter,
    and `wide` its width (2/3 of `high` by default; from a quarter of
    `high` to two times `high`). In place of `wide`, give `long`, the
    length of the line (m): the full request keeps the `wide` that it
    gives. A line of n letters is `wide` (1.7 n - 0.7) long. So a sign
    with narrow letters needs no tubes of its own in `more`.
  - `blocks`: parts of the plan with their own storeys: a tower over
    the building, a lower wing, a storey set back behind a terrace.
    Each block has its own `plan` (corners counterclockwise), `storeys`
    (1 to 12), `parapet` (of its flat roof; by default the parapet of
    the roof of the building, or 1 m) and `fronts` (on its own sides,
    with the same words as a front of the building). Its walls go from
    the ground to the top of its parapet, and its deck is behind the
    parapet, as for the building. The masses go from the lowest to the
    highest, so a block over a lower part fills the deck of that part:
    a set-back storey is a block with a smaller plan and more storeys,
    and the deck of the part under it is its terrace. The fronts come
    after all the masses. A block has no cornice, porch or letters of
    its own.
  - `more`: edits for a part (`than`: the body, `mai`: the roof, `chu`:
    the letters, `nen`: the ground), for a thing that the rules do not
    have.

  A value that is not possible is an error with its message. The error
  of a check of the order is at the path of the value when the rule
  knows it (for example `options.fronts.1.bays`), and else at
  `options`. `World.Town.Wall` has the tools: a wall with its own axes (the way
  along it and the height), and on it a box, a paint and a window.

  ```text
  {"name": "khach_san", "size": [39.7, 20.3],
   "fronts": [{"style": "loggias", "inset": 0.4, "bays": 9},
              {"side": 2, "style": "loggias", "inset": 0.4, "bays": 4},
              {"side": 3, "style": "windows", "bays": 8, "band": true}],
   "roof": {"kind": "tiles", "high": 3.0},
   "letters": [{"text": "GRAND HOTEL", "z": 12.1}]}
  ```
- **A house of a village of old Việt Nam** (`World.Village.House`;
  `docs/plans/0019-world-serves-the-projects.md`, 7.1): a frame of
  round posts of wood, `bays` in a row (1 to 7, each `bay` wide), a
  `porch` along the front, and a large roof with four slopes that sag,
  with its corners lifted (`curve`, 0 to 1). The house is on a low base
  of earth with two steps, or on `stilts` with a stair. The `roof` is
  `thatch` (steep) or `tiles` (with rows); the `wall` is `wood`
  (planks), `bamboo` (woven) or `earth`. The front wall has a door in
  the middle bay (two for an even count of bays) and a window with
  upright bars in each other bay. `sizes/1` gives the frame, the floor,
  the eaves and the ridge. The drawing has four parts: the frame
  (`_khung`), the two long slopes with the ridge and the hips (`_mai`),
  the two end slopes (`_dau_hoi`) and the ground (`_nen`).
- **A thing of the yard of a village** (`World.Village.Yard`; plan
  0019, 7.1; for Tre): one part from edits, from its `kind`: `well` (a
  round wall of brick on a platform of stone, with water), `fence`
  (bamboo: a post each meter, two rails, a slat each 11 cm; one panel
  at the mid and far levels), `gate` (two pillars of brick, a beam with
  a red board for the name, a small roof of tiles), `haystack` (straw
  round a pole), `bridge` (bamboo: a pole to walk on, a rail, two
  trestles of crossed poles; its site holds it) and `jar` (a large jar
  of glazed clay with water). The request has `name`, `sources`,
  `length` (a fence or a bridge, along x, 1 to 20 m) and `color` (the
  main color). The thing stands on z = 0, with its middle at x = 0 and
  y = 0.
- **An appliance of a home** (`World.Home.Appliance`; plan 0019, step
  5; for DIY): a body of the `size` of the request (`[wide, deep,
  high]` in m; the common size of the `kind` by default) with the
  details of the real thing, as one part from edits. The kinds:
  `fridge` (`doors`: `french`, `top` or `single`, each with its seams
  and its handles), `freezer` (a chest with a lid), `range` (four
  burners, knobs, an oven door with a window), `microwave` (a window
  and keys), `dishwasher`, `washer` and `dryer` (a round door),
  `water_heater` (a tank with its pipes), `tv`, `battery` (a label and
  two terminals), `power_station` (handles, a screen, outlets),
  `inverter` (fins), `solar_panel` (the lines of its cells), `busbar`
  (a stud for each of its `ports`), `water_tank`, `ac_indoor` and
  `ac_outdoor` (the two units of a split air conditioner: the indoor
  unit with its outlet and its vane, the outdoor unit with the round
  grille of its fan, on two rails) and `box`. The front
  is to +y, and the thing stands on z = 0. The extras have `tags`: the
  place of the label of the real thing. A kind builds in about 1 s at
  the mid level.
- **A very small model for a view from far** (`World.Mini`; plan 0019,
  step 10; for Humans Must Die): a thing as a few thick solid shapes
  (12 at the most), as one part from edits with the look `flat`: no
  image, flat faces, a color at each point. The request has `kind`,
  `name`, `sources`, `scale` (0.1 to 10; 1 is the real size) and
  `color` (the main color). The 26 kinds: `house`, `block`, `tower`,
  `office`, `factory`, `data_center`, `barn`, `stilt_house`,
  `lighthouse`; `jet`, `airliner`, `helicopter`; `carrier`,
  `destroyer`, `container_ship`, `tanker`, `patrol_boat`;
  `police_car`, `ambulance`, `fire_truck`, `tank`, `missile_battery`;
  `turbine`; `tree_broad`, `tree_pine`, `tree_palm`. The front is to
  +y, and the thing stands on z = 0 (a ship floats at z = 0). The
  cells are large (the longest size of the thing is 56 cells at the
  near level, 40 at mid and 28 at far; 10 m at the most), and the
  budgets are 900, 450 and 220 triangles. The file `flat` of the order
  is one mesh: about 220 triangles and 6 KB in gzip at the far level,
  in less than 1 s.
- **Each of these rules is a blueprint**, so an order and the edits of
  an order work for its things as for each other model (there is no
  MCP tool for one kind of model): `street_house`, `building`,
  `village_house`, `village_thing`, `appliance` and `mini`. The options
  of the order are the keys of the request, and the full order has the
  full request (each choice that the rule made), so an edit can change
  one of them: `{"blueprint": "appliance", "options": {"kind":
  "fridge"}}`, then `{"set": "options.doors", "to": "single"}`. The
  blueprint `street` is one side of a street: its options are `seed`,
  `road`, `count` or `length`, `depth`, `sidewalk`, `lots`, and
  `types`, `families`, `widths` as lists of `[value, weight]`; its full
  order has the plan (each lot with the full request of its house), and
  its model is the houses of the lots `only`: `[first, last]` (the
  first five lots by default, five lots at the most).

### The words of IFC

The words of a construction are the words of IFC (ISO 16739, the format
of the data of buildings), so that a model can go to IFC later:

| World | IFC |
|---|---|
| A node of a drawing (an element) | `IfcElement` (a part of a node: `IfcBuildingElementPart`) |
| An assembly | `IfcElementAssembly` |
| The task of a node | `IfcTask` |
| `after` and the waits of a node | `IfcRelSequence` |
| The person of a trade | `IfcLaborResource` |
| A construction | `IfcWorkSchedule` |

## A blueprint in data

A blueprint can be data (`priv/blueprints/NAME.json`,
`World.Orders.Blueprint.from_data/1`): an architect writes it, and World
needs no new code for it. It has a `name`, a `doc`, `sources`, `params`
(the options of an order), `sizes` and a `drawing`.

- **A param** has the keys of an option (`name`, `type`, `default`,
  `min`, `max`, `unit`, `values`, `item`, `fields`, `doc`). The types:
  `number`, `integer`, `choice`, `boolean`, `color`, `list`, `object`,
  `text` (at most `max` bytes, 200 by default), `sources` (the source of
  each name of the `sizes`), `skill` (a value that the skill `skill`
  checks: the light of a tower) and `materials` (the `materials` of a
  drawing, below). A param with no `default` is required.
- **In the drawing**, a value `{"param": NAME}` takes the value of the
  option, and `{"sum": [...]}` the sum of its numbers.
- **The sizes** go into the extras of the model (`"sizes"`, `World.Sizes`):
  each with its value, its `unit` and its source, or "estimate (no
  source)". A size with `row` gives each item of a list as the list of
  the values of its fields, and a size `of` some options gives the list
  of their values (the platform of a tower: its width and its height). The texts of the sources also go after the
  `sources` of the drawing, in the order of their names.

A project can give its own blueprint in data (plan 0002, D1): in the
order itself (`{"blueprint": {...}, "options": {...}}`), or by its hash
after `POST /blueprints` keeps it (`{"blueprint": {"hash": HASH}}`).
`World.Orders.Blueprint.check_data/2` checks it: its keys, its name, each
param, and its drawing with the default of each param (the data of each
skill), each error with its path from `blueprint`. The full order has the
blueprint itself, so its hash names the blueprint and its options. The
skills that a blueprint can use are in `docs/skills.md`.

A model of the catalog can be an order of a blueprint
(`priv/drawings/NAME.json` with `blueprint` and `options`): the statue
of the site on Núi Nhỏ is
`priv/drawings/tuong_chua_kito_vua_cong_truong.json`, an order of the
blueprint `statue`.

## A sculpture

A sculpture is a part from a list of edits (`World.Skills.Sculpt`, the
skill `sculpt` of a sculptor; `docs/plans/0008-model-from-edits.md`).
Each edit is a simple shape at a place, with a mode: it adds to the
sculpture, takes away from it, or paints its surface. The edits are the
source: World makes the part again from them at each level.

The data of the skill:

- `edits`: a list of 1 to 10,000 edits, in their order;
- `groups`: lists of edits with a name, for the edits of the shape
  `group` (below);
- `details`: at most 16 sculptures of their own in the same part ("The
  details of a sculpture" below);
- `ports`: the ports of the part (as in "A drawing");
- `sources`: at most 16 texts;
- `budget`: the most triangles at `near`, `mid` and `far` (12 to
  1,000,000 each). With a budget, an edge collapse by quadric error
  metrics takes the faces to the budget, and keeps the shape and the
  borders of the materials. A flat part keeps few faces, also when the
  budget has room for more (a collapse that moves the surface by less
  than a fiftieth of a cell costs nothing). The budget goes to the
  parts of the sculpture by the cost of their collapses, so a small
  part with hard edges (a chimney on a roof) keeps its corners;
- `cells`: the size of the cells at `near`, `mid` and `far` (m, 0.001 to
  10). A part thinner than about two cells can go. With no `cells` for a
  level that has a budget, World chooses them: the largest cells that
  give about 1.5 times the budget before the collapse, but at most half
  the thinnest edit that adds or takes away. With neither, the cells of
  the level (below);
- `bake`: the side of the image of the maps at `near`, `mid` and `far`
  (64, 128, 256, 512, 1024, 2048 or 4096 texels; "The maps of a
  sculpture" below). A level with a bake needs a budget;
- `mipmaps` (false by default): true gives the maps a sampler with
  smaller copies of the image ("The maps of a sculpture" below);
- `solids`: a list of levels (`["far"]`) where the mesh is the solids of
  the edits, not the field (`World.Sculpt.Solids`): each edit that adds
  is a solid of few flat faces with straight edges, and the solids go
  into each other where their edits do. At a level of few triangles, a
  part thinner than about three cells (a slab, a parapet, a band, a
  blade, a wing) loses its corners or its form in the cut of the field
  to the budget; its solid keeps it. The triangles of each solid: a box
  12, a cylinder 28 (8 sides), a cone 28 (14 with a point), a ball and an
  ellipsoid 48, a wedge 8, an extrude of `n` points `4n - 4`; their sum
  must be in the budget of the level. An edit that paints gives no solid
  (its color is in the bake, or the color of each face is the color of
  its solid); an edit that takes away, and the other shapes, are errors.
  The roof of a terrace of a house of Vũng Tàu (140 triangles of 150)
  and five kinds of `mini` have their solids at far;
- `occlusion` (`true` by default, or `"alpha"`, `"color"` or `false`),
  `dirt` and `wear` (0 to 1, 0 by default): the look of the surface from
  its shape, in the maps of a level with a bake ("The maps of a
  sculpture" below), and at each point of a level with a budget and no
  bake ("The look of a level with no maps" below);
- `strands`: the strands of a sculpture of hair, at a level with a
  bake ("The strands of a sculpture" below);
- `look`: `real` (by default) or `flat`. With `flat`, the model has flat
  faces, each with one color (the color of the edits at its middle; a
  surface of a made thing gives its mean over the face, on the side that
  the face faces), and no image at any level (a `bake` is not used): the
  look of a game with low-poly models. Give a small `budget`: each
  triangle shows. A face with light (a lit pane of `windows`, an edit
  with a `glow`) has it in `_LIGHT`, with no `_FINISH` ("GLB"): a lit
  window of a building of `mini` shows at night at far, and is glass by
  day.

An edit has its `shape` and its `size`, and these keys:

- `at`, `axis`, `up`: the place of the shape and its turn (its z on
  `axis`, its y on `up`), as a port; with no `axis`, z up, and with no
  `up`, y to the front (z, when the axis is along y);
- `mode`: `add` (by default), `subtract`, `crop` (only the part of the
  sculpture in the shape stays, and the cut face has the material and
  the color of the edit) or `paint` (the shape gives its material to the
  surface in it, and does not change the shape);
- `blend` (m, 0 by default, at most 10): with 0 the edge between the edit
  and the sculpture is sharp; with more, the joint is smooth (the
  quadratic smooth minimum), and the edit reaches `blend` past its shape
  and no more;
- `blend_type`: `soft` (by default: a round joint) or `hard`: a flat
  slope across the joint, as wide as the `blend` (a chamfer: the weld of
  two plates, the bevel of a cut);
- `opacity` (0 to 1, 1 by default; for an edit of the mode `paint`): the
  part of its color, its finish and its glow that the paint gives. With
  a half, the surface has the mean of its color and the color of the
  paint (a glaze, a stain, dirt);
- `material`: a role of the palette (`priv/palette.json`);
- `color` (`#rrggbb`): the color of the surface of the edit. The color at
  a point of the surface is the fold of the edits in their order, as its
  shape is: an edit that adds takes the color to its own across its
  `blend` (a soft border for a smooth joint, a sharp one for a hard
  joint); an edit that paints gives its color in its shape, with a soft
  border as wide as its `blend`; an edit that takes away gives its color
  to the surface that it cuts. An edit that adds with no color is white.
  The mesh has the color of each point (`COLOR_0`), and the color of the
  material multiplies it: with a white material (a role with the color
  `#ffffff` in the `materials` of the drawing), the colors are as they
  are written. A border of two colors of one material is smooth; a border
  of two materials follows the cells. The cut to a budget keeps the
  points where the colors change (a point there has a cost for a move,
  as large as the change), when the budget keeps many of the faces; and
  the color of a point is even over the faces round it (half the color
  at the point, half the mean of the colors at the centers of its
  faces). So a small spot keeps its border at near, and a pattern
  smaller than the faces of mid or far is its mean color there, with no
  noise.

- `finish`, `roughness`, `metal`, `glow`: the finish of the surface of
  the edit, for a level with maps (`bake`, below). `roughness` and
  `metal` are from 0 to 1, as in the palette; `finish` is a name for the
  two: `plastic`, `shiny`, `rough`, `metal`, `shiny_metal` or
  `rough_metal` (the numbers of the edit come first). `glow` (0 to 1) is
  the light that the surface gives: its color times the glow. The finish
  at a point is the fold of the edits, as the color is: an edit that
  adds gives its finish to its surface (with none of its own, the finish
  of its material in the palette); an edit that paints or takes away
  gives the parts that it has, with a soft border as wide as its
  `blend`. So a part of one surface is metal, or wet, or a lamp;
- `surface`: the surface of the edit, for a level with maps: the name
  of a kind, or `{"kind": NAME, "scale": M}` (the size of one mark of
  the kind in meters, 0.0005 to 10), with the data of a kind of a made
  thing (below). A surface is a small relief, a
  change of the color and a change of the roughness from place to
  place, in the axes of the edit (the grain of a leg goes along the
  leg, and turns with it; for a box, along its longest side). Only the
  maps have it: the mesh does not change. A mark smaller than 1.5
  texels of the image does not show at that level. An edit that paints
  or takes away with a surface gives it in its shape (a patch of rust).
  The kinds (`World.Sculpt.Texture`):

  | Kind | What it is | One mark (the scale by default) |
  |---|---|---|
  | `wood` | Rings and streaks along the z of the edit. | A ring: 6 mm. |
  | `bark` | Ridges along z, with dark cracks. | A ridge: 30 mm. |
  | `brushed` | Fine lines along z: a metal from a mill. | A line: 2 mm. |
  | `cast` | Small bumps: a cast or forged metal. | A bump: 3 mm. |
  | `plaster` | Soft bumps and patches: a wall. | A bump: 10 mm. |
  | `concrete` | Patches, fine grains and some pits. | A patch: 20 mm. |
  | `fabric` | The threads of a cloth, on the side that the surface faces. | A thread: 2 mm. |
  | `weave` | Strips over and under, flat across z and pressed to the shape: a basket. | A strip: 20 mm. |
  | `leather` | A net of fine creases. | A cell: 4 mm. |
  | `rubber` | A fine grain with no shine. | A grain: 3 mm. |
  | `leaves` | Clumps, light at their tops and dark between them. | A clump: 120 mm. |
  | `stone` | Bumps of three sizes and spots. | A bump: 50 mm. |
  | `rust` | Patches of rust on a metal: brown, rough, no metal there. | A patch: 30 mm. |
  | `hair` | Strands that go out and down from the z of the edit, as hair from the top of a head: locks, single strands, some that catch the light. | 1.5 mm (along a strand; 377 strands go round the z). |
  | `palm` | 40 blades of a leaf of palm round the z of the edit, each with its tone and its fibers, with a dark line between two blades: a nón lá. | 3 mm (along a fiber). |

  Three kinds are the surfaces of large made things (plan 0020, D8 to
  D10). Each takes its data in the object of the surface, with its sizes
  in meters (times `scale`, 1 by default), in the axes of the edit (not
  along the longest side of a box):

  | Kind | What it is | Its data (the default) |
  |---|---|---|
  | `windows` | Rows and columns of panes on each face that stands up (a face that faces the z of the edit has none). A pane has the color and the finish of glass (roughness 0.05, no metal) and is 2 cm in from its frame; the frame has the color and the finish of the edit. A lit pane has the color of glass too, and a light: the color of its light times a glow of 0.9, in the glow image or in `_LIGHT`. | `pane` [width, height] ([1.2, 1.5]); `frame`, the width between two panes, one number or [across, up] (0.3); `lit`, the share of the lit panes, 0 to 1 (0); `seed` (1); `warm` and `cold`, the colors of the light (`#ffd08a`, `#d6e4ff`). |
  | `panels` | Plates with dark seams in the plane that the face faces most, and rivets on the seams as an option: a hull, the skin of an aircraft, a tank. | `plate` [width, height] ([1.0, 0.5]); `seam`, the width of a seam (0.006); `depth` (0.002); `rivets`, the step of the rivets on a seam, or none. |
  | `corrugated` | Ribs along the z of the edit (along its y on a face that faces z): a roof of metal sheets, a container, a rolling shutter. | `profile`: `square` (flat tops, sides at 45 degrees, flat pans) or `round` (a sine) (`square`); `pitch` (0.25); `depth` (0.032); `top`, the width of the flat top of a square rib (0.03; at most the pitch less two times the depth). |

  The common sheets of metal of the roofs of Việt Nam have square ribs:
  5, 9 or 11 ribs on a useful width of 1,070 mm, with a pitch of 250, 125
  or 100 mm and a depth of 32, 21 or about 19 mm (plan 0020, D10). A
  rolling shutter has round ribs across it, with a pitch of 80 mm: turn
  the edit so that its z goes across the shutter.

  The panes go in rows from the middle of the edit; on a box, they fit
  each face (a face of 30 pitches has 30 whole panes, with half a frame at
  each side). A pane is lit by a hash of the seed, the face, its row and
  its column: the same edit has the same lit panes each time. Two of
  three lit panes have the warm light. The light of a lit pane is not in
  its color (by day a lit window looks as dark as the windows next to
  it): with a bake, it is in the glow image; at a level with no bake, in
  `_LIGHT`. So a project can make the light weaker by day.

  The value of a texel is the mean of the surface over the texel (a pane,
  a seam or a rib smaller than a texel is its mean). Where a texel is
  more than a quarter of the pitch of the panes, the texels cannot show
  the rows: the panes go to the mean of all of them, in full at half a
  pitch. At a level with no maps, each point has the mean of a surface of
  a made thing ("The look of a level with no maps" below).
- `raise` (m, from -0.1 to 0.1; for an edit of the mode `paint`, and at
  most its `blend`): the surface moves out by that much in the shape of
  the edit, or in with less than 0, with a slope across its border as
  wide as its `blend`. The relief follows the surface under it: a
  cylinder across a body makes a round scale on each side, a thin box
  through a fin makes a ray, a thin box along a body makes a groove.
  With maps for a level (below), a raise of less than half a cell is in
  the maps only, not in the mesh.

An edit can be only at some levels:

- `levels`: a list of `near`, `mid` and `far` (all by default): the
  edit is in the sculpture only at those levels. The inside of a large
  model (a room, a well for a stair, an opening for a window) is at
  `near` only: at `mid` and `far` the model is solid, and a paint is in
  the place of the opening. An edit in a group (below) can have
  `levels` too, and so can an edit of the shape `group`: then all the
  edits of the group are only at those levels. An edit in a group is at
  a level only when its `levels` and the `levels` of the edit of the
  shape `group` both have that level. So the details
  of a group (the joints of a course of blocks) stay out of `mid` and
  `far`.

An edit can have copies, so a few edits make much:

- `mirror`: `x`, `y` or `z`, or a list of them: the copy of the edit
  across that plane of the sculpture (through its origin); two planes
  give four copies, three give eight (an edit with the mode
  `crop` and a mirror keeps only what is in the two shapes: for a cut
  of two sides, write one outline with the two sides);
- `repeat`: `{"count": N}` (2 to 1,000) gives a ring of N copies round
  the z of the sculpture; `axis` and `center` give another axis, `angle`
  the degrees from one copy to the next (360 / N by default), and `move`
  a step `[x, y, z]` from one copy to the next (with a move and no
  angle, a row; with both, a stair or a spiral). The mirror of each copy
  comes after it.

A group is a list of edits with a name, in `groups` of the data
(`{"scale": [...edits...]}`; no group in a group). An edit of the shape
`group` uses it: `{"shape": "group", "group": NAME}` with `at`, `axis`
and `up` (the place of the origin of the group), a `scale` (its sizes,
its places and its blends times the scale), a `mirror` and a `repeat`
(each copy is the whole group), and `levels`. A sculpture has at most
10,000 edits with their copies.

```json
{"groups": {"eye": [
   {"shape": "ball", "size": [0.012], "color": "#f4f0e6"},
   {"shape": "ball", "size": [0.006], "at": [0.008, 0, 0], "color": "#101010",
    "levels": ["near", "mid"]}]},
 "edits": [
   {"shape": "ellipsoid", "size": [0.05, 0.12, 0.05], "color": "#a88840"},
   {"shape": "group", "group": "eye", "at": [0.04, 0.08, 0.015], "mirror": "x"},
   {"shape": "ellipsoid", "size": [0.004, 0.012, 0.01], "at": [0.05, -0.05, 0],
    "blend": 0.004, "color": "#846034", "repeat": {"count": 6, "axis": [0, 1, 0]}}]}
```

After the cut to its budget, each point of the mesh goes back onto the
surface of the edits, and takes the normal of the surface there
(`World.Sculpt.Finish`): a mesh of few triangles is on the true shape and
has its smooth light, and a hard edge of hard edits stays hard.

| Shape | Size (m) |
|---|---|
| `ball` | `[r]` |
| `box` | `[hx, hy, hz]`: the half sizes |
| `round_box` | `[hx, hy, hz, r]`: the half sizes, and the radius of its edges (at most the least half size) |
| `capsule` | `[h, r]`: a segment from z = -h to z = h, and its radius |
| `cylinder` | `[r, h]`: from z = -h to z = h |
| `cone` | `[r1, r2, h]`: the radius `r1` at z = -h and `r2` at z = h |
| `ring` | `[big, r]`: a torus round z, the radius of its circle and of its tube |
| `ellipsoid` | `[rx, ry, rz]` |
| `superellipsoid` | `[rx, ry, rz, e]`: `|x/rx|^e + |y/ry|^e + |z/rz|^e = 1`, the power `e` from 2 (the ellipsoid) to 64 (near a box) |
| `tube` | `{"points": [[x, y, z], ...], "radii": [r, ...]}`: round cones through 2 to 256 points, with the radius at each point; two points next to each other are not at one place |
| `wedge` | `[hx, hy, hz]`: a box of these half sizes with a slope from its top edge at the back (y = -hy) to its bottom edge at the front (y = hy): a ramp, a roof, a blade |
| `prism` | `[r, h, n]`: `n` flat sides (3 to 12) round z, each `r` from the axis, from z = -h to z = h: with 6, a nut or a pencil |
| `pyramid` | `[hx, hy, h]`: a base of `2 hx` by `2 hy` at z = -h, and its point at z = h |
| `extrude` | `{"outline": [[x, y], ...], "depth": d}`: a closed outline of 3 to 256 points in the plane of x and y of the edit, `d` deep along its z (half to each side). `round` (0 to half of the depth): the radius of the edges of its two flat ends. `smooth` (0 to 3): each time, each corner of the outline is cut, so a few points make a curve. The side of a car, the section of a hull, a gear, a letter |
| `revolve` | `{"profile": [[r, z], ...]}`: a closed profile of 3 to 256 points (`r` of 0 or more), turned round the z of the edit; `smooth` as for the extrude. A bottle, a bowl, a baluster, a wheel. A profile away from the axis makes a hollow thing |

The levels: cells of 2 cm at near, 8 cm at mid and 32 cm at far. The
grid of each level is the same for each sculpture, so a brick (8 × 8 × 8
cells) keeps its place when an edit changes, and the node keeps the
piece of each brick in a cache by the hash of its place, its cells and
its edits: the next build of the same edits, or of the edits after a
change of one, makes only the bricks that the change reaches. The cache
also keeps the bricks under each cell of the tree by the hash of its
short list of edits, so the walk visits only the cells that a change
reaches. A sculpture can also be live (`World.Sculpt.Live`): a process that takes a
change of one edit at a time, and sends the new pieces of its surface as
they come.

A thin wall (the hull of a boat, the side of a bowl) needs cells of
half its thickness or less at each level: with larger cells its two
faces are one, and the mesh is broken there. Give the same `cells` to
each level then: the levels use the same bricks from the cache, and
only their budgets and their images are different. A small budget
cannot keep many thin parts: put them in a detail that the far level
does not have (`levels`, below).

A stone with a hole and a handle:

```json
{"name": "stone", "skill": {"sculpt": {
  "edits": [
    {"shape": "ellipsoid", "size": [0.4, 0.3, 0.25], "material": "stone_wash"},
    {"shape": "cylinder", "size": [0.08, 0.4], "axis": [1, 0, 0], "up": [0, 0, 1], "mode": "subtract", "blend": 0.02},
    {"shape": "tube", "size": {"points": [[-0.2, 0, 0.2], [0, 0, 0.4], [0.2, 0, 0.2]], "radii": [0.03, 0.03, 0.03]}, "blend": 0.03}
  ],
  "budget": {"near": 20000, "mid": 2000}
}}}
```

### The maps of a sculpture

With `bake` for a level, the sculpture has a color map and a normal map
at that level (`World.Sculpt.Bake`), and its mesh has no color for each
point. The maps come from the field of the edits, not from the mesh:

- the triangles of the mesh are in charts: a chart is a patch of
  triangles that are next to each other on the surface and face about
  one direction (less than 30 degrees from the first one, and less than
  35 degrees across an edge), seen flat from that direction. A texel
  has one size on the surface for each triangle of the image, a long
  thin one too, and nothing is cut at an edge inside a patch;
- the color of a texel is the color of the edits at its place on its
  triangle;
- the normal of a texel is the gradient of the field there, in the
  tangent space of glTF (the mesh has a tangent for each point);
- a chart has a border of two texels with the values of the texels next
  to it. An app with antialiasing reads the maps as far as a pixel past
  the edge of a triangle: it reads the same surface there, when a pixel
  is not more than two texels. So show each level at the distance where
  that holds (a level has its own image);
- each texel that is in no chart has the values of the nearest texel of
  a chart, to the edge of the image, in each of the four images (the
  color, the normal, the finish and the glow). So a smaller copy of an
  image (a mipmap) has no other color at the border of a chart. An
  order with `"mipmaps": true` (next to `blueprint` and `options`) gives
  each sculpture of its drawing the key `mipmaps`: the GLB then has a
  sampler with the smaller copies of the image and no repeat for its
  maps, so an app with a free camera can show one level at each
  distance. A sculpture in data takes `"mipmaps": true` too.

So the detail of the model is the detail of the edits at the size of a
texel. A mesh of 600 triangles shows a pattern of colors and a round
shape, and an edit that is smaller than the cells (a bump, a groove)
shows in the light, but not in the outline of the model. The image must
have a place for the triangles of the budget: about 20 texels for each
triangle or more (the check gives the least side). The triangles use a fifth to two fifths of
the image, and with the borders of their charts two fifths to three
quarters (six sculptures of the catalog at mid, in 2026-11: 21 % to 42 %
in the triangles, 38 % to 72 % with the borders); the rest has the values
of the nearest chart (above). With an edit that is
thinner than the cells must be, give `cells`: with no `cells`, World
takes them from the thinnest edit (the ring of 8 mm below would make
cells of 4 mm). The two images are
PNG files in the GLB, on each material of the sculpture, with a sampler
that makes no smaller copies of the image (each level has its own
image), or with them for a sculpture with `mipmaps`. The GLB has a third image, the finish: the roughness of each
texel in its green and the metal in its blue (the finish of each edit,
or of its material), and the occlusion in its red. When an edit glows,
it has a fourth one (the light of each texel).

The occlusion is how open each place is: on an open face the light of
the sky comes from each side, and in a crease (the foot of a post, the
arch over a wheel) less of it comes. It comes from the field along the
normal of the place, so it is in the model for each app, with no light
of the app (`"occlusion": false` for none: then the GLB has the finish
only when an edit has one). `dirt` makes the creases darker and more
rough, as on a thing that is not clean. `wear` makes the sharp edges
lighter and less rough, as on a thing that is not new. In a model, the roles of the materials of a baked sculpture have
its maps: another node of the same model must use other roles.

```json
{"name": "stone", "skill": {"sculpt": {
  "edits": [
    {"shape": "ellipsoid", "size": [0.4, 0.3, 0.25], "material": "stone_wash", "color": "#b8b0a0"},
    {"shape": "ball", "size": [0.06], "at": [0.3, 0.1, 0.12], "mode": "subtract", "blend": 0.01, "color": "#6a6458"},
    {"shape": "ring", "size": [0.2, 0.004], "at": [0, 0, 0.2], "blend": 0.004}
  ],
  "cells": {"near": 0.01, "mid": 0.02, "far": 0.04},
  "budget": {"near": 4000, "mid": 1000, "far": 200},
  "bake": {"near": 1024, "mid": 512, "far": 256}
}}}
```

### The look of a level with no maps

A level with a `budget` and no `bake`, with the look `real`, has the
look of the maps at each point of its mesh (`World.Sculpt.Shade`, plan
0020, step 2): a far model with no image still has dark creases, worn
edges, metal and light.

- **The occlusion** (D5): how open each point is, from the field along
  its normal, with the distances and the parts of the bake. As the color
  of a point, it is even over the faces round the point: half its own
  value, half the mean of the values at the centers of its faces (each as
  large as its face). So a large open face is not dark from a crease at
  one of its corners. `dirt` makes a point in a crease darker, and `wear`
  makes a point at a sharp edge lighter, as in the maps. The occlusion
  goes into the alpha of `COLOR_0` (`"occlusion": true` or `"alpha"`):
  the color stays true. With `"occlusion": "color"`, the color is the
  color times how open the point is, and `COLOR_0` has no alpha (for a
  project with no shader of its own). With `false`, no occlusion.
- **The finish** (D6): the roughness and the metal of each point, as
  the edits give them (each edit with no finish of its own has the
  finish of its role in the palette), in `_FINISH` ("GLB" below). The
  level has `_FINISH` unless `"occlusion": false` and no edit has a
  finish, a dirt or a wear.
- **The light** of each point, in `_LIGHT` ("GLB" below), when a point
  of the level has light: the light that the point gives, in linear
  light, apart from its color. It is the color of the point in linear
  light times the glow of its edits (a lamp), and the light of a surface
  of a made thing there (the lit panes of `windows`, below).
- **The cut to the budget** (D7) keeps the borders of the color, the
  finish and the glow: a point where they change stays near its place.
  The pin of a change of the color, the roughness or the metal is
  smaller when the budget keeps few of the faces; the pin of a change of
  the glow is not (its weight is 10,000 for a change of the glow from 0
  to 1: a move of 1 cm of such a point costs 1), so a light does not
  melt into its wall at far. When the mesh
  of a level must be made again with larger cells for its budget (a
  mesh with more faces than its budget is made again with cells 1.5
  times as large), and the larger cells lose each point of the lights of
  the edits (a lamp in a recess that the cells close), four sizes of the
  cells between the two are tried, and the mesh in the budget with the
  most points of light is taken. The light of the front room of a bar
  of `street_house` (a glow of 0.6) at far, with no bake: 15 points of
  its 300 triangles, where the cut before step 2 kept none.
- **The surfaces of made things** (D11): an edit with the surface
  `windows`, `panels` or `corrugated` gives its look to the points: the
  color and the finish of the surface at each point, as the mean over a
  square of the size of the point (the square root of a third of the area
  of its faces, and two cells at least). So a pane that is larger than
  about two cells keeps its own points (the cut keeps its borders when
  the budget has room for them), and where the points are far apart,
  each point has the mean of the panes: the glass and the frame
  together. The light of a point is the mean of the light at the middles
  of its faces, each by its area, each over its own square and with the
  side that its face faces. So the light of the faces of a level is the
  light of the surface: the light of the far level of the tower of R13
  with no bake is within 30 % of the light of its near level (a test),
  and the roof of a box does not take the light of the windows of its
  sides. The cut gives the light of such a surface the pin of a change of
  the color, not the pin of a light: the lit panes are a pattern, and the
  cut keeps the shape first. The other kinds of surface have marks of
  millimeters: their mean is about the color of the edit, and they give
  nothing to the points.
- A sculpture with `bones` (a figure) has its colors through the rig,
  with no alpha and no finish: it has the look only in its maps. The flat
  look (`look: flat`, and the file `flat` of an order) has no alpha, no
  `_FINISH` and no `_LIGHT`.

Such a level has no UVs and no tangents: an importer must not make
tangents for it (in Godot: `meshes/ensure_tangents=false`; "The levels
of detail" above).

An app with no shader of its own draws such a model opaque: the alpha
of `COLOR_0` does not change the material (glTF with the alpha mode
`OPAQUE`, the default). `review/scene.js` draws the look as a game does:
the alpha takes the light of the sky and of the room (as the occlusion
of a map), and `_LIGHT` is the light of the point, as an emission. The
review page has a switch for the night (`night=1`): at night it draws
the light of a model (`_LIGHT`, and the glow image of a level with a
bake) in full, and by day at 0.1 of it, as a game makes the light of a
lit window weaker by day.

### The strands of a sculpture

A mass with the surface `hair` looks as clay with lines: its outline is
smooth. The key `strands` of a sculpture makes the outline and the
borders of the mass from single strands
(`docs/plans/0017-people-with-parts-from-edits.md`, section 9):

```text
"strands": {"shells": 3, "length": 0.005,
            "thin": [{"shape": "ball", "size": [0.04], "at": [0.09, 0, -0.13], "mode": "paint", "blend": 0.02}]}
```

- **The cover.** The color image of each level has an alpha: the cover
  of each place. A place with the surface `hair` has half of the alpha
  with the lowest strand and all of it with the highest one. A place
  of another surface is whole. The material has the alpha mode `MASK`
  (a cut at 0.5) and two sides.
- **`thin`** (a list of edits of the mode `paint`): the shapes where
  the hair is thin. In a shape, the low strands have
  less than half of the alpha and are cut: the line of the hair on the
  brow, the tips of long hair. The `blend` of a shape is the width of
  the change, and its `opacity` is how thin the hair is there (1 by
  default: at its middle no strand stays). A shape of `thin` is not
  part of the field: it makes no surface.
- **`shells`** (1 to 8, 3 by default) and **`length`** (m, 0.0005 to
  0.05, 0.006 by default): copies of the mesh, out along its normals,
  the last one out by `length`. The points of a shell have less alpha
  in their color (`COLOR_0` with four numbers; the points of the mass
  have 1), so a shell shows only the strands that are higher than its
  part of the way out. All the shells are there at `near`, one at
  `mid`, and none at `far`. The shells are over the budget of the
  level: with 3 shells, a level has four times its budget.
- A level with no bake has no strands.

### The details of a sculpture

A sculpture has cells of one size. A part that is much smaller than the
rest (a whisker, a tooth, a ring on a hand) needs much smaller cells,
and small cells for the whole sculpture cost much time. A detail is a
sculpture of its own in the same part: `details` is a list of at most 16
objects, each with:

- `edits`: its own list of edits (it can use the `groups` of the
  sculpture);
- `cells` and `budget`: as for the sculpture; with a budget and no
  cells, the cells fit the budget and its thinnest edit;
- `levels`: the levels that have the detail (`near`, `mid`, `far`; all
  by default). A whisker is not in the far level.

The meshes of a detail are in the part of the sculpture, on the same
bones and in the same maps (a level with a bake needs the budget of
each of its details). A detail and the sculpture do not blend: they are
two surfaces, one in the other, as two sculptures of Dreams are.

```json
{"name": "cat_head", "skill": {"sculpt": {
  "edits": [{"shape": "ellipsoid", "size": [0.06, 0.07, 0.055], "color": "#8a7a68"}],
  "budget": {"near": 3000, "mid": 800},
  "details": [{
    "edits": [{"shape": "tube", "mirror": "x", "color": "#f0ece0",
               "size": {"points": [[0.03, 0.05, -0.01], [0.07, 0.06, -0.012], [0.11, 0.055, -0.02]],
                        "radii": [0.0008, 0.0006, 0.0004]}}],
    "budget": {"near": 300},
    "levels": ["near"]
  }]
}}}
```

### A model in parts

A large model (a statue, a building) is not one sculpture. One
sculpture has cells of one size, and its cost is its surface in cells:
a face that needs cells of 2 cm and a robe of 250 m2 that needs cells
of 5 cm do not go together. So the model is some nodes, each a
sculpture of its own, as the elements of a scene of Dreams and as the
parts of a statue that a workshop makes away from its site:

- each node has its `edits`, its `cells`, its `budget` and its `bake`:
  small cells and a large image only where the eye looks;
- each node with a `bake` uses a role of its own for its edits, so it
  has its own images. The palette has the roles `part_01` to `part_16`
  for that (white, a roughness of 0.6): give each node one of them, and
  put them in the `materials` of the drawing;
- the parts do not blend: a part goes into the next one at a line of
  the thing (a cuff, a collar, a hem), and they overlap a little;
- with no `at`, a node is at the origin of the first node: write the
  edits of each part in the axes of the model. The extras `place` of
  the drawing move the whole model (the ground under a base);
- World makes the sculptures of a drawing at the same time, each in a
  process of its own with its crew (`World.Crew`), the largest first;
  the gate of the node (`World.Sculpt.Gate`) lets some of them work at
  one time.

A relief of a paint that is half a cell or more is in the mesh, and a
thin relief in the mesh costs many triangles: keep the raise of a
paint under half a cell, so it is in the maps only.

### The sculptures of the catalog

Some models of the catalog are a sculpture each, from edits only: no
code of World makes their kind (`priv/drawings/NAME.json`; plans 0011
and 0012). They are the examples of the format. The first ten are not
copies of real things; the next four have the sizes of real things,
each with its source; the last three are real things from their
sources, each with its form too (plan 0013); the last one is a
landmark in parts (plan 0014).

| Model | What | It shows |
|---|---|---|
| `carp_edits` | A carp of 0.5 m | Groups, a mirror, a repeat, details, the body plan `fish`. |
| `robot_edits` | A robot of 0.95 m | Hard edges, a finish of metal, a glow, the body plan `biped`. |
| `dog_edits` | A dog of 0.5 m | The body plan `quadruped`: it walks and trots. |
| `bird_edits` | A bird of 0.3 m | The body plan `bird`: it walks, pecks and opens its wings. |
| `car_edits` | A car of 3.7 m | Hard edges, windows by a paint, wheels by a mirror, lamps that glow. |
| `house_edits` | A house of 5 m by 6 m | Flat walls and a roof with few faces, a small chimney. |
| `tree_edits` | A tree of 5 m | Tubes for the trunk and the branches, a soft crown. |
| `chair_edits` | A chair of 0.9 m | Thin parts (the slats of the back), a paint for the cushion. |
| `teapot_edits` | A teapot of 0.19 m | A ring, a tube, a band of gold, flowers by a repeat. |
| `hammer_edits` | A hammer of 0.3 m | A handle of wood and a head with the finish of metal, in one mesh; the surfaces `wood`, `cast` and `brushed`. |
| `thung_chai_edits` | A basket boat of Việt Nam (thúng chai), 1.8 m across | A `revolve` of a profile, the surface `weave`, a rim with lashings by a repeat, dirt and wear. Its wall is 3.5 cm thick: the same cells of 12 mm at each level. |
| `thung_chai_flat_edits` | The same boat | The look `flat`: flat faces, one color each, no image. |
| `ghe_nhua_thap_edits` | A low plastic stool, 26 cm high | An `extrude` of its side view, cut to the same view from the other side (`crop`), with arches taken away. |
| `cuc_nong_may_lanh_edits` | The outdoor unit of an air conditioner, 550 by 658 by 275 mm | Paints with a raise for a grille, louvers and seams; a paint with the surface `rust`. |
| `ghe_danh_ca_vung_tau` | A motor fishing boat of Vũng Tàu with a beak (ghe mỏ nhọn), 11 m long: the class C5-T2-A of the Blue Book of Coastal Vessels (1967) | A hollow hull: a `tube` along the sheer, the same tube smaller taken away, a `crop` by the side view (the sheer) and a `crop` by the tube again, so the decks and the cabin end at the hull. The same cells at each level (a thin wall needs two cells), and a detail that the far level does not have. The port `waterline`. |
| `toyota_vios` | A Toyota Vios (XP150), 4425 by 1730 by 1475 mm | The side view as an `extrude`, with a `crop` by the plan and a `crop` by the section (each with a blend: round edges); the glass and the pillars by paints of side views; wheels as a `revolve` with a `repeat` for the spokes. |
| `cay_bang` | A cây bàng (Terminalia catappa) of a street, 9 m high | Tiers of level branches by a `repeat`, leaves as rings of small flat clumps with the surface `leaves`, old leaves by paints with an `opacity`. |
| `non_la_edits`, `mu_bao_hiem_edits`, `toc_ngan_edits`, `toc_bui_edits`, `toc_dai_edits` | The parts of a person: a nón lá, a half helmet, three masses of hair | The kind `prop` and the port `crown` (above, "The ports and the props of a person"): rings by paints with a raise, a thin shell with the same cells at each level, a strap as a tube through a smooth line, the surfaces `hair` and `palm`, and `strands` for the hair. |
| `nha_pho_2_tang_vung_tau` | The most common town house of Vũng Tàu: two storeys, 5 m by 16 m, a terrace | From the rules of `World.Town.House` (above, "A house and a street from rules"): a roll-up door between piers of granite, a sign with no words at the balcony, a rail of stainless tubes in a detail, the head of the stair and a tank. |
| `quang_trung_4_10`, `quang_trung_12_18`, `quang_trung_20_26` | The block of the numbers 4 to 26 of the street Quang Trung of Vũng Tàu: 12 lots of bars, restaurants and shops, 70 m | From the survey of the street (`World.Town.QuangTrung`): the order, the numbers and the uses are true, the corner house is white with three storeys, and the seed makes each other choice. Open fronts, signs, awnings, parasols on a sidewalk of 5.5 m. |
| `cang_vu_vung_tau` | The office of the port of Vũng Tàu (Cảng vụ Hàng hải), 2 Quang Trung: 5 storeys, 21.3 m on the street, a corner tower of 21.2 m | The mass is an `extrude` of its footprint of OpenStreetMap, with the roof behind its parapet taken away. Each front is a wall with its own axes: windows as paints in hollows, loggias taken away, ledges, a bay of glass with its grid. Two porches, a board with four letters from tubes, two masts in a detail. From two photos of 2014. |
| `khach_san_grand_canh_nam` | The south wing of the Grand Hotel of Vũng Tàu, on Quang Trung at the corner of Nguyễn Trãi: 3 storeys, 39.7 m by 20.3 m | From a request of `World.Town.Building` (above, "A house and a street from rules"; the request is in `World.Town.QuangTrung`): two fronts of loggias (9 bays and 4 bays), each with a loggia at two storeys, a door of glass at its back, a pilaster, a pier, the brown bands; two fronts of windows. The rails of iron are 390 thin tubes in a detail of the near level. The roof of tiles has four slopes, 3 m high. A bed behind a low wall, with the stone of the name, as `more` edits. From a photo of 2015 and a photo from the air. |
| `khach_san_grand` | The main block of the Grand Hotel of Vũng Tàu, behind its fore court: 3 storeys, 37.2 m by 24 m | From a request of `World.Town.Building`: a front of 8 bays of balconies with rails of upright bars, over a ground storey of windows; a porch 35 m wide with a terrace on it (a rail round it); the name GRAND HOTEL in red letters on the top of the cornice (a part of its own); a roof of tiles behind a terrace, with a gable to Nguyễn Du and a slope at the other end. The pergola of the terrace and the tower of the stair are `more` edits. From two photos of 2014, a photo from the air and a photo at night. |
| `hai_dang_vung_tau_edits` | The lighthouse of Vũng Tàu on Núi Nhỏ from edits: the look of its photos (the tower that the people build, with its stair inside, is `hai_dang_vung_tau`) | The round body with the corbel of its gallery, the two deep rings, the wall of the lantern and its dome are each a `revolve` of a profile. Four ribs are an `extrude` of a side view. The lantern is a cylinder of glass with bars. The rail of 72 bars, the ladder, the rod and the flag are a detail with cells of 12 mm at near and mid. The sizes are those of the tower of the catalog; the forms are from about ten photos. At far the tower has cells of 0.3 m: with cells of 0.15 m, the cut from 45,000 faces to its budget of 500 took away the neck under the lantern, and the lantern floated over a gap. |
| `day_pho_vung_tau` | A row of five houses of Vũng Tàu on their sidewalk, 26 m long | From `World.Town.Street`: each type and each family, wall to wall; 16 parts, each with its image. |
| `tuong_chua_kito_vua` | The statue of Christ the King of Vũng Tàu on its base: 31 m to the top of the halo (32 m with its rod), 18.4 m from fingertip to fingertip | A model in parts (above): eight sculptures (the base, the dome, the robe, the cape, the sleeves, the hands, the head, the halo), each with its cells (2 cm to 7 cm), its budget and its image; bands of Greek key by paints with a raise; groups with a scale for the head and the hands. Its inside is at near only (`levels`): a room in the base, the dome, six open windows, and a stair of 133 steps round an open well of eight sides: the steps as one edit with a `repeat` (a turn and a move), the handrail as one tube through 67 corners, and the balusters in a detail with cells of 12 mm. Each balcony has a rail of bars. |

### A sculpture with bones

With `bones`, the sculptor makes a figure in place of a part
(`World.Sculpt.Bones`): one skinned mesh that follows the bones, as the
skin of an animal does. The data:

- `bones`: a list of 1 to 64 bones, parents first. Each has a `name`
  (small letters, digits and `_`), a `head` and a `tail` (points in the
  axes of the sculpture) and, but for the first bone (the root), a
  `parent`: the name of a bone before it. A bone turns round its head;
- `bone_blend` (m, 0.001 to 10; half the mean length of the bones by
  default): each point follows the bone nearest to it (the distance to
  the line from its head to its tail), and each other bone less as it is
  farther, down to nothing at `bone_blend` more than the nearest. A
  wider blend gives a softer bend at a joint. The bones of a point are
  the bones of the edit that makes its surface: the bones with a part of
  their line inside the shape of that edit. So the wing of a bird
  follows the bones of the wing, and the body next to it does not. An
  edit with no bone inside it has all the bones (a long fin on a body
  bends with the body);
- `plan`: the name of a body plan (`fish`, `bird`, `biped` or `quadruped`). The bones must
  have the names of the bones of the plan ("Species and body plans"),
  and can have more. The left side of a body (`_l`) is at -x: x is to
  the right side. The plan gives its limbs, its joints, its ports (a port of
  the data with the same name replaces it), its animations (`swim`
  and `idle` of a fish, the y of the sculpture to the front) and its
  speeds (`swim_speed` in the list of the parts); `gait` gives its
  numbers (`period`, `stride`, `lift`). A bird has `walk`, `idle`,
  `peck` and `flap`, and `walk_speed`. A `biped` is a body on two legs
  with the names of the bones of a person of World (`pelvis`,
  `spine_01`, `neck_01`, `head`, and on each side `upperarm`,
  `lowerarm`, `hand`, `thigh`, `calf`, `foot`): a puppet, a robot, a
  person of a sculptor. It has `walk`, `run` and `idle`, with
  `walk_speed` and `run_speed`: the feet go in turn, each flat on the
  ground for its part of the step; the hips are as high as the legs let
  them; the arms come down from their rest (out to the sides or down)
  and swing against the legs. Its ports are `ground`, `head`, `grip_l`
  and `grip_r`. A `quadruped` is a body on four legs with the names of
  the bones of a four-legged animal of World (`pelvis`, `spine_01`,
  `neck_01`, `head`, and on each side `front_upper`, `front_lower`,
  `front_foot`, `hind_upper`, `hind_lower`, `hind_foot`). It has `walk`
  (one foot after the other: the left hind foot, the left front foot,
  the right hind foot, the right front foot), `trot` (the two feet of a
  diagonal at one time) and `idle`, with `walk_speed` and `trot_speed`.
  Make its legs with a small bend at rest, so each foot reaches the two
  ends of its path. Its ports are `ground`, `collar`, `back` and
  `mouth`;
- `clips`: at most 16 clips from keys. A clip has a `name`, a `length`
  (s, 0.1 to 60) and 1 to 64 `keys`; a key has its time `at` (s) and a
  `pose`: a bone to its turns from its rest in degrees (`flex` round the
  hinge of the bone, `spread` to the side, `twist` round its length).
  The pose between two keys is the mean by the time; before the first
  key and after the last, the pose of that key. The clip has 12 frames
  in a second.

The hinge of a bone is the x of the sculpture (the z, for a bone along
x), or the hinge of its plan. A port of the data is on the bone nearest
to it. The normals of a sculpture with bones are the normals of its
surface at each point: a hard edge of hard edits is not hard there.

A worm of two bones that lifts its head:

```json
{"name": "worm", "skill": {"sculpt": {
  "edits": [{"shape": "capsule", "size": [0.1, 0.02], "axis": [0, 1, 0], "color": "#b06a50"}],
  "bones": [
    {"name": "body", "head": [0, -0.1, 0], "tail": [0, 0, 0]},
    {"name": "neck", "parent": "body", "head": [0, 0, 0], "tail": [0, 0.1, 0]}
  ],
  "clips": [{"name": "look", "length": 2, "keys": [
    {"at": 0, "pose": {}},
    {"at": 1, "pose": {"neck": {"flex": 40}}},
    {"at": 2, "pose": {}}]}]
}}}
```

## A statue

A statue (`priv/blueprints/statue.json`, W13 of Vũng Tàu; the blueprint
`statue`, the skills of `World.Skills.Statue`) is a
figure of a person (`World.People.Human`, at the level `mid`) in a pose,
in a long robe, cast as one solid by `World.Cast`, on a round plinth and
a base. The kind is `statue`. The origin is on the ground at the center
of the base, and the figure looks to +y.

- **The figure.** The pose `arms_out` puts the hands straight out to
  the sides, `lift` degrees over the level; any other pose is a pose of
  a person. The figure is scaled so that its top (the top of the halo,
  when it has one) is `height` over its feet. With `span` (the hands, tip
  to tip) and `hand` (a hand from the wrist to the tip of the middle
  finger), the arms out to the sides become shorter or longer along x
  from the shoulders: a statue has the proportions of its sculptor. At
  mid a mitt goes round each hand (the fingers together).
- **The carved head and hands (near).** A face cannot be cast in cells of
  0.32 m. At near the head (with its eyes) and the open hands are carved
  from the full mesh of the person at near, in the same pose and at the
  same scale (the hands stretch out from the wrists to the span), and the
  triangles of their bones go out of the cast. The hair stays in the cast
  (plan 0004, D4).
- **The robe.** A column from the neck to the feet, wide sleeves along
  the bones of the arms, and two long panels at its sides. The triangles
  of the person that the robe covers go out of the cast.
- **The cast.** One closed shell of the role `stone_wash` (concrete
  with a render of washed stone) or `stone` (granite), on a grid of cells
  of 1/100 of the height at near and 1/56 at mid. Each triangle marks the
  cells round its points; a fill from the edge of the grid gives the
  outside, and the rest is the solid. Near the surface each cell has its
  signed distance: the distance to the plane of the nearest triangle
  that its foot falls in, or else the distance to the nearest point with
  the side of the sum of the normals near it. Surface nets give the mesh,
  after a repair of the field so that each edge is in two faces. A part
  thicker than one cell stays. The cast is steps that casters do at the
  same time: the marks and the distances of the bands of triangles from
  the feet up (the pours), in any order, with one result (the least
  distance wins, then the least index of the triangle and of its
  sample); one fill of the outside and one field; the mesh in slabs.
- **Hollow** (near only). A wall of `wall` m (at the least two cells), a
  spiral stair (the part `cau_thang`: `steps` treads, 12 to a turn, round
  an open well of `well` m with a rail at its edge, each tread from the
  well 0.1 m into the wall, from the plinth to the floor of the
  shoulders), the `windows`
  in the front of the robe with a grille, a balcony in the top of each
  arm, and the shaft of the stair down to the plinth. Mid and far are
  solid: the inside is closed to the player.
- **The halo.** A ring behind the head with the three arms of a cross,
  and `rays` metal rays (role `steel`) round its top half.
- **The base.** A block with round corners (`corner`), a band at its
  foot and at its top, a frame round a panel on each side, and on each
  side of `reliefs` a row of figures in relief (near only); the rail
  round its top (`lan_can`: a low wall at mid, rails and balusters at
  near), and the round plinth on it.
- **The far form.** The robe, the arms from hand to hand, the head, the
  halo ring and the base: at most 300 triangles (R9 of plan 0008).

The option `method` (`today` by default, or `1974`) is the method of
the site (plan 0006, `World.Method`): the same model, other days and
other stages (`docs/world.md`, "A job, from start to end").

The extras: `"sizes"` (each size of the order with its value, its unit
and its source; a size with no source has the source `"estimate (no
source)"`), `"weathering"` (0 to 1, the stains of the sea air, for the
shader of an app), `"site"` (a statue is cast fixed to its site: no check
of a stand), the ports (`light` at the corners of the base, `door` at its
back, and with `hollow` the `stair` and a `view` at each balcony), the
collision boxes (the base, the plinth, the robe, the arms, the head), and
the corners of the base for `World.Surface`. The receipt of an order of a
statue has the list `sizes`. The source `scale` is not the source of one
size: it says where the scale of the sizes comes from.

A model that the people build on a lot of a place with a terrain (a
statue on the hill of Núi Nhỏ, plan 0006) has its place in the Vũng Tàu
game in its extras: `"geo": {"frame": "vung_tau_game", "at": [X, height,
Z], "turn": deg}`. `at` is the game point of the origin of the model (X
to the east, Z to the south, in metres from Bãi Trước) and the height of
the ground there; `turn` is the turn of the model round the vertical,
from the north to the east (the front of a model is +y: with a turn of
0 it looks to the north). The game puts the model on its ground with no
other data.

The statue on Núi Nhỏ (`tuong_chua_kito_vua_cong_truong`) is the first
order: 27.5 m from the feet to the top of the halo, the hands 23.5 m
apart (18.4 m from cuff to cuff), the hands 2.6 m, 133 steps inside, a
base of 14.5 by 14.5 by 4 m with four reliefs. It is the model of the
site and of its time lapse (plan 0006). Its scale is not right: 18.4 m
is from fingertip to fingertip, so the model is about 28% too large.
The model `tuong_chua_kito_vua` has the true sizes: it is a model in
parts (see "A model in parts").

The people make a statue as on a site, one node of the drawing each:

| Node | Skill | Trade | What it makes |
|---|---|---|---|
| `be` | `base` | mason | The base and the plinth (the root). |
| `figure` | `figure` | sculptor | The posed and scaled person: data only. |
| `robe` | `robe` | sculptor | The robe and the mitts (at mid): data only. |
| `survey` | `cast_survey` | surveyor | The grid of the cast: data only. |
| `form_1` to `form_8` | `formwork` | carpenter | The forms of a band of the cast, from the feet up, all at the same time. |
| `outside` | `cast_outside` | caster | The outside of the cast. |
| `pour_1` to `pour_8` | `pour` | caster | The pour of a band, all at the same time, in any order. |
| `field` | `cast_field` | caster | The field of the cast, with the walls and the openings of a hollow statue. |
| `slab_1` to `slab_8` | `shell_slab` | finisher | The surface of a slab of the shell, all at the same time. |
| `shell` | `shell` | caster | The shell from its slabs (or the far form): data only. |
| `grille` | `grille` | smith | The grilles of the windows: data only. |
| `halo` | `halo` | smith | The halo and its rays: data only. |
| `carve` | `carve` | sculptor | The carved head and hands, at near: data only. |
| NAME | `set` | sculptor | The part of the statue: the shell, the grilles, the halo and the carved head and hands on the plinth. |
| `cau_thang` | `stair` | mason | The spiral stair, in the cells of the cast. |
| `lan_can` | `rail` | mason | The rail round the top of the base. |
| `site` | `site` | surveyor | The ports, the collision boxes and the corners of the base, into the extras. |

The cast is many tasks: the forms and the pours of its bands from the
feet up (each band with about the same work), and the slabs of its
surface. Any order of the pours gives one field (`World.Cast`).

## A tower

A tower (`priv/blueprints/tower.json`, W13 of Vũng Tàu; the blueprint
`tower`, the skills of `World.Skills.Towers`: `tower_body` of a mason,
`lantern` of a smith, `tower` of a mason that sets them as one part,
`spiral_stair` of a mason, and `tower_site` of a surveyor) is a
lighthouse of masonry on a round platform. The kind is `tower`; the
origin is on the ground at the center of the platform. The tower only: a
house next to it is a model of its own (`lot_house`), and the game puts
the two models together.

- **The body.** A round body (`body` m across at its foot, `top` at the
  cornice), a ledge round its foot, bands round it, and `pilasters` that
  stand out to `across` m and flare out to `foot` m over the lowest
  `flare` m. The ledge, the bands and the flare are over the platform;
  the other heights are over the ground.
- **The top.** A cove from the pilasters out to the gallery
  (`gallery_width`), the floor of the gallery at `gallery` m with a rail
  of posts and two rails (at mid a low wall), the drum with its door, the
  lantern of `panes` panes in frames with a lens in it, the dome to
  `height` m, a ball, and a lightning rod to `rod` m.
- **Hollow** (near only). The wall of `wall` m with the door through it,
  and a spiral stair (`cau_thang`: a column and `steps` treads, 10 to a
  turn) from the platform to the floor of the gallery.
- **The far form.** The body, the cove and the gallery, the drum, the
  lantern and the dome: at most 300 triangles.

The extras: `"sizes"` (as a statue, `World.Sizes`), `"light"` (its
color, flashes, period in s and range in nm, for the app), `"site"`, the
ports (`light` in the lantern, `door` at the foot, `view` on the
gallery), the collision boxes (the platform, the foot, the body, the
gallery, the top) and the corners for `World.Surface`.

The lighthouse of Vũng Tàu (`hai_dang_vung_tau`) is the first order:
18 m from the ground to the top of the dome, a round body of 3.2 m, four
pilasters, 55 steps. Most of its sizes are measured on a photo (±10%) and say
so in the receipt.

## A van that the people build

A van of the line (`priv/blueprints/van_line.json`, the skills of
`World.Skills.Van`; plan 0002, D5) is built as on the line of its maker
(`World.Vehicles.Van`), by the people of each trade at the same time. The
kind is `vehicle`; the origin is on the ground at the center of the van,
the front to +y. The options are those of the blueprint `van`; the skill
`van_order` checks them. The `model` can be the data of a model in the
format of `priv/data/vans.json`, with the data of its make in `make` (its
traces, its hull, its front, its openings, its seats, its sources): a van
of a project, with no change of World. Its keys are checked, and its
data must make a hull.

| Node | Skill | Trade | What it makes |
|---|---|---|---|
| `order` | `van_order` | engineer | The order of the line: the model, its sizes, its doors, its windows, its rows, the items of DIY. Data only; the extras `place` move the model to its center. |
| `body` | `van_body` | sheet_metal_worker | The body in white, with its openings at near: the root. |
| `inside` | `van_inside` | trimmer | The floors, the wells of the wheels and the pillar (at near). |
| `closure_G` | `van_closure` | fitter | The hood, or one door on its hinges or its rail. |
| `trim_G` | `van_trim` | trimmer | The black plastic, the lamps, the grille, and at near the small parts and the cab. |
| `glass` | `van_glass` | glazier | The windshield and the windows of the body. |
| `seats` | `van_seats` | upholsterer | The seats on their mounts (at near). |
| `chassis_G` | `van_chassis` | mechanic | The engine bay, the drive, or the corner of one wheel on its knuckle. |
| `upfit` | `van_upfit` | electrician | The items on the roof; none when the order has none. |

Each group is a small assembly on a mark (a part with no mesh, with the
ports of the body at the origin of the van), so each part is where the
line puts it. The van of the line has the same triangles, joints and
size as the van of the blueprint `van` at each level. The extras
`place` (a move of the whole model) and `sources` (more sources of the
model) of a node go to the model, not into its extras.

## The vehicles that the people build

A vehicle of the people (plan 0002, D5) is a blueprint in data made of
the skills of the vehicle trades only (`docs/skills.md`, "The vehicle
trades"): no skill names a model. A part with a spec sheet takes its
numbers (a wheel its tire code, a bicycle frame its geometry, a spring
its coil, a fastener its thread); a free shape from the photos is shape
data (the shapes of "A drawing"). The joints are in the drawing, and the
extras `place` of the drawing move the model to its center. The kind is
`vehicle`; the origin is on the ground at the center, the front to +y.

| Blueprint | Its nodes | The model of the catalog with the same triangles, joints and size |
|---|---|---|
| `bicycle.json` | the frame and the fork from the geometry sheet, two wheels, the crankset, the rack, the kickstand | `touring_bicycle` |
| `scooter.json` | the frame, the panels, the lamps, the seat, the fork, the bars, the grips, the levers, the mirrors, two cast wheels, the axle bolt and nuts, the engine with its swing arm, the shock spring, the center stand (the joint `stand`), the side stand at the left (the joint `side_stand`, 0 to 80 degrees) | `honda_vision_110` |
| `car.json` | the body on lofts with the arches of its wheels, the glass, the trim, the lamps, and at each corner a knuckle (it steers at the front) with its wheel | `chevy_bolt_ev` |
| `motorcycle.json` | the cradle frame, the engine, the tank, the seat, the rear fender, the rack, the lamps, the fork, the cockpit, two wheels with wire spokes, the axle bolt and nut, the swing arm, the monoshock spring, the side stand | `royal_enfield_himalayan` |

A part that is small at a level (a brake lever) is a node of its own, so
that the levels leave it out as they do in the model of the catalog.

## The materials

A material is a role, not a color:

`paint` (the color of the thing), `trim` (black plastic and rubber
strips), `glass`, `glass_dark`, `tire`, `rim`, `chrome`, `metal`,
`steel`, `aluminum`, `light_front`, `light_back`, `seat`, `plastic`,
`wood`, `fabric`, `skin`, `hair`, `cloth`, `white`, `dark`, `black`,
`gray`, `rubber`, `copper`, `stainless`, `screen`, `blue`, `orange`,
`red`, `plywood`, `solar_cell`, `porcelain`, `glass_amber`,
`terracotta`, `eps` (expanded polystyrene, the core of a door),
`bamboo`, `leaf` and `bark` (a plant), `plaster`, `asphalt` and
`ground` (a street). The `paint` of the palette is a neutral gray: a
model gives its own color of paint. A person
has more roles with their textures: `eyes`, `eyebrows`, `eyelashes`,
`clothes_NAME`, `color_NAME` (an asset at mid and far: the colors of
its swatch at the points, or one color), `hole` (the dark inside of the mouth at mid and far),
and with `speech` or `expressions` `teeth` and `tongue`.

The mass (`World.Mass`): a mesh has the density of its role, or of its
`matter`, or a number (a density of its own: the laminate of a mold
shell, `World.Materials.Laminate`); a skin has its area times its
thickness. A part that a shop buys (an engine, a battery) has its mass in
its params (`mass`, kg, from its data sheet). A part with no meshes has
a mass of 0.

The standards (`priv/standards/*.json`, `World.Standards`): each file
has its tables; each table has its `source`, its `unit` (`mm` or `in`),
the names of its `fields` and its `sizes` (a name to its numbers, in
the order of the fields). A new file or a new size compiles World
again.

`priv/palette.json` gives each role a color, a roughness and a
metalness. Glass also has an alpha (0.35 for `glass`, 0.85 for
`glass_dark`): its glTF material has the alpha mode `BLEND`. An app can give its own palette (the woodblock tones of Tre),
and it can change the `paint` of a model (the color of the car of a
person). In a `.wings` file, the name of a material is its role.

## A person

A person (`World.People.Human.person/2`) is a `World.Figure`: a set of nodes
that is ready, from the data of MakeHuman (`priv/makehuman/`). An
assembly holds a figure as a part, at one of its two ports:

- `ground`: on the ground, between the feet, with z up;
- `hips`: at the head of the bone `pelvis`, with z up (the seat of a
  rider).

A person has an age from 1 to 90 years (`age`; the blueprint `person`).
MakeHuman has the shape of a baby (1 year), a child (10), a young adult
(25) and an old one (90). A person under 25 has the parts of two of them
that give the median height of its age and gender in the growth charts
of the CDC (2000), within 2 cm: a girl of 7 is about 1.22 m high, a boy
of 12 is about 1.49 m high. The head of a child is larger than the head
of the shapes of MakeHuman: its scale (the node of the bone `head`)
gives the head height of a real child of that age (Snyder and others,
1977), and the height of the body is less by the same part, so the
person keeps its height. The face of a child under 15 has more of the
shapes of a young face (round cheeks, large eyes, a small nose and
chin), most at 5 years and less to 15. A child has a flat chest: the
shapes of MakeHuman give a child a small bust, so the points of the
breasts go to a smooth membrane over them, all the way at 11 years or
less and none at 16. A boy under 13 has the skin of a girl of the same
tone (no shadow of a beard). A hat (the port `crown`, or a part of
`wear` that does not fit the head) has the size of the real head, so it
sits at the brow of a child and not over its eyes. The skeleton, the
hair and the clothes are the same as an adult.

The GLB of a person has:

- a root node, then a node for each of the 53 bones of the skeleton
  `game_engine` (parents first), with the frames of the pose;
- one mesh node with a skin. It is a root node of the scene: glTF does
  not use the frame of a skinned mesh, and the bones place it;
- 4 joints and 4 weights for each point, with the sum 1;
- textures in the GLB (the skin, the eyes, the hair, the clothes). The
  hair has the alpha mode `MASK`, and at near a second pass of the same
  hair (`hair_edge`) has the alpha mode `BLEND`: it adds the soft ends of
  the strands at the edge of the hair. The eyebrows and the eyelashes
  have the alpha mode `BLEND` (with a cut at 0.5 only black specks of
  their soft strands stay). The eyes are dark brown by default
  (`darkbrown`: the iris of `brown` of MakeHuman, red-brown, made dark
  brown by `scripts/makehuman.py`);
- a skin that is not like plastic (`World.People.Skin`): roughness
  0.55, less reflection (`KHR_materials_specular`, 0.5), a red glow at
  the edges, where light goes into the skin and comes out
  (`KHR_materials_sheen`), and at near the pores: a normal texture of
  128 pixels that World makes, 60 times in one unit of UV, at the scale
  0.3. At near each point of the skin has a color: white, or in a
  crease (the corners of the eyes, the sides of the nose, the lips) a
  darker and warmer color, as in a soft shadow (at most 25% darker in
  green). The values are a guess, from renders;
- the face at rest (the option `face`): `relaxed` by default (the
  eyelids 0.25 closed and a hint of a smile: the face shapes
  `eyeBlink…` 0.25 and `mouthSmile…` 0.15), `neutral` (the face of
  MakeHuman), or the map of an application of the face shapes of ARKit
  (below) to their weights. The face at rest is in the points of the
  mesh; a morph target of a shape of it moves only the rest of the way,
  so the weight 1 is the full shape;
- with the option `blink` (true by default): the morph targets
  `eyeBlinkLeft` and `eyeBlinkRight` (the eyelashes move with the
  eyelids), and the animation `blink`: a loop of 4 s with one blink at
  its start (the eyelids close in 0.07 s, stay closed 0.05 s, and open
  in 0.15 s), as the weights of the targets. An app plays it in a loop,
  or at times of its own;
- the animations by name: the walks (`World.People.Gait`, plan 0021)
  `walk` (about 1.2 m/s for a man of the rules, slower for shorter legs)
  and `stroll` (about 0.8 m/s), each one cycle of two steps in a loop,
  in place (the root does not go forward: a project moves the person at
  the speed of the clip, or plays the clip faster or slower by the ratio
  of the speeds), and `idle`, a loop of 6 s to stand in; `wave` and
  `point`: 2.6 s, to play once, from the pose "stand" back to it. In a
  walk the middles of the heels are 6 cm to 13 cm apart and the feet
  point 5° to 10° out; the line from the shoulder to the hand swings to
  about 20° to the front and 13° to the back (less in a stroll and for an
  old person), the hands hang relaxed (the fingers half bent and
  together, the palms to the thighs), and the line from the pelvis to
  the head leans at most 4° to the front (3° in a stroll). In `idle` the
  heels are 12 cm to 20 cm apart, with the arms, the hands and the trunk
  as in a walk. The
  channels of a clip are the bones that move in it, with 24 keys each
  second in a walk and 12 in `idle`. A walk has its numbers in the `extras` of its
  animation (and in `animations` of `NAME.parts.json`): `speed` (m/s),
  `stride` (the length of two steps, m), `cadence` (steps each minute),
  and `contacts`: for each foot (`l`, `r`) the times in the cycle (s)
  of the contact of its heel (`heel`) and of its toe-off (`toe_off`).
  The age and the seed of the person (`seed`; by default from the
  numbers of its body) change the step, the cadence, the swing of the
  arms and the bend of the back a little;
- with the option `expressions`: at near the teeth and the tongue (as
  with `speech`), and 30 face shapes of the standard of Apple ARKit as
  morph targets of the skin, the teeth, the tongue, the eyebrows and
  the eyelashes (`eyeBlinkLeft`, `eyeBlinkRight`, `eyeSquint…`,
  `eyeWide…`, `browDown…`, `browOuterUp…`, `browInnerUp`,
  `cheekSquint…`, `noseSneer…`, `jawOpen`, `mouthFunnel`, `mouthPucker`,
  `mouthSmile…`, `mouthFrown…`, `mouthStretch…`, `mouthDimple…`,
  `mouthPress…`, `mouthUpperUp…`; `World.People.Face`): mixes of the
  units of the face of MakeHuman (the eyes, the brows, the nose and the
  mouth), a unit of the mouth on one side for a shape of one side. The
  left is the left of the person (-x). The eyebrows and the eyelashes
  move by their fit: a blink closes the eyelashes. With `speech` too, the
  meshes have the visemes, then the shapes;
- with the option `speech`: at near the teeth with the gums and the
  tongue (the assets `teeth_base` and `tongue01` of MakeHuman, the
  materials `teeth` and `tongue`, with their textures; they fit to the
  helper meshes of the mouth of the base mesh, as the clothes fit to the
  body), and the 15 visemes of the standard of Meta as morph targets of the
  skin, the teeth and the tongue (`viseme_sil`, `viseme_PP`,
  `viseme_FF`, `viseme_TH`, `viseme_DD`, `viseme_kk`, `viseme_CH`,
  `viseme_SS`, `viseme_nn`, `viseme_RR`, `viseme_aa`, `viseme_E`,
  `viseme_I`, `viseme_O`, `viseme_U`, in `extras.targetNames`; the
  weights are 0, and `viseme_sil` moves nothing; the move of a point of
  the teeth is the mix of the moves of the points of the body that it
  fits to). The units of MakeHuman do not move the tongue: it moves
  with the lower teeth (1.4 times their move at the tip, 1 time at the
  back, so it lies low in an open mouth). The upper teeth go down 0.25
  of the drop of the lower teeth, so 2 to 4 mm of them show under the
  upper lip when the mouth opens, as in a real mouth. The colors of the
  points of the teeth and the tongue are a shadow: 1 at the front, 0.3
  at the back. The teeth are ivory (the color factor `[232, 224,
  208]`). Each viseme is a mix
  of the units of the expressions of the mouth of MakeHuman
  (`priv/makehuman/expressions.bin.gz`, `World.People.Face`), each unit
  a mix of its targets for the origins of the person. An app that has
  the visemes of a voice (from a tool of lip sync) sets their weights;
- with the options `speech` and `talk` (a list of cues `{viseme, start,
  stop}` in seconds, as a voice service gives them): the animation
  `talk`, the weights of the visemes for those cues
  (`World.People.Face.talk/2`). Each viseme has the weight 1 at the
  middle of its cue and 0 at the middles of the cues before and after
  it, so the mouth goes from one viseme to the next with no stop; the
  mouth is closed 0.1 s before the first cue, 0.1 s after the last, and
  in a gap of more than 0.1 s. The animations `blink` and `talk` both
  set all the weights of the mesh: an app plays one of them at a time,
  or sets the weights itself.

### The skeleton and the poses

`World.People.Skeleton` turns the joints of the skeleton. Each bone has
its own axes, from the roll of the rig: y goes from its head to its
tail, x is the hinge of its joint (z for the thumb). The bones of the
right side are the mirrors of the bones of the left side. A pose is a
map:

| Key | Value | What it does |
|---|---|---|
| a bone | a list of turns, in order | `{:flex, deg}` bends the joint around its hinge, `{:spread, deg}` turns it to the side, `{:twist, deg}` turns it around the bone. `{{x, y, z}, deg}` turns it around an axis of World of the person at rest (the old form: the poses "sit", "ride" and "drive" use it). |
| `{:aim, :l}`, `{:aim, :r}` | `%{to: dir, pole: dir, end: :wrist}` | The shoulder turns so that the wrist (or the elbow, `end: :elbow`) is in the direction `to`, and the elbow (or the wrist) goes to the side of `pole`. The collarbone lifts a little with an arm over the horizon. |
| `:look` | a direction | The neck (two parts of five) and the head turn so that the face looks there. |
| `{:hand, :l}`, `{:hand, :r}` | `"relaxed"`, `"open"`, `"fist"`, `"point"`, `"thumbs_up"` | The shape of the hand (`World.People.Pose`). |
| `:spine` | `[flex: deg, spread: deg, twist: deg]` | A bend to the front, a bend to the right side, a turn to the left side: a third on each bone of the spine. |
| `:hips` | `%{at: move, turn: [flex:, spread:, twist:]}` | The hips (and all the body) move and turn. The feet stay on the ground. |
| `{:reach, :l}`, `{:reach, :r}` | `%{by: move}` (from the shoulder at rest) or `%{at: point}`, and `pole` | The wrist goes to the point; the elbow bends as much as it must, to the side of `pole` (down and back by default). The other turns of the forearm stay (a twist turns the palm: +70 down, -60 to the other hand). |
| `{:foot, :l}`, `{:foot, :r}` | `%{by: move}` (from the ankle at rest) or `%{at: point}`, and `pole`, `flat` (true), `toe` (degrees out) | The ankle goes to the point, the knee to the side of `pole` (the front by default), and a flat foot keeps its sole level. `:free`: no target. |

The arm (`reach`) and the leg (`foot`) are chains of two bones: the law
of cosines gives the bend of the middle joint, a few steps of Newton
correct the small angle out of the plane of the hinge, then the first
bone turns to the target and around the line to the pole.

### The routines

A routine (`World.People.Pose.routine/1`) is a list of poses at their
times, in a loop. Each bone moves on the shortest arc from one pose to
the next, with a smooth start and stop. During each move the feet stay
on their targets; a foot that goes to a new place lifts on an arc (at
most 12 cm). The hips move: the animation has a channel of translation
for the bone `pelvis`. An option `delay` starts a person late, and
`mirror` makes the routine of a leader who faces the group.

The feet of the three routines of exercise stay on the ground as in a
walk (plan 0021, D6): when the two feet go to new places, one foot comes
down before the other lifts; a foot moves over the ground and turns only
while it is up; the hips go down as far as each leg must reach its foot.
In a jump (the jumping jacks) the hips go up 8 cm and the two feet leave
the ground together and land at their new places (`Pose.air/1` gives the
times in the air). The extras of the animation give the beats: `beats`
(the times of the poses in the loop, s) and, when the poses are evenly
apart, `bpm` (120 for aerobics). The beats are those of the routine, for
each person of a group, so that a project can put a group on one beat.

| Routine | Length | What it shows |
|---|---|---|
| `tai_chi` | 16 s | The opening: the arms rise with the palms down and sink on bent knees; "wave hands like clouds" to the left and to the right, with the weight from one leg to the other and the waist turning. |
| `yoga` | 24 s | Mountain with the palms together at the chest, the arms up, a forward fold, the tree on the left leg (the right foot at the left knee, the hands together over the head), warrior II to the left. |
| `aerobics` | 8 s | At 120 beats a minute: a march with the knees up and the arms pumping, jumping jacks (four jumps), steps to the side into a low lunge with a punch (the chest turns from the punch), knee lifts with a clap (the head looks at the knee and at the hands). |
| `carry`, `set_panel`, `pour`, `trowel`, `hammer`, `climb`, `guide` | 2 s each | The work of the trades of a site (plan 0006, D10): a load at the chest, a panel set up high, a pour from a bucket, the strokes of a trowel, the blows of a hammer, a climb of a scaffold, a load of a crane guided with an arm up. Two poses each, in a loop. |


The flex of a hinge (the elbow, the wrist, the knee, the joints of the
fingers and the two last joints of the thumb) is the angle from
straight, in the plane of the hinge, in its limits:

| Hinge | Limits (degrees) | At rest |
|---|---|---|
| Elbow (`lowerarm`) | 0 to 150 | 46 |
| Wrist (`hand`) | -70 to 80 | 13 |
| Knee (`calf`) | 0 to 150 | 6 |
| Finger, first joint (`index_01` and the others) | -15 to 90 | 10 to 17 |
| Finger, second joint | 0 to 110 | about 12 |
| Finger, last joint | 0 to 80 | about 8 |
| Thumb, second joint | -20 to 60 | 21 |
| Thumb, last joint | -10 to 80 | 5 |

### The ports and the props of a person

A person has these ports:

| Port | On | Where | `axis` | `up` |
|---|---|---|---|---|
| `ground` | (at rest) | On the ground, between the feet. | Up | To the front |
| `hips` | (at rest) | At the head of the bone `pelvis`. | Up | To the front |
| `grip_l`, `grip_r` | `hand_l`, `hand_r` | In the palm, where a closed hand holds a handle. | Along the handle, to the side of the thumb | Out of the palm |
| `crown` | `head` | On the top of the head. | Up | To the front |
| `back` | `spine_03` | On the back, between the shoulder blades. | To the back | Up |
| `sole_l`, `sole_r` | `foot_l`, `foot_r` | On the ground under the middle of the foot. | Down | To the toes |

A prop (`World.People.Props`) is a part with a port of the same name
with no side (`grip` for `grip_r`): `World.Figure.hold/4` puts it on a
port of the figure, and the option `hold` of `Human.person/2` gives a
list of them. A hand that holds a prop closes on it (the shape `grip`),
in the pose and in each animation. The props now:

| Prop | Port | The thing |
|---|---|---|
| `fan` | `grip` | An open tai chi fan: ribs of bamboo of about 33 cm, a leaf of red silk, open to 160 degrees. |
| `bottle` | `grip` | A bottle of water of 500 ml (65 by 205 mm), held at its side. |
| `non_la` | `crown` | A nón lá: a cone of palm leaves of about 41 cm across and 19 cm high. |
| `hard_hat` | `crown` | A hard hat of EN 397, about 30 by 22 cm. |
| `bucket` | `grip` | A bucket of a site of 10 L. |
| `trowel` | `grip` | A trowel of a mason, a blade of 28 by 12 cm. |
| `hammer` | `grip` | A hammer of a site, a handle of 33 cm. |

A node of an assembly can also connect to a port on a bone (`at:
"grip_r"`): it goes in the node of the bone too.

**The parts from edits** (`World.People.Parts`;
`docs/plans/0017-people-with-parts-from-edits.md`) are sculptures of
the catalog that a person wears on its port `crown`: the option `wear`
of `Human.person/2` is a list of their names, or of `{name, opts}`. The
body, the face and the skeleton stay those of MakeHuman.

| Part | The thing | Its size |
|---|---|---|
| `non_la_edits` | A nón lá: a cone of 40 blades of palm (the surface `palm`) on 15 rings of bamboo, 41 cm across, with the ring for the head and a strap. | One size |
| `mu_bao_hiem_edits` | The half helmet of a rider: a shell with a peak, a liner of foam with a pad of cloth, a band of rubber, straps with a buckle. Its shell is 3.8 cm over the top of the head: hair is under it. | The size of the head |
| `toc_ngan_edits`, `toc_bui_edits`, `toc_dai_edits` | Hair: short, in a bun, long (behind the neck and on the back, to the shoulder blades). A mass with the surface `hair` and with `strands` ("The strands of a sculpture"): single strands at its outline, a thin line of hair on the brow, at the ears and at the neck. | The size of the head |

- Each part is a drawing of the kind `prop` with one sculpture, and its
  port `crown` is at the top of the head (0 of its axes; z up, y to
  the front).
- A part of the size of the head is drawn on the head of the woman of
  the catalog (16.4 cm wide with the ears, 18.8 cm long with the nose).
  On a person, it grows from its port by the mean of the two ratios of
  the head of that person, and by the option `head`.
- Each part has a role of its own (`part_09` to `part_11`), so a
  person can wear a hat on hair, each with its image. The image of the
  hair is light: the option `color` of a part (`[r, g, b]`) is the
  color of its role, and so the color of the hair.
- With a mass of hair, give `hair: nil` (no hair of MakeHuman).
- Long hair is one piece on the bone of the head: it does not bend on
  the shoulders.

### The joints of a person in an order

An order gives the values of the joints of a person in `"joints"`
(`World.People.Joints`). Each joint of a limb has a side: `_l` or `_r`.
The two sides are mirrors: a value has the same meaning on the two
sides. A ball has three values, `NAME.flex`, `NAME.spread` and
`NAME.twist`. A person in a scene (a traveler, a group) has the path of
its node in front: `traveler/elbow_r`, `p3/knee_l`. The receipt lists
the names of all the joints of the model.

| Joint | Kind | Value | Limits (degrees) |
|---|---|---|---|
| `elbow_l`, `elbow_r` | hinge | The angle from straight. | 0 to 150 |
| `wrist_l`, `wrist_r` | hinge | The angle from straight; more bends the palm in. | -70 to 80 |
| `knee_l`, `knee_r` | hinge | The angle from straight. | 0 to 150 |
| `ankle_l`, `ankle_r` | hinge | From the rest; more points the toes down. | -20 to 50 |
| `thumb_l`, `index_l`, `middle_l`, `ring_l`, `pinky_l` (and `_r`) | hinge | The curl: the three joints of the finger together (1, 1.1 and 0.8 of the value; 0.6 and 0.8 on the two last joints of the thumb). | 0 to 90 |
| `shoulder_l`, `shoulder_r` | ball | `flex` to the front, `spread` out to the side, `twist` around the arm. | flex -60 to 180, spread -45 to 135, twist -90 to 90 |
| `hip_l`, `hip_r` | ball | `flex` to the front, `spread` out to the side, `twist` around the leg. | flex -30 to 120, spread -20 to 45, twist -45 to 45 |
| `neck` | ball | `flex` to the front, `spread` to the right side, `twist` to the left side. | flex -50 to 60, spread -45 to 45, twist -70 to 70 |
| `spine` | ball | The same as the neck, a third on each bone of the spine. | flex -30 to 80, spread -35 to 35, twist -40 to 40 |

The value of a hinge replaces the flex of the pose. The values of a
ball turn the joint in the axes of the body, before the turns of the
pose. An arm with `aim` or `reach`, and a leg with a foot on a point,
ignore the joints that the inverse kinematics sets. The limits of the
balls are the normal ranges of motion of the AAOS tables (American
Academy of Orthopaedic Surgeons, "Joint Motion: Method of Measuring and
Recording", 1965), from the A pose of the skeleton at rest.

```json
{
  "blueprint": "person",
  "options": {"pose": "stand"},
  "joints": {"elbow_r": 120, "shoulder_r.spread": 80, "index_r": 0, "middle_r": 90}
}
```

### The limbs

A limb (`World.Limb`) is a named chain of bones, and the way to put its
end at a point (inverse kinematics). Its end is the tail of its last
bone. A pose puts the end of a limb at a point with `{:limb, name} =>
%{at: point}`, and an order with `"targets"`.

| Limb | Bones | End | Solver |
|---|---|---|---|
| `arm_l`, `arm_r` | the upper arm, the forearm | The wrist. The elbow goes down and back. | Two bones: exact. |
| `leg_l`, `leg_r` | the thigh, the calf | The ankle. The knee goes to the front. | Two bones: exact. |
| `spine` | `spine_01` to `spine_03` | The base of the neck. | A chain. |
| `thumb_l`, `index_l`, `middle_l`, `ring_l`, `pinky_l` (and `_r`) | the three bones of the finger | The tip of the finger. | A chain. |

Two bones: the hinge bends as much as it must (the law of cosines), the
first bone turns to the point, and the hinge goes to the side of the
pole. A chain: each bone turns in turn, from the end to the root, so
that the end goes to the point (cyclic coordinate descent, 48 times); it
stops a few millimeters from a point that it can reach, and as near as
it can to a point out of its reach. A chain has no limits yet.

```json
{
  "blueprint": "person",
  "targets": {"arm_r": [0.3, 0.4, 1.3], "index_r": [0.32, 0.45, 1.28]}
}
```

The points are in meters, in the axes of the figure (x to the right
side, y to the front, z up, the ground at z = 0). A person in a scene has
the path of its node in front: `traveler/arm_r`.

A straight elbow keeps its small angle out of the plane of the hinge
(about 4 degrees), as a real arm. `spread` and `twist` have the same
meaning on the two sides, so `Pose.mirror/1` makes the pose of the other
side. The directions are in the axes of World of the person at rest (x
to the right side, y to the front, z up).

The shape of a body comes from the sliders of MakeHuman (234 sliders in
23 groups, the file `targets/target.json` of MPFB, in
`priv/makehuman/sliders.json`; `World.People.Data.sliders/0`):

- `shape`: a map of the name of a slider to a value from -1 to 1 (0 is
  the shape of MakeHuman; -1 is its target "decr" at the full weight, 1
  its target "incr"). A slider of the left and the right moves the two
  sides. A slider with one target (the shapes of the head) goes from 0
  to 1.
- Short names, 0 to 1 (0.5 is the shape of MakeHuman):
  `World.People.Human.shapes/0`. `bust` and `firmness` are the cup and
  the firmness of the breasts of a woman, with a target of MakeHuman for
  each age, muscle and weight. `waist`, `hips`, `buttocks`, `stomach`,
  `torso`, `shoulders`, `arms`, `legs` and `neck` move sliders of the
  list; a slider in `shape` wins over its short name.

The clothes fit to a body with no nipples: the two targets of MakeHuman
that make the nipples small (`breast/nipple-point-decr`,
`breast/nipple-size-decr`), at twice the full weight, then 60 steps
that smooth the breasts and do not make them smaller (Taubin). So no
point shows through a top, and the bust stays round. The body at near
stays as MakeHuman makes it. The body at mid and far, and the kit, have
these points, because there the clothes are the colors of the body.
Each step is linear, so the kit smooths each of its targets the same
way.

The garments of World (`World.Sewing`) have three more fields in their
entries: `layer` (0 next to the skin, 1 pants, 2 a top, 3 a jacket; the
other clothes are on layer 1), `shape` (a list of `[target, weight]`: the
body and all the clothes take that shape when the item is worn; the cups
of `world_bra` lift the bust and make it round) and `drape` (the points
of the mesh that span the dips of the body, and the steps of the span of
the fabric; or null). The swim trunks (`world_swim_trunks`) are of a thin
polyester, with an elastic band in small folds (`gather` of a piece), a
cord at the front, and loose legs to the middle of the thigh (`loose`:
the ease goes from the hip to the hem along a line, at each hem). The drape runs when the item fits a body: each of
its points moves out along its offset to the mean of its neighbors, and
never nearer to the body than at the fit.

The levels: near is the full body with the clothes and the hair; mid is
a body of about 1,600 faces with the hair (with each face on the
breasts cut in sixteen, on the surface of the body: about 1,900 faces);
far is a body of 730 faces: a person at far is about 1,600 triangles.
At mid and far, the clothes keep their form. The body wears the form of
the clothes that are close to it: each point of the body under an item
moves out to the item (the outermost item, where it is less than 2.5 cm
out). The loose part of an item (its faces with each point 2.5 cm or
more out of its place on the body: a tunic, the panels of an áo dài, the
legs of wide pants under the knee, a hood up or down, shoes) is a mesh
of its own: the fitted mesh made smaller (`World.Simplify`, with half as
many triangles for each square meter as the body, the points of a hem
pinned, each point that stays at its place), in the color of the item
and seen from its two sides. The faces of the body under it go. A
person in a tunic is as deep at the hips at mid and far as at near.
At mid and far, the faces under clothes have the colors of the
clothes: an item of MakeHuman with a texture of many colors (blue
overalls over a white shirt) gives each point the color of the swatch of
its texture (`NAME.swatch.png`, 64 by 64 texels, `scripts/swatches.py`)
at the place of the item over that point (with a color in the order:
the color of the order with the light of the swatch, below), and its
material is white; a garment of World is of
one fabric, and its material has its color. The ground is under the
lowest point that shows at near (a heel of the body under the sole of a
shoe does not count). Each point of the sole of a foot goes to the
ground of the shoes, and no point goes under the ground: a person
stands on z = 0 at each level, within 2 mm. At far the scalp
has the color of the hair, and the hair has its form in 80 triangles at
the most (the points of its mesh in one cell of a grid become the point
of the cell farthest out, and they stretch to the box of the whole
hair), so a person is as high as at near (within 0.5 %) and
long hair is long. The eyes at far have 24 triangles. A face under
two items has the color of the item on the outer layer, then of the
item that covers the most of its points; with the same count, the item
first in `clothes`: put a jacket before the shirt under it. An item that fits to a helper of the base mesh (the
tights or the skirt) covers the points of the body under the helper. The low-poly
bodies have the low-poly eyes of MakeHuman (`eyes`, with the texture of
the eyes), the eyebrows at mid, and a dark fan (`hole`) closes the hole of the mouth, from its
edge to a point 2 cm behind its middle. The eyes at near have no cornea:
MakeHuman draws it clear, and on the texture it is a black disk. With `speech` or
`expressions`, the body at mid and far has the same morph targets as at
near: the move of a point is the mix of the moves of the points of the
base mesh that it fits to (no teeth, no tongue; the fans move with the
edges of the holes).

The colors of a person (`hair_color`, `clothes_colors`):

- The texture of a hair is gray, with a mean of 200 (of 255). The
  factor of its material is the color of the hair: the color of the
  order, or the mean color of the texture before it became gray. A color
  lighter than 200 in a channel stays at 200 in that channel.
- The color of an item of the clothes in the order is the main color of
  the item at each level (plan 0022, D5). The texture of an item of
  MakeHuman gives only the light of the color (a seam, a stripe, the
  shadow of a fold), not its hues: at a point, the color of the order in
  linear light times the luminance of the texture there over the median
  luminance of the texture at the UVs of the item, at 0.85 to 1.2 of it,
  and at most 1 in each channel.
  - At mid and far, each point of the item has that color, from the
    swatch.
  - At near, the item has its light map in place of its texture
    (`NAME.light.png`, gray, `scripts/lights.py`): the light of the
    texture as above, over 1.2, so its median is 235 (of 255). The factor
    of its material is the color of the order over 235, at most 255 in
    each channel, as for a hair (`tint_base` is 235).
  - An item with no color in the order keeps the colors of its texture
    (at near, its texture; at mid and far, its swatch).
  - A garment of World is of one fabric: at mid and far its material has
    the color of the order; at near the factor of its material is the
    color of the order over the mean color of its texture, at most 1.
- The check of D5 (`World.People.Colors`, and its test of each garment
  at each level): the median of the colors of an item (at its points, or
  of its texture at the UVs of its points) has a brightness (the relative
  luminance, ITU-R BT.709, in linear light) of 80 % to 125 % of the
  brightness of the color of the order, and the hue of the order within
  15° (HSV) when the saturation of the order is 0.2 or more. Run
  `mix test test/world/people/colors_garments_test.exs`.

The options of each item of the clothes (`clothes_options`, a list in
the order of `clothes`, as `clothes_colors`; `World.Sewing.garment/2`).
An order with no options of the clothes has no key `clothes_options` in
its full order, so its hash is the same as before the option.

- `hem`: the height of the hem of a garment of World, on the scale of
  the legs of the base mesh: -1 at the waist, 0 at the hip joint, 1 at
  the knee, 2 at the ankle (0.5 is the middle of the thigh). The pieces
  with the lowest hem of the garment take it (the legs of pants or of
  shorts, the body of a jacket, the panels of an áo dài), and the sewing
  shop sews the garment again at the build, with its ease at the new
  hem. null keeps the hem as sewn. A hem over the top of a piece is an
  error of the check.
- `hood`: `down` (the hood folded at the back of the neck) or `up` (a
  piece over the back, the top and the sides of the head, 2.5 cm out
  for the hair, open at the face). Only a garment of World with a hood
  (`world_rain_shell`).
- `print`: `plain`, `checks` or `stripes`, with `print_color` (the color
  of the lines; white by default) and `print_size` (the width of a check
  or a stripe, m; 0.03 by default). The color of the item is the ground.
  The print is on the base mesh at rest (`World.Sewing.print/2`): checks
  of the size along the three axes, and stripes up and down the body.
  So it is the same at each level and moves with the cloth. At near the
  points of the item have the colors of the print over the mean color
  of its texture, and the material is white; at mid and far the points
  of the body under the item have the colors of the print. Any item
  takes a print.

A pose turns bones around their heads: a map of a bone to a list of
`{axis, degrees}`, with the axes of World when the person stands at
rest (`World.People.Pose`).

## An animal

An animal is a figure from bones (`World.Rig`): the data of the rig in,
a figure out. A bone of a rig has its `name`, its `parent`, its `head`
and its `tail` (points in the axes of the figure at rest), its hinge
`x`, the half sizes of the body around it at its head and at its tail
(`radius`), its `material`, its `group`, and its `skin`.

The skin is one of three:

- A base mesh (`mesh`): the points of a mesh at rest, its faces, and
  the weights of each bone on its points. Each smooth step (Catmull and
  Clark, `World.Subdivision`) makes each face into faces of 4 sides and
  moves each point to a mean of the points near it; the weights go with
  the points, so the weights of a point stay a sum of 1. A point on a
  border stays where it is. The steps are `smooth` at near, one less at
  mid, two less at far (not less than none). When mid has no step, far
  has a thin cage: half of the triangles, by edge collapse, each point
  at its place (`World.Cage`). A cage of less than 1,000 triangles stays.
- A smooth skin (`blend`, `World.Blob`). Each bone has a round body: a
  cone with round ends. The bodies of a group (the bones of the back,
  the bones of one leg) join with no blend; the groups join with a
  smooth union of the width `blend`, so a thigh grows out of the hips
  as a muscle does, with no seam. The mesh comes from the field of
  distances on a grid (surface nets), with the step `step` at near,
  longer at mid and far. Each point follows the bones near it, more the
  nearer one. A thin bone (an ear) has `skin: :tube`: a tube of its own.
- With no mesh and no blend, a tube around each bone with a body.

A small sphere (an eye, a nose) can sit on the skin: its center is on a
ray from a point inside, a third of its radius in the skin.

A limb can keep the bone after its end flat on the ground (`flat: true`
in the pose): a paw on the ground in a step.

### Species and body plans

An animal is a species of a body plan (`World.Animals`). The body plan
is code: it gives the bones of World, the joints, the limbs, the ports,
the pose and the gaits. The species is data: a template is one mesh for
a body plan (`priv/animals/templates/NAME.json`), and the species is
only numbers (`World.Animals.Shape`): its shape, the colors of its coat,
its height and its gait. A new species is one small file, and an order
can change the numbers. A species starts from the template with the
nearest body, and its numbers change the rest.

- The templates of four legs are the eleven animals of the Ultimate
  Animated Animal Pack of Quaternius (CC0), on one rig: `shiba_inu`,
  `wolf`, `fox`, `deer`, `horse`, `donkey`, `cow`, `bull`, `alpaca`,
  `husky`, `stag` (the stag has no bones of the ears, and its antlers
  are a mesh on the head with the role `horn`); and the `pig` and the
  `sheep` of the Farm Animals Pack of Quaternius (CC0), from its FBX
  files (`scripts/fbx_gltf.exs` makes a glTF file of the mesh, the
  bones and the skin). The farm rig has no bones of the ears or the
  tail, and its files have no walk: the pig has the clips of the cow,
  the sheep the clips of the deer (`clips`).
- The template of primates, `primate`, is the low-poly mesh of a rhesus
  macaque of BigMaQ (MIT; the mesh came from MPI-IS, see `CREDITS.md`),
  on the bones of a person, with eyes that World adds
  (`scripts/primate_template.exs`, below). Its numbers change it to the
  other primates. The template `primate_upright` is the same mesh with
  the arms up at rest and no tail, for a primate that walks upright
  with its arms up (the gibbon).

The species is `priv/animals/species/NAME.json`:

| Key of a species | What it is |
|---|---|
| `name`, `about`, `sources` | The name (a to z, 0 to 9 and _), one sentence about the animal, and where its sizes come from. |
| `plan` | `quadruped` (four legs, and a tail when the template has one) or `primate` (two arms with hands, two legs and a tail). |
| `template` | The name of the template. |
| `shape` | The numbers of the shape (below); a number not given is its default (the template as it is). |
| `colors`, `markings` | `colors`: a role to its color (`fur` is the base color of the coat; `marking` the light parts of the template; `eye` (of a primate: the pupil), `iris`, `nose`, `muzzle`, `hoof`, `horn`, `mane`). With no color, a role keeps the color of the material of the template. `markings`: a region of the coat to its color; they paint the faces of `fur`, `marking` and `bare`. The option `coat` of the order is the color of `fur`. |
| `without` | The roles whose faces go (`["horn"]`: the bull with no horns of the file, for horns of World). |
| `height` | In meters: at the withers (the highest point of `spine_01`) for a quadruped; the length of the head and the body (from the top of the head to the lowest point of the pelvis, when it stands) for a primate. The option `size` of the order scales it. |
| `space` | The coefficients of the shape space of the template (below), for a species on a template with a space. The option `space` of the order is over it. |
| `hair` | The kind of hair of the coat texture of a mammal: `short`, `long`, `curly` or `wool` (below, "The UVs and the fur"). With no `hair`: `short` for a `coat` of `fur` under 2 cm, else `long`. |
| `fur` | The length of the fur, in meters: `coat` for all the coat, and a region of the coat to its length (`"face": 0` for a bare face), mixed as the colors of `markings`. The option `size` of the order scales it. With no `fur`, the GLB has no `_FUR`. |
| `gait` | The numbers of the gaits of the body plan that are code: for four legs, `wag` (the time of a wag, s); for a primate, `period` (the time of a step, s), `stride` and `lift` (parts of the length of the animal). |

The keys of a template:

| Key of a template | What it is |
|---|---|
| `mesh`, `bones`, `materials`, `smooth` | The name of the file in `meshes/`; a bone of World to the bone of the mesh, or to a list of bones of the mesh (a bone of the mesh with no bone of World gives its weights to the nearest bone above it: the fingers go to the hand); a material of the mesh to a role (`fur`, `marking`, `skin`, `eye`, `iris`, `nose`, `muzzle`, `hoof`, `horn`, `mane`, `dark`, `white`, `fin`, `beak`, `comb`, `teeth`); the smooth steps of the mesh at near (2 for a mesh of a few hundred faces, 0 for a mesh of thousands). |

| `parents` | A bone of World to its parent, when the rig of the file has another parent: the paw of the Ultimate rig is a target of inverse kinematics, and World puts it under the forearm. |
| `clips` | The template whose clips it takes (its own file has none for a walk). The moves of the pelvis, the heights of the paws and the speeds go to the units of its mesh, by the heights of the two hips (the head of `hind_upper_l`). |
| `muzzle` | The part of the bone of the head, from its head, where the muzzle starts (a primate: the distance to the front, in lengths of the bone of the head). |
| `brow` | A template of an upright head (the primates): the height of the brow over the head of the bone of the head, in lengths of that bone. The muzzle is then the front of the face under the eyes, and the skull over the brow goes down by `cranium`. A longer muzzle moves the front of the face to the front as a block, so the nose and the lips keep their depth. |

 The end of a bone of World is the head of the next bone of the
body plan; else the end of the bone of the file; else the head of a
bone of the file under it that is part of the same bone of World; else
the farthest point of its skin.

The numbers of a shape change the bones at rest and the skin around
them. A bone has a scale along it (its length) and across it (its
girth); each point of the skin moves with the bones that move it, by
its weights, so the skin stays smooth at the joints. Some numbers
change one part: the muzzle, the ears, the tail, the paws. After the
change, the lowest point of the paws is on the ground, and the height
scales the animal. The length of each leg is `leg_length`, then a
little more or less, so that the lowest points of all the paws move up
or down by one height (the mean of their moves): the body does not tilt
when the front legs and the hind legs are not the same length.

| Number | Range | What it changes |
|---|---|---|
| `body_length` | 0.6 to 1.8 | The length of the back. |
| `body_width`, `body_depth` | 0.6 to 1.8 | The width and the depth of the body (of a primate, its collarbones too). |
| `leg_length`, `leg_girth` | 0.5 to 1.6, 0.5 to 1.8 | The legs. |
| `arm_length`, `arm_girth` | 0.5 to 1.8 | The arms and the hands of a primate. |
| `hand_width` | 0.5 to 1.5 | The width of the hands of a primate (the fingers nearer together). |
| `neck_length`, `neck_girth` | 0.4 to 1.8 | The neck. |
| `head_size` | 0.6 to 1.6 | All the head. |
| `muzzle_length`, `muzzle_width` | 0.3 to 1.8, 0.6 to 1.8 | The front of the head, from the eyes to the nose (a primate: the front of the face under the eyes). |
| `cranium` | 0.5 to 1.2 | A primate: the height of the skull over the brow. |
| `beak_length`, `beak_width` | 0.5 to 2.5 | A bird: the length and the width of the beak (the bone `beak`); its depth stays. |
| `ear_size`, `ear_width` | 0.5 to 2.0 | The length and the width of the ears. |
| `ear_droop` | -40 to 120 | Degrees: more turns the ears down and to their sides (0: as the template). |
| `tail_length`, `tail_girth` | 0.1 to 2.0, 0.2 to 3.0 | The tail. |
| `tail_down` | -60 to 150 | Degrees: more turns the tail down (0: as the template). |
| `neck_up` | -45 to 60 | Degrees: more turns the neck and the head up, around the joint of the neck and the body (0: as the template). |
| `head_down` | -45 to 90 | Degrees: more turns the head down, around the joint of the head and the neck (0: as the template). |
| `horns` | 0 to 1.5 | Horns of World, in lengths of the head (0: no horns of World; the horns of a template are part of its mesh). |
| `horn_spread` | 0 to 1 | 0: the horns go up and to the back (the goat); 1: out to the sides and up (the buffalo). |

The coat is a base color and a color for each region, with soft edges
(the colors of the points: `COLOR_0` in the GLB). The regions paint in
this order, a later one over an earlier one: `back`, `belly`, `mane`
(the top of the neck), `legs`, `socks` (the paws, the hands and the
feet, and the low part of the legs), `shins` and `forearms` (the lower bones of
the legs and of the arms, or of the hind legs and the front legs), `hands` (only the hands, the feet and the
paws), `head`, `face` (the muzzle; the
face of a primate under the brow), `muzzle` (the front end of the
bone of the head; of a primate: the front of the face under the eyes),
`cheeks` (the sides of the head behind the face; of a primate: from the
outer corners of the eyes to the sides, from the temples down to the
jaw), `lids` (the upper lids: over each eye, in front of it, as wide as
the eye, from the faces of the roles `eye` and `iris`), `ears` (the bones of the
ears; of a primate, with no bones of the ears: the points far out on
the two sides of the head, at the height of the eyes), `ears_inner`
(the inside of the ears: the side that faces the front), `tail` (all the
tail), `tail_tip` and `mouth` (the inside of the lips and of the mouth).
`ears_inner` and `mouth` are only on a template that marks them: the
primates; with no color of the species, `ears_inner` has the color of
the ears and `mouth` is dark.

#### The shape space

A shape space (`priv/animals/spaces/MESH.json`, `World.Animals.Space`)
holds the shape changes of other templates that the numbers do not
give, as SMAL does for animals: a move of each point of the template,
in the axes of the bone that moves the point most (in the units of the
template; `World.Animals.Shape` scales it as that bone, before the turns
of the tail, the neck and the head). The file has the `mean` of the
moves, the principal components (`components`: each with its `sigma`,
its standard deviation, and its `vectors`, a move of each point), and,
for each template that it comes from, its numbers (`shape`) and its
coefficients (`space`). The coefficients `c` of an animal give the moves
`mean + c1 × sigma1 × vectors1 + c2 × sigma2 × vectors2 + ...`; with no
`space`, the template has no move.

Now the template `wolf` has a space, from the eleven templates of four
legs on the rig of the Ultimate pack (the wolf too): 10 components. The
pig and the sheep of the farm pack are not in it: their rig has other
bones in the legs, and the rays meet other parts of the body. The
species `hyena` comes from the space: its numbers, and 0.4 of the
coefficients of the bull for a heavy front. The numbers and the coefficients of
the horse on the wolf make a wolf with the shape of the horse (its
outline, not its hooves or its mane, and the colors of the wolf), and a
part of the way between two sets of numbers and coefficients is an
animal between the two.

`scripts/shape_space.exs` makes a space:

    mix run scripts/shape_space.exs wolf priv/animals/spaces/wolf.json shiba_inu fox deer horse donkey cow bull alpaca husky stag

For each template:

1. Its size: the length of its back (the bones `pelvis` and `spine_01`)
   is the length of the back of the base.
2. Its numbers: the lengths of the legs, the neck, the tail and the ears
   from the lengths of its bones; the girths and the size of the head
   from the root mean square of the distance of the points of each bone
   to its axis; the length of the muzzle from the point of the head
   farthest along its bone; `neck_up`, `head_down` and `tail_down` from
   the angles of the neck, of the line from the head to the tip of the
   nose, and of all the tail. Each number in its range. The base after
   these numbers is the fit.
3. The rest of its shape: for each point of the fit, a ray from the
   nearest point of its bone to the point (in the axes of the bone; for
   the head, y goes from the joint of the neck to the tip of the nose)
   starts at the same place of the same bone of the template (along the
   tail as one chain, for a tail with another number of bones; the head,
   for an ear of a template with no bones of the ears). The move of the
   point is along the ray, to the face that the ray meets nearest to the
   length of the fit (0.4 to 2.5 times it, on the same bone or a bone
   next to it; only the head and the ears for the head). A ray that
   meets no face goes to the point of those faces nearest to its end,
   when that point is nearer than the length of the fit. A point with no
   move then (0.5 % to 5 % of the points) takes the mean of the moves of
   the points next to it.

So a space holds shape, not pose: the moves are in the axes of the
bones, and the angles are numbers.

#### The UVs and the fur

Each template has UV coordinates (`TEXCOORD_0`), from
`World.Animals.UV`, for a texture that repeats (the noise of fur), not
for a painted texture. Each face goes to the bone that moves it most;
each bone has six charts, the sides of a box around it (its axes x and
z, and its two ends), and a face goes to the chart of the axis nearest
to its normal. So no face turns over, and a length on the skin is at
most 1.73 times its length in UV, in one direction. One scale for all
the charts: `uv_size` in the `params` of the parts list is the length of
one unit of UV on the skin, in meters (about 1.3 for the macaque, 3 for
the wolf, 4 for the horse). On the four sides of a bone, +v goes along
the bone: to the back on the body, the neck and the head; away from the
body on the legs, the tail and the ears. So +v is the direction in
which the fur lies. A point on a seam of the UVs is two vertices with
one normal.

`_FUR` (an attribute of the application, a float for each vertex) is
the length of the fur at the point, in meters, from the `fur` of the
species, on the materials `fur`, `marking`, `mane` (the mesh of the
mane and the tail of a horse: the fur is the strands on it) and `dark`
(the dark legs of a fox; its nose is in the region `face`).
`_FUR_DIR` (three floats for each vertex) is the direction in which the
hair lies, at rest, in the axes of glTF: a unit vector along the skin.
On the body, the neck and the head it goes to the back (from the head
to the root of each bone); on the legs, the arms, the ears and the tail
to the end of each bone; the mean of the bones of the point by their
weights, without its part along the normal (the normal, where the bones
point across the skin). The joints turn it as they turn the normal. An
app can draw the fur as shells: copies of the skin, each out along the
normal by a part of `_FUR`, that keep the strands of a noise in UV (a
strand of 1.5 mm is `uv_size / 0.0015` cells for each unit of UV); the
outer shells lean along `_FUR_DIR`. The review page does this with its
switch "Fur" (`&fur=1`).

A mammal (the plans `quadruped` and `primate`) has a texture of hair
on the materials `fur`, `marking`, `mane` and `dark`
(`World.Animals.Coat`): gray hair along +v, from 0.72 to 1, that
multiplies the colors of the points. The texture is a PNG of 128 by 128
texels that World makes with no file and no random state, and it
repeats: one tile for each `tile` of skin (the transform
`KHR_texture_transform` of the texture, `scale` = `uv_size / tile`; the
GLB names it in `extensionsUsed`). There are four kinds of hair (the
`hair` of the species, else `short` for a coat under 2 cm and `long` for
a longer one; the parts list has it in `params`):

| `hair` | `tile` | The texture |
|---|---|---|
| `short` | 2 cm | Straight strands of 2.5 mm. |
| `long` | 4 cm | Straight strands of 1 cm. |
| `curly` | 4 cm | Strands of 1 cm that bend 1 mm each way, a wave each 1 cm. |
| `wool` | 9 cm | Round locks of about 1.1 cm with crimped fibers, dark between the locks. |
 The bare skin has no strands. The
hair of a point is from 0 (no fur: the face of a monkey, `fur` of the
region 0) to 1 (3 mm of fur or more). After the smooth steps, a face of
`fur` with no hair at its points has the role `bare`: the colors of the
points and no `_FUR`, on a material of the mean gray of the texture, so
the bare skin is as light as the fur next to it. A face with some hair
at its points is `bare`, and again `fringe` 0.5 mm out along the
normals: the coat texture in the alpha mode `MASK`, with the hair of each
point as the alpha of its color (`COLOR_0` with four numbers). The alpha
of the texture is from 0.5 to 1, one value for each strand, so with
less hair fewer strands stay, and the edge of the bare skin is soft, as
a hairline. The fur, the fringe and the other materials share one
image.

A template with `shapes` (the primates) gives the animal morph targets
(the meshes have `targets`, sparse: only the points that move, and the
names in `extras.targetNames`; the weights are 0). An app mixes them for
the expressions of a macaque: the open-mouth threat (`jaw_open` 0.6,
`brows_up` 1), the fear grimace (`lips_back` 1, `jaw_open` 0.2) and the
lip-smack (`lips_forward` from 0 to 1 and back, about 4 times each
second). The targets move the points and the normals (`NORMAL` in each
target: the change of the normal of each point, from the faces that the
target moves).

The mouth of the primate template opens: the mesh is cut between the
lips (the points at the bottom of the fold of the lips are two points,
one on the faces of the head and one on the faces of the jaw), and a bag
behind the cut closes the head (dark, the region `mouth`, no fur). The
teeth (the role `teeth`, ivory) are strips in the bag, 1.5 to 4 mm
long (the canines), at the front of the mouth; at rest they have almost
no height (the lips are thin), and `jaw_open` makes them grow to their
length (the lower teeth turn with the jaw).

The species now:

| Species | Plan | The animal | Shape |
|---|---|---|---|
| `street_dog` | quadruped | A street dog of Việt Nam (chó cỏ): about 50 cm at the shoulder, a short tan coat, ears up, a tail that curls up. | The template `shiba_inu`, with a tan coat. |
| `cat` | quadruped | A cat of Việt Nam (mèo ta): about 25 cm at the shoulder, gray with a white chest and white paws. | Numbers on the template `fox`. |
| `wolf` | quadruped | A gray wolf: about 80 cm at the shoulder. | The template `wolf`. |
| `fox` | quadruped | A red fox: about 40 cm at the shoulder. | The template `fox`. |
| `deer` | quadruped | A deer: about 90 cm at the shoulder. | The template `deer`. |
| `goat` | quadruped | A goat of Việt Nam (dê cỏ): about 55 cm at the shoulder, small horns, ears to the sides. | Numbers and horns of World on the template `deer`. |
| `horse` | quadruped | A horse of Việt Nam (ngựa): about 1.35 m at the withers. | The template `horse`. |
| `donkey` | quadruped | A donkey (lừa): about 1.1 m at the withers. | The template `donkey`. |
| `cow` | quadruped | A cow of Việt Nam (bò vàng): about 1.1 m at the withers, yellow-brown. | The template `cow`, with a yellow-brown coat. |
| `buffalo_calf` | quadruped | A calf of the water buffalo of Việt Nam (nghé): about 0.8 m at the withers, long legs, a large head, gray brown, horns that only start. | Numbers on the template `bull`: a guess, not a measurement. |
| `water_buffalo` | quadruped | A water buffalo of Việt Nam (trâu): about 1.3 m at the withers, dark gray, wide horns. | Numbers on the template `bull`, with wide horns of World in place of the horns of the file. |
| `pig` | quadruped | A pig of Việt Nam (lợn Móng Cái): about 60 cm at the shoulder, a black head and back, a white belly and white legs. | The template `pig`, with shorter legs and a deeper body. |
| `hyena` | quadruped | A spotted hyena: about 80 cm at the shoulder, a wide head with a blunt muzzle, round ears, a strong neck and forequarters, a short tail, a pale grey-brown coat. | Numbers and the shape space on the template `wolf` (0.4 of the coefficients of the bull). No spots: the coat has no region for spots. |
| `sheep` | quadruped | A Suffolk sheep: about 74 cm at the withers, white wool, a black face and black legs. | The template `sheep`. |
| `alpaca` | quadruped | An alpaca: about 90 cm at the shoulder, a long neck, thick wool. | The template `alpaca`. |
| `husky` | quadruped | A Siberian husky: about 55 cm at the withers, gray and white. | The template `husky`. |
| `red_deer` | quadruped | A red deer stag: about 1.22 m at the shoulder, reddish-brown, large antlers. | The template `stag`. |
| `macaque` | primate | A long-tailed macaque (khỉ đuôi dài, Macaca fascicularis): about 50 cm long without the tail, a tail of about 55 cm, a gray-brown coat with a lighter belly, a bare pink-brown face, pale upper lids, dark hands and feet, on four limbs. | Numbers on the template `primate` (a rhesus macaque): the arms 1.06 times longer (the intermembral index of 93 of this species, 88 for the template), a body 0.9 as wide, thinner limbs (guesses from photos), a tail as long as the body (2.0, the most of the number; the tail of the template is 0.47 of the head and the body). The colors from photos: a golden olive back, gray limbs, a pale belly, pale lids. |
| `rhesus_macaque` | primate | A rhesus macaque (khỉ vàng, Macaca mulatta): about 53 cm long without the tail, a tail of about 22 cm, a brown or gray coat with a more orange back and hips, a bare pink face, on four limbs. | The template `primate` (the mesh is a rhesus macaque of BigMaQ), with a tail 0.9 as long (22 cm of 53 cm); the regions `back` and `legs` for the orange back and hips. |
| `pig_tailed_macaque` | primate | A northern pig-tailed macaque (khỉ đuôi lợn, Macaca leonina): about 55 cm long without the tail, a short thin tail of about 20 cm that curves up, a brown coat with a dark crown and a dark tail, on four limbs. | Numbers on the template `primate`, with a short tail that goes up (`tail_length` 0.78 for 20 cm of 55 cm, `tail_down` -40), arms 1.1 times longer (the intermembral index of 98 of M. nemestrina), a muzzle 1.15 times longer and a lower crown (guesses from photos); the regions `head` and `tail`. |
| `douc` | primate | A red-shanked douc (voọc chà vá chân nâu, Pygathrix nemaeus): about 62 cm long without the tail, a white tail as long as the body, a silver-gray coat, black thighs, red lower legs, a yellow-brown face, on four limbs. | Numbers on the template `primate`, with arms 1.15 and legs 1.08 (the intermembral index of 94), a flat face (the muzzle 0.55) and a narrower body (guesses from photos), a tail as long as the body (2.0, the most of the number); the regions `legs`, `socks`, `face` and `tail`. The socks also color the hands: the hands are red, not black, and the white forearms are not there. |
| `chicken` | bird | A hen of Việt Nam (gà ta): about 45 cm high at the top of the comb, red-brown feathers, a dark tail, a small red comb and wattles, yellow legs. | The template `bird`. |
| `duck` | bird | A white domestic duck (vịt, a Pekin duck): about 50 cm high, creamy white feathers, a long wide yellow-orange bill, short yellow-orange legs. | The template `bird` with no comb (`without`), a beak 1.7 times longer and 2 times wider, shorter legs, a longer neck, a larger head. The body is more level than the 40º of a Pekin duck, the feet have no webs, and the eyes are a little large. |
| `carp` | fish | A common carp (cá chép, Cyprinus carpio): about 50 cm long, a robust body, a long dorsal fin, a forked tail fin, dark gold with a darker back and a pale belly, bronze fins. | The template `fish`, a little slimmer (`body_depth` 0.9). No barbels. |
| `tilapia` | fish | A Nile tilapia (cá rô phi, Oreochromis niloticus): about 30 cm long, a deep body, gray with a darker back and a pale belly. | The template `fish`, deeper (`body_depth` 1.4). The tail fin of the template is forked, the tail fin of a tilapia is not; no bands. |
| `gibbon` | primate | A northern white-cheeked gibbon (vượn đen má trắng, Nomascus leucogenys), a male: about 55 cm long, no tail, black with white cheeks, very long arms. On the ground it walks on two legs with its arms up (`"upright": true` in its gait). | Numbers on the template `primate_upright` (no tail, the arms up at rest): the arms 1.3 and the legs 0.88, so the arms are 1.3 times the legs (0.88 on the template); a slim body, a round head and a flat face (the muzzle 0.45, guesses from photos), a black face and white `cheeks`. |

The numbers of the presets are a guess from the sizes in their
`sources` and from photos, not measurements of the shape.

A quadruped (`World.Animals.Quadruped`):

- Joints: the hinges `elbow_l`, `wrist_l`, `knee_l`, `hock_l` (and
  `_r`): the value adds to the rest; more bends the elbow and the knee,
  and swings the paw to the front at the wrist and at the hock. The
  balls `shoulder_l`, `hip_l` (and `_r`), `neck`, `spine`, and `tail`
  (`flex` lifts the tail, `spread` wags it to the right side).
- Limbs: `front_l`, `front_r` (two bones, the end is the wrist),
  `hind_l`, `hind_r` (the end is the hock): the elbow goes to the
  back, the knee to the front. `tail` and `head` are chains.
- Ports: `ground`, `collar` (on the neck), `back` (on the spine, for a
  bag), `mouth` (on the muzzle, for a stick).
- Animations: `walk`, `run` (a gallop), `idle`, `idle_low` (at rest
  with the head low), `eat` (the head down to the ground), `attack` (a
  bite, or a butt with the head for an animal with hooves), `kick` (the
  hind legs kick to the back: only an animal with hooves, the files of
  the dogs have no kick), `jump` (a jump in a gallop), `jump_stop` (a
  jump up, and a stop), `hit_l` and `hit_r` (a hit on the left side:
  the body moves to the right; and on the right side) and `death` (the
  animal falls on its side and stays there) are the clips of the
  template, on the bones of the shape (below); `wag` (the tail wags
  twice) is code. A species has a clip only when the clips of its
  template have it (`World.Animals.animations/1`). The clips are in place:
  an app moves the animal at the speed of the clip (`walk_speed`,
  `run_speed` and `jump_speed` in the `params` of the parts list, in
  m/s), so the paws do not slide. The death, the kick and the jump to a
  stop play once; the other clips loop.

The clips of a template are in `priv/animals/clips/NAME.json` (from
`scripts/gltf_clips.exs`, below): for each clip its `length` and
`times` (s), the turn of each bone of World at each time (a quaternion
in the axes of World, from the pose at rest), the move of the pelvis
(in the units of the mesh), the `speed` (in the units of the mesh for
each second), `loop` (true when the last time is the first), `ground`
(`feet` or `body`, below) and `feet`: for each foot, the height of its
paw in the file over its height at rest at each time (in the units of
the mesh; the paw is the IK bone of the file, the place that the artist
gave to the paw), or, with `"feet_from": "ground"`, over the ground (the
clips of the primates: at rest a primate stands with its hands up). An
animal that plays a clip has the source and the license of the clips in
its sources. On an animal (`World.Animals.retarget/5`), each bone turns
from its rest by the turn of the clip, the pelvis moves by the move of
the clip times the scale of the animal, and the other bones keep their
place on their parent: the bones keep the lengths of the shape. The
legs of a shape are not the legs of the file, so the feet go into the
ground or above it. In the death (`"ground": "body"`), the animal falls:
all the animal goes up or down so that the lowest point of its skin is
on the ground at each time. In the other clips (`"ground": "feet"`),
the paws carry the animal:

1. A foot is on the ground at the times when its paw in the file is
   less than 1% of the height of the pelvis above its rest.
2. The body goes down by the mean height of the feet on the ground over
   their paws (the lowest point of the skin of a foot, over that point
   at rest). At a time with no foot on the ground (in a gallop), this
   move changes linearly in time (in a clip that does not loop, the
   first and the last moves stay at the ends). When a leg on the ground is too short
   for its place, the body goes down more, until the leg is straight.
3. Each foot goes to the height of its paw (at the scale of the
   animal, never below the ground): the upper and the lower bone of the
   leg turn (two-bone inverse kinematics, with the knee in the plane of
   its bend), and the foot keeps its turn.

A primate (`World.Animals.Primate`): its bones have the names of the
bones of a person (`pelvis`, `spine_01` to `spine_03`, `neck_01`,
`head`, `clavicle_l`, `upperarm_l`, `lowerarm_l`, `hand_l`, `thigh_l`,
`calf_l`, `foot_l`, `ball_l`, the fingers `thumb_01_l` to
`pinky_03_l` and `_r`, and the tail `tail_01` ...), so the hips, the
feet, the reach of an arm, the shapes of a hand (`"grip"`) and the look
of a person (`World.People.Skeleton`) work on it.

- Joints: the hinges `elbow_l`, `wrist_l`, `knee_l`, `ankle_l` (and
  `_r`), the balls `shoulder_l`, `hip_l` (and `_r`), `neck`, `spine`
  and `tail`.
- Limbs: `arm_l`, `arm_r` (the end is the wrist, the elbow goes to the
  back), `leg_l`, `leg_r` (the end is the ankle, the knee goes to the
  front), `tail` and `head` (chains).
- Ports: `ground`, `grip_l`, `grip_r` (in the hands), `back` (a bag).
- The pose: on four limbs, as in photos of a macaque that walks. The
  hips go down to 0.88 of the length of the legs (the knees a little
  bent) and turn to the front, so the shoulders are at 0.93 of the
  length of the arms (the arms near straight); the ankles stay under
  the hips, the wrists go to the ground under the shoulders, the hands
  lie flat with the fingers to the front (`lay` of a limb,
  `World.People.Skeleton`), the neck goes up so the head is in line
  with the back, the face looks to the front, and the tail goes up
  from its root and then down in a curve. A species with
  `"upright": true` in its gait (the gibbon) stands on two legs, with
  the arms up over the head, a little out and almost straight, and the
  hands open.
- Animations: `walk` (on four limbs: the clip of a real rhesus macaque
  of BigMaQ, `priv/animals/clips/primate.json`, a cycle of 0.65 s, the
  hands and the feet in the order of a primate: hind left, front right,
  hind right, front left; the speed is in `walk_speed` of the parts
  list), `run` (a clip of BigMaQ only: a bound, a cycle of 0.45 s, in
  `run_speed`), `sit` (the clip of BigMaQ of a macaque that rests, 4 s:
  the back up, the hips low and still, the hands on the ground in
  front, the tail on the ground; with no clip, the sit of the plan: on
  the seat, the back bent to the front, the feet near the seat, the
  knees up and out, the hands together in front of the feet, the tail
  on the ground, the head turns to look around, in 4 s), `climb` (up a
  vertical trunk in front of the animal: the body upright, a hand and
  the other foot move together, the hands grip, in one step), `hang`
  (from a branch over the head by the two hands that grip, the body
  swings and the head turns, in 3 s) and `jump` (a crouch, a flight of
  0.5 of the length of the legs up with all the limbs off the ground,
  and a landing, in 1.4 s, in place). With `"upright": true` (the gibbon),
  a species takes no clip of its template (so it has no `run`), and
  `walk` is on the two legs, with the arms up. The climb, the hang and the jump
  are in place: the parts list has no speed for them.

A fish (`World.Animals.Fish`): its bones, from the front to the back,
are `head`, `spine_01`, `pelvis` (the root, the middle of the body),
`tail_01` to `tail_03` (the back of the body and the stalk of the tail)
and `tail_04` (the tail fin). The size of a fish (its `height`) is its
length, from the snout to the end of the tail fin; its belly is on the
ground.

- Joints: the balls `spine` and `tail`.
- Limbs: `body` (a chain from the pelvis to the head) and `tail` (a
  chain from `tail_01` to the tail fin).
- Ports: `ground`, `mouth`.
- Animations: `swim` (a wave goes along the body to the tail, larger at
  the back; each bone turns to the side an eighth of the period after
  the bone in front of it; the speed is in `swim_speed` of the parts
  list, from `period` and `stride` of the gait) and `idle` (smaller and
  slower waves of the tail, in place).

A bird (`World.Animals.Bird`): its bones are `pelvis` (the root, the
back of the body), `spine_01` (the breast), `neck_01`, `head`, `beak`,
`tail_01`, and for each side the wing (`upperarm_l`, `lowerarm_l`,
`hand_l`: folded along the body, to the back) and the leg (`thigh_l` in
the body, `calf_l`: the drumstick, `foot_l`: the bare shank, `ball_l`:
the toes). The size of a bird (its `height`) is the height of its
highest point (the top of the head, or of the comb).

- Joints: the balls `neck`, `tail`, `shoulder_l`, `shoulder_r` (spread
  opens the wing), `hip_l`, `hip_r`, and the hinges `hock_l`, `hock_r`
  (between the drumstick and the shank).
- Limbs: `leg_l`, `leg_r` (the drumstick and the shank: the end is the
  root of the toes, the hock goes to the back), `head` (a chain).
- Ports: `ground`, `beak` (at the tip of the beak), `back`.
- Animations: `walk` (the feet in turn, each on the ground for 0.6 of
  the step; the head stays and then goes to the front, as a chicken
  walks; the speed is in `walk_speed`), `idle` (the head turns to look,
  in short jerks, in 3 s), `peck` (the neck goes down to the ground
  twice, the body leans a little) and `flap` (the wings open, beat three
  times and fold, in 1.2 s). In each, the feet stay on the ground.

A body on two legs (`World.Animals.Biped`; the plan `biped` of a
sculpture with bones, "A sculpture with bones"): its bones have the
names of a person of World: `pelvis` (the root), `spine_01`, `neck_01`,
`head`, and for each side the arm (`upperarm_l`, `lowerarm_l`,
`hand_l`) and the leg (`thigh_l`, `calf_l`, `foot_l`). Its size (its
`height`) is the height of its highest point. No species of the catalog
has this plan: a person of the catalog is a `World.People.Human`.

- Joints: the balls `shoulder_l`, `shoulder_r`, `hip_l`, `hip_r`,
  `neck`, and the hinges `elbow_l`, `elbow_r`, `knee_l`, `knee_r`. The
  hinge of an elbow takes the hand to the front and the hinge of a knee
  takes the foot to the back, for a body made in any pose (the arms out
  to the sides, or down).
- Limbs: `arm_l`, `arm_r` (the end is the wrist), `leg_l`, `leg_r` (the
  end is the ankle).
- Ports: `ground`, `head` (the top of the head), `grip_l`, `grip_r`.
- Animations: `walk` (the feet in turn, each flat on the ground for 0.6
  of the step; the hips are as high as the two legs let them, with a
  small bend of the knee: up over the foot on the ground, down between
  two steps; the hands hang at the sides and swing against the legs;
  the speed is in `walk_speed`), `run` (a step of 0.65 of the period
  and 1.5 times the stride, each foot on the ground for 0.35 of it: the
  body is in the air between two steps; the elbows bent, the body to
  the front; `run_speed`) and `idle` (the body stands and breathes, in
  3 s). The gait: `period` (1.1 s), `stride` (0.36 of the height) and
  `lift` (0.05 of the height).

A new species: write `priv/animals/species/NAME.json` with the
template of the nearest body, the numbers of its shape, its colors,
its height, from the sizes of the animal and from photos.
Build it (`mix world.build`), and look at it next to photos, at rest
and in each animation, and with its fur (`scripts/shot.mjs` with
`FUR=1`). Add a model to the catalog (`World.Catalog`)
and a test. An order can do the same with no file: the options `shape`,
`markings` and `space` over a species.

A new template of four legs: find a model with bones and a skin, with a
license that lets World give it again (CC0, CC-BY), and add a row to
`CREDITS.md`. Make its mesh with `scripts/gltf_figure.exs` (below), and
write `priv/animals/templates/NAME.json`: a bone of World to the bones
of the mesh, the materials and their roles. Look at the bones and the
materials of the mesh in its JSON.

A new body plan (a snake, a bird that flies) is a module with the
functions of `World.Animals.Quadruped`: `bones/0`, `next/1`, `hinge/2`,
`height/2`, `animations/0`, `limbs/1`, `joints/1`, `ports/1`, `stance/2`
(the pose at rest, from the skeleton and the gait),
`speeds/2` and `animation/4` (and `feet/0` for a plan with clips), and
its name in `World.Animals`.

### A base mesh from a file

The data of a mesh is JSON: the points of the mesh at rest (in the axes
of World, the ground at z = 0), its faces, its materials (`name`,
`color`) and the material of each face, its bones (`name`, `parent`,
`head`, and `tail` when the file has it), the weights of each bone (a
list of `[point, weight]`), its `source` and its `license`. A bone with
no weights and no bone with weights under it (a target of inverse
kinematics of the file) stays out.

`scripts/gltf_figure.exs` reads a glTF file with one mesh and one skin
(the buffers in the file or next to it) and writes this JSON:

    mix run scripts/gltf_figure.exs IN.gltf OUT.json "SOURCE" "LICENSE" [FRONT]

FRONT is `z` by default (the front of glTF); up is `+y`. A bone is at
the inverse of its inverse bind matrix. The same point in two
primitives is one point. A material has the base color of the file.
The templates of four legs come from the glTF files of the Ultimate
Animated Animal Pack with this script.

`scripts/gltf_clips.exs` makes the clips of a template from the
animations of its glTF file:

    mix run scripts/gltf_clips.exs IN.gltf TEMPLATE.json OUT.json "SOURCE" "LICENSE" [FRONT]

It reads the clips `Walk` (`walk`), `Gallop` (`run`), `Idle` (`idle`),
`Idle_2_HeadLow` or `Idle_Headlow` (`idle_low`), `Eating` (`eat`),
`Attack` or `Attack_Headbutt` (`attack`), `Attack_Kick` (`kick`),
`Gallop_Jump` (`jump`), `Jump_ToIdle` or `Jump_toIdle` (`jump_stop`),
`Idle_HitReact1` and `Idle_HitReact2` (`hit_l`, `hit_r`) and `Death`
(`death`); a clip of more than 2 s keeps every second key.
The turn of a bone of World is the mean turn of the bones of the file
that give it their weights (each by its weights, from the mesh of the
template); a bone with no weights has the turn of its own bone of the
file. The paw of a foot is the IK bone of the file in its list of bones
(`IKFrontLeg.L`, `IKBackLeg.L`, ...), or its first bone. The speed (of
the walk, the run and the jump) is the middle value of the speeds to the
back of the paws on the ground (less than 2% of the height of the
pelvis above their height at rest). In the walk of the file the hind
paws move faster than the front paws, so no speed stops all the paws:
the middle value is between the two.

`scripts/bigmaq_clips.exs` makes the clips of the template of primates
from the pose reconstructions of BigMaQ (real rhesus macaques, CC BY
4.0, https://zenodo.org/records/20663410):

    mix run scripts/bigmaq_clips.exs reconstructions.zip macaque_LOWPOLY.json priv/animals/clips/primate.json

- The files of the poses are files of PyTorch (a pickle and the data of
  its tensors). A small reader takes only the tensors and the
  dictionaries, and stops at any other thing: a pickle can run code.
- The poses: at 40 frames each second, the turn of 27 bones of the file
  (each after the turn of its parent, as SMPL), and the turn and the
  move of all the body, in meters. The room has z up; the clip turns
  around z so the animal walks to y.
- The turn of a bone of World: the turn of its bone of the file, from
  the pose at rest of the template (`scripts/primate_template.exs`
  writes the turn of each bone from the file to the rest, in `file` of
  the mesh). The pelvis has its move from its place at rest, with the
  move to the front at the speed of the clip taken away.
- BigMaQ does not turn the fingers and the toes: they go on along the
  hand and the foot, down to the ground. All the fingers of a hand (the
  toes of a foot) turn at their roots so the middle finger (the toes)
  is level.
- A clip that loops: its last pose goes to its first, linearly over the
  clip. The feet: the height of the root of the middle finger or toe
  over its ground (the height under which it is for 0.3 of the clip: a
  paw is on the ground for more than half of a step, and rolls on it);
  the clip has `"feet_from": "ground"`.
- The walk: action 458, individual G, frames 157 to 183 (0.65 s): the
  cleanest straight step of a walk in the file (all four paws on the
  ground for 0.58 to 0.77 of the step, 0.39 m/s for a macaque of
  0.67 m).
- The run: action 203, individual L, frames 58 to 76 (0.45 s): the
  fastest straight cycle of a run in the file (1.5 m/s in the room, a
  turn of 9 degrees; each paw on the ground for 0.06 to 0.44 of the
  cycle).
- The sit: action 415, individual G, frames 40 to 200, each second
  frame (4 s): an animal with only the label "Resting", the back up,
  the hips 16 cm over the paws and still, the tail on the floor (in
  other sits of the file the tail goes down through the floor). It does
  not move, so it turns so the head is to y (`face`), and the lowest
  point of the skin is on the ground (`"ground": "body"`).
- No jump: the jumps of the file are short hops that turn by 60 to 180
  degrees, onto and off things. The jump is the jump of the body plan.

`scripts/primate_template.exs` makes the mesh of the template of
primates from the low-poly template mesh of BigMaQ (a rhesus macaque,
`pose_reconstruction/data/Mesh/macaque_LOWPOLY.json` of
https://github.com/martinivis/BigMaQ, commit a92d2d0):

    mix run scripts/primate_template.exs macaque_LOWPOLY.json priv/animals/meshes/primate.json
    ARMS=up TAIL=no mix run scripts/primate_template.exs macaque_LOWPOLY.json priv/animals/meshes/primate_upright.json

- The axes: the file has y up and z to the front; World has z up, y to
  the front, and the left side at -x.
- The bones: the 115 bones of the file go to the bones of
  `World.Animals.Primate` (the bones of a person: `Hips` to `pelvis`,
  `Spine1` and `Spine2` to `spine_02`, `LeftArm` to `upperarm_l`, the
  first three bones of each finger to `thumb_01_l` ...). A bone of the
  file with no bone of World (the eyes, the nose, the last bone of a
  finger, the toes, the last bone of the tail, which has almost no
  weights) gives its weights to the bone of World above it.
- The pose at rest: the file is on four limbs, and the body plan needs a
  body that stands as a person. The pelvis turns the body up by 90º, the
  legs and the arms turn back down by 90º, the neck turns to the front
  by 20º and the head by 40º (the face looks to the front: in the file
  it looks 30º down), and each hand turns down along the arm with the
  palm to the body, as the hands of a person. With `ARMS=up` the arms
  turn up by 90º, and each hand turns along its forearm.
- The points at rest: each point is where the skin of World (linear
  blend skinning) must start, so that the same turns back give the
  point of the file (the inverse of the blend of the turns of its
  bones). So the animal on four limbs has the shape of the file, with
  no thin joints. With `ARMS=up`, the points between the trunk and an
  arm (a weight on the upper arm from 0.02 to 0.98) fold where the arm
  turns up: 30 steps of smoothing (each to the mean of the points next to
  it) make the armpits smooth.
- With `TAIL=no`, the faces with a mean weight of the tail of more than
  0.5 go, the hole at the root of the tail has a cap (a fan to the mean
  of its points), and the tail has no bones (its weights go to the
  pelvis).
- The eyes: the lids of the file are closed. A sphere at the center of
  each eye of the file, 1.1 times the distance to the nearest point of
  the skin, moves to the front until it goes out of the skin by 0.35 of
  its radius. Its pole is to the front: the faces to 15 degrees from the
  pole are the pupil (the material `eye`), the other faces are the iris
  (the material `iris`; the eye of a macaque shows almost no white).
- The size: the head and the body 0.5 m long, on the ground.
- The face. The lips of the file meet in a fold about 1.5 cm deep, with
  no opening. The line of the bottom of the fold goes from the middle
  (z 0.606 at rest) down to 1.5 cm to the side (0.594) and up to the
  corner of the mouth (2.6 cm, 0.615). `marks` of the mesh: `mouth`,
  inside the fold (a point that faces up or down, inside the corners;
  from 2.5 mm in under the line and 5.5 mm in over it), and
  `ears_inner`. `shapes` of the mesh: the moves of the points (in the
  units of the mesh) for four morph targets: `jaw_open` (the points
  under the line and in front of the jaw joint, y 0.02 and z 0.625, turn
  down by 18º around it, by their weight on the head), `lips_back` (the
  corners go back 6 mm, the upper lip up 3 mm, the lower lip down 4 mm),
  `lips_forward` (the lips go 6 mm to the front, the corners in) and
  `brows_up` (the brows go up 4 mm).
- The cut of the mouth. Each face of the skin at the lips (2.35 cm to
  the side or less, 7.4 cm to the front or more, 6 mm from the line or
  less) goes to the jaw or to the head by the mean jaw weight of its
  points; a point that faces of the two sides share is two points (the
  copy turns with all the jaw). A bag closes the cut: a face from each
  edge of the cut to a point 1.2 cm behind the middle of the cut (in
  `mouth`; `jaw_open` turns it by half). The teeth (the material
  `teeth`): a strip for each edge of the head (down) and of the jaw (up),
  0.15 of the way to the back of the bag; 1.5 to 2.5 mm, 4 mm at the
  canines (7 to 11 mm to the side), to 1.3 cm to the side. At rest 0.02
  of that; `jaw_open` makes them grow.

`scripts/fish_template.exs` makes the mesh of the template of fish
from the bones of World, with no file from outside:

    mix run scripts/fish_template.exs priv/animals/meshes/fish.json

The fish is 1 m long, with the body of a carp: a smooth skin
(`World.Blob`) around the chain of bones, all in one group (no bumps
at the joints), the deepest part 0.27 of the length. The fins are plates
4 mm thick: a dorsal fin (high at its front, then long and low), a
forked tail fin, an anal fin, and a pair of pectoral and of pelvic fins;
each point of a fin follows the two bones nearest to it along the body.
The eyes are spheres on the bone `head`. The materials: `body` (the
role `fur`, with the colors of the coat), `fins` (the role `fin`) and
`eye`.

`scripts/bird_template.exs` makes the mesh of the template of birds
from the bones of World, with no file from outside:

    mix run scripts/bird_template.exs priv/animals/meshes/bird.json

The bird has the body of a hen, about 0.45 m high at the top of the
comb. The smooth skin (`World.Blob`) has groups: the body, the neck and
the head, the tail, each wing (flat bodies on the sides of the body),
each leg (the thigh in the body, the drumstick), with a blend of 2 cm
between them; the shanks are a skin of their own. The beak is a wedge,
wider than deep, to a blunt tip, on the bone `beak`; the comb and the
wattles are plates on the head; the tail is a fan of feathers, up and
to the back; the toes are three to the front and one to the back. The
materials: `feathers` (the role `fur`), `legs` (`skin`), `beak`,
`comb` and `eye`.

## A drawing

A drawing is a model in the data of an order (the blueprint `drawing`,
`World.Drawing`): for a thing that has no blueprint of its own. It has
the same parts as a model in code: parts with shapes and ports, an
assembly of nodes with their joints, items of other blueprints, and the
clips of its joints. `priv/drawings/banh_mi_cart.json` is an example (in
the catalog: `banh_mi_cart`).

| Key | What it is |
|---|---|
| `name`, `kind`, `sources` | The name of the model (a to z, 0 to 9 and _), its kind (`appliance`, `boat`, `building`, `electrical`, `furniture`, `house`, `item`, `plant`, `prop`, `statue`, `tower`, `vehicle`; `item` by default: a `house`, a `building`, a `plant`, a `statue` and a `tower` are made where they stand, so they go through no door; a `boat` is built on a slipway and floats, so it has no check of its stand and of a door), and where its data comes from. |
| `materials` | A role of the palette to its `color`, `roughness` and `metalness` in this model, and its `texture` (`World.Textures`): `washed_stone`, the pebbles of a render of washed stone, a tile of 0.3 m on the UVs in metres of a surface, only at near; a photo of a relief of `priv/textures/` (`relief_last_supper`, `relief_keys`, `relief_pilate`, `relief_magi`) with `panel` `[u0, v0, u1, v1]`: the rectangle of the UVs in metres where the image is once, only at near; or the pattern of a surface of a made thing, at each level (plan 0020, D8): `corrugated` (the square ribs of a roof, along v, on a pitch of 0.25 m: for `roof_corrugated`), `shutter` (the round ribs of a rolling shutter, along u, on a pitch of 0.08 m: for `metal_shutter`) or `panes` (panes of 0.5 by 0.6 m in darker frames of 5 cm: for `glass`), a tile of one pitch of 64 by 64 texels. A sheet with a relief of its own (the roof of `World.Skills.Roof` at near and mid) has its ribs in its shape: these are for a flat sheet. A drawing makes no new role. |
| `parts` | A name to a part: its `shapes`, its `ports` (a name to `at`, `axis`, `up`), its `sources`; or a standard part: `standard` (`"bolt M8x40"`, `"cap_screw M6x20"`, `"nut M8"`, `"washer M8"`, `"bearing 6204"`), with the ports of the standard part (a bolt has `head` and `tip`). |
| `nodes` | The tree of the model, the root first. |
| `clips` | The animations of the joints. |
| `extras` | The data of the model for an app: `site`, `ports` and `collision` (points as `[x, y, z]`), `surface`, `weathering` (`docs/format.md`, "GLB"). |

A shape has one of these keys, with its `material` (a role of the
palette, `gray` by default) and its frame: `at` (its origin), `axis`
(its z), `up` (its y). For its mass (`World.Mass`): `matter`, a material
with a density, when the material is a color (`paint` of steel), and
`skin`, the thickness of a wall (m, 0.0001 to 0.1): the shape is then a
skin of that thickness, not a solid (a culm of bamboo, a tube of steel, a
panel).

| Shape | Its data |
|---|---|
| `box` | `from` and `to`: two corners. |
| `cylinder` | `radius`, and `length` along z from 0. |
| `sphere` | `radius`. |
| `prism` | `loop` (points `[x, y]`) and `length` along z from 0. |
| `lathe` | `profile` (points `[r, z]`): it turns around z. |
| `tube` | `line` (points `[x, y, z]`) and `radius`. |
| `loft` | `rows` (each `[a, low, high, half_width, power]`: a superellipse; power 2 is an ellipse, 4 a box with round corners), `along` (`y`, the default: `a` is y, low and high in z; or `z`: `a` is z, low and high in y), `x` (the center). A panel, a seat, a lamp. |
| `body` | `rows` along y, `arches` (`[y, z, radius]`: the bottom goes over each wheel), `step` (between two sections, 0.1 m), `x`. The body of a car (`World.Vehicles.Body`). |
| `arc` | `center` (`[y, z]`), `radius`, `from` and `to` (degrees from up, to the front), `steps`, `half_width`, `half_height`, `power`. A fender over a wheel. |
| `rings` | `rings`: lists of points, each with the same count, joined in order. |

The options of each shape (plan 0002, D5): `sides` (3 to 128: the
points of each ring), `smooth` (0 to 3 steps), `round` (the round edges
of a box: 0.01 to 0.49), and `ring` (`true`: a lathe whose profile is a
closed loop, a tire or a chainring).

A node has a `name` and holds a part (`part`) or an item of another
blueprint (`item`: an order with only `blueprint` and `options`: a model
of the catalog, a person, an animal, a drawing). Each node but the root
connects its port `port` to the port `at` of the node `to`, which comes
before it. A port is the name of a port of the part or of the item (a
person has `grip_r` and the others: a node can be in a hand), or a port
in the data (`at`, `axis`, `up`); the origin by default. A port in the
data with no `up` (or with an `up` along its `axis`), of a node or of a
part, has the `up` of the origin port: y to the front, or z when the
axis is along y, as the frame of an edit. So a node on a port in the
data with the same axis as its own port gets no turn. (The frame of a
shape with no `up` takes any direction at a right angle to its axis.)
The place of a node (its `at` and its `port` in the data) is within
1,000 m, as the points of an edit, so a large model can have a part far
from its middle: a house at the stern of a ship of 300 m. A node can have
a `turn` (degrees) and an `offset` (meters), and be a `joint`: `kind`
(`hinge` or `slide`), `role` (`crank`, `door`, `drawer`, `handle`,
`knob`, `lid`, `open`, `pedal`, `recline`, `slide`, `spin`, `stand`,
`steer`, `suspension`, `vane`, `wheel`) and `limits`; a joint of the
role `spin` can have a `rate`, the turns in each second (more than 0, at
most 100), which the GLB and the parts list give (`rates`).

A node that is not the root can be a copy (plan 0020): a `tint`
(`#rrggbb`) multiplies the color of each part of its part or its item,
a `scale` (0.1 to 10, the same on each axis) changes its size at its own
port, and `share: true` puts its parts in nodes of their own that share
their meshes ("GLB", "The copies"). They are data of the node, not of the
part: a part keeps its key, so a street of ten houses in ten colors has
the parts of one house. They are for the part or the item of the node
only: a port of the node moves with its scale, and a node on that port
keeps its own size and tint. A copy in a copy (a node with a tint in the
drawing of an item with a tint) has the product of the tints and of the
scales. The mass of a copy goes with the cube of its scale. A person or
an animal in a copy keeps the colors of its body (the tint is for the
parts). In a repeat, `"tint": "#{c}"` gives each copy a tint from its
value (`"in": ["c0392b", "2980b9"]`, and the name `"house_{c}"`).

A node can also be an element that a person of a trade makes with a
skill (`World.Skill`, `World.Skills`): `skill` is `{NAME: data}`, with
the data of the skill. Each skill checks its data (each error with its
path). The keys of such a node:

| Key | What it is |
|---|---|
| `skill` | One skill and its data: `{"shell": {"height": 32.0, "hollow": true}}`. |
| `trade` | The trade of the person that makes it (`mason`, `caster`, `sculptor`, `smith`, `surveyor`, `builder`, and the trades of the kinds); the trade of the skill by default. |
| `from` | The nodes whose data it takes: the shell takes the figure and the robe. |
| `after` | The nodes that it comes after, as on a real site (the rail after the cast). |

A drawing can repeat a node: `{"repeat": {"for": NAME, "in": [values]},
"node": {...}}`, or `"in": {"count": n}` (1 to n, at most 128). Each value
gives a copy of the node: in it, `{"var": NAME}` is the value, and
`{NAME}` in a text is the value as a text (`"course_{floor}"`). A repeat
can hold a repeat (`"wall_{side}_{floor}"`). The copies are tasks that
people do at the same time: the floors of a house, the courses of a wall,
the pours of a cast, the wheels of a vehicle. `{"repeat": ..., "item":
X}` in any other list gives copies of X (the names of the pours in a
`from`), and `{NAME-1}` in a text is the value less one
(`"slab_{floor-1}"`). The check expands the repeats first, so the paths
of its errors are in the copies; the fill of a blueprint puts its params
before and after the repeats (`{"param": "finish_{side}"}`).

A node can give its work on a site (plan 0006, `World.Site`):
`"work"`, each work of `priv/standards/site.json` (`concrete`, `formwork`,
`scaffold`, `rebar`, `render`, `carve`, ...) to its amount in the unit of
the work, and `"cure"`, the wait after it (`lift`, `strip`, `set`). Each
`{"product": [...]}` in a value is the product of its numbers, so an
amount follows the options (`{"product": [0.123, {"param": "height"},
{"param": "height"}, {"param": "wall"}]}`: the concrete of a band of the
cast of a statue). The days of a task are the amounts over the rates of
their crews.

A node can name the node whose task takes it down on the site
(`"down"`, plan 0006, D9): when that task is done, its element goes
(`element_removed`). The statue has the stages of a site as nodes: the
scaffold of each band (`scaffold_N`, down at `unscaffold`), its forms
(`form_N`, down at `strip_N`), and the band in rough grey concrete after
its pour (`pour_N`, down when the statue in washed stone is set), each
temporary. With the method of today the site has a tower crane
(`crane`, the skill `crane` of a rigger: a lattice mast on a block,
its jib 8 m over the top of the statue, a counter jib, the cab and the
line of the hook), up after the base and down after the scaffold
(`crane_down`). A node with `"only": [A, B]` is in the drawing when A
is B: the crane has `"only": [{"param": "method"}, "today"]`.

A node with `"temporary": true`, or whose skill gives `"temporary" =>
true` in its data, is not in the model: the people make it, and the
stream shows it (the bricks under a render, the render under the paint).

A skill gives the part of its node (or nothing: a node of data only,
which is not in the model), its data for the nodes that take it, and
extras for the model, which go in in the order of the nodes. A node
with no `to` goes to the root; a node to a node with no part goes to the
parent of that node, or to the root. The root is the first node with a
part. Each node waits for its parent, its `after` and its `from`, and no
node waits for itself (a graph with no cycle: `:graph` of Erlang/OTP).
In a construction (`World.Construction`), each node is one task: the
person of its trade runs the skill, and the element goes to the
watchers when the nodes before it are made. With no world,
`World.Drawing.build/1` makes the nodes in the order of their waits.

A clip has a `name`, a `length` in seconds and `keys`: each a time `t`
and the values of some `joints` of the drawing. Between two keys a value
goes in a line; a hinge turns at most 179 degrees between two keys (the
shortest turn). The times of the keys go up.

```json
{
  "blueprint": "drawing",
  "options": {
    "drawing": {
      "name": "lamp",
      "parts": {
        "base": {
          "shapes": [{"cylinder": {"radius": 0.08, "length": 0.02}, "material": "metal"},
                     {"tube": {"line": [[0, 0, 0], [0, 0, 0.4]], "radius": 0.008}, "material": "metal"}],
          "ports": {"top": {"at": [0, 0, 0.4], "axis": [1, 0, 0]}}
        },
        "shade": {
          "shapes": [{"lathe": {"profile": [[0.03, 0], [0.1, -0.12], [0.098, -0.12], [0.028, 0]]}, "material": "white"}],
          "ports": {"pin": {"at": [0, 0, 0], "axis": [1, 0, 0]}}
        }
      },
      "nodes": [
        {"name": "base", "part": "base"},
        {"name": "shade", "part": "shade", "to": "base", "at": "top", "port": "pin",
         "joint": {"kind": "hinge", "role": "knob", "limits": [-45, 45]}}
      ],
      "clips": [{"name": "nod", "length": 2, "keys": [{"t": 0, "joints": {"shade": -30}}, {"t": 1, "joints": {"shade": 30}}, {"t": 2, "joints": {"shade": -30}}]}]
    }
  }
}
```

The check gives each error with its path
(`options.drawing.nodes.2.at`: "is not a port of the part"). The limits
keep a drawing small for the builder at the edge: 64 parts, 256 shapes
in all, 128 nodes, 64 points in a list, 8 clips of 64 keys, points
of a part within 50 m, the place of a node within 1,000 m, and 3
drawings one in the other.

## The files of a model

The build (`mix world.build`) writes:

| File | Content |
|---|---|
| `priv/models/NAME.glb` | the near level |
| `priv/models/NAME.mid.glb` | the mid level |
| `priv/models/NAME.far.glb` | the far level |
| `priv/models/NAME.parts.json` | the list of the parts |
| `priv/models/NAME.stl` | the print (step 9) |
| `priv/models/NAME.vox` | the voxel version, when the model asks for one (step 8) |

The build gives the same bytes for the same model.
`mix world.build --check NAME` builds a model again and compares. The
files of `priv/models` are always the build of the code: CI checks the
whole catalog at each commit, in parts at the same time (`--part I/N`),
and also fails on a file of a model that is not in the catalog. The
check of the shape (`node scripts/shape.mjs`) gives, for the mid and the
far level of a model, the 95th percentile of the distances from points
on the level to the surface of the near level (a part that the level has
and the model has not: a spike, a dent), and from points on the near
level to the surface of the level (a part that the level lost: a
chimney, a step); 20,000 points on each surface, the same at each run.
With `--base REV` it compares each model with a changed file to its files
at REV, and fails when a number grows by more than 20 % and by more than
2 cm. It measures the near level too: the near level of the work tree
against the near level at REV, in both directions, with the same rule
(from 0: it fails when a number is more than 2 cm). A
project that needs a model asks World to build it (`docs/factory.md`).
The tests of the rules use small models of their own
(`test/support/fixtures.ex`).

## GLB

- **The axes.** glTF has +Y up and the front of a model to +Z, with the
  right hand. The writer takes a point (x, y, z) of World to
  (-x, z, y) of glTF. This is a turn, not a mirror, so the order of the
  corners of each triangle stays.
- **The nodes.** The root node has the name of the model. Each joint is a
  node, a child of the node of its parent joint, with the point of its
  port as its translation. Its parts have points relative to that point.
  `extras` of a joint node gives `role`, `axis`, `kind` and `limits`.
  An engine turns or moves the node along `extras.axis`. The axis is in
  the axes of the joint node itself, not in the axes of its parent: it is
  always `[0, 1, 0]` (the frame of the node turns the axis of the port
  to y). A joint of the role `spin` with a `rate` (the turns in each
  second: a rotor, a propeller, a radar) has `rate` too, and the scene
  has `rates` (each such joint by its name). A joint node of a part that
  is in more than one node of a drawing (a copy: `propeller_1` and
  `propeller_2`) has `part`, the name of that part, as each part of the
  parts list has (`docs/factory.md`, "The parts of a model").
- **The animations.** Each clip is an animation with `LINEAR` samplers.
  The channels of a clip with the same times share one accessor of the
  times (plan 0021, R7), and a channel whose value does not change in the
  clip (the fingers of a hand that hangs in a walk) has one key, at the
  first time of the clip. A walk and a routine have their numbers in the
  `extras` of the animation.
- **The meshes.** One mesh for each node, with one primitive for each
  material.
- **The copies.** A mesh of 100 triangles or more that is in a model
  more than once (a wheel, the two shoes of a pair) is in the file once.
  Each part with it is a node of its own, a child of the node of its
  joint, with the frame of the part; the nodes share the mesh. 16 copies
  or more of a smaller mesh in the node of one joint (a brick, a bolt)
  are one node with instances (below). A part of a copy of a drawing (a
  node with a `tint`, a `scale` or `share: true`, and each part of its
  item: plan 0020) is always a node of its own, and shares its mesh with
  each other part with the same mesh. Its node has the tint in
  `extras.tint` (`#rrggbb`: an app multiplies the color of the mesh by
  it, as `review/scene.js` does) and the scale in its `scale` (times
  the -1 on x of a mirror). The other parts go into the mesh of the node
  of their joint, at their places: an app that draws each node alone
  draws fewer nodes, and an app that draws instances gets the copies.
- **The mirrors.** A part from `World.Mirror.part/2` keeps the meshes of
  its source (`mirror`). Its node has the mesh of its source and a
  `scale` of `[-1, 1, 1]`: an app turns the faces of the node over, so
  the outside stays outside. Its mass, its checks and its list of the
  parts use its own meshes.
- **The instances.** 16 copies or more of one mesh, with one scale, in
  the node of one joint (a wall of bricks) are one node with
  `EXT_mesh_gpu_instancing`: a `TRANSLATION` and a `ROTATION` for each
  copy, and `extras.count`. When a copy has a scale or a tint (plan
  0020), each copy also has a `SCALE`, and a `_COLOR_0` (its tint in
  linear values, as `COLOR_0`; white for a copy with no tint).
  three.js (0.169) and gltf-transform read it, and three.js draws
  `_COLOR_0` as the color of each instance. An app that does not read it shows one copy: Godot (4.x) does not
  read it yet (the proposal godot-proposals 8787). For such an app,
  build with `instances: false` (`World.Build.scene/2`): a node for each
  copy. A replay file (`split: true`) has no instances. The writer takes only the visible faces of a Wings mesh: the
  core of Wings closes an open shape with hidden faces (holes). A flat
  face (a hard edge) has the normal of its face; a smooth part has the
  normal of each vertex.
- **The look of each point** (a level of a sculpture with a budget and
  no bake, "The look of a level with no maps"). `COLOR_0` has four
  floats (linear): the color, and how open the point is in the alpha
  (from 0 to 1), or three floats with `"occlusion": "color"`.
  `_FINISH` is a `VEC2` of the component type `UNSIGNED_BYTE` (5121),
  `normalized`, with the numbers in this order: the roughness and the
  metal, each from 0 to 1 (0 to 255 in the byte). `_LIGHT` (when a point
  of the primitive has light) is a `VEC3` of the same component type,
  `normalized`: the red, the green and the blue of the light of the
  point, in linear light (as `COLOR_0`), from 0 to 1. Each element of an
  attribute starts at a multiple of 4 bytes, so each of the two buffer
  views has a `byteStride` of 4 (the bytes of the element, and bytes of
  nothing). Godot does not read them (plan 0020, Q4): a project reads
  them in its own import. **What the import of a project reads:**
  - `COLOR_0`: the color of the point (red, green, blue), and in the
    alpha how open the point is (the occlusion: it multiplies the light
    of the sky and of the room, not the sun);
  - `_FINISH`: the roughness and the metal of the point;
  - `_LIGHT`: the light that the point gives (an emission, added to the
    light of the surface; not the color times a glow). A project makes it
    weaker by day and turns it off with no power: one multiply. With no
    `_LIGHT`, the points give no light.

  A level with a bake has the same in its maps: the color, the finish
  image (the occlusion, the roughness, the metal) and the glow image (the
  light, in sRGB: an `emissiveTexture`).
- **One atlas** (plan 0020, D12 and D13). An order with `"atlas": true`
  (next to `blueprint` and `options`) puts the images of the bakes of the
  parts of its model into one atlas (`World.Atlas`), in the GLB of each
  level; a set with `"atlas": true` puts the images of all of its
  variants into one atlas at each level (`docs/factory.md`, `POST
  /sets`). In the atlas:
  - a material of a bake (an image of color with no repeat, and its other
    maps of the same side) goes into the atlas. The materials with the
    same other values (the color, the alpha, the occlusion) become one
    material, `atlas` (and `atlas_2`, ... for other values): one draw
    call for each. A material with no image (glass, a plain color) and a
    texture that repeats or a photo stay as they are (in a set, each of
    their images is a file of the set, below);
  - the finish of a material of the atlas (plan 0022, D2): when a member
    of its group has a finish image, the material refers to the finish
    image of the atlas, with the factors of roughness and metal 1. When
    no member of its group has a finish image, the members with the same
    roughness and metal are one group, and the material has their
    roughness and their metal as its factors, with no finish image (in
    glTF a factor with no texture is the value of the surface: a factor
    of 1 with no texture is a full metal). A member with no roughness or
    metal has 0.6 and 0.0, as its texel in a finish image. A level where
    no member has a finish image has no finish image: in a set of `man`
    and `woman` of the catalog, each material of the atlas at mid and far
    has the factors of its members (the roughness 0.75, no metal: a
    measure of the files of plan 0022);
  - the atlas has one image of each map: the color, the normal, the
    finish and the glow, each when a part has one (the color always). A
    part with no map of a kind has its values there: a flat normal, the
    finish of its factors (the occlusion 1), and black for the glow (no
    light). The materials with the same images share one square;
  - each image is a square with a side of a power of 2, at a multiple of
    its side in the atlas, the largest first (a buddy allocation), in the
    smallest square of a side of a power of 2 that holds them: so a level
    of the mipmaps never mixes the texels of two images, and the fill of
    the empty texels of each chart ("The maps of a sculpture") stays at
    its border. Over 8192 texels on a side, each image goes to half of
    its side until they fit;
  - the UV of each point goes to the place of its image in the atlas, and
    in a node the primitives of one material become one primitive.

  **What the import of a project reads:** the same material and the
  same images as a GLB with no atlas; a project that draws the copies of
  many models with one material (a `BatchedMesh` of three.js, a
  `MultiMesh` of Godot) takes the material `atlas` of one of them for
  all. The GLB of a variant of a set refers to the images of the atlas by
  their URLs (`uri`, relative to the GLB: `../SET.far.color.png`), not in
  its own bytes: a project loads each image one time. An image of a
  material out of the atlas (a photo, such as the skin of a person, or a
  texture that repeats) is one file of the set too (plan 0022, D3):
  `SET.photo.SHA.EXT`, with the SHA-256 of its bytes (64 hex digits) and
  the extension of its type (`png`, `jpg` or `ktx2`), with no level: the
  members and the levels with the same image have one file, and each GLB
  refers to it by its URL (`../SET.photo.SHA.jpg`). So the GLB of a
  variant of a set has no image in its own bytes.
- **One draw call** (plan 0023, R1). An order or a set with `"draws":
  "one"` has one mesh for all its parts at each level (`World.Draws`),
  for a crowd or a phone. The default (`"each"`) has a primitive for
  each role of each node. The file has:
  - one primitive with the material `opaque`, and a second one with the
    material `transparent` when the model has glass. A model that has no
    more than that stays as it is;
  - one skin. Each joint, each bone and each node of a clip is a bone of
    it, and stays a node with its name, its place in the tree and its
    extras. A part that does not move is on the root. A node that had
    only a mesh (`front_wheel/tire`) is not in the file. The mesh is on
    the node `NAME_mesh`. A model with no node that moves has no skin,
    and its mesh is on its root;
  - the color of each point in `COLOR_0`: the color of the role, times
    the color of the point, times the tint of the copy. A photo or a
    texture that repeats (the skin of a person, the coat of an animal)
    is not in the file: its color is in the points. At near this is not
    enough for a face: use it for mid and far;
  - the roughness and the metal of each role in one small image
    (`metallicRoughnessTexture`, 4 by 4 texels for each finish), and the
    images of a bake with it in one atlas. A model with one finish has
    the two factors and no image;
  - each shape of a face with its name. When two meshes of the model have
    a shape of one name, the second has the name `NODE/NAME`.

  `_FUR`, `_FUR_DIR` and `TEXCOORD_1` are not in the file. **What the
  import of a project reads:** in three.js, the bone
  `getObjectByName('front_wheel')` turns as before. In Godot the nodes
  are bones of one `Skeleton3D`: use `find_bone("front_wheel")` and
  `set_bone_pose_rotation`. With `"atlas": true`, all the models of a set
  have the same material and the same images.
- **A compressed file** (plan 0023, R5). An order or a set with
  `"compress": "meshopt"` has its meshes and its clips compressed
  (`World.Compress`, `World.Meshopt`). The GLB has
  `EXT_meshopt_compression` and `KHR_mesh_quantization` in
  `extensionsUsed` and in `extensionsRequired`. The nodes, the materials,
  the numbers of the accessors and the images are those of the file with
  no compression. The limits:
  - a point moves by half of a step at the most on each axis. The step is
    a power of 2: 1/16384 to 1/32768 of the longest side of the meshes,
    and 1 mm at the most (a person: 0.06 mm; a car: 0.25 mm; a street:
    1 mm). It is
    the same for all the meshes of the file, so two meshes that touch
    still touch. `POSITION` stays floats: a node gets no new scale;
  - `NORMAL` and `TANGENT` are numbers of 16 bits, at 0.3 degrees of the
    first ones. `COLOR_0` has four numbers of 16 bits, `WEIGHTS_0` and
    `JOINTS_0` have numbers of 8 bits (16 bits for the bones of a skin
    with more than 256);
  - a UV has steps of 1/8192, a time 1/8192 s, a move of a bone or of a
    shape 1/16384 m, and a turn is at 0.02 degrees of the first one;
  - a triangle can start at another of its corners. Its side stays;
  - a list that is not smaller stays as it is.

  **What the import of a project reads:** in three.js, give the decoder
  to the loader: `loader.setMeshoptDecoder(MeshoptDecoder)`, from
  `three/addons/libs/meshopt_decoder.module.js`. Godot 4.8 does not know
  the two extensions: copy the add-on `godot/addons/world_meshopt` into
  the project (its `README.md`). A viewer that does not know the
  extensions refuses the file, so this is never the default. Use it for
  a file of 50 KB or more; the images do not get smaller (for them,
  `"atlas"` and `"draws"`).
- **The images of KTX2** (plan 0020, D14). An order or a set with
  `"images": "ktx2"` has its images as KTX2 files with Basis Universal
  (`World.KTX2`): the GLB has `KHR_texture_basisu` in `extensionsUsed`
  and in `extensionsRequired`, each texture gives its image in
  `extensions.KHR_texture_basisu.source`, and the image has the type
  `image/ktx2`. A file has the blocks of UASTC (`World.UASTC`: 16 bytes
  for 4 by 4 texels, the modes 8, 5 and 14) of each level of the
  mipmaps to 1 by 1, each level supercompressed with Zstandard. Its data
  format descriptor gives sRGB for the color and the glow images, and
  linear for the normal and the finish images. An image whose sides are
  not multiples of 4, or that is not RGB or RGBA, stays PNG. **What the
  import of a project reads:** a loader with a transcoder of Basis
  (three.js: `KTX2Loader` with `setTranscoderPath`, as
  `review/scene.js` does; for Godot, the import of the project must read
  `KHR_texture_basisu`: I did not try it) makes the blocks into the format of its GPU (BC7 on a
  desktop, ASTC or ETC2 on a phone). On the GPU an image then takes 1
  byte for each texel (with its mipmaps, 4/3 of that), where a PNG
  takes 4. With no transcoder, the GLB does not load.
- **The materials.** One glTF material for each role, with the values of
  the palette. Its name is its role. A material can have a color
  texture and a normal texture (each can repeat, with
  `KHR_texture_transform`), a sheen (`KHR_materials_sheen`) and a
  specular factor (`KHR_materials_specular`); `extensionsUsed` lists the
  extensions that the materials and the nodes use. A primitive of a material with a
  normal texture has a tangent for each point (`TANGENT`: the direction
  of +u, and the sign of +v), from its UVs.
- **The data of a wall.** A model with `"surface" => %{"corners" =>
  [[x, y], ...]}` in its extras (the vertical edges of the building in
  plan) gets the data of `World.Surface` on each point: `TEXCOORD_0` in
  meters (a box projection on the axis of the normal), `TEXCOORD_1` the
  height over the ground and the horizontal distance to the nearest
  corner in meters, and `COLOR_0` (four floats, linear) with red = the
  height / 32 m and green = the distance / 4 m (each 1 at most), blue 0
  and alpha 1. These are numbers for a shader (the damp at the bottom of
  a wall, the streaks at its corners), not colors. Each wall has points
  at its corners, 4 m from them and at its middle. A node with
  instances has no data.
- **The collision boxes.** A model with `"collision"` in its extras (a
  house) has a node for each box, a child of the root (or of the node
  that the box moves with), with the name `NAME-colonly`: Godot makes a
  collision shape of such a node and shows no mesh. The mesh is a box
  of the role `collision`; `extras.collision` is `"box"` and
  `extras.size` its size in glTF. The size of the model and its
  triangles do not count them.
- **The shapes for the physics** (plan 0023, R6). An order or a set with
  `"collision": "hulls"` has a convex shape for each part of the model
  (`World.Hulls`). A model with collision boxes of its own keeps them.
  Each shape is a node with the name `NAME-convcolonly`, or
  `NAME_1-convcolonly`, `NAME_2-convcolonly` when the part has more than
  one: `NAME` is the node that it is a child of. `extras.collision` is
  `"hull"`, and the mesh has the role `collision`. The rules:
  - **A shape moves with its part.** Each joint, each bone and each node
    of a clip has shapes of its own: a wheel, a door, a fork, the arm of
    a person. A very small one (a finger, a lever) is in the shape of the
    part that holds it. With `"draws": "one"`, the shapes are on the
    bones of the same names.
  - **How many.** A bone has one shape. Another part has one for each
    piece that is apart (the top and the legs of a table), and more for a
    piece with much empty space round it (the two wings of a hotel, the
    seat and the back of a chair): 16 at the most. A model at far has 9
    on average, with 300 triangles in all.
  - **The limits.** A point of the part is out of the shapes by about 1 %
    of the length of the shape at the most. A sheet or a wire has a
    thickness of 1 cm. The size of the model and its triangles do not
    count the shapes.

  **What the import of a project reads:** Godot 4 makes a `StaticBody3D`
  with a `ConvexPolygonShape3D` from each node, on the part or on the
  bone (`BoneAttachment3D`), and shows no mesh. For a body that moves
  (`RigidBody3D`, `VehicleBody3D`), take the `shape` of each
  `CollisionShape3D` into your body. In three.js, hide each node with
  `userData.collision`, and give the points of its mesh to the physics
  (`RAPIER.ColliderDesc.convexHull(points)`).
- **`extras` of the root.** `name`, `kind`, `size` (the box), `sources`,
  `level` (`near`, `mid` or `far`).
- **The check.** The Khronos glTF validator checks each file in CI: no
  error and no warning.

## The list of the parts

`NAME.parts.json` lists each part once, with its count, its kind, its
params, its sources and, when it has one, the mass of one (`mass`, in
kg: the volume of each closed mesh times the density of its material,
`priv/standards/materials.json`; a part with an open mesh or a material
with no density, a paint or a color, has no mass), in a fixed order.
A model with a walk has `animations` too: for each clip with numbers,
its `name` and the numbers of the extras of its animation in the GLB
(`speed`, `stride`, `cadence`, `contacts`):

```json
{
  "name": "honda_vision_110",
  "parts": [
    {"name": "bolt_m10x180", "kind": "bolt", "count": 1, "params": {"thread": "M10", "length": 0.18}, "sources": ["ISO 4014"]},
    {"name": "tire_80_90_14", "kind": "tire", "count": 1, "params": {"code": "80/90-14"}, "sources": ["ETRTO"]}
  ]
}
```

A model with ports for small parts (a house on a lot, W18 of Vũng Tàu)
also has `ports`: the places where an app puts the small parts of a
MultiMesh. They are in the axes of the GLB (glTF: +y up, the front to
+z), in meters. Each port has its `kind`, its `position`, its `normal`
and the `size` of the thing on it (across, up, and out of the wall; for
a port that looks up: across, up, and along the lot). A port on a wall
is at the middle of the thing on the face of the wall; a port that looks
up is at the middle of the base of the thing. The kinds: `ac` (an
outdoor unit, with its `floor`), `rail` and `pot` (a balcony, with its
`floor`), `sign` (with `text`, the size of the text), `number` (the
plate of the house number), `altar` (the altar of the earth god on the
floor inside the door, with `facing`), `water_tank`, `dish`, `antenna`,
`laundry` (on a flat terrace only), and `wire` (where the cables from the
power poles come to the front). The GLB does not have them.

```json
{"kind": "ac", "floor": 1, "position": [0.8, 6.75, 8.0], "normal": [0.0, 0.0, 1.0], "size": [0.7, 0.55, 0.28]}
```

## Wings files

- A shaped part is one `.wings` file. Each object of the file is a shape
  of the part. The name of each material is its role.
- `World.Wings.read/1` is strict: a file from a person is data, never
  code. It decodes the term with `binary_to_term(Bin, [:safe])`, after it
  loads the names that a valid file can have (the atoms of Wings and of
  `wpc_world`). It refuses a file with any other name, a file larger
  than its limit, and a term that is not a Wings file.
- `World.Wings.write/2` writes a part as a `.wings` file that Wings 3D
  opens.
- Before a mesh goes into the core of Wings, `World.Mesh.clean/1`:
  - merges the points at the same place,
  - removes the faces with no area,
  - gives the faces of each connected piece the same order of corners,
  - splits a point where two fans of faces meet at that point only,
  - splits an edge that has more than two faces.

  The core of Wings cannot hold the last two: without the clean-up, a
  mesh becomes many small objects.

## Voxel models

A voxel model is a grid of blocks, for Tre. It is a separate kind of
model, because the winged-edge mesh of Wings cannot hold two blocks that
touch only at an edge or a corner.

- The file is MagicaVoxel `.vox`: a grid of up to 256 blocks on each
  side, and a palette of 255 colors. [Goxel](https://goxel.xyz/) (free,
  open source) and MagicaVoxel open it.
- A voxel model gives a material role to each color of its palette, in
  `NAME.vox.json`. Tre maps each role to a color of its own palette.
- **The voxel maker** (`World.Voxel.from_model/2`) makes the voxel
  version of a model at a size of a block. A block is full when its
  center is in a closed part, or when a thin part (a sheet, a leaf)
  goes through it. The block takes the role of the part that fills the
  most of it.
- **The stamp of Tre** (in Tre, step 8) writes a `.vox` model into the
  fine grid of Tre at a place and a turn of 90°.
