# Map format: Stronghold Crusader vs. Crusader Extreme

Findings for feature 58 (2026-12-08). Addresses are for the shipped `Stronghold Crusader.exe` (V)
and `Stronghold_Crusader_Extreme.exe` (E) of the reconquista_test install.

## The container is the same

`.map`, `.sav` and `.msv` files are the same in both games: a header (preview, description,
four small blocks) and then a directory of up to 150 sections. Each section has an id, a
compressed flag, its compressed and uncompressed length, and its offset in the file
(see `sourcehold/sourcehold-maps`, `sourcehold/maps/Directory.py`).

Both exes save the same 122 sections in the same order, from one table each:
V 0xB92A58, E 0xB92BE8, 122 entries of 16 bytes: `{ memory address, 0, size, id << 16 | compressed }`.
Both write directory version 172. Maps saved by older game versions have version 170 and 117
sections: 1132-1136 are missing.

## Only six sections differ

| Section | What it is | Regular (V) | Extreme (E) | Why |
|---|---|---|---|---|
| 1015 | `UnitsState.units` (UnitsState + 0x614) | 2,500 x 0x490 = 0x2C8E40 | 10,000 x 0x490 = 0xB23900 | unit limit; the unit record itself is the same |
| 1025 | `EntityState.entityArray` (EntityState + 0x14) | 3,000 x 0xE8 = 0xA9EC0 | 6,000 x 0xE8 = 0x153D80 | entity limit (flags, projectiles, smoke, birds ...); same record |
| 1016 | `TribesState.tribes` (TribesState + 0x28) | 1,250 x 0x334 = 0xFA3E8 | 1,250 x 0x688 = 0x1FE410 | same number of tribes; each tribe's unit bitmask grows |
| 1023 | `GameState.mapAndTime` (GameState + 0x516D4) | 0x401D0 | 0x82080 | `playerEnemenyUnitUIDShortList[9][2500]` -> `[9][10000]` |
| 1099 | `GameState.hotkeyTribes` (GameState + 0) | 10 x 2,500 x 8 = 0x30D40 | 10 x 10,000 x 8 = 0xC3500 | unit id/uid pairs of the 10 control groups |
| 1124 | skirmish lobby setup | 0x108 | 0x4A0 | longer player names |

All other sections (the whole tile map, buildings, plants, AI, players ...) are the same, byte
for byte in layout.

### Tribe record (1016)

V `Tribe` is 0x334 bytes, E 0x688. The only difference is `unitSelectionBitMasked` at +0x38:
200 shorts in V (one bit per unit, 3,200 bits) and 626 shorts in E (10,016 bits). Everything after
it is shifted by 0x354 in E (V +0x1C8 = E +0x51C ... V +0x333 = E +0x687). Checked by counting the
code references to tribe fields in both exes: fields below +0x38 are at the same address, fields
from +0x1C8 on are referenced only at +0x354 in E.

### Map and time state (1023)

`playerEnemenyUnitUIDShortList` is at +0x29F64 in both. In V it is `[9][2500]` ints (90,000
bytes), in E `[9][10000]` (360,000 bytes). The tail (`dayTicks`, `weekTicks`, `monthTicks`,
`startingTroops[8][20]` ...) starts at V +0x3FEF4 / E +0x3FEF4 + 270,000. Checked the same way.
Old version 170 files store 0x401C8 bytes (8 less).

### What is not saved

The counters at the start of `UnitsState` (max unit count, unit count) and `EntityState` are not
in any section: the game works them out again after loading.

## Why Extreme maps crash regular Crusader

The V loader (0x474A20) looks up each section of the file in its table and decompresses it into
the table's memory address using the length stored in the file (call 0x471830 at 0x474FEE).
For the four large sections an E file is 2-4 times bigger than the V arrays, so the decompression
writes past them over the rest of the game's memory. The V loader already handles section 1124 in
the long E layout itself (0x474FB6: id 0x464 with length 0x4A0 is converted).

## Why deer placed in regular Crusader do not move in Extreme

The E loader (0x474C50, section loop 0x475150) does no conversion at all. A V file's sections are
smaller, so they fit: units, entities, hotkeys and the enemy lists land at the start of the bigger
E arrays and work. The tribes do not: the V tribes (0x334 apart) are copied as one block into the
E array (0x688 apart). Only tribe 0's first 0x38 bytes are right; every other tribe is read from
the middle of another one, and the second half of the E array stays empty.

Deer (unit type 44) and the other wild animals move as herds, which are tribes
(`Tribe.unkIsAnimalTribe` at +0x27C). Their units still point at their tribe numbers, but those
tribe records are now garbage or empty, so the herd never gets a destination and the deer stand
still. Animals placed in Extreme get proper E tribes and move. The same misplacement hits the tail
of section 1023 (day/week/month ticks and the starting troops), so those are wrong too in a V map
played in E.

## Converting Extreme to regular (58.2)

Per section, from the E layout to the V layout:

- 1015 units: keep units 0-2499, drop the rest. Kept units that point at a dropped unit lose that
  link. Dropped units are also unlinked from their tile (`Unit.nextUnitOnTheSameTile`, +0x2A2)
  and from their tribe's bitmask.
- 1025 entities: keep entities 0-2999 (the same rules).
- 1016 tribes: copy +0x00-0x37, the first 200 shorts of the bitmask (units 0-3199; bits of units
  2500 and up are cleared), and E +0x51C-0x687 to V +0x1C8-0x333.
- 1023: copy +0-0x29F63, the first 2,500 ids of each player's enemy list (ids of dropped units
  cleared), and E +0x3FEF4 + 270,000 ... to V +0x3FEF4 ... (0x2DC bytes).
- 1099: the first 2,500 pairs of each of the 10 groups, pairs of dropped units cleared.
- 1124: nothing to do - regular Crusader reads the Extreme layout of this section itself.

A map can only lose units (and entities) if the Extreme map has living units in slots 2500 and up,
which means it had more than 2,500 at some point.
