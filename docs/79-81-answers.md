# Points 79 to 81: what was built, answers and guesses (1.0.154)

None of it has been seen in the game yet. It was checked against both exes only: every patch
point is found, every script assembles, every panel draws without an error.

## 79.6 Why the quarry stone pile did not place

The game keeps a table with the size of every building command. The stone pile's entry
(command 109) says "no building", so the click was dropped before anything was placed. The
module now gives it the pile's size, and places it as the game places a quarry's own pile.

## 79.9 How the hover text of ruin ground is stored

- Each tile has one byte with a building type number. It is saved with the map.
- The text is the game's "This was a ..." line for that number (text group 78).
- The same byte also decides the picture. These types give stone ruins: 9, 10, 11, 24, 25,
  36, 37, 38, 40-46, 48, 52, 74-78, 90, 106. All others give wooden ruins. 0 shows no ruin
  ground at all.
- So the text cannot be chosen freely: the list offers the wooden types for Wooden ruins and
  the stone types for Stone ruins. A chosen building's text also shows without the module.
- **None** (the default) only works while the module is on. No type has an empty text in the
  unmodded game, so there a "None" tile still says it was an Arabian outpost or a wall.
- Side effect of None: with the module on, the ground of outposts and walls that were really
  destroyed shows no text either.

## Guesses to check in the game

- 79.1: the lifetime slider counts 800 game ticks as a month.
- 79.3: picking a minimum above the maximum moves the maximum along, and the other way round.
- 79.2: digging and removing moat share one size. The moat brush needs brush shapes or the
  random chance switched on.
- 79.7: which side of the quarry each rotation gives.
- 79.10: the mask had no effect on plants, rocks and animals because the game ends its click
  after each object. The held mouse button now counts as one stroke.
- 79.11: right-clicking the compass should not also open the game's right-click ring.
- 80.6, 80.7: the new option panels may cover part of the hover text above the menu.
- 81: undo while the trees grow also takes back the growth since the last edit.
