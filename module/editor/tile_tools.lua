local layout = require("editor.layout")
local templates = layout.templates
local MODULE_NAME = layout.MODULE_NAME
local ITEM_TYPE = layout.ITEM_TYPE
local ITEM_X = layout.ITEM_X
local ITEM_Y = layout.ITEM_Y
local ITEM_WIDTH = layout.ITEM_WIDTH
local ITEM_HEIGHT = layout.ITEM_HEIGHT
local ITEM_ACTION = layout.ITEM_ACTION
local ITEM_RENDER = layout.ITEM_RENDER
local ITEM_RENDER_TYPE = layout.ITEM_RENDER_TYPE
local ITEM_TEXT = layout.ITEM_TEXT
local ITEM_CONTROL = layout.ITEM_CONTROL
local ITEM_HOVERED = layout.ITEM_HOVERED
local ITEM_HIDDEN = layout.ITEM_HIDDEN
local TYPE_EVERY_FRAME = layout.TYPE_EVERY_FRAME
local TYPE_CLICKABLE = layout.TYPE_CLICKABLE
local RENDER_NONE = layout.RENDER_NONE
local RENDER_SIMPLE = layout.RENDER_SIMPLE
local PLACED_BY_CONTROL = layout.PLACED_BY_CONTROL
local MENU_X = layout.MENU_X
local MENU_Y = layout.MENU_Y
local MENU_SCROLL = layout.MENU_SCROLL
local BOX_BLEND = layout.BOX_BLEND
local TEXTURES = layout.TEXTURES
local K = layout.K
local C = layout.C
local memory = require("editor.memory")
local scan = memory.scan
local expectBytes = memory.expectBytes
local readCallTarget = memory.readCallTarget
local item = memory.item
local dwordList = memory.dwordList
local rd32 = memory.rd32
local rd16 = memory.rd16
local rd8 = memory.rd8
local wr32 = memory.wr32
local wr16 = memory.wr16
local makePanel = require("editor.ui").makePanel
local patchJump = require("editor.menu_install").patchJump

-- (52, the path views in games: editor/ingame.lua)

---------------------------------------------------------------------------------------
-- 53: Enable tile and Disable tile, a second row in the Rocks menu
---------------------------------------------------------------------------------------

-- The first tile of each of the map's 400 rows (row y holds 2 (y + 1) tiles above the middle,
-- 2 (400 - y) below it).
local rowStart = {}
do
  local at = 0
  for y = 0, K.MAP_SIZE - 1 do
    rowStart[y] = at
    at = at + (y < K.MAP_SIZE // 2 and 2 * (y + 1) or 2 * (K.MAP_SIZE - y))
  end
end

-- Whether a tile lies inside the map size, away from the rings resetHeightAndMapBorders marks
-- (0x10 / 0x20 two tiles deep on both ends of every row, (400 - size) / 2 rows and tiles in).
function C.tileInsideSize(size, y, tile)
  local border = (K.MAP_SIZE - size) // 2
  if y < border or y > K.MAP_SIZE - 1 - border then return false end
  local length = y < K.MAP_SIZE // 2 and 2 * (y + 1) or 2 * (K.MAP_SIZE - y)
  local column = tile - rowStart[y]
  return column >= border + 2 and column <= length - 3 - border
end

function C.tileTools(M)
  local G, O, data, added = M.G, M.O, M.data, M.added
  local R = C.resolvePipette(G)
  local T = R.tileMap
  local valid = C.resolveValidTiles()
  local sizeWord = rd32(scan(K.AOB_SIZE_WORD, "the map size") + K.SIZE_WORD)
  local compass = scan(K.AOB_COMPASS_DRAW, "the compass picture")
  local gm, first = rd8(compass + K.COMPASS_DRAW.gm) & 0xFF, rd8(compass + K.COMPASS_DRAW.first) & 0xFF
  local allChanged = core.exposeCode(readCallTarget(scan(K.AOB_ALL_CHANGED, "the map redraw"), K.ALL_CHANGED,
    "the map redraw"), 1, 1)
  local links = core.exposeCode(R.links, 3, 1)
  local walk = core.exposeCode(R.walk, 4, 1)
  local redraw = core.exposeCode(R.redraw, 2, 1)
  local mouseSetup, flatSetup = core.exposeCode(R.mouseSetup, 1, 1), core.exposeCode(R.flatSetup, 1, 1)
  local roundedBox = core.exposeCode(G.roundedBox, 6, 1)
  local colourBox = core.exposeCode(G.colourBox, 6, 1)
  local renderGM = core.exposeCode(G.renderGM, 5, 1)
  local B = K.TILE_TOOL_BUTTON
  local state = { last = nil, waitRelease = false }

  local function tileOf(x, y) return rd32(R.rows + y * 12) + x end
  -- The brush: the game's getTileForBrush floods out from the tile under the mouse but never
  -- past a tile that is off, so it is walked here with the flood's own neighbour steps (row
  -- change per direction, tile step per row and direction) over on and off tiles alike.
  local F = K.BRUSH_FLOOD
  local rowStep = rd32(scan(F.aobRowStep, "the brush's tile steps") + F.rowStep)
  local yTable = rd32(scan(F.aobYStep, "the brush's row steps") + F.yStep)
  local dy = {}
  for d = 0, F.directions - 1 do
    local v = rd32(yTable + d * F.yStride) & 0xFFFFFFFF
    dy[d] = v >= 0x80000000 and v - 0x100000000 or v
  end
  local function brushTiles(x, y, count)
    local start = tileOf(x, y)
    local list, seen, head = { { start, y } }, { [start] = true }, 1
    while head <= #list and #list < count do
      local tile, ty = list[head][1], list[head][2]
      head = head + 1
      for d = 0, F.directions - 1 do
        local ny = ty + dy[d]
        local step = rd32(rowStep + ty * F.rowStride + d * F.stepStride) & 0xFFFFFFFF
        local nt = tile + (step >= 0x80000000 and step - 0x100000000 or step)
        if ny >= 0 and ny < K.MAP_SIZE and nt >= 0 and nt < K.MAP_TILES and not seen[nt] then
          seen[nt] = true
          list[#list + 1] = { nt, ny }
          if #list >= count then break end
        end
      end
    end
    return list
  end
  local function apply(tool, x, y)
    local count = rd32(R.brushSizes + rd32(T + R.brushField) * 4)
    local size = rd32(sizeWord)
    local changed = {}
    if O.undo ~= nil then O.undo.beginEdit() end
    for _, entry in ipairs(brushTiles(x, y, count)) do
      local tile, ty = entry[1], entry[2]
      if tile >= 0 and tile < K.MAP_TILES and ty >= 0 and ty < K.MAP_SIZE then
        local tx = tile - rd32(R.rows + ty * 12)
        local at = valid + ty * K.MAP_SIZE + tx
        local logic = rd32(T + R.logic + tile * 4) & 0xFFFFFFFF
        if tx >= 0 and tx < K.MAP_SIZE then
          if tool == K.TILE_OFF_TOOL then
            -- not under a building, wall or keep (they would be cut in parts); trees and rocks are fine
            if (rd8(at) ~= 0 or logic & K.MAP_BORDER == 0) and rd16(T + K.TMS.building + tile * 2) == 0
                and logic & K.TILE_OFF_BLOCKERS == 0 then
              wr32(T + R.logic + tile * 4, logic | K.TILE_OFF_FLAG)
              core.writeByte(at, 0)
              changed[#changed + 1] = { tile, ty }
            end
          elseif C.tileInsideSize(size, ty, tile) and (rd8(at) == 0 or logic & K.MAP_BORDER ~= 0) then
            wr32(T + R.logic + tile * 4, logic & ~K.MAP_BORDER & 0xFFFFFFFF)
            core.writeByte(at, 1)
            changed[#changed + 1] = { tile, ty }
          end
        end
      end
    end
    if #changed == 0 then return end
    for _, at in ipairs(changed) do links(R.pathFinding, at[2], at[1]) end
    wr32(T + R.logicFlag, 1)
    wr32(R.macroFlag, 1)
    walk(R.pathFinding, K.WALK_RADIUS, x, y)
    redraw(R.minimap, 2)
    allChanged(T)
  end

  -- Every frame, before the map click handler: while a tile tool is chosen and the click is
  -- held on the map, each new tile under the mouse gets the tool (the brush around it).
  local function tick()
    local tool = rd32(G.subtype)
    if tool ~= K.TILE_ON_TOOL and tool ~= K.TILE_OFF_TOOL then
      state.last, state.waitRelease = nil, false
      return
    end
    if rd32(R.gameMode) ~= K.MAP_EDITOR then return end
    if rd32(R.clickHeld) == 0 then
      state.last, state.waitRelease = nil, false
      return
    end
    if state.waitRelease or rd32(G.onMap) == 0 then return end
    if rd32(R.flatView) ~= 0 then
      flatSetup(R.viewport)
    else
      mouseSetup(R.viewport)
      -- Holes have no rendered tile. Use the flat cursor's tile when Enable hits tile zero.
      if tool == K.TILE_ON_TOOL and rd32(R.mouseY) == 0 and tileOf(rd32(R.mouseX), 0) == 0 then
        flatSetup(R.viewport)
      end
    end
    local x, y = rd32(R.mouseX), rd32(R.mouseY)
    if x < 0 or y < 0 or x >= K.MAP_SIZE or y >= K.MAP_SIZE then return end
    local tile = tileOf(x, y)
    if tile == 0 or tile == state.last then return end
    state.last = tile
    apply(tool, x, y)
  end
  local tickItem = added.tileTick
  wr32(tickItem + ITEM_TYPE, TYPE_EVERY_FRAME)
  wr32(tickItem + ITEM_ACTION, C.luaPad(tick, "the tile tools"))

  -- The buttons: the floats pictures' green and red x in a box, under the Rocks menu's buttons.
  local white
  for _, tab in ipairs({ layout.ROCKS, K.ROCKS_SKIRMISH }) do
    local on, off = added["tileOn" .. tab], added["tileOff" .. tab]
    if on ~= nil and off ~= nil then
      local rocks = {}
      for _, rock in ipairs(G.rockButtons) do
        if rock.block == tab then rocks[#rocks + 1] = item(M.newTable, M.moved(rock.index)) end
      end
      for _, entry in ipairs({ { on, K.TILE_ON_TOOL, K.TILE_ON_PICTURE, 0 }, { off, K.TILE_OFF_TOOL, K.TILE_OFF_PICTURE, 1 } }) do
        local into, tool, picture, column = entry[1], entry[2], entry[3], entry[4]
        wr32(into + ITEM_TYPE, TYPE_CLICKABLE)
        wr32(into + ITEM_WIDTH, B.width)
        wr32(into + ITEM_HEIGHT, B.height)
        wr32(into + ITEM_ACTION, C.luaPad(function()
          wr32(G.subtype, tool)
          state.waitRelease = true
        end, "a tile tool button"))
        wr32(into + ITEM_TEXT, 0)
        wr16(into + ITEM_CONTROL, -1)
        wr16(into + ITEM_HIDDEN, 1)
        wr32(into + ITEM_RENDER_TYPE, RENDER_SIMPLE)
        wr32(into + ITEM_RENDER, C.luaPad(function()
          if rd16(into + ITEM_HIDDEN) ~= 0 then return end
          local l = rd32(G.menu + MENU_X) - rd32(G.menu + MENU_SCROLL) + rd32(into + ITEM_X)
          local t = rd32(G.menu + MENU_Y) + rd32(into + ITEM_Y)
          roundedBox(G.pencil, l, t, l + B.width, t + B.height, BOX_BLEND)
          if rd16(into + ITEM_HOVERED) ~= 0 then roundedBox(G.pencil, l, t, l + B.width, t + B.height, BOX_BLEND) end
          if rd32(G.subtype) == tool then
            white = rd32(G.pixelFormat) == 0x565 and 0xFFFF or 0x7FFF
            colourBox(G.pencil, l, t, l + B.width, t + 1, white)
            colourBox(G.pencil, l, t + B.height - 1, l + B.width, t + B.height, white)
            colourBox(G.pencil, l, t, l + 1, t + B.height, white)
            colourBox(G.pencil, l + B.width - 1, t, l + B.width, t + B.height, white)
          end
          wr32(G.drawMode, 0)
          renderGM(G.textures, gm, first + picture, l + (B.width - B.icon[1]) // 2, t + (B.height - B.icon[2]) // 2)
        end, "a tile tool button"))
        M.tooltips[#M.tooltips + 1] = { item = into, lines = function() return { K.TILE_TOOL_NAMES[tool] } end,
          raise = K.CHECK_BOX_TOOLTIP_RAISE }
        M.guarded[#M.guarded + 1] = into
        M.guarded[#M.guarded + 1] = tab
        -- A second row: under the leftmost rock button, side by side.
        M.places[#M.places + 1] = function(measure)
          local left, bottom = nil, nil
          for _, address in ipairs(rocks) do
            local x = rd32(address + ITEM_X)
            if (x & 0xFFFFFFFF) == PLACED_BY_CONTROL then return false end
            local w, h = measure(address)
            if w == nil then return false end
            left = math.min(left or x, x)
            bottom = math.max(bottom or 0, rd32(address + ITEM_Y) + h)
          end
          if left == nil then return true end
          wr32(into + ITEM_X, left + column * (B.width + B.gap))
          wr32(into + ITEM_Y, bottom + B.below)
          wr16(into + ITEM_HIDDEN, 0)
          return true
        end
      end
    end
  end
end

---------------------------------------------------------------------------------------
-- 54.1: ground and water textures below objects
---------------------------------------------------------------------------------------

-- The Below objects box: a panel of one check box above the Textures and Water menus while a
-- ground or water tool is chosen.
function C.belowObjectsPanel(M)
  local G, data, added = M.G, M.data, M.added
  data.belowObjects = data.belowObjects or core.allocate(4, true)
  local commands = {}
  for param, button in pairs(G.buttons) do
    if button.block == TEXTURES or button.block == K.WATER then commands[#commands + 1] = param end
  end
  for _, extra in ipairs({ layout.GRAVEL_COMMAND, layout.IRON_COMMAND }) do commands[#commands + 1] = extra end
  for _, decoration in ipairs(K.WATER_DECORATIONS) do commands[#commands + 1] = decoration.command end
  commands[#commands + 1] = -1
  for _, tab in ipairs({ TEXTURES, K.WATER }) do
    local box, render = added["below" .. tab], added["belowPanel" .. tab]
    if box ~= nil and render ~= nil then
      wr32(box + ITEM_TYPE, TYPE_CLICKABLE)
      wr32(box + ITEM_ACTION, core.allocateAssembly(templates.flip, { FLAG = data.belowObjects }))
      wr32(box + ITEM_RENDER_TYPE, RENDER_NONE)
      wr32(box + ITEM_TEXT, 0)
      wr16(box + ITEM_CONTROL, -1)
      wr16(box + ITEM_HIDDEN, 1)
      M.guarded[#M.guarded + 1] = box
      M.guarded[#M.guarded + 1] = tab
      local panel = { items = { box }, info = added.info }
      local paint = makePanel(G, { counts = false }, data, panel, function()
        local on = rd8(data.belowObjects) ~= 0
        return { { item = box, image = on and K.CHECKED_IMAGE or K.UNCHECKED_IMAGE, label = K.BELOW_OBJECTS_LABEL,
          chosen = on, minWidth = K.BELOW_OBJECTS_WIDTH }, labelRoom = K.PIPETTE_LABEL_ROOM }
      end)
      wr32(render + ITEM_TYPE, TYPE_CLICKABLE)
      wr32(render + ITEM_RENDER_TYPE, RENDER_SIMPLE)
      wr32(render + ITEM_RENDER, core.allocateAssembly(templates.toolPanel, {
        SUBTYPE = G.subtype, COMMANDS = dwordList(commands), PANEL_ITEMS = dwordList({ box }), ITEM_HIDDEN = ITEM_HIDDEN,
        PAD = C.luaPad(paint, "the Below objects panel"),
      }))
    end
  end
end

-- setTerrain refuses, per terrain branch, tiles with a wall or keep (0x10000400), a building
-- (its layer, 0x100) or a tree or rock (the organism layer): each such test
-- `mov r,[ebp+0xC] / mov r,[ebp-0x20] / <load> / <test> / je ok / jmp <next tile>` starts with
-- a jump to a stub that goes to ok while Below objects is ticked. setLand (the land looks,
-- first) the same with its `test eax,0x10000500 / jne next ...` block. The tile's object flags
-- and wall owner are kept (both paint over them) and put back once the tile is done.
local function objectChecks(next)
  local bytes = core.readBytes(next, K.OBJECT_CHECKS_REACH + 32)
  local function b(i) return bytes[i + 1] end
  local function i32(i) return b(i) | (b(i + 1) << 8) | (b(i + 2) << 16) | (b(i + 3) << 24) end
  local function s8(i) return b(i) >= 0x80 and b(i) - 0x100 or b(i) end
  local function s32(i) local v = i32(i) return v >= 0x80000000 and v - 0x100000000 or v end
  local regs = { [0x45] = true, [0x4D] = true, [0x55] = true }
  local found = {}
  for i = 0, K.OBJECT_CHECKS_REACH - 1 do
    if b(i) == 0x8B and regs[b(i + 1)] and b(i + 2) == 0x0C and b(i + 3) == 0x8B and regs[b(i + 4)]
        and b(i + 5) == 0xE0 then
      local j, k, object = i + 6, nil, false
      if b(j) == 0x8B and i32(j + 3) == K.TILE_LOGIC then
        k = j + 7
        local imm
        if b(k) == 0x25 then imm, k = i32(k + 1), k + 5
        elseif b(k) == 0x81 and (b(k + 1) == 0xE1 or b(k + 1) == 0xE2) then imm, k = i32(k + 2), k + 6 end
        object = imm == 0x10000400 or imm == 0x100
      elseif b(j) == 0x0F and b(j + 1) == 0xBF and (i32(j + 4) == K.TMS.building or i32(j + 4) == K.TILE_ORGANISM)
          and b(j + 8) == 0x85 then
        k, object = j + 10, true
      end
      if object and b(k) == 0x74 then
        local ok, m = k + 2 + s8(k + 1), k + 2
        local target
        if b(m) == 0xEB then target = m + 2 + s8(m + 1)
        elseif b(m) == 0xE9 then target = m + 5 + s32(m + 1) end
        if target == 0 then found[#found + 1] = { at = next + i, ok = next + ok } end
      end
    end
  end
  return found
end

function C.patchBelowObjects(self, data)
  local flag = data.belowObjects
  local next = scan(K.AOB_TERRAIN_NEXT, "setTerrain's next tile")
  local checks = objectChecks(next)
  if #checks ~= K.OBJECT_CHECK_COUNT then
    error(string.format("%s: setTerrain has %d object tests, not the %d this module knows", MODULE_NAME,
      #checks, K.OBJECT_CHECK_COUNT))
  end
  local land = scan(K.AOB_LAND_OBJECTS, "setLand's object tests")
  local landNext = scan(K.AOB_LAND_NEXT, "setLand's next tile")
  local LO = K.LAND_OBJECTS
  expectBytes(land + LO.ok, { 0x80, 0xBC }, "setLand's height check")
  local saved = core.allocate(16, true)        -- tile, flags, map, wall owner
  wr32(saved, 0xFFFFFFFF)
  local common = {
    SAVED_TILE = saved, SAVED_BITS = saved + 4, SAVED_MAP = saved + 8, SAVED_OWNER = saved + 12,
    LOGIC = K.TILE_LOGIC, ORGANISM = K.TILE_ORGANISM, WALL_OWNER = K.TMS.wallOwner, OBJECT_BITS = K.OBJECT_BITS,
    FIRST_ROCK = K.FIRST_ROCK_NUMBER, ROCKY = K.ROCKY,
  }
  local save = C.assemble("objectSave", common)
  local restore = C.assemble("objectRestore", common)
  local stubs = {}
  for _, check in ipairs(checks) do
    stubs[#stubs + 1] = { check.at, 6, C.assemble("terrainObjects", {
      ALLOW = flag, SAVE = save, OK = check.ok, BACK = check.at + 6,
      ORIGINAL_1 = rd32(check.at), ORIGINAL_2 = rd16(check.at + 4) & 0xFFFF,
    }) }
  end
  stubs[#stubs + 1] = { next, K.TERRAIN_NEXT.size, C.assemble("terrainNext", {
    PUT_BACK = restore, BACK = next + K.TERRAIN_NEXT.size,
  }) }
  stubs[#stubs + 1] = { land, LO.size, C.assemble("landObjects", {
    ALLOW = flag, SAVE = save, OK = land + LO.ok, NEXT = land + LO.size + rd32(land + LO.size - 4),
    BACK = land + LO.size,
  }) }
  stubs[#stubs + 1] = { landNext, K.LAND_NEXT.size, C.assemble("landNext", {
    PUT_BACK = restore, BACK = landNext + K.LAND_NEXT.size,
  }) }
  for _, stub in ipairs(stubs) do patchJump(self, stub[1], stub[2], stub[3]) end
end

---------------------------------------------------------------------------------------
-- 54.2: rocks keep the ground below them
---------------------------------------------------------------------------------------

-- placeRock's `and dword [LOGIC],0x1FC1FFB6 / mov byte [DECORATION],0` (the ground back to
-- plain earth) only while Reset ground texture is ticked.
function C.patchRockGround(self, flag)
  local site = scan(K.AOB_ROCK_GROUND, "placeRock's ground")
  local RG = K.ROCK_GROUND
  patchJump(self, site, RG.size, C.assemble("rockGround", {
    RESET = flag, LOGIC = rd32(site + RG.logic), KEPT = rd32(site + RG.kept),
    DECORATION = rd32(site + RG.decoration), BACK = site + RG.size,
  }))
end

return true
