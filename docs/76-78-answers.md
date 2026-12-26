# 76-78: answers (map-editor-improvements 1.0.141, follow-up 1.0.147)

Sources: the vanilla exe (OpenSHC addresses), OpenSHC's struct and id lists. "Picture N" is 1-based.
**Guess** marks what was not checked in the code or in game.

## 76 Trees

- **76.2 What removes dead trees.** Regular trees: `updateTreeStage` (VAN 0x4F3960) counts each
  tree's own counter (tree +0x84) up to a per-type, per-stage table (0xB4831C); after the last dead
  stage the tree is removed. It runs every 8th tick for 1/64 of the trees and **not in the editor**.
  Apple trees: their own update (0x4F26C0) removes a dead one after 1200 ticks, in the editor too.
  Both counters are stored per tree in the map, so they can be set per tree without any module in
  the game. Built: **Dead trees stay** (the counter is set so high it never runs out).
- **76.3 Fire.** `lightUpTree` (0x4F2280) checks the growth stage itself: regular trees burn from
  stage 4 (internal 3) up, if not burning already and fewer than 20 trees burn. Felled trees burn
  too. Shrubs and cacti are removed by fire, apple trees burn. There is no separate fire flag.
- **76.4 Static tree pictures.** A felled tree's picture is worked out every tick from its stage and
  log count, so it cannot keep another picture. Woodcutters skip trees at stage 5+ and trees with
  0 logs; nothing else checks the type. Built instead: stumps become an object type with no update
  code at all (type 20): never changes, woodcutters leave it, fire ignores it. Works without the
  module in the game, because it is stored data.
- **76.5** Apple stump built (picture 101 of tree_apple). The small apple tree is in tile_farmland, a
  tile file, which the tree renderer cannot draw, so since 1.0.147 it is the last entry of the apple
  tree row **as a frozen tile**, the same as from the farm tile panel (option "Small apple tree tile").
- **76.7 Built (1.0.147, option "Dead tree stages look different").** The game itself draws picture 146
  for both dead stages. The option "Show standing dead trees separately" belongs to the module
  **interface-visual-fixes** (`distinct-dead-tree-sprites`, on in reconquista_test), not to UCP2 Legacy: it
  draws 147 for a standing regular tree at stage 6. The editor looks whether that fix is really in the
  game's code. If so, the cursor preview, the pipette and the panel's first picture show 147 for stage 6
  and 146 for stage 7; if not, they stay as before. Apple trees have their own pictures.
- **76.8 Stages 4 and 5.** Same function (`updateTreeStage`, 0x4F3960). When a stage-4 tree's counter runs
  out, the game raises it to 5 and in the same step either puts it back to 4 and plants a seedling
  nearby, or makes it dead (stage 6). So **stage 5 is never held naturally**: mature trees repeat stage
  4. A tree placed at stage 5 in the editor does the same the next time its counter runs out.
- **76.8 Tree spread counter.** One counter for the whole map. Every finished stage-4 round of any regular
  tree adds 1. When it passes the interval it goes back to 0 and *that* tree dies instead of spreading, so
  about 1 round in (interval + 1) ends in a death. The interval is set again and again from the number of
  plants on the map (`setTreeSpreadInterval`, 0x4F2CC0):

  | Plants up to | 10 | 100 | 200 | 300 | 400 | 600 | 800 | 1000 | 1200 | 1400 | 1600 | 1800 | more |
  | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
  | Interval | 20 | 15 | 10 | 9 | 8 | 7 | 6 | 5 | 4 | 3 | 2 | 1 | 0 |

  So few trees spread almost without deaths, and on a very full map every round ends in a death.

## 78.1 Training ground centrepieces (tile_buildings2)

The building picture table (`Building_Sprite_ID_Array_1`, VAN 0x5B7974 + 0x3024) starts the barracks
at picture 326 and the ox tether at 355 of tile_buildings2, so the single tiles before the ox
tethers sit in the **barracks' block**. **Guess:** the barracks draws them as parts of its training
ground. No building type uses them on their own. They can be shown alone as frozen pictures (single
tiles turn fine with the view), like the farm tiles; a working "building" of its own would need a
new building type (not practical, see 67.3).

Built in 1.0.147: pictures 351-354 are frozen tile entries in the barracks and mercenary post panels.

## 78.2 tile_sea8 pictures 1-188

Every place in the code that adds an offset to tile_sea8's first picture uses offsets from 0xCC
up (picture 205 and later: 205-336, 533-, 909-, ...). **No code reference to pictures 1-188 was
found**, so they look unused (**guess**: a table-driven use was not ruled out). Sea, river and shore
tiles are saved as 0 and rebuilt at load, so saved maps cannot show which pictures the game uses.
**Animation**: a frozen tile is never rebuilt, so it keeps one frame. Moving water or foam on
such a tile needs a module in the game that changes the picture every few ticks.

Built in 1.0.147, after "Snow" in the Frozen water textures panel, each a random picture per tile:
Frozen foam (low) 153-164, (medium) 165-176, (tall) 177-188, Frozen faint waves 129-152.

## 78.3 Farm variations

Read in the code (1.0.147); nothing here was tried in game or built.
- **Field layouts: applied once.** `placeWheatfarm` (0x514F30) and `placeHopfarm` (0x5151C0) take turns with a
  counter per player, look the layout up in a table **once**, and write the resulting field tiles into
  the building's own list (36 for wheat, 24 for hops). That list and marks on the tiles are saved with
  the map. The layout's number is not stored for the building, and during a match the game walks the
  list, not the table (hops also store one start value that depends on the layout). So changing the
  layout of a placed farm **looks possible**: write a new tile list and move the tile marks. Because it is
  stored data, it should work without the module in the game (**guess**).
- **Rotated farms / own layouts**: by the same reasoning possible within limits: 36 or 24 field
  tiles. **Guess**: tiles far from the hut or unreachable ones may confuse the farmer.
- **Fields without the hut ("magic eraser")**: the hut's 9 tiles and the field tiles are marked separately,
  so clearing only the hut's tiles while the building's record stays looks possible. **Guess, untested**:
  whether farmers still find their way in and out, and what fire, damage and a player's delete do to it.
  The same tool would work on other buildings.

## 78.4 gm1 load order

Slot number and file (from OpenSHC's GmID list; `null` slots load tile_null.gm1):

1 tile_null_1, 2 tile_land_8, 3 tile_chevrons, 4 tile_null_4, 5 tile_sea_8, 6 tile_buildings_1, 7 tile_buildings_2, 8 tile_workshops, 9 tile_cliffs, 10 tile_walls, 11 tile_null_11, 12 tile_land_3, 13 tile_null_13, 14 tile_farmland, 15 tile_goods, 16 floats, 17 body_peasant, 18 body_archer, 19 body_woodcutter, 20 body_fletcher, 21 body_ox, 22 anim_buildings_2, 23 smoke_30x30, 24 tile_null_24, 25 anim_quarry, 26 anim_windmill, 27 anim_fletcher, 28 anim_goods, 29 tree_birch, 30 tree_pine, 31 tree_chestnut, 32 body_stonemason, 33 body_farmer, 34 body_missile, 35 body_ladder_bearer, 36 body_baker, 37 body_miller, 38 tile_data, 39 body_spearman, 40 body_pikeman, 41 body_crossbowman, 42 body_swordsman, 43 body_maceman, 44 body_knight, 45 interface_buttons, 46 interface_icons_2, 47 anim_iron_miner, 48 tile_burnt, 49 tile_churches, 50 face_800_blank, 51 anim_brewer, 52 tile_castle, 53 body_brewer, 54 anim_castle, 55 tile_land_macros, 56 tile_rocks_8, 57 tile_rocks_chevrons, 58 anim_blacksmith, 59 body_blacksmith, 60 tile_land_and_stones, 61 body_iron_miner, 62 body_catapult, 63 body_cow, 64 anim_poleturner, 65 anim_pitch_dugout, 66 anim_baker, 67 anim_woodcutter, 68 anim_drawbridge, 69 anim_tanner, 70 tree_oak, 71 tree_shrub_1, 72 tree_shrub_2, 73 body_pitch_worker, 74 body_poleturner, 75 body_tanner, 76 anim_flags, 77 body_horse_trader, 78 body_trader, 79 icons_placeholders, 80 tile_null_80, 81 body_drunkard, 82 body_tent, 83 body_mangonel, 84 body_trebutchet, 85 float_pop_circ, 86 body_siege_engineer, 87 font_stronghold_aa, 88 anim_farmer, 89 body_hunter, 90 anim_hunter, 91 body_deer, 92 body_lion, 93 body_rabbit, 94 body_camel, 95 body_dog, 96 body_priest, 97 tree_apple, 98 anim_stables, 99 body_lady, 100 body_lord, 101 body_jester, 102 body_armourer, 103 anim_armourer, 104 anim_shields, 105 null, 106 body_tunnelor, 107 cursors, 108 mapedit_buttons, 109 body_fighting_monk, 110 body_knight_top, 111 tile_null_111, 112 tile_null_112, 113 anim_boiled_oil, 114 anim_gallows, 115 anim_maypole, 116 oil_dropped, 117 tile_null_117, 118 body_fire, 119 body_man_burning, 120 body_ballista, 121 body_shield, 122 body_missile_2, 123 body_battering_ram, 124 body_siege_tower, 125 body_steam, 126 body_chicken, 127 body_mother, 128 body_boy, 129 body_girl, 130 anim_tunnels, 131 body_juggler, 132 body_fire_eater, 133 body_healer, 134 body_disease, 135 body_missile_cow, 136 cracks, 137 body_gate, 138 body_brazier, 139 killing_pits, 140 pitch_ditches, 141 blast_3, 142 scribe, 143 tile_null_143, 144 body_fire_2, 145 body_missile_fire, 146 font_slanted, 147 body_innkeeper, 148 icons_front_end, 149 tile_ruins, 150 icons_front_end_combat, 151 icons_front_end_economics, 152 icons_front_end_builder, 153 mini_cursors, 154 body_chicken_brown, 155 anim_market, 156 interface_icons_3, 157 tile_flatties, 158 rock_chips, 159 anim_ducking_stool, 160 anim_dungeon, 161 anim_gibbet, 162 anim_healer, 163 anim_stocks, 164 interface_slider_bar, 165 anim_campaign_map_flags, 166 tile_sea_new_01, 167 body_seagull, 168 body_crow, 169 puff_of_smoke, 170 body_splash, 171 anim_inn, 172 floats_new, 173 anim_whitecaps, 174 army_units, 175 anim_stake, 176 anim_killing_pits, 177 enemy_faces, 178 anim_rack, 179 anim_dog_cage, 180 anim_dancing_bear, 181 anim_chopping_block, 182 body_fireman, 183 interface_army, 184 interface_ruins, 185 body_animal_burning_big, 186 body_animal_burning_small, 187 anim_heads, 188 body_ghost, 189 anim_flag_small, 190 body_arab_shortbow, 191 body_arab_slave, 192 body_arab_slinger, 193 body_arab_assasin, 194 body_horse_archer_top, 195 body_arab_swordsman, 196 body_arab_grenadier, 197 body_arab_ballista, 198 assasin_rope, 199 body_horse_archer, 200 tree_cactii, 201 anim_crusader_flag, 202 body_info, 203 body_wolf, 204 skirmish_trail_icons, 205 body_saladin, 206 super_chicken

## 78.5 Extra entries in a gm1 file

The game loads **every** picture of every file and gives each file's first picture a global
number = 1 + the picture counts of all files before it. So extra pictures at the end of a file
**shift the global numbers of every later file at once**, with no change to the game. Frozen tiles
store global numbers, so any frozen tile showing a picture from a later file then shows another
picture. Example: extra pictures in tile_land_macros (slot 55) shift tile_land_and_stones (60),
tile_ruins (149), tile_flatties (157) and
tile_sea_new_01 (166) all shift. Pictures of the changed file itself and of earlier files keep their
numbers. New pictures are only safe in the **last** file (slot 206) or in slots after every file a
frozen tile could use.

## 78.6 AIC WallDecoration

The value is a **map entity type** (`EntityType`): the AI's `aiPlaceFlag` (VAN 0x4ED240) spawns
an entity of that type with the game's general effect/projectile spawner (`spawnProjectileEntity`
0x404AE0) on each of up to 10 AIV flag spots, if the spot has some height (wall, tower, gate, keep)
and no entity of that type is there yet. Flags (10-13), the brazier (14) and heads on spikes (15)
are ordinary entities from the same table as arrows, rocks, fire, clouds, explosions, crows and
the rising notes. That is why other values give those effects.

Built in 1.0.147:
- **Panel** (option "Flags and effects panel") while a flag or the skulls are chosen: 4 flags, skulls, brazier,
  and oil pour (8), burning flames (9), fire explosion (26), steam clouds (21), disease clouds (22).
  Effects go on any tile, one per tile; a new one replaces the old effect. A flag, brazier or skulls on
  the tile stay. No cursor preview for effects, and undo does not cover them.
- **They end by themselves**, in the editor too: explosion after 72 frames, steam about 400, disease about
  800. Oil falls and starts a fire; flames burn down and **can spread** to buildings and trees.
- **Delete tool**: takes the five effects up to 3 steps from the mouse too, whoever placed them (flags,
  skulls and braziers: only the chosen player's, as before).
- **Eraser "Entities"** (option "Erase entities"): every map entity on the brushed tiles, of any player, but
  the birds, which stay with "Animals". "All" takes them too. (The game's own eraser already removed
  flags, braziers and skulls, but only on the clicked tile; the earlier note here was wrong.)
