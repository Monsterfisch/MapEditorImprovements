-- 69.4 The farm tile panel: every tile of tile_farmland.gm1 in rows above the farms' menu, painted
--      on the map tile by tile (the tile's picture in the ground picture layer, as the farms set
--      it), under an invisible rock so the picture stays (the ground under a rock is never
--      redrawn, also without this module).
-- 69.5 The quarry panel: the quarry and a quarry stone pile on its own (the game's command 109),
--      the pile with a list of how many stones a new one holds (as the game adds stone to a pile:
--      the stone count, then the storage recount and the pile's tiles redrawn).
local layout = require("editor.layout")
local templates = layout.templates
local MODULE_NAME = layout.MODULE_NAME
local ITEM_TYPE = layout.ITEM_TYPE
local ITEM_X = layout.ITEM_X
local ITEM_Y = layout.ITEM_Y
local ITEM_WIDTH = layout.ITEM_WIDTH
local ITEM_HEIGHT = layout.ITEM_HEIGHT
local ITEM_ACTION = layout.ITEM_ACTION
local ITEM_PARAM = layout.ITEM_PARAM
local ITEM_RENDER = layout.ITEM_RENDER
local ITEM_RENDER_TYPE = layout.ITEM_RENDER_TYPE
local ITEM_TEXT = layout.ITEM_TEXT
local ITEM_CONTROL = layout.ITEM_CONTROL
local ITEM_HOVERED = layout.ITEM_HOVERED
local ITEM_HIDDEN = layout.ITEM_HIDDEN
local TYPE_CLICKABLE = layout.TYPE_CLICKABLE
local RENDER_NONE = layout.RENDER_NONE
local RENDER_SIMPLE = layout.RENDER_SIMPLE
local MENU_X = layout.MENU_X
local MENU_Y = layout.MENU_Y
local MENU_SCROLL = layout.MENU_SCROLL
local PENCIL_TARGET = layout.PENCIL_TARGET
local BOX_BLEND = layout.BOX_BLEND
local TOOLTIP_FONT = layout.TOOLTIP_FONT
local TOOLTIP_COLOUR = layout.TOOLTIP_COLOUR
local TOOLTIP_LINE = layout.TOOLTIP_LINE
local TOOLTIP_PADDING = layout.TOOLTIP_PADDING
local ALIGN_LEFT = layout.ALIGN_LEFT
local MAP_LAYER = layout.MAP_LAYER
local K = layout.K
local C = layout.C
local memory = require("editor.memory")
local scan = memory.scan
local scanUnique = memory.scanUnique
local readCallTarget = memory.readCallTarget
local writeCString = memory.writeCString
local rd32 = memory.rd32
local rd16 = memory.rd16
local rd8 = memory.rd8
local wr32 = memory.wr32
local wr16 = memory.wr16
local resolveRocks = require("editor.native").resolveRocks
local sprites = require("editor.sprites")
local makeRockPictures = sprites.makeRockPictures
local storeRawPicture = sprites.storeRawPicture
local drawTooltipOnTop = require("editor.ui").drawTooltipOnTop
local lane = require("editor.lane")
local frame = require("editor.frame")

-- The tab whose buttons include all these commands.
local function tabOf(B, commands)
  for tab, buttons in pairs(B.buttons) do
    local all = B.blockEnd[tab] ~= nil
    for _, command in ipairs(commands) do all = all and buttons[command] ~= nil end
    if all then return tab end
  end
  return nil
end

-- 74 the castle menu's frozen tile panels (defined further down)
local castleFrozenSpecs, specNames

-- The item names C.build inserts for these panels, by the tab they go in: { tab, names }.
function C.farmQuarryItems(B, O)
  local lists = {}
  if O.farmTiles then
    local tab = tabOf(B, K.FARM_COMMANDS)
    if tab == nil then
      log(ERROR, "The farm tile panel is off: the farms' menu was not found.")
    else
      local names = {}
      for i = 1, K.FARMLAND.pictures do names[#names + 1] = "farmTile" .. i end
      names[#names + 1] = "farmFreeze"
      names[#names + 1] = "farmPanel"
      lists[#lists + 1] = { tab, names }
    end
  end
  if O.stonePiles then
    local tab = tabOf(B, K.QUARRY_TAB_COMMANDS)
    if tab == nil then
      log(ERROR, "The quarry panel is off: the quarry's menu button was not found.")
    else
      local names = { "quarryEntry", "pileEntry" }
      for i = 1, K.PILE_MOST do names[#names + 1] = "pileOption" .. i end
      names[#names + 1] = "quarryPanel"
      lists[#lists + 1] = { tab, names }
    end
  end
  if O.playerTransfer then
    if B.buttons[K.TAB_KEEPS] == nil or B.blockEnd[K.TAB_KEEPS] == nil then
      log(ERROR, "Moving a player's things to another player is off: the keeps menu was not found.")
    else
      lists[#lists + 1] = { K.TAB_KEEPS, { "transferFrom", "transferTo", "transferGo", "transferPanel" } }
    end
  end
  for _, S in ipairs(castleFrozenSpecs(B, O)) do lists[#lists + 1] = { S.tab, specNames(S), S } end
  if O.randomRuins then
    if B.buttons[K.TAB_RUINS] == nil or B.blockEnd[K.TAB_RUINS] == nil then
      log(ERROR, "The random ruin button is off: the ruins menu was not found.")
    else
      lists[#lists + 1] = { K.TAB_RUINS, { "ruinRandom", "ruinRandomPanel" } }
    end
  end
  return lists
end

-- The drawing tools both panels share.
local function drawing(G)
  local D = {}
  D.roundedBox = core.exposeCode(G.roundedBox, 6, 1)
  D.colourBox = core.exposeCode(G.colourBox, 6, 1)
  D.blit = core.exposeCode(G.blit, 3, 0)
  local textWidth = core.exposeCode(G.textWidth, 4, 1)
  local shadowedText = core.exposeCode(G.shadowedText, 10, 1)
  local buffer = core.allocate(128, true)
  function D.width(text)
    writeCString(buffer, text)
    return textWidth(G.textManager, buffer, #text, TOOLTIP_FONT)
  end
  function D.write(text, x, y)
    writeCString(buffer, text)
    shadowedText(G.textManager, buffer, x, y, ALIGN_LEFT, TOOLTIP_COLOUR, 0, TOOLTIP_FONT, 0, 0)
  end
  -- a colour from 0..255 parts, in the screen's pixel format
  function D.rgb(r, g, b)
    if rd32(G.pixelFormat) == 0x565 then return ((r >> 3) << 11) | ((g >> 2) << 5) | (b >> 3) end
    return ((r >> 3) << 10) | ((g >> 3) << 5) | (b >> 3)
  end
  function D.outline(l, t, r, b, colour)
    local white = colour or (rd32(G.pixelFormat) == 0x565 and 0xFFFF or 0x7FFF)
    D.colourBox(G.pencil, l, t, r, t + 1, white)
    D.colourBox(G.pencil, l, b - 1, r, b, white)
    D.colourBox(G.pencil, l, t, l + 1, b, white)
    D.colourBox(G.pencil, r - 1, t, r, b, white)
  end
  function D.place(address, x, y, w, h)
    wr32(address + ITEM_X, x)
    wr32(address + ITEM_Y, y)
    wr32(address + ITEM_WIDTH, w)
    wr32(address + ITEM_HEIGHT, h)
    wr16(address + ITEM_HIDDEN, 0)
  end
  return D
end

-- A menu item that runs `action` (a lua function, or the address of injected code) when clicked;
-- drawn by its panel.
local function clickable(address, action, what, list, guarded, tab, param)
  wr32(address + ITEM_TYPE, TYPE_CLICKABLE)
  wr32(address + ITEM_ACTION, type(action) == "function" and C.luaPad(action, what) or action)
  wr32(address + ITEM_PARAM, param or 0)
  wr32(address + ITEM_RENDER_TYPE, RENDER_NONE)
  wr32(address + ITEM_TEXT, 0)
  wr16(address + ITEM_CONTROL, -1)
  wr16(address + ITEM_HIDDEN, 1)
  list[#list + 1] = address
  guarded[#guarded + 1] = address
  guarded[#guarded + 1] = tab
end

-- The panel's own item: no size (never under the mouse), its renderer draws the panel.
local function painter(address, render, what)
  wr32(address + ITEM_TYPE, TYPE_CLICKABLE)
  wr32(address + ITEM_WIDTH, 0)
  wr32(address + ITEM_HEIGHT, 0)
  wr32(address + ITEM_TEXT, 0)
  wr16(address + ITEM_CONTROL, -1)
  wr16(address + ITEM_HIDDEN, 0)
  wr32(address + ITEM_RENDER_TYPE, RENDER_SIMPLE)
  wr32(address + ITEM_RENDER, C.luaPad(render, what))
end

-- Where renderMap draws a tile on the map surface (as the tree preview works it out).
local function makeSurface(R)
  local T = R.tileMap
  return function(x, y, tile)
    local vp = R.viewport
    local turn = K.SCREEN_TURN[rd32(T + K.TILE_MAP.orientation)]
    if turn == nil or rd32(vp + K.VIEWPORT.zoomedOut) ~= 0 then return nil end
    local bias = rd32(vp + K.VIEWPORT.bias) == 0 and 0 or 0x40
    local column = rd32(vp + K.VIEWPORT.x) // K.TILE_WIDTH
    local row = (rd32(vp + K.VIEWPORT.y) + bias) // K.TILE_HEIGHT
    local d, sum = x - y, x + y
    local drawX = turn.cx + turn.xd * d + turn.xs * sum - K.TILE_WIDTH * column
    local drawY = bias + turn.cy + turn.yd * d + turn.ys * sum - K.TILE_HEIGHT * row
    local lift = K.FLAT_HEIGHT_OFFSET
    if rd32(R.flatView) == 0 then lift = rd32(T + K.HEIGHT_OFFSETS + (rd8(T + R.height + tile) & 0xFF) * 4) end
    return drawX, drawY - lift
  end
end

-- The open list: the other floating panels' items under it hidden, so a click goes to the list.
local function hideUnder(data, owner, l, t, w, h)
  for other in pairs(data.lanePlaced or {}) do
    if other ~= owner and type(other) == "table" and other.items ~= nil then
      for _, address in ipairs(other.items) do
        if rd16(address + ITEM_HIDDEN) == 0 then
          local x, y = rd32(address + ITEM_X), rd32(address + ITEM_Y)
          if x < l + w and x + rd32(address + ITEM_WIDTH) > l and y < t + h and y + rd32(address + ITEM_HEIGHT) > t then
            wr16(address + ITEM_HIDDEN, 1)
          end
        end
      end
    end
  end
end

---------------------------------------------------------------------------------------
-- The castle menu's Delete tool on painted tiles (farm tiles, the frozen tile panels): with no
-- building on the tile, the invisible rock under it goes and the ground is redrawn from the map
-- as the terrain tools do. Which pictures it takes: frozenNumbers[global picture number] = true
-- (only under an invisible rock) or false (also without one).
---------------------------------------------------------------------------------------
local frozenNumbers = {}
local deleteInstalled = false

-- 78.6 Map effects (K.EFFECT_ENTRIES): place(x, y, tile, type) puts one on a tile in place of
-- another, erase(x, y, steps) takes the ones up to that many steps away.
local effects = nil
local function resolveEffects(G, B)
  if effects ~= nil then return effects end
  local birds = C.resolveBirds(G)
  local site = scanUnique(K.AOB_AI_FLAG, "the AI's flag placement")
  local F = K.AI_FLAG
  memory.expectBytes(site + F.entities, { 0xB9 }, "the AI's flag placement")
  if rd32(site + F.entities + 1) ~= birds.entities then error("the entity list is not where the module expects it", 0) end
  local tileMap = rd32(site + 3)
  local heightAt = core.exposeCode(readCallTarget(site, F.height, "getTotalHeightAt"), 3, 1)
  local spawn = core.exposeCode(readCallTarget(site, F.spawn, "spawnProjectileEntity"), 12, 1)
  local deleteEntity = core.exposeCode(birds.deleteEntity, 2, 1)
  local kinds = {}
  for _, entry in ipairs(K.EFFECT_ENTRIES) do kinds[entry.effect] = true end
  local E = K.ENTITY
  effects = {}
  function effects.erase(x, y, steps)
    for id = 1, birds.entitySlots - 1 do
      local entity = birds.entityZero + id * E.size
      if rd16(entity + E.state) ~= 0 and kinds[rd16(entity + E.kind)]
          and math.abs(rd16(entity + K.ENTITY_X) - x) + math.abs(rd16(entity + K.ENTITY_Y) - y) <= steps then
        deleteEntity(birds.entities, id)
      end
    end
  end
  function effects.place(x, y, tile, kind)
    effects.erase(x, y, 0)
    local player = rd32(B.currentPlayer)
    local height = heightAt(tileMap, tile, player)
    if height >= 0x80000000 then height = height - 0x100000000 end
    if height < 0 then height = -1 - height end
    spawn(birds.entities, 0, player, player, x * 8 + 4, y * 8 + 4, height, 0, 0, 0, kind, 0)
  end
  return effects
end

-- The tile under the mouse, as the click handlers work it out.
local function mouseTileOf(R)
  local mouseSetup, flatSetup = core.exposeCode(R.mouseSetup, 1, 1), core.exposeCode(R.flatSetup, 1, 1)
  return function()
    if rd32(R.flatView) ~= 0 then flatSetup(R.viewport) else mouseSetup(R.viewport) end
    local x, y = rd32(R.mouseX), rd32(R.mouseY)
    if x < 0 or y < 0 or x >= K.MAP_SIZE or y >= K.MAP_SIZE then return nil end
    return x, y
  end
end

local function installDelete(G, O)
  if deleteInstalled then return end
  deleteInstalled = true
  local R = C.resolvePipette(G)
  local T = R.tileMap
  local asyncKey = core.exposeCode(core.allocateAssembly(templates.undoKeyState, { IMPORT = R.keyState }), 1, 0)
  local function down(key) return (asyncKey(key) % 0x10000) >= 0x8000 end
  local mouseTile = mouseTileOf(R)
  do
    local FD = K.FARM_DELETE
    local site = scanUnique(K.AOB_DELETE_TEST, "the Delete tool's click")
    memory.expectBytes(site + FD.xLoad, { 0x8B, 0x15 }, "the Delete tool's click")
    local clickX, clickY = rd32(site + FD.xLoad + 2), rd32(site + 2)
    local walk = core.exposeCode(R.walk, 4, 1)
    local redrawMinimap = core.exposeCode(R.redraw, 2, 1)
    local FT = FD
    local deleting = core.allocate(4, true)   -- a Delete click is held: keep deleting under the mouse
    local lastDeleted, lastErased = nil, nil
    local function eraseEffects(x, y)
      local at = y * K.MAP_SIZE + x
      if effects == nil or at == lastErased then return end
      lastErased = at
      effects.erase(x, y, K.EFFECT_DELETE_STEPS)
    end
    local function removeAt(x, y)
      local tile = rd32(R.rows + y * 12) + x
      if tile == lastDeleted then return end
      lastDeleted = tile
      local picture = rd16(T + K.TILE_MAP.gfx + tile * 2) & 0xFFFF
      local rockOnly = frozenNumbers[picture]
      if rockOnly == nil then return end
      local frozen = (rd16(T + FT.numbers + tile * 2) & 0xFFFF) == FT.invisible
      if rockOnly and not frozen then return end
      if rd16(T + FT.buildings + tile * 2) ~= 0 then return end
      if O.undo ~= nil then O.undo.beginEdit() end
      if frozen then
        wr32(T + FT.flags + tile * 4, rd32(T + FT.flags + tile * 4) & ~K.ROCK_TILE_FLAG)
        wr16(T + FT.numbers + tile * 2, 0)
      end
      -- 0 is plain ground: the game's ground rebuild fills only tiles whose picture is 0
      wr16(T + K.TILE_MAP.gfx + tile * 2, 0)
      wr32(T + R.logicFlag, 1)
      wr32(R.macroFlag, 1)
      walk(R.pathFinding, 1, x, y)
      redrawMinimap(R.minimap, 2)
    end
    -- the Delete tool's click: its tile, then every tile the held click moves over
    local function remove()
      if rd32(R.gameMode) ~= K.MAP_EDITOR or (next(frozenNumbers) == nil and effects == nil) then return end
      local x, y = rd32(clickX), rd32(clickY)
      if x < 0 or y < 0 or x >= K.MAP_SIZE or y >= K.MAP_SIZE then return end
      lastDeleted, lastErased = nil, nil
      eraseEffects(x, y)
      removeAt(x, y)
      wr32(deleting, 1)
    end
    local function held()
      if not down(K.LEFT_BUTTON) or rd32(R.gameMode) ~= K.MAP_EDITOR then
        wr32(deleting, 0)
        lastDeleted, lastErased = nil, nil
        return
      end
      if rd32(G.onMap) == 0 then return end
      local x, y = mouseTile()
      if x ~= nil then
        eraseEffects(x, y)
        removeAt(x, y)
      end
    end
    local call = site + FD.call
    local target = readCallTarget(call, 0, "the Delete tool's click test")
    C.patchCall(C.owner, call, core.allocateAssembly(templates.luaThenAction, {
      PAD = C.luaPad(remove, "the painted tile delete"), ACTION = target,
    }))
    frame.add("farmDelete", core.allocateAssembly(templates.farmDelete, {
      DELETING = deleting, PAD = C.luaPad(held, "the painted tile delete"),
    }))
  end
end

---------------------------------------------------------------------------------------
-- 69.4 The farm tile panel
---------------------------------------------------------------------------------------

-- A picture with a 1-pixel dark line around its shape (one pixel bigger on every side).
local function outlined(picture, colour)
  local w, h = picture.width + 2, picture.height + 2
  local source, pixels = picture.pixels, {}
  for y = 0, picture.height - 1 do
    for x = 0, picture.width - 1 do
      local v = source[y * picture.width + x + 1]
      if v ~= nil then pixels[(y + 1) * w + x + 2] = v end
    end
  end
  local line = {}
  for index in pairs(pixels) do
    local x, y = (index - 1) % w, (index - 1) // w
    for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
      local nx, ny = x + d[1], y + d[2]
      local n = ny * w + nx + 1
      if nx >= 0 and ny >= 0 and nx < w and ny < h and pixels[n] == nil then line[n] = true end
    end
  end
  for n in pairs(line) do pixels[n] = colour end
  return { address = storeRawPicture(w, h, pixels), width = w, height = h, pixels = pixels }
end

local function farmPanel(G, B, O, data, added, guarded, tab)
  local GB = setmetatable({ menu = B.menu }, { __index = G })
  local R = C.resolvePipette(G)
  local T = R.tileMap
  local F = K.FARMLAND
  local D = drawing(G)
  local surface = makeSurface(R)
  -- map picture pixels per screen pixel (16.16), when a zoom module enlarges the map picture
  local render = modules["map-render"]
  local scaleAt = render ~= nil and render:binding().scale or nil
  local asyncKey = core.exposeCode(core.allocateAssembly(templates.undoKeyState, { IMPORT = R.keyState }), 1, 0)
  local function down(key) return (asyncKey(key) % 0x10000) >= 0x8000 end
  -- placeRock (thiscall: x, y, kind; kind 0: a 1x1 rock), with the invisible rock flag on.
  -- the texture mask hooks its first bytes, so take the address it found
  C.placeRockAt = C.placeRockAt or scanUnique(K.AOB_PLACE_ROCK, "placeRock")
  local placeRock = core.exposeCode(C.placeRockAt, 4, 1)
  local invisible = C.invisibleRockFlag()
  C.patchInvisibleRocks(C.owner, { invisibleRocks = invisible })
  local names = rd32(scan(K.AOB_GM_LIST, "the GM table loader") + K.GM_LIST.address)
  if not core.matchesAOB(F.name, names + (F.gm - 1) * K.GM_RECORD_SIZE) then
    error("GM " .. F.gm .. " is not tile_farmland", 0)
  end

  -- farmFreeze is the "Clear" button now: every tile is frozen (the only way the picture stays)
  local items, cells, clear = {}, {}, added.farmFreeze
  local chosen, frozen = 1, true
  local dragTick = nil                     -- a check box click is held: what it set, for the cells moved over
  -- random mode: the ticked tiles, one of them for each tile painted
  local ticked, nextPick = {}, nil
  local isMouseInside = core.exposeCode(G.isMouseInside, 5, 1)
  local P = K.FARM_PANEL
  -- the check box of a cell: its bottom right corner, over the picture
  local function checkAt(cell)
    local x = rd32(B.menu + MENU_X) - rd32(B.menu + MENU_SCROLL) + rd32(cell + ITEM_X)
    local y = rd32(B.menu + MENU_Y) + rd32(cell + ITEM_Y)
    return x + rd32(cell + ITEM_WIDTH) - P.check - 1, y + rd32(cell + ITEM_HEIGHT) - P.check - 1
  end
  local function pickNext()
    local list = {}
    for i = 1, F.pictures do if ticked[i] then list[#list + 1] = i end end
    nextPick = #list > 0 and list[math.random(#list)] or nil
  end
  for i = 1, F.pictures do
    local cell = added["farmTile" .. i]
    clickable(cell, function()
      local cx, cy = checkAt(cell)
      if O.farmRandom and isMouseInside(G.mouse, cx, cy, P.check, P.check) ~= 0 then
        ticked[i] = not ticked[i] or nil
        dragTick = ticked[i] or false
        pickNext()
      else
        chosen = i
      end
      wr32(G.subtype, K.FARM_TILE_TOOL)
    end, "the farm tile panel", items, guarded, tab)
    cells[i] = cell
  end
  clickable(clear, function()
    ticked = {}
    pickNext()
  end, "the farm tile panel", items, guarded, tab)
  -- while a check box click is held, the cells the mouse moves over get the same tick
  local function dragTicks()
    if dragTick == nil then return end
    if not down(K.LEFT_BUTTON) then dragTick = nil return end
    for i = 1, F.pictures do
      local cell = cells[i]
      local x = rd32(B.menu + MENU_X) - rd32(B.menu + MENU_SCROLL) + rd32(cell + ITEM_X)
      local y = rd32(B.menu + MENU_Y) + rd32(cell + ITEM_Y)
      -- (the cells are hidden at this point of each frame until placed again: not tested)
      if isMouseInside(G.mouse, x, y, rd32(cell + ITEM_WIDTH), rd32(cell + ITEM_HEIGHT)) ~= 0
          and (ticked[i] or false) ~= dragTick then
        ticked[i] = dragTick or nil
        pickNext()
      end
    end
  end
  local owner = { items = items }
  local rect = C.takeRect(data)

  -- The pictures, made once the gm is loaded: full size for the map, small for the panel.
  local pictures, thumbs, broken = nil, nil, false
  -- the global picture number of panel entry i: the one its picture was made from, so the
  -- preview, the panel and the tile placed always agree
  local frameOf = nil
  local function makePictures()
    local first, after = rd32(G.firstPictures + F.gm * 4), rd32(G.firstPictures + (F.gm + 1) * 4)
    if first <= 0 then return false end
    if after - first ~= F.pictures then
      broken = true
      log(ERROR, string.format("%s: tile_farmland has %d pictures, not %d; the farm tile panel is off",
        MODULE_NAME, after - first, F.pictures))
      return false
    end
    if G.footprint == nil then resolveRocks(G) end
    local tilePicture = makeRockPictures(G)
    -- placed as the farms place them: picture i of the file is global number first + i - 1.
    -- makeRockPictures draws first + base + (the footprint's picture number) - 1, so the base is
    -- chosen to draw that same picture.
    core.exposeCode(G.footprint, 3, 1)(T, 0, 1)
    local part = rd32(T + K.TILE_MAP.tilePicture)
    frameOf = function(i) return first + i - 1 end
    -- the Delete tool takes these off, frozen or not
    for i = 1, F.pictures do frozenNumbers[frameOf(i)] = false end
    local light = D.rgb(200, 192, 176)  -- a light line around each picture
    pictures, thumbs = {}, {}
    local box = { width = F.thumb.width - 2, height = F.thumb.height - 2 }
    for i = 1, F.pictures do
      pictures[i] = tilePicture(1, i - part, 0, F.gm, true)
      local small = pictures[i] and C.shrink(G, pictures[i], box) or nil
      if small ~= nil and small.pixels == nil then small = nil end
      thumbs[i] = small and outlined(small, light) or nil
    end
    return true
  end

  local lastTile = nil
  local function paint(x, y)
    local tile = rd32(R.rows + y * 12) + x
    if tile == lastTile or tile < 0 or tile >= K.MAP_TILES then return end
    lastTile = tile
    if O.undo ~= nil then O.undo.beginEdit() end
    if frozen then
      local was = rd32(invisible)
      wr32(invisible, 1)
      placeRock(T, x, y, 0)
      wr32(invisible, was)
    end
    -- as the farms set their tiles' pictures
    local pick = nextPick or chosen
    wr16(T + K.TILE_MAP.gfx + tile * 2, frameOf(pick))
    if nextPick ~= nil then pickNext() end
    wr16(T + K.TILE_MAP.gfxFlags + tile * 2, rd16(T + K.TILE_MAP.gfxFlags + tile * 2) & K.TILE_MAP.gfxKeep)
  end

  -- The tile under the mouse, as the click handlers work it out.
  local mouseSetup, flatSetup = core.exposeCode(R.mouseSetup, 1, 1), core.exposeCode(R.flatSetup, 1, 1)
  local function mouseTile()
    if rd32(R.flatView) ~= 0 then flatSetup(R.viewport) else mouseSetup(R.viewport) end
    local x, y = rd32(R.mouseX), rd32(R.mouseY)
    if x < 0 or y < 0 or x >= K.MAP_SIZE or y >= K.MAP_SIZE then return nil end
    return x, y
  end

  -- A click paints only when it began on the map, not on the panel (picking an entry is
  -- released over the map often enough, and the menu takes the click a frame late).
  local wasHeld, pressOnMap = false, false
  local shownAt = nil                      -- the panel's rectangle as last drawn (menu coordinates)
  local function overPanel()
    if shownAt == nil then return false end
    local x = rd32(B.menu + MENU_X) - rd32(B.menu + MENU_SCROLL) + shownAt[1]
    local y = rd32(B.menu + MENU_Y) + shownAt[2]
    return isMouseInside(G.mouse, x, y, shownAt[3], shownAt[4]) ~= 0
  end
  local function track()
    local held = down(K.LEFT_BUTTON)
    if held and not wasHeld then pressOnMap = rd32(G.onMap) ~= 0 and not overPanel() end
    if not held then pressOnMap = false end
    wasHeld = held
    return held
  end

  -- a picture enlarged by 0x10000 / scale (nearest pixel), kept per entry and scale
  local zoomed = {}
  local function enlarged(i, picture, scale)
    if scale == 0x10000 then return picture end
    local key = i .. "/" .. scale
    if zoomed[key] ~= nil then return zoomed[key] end
    local w = math.max(1, picture.width * 0x10000 // scale)
    local h = math.max(1, picture.height * 0x10000 // scale)
    local source, pixels = picture.pixels, {}
    for y = 0, h - 1 do
      local sy = y * scale // 0x10000
      for x = 0, w - 1 do
        local v = source[sy * picture.width + x * scale // 0x10000 + 1]
        if v ~= nil then pixels[y * w + x + 1] = v end
      end
    end
    zoomed[key] = { address = storeRawPicture(w, h, pixels), width = w, height = h }
    return zoomed[key]
  end

  local function tool(held)
    if not held then lastTile = nil end
    if rd32(G.onMap) == 0 then return end
    local x, y = mouseTile()
    if x == nil then return end
    if held and pressOnMap and not overPanel() then paint(x, y) end
    -- the tile the next click places, at the mouse
    local picture = pictures[nextPick or chosen]
    if picture == nil then return end
    local drawX, drawY = surface(x, y, rd32(R.rows + y * 12) + x)
    if drawX == nil then return end
    local camX, camY = rd32(G.cameraX), rd32(G.cameraY)
    local scale = scaleAt ~= nil and rd32(scaleAt) or 0x10000
    if scale <= 0 then scale = 0x10000 end
    -- the map picture is enlarged from the camera corner after it is drawn (zoom): the preview
    -- goes where the enlarged map shows the tile, enlarged as much
    local sx = camX + (drawX - camX) * 0x10000 // scale
    local sy = camY + (drawY - (picture.height - K.TILE_HEIGHT) - camY) * 0x10000 // scale
    local shown = enlarged(nextPick or chosen, picture, scale)
    local target = rd32(G.pencil + PENCIL_TARGET)
    wr32(G.pencil + PENCIL_TARGET, MAP_LAYER)
    D.blit(shown.address, sx, sy)
    wr32(G.pencil + PENCIL_TARGET, target)
  end

  local box = K.CHECK_BOX_SIZE
  painter(added.farmPanel, function()
    for _, address in ipairs(items) do wr16(address + ITEM_HIDDEN, 1) end
    if rd32(R.gameMode) ~= K.MAP_EDITOR or broken then
      C.markRect(rect, 0, 0, 0, 0)
      shownAt = nil
      return
    end
    if pictures == nil and not makePictures() then return end
    local held = track()
    if rd32(G.subtype) == K.FARM_TILE_TOOL then tool(held) end
    if O.farmRandom then dragTicks() end
    -- rows of cells: the row's tallest small picture, cells as wide as the widest
    local rows, panelWidth = {}, 0
    for r, list in ipairs(F.rows) do
      local row = { y = 0, height = 0, cells = {} }
      for _, i in ipairs(list) do
        row.cells[#row.cells + 1] = i
        if thumbs[i] then row.height = math.max(row.height, thumbs[i].height) end
      end
      row.height = row.height + 2 * P.inset
      row.width = #row.cells * (P.cell + P.gap) - P.gap
      panelWidth = math.max(panelWidth, row.width)
      rows[r] = row
    end
    -- the Clear button over the top right corner, with the check boxes only
    local clearWidth = D.width(F.clearLabel) + 2 * TOOLTIP_PADDING
    local strip = O.farmRandom and box + P.rowGap or 0
    local height = 2 * TOOLTIP_PADDING + strip - P.rowGap
    for _, row in ipairs(rows) do height = height + row.height + P.rowGap end
    local total = panelWidth + 2 * TOOLTIP_PADDING
    local left, top = lane.spot(GB, data, owner, total, height)
    C.markRect(rect, left, top, total, height)
    shownAt = { left, top, total, height }
    local clearX, clearY = left + total - TOOLTIP_PADDING - clearWidth, top + TOOLTIP_PADDING
    if O.farmRandom then D.place(clear, clearX, clearY, clearWidth, box) end
    local y = top + TOOLTIP_PADDING + strip
    for _, row in ipairs(rows) do
      row.y = y
      row.x = left + TOOLTIP_PADDING + (panelWidth - row.width) // 2
      for k, i in ipairs(row.cells) do
        D.place(cells[i], row.x + (k - 1) * (P.cell + P.gap), y, P.cell, row.height)
      end
      y = y + row.height + P.rowGap
    end

    local offsetX = rd32(B.menu + MENU_X) - rd32(B.menu + MENU_SCROLL) + rd32(G.cameraX)
    local offsetY = rd32(B.menu + MENU_Y) + rd32(G.cameraY)
    local target = rd32(G.pencil + PENCIL_TARGET)
    wr32(G.pencil + PENCIL_TARGET, MAP_LAYER)
    D.roundedBox(G.pencil, offsetX + left, offsetY + top, offsetX + left + total, offsetY + top + height, BOX_BLEND)
    for _, row in ipairs(rows) do
      for k, i in ipairs(row.cells) do
        local l, t = offsetX + row.x + (k - 1) * (P.cell + P.gap), offsetY + row.y
        if rd16(cells[i] + ITEM_HOVERED) ~= 0 then
          D.roundedBox(G.pencil, l, t, l + P.cell, t + row.height, BOX_BLEND)
        end
        if i == chosen and rd32(G.subtype) == K.FARM_TILE_TOOL then D.outline(l, t, l + P.cell, t + row.height) end
        local thumb = thumbs[i]
        if thumb then
          D.blit(thumb.address, l + (P.cell - thumb.width) // 2, t + row.height - P.inset - thumb.height)
        end
        if O.farmRandom then              -- the check box over the picture's bottom right corner
          local bl, bt = l + P.cell - P.check - 1, t + row.height - P.check - 1
          D.colourBox(G.pencil, bl, bt, bl + P.check, bt + P.check, D.rgb(40, 36, 30))
          D.outline(bl, bt, bl + P.check, bt + P.check, D.rgb(120, 112, 96))
          if ticked[i] then
            D.colourBox(G.pencil, bl + 3, bt + 3, bl + P.check - 3, bt + P.check - 3, D.rgb(170, 160, 140))
          end
        end
      end
    end
    local fl, ft = offsetX + clearX, offsetY + clearY
    if O.farmRandom then
      if rd16(clear + ITEM_HOVERED) ~= 0 then D.roundedBox(G.pencil, fl, ft, fl + clearWidth, ft + box, BOX_BLEND) end
      D.outline(fl, ft + 3, fl + clearWidth, ft + box - 3, D.rgb(120, 112, 96))
    end
    wr32(G.pencil + PENCIL_TARGET, target)
    local layer = rd32(G.textLayer)
    wr32(G.textLayer, MAP_LAYER)
    if O.farmRandom then D.write(F.clearLabel, fl + TOOLTIP_PADDING, ft + (box - TOOLTIP_LINE) // 2 + 2) end
    for _, row in ipairs(rows) do
      for k, i in ipairs(row.cells) do
        if not thumbs[i] then
          D.write(tostring(i), offsetX + row.x + (k - 1) * (P.cell + P.gap) + 4, offsetY + row.y + 4)
        end
      end
    end
    wr32(G.textLayer, layer)
    drawTooltipOnTop(data)
  end, "the farm tile panel")

  if O.farmDelete then installDelete(G, O) end
end

---------------------------------------------------------------------------------------
-- 74, 75 The frozen tile panels: rows of entries above a menu. A tile entry paints, per tile,
-- one picture chosen at random from its list, under an invisible rock (as the farm tile panel);
-- a building entry chooses the game's own command. S: prefix (item names), what, tool (the
-- chosen tool while a tile entry is chosen), rows, shown(subtype), toolbar (building entries).
---------------------------------------------------------------------------------------

-- "74 69 ... 00": a gm name as the GM table holds it
local function nameBytes(name)
  local parts = {}
  for i = 1, #name do parts[#parts + 1] = string.format("%02X", name:byte(i)) end
  parts[#parts + 1] = "00"
  return table.concat(parts, " ")
end

local function frozenPanel(G, menu, O, data, added, guarded, tab, S)
  local GB = setmetatable({ menu = menu }, { __index = G })
  local R = C.resolvePipette(G)
  local T = R.tileMap
  local D = drawing(G)
  local surface = makeSurface(R)
  local render = modules["map-render"]
  local scaleAt = render ~= nil and render:binding().scale or nil
  local asyncKey = core.exposeCode(core.allocateAssembly(templates.undoKeyState, { IMPORT = R.keyState }), 1, 0)
  local function down(key) return (asyncKey(key) % 0x10000) >= 0x8000 end
  C.placeRockAt = C.placeRockAt or scanUnique(K.AOB_PLACE_ROCK, "placeRock")
  local placeRock = core.exposeCode(C.placeRockAt, 4, 1)
  local invisible = C.invisibleRockFlag()
  C.patchInvisibleRocks(C.owner, { invisibleRocks = invisible })
  local names = rd32(scan(K.AOB_GM_LIST, "the GM table loader") + K.GM_LIST.address)
  local entries = {}
  for _, row in ipairs(S.rows) do
    for _, entry in ipairs(row) do
      entries[#entries + 1] = entry
      if entry.gm ~= nil then
        local gm = K.FROZEN_GMS[entry.gm]
        if not core.matchesAOB(nameBytes(gm[1]), names + (entry.gm - 1) * K.GM_RECORD_SIZE) then
          error("GM " .. entry.gm .. " is not " .. gm[1], 0)
        end
      end
    end
  end

  local items, chosen = {}, nil
  local direct = nil
  if S.toolbar ~= nil then
    direct = core.allocateAssembly(templates.directTool, {
      DIRECT = memory.dwordList({}), SUBTYPE = G.subtype, TOOLBAR = S.toolbar,
    })
  end
  for i, entry in ipairs(entries) do
    entry.item = added[S.prefix .. i]
    if entry.command ~= nil then
      clickable(entry.item, direct, S.what, items, guarded, tab, entry.command)
    else
      clickable(entry.item, function()
        chosen = entry
        wr32(G.subtype, S.tool)
      end, S.what, items, guarded, tab)
    end
  end
  local owner = { items = items }
  local rect = C.takeRect(data)
  local P = K.FARM_PANEL
  local F = K.FARMLAND

  -- The pictures, once every gm is loaded: the global numbers of each list, the first one's
  -- picture for the map preview and small for the panel.
  local ready, broken = false, false
  local function makePictures()
    for _, entry in ipairs(entries) do
      if entry.gm ~= nil then
        local first, after = rd32(G.firstPictures + entry.gm * 4), rd32(G.firstPictures + (entry.gm + 1) * 4)
        if first <= 0 then return false end
        local want = K.FROZEN_GMS[entry.gm]
        if after - first ~= want[2] then
          broken = true
          log(ERROR, string.format("%s: %s has %d pictures, not %d; %s is off",
            MODULE_NAME, want[1], after - first, want[2], S.what))
          return false
        end
      end
    end
    if G.footprint == nil then resolveRocks(G) end
    local tilePicture = makeRockPictures(G)
    core.exposeCode(G.footprint, 3, 1)(T, 0, 1)
    local part = rd32(T + K.TILE_MAP.tilePicture)
    local light = D.rgb(200, 192, 176)
    local box = { width = F.thumb.width - 2, height = F.thumb.height - 2 }
    for _, entry in ipairs(entries) do
      if entry.gm ~= nil then
        local first = rd32(G.firstPictures + entry.gm * 4)
        entry.numbers = {}
        for k, p in ipairs(entry.list) do
          entry.numbers[k] = first + p - 1
          if frozenNumbers[first + p - 1] == nil then frozenNumbers[first + p - 1] = true end
        end
        entry.picture = tilePicture(1, entry.list[1] - part, 0, entry.gm, true)
        local small = entry.picture and C.shrink(G, entry.picture, box) or nil
        if small ~= nil and small.pixels == nil then small = nil end
        entry.thumb = small and outlined(small, light) or nil
      end
    end
    ready = true
    return true
  end

  local lastTile = nil
  local function paint(x, y)
    local tile = rd32(R.rows + y * 12) + x
    if tile == lastTile or tile < 0 or tile >= K.MAP_TILES then return end
    lastTile = tile
    if chosen.effect ~= nil then
      effects.place(x, y, tile, chosen.effect)
      return
    end
    if O.undo ~= nil then O.undo.beginEdit() end
    local was = rd32(invisible)
    wr32(invisible, 1)
    placeRock(T, x, y, 0)
    wr32(invisible, was)
    wr16(T + K.TILE_MAP.gfx + tile * 2, chosen.numbers[math.random(#chosen.numbers)])
    wr16(T + K.TILE_MAP.gfxFlags + tile * 2, rd16(T + K.TILE_MAP.gfxFlags + tile * 2) & K.TILE_MAP.gfxKeep)
  end

  local mouseTile = mouseTileOf(R)
  local isMouseInside = core.exposeCode(G.isMouseInside, 5, 1)
  -- A click paints only when it began on the map, not on the panel.
  local wasHeld, pressOnMap = false, false
  local shownAt = nil
  local function overPanel()
    if S.over ~= nil and S.over() then return true end
    if shownAt == nil then return false end
    local x = rd32(menu + MENU_X) - rd32(menu + MENU_SCROLL) + shownAt[1]
    local y = rd32(menu + MENU_Y) + shownAt[2]
    return isMouseInside(G.mouse, x, y, shownAt[3], shownAt[4]) ~= 0
  end
  local function track()
    local held = down(K.LEFT_BUTTON)
    if held and not wasHeld then pressOnMap = rd32(G.onMap) ~= 0 and not overPanel() end
    if not held then pressOnMap = false end
    wasHeld = held
    return held
  end

  -- the preview picture enlarged by 0x10000 / scale (nearest pixel), kept per entry and scale
  local function enlarged(entry, scale)
    local picture = entry.picture
    if scale == 0x10000 then return picture end
    entry.zoomed = entry.zoomed or {}
    if entry.zoomed[scale] ~= nil then return entry.zoomed[scale] end
    local w = math.max(1, picture.width * 0x10000 // scale)
    local h = math.max(1, picture.height * 0x10000 // scale)
    local source, pixels = picture.pixels, {}
    for y = 0, h - 1 do
      local sy = y * scale // 0x10000
      for x = 0, w - 1 do
        local v = source[sy * picture.width + x * scale // 0x10000 + 1]
        if v ~= nil then pixels[y * w + x + 1] = v end
      end
    end
    entry.zoomed[scale] = { address = storeRawPicture(w, h, pixels), width = w, height = h }
    return entry.zoomed[scale]
  end

  local function tool(held)
    if not held then lastTile = nil end
    if rd32(G.onMap) == 0 then return end
    local x, y = mouseTile()
    if x == nil then return end
    if held and pressOnMap and not overPanel() then paint(x, y) end
    local picture = chosen.picture
    if picture == nil then return end
    local drawX, drawY = surface(x, y, rd32(R.rows + y * 12) + x)
    if drawX == nil then return end
    local camX, camY = rd32(G.cameraX), rd32(G.cameraY)
    local scale = scaleAt ~= nil and rd32(scaleAt) or 0x10000
    if scale <= 0 then scale = 0x10000 end
    local sx = camX + (drawX - camX) * 0x10000 // scale
    local sy = camY + (drawY - (picture.height - K.TILE_HEIGHT) - camY) * 0x10000 // scale
    local shown = enlarged(chosen, scale)
    local target = rd32(G.pencil + PENCIL_TARGET)
    wr32(G.pencil + PENCIL_TARGET, MAP_LAYER)
    D.blit(shown.address, sx, sy)
    wr32(G.pencil + PENCIL_TARGET, target)
  end

  -- S.headless: the entry is shown and chosen by another panel (S.picture, S.choose); this one
  -- only runs the tool.
  function S.picture()
    if broken or not (ready or makePictures()) then return nil end
    return entries[1].picture
  end
  function S.choose()
    chosen = entries[1]
    wasHeld, pressOnMap = true, false        -- the click that chose it does not paint
    wr32(G.subtype, S.tool)
  end

  painter(added[S.prefix .. "Panel"], function()
    for _, address in ipairs(items) do wr16(address + ITEM_HIDDEN, 1) end
    local subtype = rd32(G.subtype)
    if S.headless then
      if rd32(R.gameMode) == K.MAP_EDITOR and subtype == S.tool and chosen ~= nil and S.picture() ~= nil then tool(track()) end
      return
    end
    if rd32(R.gameMode) ~= K.MAP_EDITOR or broken or not ((subtype == S.tool and chosen ~= nil) or S.shown(subtype)) then
      C.markRect(rect, 0, 0, 0, 0)
      shownAt = nil
      return
    end
    if not ready and not makePictures() then return end
    local held = track()
    if subtype == S.tool and chosen ~= nil then tool(held) end
    -- rows: tile entries as wide as a farm tile cell, building entries as wide as their name
    local rows, panelWidth = {}, 0
    for r, list in ipairs(S.rows) do
      local row = { height = 0, width = -P.gap, cells = list }
      for _, entry in ipairs(list) do
        entry.width = entry.label ~= nil and D.width(entry.label) + 2 * TOOLTIP_PADDING or P.cell
        if entry.thumb then row.height = math.max(row.height, entry.thumb.height) end
        row.width = row.width + entry.width + P.gap
      end
      row.height = math.max(row.height + 2 * P.inset, TOOLTIP_LINE + 2 * P.inset + 4)
      panelWidth = math.max(panelWidth, row.width)
      rows[r] = row
    end
    -- a title line on top, which names the entry under the mouse while there is one
    local title, titleHeight = S.title, 0
    if title ~= nil then
      for _, entry in ipairs(entries) do
        if entry.name ~= nil and rd16(entry.item + ITEM_HOVERED) ~= 0 then title = entry.name end
      end
      titleHeight = TOOLTIP_LINE + P.rowGap
      for _, entry in ipairs(entries) do
        if entry.name ~= nil then panelWidth = math.max(panelWidth, D.width(entry.name)) end
      end
      panelWidth = math.max(panelWidth, D.width(S.title))
    end
    local height = 2 * TOOLTIP_PADDING - P.rowGap + titleHeight
    for _, row in ipairs(rows) do height = height + row.height + P.rowGap end
    local total = panelWidth + 2 * TOOLTIP_PADDING
    local left, top = lane.spot(GB, data, owner, total, height)
    C.markRect(rect, left, top, total, height)
    shownAt = { left, top, total, height }
    local y = top + TOOLTIP_PADDING + titleHeight
    for _, row in ipairs(rows) do
      row.y = y
      local x = left + TOOLTIP_PADDING + (panelWidth - row.width) // 2
      for _, entry in ipairs(row.cells) do
        entry.x = x
        D.place(entry.item, x, y, entry.width, row.height)
        x = x + entry.width + P.gap
      end
      y = y + row.height + P.rowGap
    end

    local offsetX = rd32(menu + MENU_X) - rd32(menu + MENU_SCROLL) + rd32(G.cameraX)
    local offsetY = rd32(menu + MENU_Y) + rd32(G.cameraY)
    local target = rd32(G.pencil + PENCIL_TARGET)
    wr32(G.pencil + PENCIL_TARGET, MAP_LAYER)
    D.roundedBox(G.pencil, offsetX + left, offsetY + top, offsetX + left + total, offsetY + top + height, BOX_BLEND)
    for _, row in ipairs(rows) do
      for _, entry in ipairs(row.cells) do
        local l, t = offsetX + entry.x, offsetY + row.y
        if rd16(entry.item + ITEM_HOVERED) ~= 0 then
          D.roundedBox(G.pencil, l, t, l + entry.width, t + row.height, BOX_BLEND)
        end
        local isChosen = (entry.command ~= nil and subtype == entry.command) or (entry == chosen and subtype == S.tool)
        if isChosen then D.outline(l, t, l + entry.width, t + row.height) end
        if entry.thumb then
          D.blit(entry.thumb.address, l + (entry.width - entry.thumb.width) // 2, t + row.height - P.inset - entry.thumb.height)
        end
      end
    end
    wr32(G.pencil + PENCIL_TARGET, target)
    local layer = rd32(G.textLayer)
    wr32(G.textLayer, MAP_LAYER)
    if title ~= nil then
      D.write(title, offsetX + left + TOOLTIP_PADDING + (panelWidth - D.width(title)) // 2, offsetY + top + TOOLTIP_PADDING + 2)
    end
    for _, row in ipairs(rows) do
      for _, entry in ipairs(row.cells) do
        if entry.label ~= nil then
          D.write(entry.label, offsetX + entry.x + TOOLTIP_PADDING, offsetY + row.y + (row.height - TOOLTIP_LINE) // 2 + 2)
        end
      end
    end
    wr32(G.textLayer, layer)
    drawTooltipOnTop(data)
  end, S.what)
  installDelete(G, O)
end

-- The specs of the castle menu's frozen tile panels, by their panel item's name.
castleFrozenSpecs = function(B, O)
  local specs = {}
  if O.frozenGateTiles then
    local tab = K.TAB_GATEHOUSES
    if B.buttons[tab] == nil or B.blockEnd[tab] == nil then
      log(ERROR, "The frozen defensive tile panel is off: the gatehouses menu was not found.")
    else
      local own = B.buttons[tab]
      specs[#specs + 1] = { tab = tab, prefix = "gateTile", what = "the frozen defensive tile panel",
        tool = K.FROZEN_GATE.tool, rows = K.FROZEN_GATE.rows,
        shown = function(subtype) return own[subtype] == nil end }
    end
  end
  if O.buildingPartTiles then
    for n, part in ipairs(K.FROZEN_PARTS) do
      local tab = tabOf(B, { part.command })
      if tab == nil then
        log(ERROR, "The " .. part.label:lower() .. " panel is off: its menu button was not found.")
      else
        -- each panel its own entry tables (they keep their item and pictures)
        local row = { { command = part.command, label = part.label } }
        for _, t in ipairs(K.FROZEN_PART_TILES) do row[#row + 1] = { gm = t.gm, list = t.list } end
        specs[#specs + 1] = { tab = tab, prefix = "partTile" .. n .. "_", what = "the " .. part.label:lower() .. " panel",
          tool = part.tool, rows = { row }, needsToolbar = true,
          shown = function(subtype) return subtype == part.command end }
      end
    end
  end
  if O.effectPanel then
    local decorations = {}
    for _, entry in ipairs(K.DECORATION_ENTRIES) do decorations[entry.command] = true end
    for n, panel in ipairs(K.EFFECT_PANEL) do
      local tab = tabOf(B, { panel.command })
      if tab == nil then
        log(ERROR, "The flags and effects panel is off: menu button " .. panel.command .. " was not found.")
      else
        local rows = { {}, {} }
        for _, d in ipairs(K.DECORATION_ENTRIES) do rows[1][#rows[1] + 1] = { command = d.command, label = d.label } end
        for _, e in ipairs(K.EFFECT_ENTRIES) do rows[2][#rows[2] + 1] = { effect = e.effect, label = e.label } end
        specs[#specs + 1] = { tab = tab, prefix = "effect" .. n .. "_", what = "the flags and effects panel",
          tool = panel.tool, rows = rows, needsToolbar = true, needsEffects = true,
          shown = function(subtype) return decorations[subtype] == true end }
      end
    end
  end
  return specs
end

-- The item names of a spec's panel.
specNames = function(S)
  local names, count = {}, 0
  for _, row in ipairs(S.rows) do count = count + #row end
  for i = 1, count do names[#names + 1] = S.prefix .. i end
  names[#names + 1] = S.prefix .. "Panel"
  return names
end

-- 73.1, 75 The landscape menu's frozen tile panels: above the Water menu (snow) and above the
-- Textures menu (unused ground pictures). Their items are in every tab, each panel shown only
-- with its menu.
local function landscapeSpecs(O)
  local specs = {}
  if O.frozenWater then
    specs[#specs + 1] = { prefix = "waterTile", what = "the frozen water panel", tool = K.FROZEN_WATER.tool,
      rows = K.FROZEN_WATER.rows, tab = K.WATER, title = K.FROZEN_WATER.title }
  end
  if O.frozenGround then
    specs[#specs + 1] = { prefix = "groundTile", what = "the frozen ground panel", tool = K.FROZEN_GROUND.tool,
      rows = K.FROZEN_GROUND.rows, tab = layout.TEXTURES, title = K.FROZEN_GROUND.title }
  end
  if O.youngApple then
    specs[#specs + 1] = { prefix = "youngApple", what = "the young apple tree entry", tool = K.YOUNG_APPLE.tool,
      rows = K.YOUNG_APPLE.rows, tab = layout.VEGETATION, headless = true }
  end
  return specs
end

function C.frozenGroundItems(O)
  local names = {}
  for _, S in ipairs(landscapeSpecs(O)) do
    for _, name in ipairs(specNames(S)) do names[#names + 1] = name end
  end
  return names
end

function C.frozenGroundMenu(M)
  local G, O = M.G, M.O
  for _, S in ipairs(landscapeSpecs(O)) do
    S.shown = function() return rd32(G.activeTab) == S.tab end
    if S.headless then S.over = function() return M.data.overPlants ~= nil and M.data.overPlants() end end
    local ok, problem = pcall(frozenPanel, G, G.menu, O, M.data, M.added, M.guarded, 0, S)
    if not ok then
      log(ERROR, MODULE_NAME .. ": " .. S.what .. " is off.")
      log(WARNING, tostring(problem))
    elseif S.headless then
      M.data.youngApple = S                  -- shown by the apple tree panel (plant_variants.lua)
    end
  end
end

---------------------------------------------------------------------------------------
-- Player transfer: above the keeps menu, "Move all of player A to player B": the game's own cede
-- step (changePlayerOwnership) hands everything player A owns to player B, as one undo step.
---------------------------------------------------------------------------------------
local function transferPanel(G, B, O, data, added, guarded, tab)
  local GB = setmetatable({ menu = B.menu }, { __index = G })
  local R = C.resolvePipette(G)
  local D = drawing(G)
  local change = core.exposeCode(scanUnique(K.AOB_CHANGE_OWNER, "the cede step"), 3, 1)
  local this = rd32(scanUnique(K.AOB_CHANGE_OWNER_CALL, "the cede event") + K.CHANGE_OWNER_THIS)
  local redrawMinimap = core.exposeCode(R.redraw, 2, 1)
  -- The units, as the cede step walks them.
  local CU = K.CEDE_UNITS
  local body = scanUnique(K.AOB_CHANGE_OWNER, "the cede step")
  local walkUnits = readCallTarget(body + CU.call, 0, "the cede step's unit transfer")
  if not core.matchesAOB(K.AOB_CEDE_UNITS, walkUnits) then error("the cede step's unit transfer is not the one this module knows", 0) end
  memory.expectBytes(walkUnits + CU.strideOp, { 0x05 }, "the cede step's unit transfer")
  local unitBase = rd32(body + CU.this) + rd32(walkUnits + CU.type)
  local unitCount, unitStride = rd32(walkUnits + CU.count), rd32(walkUnits + CU.stride)
  -- The court (lord, lady, jester) of `from` goes with everything else when `to` has no lord of
  -- its own: a player with a keep but no lord is not in the match. Otherwise the cede step sends
  -- it away, as in the game.
  local function moveCourt(from, to)
    for k = 0, unitCount - 1 do
      local p = unitBase + k * unitStride
      if rd16(p + CU.alive) == 2 and rd16(p) == K.LORD and rd16(p + CU.owner) == to then return false end
    end
    for k = 0, unitCount - 1 do
      local p = unitBase + k * unitStride
      if rd16(p + CU.alive) == 2 and K.COURT[rd16(p)] and rd16(p + CU.owner) == from then
        wr16(p + CU.owner, to)
        if rd8(p + CU.teleport) == 0 or rd32(p + CU.colourOwner) ~= 0 then wr32(p + CU.colourOwner, to) end
      end
    end
    return true
  end
  local from, to = 1, 2
  local items = {}
  local function step(n) return n % K.PLAYERS + 1 end
  clickable(added.transferFrom, function() from = step(from) end, "the player transfer", items, guarded, tab)
  clickable(added.transferTo, function() to = step(to) end, "the player transfer", items, guarded, tab)
  clickable(added.transferGo, function()
    if rd32(R.gameMode) ~= K.MAP_EDITOR or from == to then return end
    if O.undo ~= nil then O.undo.beginEdit() end
    moveCourt(from, to)
    change(this, from, to)
    redrawMinimap(R.minimap, 1)
    log(INFO, string.format("%s: everything of player %d moved to player %d", MODULE_NAME, from, to))
  end, "the player transfer", items, guarded, tab)
  local owner = { items = items }
  local rect = C.takeRect(data)
  local P = K.QUARRY_PANEL
  local box = K.CHECK_BOX_SIZE
  painter(added.transferPanel, function()
    for _, address in ipairs(items) do wr16(address + ITEM_HIDDEN, 1) end
    if rd32(R.gameMode) ~= K.MAP_EDITOR then
      C.markRect(rect, 0, 0, 0, 0)
      return
    end
    local T = K.TRANSFER
    local entries = {
      { item = added.transferFrom, label = string.format(T.fromLabel, from), button = true },
      { item = added.transferTo, label = string.format(T.toLabel, to), button = true },
      { item = added.transferGo, label = T.goLabel, button = true, dim = from == to },
    }
    local rowWidth = -P.gap
    for _, entry in ipairs(entries) do
      entry.width = D.width(entry.label) + 2 * TOOLTIP_PADDING
      rowWidth = rowWidth + entry.width + P.gap
    end
    local total, height = rowWidth + 2 * TOOLTIP_PADDING, box + 2 * TOOLTIP_PADDING
    local left, top = lane.spot(GB, data, owner, total, height)
    C.markRect(rect, left, top, total, height)
    local x, y = left + TOOLTIP_PADDING, top + TOOLTIP_PADDING
    for _, entry in ipairs(entries) do
      entry.x = x
      D.place(entry.item, x, y, entry.width, box)
      x = x + entry.width + P.gap
    end
    local offsetX = rd32(B.menu + MENU_X) - rd32(B.menu + MENU_SCROLL) + rd32(G.cameraX)
    local offsetY = rd32(B.menu + MENU_Y) + rd32(G.cameraY)
    local target = rd32(G.pencil + PENCIL_TARGET)
    wr32(G.pencil + PENCIL_TARGET, MAP_LAYER)
    D.roundedBox(G.pencil, offsetX + left, offsetY + top, offsetX + left + total, offsetY + top + height, BOX_BLEND)
    local edge = D.rgb(120, 112, 96)
    for _, entry in ipairs(entries) do
      local l, t = offsetX + entry.x, offsetY + y
      if rd16(entry.item + ITEM_HOVERED) ~= 0 and not entry.dim then
        D.roundedBox(G.pencil, l, t, l + entry.width, t + box, BOX_BLEND)
      end
      D.outline(l, t + 3, l + entry.width, t + box - 3, edge)
    end
    wr32(G.pencil + PENCIL_TARGET, target)
    local layer = rd32(G.textLayer)
    wr32(G.textLayer, MAP_LAYER)
    for _, entry in ipairs(entries) do
      D.write(entry.label, offsetX + entry.x + TOOLTIP_PADDING, offsetY + y + (box - TOOLTIP_LINE) // 2 + 2)
    end
    wr32(G.textLayer, layer)
    drawTooltipOnTop(data)
  end, "the player transfer")
end

---------------------------------------------------------------------------------------
-- 69.5 The quarry panel
---------------------------------------------------------------------------------------

local function quarryPanel(G, B, data, added, guarded, tab)
  local GB = setmetatable({ menu = B.menu }, { __index = G })
  local R = C.resolvePipette(G)
  local T = R.tileMap
  local D = drawing(G)
  local Q = K.PILE_STONE
  local site = scanUnique(K.AOB_PILE_STONE, "the stone pile refill")
  if rd32(site + Q.field) - rd32(site + Q.buildings) ~= K.BUILDING.first + K.BUILDING.stone then
    error("the stone pile's stone count is not where the module expects it", 0)
  end
  local asyncKey = core.exposeCode(core.allocateAssembly(templates.undoKeyState, { IMPORT = R.keyState }), 1, 0)
  local function leftHeld() return (asyncKey(K.LEFT_BUTTON) % 0x10000) >= 0x8000 end
  local recount = core.exposeCode(readCallTarget(site, Q.recount, "the storage recount"), 2, 1)
  local redraw = core.exposeCode(readCallTarget(site, Q.redraw, "the stockpile drawing"), 2, 1)
  local buildings = rd32(site + Q.buildings)
  local first = B.buildings + K.BUILDING.first
  local size = B.buildingSize
  local stateOff = B.firstState - (first + size)
  local function building(id) return first + id * size end
  local function alive(id)
    local state = rd16(building(id) + stateOff) & 0xFFFF
    return state ~= 0 and state ~= K.BUILDING_REMOVED
  end
  local function pilesNow()
    local list = {}
    for id = 1, rd32(B.buildings + K.MAX_BUILDINGS) - 1 do
      if alive(id) and (rd16(building(id) + K.BUILDING.type) & 0xFFFF) == K.QUARRY_PILE_TYPE then list[id] = true end
    end
    return list
  end

  local items, options = {}, {}
  local amount, open, seen = K.PILE_MOST, false, nil
  local direct = core.allocateAssembly(templates.directTool, {
    DIRECT = memory.dwordList({}), SUBTYPE = G.subtype, TOOLBAR = B.toolbar,
  })
  local quarry, pile = added.quarryEntry, added.pileEntry
  clickable(quarry, direct, "the quarry panel", items, guarded, tab, K.QUARRY_COMMAND)
  local toggle = C.luaPad(function() open = not open end, "the quarry panel")
  -- The game gives the pile's command no size, so it ignored the clicks: the pile gets the 2x2 case.
  local sizes = rd32(scanUnique(K.AOB_BUILDING_SIZE, "the building sizes") + K.BUILDING_SIZE.table)
  local function sizeCase(command) return rd8(sizes + command - K.BUILDING_SIZE.first) & 0xFF end
  local pileSize = sizes + K.QUARRY_PILE_COMMAND - K.BUILDING_SIZE.first
  if sizeCase(K.BUILDING_SIZE.like) ~= K.BUILDING_SIZE.twoByTwo then
    error("the building sizes are not the ones the module expects", 0)
  end
  if sizeCase(K.QUARRY_PILE_COMMAND) == K.BUILDING_SIZE.none then
    C.owner.saved = C.owner.saved or {}
    table.insert(C.owner.saved, { address = pileSize, bytes = { K.BUILDING_SIZE.none } })
    core.writeCode(pileSize, { K.BUILDING_SIZE.twoByTwo })
  end
  -- the pile's command has no menu button: pick the quarry (which sets the building tool up),
  -- then switch the chosen command to the pile
  local pileTool = core.allocateAssembly([[
push QUARRY
call TOOLBAR
add esp,4
mov dword [SUBTYPE],PILE
ret
]], { QUARRY = K.QUARRY_COMMAND, TOOLBAR = B.toolbar, SUBTYPE = G.subtype, PILE = K.QUARRY_PILE_COMMAND })
  clickable(pile, core.allocateAssembly(templates.luaThenAction, { PAD = toggle, ACTION = pileTool }),
    "the quarry panel", items, guarded, tab, K.QUARRY_PILE_COMMAND)
  local justChosen = false     -- a count was just chosen: its click kept off the map until let go
  for i = 1, K.PILE_MOST do
    options[i] = added["pileOption" .. i]
    clickable(options[i], function()
      amount, open, justChosen = i, false, true
    end, "the stone pile list", items, guarded, tab)
  end
  local owner = { items = items }
  local rect, listRect = C.takeRect(data), C.takeRect(data)
  local thumbs = nil
  local function makeThumbs()
    thumbs = {}
    local ok, pictures = pcall(C.buildingPictures, G, B)
    if not ok then return end
    thumbs[1] = pictures(K.QUARRY_COMMAND) or nil
    thumbs[2] = pictures(K.QUARRY_PILE_COMMAND) or nil
  end

  -- New piles placed with the pile tool get the chosen stone count.
  local function fill()
    if rd32(G.subtype) ~= K.QUARRY_PILE_COMMAND then
      seen = nil
      return
    end
    local now = pilesNow()
    if seen == nil then
      seen = now
      return
    end
    for id in pairs(now) do
      if not seen[id] and rd32(building(id) + K.BUILDING.stone) == 0 then
        wr32(building(id) + K.BUILDING.stone, amount)
        recount(buildings, id)
        redraw(T, id)
      end
    end
    seen = now
  end

  local P = K.QUARRY_PANEL
  local H = K.HEIGHT_PANEL
  painter(added.quarryPanel, function()
    for _, address in ipairs(items) do wr16(address + ITEM_HIDDEN, 1) end
    data.lateOverlay = nil
    local command = rd32(G.subtype)
    if rd32(R.gameMode) ~= K.MAP_EDITOR or (command ~= K.QUARRY_COMMAND and command ~= K.QUARRY_PILE_COMMAND) then
      open, seen, justChosen = false, nil, false
      C.markRect(rect, 0, 0, 0, 0)
      C.markRect(listRect, 0, 0, 0, 0)
      return
    end
    fill()
    if thumbs == nil then makeThumbs() end
    local labels = { P.quarryLabel, string.format("%s: %d v", P.pileLabel, amount) }
    local entries, rowWidth, thumbHeight = {}, 0, 0
    for k = 1, 2 do
      local thumb = thumbs[k]
      local w = math.max(D.width(labels[k]), thumb and thumb.width or 0) + 2 * TOOLTIP_PADDING
      entries[k] = { item = k == 1 and quarry or pile, width = w, thumb = thumb, label = labels[k],
        chosen = command == (k == 1 and K.QUARRY_COMMAND or K.QUARRY_PILE_COMMAND) }
      thumbHeight = math.max(thumbHeight, thumb and thumb.height or 0)
      rowWidth = rowWidth + w
    end
    rowWidth = rowWidth + P.gap
    local cellHeight = TOOLTIP_LINE + P.inset + thumbHeight + 2 * P.inset
    local total = rowWidth + 2 * TOOLTIP_PADDING
    local height = cellHeight + 2 * TOOLTIP_PADDING
    -- 79.6: above the building menu, where the tab's other panels sit
    local menuX = rd32(B.menu + MENU_X)
    local left = math.floor(math.max((rd32(G.screenWidth) - total) / 2 + (K.PANEL_SHIFT[tab] or K.PANEL_SHIFT[12]),
      layout.PANEL_MARGIN) + 0.5) - menuX
    local top = layout.PANEL_BOTTOM - height
    lane.claim(data, owner, left, top, total, height)
    C.markRect(rect, left, top, total, height)
    local x = left + TOOLTIP_PADDING
    local y = top + TOOLTIP_PADDING
    for _, entry in ipairs(entries) do
      entry.x = x
      D.place(entry.item, x, y, entry.width, cellHeight)
      x = x + entry.width + P.gap
    end
    -- the list: a grid of the counts above the pile's entry
    local optionWidth = D.width("48") + 2 * TOOLTIP_PADDING
    local columns = P.columns
    local listRows = (K.PILE_MOST + columns - 1) // columns
    local listWidth, listHeight = columns * optionWidth, listRows * H.optionHeight
    local listX = math.max(0, entries[2].x + entries[2].width - listWidth)
    local listTop = top - H.dropdown - listHeight
    if open then
      for i = 1, K.PILE_MOST do
        local c, r = (i - 1) % columns, (i - 1) // columns
        D.place(options[i], listX + c * optionWidth, listTop + r * H.optionHeight, optionWidth, H.optionHeight)
      end
      C.markRect(listRect, listX, listTop, listWidth, listHeight)
    elseif justChosen and leftHeld() then
      C.markRect(listRect, listX, listTop, listWidth, listHeight)
    else
      justChosen = false
      C.markRect(listRect, 0, 0, 0, 0)
    end

    local offsetX = rd32(B.menu + MENU_X) - rd32(B.menu + MENU_SCROLL) + rd32(G.cameraX)
    local offsetY = rd32(B.menu + MENU_Y) + rd32(G.cameraY)
    local target = rd32(G.pencil + PENCIL_TARGET)
    wr32(G.pencil + PENCIL_TARGET, MAP_LAYER)
    D.roundedBox(G.pencil, offsetX + left, offsetY + top, offsetX + left + total, offsetY + top + height, BOX_BLEND)
    for _, entry in ipairs(entries) do
      local l, t = offsetX + entry.x, offsetY + y
      if rd16(entry.item + ITEM_HOVERED) ~= 0 then
        D.roundedBox(G.pencil, l, t, l + entry.width, t + cellHeight, BOX_BLEND)
      end
      if entry.chosen then D.outline(l, t, l + entry.width, t + cellHeight) end
      if entry.thumb then
        D.blit(entry.thumb.address, l + (entry.width - entry.thumb.width) // 2,
          t + cellHeight - P.inset - entry.thumb.height)
      end
    end
    wr32(G.pencil + PENCIL_TARGET, target)
    local layer = rd32(G.textLayer)
    wr32(G.textLayer, MAP_LAYER)
    for _, entry in ipairs(entries) do
      D.write(entry.label, offsetX + entry.x + TOOLTIP_PADDING, offsetY + y + P.inset)
    end
    wr32(G.textLayer, layer)
    if open then
      local shown = amount
      data.lateOverlay = function()
        hideUnder(data, owner, listX, listTop, listWidth, listHeight)
        local l, t = offsetX + listX, offsetY + listTop
        local was = rd32(G.pencil + PENCIL_TARGET)
        wr32(G.pencil + PENCIL_TARGET, MAP_LAYER)
        for _ = 1, 3 do D.roundedBox(G.pencil, l, t, l + listWidth, t + listHeight, BOX_BLEND) end
        for i = 1, K.PILE_MOST do
          local c, r = (i - 1) % columns, (i - 1) // columns
          local ol, ot = l + c * optionWidth, t + r * H.optionHeight
          if rd16(options[i] + ITEM_HOVERED) ~= 0 then
            D.roundedBox(G.pencil, ol, ot, ol + optionWidth, ot + H.optionHeight, BOX_BLEND)
          end
          if i == shown then D.outline(ol, ot, ol + optionWidth, ot + H.optionHeight) end
        end
        wr32(G.pencil + PENCIL_TARGET, was)
        local textWas = rd32(G.textLayer)
        wr32(G.textLayer, MAP_LAYER)
        for i = 1, K.PILE_MOST do
          local c, r = (i - 1) % columns, (i - 1) // columns
          local text = tostring(i)
          D.write(text, l + c * optionWidth + (optionWidth - D.width(text)) // 2,
            t + r * H.optionHeight + (H.optionHeight - TOOLTIP_LINE) // 2 + 2)
        end
        wr32(G.textLayer, textWas)
      end
    end
    drawTooltipOnTop(data)
  end, "the quarry panel")
end

---------------------------------------------------------------------------------------
-- The random ruin button: after each click on the map with a ruin chosen, another ruin of the
-- same size (the game's building sizes) is chosen at random.
---------------------------------------------------------------------------------------

local function ruinPanel(G, B, data, added, guarded, tab)
  local GB = setmetatable({ menu = B.menu }, { __index = G })
  local R = C.resolvePipette(G)
  local D = drawing(G)
  local sizeOf = core.exposeCode(scan(K.AOB_BUILDING_SIZE, "the building sizes"), 2, 1)
  local sizes, bySize = {}, {}
  for command in pairs(B.buttons[K.TAB_RUINS]) do
    local size = sizeOf(0, command)
    if size >= 1 and size <= 13 then
      sizes[command] = size
      bySize[size] = bySize[size] or {}
      table.insert(bySize[size], command)
    end
  end
  for _, list in pairs(bySize) do table.sort(list) end
  local asyncKey = core.exposeCode(core.allocateAssembly(templates.undoKeyState, { IMPORT = R.keyState }), 1, 0)
  local function leftHeld() return (asyncKey(K.LEFT_BUTTON) % 0x10000) >= 0x8000 end
  local on, pressed = false, false
  local function pick()
    local tool = rd32(G.subtype)
    local list = sizes[tool] and bySize[sizes[tool]] or nil
    if list == nil or #list < 2 then return end
    local others = {}                        -- any but the one just placed
    for _, command in ipairs(list) do if command ~= tool then others[#others + 1] = command end end
    wr32(G.subtype, others[math.random(#others)])
  end
  local button, items = added.ruinRandom, {}
  clickable(button, function()
    on = not on
    if on then pick() end
  end, "the random ruin button", items, guarded, tab)
  local owner = { items = items }
  local rect = C.takeRect(data)
  local box = K.CHECK_BOX_SIZE
  painter(added.ruinRandomPanel, function()
    wr16(button + ITEM_HIDDEN, 1)
    if rd32(R.gameMode) ~= K.MAP_EDITOR then
      C.markRect(rect, 0, 0, 0, 0)
      return
    end
    -- a click on the map with a ruin chosen: the next ruin once the button is let go
    local held = leftHeld()
    if on and sizes[rd32(G.subtype)] ~= nil then
      if held and rd32(G.onMap) ~= 0 then pressed = true end
      if pressed and not held then
        pressed = false
        pick()
      end
    else
      pressed = false
    end
    local tool = rd32(G.subtype)
    local label = K.RANDOM_RUIN.label .. (on and ": on" or ": off")
    if sizes[tool] ~= nil then
      label = label .. string.format(" (%dx%d, %d ruins)", sizes[tool], sizes[tool], #bySize[sizes[tool]])
    end
    local width = D.width(label) + 2 * TOOLTIP_PADDING
    local total, height = width + 2 * TOOLTIP_PADDING, box + 2 * TOOLTIP_PADDING
    local left, top = lane.spot(GB, data, owner, total, height)
    C.markRect(rect, left, top, total, height)
    local x, y = left + TOOLTIP_PADDING, top + TOOLTIP_PADDING
    D.place(button, x, y, width, box)
    local offsetX = rd32(B.menu + MENU_X) - rd32(B.menu + MENU_SCROLL) + rd32(G.cameraX)
    local offsetY = rd32(B.menu + MENU_Y) + rd32(G.cameraY)
    local target = rd32(G.pencil + PENCIL_TARGET)
    wr32(G.pencil + PENCIL_TARGET, MAP_LAYER)
    D.roundedBox(G.pencil, offsetX + left, offsetY + top, offsetX + left + total, offsetY + top + height, BOX_BLEND)
    local l, t = offsetX + x, offsetY + y
    if rd16(button + ITEM_HOVERED) ~= 0 then D.roundedBox(G.pencil, l, t, l + width, t + box, BOX_BLEND) end
    D.outline(l, t + 3, l + width, t + box - 3)
    if on then D.outline(l + 1, t + 4, l + width - 1, t + box - 4) end
    wr32(G.pencil + PENCIL_TARGET, target)
    local layer = rd32(G.textLayer)
    wr32(G.textLayer, MAP_LAYER)
    D.write(label, l + TOOLTIP_PADDING, t + (box - TOOLTIP_LINE) // 2 + 2)
    wr32(G.textLayer, layer)
    drawTooltipOnTop(data)
  end, "the random ruin button")
end

-- Sets the panels up once C.build has inserted their items.
function C.farmQuarry(G, B, O, data, added, guarded, lists)
  for _, list in ipairs(lists) do
    local tab = list[1]
    if added.farmPanel ~= nil and list[2][#list[2]] == "farmPanel" then
      local ok, problem = pcall(farmPanel, G, B, O, data, added, guarded, tab)
      if not ok then
        log(ERROR, "The farm tile panel is off.")
        log(WARNING, tostring(problem))
      end
    elseif added.ruinRandomPanel ~= nil and list[2][#list[2]] == "ruinRandomPanel" then
      local ok, problem = pcall(ruinPanel, G, B, data, added, guarded, tab)
      if not ok then
        log(ERROR, "The random ruin button is off.")
        log(WARNING, tostring(problem))
      end
    elseif added.transferPanel ~= nil and list[2][#list[2]] == "transferPanel" then
      local ok, problem = pcall(transferPanel, G, B, O, data, added, guarded, tab)
      if not ok then
        log(ERROR, "Moving a player's things to another player is off.")
        log(WARNING, tostring(problem))
      end
    elseif list[3] ~= nil and added[list[3].prefix .. "Panel"] ~= nil then
      local S = list[3]
      if S.needsToolbar then S.toolbar = B.toolbar end
      local ok, problem = pcall(function()
        if S.needsEffects then resolveEffects(G, B) end
        frozenPanel(G, B.menu, O, data, added, guarded, tab, S)
      end)
      if not ok then
        log(ERROR, MODULE_NAME .. ": " .. S.what .. " is off.")
        log(WARNING, tostring(problem))
      end
    elseif added.quarryPanel ~= nil and list[2][#list[2]] == "quarryPanel" then
      local ok, problem = pcall(quarryPanel, G, B, data, added, guarded, tab)
      if not ok then
        log(ERROR, "The quarry panel is off.")
        log(WARNING, tostring(problem))
      end
    end
  end
end

return true
