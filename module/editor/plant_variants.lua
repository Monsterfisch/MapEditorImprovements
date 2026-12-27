-- 60: shrub colours, cactus pictures and the colour row.
--  - The shrub1 and shrub2 panels show the shrub in all 10 colour tables, and Random.
--  - The cactus panels show each cactus picture of the chosen cactus, and Random (the game's).
--  - The colour row (Default, 1 .. 10, Random) sits on top of the tree and cactus panels.
-- A hook after createTree in placeTree gives the new plant the chosen colour table and cactus
-- picture.
-- 76: the apple tree panel (its 7 colour variants, the apple stump and the game's own choice),
-- tick boxes on the entries of these panels (a random one of the ticked entries each plant),
-- the tree stumps and dead trees that stay (the same hook).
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
local scan = memory.scan
local native = require("editor.native")
local APPLE_COMMAND, APPLE_TYPE = layout.APPLE_COMMAND, layout.APPLE_TYPE
local ITEM_X, ITEM_Y, ITEM_WIDTH, ITEM_HEIGHT = layout.ITEM_X, layout.ITEM_Y, layout.ITEM_WIDTH, layout.ITEM_HEIGHT
local ITEM_PARAM, ITEM_ACTION = layout.ITEM_PARAM, layout.ITEM_ACTION
local MENU_X, MENU_Y, MENU_SCROLL = layout.MENU_X, layout.MENU_Y, layout.MENU_SCROLL

local PLANT_ITEMS = K.PLANT_COLOURS + 1           -- 10 colours or up to 8 cacti, and Random
local COLOUR_ITEMS = K.PLANT_COLOURS + 2          -- Default, 1 .. 10, Random

-- The menu items, inserted before the tree panel item (plant entries) and after it (the row).
function C.plantItemNames(O)
  local plants, row = {}, {}
  if O.plantVariants or O.appleVariants then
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
  data.plantTicks = core.allocate(K.PLANT_TICK_COMMANDS * 4, true)
end

-- The tick mask of a panel: shrub1's five commands share one.
local function tickMask(data, command)
  local base = command
  if command >= layout.SHRUB_COMMANDS[1] and command <= layout.SHRUB_COMMANDS[#layout.SHRUB_COMMANDS] then
    base = layout.SHRUB_COMMANDS[1]
  end
  return data.plantTicks + (base - K.FIRST_PLANT_COMMAND) * 4
end

-- The colour table an apple tree of variant v (0 .. 6) shows at a stage, as its update picks it.
local function applePalette(v, stage)
  if stage >= K.APPLE_DEAD_STAGE then return 0 end
  if stage == 0 or stage == 5 then
    return ({ [0] = 2, [1] = 4, [3] = 5 })[v] or 7
  end
  return ({ [2] = 0, [4] = 1, [5] = 3 })[v] or 6
end
C.applePalette = applePalette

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
  -- the apple tree button is the module's: it has the tree buttons' action
  local tree = G.buttons[layout.VEGETATION_TREES[1]]
  if tree ~= nil and tree.action ~= nil then
    wr32(actions + (APPLE_COMMAND - K.FIRST_PLANT_COMMAND) * 4, tree.action)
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
local function plantEntries(G, O, data, items)
  local function stage()
    if not O.growth then return layout.PLACED_STAGE end
    return math.max(0, math.min(layout.MAX_STAGE, rd32(G.brush) - 1))
  end
  return function(command)
    local young = command == K.YOUNG_APPLE.tool    -- the frozen young apple tree is chosen
    if young then command = APPLE_COMMAND end
    local colour = rd32(data.plantColour)
    local mask = data.plantTicks ~= nil and command >= K.FIRST_PLANT_COMMAND and command <= K.LAST_PLANT_COMMAND
      and rd32(tickMask(data, command)) or 0
    local ticks = O.plantTicks
    if command == APPLE_COMMAND then
      if not O.appleVariants or G.plantTypes[command] == nil then return nil end
      local gm = rd16(G.typeGm + APPLE_TYPE * 4)
      local s = stage()
      local variant = rd32(data.plantVariant)
      local same = not young and rd32(data.plantVariantCommand) == command
      local list = { lift = K.FELLED_PANEL_LIFT }
      for v = 1, K.APPLE_VARIANTS do
        list[#list + 1] = { item = items[v], gm = gm, picture = K.APPLE_STAGE_PICTURE[s] or 1,
          palette = applePalette(v - 1, s), label = tostring(v),
          param = param(command, v, K.PLANT_CLICK.variant), chosen = same and variant == v,
          tick = ticks and v - 1 or nil, ticked = mask & (1 << (v - 1)) ~= 0 }
      end
      local v = K.APPLE_STUMP_VARIANT
      list[#list + 1] = { item = items[v], gm = gm, picture = K.APPLE_STUMP_PICTURE, palette = 0,
        param = param(command, v, K.PLANT_CLICK.variant), chosen = same and variant == v,
        tick = ticks and v - 1 or nil, ticked = mask & (1 << (v - 1)) ~= 0 }
      list[#list + 1] = { item = items[v + 1], gm = gm, picture = K.APPLE_STAGE_PICTURE[s] or 1,
        palette = applePalette(0, s), label = K.RANDOM_LABEL, param = param(command, 0, K.PLANT_CLICK.variant),
        chosen = not young and (not same or variant == 0) }
      -- 79.1: a dead one that never despawns
      if O.deadStay and s >= K.APPLE_DEAD_STAGE then
        local stays = not young and rd32(data.deadMode) == K.DEAD_STAYS and rd32(data.deadMode + 4) == command
        if stays then for _, entry in ipairs(list) do entry.chosen = false end end
        list[#list + 1] = { item = items[K.DEAD_STAY_ITEM], gm = gm, picture = K.APPLE_STAGE_PICTURE[s] or 1,
          palette = applePalette(0, s), label = K.DEAD_ENTRY.stay, minWidth = K.DEAD_ENTRY.width,
          param = K.DEAD_STAY_PARAM, chosen = stays }
        list.labelRoom = K.PIPETTE_LABEL_ROOM
      end
      -- 76.5: the young apple tree, a frozen tile
      local picture = data.youngApple ~= nil and data.youngApple.picture() or nil
      if picture ~= nil then
        list[#list + 1] = { item = items[K.YOUNG_APPLE.item], picture = picture, param = K.YOUNG_APPLE.tool, chosen = young }
      end
      return list
    end
    if not O.plantVariants then return nil end
    local shrubBase = nil
    if command >= layout.SHRUB_COMMANDS[1] and command <= layout.SHRUB_COMMANDS[#layout.SHRUB_COMMANDS] then
      shrubBase = layout.SHRUB_COMMANDS[1]
    elseif K.COLOUR_SHRUBS[command] then
      shrubBase = command
    end
    local list = { lift = K.FELLED_PANEL_LIFT }
    if shrubBase ~= nil then
      local shrubType = G.plantTypes[shrubBase]
      if shrubType == nil then return nil end
      local gm = rd16(G.typeGm + shrubType * 4)
      local default = SHRUB_PALETTES[G.plantTypes[command]] or 0   -- the colour the game gives it
      for k = 0, K.PLANT_COLOURS - 1 do
        list[#list + 1] = { item = items[k + 1], gm = gm, picture = SHRUB_PICTURE, palette = k,
          param = param(shrubBase, k + 1, K.PLANT_CLICK.colour),
          chosen = colour == k + 1 or (colour == 0 and default == k),
          tick = ticks and k or nil, ticked = mask & (1 << k) ~= 0 }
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
        param = param(command, v, K.PLANT_CLICK.variant), chosen = same and variant == v,
        tick = ticks and v - 1 or nil, ticked = mask & (1 << (v - 1)) ~= 0 }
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
  local G, O, data, added = ctx.G, ctx.O, ctx.data, ctx.added
  preparePlantState(data)
  local click = plantClick(G, data)
  local items = {}
  for i = 1, PLANT_ITEMS do
    local into = added["plant" .. i]
    ctx.plainButton(into, click)
    items[i] = into
    panel.items[#panel.items + 1] = into
  end
  local entries = plantEntries(G, O, data, items)
  local chooseEntry = core.exposeCode(click, 1, 0)
  local function choose(value)
    wr32(data.deadMode, 0)
    if value == K.DEAD_STAY_PARAM then
      wr32(data.deadMode + 4, APPLE_COMMAND)
      wr32(data.deadMode, K.DEAD_STAYS)
      chooseEntry(param(APPLE_COMMAND, 0, K.PLANT_CLICK.variant))
    elseif value == K.YOUNG_APPLE.tool then
      if data.youngApple ~= nil then data.youngApple.choose() end
    else
      chooseEntry(value)
    end
  end
  if O.youngApple then
    local function over()
      for _, item in ipairs(items) do
        if rd16(item + layout.ITEM_HIDDEN) == 0 and rd16(item + layout.ITEM_HOVERED) ~= 0 then return true end
      end
      return false
    end
    data.overPlants = over
    local item = items[K.YOUNG_APPLE.item]
    wr32(item + ITEM_ACTION, C.luaPad(function() choose(rd32(item + ITEM_PARAM)) end, "the young apple tree entry"))
  end
  if O.deadStay then
    for _, item in ipairs(items) do
      wr32(item + ITEM_ACTION, C.luaPad(function() choose(rd32(item + ITEM_PARAM)) end, "the plant panel entries"))
    end
  end
  if not O.plantTicks then
    data.plantEntries = entries
    return
  end
  -- 76.9: a click on an entry's tick box ticks or unticks it (and the entries the mouse moves
  -- over while the button is held get the same); elsewhere it chooses the entry as before.
  native.resolveMouse(G)
  local R = C.resolvePipette(G)
  local isMouseInside = core.exposeCode(G.isMouseInside, 5, 1)
  local asyncKey = core.exposeCode(core.allocateAssembly(templates.undoKeyState, { IMPORT = R.keyState }), 1, 0)
  local check = K.FARM_PANEL.check
  local shown = {}                       -- item -> its entry of the last frame (tick, mask)
  local dragTick = nil
  local function screenOf(item)
    return rd32(G.menu + MENU_X) - rd32(G.menu + MENU_SCROLL) + rd32(item + ITEM_X), rd32(G.menu + MENU_Y) + rd32(item + ITEM_Y)
  end
  local function onTick(item)
    local x, y = screenOf(item)
    return isMouseInside(G.mouse, x + rd32(item + ITEM_WIDTH) - check - 1, y + rd32(item + ITEM_HEIGHT) - check - 1,
      check, check) ~= 0
  end
  local function setTick(entry, on)
    local m = rd32(entry.mask)
    if on then m = m | (1 << entry.tick) else m = m & ~(1 << entry.tick) end
    wr32(entry.mask, m & 0xFFFFFFFF)
  end
  for i, item in ipairs(items) do
    wr32(item + ITEM_ACTION, C.luaPad(function()
      local entry = shown[item]
      if entry ~= nil and entry.tick ~= nil and onTick(item) then
        local on = rd32(entry.mask) & (1 << entry.tick) == 0
        setTick(entry, on)
        dragTick = on
        return
      end
      choose(rd32(item + ITEM_PARAM))
    end, "the plant panel entries"))
  end
  data.plantEntries = function(command)
    local list = entries(command)
    shown = {}
    if list == nil then return nil end
    if command == K.YOUNG_APPLE.tool then command = APPLE_COMMAND end
    local mask = tickMask(data, command)
    for _, entry in ipairs(list) do
      if entry.tick ~= nil then
        entry.mask = mask
        shown[entry.item] = entry
      end
    end
    if dragTick ~= nil then
      if (asyncKey(K.LEFT_BUTTON) % 0x10000) < 0x8000 then
        dragTick = nil
      else
        -- the items keep last frame's place until the panel places them again
        for item, entry in pairs(shown) do
          local x, y = screenOf(item)
          if isMouseInside(G.mouse, x, y, rd32(item + ITEM_WIDTH), rd32(item + ITEM_HEIGHT)) ~= 0 then
            setTick(entry, dragTick)
            entry.ticked = dragTick
          end
        end
      end
    end
    return list
  end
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
    if below and treePanel ~= nil and treePanel.top ~= nil then list.onTopOf = treePanel else list.lift = K.FELLED_PANEL_LIFT end
    return list
  end
  local pad = ctx.luaPad(ctx.makePanel(G, O, data, row, entries), "the colour row")
  local cacti = {}
  for command in pairs(K.CACTI) do cacti[#cacti + 1] = command end
  table.sort(cacti)
  ctx.panelItem(added.colourPanel, row.items, FIRST_TREE_COMMAND, LAST_TREE_COMMAND, cacti[1], cacti[#cacti], pad)
  return row
end

-- The placement hook: after createTree in placeTree, chained onto the felled tree hook when that
-- one is there.
function C.patchPlantColours(self, G, O, data)
  preparePlantState(data)
  data.plantColoursAll = O.plantColours
  data.appleVariants = O.appleVariants
  local stageTable = nil
  if O.deadTimer then stageTable = rd32(scan(K.AOB_TREE_STAGE_TABLE, "the tree ages") + 3) end
  local unused = core.allocate(8, true)
  local appleTicks = core.allocate(4, true)    -- no apple panel: never ticked
  if O.appleVariants then appleTicks = data.plantTicks + (APPLE_COMMAND - K.FIRST_PLANT_COMMAND) * 4 end
  local roomFlags = scan(K.AOB_TREE_ROOM_FLAGS, "the tree room flags")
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
  values.TICKS = data.plantTicks
  values.TICK_COMMANDS = K.PLANT_TICK_COMMANDS
  values.FIRST_COMMAND = K.FIRST_PLANT_COMMAND
  values.FIRST_SHRUB1_COMMAND = layout.SHRUB_COMMANDS[1]
  values.LAST_SHRUB1_COMMAND = layout.SHRUB_COMMANDS[#layout.SHRUB_COMMANDS]
  values.FELLED_LOGS = (O.stumps and data.felledLogs) or unused
  values.FELLED_COMMAND = (O.stumps and data.felledCommand) or unused + 4
  values.STUMP_LOGS = K.STUMP_LOGS
  values.LAST_TREE_TYPE = layout.LAST_TREE_TYPE
  values.TREE_STUMP_PICTURE = K.TREE_STUMP_PICTURE
  values.APPLE_TYPE = APPLE_TYPE
  values.APPLE_COMMAND = APPLE_COMMAND
  values.APPLE_TICKS = appleTicks
  values.APPLE_STUMP_VARIANT = K.APPLE_STUMP_VARIANT
  values.APPLE_STUMP_PICTURE = K.APPLE_STUMP_PICTURE
  values.DEAD_MODE = data.deadMode
  values.DEAD_COMMAND = data.deadMode + 4
  values.DEAD_COUNTS = data.deadMode + 8
  values.DEAD_TIMED = stageTable ~= nil and K.DEAD_TIMED or 0x7FFFFFFF
  values.DEAD_TABLE = stageTable or 0
  values.GAME_MODE = rd32(scan(layout.AOB_GAME_MODE, "the game mode") + layout.GAME_MODE_OPERAND)
  values.MAP_EDITOR = K.MAP_EDITOR
  values.APPLE_DEAD_STAGE = K.APPLE_DEAD_STAGE
  values.DEAD_STAGE = K.DEAD_STAGE
  values.TREE_STAGE = TREE.STAGE
  values.TREE_TRACKER = K.TREE_TRACKER
  values.TILE_MAP = C.resolvePipette(G).tileMap
  values.ROOM_FLAGS = roomFlags
  values.STATIC_TYPE = K.STATIC_PLANT.type
  values.STATIC_LYING = K.STATIC_PLANT.lying
  values.STATIC_STAGE = K.STATIC_PLANT.stage
  values.TREE_LYING = TREE.LYING
  values.TREE_LOGS = TREE.LOGS
  values.TREE_CHOPS = TREE.CHOPS
  values.TREE_PICTURE = K.TREE_PICTURE
  -- three scripts (one would not fit fasm's buffer), each given only the values it names
  local function only(script, extra)
    local used = {}
    for name, value in pairs(values) do
      if script:find(name, 1, true) then used[name] = value end
    end
    for name, value in pairs(extra or {}) do used[name] = value end
    return used
  end
  local pick = core.allocateAssembly(templates.pickBit, only(templates.pickBit))
  local second = templates.plantPlaced2 .. tail
  local part2 = core.allocateAssembly(second, only(second, { PICK_BIT = pick }))
  local first = templates.plantPlaced .. tail
  C.patchJump(self, site, PLACE_TREE.createdSize, core.allocateAssembly(first, only(first, { PICK_BIT = pick, PART2 = part2 })))
end

-- What the vegetation preview shows: the colour table and cactus picture the next placement
-- gives (random colours as the next random number gives them).
-- The ticked entry the next random choice gives (one of mask's bits), as pick_bit chooses it.
local function nextTicked(mask, nextRandom)
  local bits = {}
  for b = 0, 31 do if mask & (1 << b) ~= 0 then bits[#bits + 1] = b end end
  return bits[nextRandom(#bits) + 1]
end

function C.plantPreview(G, data, command, treeType, palette, shown, nextRandom, stage)
  if data.plantColour == nil then return palette, shown end
  local mask = data.plantTicks ~= nil and command >= K.FIRST_PLANT_COMMAND and command <= K.LAST_PLANT_COMMAND
    and rd32(tickMask(data, command)) or 0
  local colour = rd32(data.plantColour)
  local shrub = treeType >= K.SHRUB_TYPES.first and treeType <= K.SHRUB_TYPES.last
  if shrub and mask ~= 0 then
    palette = nextTicked(mask, nextRandom)
  elseif colour ~= 0 and (shrub or data.plantColoursAll) then
    if colour == K.RANDOM_COLOUR then palette = nextRandom(K.PLANT_COLOURS) else palette = colour - 1 end
  end
  local cactus = K.CACTI[command]
  local variant = rd32(data.plantVariant)
  if cactus ~= nil and mask ~= 0 then
    shown = cactus.first + nextTicked(mask, nextRandom)
  elseif cactus ~= nil and variant > 0 and rd32(data.plantVariantCommand) == command then
    shown = cactus.first + variant - 1
  end
  if command == APPLE_COMMAND and data.appleVariants then
    local v = nil
    if mask ~= 0 then
      v = nextTicked(mask, nextRandom) + 1
    elseif variant > 0 and rd32(data.plantVariantCommand) == command then
      v = variant
    end
    if v == K.APPLE_STUMP_VARIANT then
      return 0, K.APPLE_STUMP_PICTURE
    elseif v ~= nil and stage ~= nil then
      palette = applePalette(v - 1, stage)
    end
  end
  return palette, shown
end

return true
