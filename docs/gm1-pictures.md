# Unused and extra pictures (.gm1): what maps store, what the game uses (67 - 69)

Findings from the vanilla exe (OpenSHC addresses), the gm1 files of this install and the picture
layers of 867 map and save files (120 official maps, 430 Extreme maps, 221 user maps, 96 saves).
"Picture N" is 1-based inside its file, as the module's docs count elsewhere.

## How pictures are numbered and stored

- The game loads every gm1 of its fixed list of 240 slots (`tile_land8` is slot 2, `tile_castle`
  52, `tile_flatties` 157 ...). Each file's first picture gets a **global number**: 1 + the picture
  counts of all files before it (`GMTotalPicturesProcessed`, VAN 0xD7CE90, filled at 0x455CCF).
  Today there are 61,033 pictures in all.
- The map's ground picture layers are saved in the map: section 1001 (GfxLayer), 1033 (alpha
  overlay), 1002 (pillars), 1009 (walls). They hold **global** numbers (16-bit).
- But they are **rebuilt from the logic layers** whenever a 40 x 40 block is redrawn
  (`updateGfxLayer`, VAN 0x509180): as tiles change, and for the whole map when the view turns
  (`processMapOrientationChange` 0x512920, then the rebuild, at 0x45CE7C..0x45CED3; also when a
  new map is set up, 0x5122EC). The saved numbers only survive on tiles the rebuild skips: tiles
  under an **invisible rock**. That is the "freeze" trick, and it works without any module.
- A frozen picture is one view of one tile. A single tile stays fine when the view turns; a
  frozen picture made of several tiles (2x2, 4x4) only looks right from the view direction it was
  placed in: turned, its pieces no longer fit together. Buildings avoid this because the rebuild
  picks their pieces for the current view.

## 67.1 New ground textures without a new map format

Possible in two ways, neither a format change:

1. **Frozen pictures** (invisible rock + the wanted global picture number in 1001): vanilla shows
   them with no module. The tile is blocked (it holds a rock), and the number is absolute: if any
   gm1 before it ever gets more or fewer pictures, the tile shows another picture.
2. **Module data in the map** (`map-extensions` section, which vanilla skips) plus a hook in
   `updateGfxLayer` that draws the new texture. This needs the module **in the game too**, not just
   the editor; without it the tiles show their base terrain.

A real new terrain type (a new value in the terrain bits of section 1003) is not safe: vanilla
reads those bits as one of its own types or as nonsense, and the game's terrain code (macros,
blending, walkability, farms, resources) would all need to learn it.

## 67.2 New object variants (vegetation, rocks)

- **Rocks**: a rock record stores its gm and picture offset, so a rock with another picture of the
  rock files is saved and drawn as is (the module's "extra small rock" already works that way).
  Pictures from other gm1 files would need the record's gm changed: vanilla draws whatever that
  record says, but the rock code assumes rock-shaped variants (sizes, rotations).
- **Trees and shrubs**: the picture is recomputed every tick by the tree type's update function
  from type and growth stage, so a new variant needs a hook in the game (map-extensions data +
  module). A static decoration is possible as a frozen picture.

## 67.3 New building types or variants

- Buildings store their type and, for gardens, ruins, cesspits, statues, shrines and ponds, a
  variant number (building +0x29C) that picks from a fixed table (gardens 12, ruins 13, cesspits 4,
  statues 5, shrines 5, ponds 4 entries). A variant number past the table's end reads whatever
  memory follows the table in vanilla: needs a module hook, and maps using it look wrong (or worse)
  without the module.
- New building **types** are not practical: ~110 types with dozens of per-type tables (size,
  health, cost, pictures, categories, AI, flat view ...).
- A frozen picture can fake a building's look (blocked tiles, no function), with the rotation
  caveat above for anything bigger than one tile.

## 67.4 Existing unused pictures vs. new pictures

- **Existing pictures** (A): their global numbers are valid in every unmodified install, so frozen
  pictures and table entries pointing at them are safe for everyone.
- **New pictures** (B) mean changed gm1 files. Appending pictures to a file shifts the global
  numbers of every later file. The game itself copes (its code always adds to each file's first
  number), but **frozen pictures** saved in maps point at the old numbers and show something else,
  and players without the changed files see other pictures. Limits: the picture header table has
  room for about 66,000 pictures and the map layers are 16-bit (65,535), so about 4,500 pictures
  can be added in total. A number past the end of the loaded pictures is read out of range (likely
  a crash). So: (A) is safe, (B) only with the files shipped to everyone and new pictures appended
  to the **last** files or a free slot.

## 68 Specific files

| File (slot) | Loaded | Used by the game | Not used |
| --- | --- | --- | --- |
| tile_land_macros (55) | yes | all 11 terrain blocks, **the last block (1497-1648) included**, picked by one function (VAN 0x4FD5E4...) by terrain and macro size | none (pictures 485-486, 790, 941-942, 1222 never showed up in any map, just rare) |
| tile_land_and_stones (60) | yes (its 512 pictures take numbers) | **nothing**: no code reads its first number, not one of the 867 files contains its pictures | all 512 |
| tile_land3 (12) | yes | 33-146 (stone piles, stone floors, arches, stairs, rubble), 239-254 (burnt rubble), 304-315 (arches, wall ends), all from `updateGfxLayer` | 1-32 (dark rock lumps), 147-238 (dirt and sand tiles), 255-258 (overgrown rubble), 259-290 (numbered height marks), 291-298 (spikes), 299-303 (stone stairs) |
| tile_ruins (149) | yes | 1-24 ground rubble of destroyed buildings; 25-100 the editor's 13 ruins (singles 25-28, 2x2 29-52, 4x4 53-100) | **101-112** (three 2x2 groups) |
| tile_flatties (157) | yes | all 46, flat view only | none |
| tile_burnt (48) | yes | all 64, as scorched ground after fires (seen in current saves, ground and overlay layers); reached through a computed gm number, not a fixed one | none |
| tile_buildings1 (6) | yes | 1-23 construction scaffolds and markers, 24-312 areas, gardens, ponds, 317 signpost, 321-442 ponds | **313-316** (four wooden palisade stakes) |
| tile_castle (52) | yes | towers, gatehouses, keeps, drawbridge, doors, lookout towers; see 68.8 | see 68.8 |

The module's **Gravel** is not tile_land_and_stones: it is a terrain type the game already has
(map editor command 13), drawn from tile_land8 and tile_land_macros like the other grounds.

### 68.5 tile_flatties

- Flat view picks a building's picture as `first + category * 8 + (building id & 1) * 4 + random
  0..3`, the category coming from **one table by building type** (VAN 0xB44220, 110 entries: -1
  none, 0 castle, 1 stone buildings, 2 wooden buildings, 3 farms and woodcutter/hunter with their
  own pictures 25-32). Walls, stairs and rocks use 37-44.
- Adding pictures at the end of the file is safe for the game (see 67.4: only frozen pictures of
  later files shift, and the 17 files after it are animations, the sea edges and interface
  pictures).
- To use them: add a category (8 pictures: 2 x 4) and point building types at it in the table at
  0xB44220, e.g. category 6 = pictures 49-56. That is a small module patch (the table is plain
  data), run in the game.

### 68.7 tile_buildings1, the four pictures before the last five

Pictures 313-316, wooden palisade stakes (Stronghold 1's wooden wall). No building type, no code
and no map uses them.

### 68.8 tile_castle

- **1-12, three 2x2 wooden platforms**: no placeable building uses them. Building types 43 and 44
  (unused keep slots "keep four / five") have picture 1 as a placeholder, which is how they show
  up in 5 official missions. Not usable: those types count as **keeps** for their owner.
- **352 and 361, the 3x3 wooden gatehouses**: building type 47 ("wooden gate 1", open and
  closed pictures). **The game still has placement commands for it: 140-143** (one per turn) -
  just no menu button. Placing it is possible; whether it works as a gate (opening, walls joining)
  needs a test.
- **812 and 861, the 7x7 wooden keep**: no building type points at them (type 48 "wooden gate 2"
  points into the middle of the stone keep's pictures, apparently broken). Only usable as a
  frozen picture.
- **1551-1567, the wooden stairs**: used by the code only for the placement preview layer
  (never saved in a map). Not used by any building.

## 69 Feasibility

- **69.1 Flat areas** (tile_buildings1 24 campfire area 7x7, 73 / 98 / 123 / 148 / 173 parade
  grounds 5x5, 297 4x4): each is its own building type (55; 57, 56, 58, 53, 59; 51). Types 51, 53
  and 56-59 get no special setup when created (no player registration), so standing alone should
  be harmless. **Type 55 (the keep's campfire area) registers as the player's campfire** (main
  building category 8, which replaces and removes the previous one): a standalone campfire would
  move where peasants gather and arrive away from the keep, which is why it should not be offered.
  None of these types has a placement command, so an entry needs a new command mapped to the type
  (the game's command-to-type function, VAN 0x409370) and checks that the menu text, cost and
  preview code cope with it.
- **69.2 Tent** (tile_buildings2 pictures 10-25, 4x4): no building type, no code, no map uses it.
  Placeable only as a frozen picture (blocked tiles, right only in the view direction it was
  placed from).
- **69.3 Goods stacks**: a stack is a slot of the stockpile building, not a building of its own,
  so a working standalone stack is not possible. A decorative one is a frozen 2x2 picture (same
  view-direction caveat). Layout of tile_goods (2x2 groups, 4 pictures each; amount n is base +
  (n - 1) * 4): covered 1, stone floor 5, wood 9 (48), pitch 201 (16), stone 265 (48), wheat 457
  (32), hops 585 (16), ale 649 (16), iron 713 (48), flour 905 (32).
- **69.4 Farmland**: all 62 pictures are single tiles, so frozen ones survive saving, loading and
  turning the view, with no module. Without "freeze" the picture is gone the next time its block
  is redrawn (a nearby change, turning the view, loading the map).
- **69.5 Quarry stone pile**: the game has a placement command for a standalone pile, **109**
  (building type 21), with no menu button. The pile's stone count is a building field
  (`currentNumberOfResource`, +0x184 in OpenSHC's layout), which a module can set after placing.
