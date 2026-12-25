# 0024 A person at the edge: the order of a person fits the memory of the factory

Status: Done (2026-12-25). R1 to R4 are done, with their tests (section 8).

## 1. Goal

An order of a person or of a traveler gives its file at far and at mid from the live factory, with no error 422. Phượt asks for two such files on each view of its map, and each game with people needs them.

This is the open part of the fault F4 (`docs/factory.md`) that plan 0023 measured (M7).

## 2. What I measured (2026-12-24 and 2026-12-25)

The edge has one VM in an isolate of 128 MB. `World.Guard` stops a build when the VM uses more than `WORLD_MEMORY_MB` (60 MB). I measured with `wrangler dev`, beam.com 0.1.0-rc.7, a limit of 400 MB, and a look at `:erlang.memory/0` and at the largest processes at small steps in the build (a copy of World for the debug, not in the repository).

- **M1. The peak.** A VM at rest uses 27 MB. A person at far has a peak of 64 MB, and the next one (a woman of 62) of 66 MB. So the guard stopped each person.
- **M2. The code.** The first order of any blueprint loads the modules of the blueprints: 8.8 MB. Two modules have half of that, as terms in their literals: `World.Drawing.Catalog` (each drawing of the catalog, 4.2 MB) and `World.Animals.Space` (the shape space of the wolf, 2.1 MB). A person needs none of the two.
- **M3. The data of MakeHuman.** After one person, 13.2 MB stay in memory: 10.5 MB of terms (the points, the faces and the fits of the body and of the clothes), and 2.7 MB of the text of the files. The text stayed because the name of a group is a part of the binary of its file: a name of 4 bytes kept the full text.
- **M4. The build.** The heap of the build of a person at far is 13 to 16 MB. The largest steps: the list of the weights of the skin (3 MB of terms, made again for each person), the parts of the clothes that hang free (`cut` and `loose`), and the two lists of the normals of each mesh.
- **M5. The message.** The model goes from the process that makes it to the construction as a message, and a message copies a term with no sharing. The plan of the construction had the model a second time (`work`, a field that no code read).

- **M6. The data adds up.** Each different garment and each hair stays in the VM. Six persons in different clothes leave 14 MB of them, in the packed form too. With a lower peak alone, a VM gave 5 of 16 files, and refused each order after the third person.

## 3. Out of scope

- The near level of a person at the edge. It takes 68 MB at its peak (before: 88 MB), and the memory of WebAssembly, which never gets smaller, goes to 129 MB: over the limit of the isolate. The guard must refuse it (section 8).
- A higher `WORLD_MEMORY_MB`. A VM whose memory of WebAssembly went over about 71 to 83 MB often ended later (`docs/factory.md`, "Three orders at one time, with the record"). The limit protects the other callers.
- A change of the look of a person: each file keeps its bytes.

## 4. Decisions

| # | Decision | Why |
|---|---|---|
| D1 | The mesh, the fit and the weights of a person stay in memory as packed binaries (`World.People.Mesh`, `World.People.Fit`, `World.People.Weights`), with floats of 64 bits. | They take a third of their terms or less, and a binary is not in a heap that the collector copies. Floats of 64 bits are the same numbers as in the file, so each file of a model keeps its bytes. Floats of 32 bits would take half of that, and change each file. |
| D2 | An index of a point has 16 bits. A mesh with 65,535 points or more raises an error. | The largest mesh (the base mesh) has 19,158 points, and `World.People.Thin` keeps each asset small. |
| D3 | The parse of a file goes line by line into the packed form, and copies each name. | A list of the 60,000 lines of the base mesh is the largest heap of the first person of a VM. A name that is a part of the text keeps the text. |
| D4 | The two large modules keep each drawing and each space as one compressed binary, and make the terms for the caller that asks. | A module is in memory for ever, and most orders need none of the two. The decode of the largest drawing is short against its build. |
| D5 | A target of the body moves the points of the body along the packed data, with no list of the target. | The list of a target takes more memory than the points. |
| D6 | A plan has the names of its items, not the items. | A message copies the model one time for each place that has it. |
| D7 | Before a build, the guard drops the data of the items and of the targets when the VM uses more than two thirds of its limit (`World.People.Data.forget/0`). | The next person that needs an item reads it again: a person in new clothes often takes 2 s at far. The data that each person needs (4 MB) stays: the first person of a VM takes 4 s, most of it for that data. A list of the last use of each item would need a write at each read. |
| D8 | A full collection runs after each large step of a build of a person (`World.Detail.collect/1`), at each level. | It is the rule of F4, part 1. It had only the steps of the near level. |

## 5. Requirements

- **R1.** The modules of the drawings and of the shape spaces take less than 0.5 MB each in the VM.
- **R2.** The data of MakeHuman that stays in memory between two builds takes a third of what it took, and no text of a file stays.
- **R3.** At the edge with `WORLD_MEMORY_MB` 60, a VM gives the file of a person and of a traveler at far and at mid, also for persons in all the clothes of the factory one after the other.
- **R4.** The bytes of each file stay the same: 134 files of persons (each garment, each hair, the kit, the travelers), and each file of the catalog. The full suite has a coverage of 100 %.

## 6. Steps

1. R1 and R2. 2. R3. 3. R4, the documents, CI and the check of the catalog.

## 7. Questions

None is open.

## 8. Results

The peak of the memory that the VM uses (MB), in one VM, one order after the other, with `main` at 7ffb73b and with this plan. The limit is 60 MB. The bytes of each file are the same.

| Order | Before | After |
|---|---|---|
| `person`, far (the first order of the VM) | 63.9 | 50.1 |
| `person` (a woman of 62), far | 66.3 | 46.0 |
| `traveler` on the motorbike, far | 69.3 | 48.9 |
| `person`, mid | 70.0 | 49.6 |
| `traveler` on the motorbike, mid | 71.7 | 55.3 |
| `person`, near | 88.2 | 67.8 (refused) |
| At rest, after these six orders | 58.2 | 43.4 |
| The size of the memory of WebAssembly, after the five orders at far and mid | 111 | 76 |

- **The modules** (R1): the drawings take 0.14 MB (before: 4.2 MB), the shape space of the wolf 0.11 MB (before: 2.1 MB). The decode of all the drawings together takes 6 ms on a computer.
- **One VM, many persons** (R3). The unchanged edge of the branch (`wrangler dev`, `WORLD_MEMORY_MB` 60) made 17 persons, with each garment and each hair of the factory one time, at far and at mid, one after the other: 34 of 34 files. The VM uses 38 to 42 MB between two builds, and its size is 80 MB at the end. A file takes 1.1 to 7.8 s. Travelers in the car, on the motorbike and on the bicycle come too (8 of 8 files). An order at near gets 422, and the next order at far gives its file.
- **A group.** The whole file of the blueprint `exercise` (7 people) gets 422 at far and at mid. Its parts list and each of its 7 persons come, at the two levels (14 of 14 parts, 1.4 to 3.8 s each).
- **The same bytes** (R4). 134 files of persons have the same hash as with `main`: each garment, each hair, the travelers and the parts of the kit. The builds of these files take 100 to 119 s in all (before: 130 s).
- **What stays open.** The near level (section 3): the largest part of the peak is the figure (8 MB of terms) in the process that writes the GLB, and the tangents of the skin. And the size of the VM goes to 80 MB with many persons, 100 MB after an order at near. The live VM can end at such a size with no failed build (`docs/factory.md`, "Three orders at one time, with the record"): then the next request starts it again.

## 9. After the deploy: the log of the node

The live factory made all 14 test files of persons and travelers. Two hours later it refused travelers again, after one request for `/events`. The page of the world asks for `/events` at its start, so each visitor did this.

- **The cause.** The process of the log read the whole past from the store (10,000 events, 3 MB of text) as terms in one list. It took 11 MB, and it kept them. The VM used 50 to 52 MB between two orders, and 3 of 4 files of travelers got 422.
- **A gap.** One read of the store gave at most 10,000 events, from the oldest one. The live log had 12,707 events: the stream sent the oldest 10,000 and the 332 of the memory, and 2,375 events between them were missing.
- **The correction.** `World.Log.Server.past/2` is a lazy stream: the process that calls reads the store in pages of 500 events, then the events of the memory. The process of the log keeps no copy. `specs/Stream.tla` has the pages, and the fault model `MCStreamPage.cfg` finds the gap.
- **The result** at the local edge, with the live log in its store: all 12,708 events come with no gap. After them the VM uses 28.6 MB (before: 38.5 MB), and its size is 34 MB (before: 65 MB). With three open streams, new orders of a person and of a traveler come at far and at mid (4 of 4 files; the VM uses 43 to 46 MB).
