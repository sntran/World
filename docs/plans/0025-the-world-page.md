# 0025 The world page: its places, its last events, and a log that keeps each event

Status: Done (2026-12-25). R1 to R4 are done, with their tests (section 8). The live factory has them since the merge 2a52829.

## 1. Goal

A visitor of https://world.mkfifo.com sees the places of the yard again, with the hill of Núi Nhỏ, and gets the last events of the factory in place of all of them. The log of the factory keeps each event, also when its VM stops and starts again.

The first two are the open parts of plan 0024. The third is a fault that I found when I measured the live log for this plan.

## 2. What I measured (2026-12-25)

- **M1. The places.** `/places` gives 500 at the edge: `World.Terrain` had the path of the build machine. With only the path corrected, the tiles keep 4 to 6 MB in the VM, and the mesh of the ground takes the VM to 324 MB. The isolate has 128 MB.
- **M2. The ground.** The file has 1,548,716 bytes. With `World.Compress` it has 387,496 bytes, and each point moves by less than 1 mm.
- **M3. The events.** Each visit of the page gets the whole log: 13,594 events, 4 MB. 45 s after the start, the page was at 24 of 109 constructions. It waited for the file of each element in turn, and 64 of 107 files were not there (404). The last 1,000 events have 334 KB, with 11 whole constructions.
- **M4. The event `started`.** It names no construction. The page made an empty row and an empty lot for each of the 102 events `started`, and showed a construction that the end of its VM stopped as if the work went on.
- **M5. The log goes back.** At 05:31 the live log had 13,594 events, up to the id 18592. At 08:00 it gave 12,708, up to 17706, the id of the start of the deploy. The runtime of the edge starts each new VM from the memory image of the first VM of its deploy. The log in that image has the id of that start, so it hides the events after it, and its next event writes over an old one in the store. The record of the VM has 141 such starts in a week.

M5 at the local edge, with `main` at 8473ffb: three starts of the VM on one store, with an order of 109 events in each, leave 110 events.

## 3. Out of scope

- A limit of what the store keeps. The log has 4 MB after six weeks, and an object can keep much more. A delete is not to undo.
- `GET /builds/ID`. It reads the whole log for one construction (0.7 to 1.2 s with 4 MB). A read of the store for one construction is a step of its own.
- The yard at the edge (`WORLD_YARD`): its places stay closed on the map.
- The events that the log wrote over before this plan: they are lost.

## 4. Decisions

| # | Decision | Why |
|---|---|---|
| D1 | One log writes to the store at one time. The log opens the store with a random token, and the object of the VM (not the VM, and not the SQLite) keeps the token. A log asks if it has the store open, before an event or a read that comes 1 s or more after the last answer of the store. When it has not, it opens the store again as a new log does: 50 ids after the last one, with the event `started`. | The object is new with each VM, and the memory of the VM is not. A look each 10 s, as in `World.Shift.Passes`, leaves a time in which an event gets an old id. The store also refuses each write with an old token, so no event is written over. |
| D2 | The height of each lot is data (`priv/places.json`), and the ground of a place is a finished file (`priv/ground/NAME.glb`, `mix world.ground`) with the compression of `World.Compress`. The site gives the file as a static file. The release of the edge has no tiles. | The places do not change often. A test compares the heights and the file with a new build, as the check of the catalog does. No program read `/places/NAME/ground.glb` at the edge (it gave 500), so its new form breaks nothing. |
| D3 | `/events?last=N` starts a stream at the last N events. `Last-Event-ID` and `?after=N` come first, and `/events` alone still gives the whole log. | A page that comes back after a break needs each event after its last one. A program that reads the whole log keeps its URL. |
| D4 | The page asks for the last 1,000 events. | 334 KB, and about 10 whole constructions: more than a visitor looks at. |
| D5 | An element whose key is the key of a part comes from R2 with no VM (`handler.js`), and a browser keeps it. The page loads 8 files at one time. | The page asks for up to 140 of them at its start, and the VM read the same objects of R2. |
| D6 | A click on the name of a place or of a construction takes the camera to it. | The map is 1 km wide with the hill. A bicycle is not to see on it. |

## 5. Requirements

- **R1.** An id names one event, and no event is hidden or written over, with any number of starts of the VM from its memory image. `specs/LogStore.tla` has the image, and a fault model finds M5.
- **R2.** At the edge, `/places` and `/places/nui_nho/ground.glb` give 200, and the VM takes less than 0.5 MB more memory for them.
- **R3.** The page gets at most 1,000 events of the past. It shows the end of the constructions of an old VM, and the same order again counts from 0.
- **R4.** The other clients of the streams see no change. The full suite has a coverage of 100 %.

## 6. Steps

1. R1. 2. R2. 3. R3. 4. R4, the documents and CI.

## 7. Questions

None is open.

## 8. Results

At the local edge (`wrangler dev`, `WORLD_MEMORY_MB` 60, beam.com 0.1.0-rc.7):

| | Before | After |
|---|---|---|
| Three starts of the VM, an order of 109 events in each: the events in the log | 110 | 330, each id one time |
| `/places` | 500 | 200, 3.5 KB, 17 ms |
| The ground of Núi Nhỏ | 500 | 200, 387 KB, a static file |
| The memory that the VM uses, at rest and after the two | 27.7 MB | 27.8 MB |
| The events that a visit gets, with the live log in the store | 13,594 (4.1 MB) | 1,000 (344 KB) |

- **The log** (R1). `MCLogStoreImage.cfg` is the edge, and each invariant holds. `MCLogStoreImageOld.cfg` is the log before this plan, and the checker finds one id with two events.
- **The orders after the streams.** After `/events?last=1000` and the whole log, a traveler on the motorbike at mid and one in the car at far come (200, 7.9 s and 1.9 s). The VM then uses 39 MB, with a size of 71 MB.
- **The page** (R3). The rows with no text are gone. A construction whose plan is before the last events shows the count of its tasks only. The form of the page is in its column again.

On the live factory (merge 2a52829, 2026-12-25):

| | Before | After |
|---|---|---|
| `/places` | 500 | 200, 3.5 KB, 0.16 s |
| The ground of Núi Nhỏ | 500 | 200, 387 KB, the bytes of the repository |
| The element files that a visit asks for | 64 of 107 gave 404 | 118 of 118 gave 200 |

- **The hidden events.** An idle stop hid 886 events of the day. 878 of them came back with the deploy. One order wrote over the other 8 before it.
- **An idle stop.** After 12 minutes with no request of the check, the VM started again. The log went on from the id 20241 to 20291, with a new `started`. The 999 events of before that the check read again are the same.
- **The orders after the streams.** Two persons and two travelers came (200, 2.1 s to 5.2 s). The VM then used 39.8 MB, with a size of 74.9 MB.
