local layout = require("editor.layout")
local templates = layout.templates
local K = layout.K
local C = layout.C
local AOB_GAME_MODE = layout.AOB_GAME_MODE
local GAME_MODE_OPERAND = layout.GAME_MODE_OPERAND
local memory = require("editor.memory")
local scan = memory.scan
local expectBytes = memory.expectBytes
local readCallTarget = memory.readCallTarget
local rd32 = memory.rd32
local rd8 = memory.rd8
local patchJump = require("editor.menu_install").patchJump

-- The Keep ground height check box (brush panel), one byte: on at the start with water.any_height,
-- always 0 without it.
function C.keepHeightFlag(on)
  if C.keepHeightCell == nil then C.keepHeightCell = core.allocate(4, true) end
  if on then core.writeByte(C.keepHeightCell, 1) end
  return C.keepHeightCell
end

-- The moat panel's choice decides the mode the editor's moat click sends.
function C.patchMoatClick(self, data)
  local site = scan(K.AOB_MOAT_CLICK, "the moat click")
  patchJump(self, site, K.MOAT_CLICK_SIZE, core.allocateAssembly(templates.moatClick, {
    MOAT_MODE = data.moatMode, PLANNED = K.MOAT_PLANNED, MOAT_TOOL = K.MOAT_TOOL, BACK = site + K.MOAT_CLICK_SIZE,
  }))
end

-- 79.2: the moat tools' brush size, and the patches that make them use the brush.
function C.moatSizeWord()
  if C.moatSizeCell == nil then
    C.moatSizeCell = core.allocate(4, true)
    memory.wr32(C.moatSizeCell, K.MOAT_BRUSH_SIZE)
  end
  return C.moatSizeCell
end
function C.patchMoatBrush(self)
  if C.brushState == nil or not C.brushState.installed then error("the brush shapes are not on", 0) end
  local gameMode = rd32(scan(AOB_GAME_MODE, "the game mode") + GAME_MODE_OPERAND)
  local M, editor = K.MOAT_BRUSH, K.MAP_EDITOR
  local click = scan(K.AOB_MOAT_BRUSH_CLICK, "the moat click's size") + M.click
  local cursor = scan(K.AOB_MOAT_BRUSH_CURSOR, "the moat cursor's size") + M.cursor
  local preview = scan(K.AOB_MOAT_BRUSH_PREVIEW, "the moat preview")
  local count = scan(K.AOB_MOAT_BRUSH_COUNT, "the moat's tile count") + M.count
  local walk = scan(K.AOB_MOAT_BRUSH_WALK, "the moat's tiles")
  local patches = {}
  local function sizeStub(site, back)
    expectBytes(site, { 0xC7, 0x05 }, "the moat's brush size")
    return core.allocateAssembly(templates.moatBrushSize, {
      GAME_MODE = gameMode, MAP_EDITOR = editor, MOAT_SIZE = C.moatSizeWord(), TARGET = rd32(site + 2), BACK = back })
  end
  patches[#patches + 1] = { click, M.sizeBytes, sizeStub(click, click + M.sizeBytes) }
  -- At the cursor the call after the size goes through the stub: UCP2-Legacy's o_engineertent
  -- finds its place by the bytes up to that call's opcode.
  local cursorCall = cursor + M.sizeBytes
  local cursorStub = sizeStub(cursor, readCallTarget(cursorCall, 0, "the moat cursor"))
  patches[#patches + 1] = { preview, M.previewBytes, core.allocateAssembly(templates.moatBrushPreview, {
    GAME_MODE = gameMode, MAP_EDITOR = editor, MOAT_TOOL = K.MOAT_TOOL, REMOVE_TOOL = K.MOAT_REMOVE_TOOL,
    BACK = preview + M.previewBytes, BRUSH = preview + M.previewBrush }) }
  patches[#patches + 1] = { count, M.countBytes, core.allocateAssembly(templates.moatBrushCount, {
    GAME_MODE = gameMode, MAP_EDITOR = editor, BACK = count + M.countBytes }) }
  patches[#patches + 1] = { walk, M.walkBytes, core.allocateAssembly(templates.moatBrushWalk, {
    GAME_MODE = gameMode, MAP_EDITOR = editor, MOAT = walk + M.walkBytes, BRUSH = walk + M.walkBrush }) }
  for _, P in ipairs(patches) do patchJump(self, P[1], P[2], P[3]) end
  C.patchCall(self, cursorCall, cursorStub)
  C.moatBrushOn = true
end

-- 79.4: small waves on every tile of the brush (the click keeps the brush's size).
function C.patchWavesBrush(self)
  local site = scan(K.AOB_WAVES_SIZE, "the small waves click") + K.WAVES_SIZE.site
  self.saved = self.saved or {}
  table.insert(self.saved, { address = site, bytes = core.readBytes(site, K.WAVES_SIZE.size) })
  local nops = {}
  for i = 1, K.WAVES_SIZE.size do nops[i] = 0x90 end
  core.writeCode(site, nops)
end

-- setTerrain's moat modes: permanent moat (mode 4), and a removal (mode 3) that only touches
-- moat tiles and leaves their ground as it is.
function C.patchMoatModes(self, permanent, keepGround, anyHeight, dugKeep, keepHeight)
  -- shared: the other moat patch changes these bytes
  C.moatModeAt = C.moatModeAt or scan(K.AOB_MOAT_MODE, "the moat modes")
  local base = C.moatModeAt
  local gameMode = rd32(scan(AOB_GAME_MODE, "the game mode") + GAME_MODE_OPERAND)
  local keepEditor = keepHeight and K.MAP_EDITOR or 0xFFFFFFFF
  local keep = C.keepHeightFlag(keepHeight)
  local D = K.MOAT_MODE
  local site = base + D.site
  local plan = site + D.size
  local nextMode = plan + (rd8(site + D.size - 1) & 0xFF)
  expectBytes(plan, { 0x8B, 0x4D, 0x0C, 0x8B, 0x55, 0xE0, 0x8B, 0x84, 0x8A }, "the planned moat")
  expectBytes(nextMode + D.decoration, { 0xC6, 0x81 }, "the moat decoration")
  expectBytes(plan + D.done, { 0xE9 }, "the moat branch's end")
  expectBytes(nextMode + D.addEntry, { 0xE8 }, "the moat list entry")
  if permanent and anyHeight then
    local test = base + D.heightTest
    expectBytes(test, { 0x83, 0xF8, 0x0C, 0x7E, 0x05, 0xE9 }, "the moat height test")
    patchJump(self, test, D.heightTestSize, core.allocateAssembly(templates.moatHeight, {
      PERMANENT = K.MOAT_PERMANENT_MODE, SKIP = test + D.heightTestSize + rd32(test + 6), PASS = site,
      GAME_MODE = gameMode, KEEP_EDITOR = keepEditor, KEEP = keep,
    }))
    C.moatHeightPatched = true
  end
  patchJump(self, site, D.size, core.allocateAssembly(templates.moatModes, {
    PERMANENT = permanent and K.MOAT_PERMANENT_MODE or 0xFFFFFFFF, KEEP_GROUND = keepGround and 1 or 0,
    DUG_KEEP = (permanent and dugKeep) and K.MOAT_DUG_KEEP_MODE or 0xFFFFFFFF,
    PERMANENT_DROP = anyHeight and K.MOAT_PERMANENT_DROP or 0xFF, KEEP = keep,
    UNPLAN = ~K.MOAT_PLANNED_FLAG & 0xFFFFFFFF, GAME_MODE = gameMode, KEEP_EDITOR = keepEditor,
    ADD_ENTRY = readCallTarget(nextMode, D.addEntry, "the moat list entry"),
    LOGIC = rd32(plan + D.logic), HEIGHT = rd32(base + D.height), DECORATION = rd32(nextMode + D.decoration + 2),
    MOAT_FLAGS = K.MOAT_FLAGS, DUG = K.MOAT_DUG_FLAG, GROUND = K.GROUND_HEIGHT,
    UNMOAT = ~K.MOAT_FLAGS & 0xFFFFFFFF, UNMOAT_PLAIN = ~(K.MOAT_FLAGS | K.PLAIN2_FLAG) & 0xFFFFFFFF,
    CLEAR_DATA = readCallTarget(nextMode, D.clear, "clearMoatDataAtTile"),
    DONE = plan + D.done + 5 + rd32(plan + D.done + 1), PLAN = plan, NEXT = nextMode,
  }))
end

-- Moat, beach and swamp on any height (water.any_height): in the map editor setTerrain leaves the
-- height of moat, beach and marsh tiles as it is (also the moat's height limit of 12 goes, unless
-- the castle moat patch already lifted it), and marsh tiles show swamp at any height.
local function signed(v) return v >= 0x80000000 and v - 0x100000000 or v end
local function keepHeightAt(self, site, size, gameMode, what)
  local bytes = core.readBytes(site, size)
  local list = {}
  for i, b in ipairs(bytes) do list[i] = string.format("0x%02X", b) end
  patchJump(self, site, size, core.allocateAssembly(templates.keepHeight:gsub("ORIGINAL", "db " .. table.concat(list, ",")), {
    GAME_MODE = gameMode, MAP_EDITOR = K.MAP_EDITOR, KEEP = C.keepHeightFlag(true), BACK = site + size,
  }))
end
function C.patchWaterAnyHeight(self, unmodded)
  local gameMode = rd32(scan(AOB_GAME_MODE, "the game mode") + GAME_MODE_OPERAND)
  -- shared: the other moat patch changes these bytes
  C.moatModeAt = C.moatModeAt or scan(K.AOB_MOAT_MODE, "the moat modes")
  local base = C.moatModeAt
  local writes = {}
  for i, at in ipairs(K.MOAT_HEIGHT_WRITES) do
    writes[i] = base + at
    expectBytes(writes[i], { 0x8B }, "a moat height write")
    expectBytes(writes[i] + 3, { 0x03 }, "a moat height write")
    expectBytes(writes[i] + 6, { 0xC6 }, "a moat height write")
    if rd32(writes[i] + 8) ~= rd32(base + K.MOAT_MODE.height) then error("a moat height write is not the one this module knows", 0) end
  end
  local marsh = scan(K.AOB_MARSH_HEIGHT, "the marsh height") + K.MARSH_HEIGHT
  local beach = scan(K.AOB_BEACH_HEIGHT, "the beach height") + K.BEACH_HEIGHT
  local S = K.SWAMP_PICTURE
  local pictureBase = scan(K.AOB_SWAMP_PICTURE, "the swamp picture")
  local picture = pictureBase + S.site
  expectBytes(pictureBase + S.tile - 2, { 0x8B, 0x82 }, "the swamp picture's tile")
  local high = picture + S.size + signed(rd32(picture + 5))
  local F = K.SWAMP_FLAG
  local flag = scan(K.AOB_SWAMP_FLAG, "the ground picture flag")
  expectBytes(flag + F.done, F.doneBytes, "the ground picture flag")
  local M = K.SWAMP_UNMODDED
  expectBytes(flag + M.test, M.testBytes, "the ground kind")
  local R, rocks = K.SWAMP_ROCKS, nil
  if unmodded then
    rocks = scan(K.AOB_SWAMP_ROCKS, "the rocks at a drop")
    if rd32(rocks + R.mode) ~= gameMode then error("the rocks at a drop test another game mode", 0) end
  end
  if not C.moatHeightPatched then
    local D = K.MOAT_MODE
    local test = base + D.heightTest
    expectBytes(test, { 0x83, 0xF8, 0x0C, 0x7E, 0x05, 0xE9 }, "the moat height test")
    patchJump(self, test, D.heightTestSize, core.allocateAssembly(templates.moatHeight, {
      PERMANENT = 0xFFFFFFFF, SKIP = test + D.heightTestSize + rd32(test + 6), PASS = base + D.site,
      GAME_MODE = gameMode, KEEP_EDITOR = K.MAP_EDITOR, KEEP = C.keepHeightFlag(true),
    }))
  end
  for _, site in ipairs(writes) do keepHeightAt(self, site, K.HEIGHT_WRITE_SIZE, gameMode) end
  keepHeightAt(self, marsh, K.HEIGHTS_SIZE, gameMode)
  keepHeightAt(self, beach, K.HEIGHTS_SIZE, gameMode)
  patchJump(self, picture, S.size, core.allocateAssembly(templates.swampPicture, {
    HIGH = high, TILE = rd32(pictureBase + S.tile), LOGIC = K.LOGIC_LAYER, MARSH = K.MARSH_FLAG, BACK = picture + S.size,
  }))
  patchJump(self, flag, F.size, core.allocateAssembly(templates.swampFlag, {
    LOGIC = K.LOGIC_LAYER, MARSH = K.MARSH_FLAG, BACK = flag + F.size, DONE = flag + F.done,
    UNMODDED = unmodded and 1 or 0, GAME_MODE = gameMode, MAP_EDITOR = K.MAP_EDITOR,
    GROUND = rd32(flag + M.ground), EARTH = M.earth, ROCK = M.rock,
  }))
  if rocks ~= nil then
    local back = rocks + R.site + R.size
    patchJump(self, rocks + R.site, R.size, core.allocateAssembly(templates.swampNoRocks, {
      GAME_MODE = gameMode, MAP_EDITOR = K.MAP_EDITOR, LAND = back + signed(rd32(rocks + R.land)),
      TILE = rd32(rocks + R.tile), LOGIC = K.LOGIC_LAYER, MARSH = K.MARSH_FLAG, BACK = back,
    }))
  end
end

-- Moat on marsh in the map editor: the marsh stays under it.
function C.patchMoatMarsh(self)
  local site = scan(K.AOB_MOAT_MARSH, "the moat's marsh test") + K.MOAT_MARSH.site
  patchJump(self, site, K.MOAT_MARSH.size, core.allocateAssembly(templates.moatMarsh, {
    GAME_MODE = rd32(scan(AOB_GAME_MODE, "the game mode") + GAME_MODE_OPERAND), MAP_EDITOR = K.MAP_EDITOR,
    BACK = site + K.MOAT_MARSH.size,
  }))
end

return true
