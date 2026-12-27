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

"No rocks on high swamp without this module" (`water.swamp_unmodded`, needs `water.any_height`): whenever the map editor works a swamp tile out again (after painting, and for the whole map after loading), it

- removes a rocky mark that has no rock object on it, at any height.
- takes away the ground kind "earth and stones" (2) from swamp above height 8. Version 1.0.150 added it, which made the unmodded game show the swamp picture on level high ground. The user chose the game's default look (dirt) instead.

| Swamp tile | Unmodded match | Unmodded editor |
| --- | --- | --- |
| Height 1 to 8 | swamp | swamp |
| High, level ground | plain sandy ground, no rocks | plain sandy ground |
| Slope, or edge of a height step | plain sandy ground, no rocks | plain sandy ground; rocks at steep drops |

It is still swamp in the map's data everywhere. With the module on, it shows as swamp at any height.

Maps made before this setting, or saved with 1.0.150: open them in the editor with the module and save them again.
