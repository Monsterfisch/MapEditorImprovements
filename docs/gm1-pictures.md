# Unused and extra pictures (.gm1): what maps store, what the game uses (67 - 69)

Findings from the vanilla exe (OpenSHC addresses), the gm1 files of this install and the picture
layers of 867 map and save files (120 official maps, 430 Extreme maps, 221 user maps, 96 saves).
"Picture N" is 1-based inside its file, as the module's docs count elsewhere.

## How pictures are numbered and stored

- The game loads every gm1 of its fixed list of 240 slots (`tile_land8` is slot 2, `tile_castle`
  52, `tile_flatties` 157 ...). Each file's first picture gets a **global number**: 1 + the picture
  counts of all files before it (`GMTotalPicturesProcessed`, VAN 0xD7CE90, filled at 0x455CCF).
  Today there are 61,033 pictures in all.
- The map's picture layers are saved in the map; **section 1033 holds the ground pictures**
  (grass, sand, tile_land3 stones, tile_burnt ...), 1002 cliffs, 1009 walls. (An earlier version of
  this file called 1001 the ground layer; it is not.) They hold **global** numbers (16-bit).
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
| tile_land3 (12) | yes | all from `updateGfxLayer` (VAN 0x509180), by terrain flag: 33-64 **pebbles** (terrain 0x40000, the module's Gravel), 65-96 boulders (0x20000), 97-112 stone floors, 113-137 wall bases, stairs and arches, 139-146 rubble at wall bases, **239-254 iron ore** (terrain 0x80000; earlier wrongly called "burnt rubble"), 304-315 arches and wall ends | 1-32 (dark rock lumps), 147-238 (flat sand/dirt tiles), 255-258 (overgrown rubble), 259-290 (numbered height marks), 291-298 (palisade spike tops), 299-303 (wooden stairs) |
| tile_ruins (149) | yes | 1-24 ground rubble of destroyed buildings; 25-100 the editor's 13 ruins (singles 25-28, 2x2 29-52, 4x4 53-100) | **101-112** (three 2x2 groups) |
| tile_flatties (157) | yes | 1-32, 37-41, 43, 45-46 (flat view only, see 68.5) | **33-36, 42, 44** |
| tile_burnt (48) | yes | all 64, as one **8 x 8 scorched patch** in the ground layer (13 saves, all Extreme; one has 94 patches); no fixed reference in either exe, the writer was not found (see 68.6) | none |
| tile_buildings1 (6) | yes | 1-23 construction scaffolds and markers, 24-312 areas, gardens, ponds, 317 signpost, 321-442 ponds | **313-316** (four wooden palisade stakes) |
| tile_castle (52) | yes | towers, gatehouses, keeps, drawbridge, doors, lookout towers; see 68.8 | see 68.8 |

The module's **Gravel** is not tile_land_and_stones: it is the game's own **pebbles** terrain
(flag 0x40000, map editor command 13, Stronghold 1's "pebbles"), drawn with **tile_land3 33-64**
(16 single tiles at offset 0x20 and 16 at 0x30, by the tile's position). An earlier version of
this file said tile_land8 / tile_land_macros; that was wrong.

Where the wrong names came from: the descriptions here ("burnt rubble", "stone stairs", "spikes")
were this file's own guesses from looking at the pictures. OpenSHC names building types and
functions, but not pictures, so the mistakes were not OpenSHC's. Its building type names are
mostly fine, with one trap: OpenSHC's `BT_CAMPFIRE` is type 51 (the 4x4 area, picture 297) and
`BT_CAMPGROUND` is type 55 (the keep's 7x7 area with the fire, picture 24).

**tile_land3 147-238** (the user's "beach in shade"): no code reads them and no map holds them.
Shade on beaches and hills is not a picture of its own: the renderer passes a brightness per
tile (from the lighting tables at VAN 0x1A96A48) and darkens the normal picture. So whatever
these show, the game never draws them; they look like Stronghold 1 leftovers.

### 68.5 tile_flatties

- Flat view picks a building's picture as `first + category * 8 + (building id & 1) * 4 + random
  0..3`, the category coming from **one table by building type** (VAN 0xB44220, 110 entries: -1
  none, 0 castle 1-8, 1 stone buildings 9-16, 2 wooden buildings 17-24, 3 types 3, 7, 30-33 with
  pictures 25-32 picked by type).
- Tiles without a building (VAN 0x4E9971 and 0x4EBC74): **stairs 41**, or 43 where the ground
  picture is tile_land3 135 or 137; **walls with crenels 37-40**; **damaged walls 45-46**. Rocks
  are not flattened: they keep their normal picture (the earlier "rocks use 37-44" was wrong).
- **33-36 (spikes), 42 and 44 (wooden stairs) are never read**: no category reaches them and no
  wall/stairs case picks them.
- Adding pictures at the end of the file is safe for the game itself, but **not for frozen
  pictures of later files**: they shift by the number of pictures added (see 71.3, which corrects
  an earlier "only animations and interface pictures come after it").
- To use them: add a category (8 pictures: 2 x 4) and point building types at it in the table at
  0xB44220, e.g. category 6 = pictures 49-56. That is a small module patch (the table is plain
  data), run in the game.

### 68.6 tile_burnt

It is drawn, not skipped: the saves hold it in the ground layer (section 1033) like any other
ground picture, as complete 8 x 8 patches (pictures 1-64 laid out in a diamond) on earth terrain.
All 13 saves with it are Extreme saves ("lazy fireman" has 94 patches, most others 1-4 patches or
a few single picture-64 tiles). Neither exe names its gm slot (48) as a constant, and no table of
gm slots holds 48, so the code that writes it picks the slot indirectly; it was not found. That
it only turns up in Extreme saves, and as 8 x 8 patches, suggests an Extreme-only effect rather
than ordinary fires, but this is not confirmed. Not found either: anything that hides it.

### 68.7 tile_buildings1, the four pictures before the last five

Pictures 313-316, wooden palisade stakes (Stronghold 1's wooden wall). No building type, no code
and no map uses them.

### 68.8 tile_castle

- **1-12, three 2x2 wooden platforms**: no placeable building uses them. **No map has a building
  of type 43 or 44** (checked: every building record of all 550 maps in maps and mapsExtreme); the
  earlier "5 official missions" was wrong. What those missions (crusaders_mission1a, 1c, 2b, 2e,
  3d) do have are a few tile_castle pictures left in their ground layer with no building on them:
  in crusaders_mission3d the twelve platform pictures sit together on tiles 9015-9986 (around
  x 150-190, y 22-24 in the 400-wide tile index). Types 43/44 count as **keeps** for their owner.
- **352 and 361, the 3x3 wooden gatehouses**: building type 47 ("wooden gate 1"). Commands
  140-143 map to it (VAN 0x409370) and go through the gatehouse placement check (VAN 0x5037B0,
  same case as commands 100-103), which is why a preview shows. **But placeBuilding's per-type
  switch (VAN 0x516633) sends type 47 straight past every placer**, so a click creates nothing.
  The preview looks broken because it draws the gatehouse layout with the stone gatehouse's
  picture offsets. Making it work would need a new placer (the building, its walls and gate
  links), not just a button.
- **Command 104** ("postern gate", German "Hintertor") maps to **type 48** (`BT_WOODGATE2`), 2x2,
  placed by the generic placer. Its picture offset points into the middle of the stone keep's
  pictures, hence the broken look, and nothing gives it gate behaviour: a Stronghold 1 leftover.
- **Wooden stairs**: there is no wooden stairs type or terrain left; walls and stairs are tile
  flags (0x100, 0x800), and stairs are always drawn with tile_land3's stone stairs.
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
  **Several campfires per player** (asked after 12 and 42): the same idea is possible in
  principle (let the editor keep extra campgrounds and choose one as the player's active one, as
  for keeps), but type 55 has no placement command, so it first needs a new command mapped to the
  type and a check of the preview, cost and registration code. Not built: not clearly doable
  without in-game tests.
  None of these types has a placement command, so an entry needs a new command mapped to the type
  (the game's command-to-type function, VAN 0x409370) and checks that the menu text, cost and
  preview code cope with it.
- **69.2 Tent** (tile_buildings2 pictures 10-25, 4x4): no building type, no code, no map uses it.
  Placeable only as a frozen picture (blocked tiles, right only in the view direction it was
  placed from).
- **69.3 Goods stacks**: placing a stockpile (command 52, type 10) runs one placer (VAN 0x508540)
  that creates one building record and marks its 3x3 tiles from a table. Why the building counter
  shows 4 entries per stockpile was not settled here. A lone working stack would need the game to
  accept a stockpile with no neighbours as a store (deliveries, the granary/stockpile links);
  not shown to be safe, so still treated as not possible without testing. A decorative one is a frozen 2x2 picture (same
  view-direction caveat). Layout of tile_goods (2x2 groups, 4 pictures each; amount n is base +
  (n - 1) * 4): covered 1, stone floor 5, wood 9 (48), pitch 201 (16), stone 265 (48), wheat 457
  (32), hops 585 (16), ale 649 (16), iron 713 (48), flour 905 (32).
- **69.4 Farmland**: all 62 pictures are single tiles, so frozen ones survive saving, loading and
  turning the view, with no module. Without "freeze" the picture is gone the next time its block
  is redrawn (a nearby change, turning the view, loading the map).
- **69.5 Quarry stone pile**: the game has a placement command for a standalone pile, **109**
  (building type 21), with no menu button. The pile's stone count is a building field
  (`currentNumberOfResource`, +0x184 in OpenSHC's layout), which a module can set after placing.

## 71 Follow-up answers

### 71.1 Building variants from another gm1, and ruins

- A building's pictures are `first picture of its type's gm + the building's picture offset`.
  The gm comes from a **fixed table by building type** (the same one the module's variant
  thumbnails read), not from the building record, so the record cannot name another gm1.
- Global numbers run on from one file into the next, so an offset past the end of the type's
  file does reach the next file's pictures. That works only as long as no gm1 in between changes
  its picture count, the same weakness as frozen pictures, and it is untested. In practice:
  **same gm1 only**; another file's picture of the same size is a frozen picture, not a variant.
- **Ruins are different**: their look is their variant number (building +0x29C, 13 entries in a
  fixed table), not a picture offset the module can set freely, so a ruin can only be one of
  those 13 (see 67.3).

### 71.2 Rock records and the view direction

A rock record stores **one** picture offset (`gfx`, +0x00), its gm (+0x0E), size (+0x16) and its
own orientation (+0x18). The tile picture is computed when the block is rebuilt (VAN 0x4FB770):

`first[gm] + gfx + tile index in the footprint + ((orientation + view turn) mod 8) / 2 * size * size - 1`

So the four views are **four consecutive blocks of size x size pictures** after `gfx`; the record
cannot give each view its own offset, and cannot make all four the same. A rock that looks the
same from every side needs four identical blocks in the gm1 (or a module hook). For size 1 that
is four identical single pictures in a row.

### 71.3 "Sea edges" and extending tile_flatties

The files after tile_flatties (slot 157) are slots 158-207: mostly animations and unit bodies,
plus **tile_sea_new_01 (166, the sea and its edges)**, floats_new (172) and anim_whitecaps (173).
Because global picture numbers run on file after file, adding N pictures to tile_flatties shifts
every picture of slots 158-207 by N. Tiles the game rebuilds (all normal sea) are unaffected, but
**a frozen sea tile (or any frozen picture from those files) would show another picture**. The
earlier "safe" holds only for maps without such frozen tiles. Adding pictures to a gm1 near the
**end** of the list (after slot 166) would avoid it for the sea.

### 71.4 Visual variants without any module in the game

| Kind | What is possible | Limits |
| --- | --- | --- |
| Ground textures | Any picture of the existing gm1 files, as a **frozen** tile (invisible rock + the picture's global number in the ground layer) | The tile is blocked (it holds a rock). One view only for pictures made of several tiles. The global number shifts if any earlier gm1 changes its picture count. |
| Rocks | Any picture of the existing gm1 files that the record's gm and offset reach | One offset per rock; the views are the next 3 blocks of size x size pictures (71.2). Pictures of another gm1 need the record's gm changed; vanilla draws it, but the four-block rule still applies. |
| Vegetation | Static shrubs only, as frozen pictures | Trees and animated shrubs get their picture from their type and growth stage every tick (67.2). |
| Buildings | Existing building types only, pictures of **their own** gm1 (offset set after placing, if the game does not reset it) | No other gm1 (71.1). Ruins only through their 13 variants. Gardens, cesspits, statues, shrines and ponds only through their variant tables. Each new variant needs a check that the game keeps it. |

### 71.5 tile_burnt

The check covered every map and save of this install (867 files, see the top of this file) and a
search of both exes for a direct reference to gm slot 48 and to its first-picture entry; none was
found. That the 13 saves with it are all Extreme saves can be coincidence: the code that writes it
was not found, so nothing ties it to Extreme. What is left to check: the code path that picks the
slot indirectly (for example a fire or burnt-ground table indexed by something), found by
watching a live game write a picture of that file.

**Burnt ground entry (1.0.131, option "Burnt ground")**: in the panel above the Textures menu. A
click stamps one patch: picture i on the tile the saves put it on. All 40 complete patches in the
saves use one of two layouts, the same patch turned a quarter, so the layout depends on the view
it was written in. The module turns it by the current view; each tile gets an invisible rock so
the picture stays. Like every frozen picture made of several tiles, it only fits together from
the view it was painted in.

