# Swamp on high ground, with and without this module

Read from the unmodded game's code and run in an emulator (its own tile functions on a small made-up map). Not tried in the game itself.

## What the unmodded game does

- **Painting swamp** always sets the ground to height 8. The height tools and the ground texture brush leave swamp alone. So the unmodded editor only ever makes swamp at height 8.
- **Pictures are worked out again on every map load** from the saved tile data (terrain, height, ground kind).
  - Height 1 to 8: swamp shows as swamp, also right beside a hill, and never gets rocks.
  - Above height 8, on level ground: a tile keeps a painted ground only if it has a ground kind (earth, grass, stones, scrub...). Swamp has none, so it shows as plain sandy ground.
  - Above height 8, on a slope or at the edge of a height step: always plain ground, whatever is painted there.
- **Rocks on steep places** are only created in the map editor, never in a match. They are saved with the map, and a tile saved as rocky shows rocks and blocks units in matches too.
- **Walking**: units cross swamp like plain ground. Rocky tiles block them.

"Swamp is just a dirt ground that never gets rocks" is right for the unmodded game, because its swamp always sits at height 8. Swamp on slopes never existed there. Stronghold 1 was not checked.

## What the setting does

"High swamp looks like dirt, without rocks" (`water.swamp_unmodded`, needs `water.any_height`):

- With the module on, swamp above height 8 gets the game's own picture (plain sandy ground), in the editor and in matches. Off, the module shows the swamp picture at any height.
- The editor puts no rocks on swamp at steep drops.
- The editor removes a rocky mark that has no rock object on it from swamp, at any height, and the ground kind "earth and stones" (2) that version 1.0.150 gave high swamp.

| Swamp tile | With the module | Unmodded match | Unmodded editor |
| --- | --- | --- | --- |
| Up to height 8 | swamp | swamp (height 0: low ground) | swamp (height 0: low ground) |
| High, level ground | sandy ground, no rocks | sandy ground, no rocks | sandy ground |
| Slope, or edge of a height step | sandy ground, no rocks | sandy ground, no rocks | sandy ground; rocks at steep drops |

It is still swamp in the map's data everywhere.

Maps made before this setting, or saved with 1.0.150: open them in the editor with the module and save them again.
