-- 60: shrub colours, cactus pictures and the colour row.
--  - The shrub1 and shrub2 panels show the shrub in all 10 colour tables, and Random.
--  - The cactus panels show each cactus picture of the chosen cactus, and Random (the game's).
--  - The colour row (Default, 1 .. 10, Random) sits on top of the tree and cactus panels.
-- A hook after createTree in placeTree gives the new plant the chosen colour table and cactus
-- picture.
local layout = require("editor.layout")
local templates = layout.templates
local K = layout.K
local C = layout.C
local MODULE_NAME = layout.MODULE_NAME
local PLACE_TREE = layout.PLACE_TREE
local TREES_IN_LANDSCAPE = layout.TREES_IN_LANDSCAPE
local TREE = layout.TREE
local SHRUB_PALETTES = layout.SHRUB_PALETTES
local SHRUB_PICTURE = layout.SHRUB_PICTURE
local FIRST_TREE_COMMAND = layout.FIRST_TREE_COMMAND
local LAST_TREE_COMMAND = layout.LAST_TREE_COMMAND
local memory = require("editor.memory")
local rd32 = memory.rd32
local rd16 = memory.rd16
local rd8 = memory.rd8
local wr32 = memory.wr32

local PLANT_ITEMS = K.PLANT_COLOURS + 1           -- 10 colours or up to 8 cacti, and Random
local COLOUR_ITEMS = K.PLANT_COLOURS + 2          -- Default, 1 .. 10, Random

-- The menu items, inserted before the tree panel item (plant entries) and after it (the row).
function C.plantItemNames(O)
  local plants, row = {}, {}
  if O.plantVariants then
    for i = 1, PLANT_ITEMS do plants[#plants + 1] = "plant" .. i end
  end
  if O.plantColours then
    for i = 1, COLOUR_ITEMS do row[#row + 1] = "colour" .. i end
    row[#row + 1] = "colourPanel"
  end
  return plants, row
end

local function preparePlantState(data)
  if data.plantColour ~= nil then return end
  data.plantColour = core.allocate(4, true)
  data.plantVariant = core.allocate(4, true)
  data.plantVariantCommand = core.allocate(4, true)
end

local function param(command, value, kind)
  return command | (value << 16) | (kind << 24)
end

-- The click action every entry shares.
local function plantClick(G, data)
  if data.plantClick ~= nil then return data.plantClick end
  local actions = core.allocate((K.LAST_PLANT_COMMAND - K.FIRST_PLANT_COMMAND + 1) * 4, true)
  for command = K.FIRST_PLANT_COMMAND, K.LAST_PLANT_COMMAND do
    local b = G.buttons[command]
    if b ~= nil and b.action ~= nil and b.action ~= 0 then
      wr32(actions + (command - K.FIRST_PLANT_COMMAND) * 4, b.action)
    end
  end
  for command in pairs(K.CACTI) do
    if rd32(actions + (command - K.FIRST_PLANT_COMMAND) * 4) == 0 then
      error(MODULE_NAME .. ": no menu action for vegetation command " .. command)
    end
  end
  for command in pairs(K.COLOUR_SHRUBS) do
    if rd32(actions + (command - K.FIRST_PLANT_COMMAND) * 4) == 0 then
      error(MODULE_NAME .. ": no menu action for vegetation command " .. command)
    end
  end
  data.plantClick = core.allocateAssembly(templates.plantClick, {
    ROW_KIND = K.PLANT_CLICK.row, VARIANT_KIND = K.PLANT_CLICK.variant, COLOUR = data.plantColour,
    VARIANT = data.plantVariant, VARIANT_COMMAND = data.plantVariantCommand,
    RANDOM_SHRUB = data.randomShrub or core.allocate(4, true), ACTIONS = actions,
    FIRST_COMMAND = K.FIRST_PLANT_COMMAND, TARGET = core.allocate(4, true),
  })
  return data.plantClick
end

-- The shrub and cactus entries of the tree panel (nil for other commands).
local function plantEntries(G, data, items)
  return function(command)
    local colour = rd32(data.plantColour)
    local shrubBase = nil
    if command >= layout.SHRUB_COMMANDS[1] and command <= layout.SHRUB_COMMANDS[#layout.SHRUB_COMMANDS] then
      shrubBase = layout.SHRUB_COMMANDS[1]
    elseif K.COLOUR_SHRUBS[command] then
      shrubBase = command
    end
    local list = {}
    if shrubBase ~= nil then
      local shrubType = G.plantTypes[shrubBase]
      if shrubType == nil then return nil end
      local gm = rd16(G.typeGm + shrubType * 4)
      local default = SHRUB_PALETTES[G.plantTypes[command]] or 0   -- the colour the game gives it
      for k = 0, K.PLANT_COLOURS - 1 do
        list[#list + 1] = { item = items[k + 1], gm = gm, picture = SHRUB_PICTURE, palette = k,
          param = param(shrubBase, k + 1, K.PLANT_CLICK.colour),
          chosen = colour == k + 1 or (colour == 0 and default == k) }
      end
      list[#list + 1] = { item = items[K.PLANT_COLOURS + 1], gm = gm, picture = SHRUB_PICTURE, palette = default,
        label = K.RANDOM_LABEL, param = param(shrubBase, K.RANDOM_COLOUR, K.PLANT_CLICK.colour),
        chosen = colour == K.RANDOM_COLOUR }
      return list
    end
    local cactus = K.CACTI[command]
    if cactus == nil or G.plantTypes[command] == nil then return nil end
    local gm = rd16(G.typeGm + G.plantTypes[command] * 4)
    local palette = (colour >= 1 and colour <= K.PLANT_COLOURS) and colour - 1 or 0
    local variant = rd32(data.plantVariant)
    local same = rd32(data.plantVariantCommand) == command
    for v = 1, cactus.count do
      list[#list + 1] = { item = items[v], gm = gm, picture = cactus.first + v - 1, palette = palette,
        param = param(command, v, K.PLANT_CLICK.variant), chosen = same and variant == v }
    end
    list[#list + 1] = { item = items[cactus.count + 1], gm = gm, picture = cactus.first, palette = palette,
      label = K.RANDOM_LABEL, param = param(command, 0, K.PLANT_CLICK.variant),
      chosen = not same or variant == 0 }
    return list
  end
end

-- Called by the menu builder once the tree panel's own items are set up: the plant entries
-- (items made plain buttons, added to the panel's item list) and data.plantEntries.
function C.preparePlantPanel(ctx, panel)
  local G, data, added = ctx.G, ctx.data, ctx.added
  preparePlantState(data)
  local click = plantClick(G, data)
  local items = {}
  for i = 1, PLANT_ITEMS do
    local into = added["plant" .. i]
    ctx.plainButton(into, click)
    items[i] = into
    panel.items[#panel.items + 1] = into
  end
  data.plantEntries = plantEntries(G, data, items)
end

-- The colour row: its own panel, on top of the tree panel or the cactus panel when that one is
-- shown, else at the bottom.
function C.makeColourRow(ctx, treePanel)
  local G, O, data, added = ctx.G, ctx.O, ctx.data, ctx.added
  preparePlantState(data)
  local click = plantClick(G, data)
  local row = { items = {} }
  for i = 1, COLOUR_ITEMS do
    local into = added["colour" .. i]
    ctx.plainButton(into, click)
    row.items[i] = into
    ctx.guarded[#ctx.guarded + 1] = into
    ctx.guarded[#ctx.guarded + 1] = layout.VEGETATION
    if ctx.tooltips ~= nil then
      ctx.tooltips[#ctx.tooltips + 1] = { item = into, lines = function() return K.COLOUR_ROW_TOOLTIP end }
    end
  end
  local function entries(command)
    local isTree = command >= FIRST_TREE_COMMAND and command <= LAST_TREE_COMMAND
    if not isTree and K.CACTI[command] == nil then return {} end
    local colour = rd32(data.plantColour)
    local list = {}
    for value = 0, K.RANDOM_COLOUR do
      local label = K.COLOUR_ROW_LABELS[value] or tostring(value)
      list[#list + 1] = { item = row.items[value + 1], text = true, label = label,
        minWidth = value == 0 and K.COLOUR_ROW_DEFAULT_WIDTH or K.COLOUR_ROW_WIDTH,
        param = param(command, value, K.PLANT_CLICK.row), chosen = colour == value }
    end
    -- the tree panel draws (before this row) for trees with the felled panel, for cacti with
    -- the cactus panels; otherwise its top is left from an earlier frame
    local below = (isTree and O.felled) or (not isTree and O.plantVariants)
    if below and treePanel ~= nil and treePanel.top ~= nil then list.onTopOf = treePanel end
    return list
  end
  local pad = ctx.luaPad(ctx.makePanel(G, O, data, row, entries), "the colour row")
  local cacti = {}
  for command in pairs(K.CACTI) do cacti[#cacti + 1] = command end
  table.sort(cacti)
  ctx.panelItem(added.colourPanel, row.items, FIRST_TREE_COMMAND, LAST_TREE_COMMAND, cacti[1], cacti[#cacti], pad)
end

-- The placement hook: after createTree in placeTree, chained onto the felled tree hook when that
-- one is there.
function C.patchPlantColours(self, G, O, data)
  preparePlantState(data)
  data.plantColoursAll = O.plantColours
  local site = G.placeTree + PLACE_TREE.created
  local first = rd8(site) & 0xFF
  local tail
  local values = {}
  if first == 0xE9 then
    values.CHAIN = (site + 5 + rd32(site + 1)) & 0xFFFFFFFF
    tail = "jmp CHAIN\n"
  else
    memory.expectBytes(site, { 0x8B, 0xF0, 0x69, 0xF6 }, "the tree placement")
    values.BACK = site + PLACE_TREE.createdSize
    tail = "mov esi,eax\nimul esi,esi,TREE_SIZE\njmp BACK\n"
  end
  local update = rd32(G.updateTree + 4)
  if (rd8(update) & 0xFF) ~= 0xA1 then error(MODULE_NAME .. ": the tree update is not the one this module knows") end
  local colourAll = core.allocate(4, true)
  wr32(colourAll, O.plantColours and 1 or 0)
  values.TREE_SIZE = G.treeSize
  values.TREES = G.landscape + TREES_IN_LANDSCAPE
  values.TREE_TYPE = TREE.TYPE
  values.TREE_PALETTE = K.TREE_PALETTE
  values.TREE_RNG = K.TREE_RNG
  values.COLOUR = data.plantColour
  values.COLOUR_ALL = colourAll
  values.FIRST_SHRUB_TYPE = K.SHRUB_TYPES.first
  values.LAST_SHRUB_TYPE = K.SHRUB_TYPES.last
  values.RANDOM_COLOUR = K.RANDOM_COLOUR
  values.PLANT_COLOURS = K.PLANT_COLOURS
  values.SEED = data.seed
  values.RANDOM_MULTIPLIER = K.RANDOM_MULTIPLIER
  values.RANDOM_INCREMENT = K.RANDOM_INCREMENT
  values.FIRST_CACTUS = K.CACTUS_TYPES.first
  values.LAST_CACTUS = K.CACTUS_TYPES.last
  values.EIGHT_CACTUS = K.CACTUS_TYPES.eight
  values.VARIANT = data.plantVariant
  values.VARIANT_COMMAND = data.plantVariantCommand
  values.COMMAND_ON_STACK = PLACE_TREE.command
  values.CURRENT = rd32(update + 1)
  values.LANDSCAPE = G.landscape
  values.UPDATE_TREE = G.updateTree
  C.patchJump(self, site, PLACE_TREE.createdSize, core.allocateAssembly(templates.plantPlaced .. tail, values))
end

-- What the vegetation preview shows: the colour table and cactus picture the next placement
-- gives (random colours as the next random number gives them).
function C.plantPreview(G, data, command, treeType, palette, shown, nextRandom)
  if data.plantColour == nil then return palette, shown end
  local colour = rd32(data.plantColour)
  local shrub = treeType >= K.SHRUB_TYPES.first and treeType <= K.SHRUB_TYPES.last
  if colour ~= 0 and (shrub or data.plantColoursAll) then
    if colour == K.RANDOM_COLOUR then palette = nextRandom(K.PLANT_COLOURS) else palette = colour - 1 end
  end
  local cactus = K.CACTI[command]
  local variant = rd32(data.plantVariant)
  if cactus ~= nil and variant > 0 and rd32(data.plantVariantCommand) == command then
    shown = cactus.first + variant - 1
  end
  return palette, shown
end

return true
