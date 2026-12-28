local layout = require("editor.layout")
local MODULE_NAME = layout.MODULE_NAME
local MENU_ITEM_SIZE = layout.MENU_ITEM_SIZE
local ITEM_TYPE = layout.ITEM_TYPE
local ITEM_WIDTH = layout.ITEM_WIDTH
local ITEM_HEIGHT = layout.ITEM_HEIGHT
local ITEM_ACTION = layout.ITEM_ACTION
local ITEM_RENDER = layout.ITEM_RENDER
local ITEM_X = layout.ITEM_X
local ITEM_PARAM = layout.ITEM_PARAM
local win = require("editor.win")
local TYPE_GROUP_START = layout.TYPE_GROUP_START
local TYPE_END = layout.TYPE_END
local K = layout.K
local C = layout.C
local memory = require("editor.memory")
local scan = memory.scan
local expectBytes = memory.expectBytes
local readCallTarget = memory.readCallTarget
local bytesOf = memory.bytesOf
local writeCString = memory.writeCString
local rd32 = memory.rd32
local rd16 = memory.rd16
local rd8 = memory.rd8
local wr32 = memory.wr32
local wr16 = memory.wr16
local patchJump = require("editor.menu_install").patchJump
local frame = require("editor.frame")
local templates = layout.templates

---------------------------------------------------------------------------------------
-- Extreme maps (58, see docs/extreme-map-format.md)
--   Crusader Extreme saves units, entities, tribes, the enemy unit lists and the control groups
--   in bigger arrays. In Extreme the editor's Save Map dialog gets "Save (Non-Extreme)", which
--   writes regular copies of those sections; regular Crusader asks before loading an Extreme map
--   and converts it while it loads (the file stays as it is).
---------------------------------------------------------------------------------------

-- The section table both games save and load from: { address, 0, size, id << 16 | compressed }.
K.AOB_SECTIONS = "? ? ? ? 00 00 00 00 20 74 02 00 01 00 E9 03 ? ? ? ? 00 00 00 00 20 74 02 00 01 00 09 04"
K.SECTION_SIZE, K.SECTION_COUNT = 16, 122
K.ID = { units = 1015, entities = 1025, tribes = 1016, mapTime = 1023, hotkeys = 1099,
  unitHeads = 1010, entityWords = 1026, entityBytes = 1118 }
K.REGULAR = { units = 0x2C8E40, entities = 0xA9EC0, tribes = 0xFA3E8, mapTime = 0x401D0, hotkeys = 0x30D40 }
K.EXTREME = { units = 0xB23900, entities = 0x153D80, tribes = 0x1FE410, mapTime = 0x82080, hotkeys = 0xC3500 }
K.UNIT = { size = 0x490, regular = 2500, extreme = 10000, alive = 0x8C, next = 0x2A2,
  refs = { 0x2D6, 0x33E, 0x344, 0x436 } }  -- unit ids a unit keeps of other units
K.MAP_ENTITY = { size = 0xE8, regular = 3000, extreme = 6000, alive = 0x28, next = 0x1E, tile = 0x4C, byteIds = 25 }
K.TRIBE = { count = 1250, regular = 0x334, extreme = 0x688, head = 0x38, mask = 400, tail = 0x16C,
  regularTail = 0x1C8, extremeTail = 0x51C }
K.MAP_TIME = { lists = 0x29F64, players = 9, tail = 0x3FEF4, tailSize = 0x2DC }
K.HOTKEYS = { groups = 10, pair = 8 }
K.TILES = 80400

-- Dialogs: the yes/no box (modal 11), its renderer and action; the map dialog's load start.
K.QUESTION_MODAL = 0x0B
K.CODE_SAVE, K.CODE_LOAD, K.CODE_EXPORT = 0x7E50, 0x7E51, 0x7E52
-- 77: the Save dialog's export copy, the smaller button text, the yes/no box's third button.
-- under the dialog's frame, left (Save and Back keep their places; Autosave uses y 270 and the right)
K.EXPORT_BUTTON = { x = 50, y = 408, width = 210, height = 27 }
K.SAVE_TEXT_FONT, K.SAVE_TEXT_DOWN = 0x12, 7                      -- the game's own button text
K.SAVE_TEXT_SITE = 0xB6                                           -- in the Save group renderer
K.AOB_SAVE_TEXT = "A1 ? ? ? ? 8B 0D ? ? ? ? 99 2B C2 6A 01 83 C1 07 D1 F8 03 05 ? ? ? ? 51 50 56 6A 4A B9"
K.AOB_SAVE_ACTION = "81 EC F4 03 00 00 A1 ? ? ? ? 33 C4 89 84 24 F0 03 00 00 8B 84 24 F8 03 00 00 83 C0 02 83 F8 13"
K.AOB_QUESTION_MENU = "68 ? ? ? ? 68 ? ? ? ? 50 68 00 02 00 00 68 96 00 00 00 68 C2 01 00 00 6A FF 6A FF 6A 0B B9"
K.ANSWER = { yes = 0x16, no = 0x17, yesX = 105, noX = 245, threeYes = 25, threeNo = 150,
  third = { x = 275, y = 103, width = 150, height = 27 } }
K.MAP_PATH = { at = 0x7AEE0, type = 0xF, stride = 0x3E9 }
K.EXPORT_FOLDER = { extreme = { from = "mapsextreme", to = "Maps" }, regular = { from = "maps", to = "MapsExtreme" } }
K.AOB_QUESTION_RENDER = "8B 15 ? ? ? ? 55 33 ED 8B C2 83 C9 FF 83 F8 2C"
K.QUESTION_RENDER = { size = 9, box = 0x7F, text = 0xCC, done = 0xDB }
K.AOB_QUESTION_ACTION = "8B 44 24 04 83 E8 16 53 56 57 74"
K.QUESTION_ACTION = { size = 7, clear = 0x73, sound = 0x7F }
K.AOB_LOAD_START = "6A 0E B9 ? ? ? ? C7 05 ? ? ? ? 1F 00 00 00 E8 ? ? ? ? C7 05 ? ? ? ? 01 00 00 00 5E"
K.LOAD_START = { size = 7, manager = 3, pending = 9, activate = 17, loading = 24, wait = 32, path = -0x7E,
  exists = -0x79 }
K.AOB_TEXT_SLOT = "8B 15 ? ? ? ? 83 3C 95 ? ? ? ? 00 0F 84 ? ? ? ? 83 3D ? ? ? ? 00 74"
K.TEXT_SLOT = { text = 0x150, stride = 250, length = 0x90, cursor = 0xD0 }
K.MANAGER_STATE = { from = 0x9C, size = 0x14 }  -- the map dialog's mode flags
K.SAVE_MODAL, K.LOAD_MODAL = 0x0A, 0x09
K.AOB_SAVE_MODAL = "68 ? ? ? ? 68 ? ? ? ? 50 68 00 02 00 00 68 ? ? ? ? 68 ? ? ? ? 6A FF 6A FF 6A 0A B9"
K.SAVE_GROUP, K.SAVE_PARAM, K.LOAD_PARAM = 2, 3, 2
K.SAVE_BUTTON = { x = 50, y = 310, width = 210, height = 27 }
K.REGULAR_BUTTON = { x = 50, y = 230, width = 210, height = 27 }
-- The writer and the regular loader.
K.AOB_WRITE_TABLE = "8B 44 24 24 B9 96 00 00 00 39 4E 0C"
K.AOB_LOAD_SECTION = "8B 56 18 3B D3 76 ? 39 59 04 75"
K.AOB_LOAD_END = "8B 46 10 50 E8 ? ? ? ? 8B 4C 24 18 51"

local TEXT = {
  saveExtreme = { en = "Save (Extreme)", de = "Speichern (Extreme)" },
  saveRegular = { en = "Save (Non-Extreme)", de = "Speichern (Nicht-Extreme)" },
  exportExtreme = { en = "Export to: Maps", de = "Exportieren nach: Maps" },
  exportRegular = { en = "Export to: MapsExtreme", de = "Exportieren nach: MapsExtreme" },
  exportQuestion = {
    en = { "%s is already in %s.", "Replace it?" },
    de = { "%s gibt es schon in %s.", "Ersetzen?" } },
  appendNumber = { en = "Append number", de = "Nummer anh\228ngen" },
  saveQuestion = {
    en = { "%d units and %d objects do not fit into regular Crusader.", "Save without them?" },
    de = { "%d Einheiten und %d Objekte passen nicht in normales Crusader.", "Ohne sie speichern?" } },
  loadQuestion = {
    en = { "This map is in Crusader Extreme format.", "Convert it while loading?" },
    de = { "Diese Karte ist im Format von Crusader Extreme.", "Beim Laden umwandeln?" } },
}

local function language()
  return data.version.getGameLanguage() == "german" and "de" or "en"
end

local wr8 = core.writeByte

---------------------------------------------------------------------------------------
-- 58.2: the conversion
---------------------------------------------------------------------------------------

local tools
local function resolveTools()
  if tools ~= nil then return tools end
  local T = {}
  T.copy = core.exposeCode(C.assemble("copyBytes", {}), 3, 0)
  T.zero = core.exposeCode(C.assemble("zeroBytes", {}), 2, 0)
  local table_ = scan(K.AOB_SECTIONS, "the map section table")
  T.table = table_
  T.sections = {}
  for i = 0, K.SECTION_COUNT - 1 do
    local entry = table_ + i * K.SECTION_SIZE
    local id = (rd32(entry + 12) >> 16) & 0xFFFF
    T.sections[id] = { address = rd32(entry), size = rd32(entry + 8) }
  end
  for name, id in pairs(K.ID) do
    if T.sections[id] == nil then error(MODULE_NAME .. ": map section " .. id .. " (" .. name .. ") not found") end
  end
  local units = T.sections[K.ID.units].size
  if units == K.EXTREME.units then
    T.extreme = true
  elseif units == K.REGULAR.units then
    T.extreme = false
  else
    error(MODULE_NAME .. ": the map sections are not the ones this module knows")
  end
  local sizes = T.extreme and K.EXTREME or K.REGULAR
  for name, size in pairs(sizes) do
    if T.sections[K.ID[name]].size ~= size then
      error(MODULE_NAME .. ": map section " .. K.ID[name] .. " is not the size this module knows")
    end
  end
  tools = T
  return T
end

local function countAlive(base, size, alive, from, to)
  local count = 0
  for i = from, to - 1 do
    if rd16(base + i * size + alive) & 0xFFFF ~= 0 then count = count + 1 end
  end
  return count
end

-- Units and entities of an Extreme map that a regular one has no room for.
local function countDropped(S)
  local U, E = K.UNIT, K.MAP_ENTITY
  return countAlive(S.units, U.size, U.alive, U.regular, U.extreme),
    countAlive(S.entities, E.size, E.alive, E.regular, E.extreme)
end

-- The unit lists of the tiles without the dropped units. The heads in D are a copy of the
-- source's; the "next" links are read from the source and written to D's units.
local function relinkUnits(S, D)
  local U = K.UNIT
  for tile = 0, K.TILES - 1 do
    local head = rd16(D.unitHeads + tile * 2) & 0xFFFF
    if head ~= 0 then
      local first, last, at, steps = 0, nil, head, 0
      while at ~= 0 and at < U.extreme and steps < U.extreme do
        local nextUnit = rd16(S.units + at * U.size + U.next) & 0xFFFF
        if at < U.regular then
          if last == nil then first = at else wr16(D.units + last * U.size + U.next, at) end
          last = at
        end
        at = nextUnit
        steps = steps + 1
      end
      if last ~= nil then wr16(D.units + last * U.size + U.next, 0) end
      if first ~= head then wr16(D.unitHeads + tile * 2, first) end
    end
  end
  for i = 1, U.regular - 1 do
    local unit = D.units + i * U.size
    if rd16(unit + U.alive) & 0xFFFF ~= 0 then
      for _, field in ipairs(U.refs) do
        if rd16(unit + field) & 0xFFFF >= U.regular then wr16(unit + field, 0) end
      end
    end
  end
end

-- The entity lists of the tiles built again from the tiles the kept entities stand on (as
-- Ghost Objects Fix does).
local function relinkEntities(T, D)
  local E = K.MAP_ENTITY
  T.zero(D.entityWords, K.TILES * 2)
  T.zero(D.entityBytes, K.TILES)
  for i = E.regular - 1, 1, -1 do
    local entity = D.entities + i * E.size
    local tile = rd32(entity + E.tile)
    if rd16(entity + E.alive) & 0xFFFF == 0 or tile <= 0 then
      wr16(entity + E.next, 0)
    elseif tile >= K.TILES then
      wr32(entity + E.tile, 0)
      wr16(entity + E.next, 0)
    elseif i < E.byteIds then
      wr16(entity + E.next, rd8(D.entityBytes + tile) & 0xFF)
      wr8(D.entityBytes + tile, i)
    else
      wr16(entity + E.next, rd16(D.entityWords + tile * 2) & 0xFFFF)
      wr16(D.entityWords + tile * 2, i)
    end
  end
end

-- Extreme sections in S (units, entities, tribes, mapTime, hotkeys) to regular ones in D.
-- D.unitHeads, D.entityWords and D.entityBytes hold the map's tile lists; they are only
-- changed when units or entities are dropped. Returns the dropped counts.
local function convert(T, S, D)
  local U, E, R, M, H = K.UNIT, K.MAP_ENTITY, K.TRIBE, K.MAP_TIME, K.HOTKEYS
  local units, entities = countDropped(S)
  T.copy(D.units, S.units, K.REGULAR.units)
  T.copy(D.entities, S.entities, K.REGULAR.entities)
  -- Tribes: the unit bit mask shrinks to 200 words; the fields after it move up.
  local keep = U.regular // 8
  for t = 0, R.count - 1 do
    local s, d = S.tribes + t * R.extreme, D.tribes + t * R.regular
    T.copy(d, s, R.head + R.mask)
    wr8(d + R.head + keep, rd8(d + R.head + keep) & ((1 << (U.regular % 8)) - 1))
    T.zero(d + R.head + keep + 1, R.mask - keep - 1)
    T.copy(d + R.regularTail, s + R.extremeTail, R.tail)
  end
  -- Map and time: one enemy list entry per unit and player.
  T.copy(D.mapTime, S.mapTime, M.lists)
  for p = 0, M.players - 1 do
    T.copy(D.mapTime + M.lists + p * U.regular * 4, S.mapTime + M.lists + p * U.extreme * 4, U.regular * 4)
  end
  T.copy(D.mapTime + M.tail, S.mapTime + M.tail + M.players * (U.extreme - U.regular) * 4, M.tailSize)
  -- Control groups: unit id and uid pairs; pairs of dropped units are cleared.
  for g = 0, H.groups - 1 do
    local d = D.hotkeys + g * U.regular * H.pair
    T.copy(d, S.hotkeys + g * U.extreme * H.pair, U.regular * H.pair)
    for k = 0, U.regular - 1 do
      local id = rd32(d + k * H.pair)
      if id >= U.regular or id < 0 then
        wr32(d + k * H.pair, 0)
        wr32(d + k * H.pair + 4, 0)
      end
    end
  end
  if units > 0 then relinkUnits(S, D) end
  if entities > 0 then relinkEntities(T, D) end
  return units, entities
end

C.convertExtremeMap = convert

---------------------------------------------------------------------------------------
-- The yes/no box, shared by both questions
---------------------------------------------------------------------------------------

local function resolveQuestion(self)
  local Q = {}
  Q.render = scan(K.AOB_QUESTION_RENDER, "the yes/no box renderer")
  Q.action = scan(K.AOB_QUESTION_ACTION, "the yes/no box action")
  Q.pending = rd32(Q.render + 2)
  local R, A = K.QUESTION_RENDER, K.QUESTION_ACTION
  expectBytes(Q.render + R.box, { 0xB9 }, "the yes/no box")
  Q.boxThis = rd32(Q.render + R.box + 1)
  Q.box = core.exposeCode(readCallTarget(Q.render, R.box + 5, "the yes/no box"), 5, 1)
  expectBytes(Q.render + R.text, { 0x68 }, "the yes/no box text")
  expectBytes(Q.render + R.text + 5, { 0xB9 }, "the yes/no box text")
  Q.textThis = rd32(Q.render + R.text + 6)
  Q.renderText = core.exposeCode(readCallTarget(Q.render, R.text + 10, "the yes/no box text"), 9, 1)
  expectBytes(Q.render + R.done, { 0xA1 }, "the yes/no box end")
  Q.doneObject = rd32(Q.render + R.done + 1)
  expectBytes(Q.action + A.clear, { 0xB9 }, "the yes/no box closing")
  Q.manager = rd32(Q.action + A.clear + 1)
  Q.clear = core.exposeCode(readCallTarget(Q.action, A.clear + 5, "the yes/no box closing"), 1, 1)
  expectBytes(Q.action + A.sound, { 0xB9 }, "the click sound")
  local soundThis = rd32(Q.action + A.sound + 1)
  expectBytes(Q.action + A.sound + 6, { 0xE9 }, "the click sound")
  local sound = core.exposeCode(Q.action + A.sound + 11 + rd32(Q.action + A.sound + 7), 1, 1)
  Q.click = function() sound(soundThis) end
  local start = scan(K.AOB_LOAD_START, "the map load start")
  local L = K.LOAD_START
  if rd32(start + L.manager) ~= Q.manager or rd32(start + L.pending) ~= Q.pending then
    error(MODULE_NAME .. ": the map dialog is not the one this module knows")
  end
  Q.loadStart = start
  Q.activate = core.exposeCode(readCallTarget(start, L.activate, "the modal opener"), 2, 1)
  Q.loading = rd32(start + L.loading)
  local slot = scan(K.AOB_TEXT_SLOT, "the text input")
  Q.textInput = rd32(slot + 2)
  if rd32(slot + 9) ~= Q.textInput + K.TEXT_SLOT.length then
    error(MODULE_NAME .. ": the text input is not the one this module knows")
  end
  local action = scan(K.AOB_LOAD_ACTION, "the Load maps action")
  if rd32(action + K.LOAD_ACTION.listState) ~= Q.manager then
    error(MODULE_NAME .. ": the map dialog is not the one this module knows")
  end
  Q.open = core.exposeCode(readCallTarget(action, K.LOAD_ACTION.open, "the map dialog opener"), 2, 1)

  Q.args = core.allocate(16, true)
  Q.param = core.allocate(4, true)
  Q.regular = core.allocate(4, true)          -- the next write is a regular one
  Q.requested = core.allocate(4, true)        -- the next write is copied (the export copy)
  Q.handlers = {}                             -- code -> { lines(), yes(), no() }
  local buffers = {}
  local function buffer(text)
    if buffers[text] == nil then
      buffers[text] = core.allocate(#text + 1, true)
      writeCString(buffers[text], text)
    end
    return buffers[text]
  end
  local renderPad = C.luaPad(function()
    local handler = Q.handlers[rd32(Q.pending)]
    if handler == nil then return end
    local x, y, w, h = rd32(Q.args), rd32(Q.args + 4), rd32(Q.args + 8), rd32(Q.args + 12)
    Q.box(Q.boxThis, x, y, w, h)
    local lines = handler.lines()
    for i, line in ipairs(lines) do
      Q.renderText(Q.textThis, buffer(line), x + w // 2, y + (i == 1 and 0x0F or 0x2A), 1, K.TEXT_NORMAL,
        K.BUTTON_FONT, 0, 0)
    end
  end, "the Extreme map question")
  local actionPad = C.luaPad(function()
    local handler = Q.handlers[rd32(Q.pending)]
    local param = rd32(Q.param)
    if handler == nil or (param ~= 0x16 and param ~= 0x17) then return end
    wr32(Q.pending, 0)
    Q.clear(Q.manager)
    Q.click()
    if handler.closed then handler.closed() end
    if param == 0x16 then handler.yes() else handler.no() end
  end, "the Extreme map answer")
  patchJump(self, Q.render, R.size, C.assemble("questionRender", { PENDING = Q.pending, CODE_SAVE = K.CODE_SAVE,
    CODE_LOAD = K.CODE_LOAD, CODE_EXPORT = K.CODE_EXPORT, BACK = Q.render + R.size, ARGS = Q.args, PAD = renderPad, DONE_OBJECT = Q.doneObject }))
  patchJump(self, Q.action, A.size, C.assemble("questionAction", { PENDING = Q.pending, CODE_SAVE = K.CODE_SAVE,
    CODE_LOAD = K.CODE_LOAD, CODE_EXPORT = K.CODE_EXPORT, BACK = Q.action + A.size, PARAM = Q.param, PAD = actionPad, REGULAR = Q.regular,
    REQUESTED = Q.requested }))

  function Q.ask(code)
    wr32(Q.pending, code)
    Q.activate(Q.manager, K.QUESTION_MODAL)
  end
  -- The map dialog's mode and the typed name, to open it again as it was.
  function Q.snapshot()
    local t = Q.textInput
    local slot = rd32(t)
    local S = K.TEXT_SLOT
    return { state = core.readBytes(Q.manager + K.MANAGER_STATE.from, K.MANAGER_STATE.size), slot = slot,
      active = rd32(t + 4), text = core.readBytes(t + S.text + slot * S.stride, S.stride),
      length = rd32(t + S.length + slot * 4), cursor = rd32(t + S.cursor + slot * 4) }
  end
  function Q.restoreText(shot)
    local t, S = Q.textInput, K.TEXT_SLOT
    wr32(t, shot.slot)
    wr32(t + 4, shot.active)
    core.writeBytes(t + S.text + shot.slot * S.stride, shot.text)
    wr32(t + S.length + shot.slot * 4, shot.length)
    wr32(t + S.cursor + shot.slot * 4, shot.cursor)
  end
  function Q.reopen(shot, modal)
    core.writeBytes(Q.manager + K.MANAGER_STATE.from, shot.state)
    Q.open(Q.manager, modal)
    Q.restoreText(shot)
  end
  return Q
end

---------------------------------------------------------------------------------------
-- 58.3: Save (Non-Extreme), in Extreme
---------------------------------------------------------------------------------------

local function enableRegularSave(self, T, Q, draw, gameMode)
  local regular = Q.regular
  local buffers
  local function allocateBuffers()
    if buffers ~= nil then return buffers end
    buffers = {}
    for name, size in pairs(K.REGULAR) do buffers[name] = core.allocate(size, true) end
    buffers.unitHeads = core.allocate(K.TILES * 2, true)
    buffers.entityWords = core.allocate(K.TILES * 2, true)
    buffers.entityBytes = core.allocate(K.TILES, true)
    return buffers
  end
  local function live(name) return T.sections[K.ID[name]].address end
  local source = { units = live("units"), entities = live("entities"), tribes = live("tribes"),
    mapTime = live("mapTime"), hotkeys = live("hotkeys") }

  -- The writer: regular copies in the table it writes from, put back when it ends.
  local tableCell = core.allocate(4, true)
  local restore = {}
  local writePad = C.luaPad(function()
    wr32(regular, 0)
    local table_ = rd32(tableCell)
    local B = allocateBuffers()
    for _, name in ipairs({ "unitHeads", "entityWords", "entityBytes" }) do
      T.copy(B[name], live(name), name == "entityBytes" and K.TILES or K.TILES * 2)
    end
    local units, entities = convert(T, source, B)
    local swap = { units = K.REGULAR.units, entities = K.REGULAR.entities, tribes = K.REGULAR.tribes,
      mapTime = K.REGULAR.mapTime, hotkeys = K.REGULAR.hotkeys }
    if units > 0 then swap.unitHeads = K.TILES * 2 end
    if entities > 0 then
      swap.entityWords = K.TILES * 2
      swap.entityBytes = K.TILES
    end
    local wanted = {}
    for name, size in pairs(swap) do wanted[K.ID[name]] = { address = B[name], size = size } end
    for i = 0, 149 do
      local entry = table_ + i * K.SECTION_SIZE
      if rd32(entry) == 0 then break end
      local new = wanted[(rd32(entry + 12) >> 16) & 0xFFFF]
      if new ~= nil then
        restore[#restore + 1] = { entry = entry, address = rd32(entry), size = rd32(entry + 8) }
        wr32(entry, new.address)
        wr32(entry + 8, new.size)
      end
    end
    log(INFO, string.format("%s: saving a regular Crusader map (%d units and %d objects left out).", MODULE_NAME,
      units, entities))
  end, "the regular map save")
  local endPad = C.luaPad(function()
    for i = #restore, 1, -1 do
      wr32(restore[i].entry, restore[i].address)
      wr32(restore[i].entry + 8, restore[i].size)
    end
    restore = {}
    wr32(tableCell, 0)
    wr32(regular, 0)
  end, "the regular map save's end")

  -- The Save dialog: the new button above Save, Save renamed.
  local anchor = scan(K.AOB_SAVE_MODAL, "the Save dialog")
  local menu = rd32(anchor + 1)
  local init = scan("68 ? ? ? ? B9 " .. bytesOf(menu) .. " E8", "the Save dialog constructor")
  local itemTable = rd32(init + 1)
  local group = itemTable + K.SAVE_GROUP * MENU_ITEM_SIZE
  if rd32(group + ITEM_TYPE) ~= TYPE_GROUP_START then
    error(MODULE_NAME .. ": the Save dialog is not the one this module knows")
  end
  local saveAction = core.exposeCode(rd32(group + ITEM_ACTION), 1, 0)
  local function inEditor() return rd32(gameMode) == K.MAP_EDITOR end
  -- 77.1: the game's own "Save" text is left out under the label.
  local textSite = rd32(group + ITEM_RENDER) + K.SAVE_TEXT_SITE
  if not core.matchesAOB(K.AOB_SAVE_TEXT, textSite) then
    error(MODULE_NAME .. ": the Save dialog's text is not drawn as the module expects")
  end
  local hide = core.allocate(4, true)
  local textStub = C.assemble("saveText", { HIDE = hide, SAVE_PARAM = K.SAVE_PARAM, WIDTH = rd32(textSite + 1),
    BACK = textSite + 5 })

  local pendingShot, dropped = nil, { 0, 0 }
  local function saveRegular(shot)
    if shot ~= nil then Q.restoreText(shot) end
    wr32(regular, 1)
    saveAction(K.SAVE_PARAM)
  end
  Q.handlers[K.CODE_SAVE] = {
    lines = function()
      local lines = TEXT.saveQuestion[language()]
      return { string.format(lines[1], dropped[1], dropped[2]), lines[2] }
    end,
    yes = function() saveRegular(pendingShot) end,
    no = function() if pendingShot ~= nil then Q.reopen(pendingShot, K.SAVE_MODAL) end end,
  }

  local items, publish, ensure = C.appendItems(self, init, 2, "the Save dialog")
  local button, label = items[1], items[2]
  local function show(item, box, on)
    wr32(item + ITEM_WIDTH, on and box.width or 0)
    wr32(item + ITEM_HEIGHT, on and box.height or 0)
  end
  local b, s = K.REGULAR_BUTTON, K.SAVE_BUTTON
  C.luaItem(button, b.x, b.y, b.width, b.height,
    function()
      if not button or not inEditor() then return end
      local t = Q.textInput
      if rd32(t + K.TEXT_SLOT.length + rd32(t) * 4) == 0 then return end
      local units, entities = countDropped(source)
      if units + entities == 0 then
        saveRegular(nil)
        return
      end
      dropped = { units, entities }
      pendingShot = Q.snapshot()
      Q.ask(K.CODE_SAVE)
    end,
    function()
      if not button then return end
      local on = inEditor()
      show(button, b, on)
      if on then draw.button(TEXT.saveRegular[language()], false, nil, K.SAVE_TEXT_FONT, K.SAVE_TEXT_DOWN) end
    end, "the Save (Non-Extreme) button")
  -- Drawn over Save after it; Save keeps its clicks.
  C.luaItem(label, s.x, s.y, s.width, s.height, nil,
    function()
      if not label then return end
      local on = inEditor()
      show(label, s, on)
      wr32(hide, on and 1 or 0)
      if on then draw.button(TEXT.saveExtreme[language()], false, nil, K.SAVE_TEXT_FONT, K.SAVE_TEXT_DOWN) end
    end, "the Save (Extreme) label")
  publish()
  patchJump(self, textSite, 5, textStub)
  ensure()
  local renders = { rd32(button + ITEM_RENDER), rd32(label + ITEM_RENDER) }
  hooks.registerHookCallback("afterInit", function()
    ensure()
    -- Another extension may have copied the items into its replacement table.
    local item = rd32(init + 1)
    local found = {}
    for _ = 0, K.MOST_DIALOG_ITEMS + 8 do
      if rd32(item + ITEM_TYPE) == TYPE_END then break end
      for i, render in ipairs(renders) do
        if not found[i] and rd32(item + ITEM_RENDER) == render then found[i] = item end
      end
      item = item + MENU_ITEM_SIZE
    end
    button, label = found[1], found[2]
    if not button or not label then log(ERROR, "Save (Non-Extreme) is off. Its buttons could not be restored.") end
  end)
  return { pad = writePad, endPad = endPad, table = tableCell }
end

---------------------------------------------------------------------------------------
-- 58.4: loading Extreme maps, in regular Crusader
---------------------------------------------------------------------------------------

-- The section directory of a map file: does it hold Extreme units?
local fileTools
local function isExtremeFile(path)
  if fileTools == nil then
    fileTools = { read = core.exposeCode(io.ucrt._read, 3, 0), seek = core.exposeCode(io.ucrt._lseek, 3, 0),
      close = core.exposeCode(io.ucrt._close, 1, 0), buffer = core.allocate(150 * 4 * 5, true) }
  end
  local F = fileTools
  local fd = io.openFileDescriptor(path, 0x8000, 0)
  if type(fd) ~= "number" or fd < 0 or fd >= 0x7FFFFFFF then return false end
  local ok, result = pcall(function()
    local function int()
      if F.read(fd, F.buffer, 4) ~= 4 then error("short file") end
      return rd32(F.buffer)
    end
    local function skip(n)
      local at = F.seek(fd, n, 1)
      if at == -1 or at == 0xFFFFFFFF then error("short file") end
    end
    int()                                   -- magic
    skip(int())                             -- preview
    skip(int())                             -- description
    for _ = 1, 4 do skip(int()) end
    skip(4)
    skip(8)                                 -- directory size, data size
    local count = int()
    local version = int()
    skip(16)
    local n = version >= 161 and 150 or 100
    if count > n then return false end
    local bytes = n * 4 * 3
    if F.read(fd, F.buffer, bytes) ~= bytes then return false end
    for i = 0, count - 1 do
      if rd32(F.buffer + 2 * n * 4 + i * 4) == K.ID.units then
        return rd32(F.buffer + i * 4) == K.EXTREME.units
      end
    end
    return false
  end)
  F.close(fd)
  return ok and result == true
end

local function readCString(address, most)
  local out = {}
  for i = 0, most - 1 do
    local byte = rd8(address + i) & 0xFF
    if byte == 0 then break end
    out[#out + 1] = string.char(byte)
  end
  return table.concat(out)
end

local function enableExtremeLoad(self, T, Q)
  local L = K.LOAD_START
  local start = Q.loadStart
  expectBytes(start + L.path, { 0xB9 }, "the map path")
  local resources = rd32(start + L.path + 1)
  local exists = readCallTarget(start, L.exists, "the map file test")
  local getPath = core.exposeCode(readCallTarget(exists, 0, "the map path"), 1, 1)
  expectBytes(start + L.wait, { 0x5E }, "the map load start")
  local block = core.allocate(4, true)
  local convertCell = core.allocate(4, true)
  local bufferCells = core.allocate(20, true)
  local order = { "units", "entities", "tribes", "mapTime", "hotkeys" }
  local function live(name) return T.sections[K.ID[name]].address end

  local function startLoad()
    -- What the game does after the file test: the progress box loads the map.
    wr32(Q.pending, 0x1F)
    Q.activate(Q.manager, 0x0E)
    wr32(Q.loading, 1)
  end
  local pendingShot
  Q.handlers[K.CODE_LOAD] = {
    lines = function() return TEXT.loadQuestion[language()] end,
    yes = function()
      for i, name in ipairs(order) do
        if rd32(bufferCells + (i - 1) * 4) == 0 then
          wr32(bufferCells + (i - 1) * 4, core.allocate(K.EXTREME[name], true))
        end
      end
      wr32(convertCell, 1)
      startLoad()
    end,
    no = function() if pendingShot ~= nil then Q.reopen(pendingShot, K.LOAD_MODAL) end end,
  }
  local startPad = C.luaPad(function()
    wr32(block, 0)
    wr32(convertCell, 0)
    if rd32(Q.manager) ~= K.MAP_LIST_KIND then return end
    local pointer = getPath(resources)
    if pointer == 0 then return end
    local path = readCString(pointer, 1000)
    if not isExtremeFile(path) then return end
    pendingShot = Q.snapshot()
    wr32(block, 1)
    Q.ask(K.CODE_LOAD)
  end, "the Extreme map test")
  local loadPad = C.luaPad(function()
    wr32(convertCell, 0)
    local S = {}
    for i, name in ipairs(order) do S[name] = rd32(bufferCells + (i - 1) * 4) end
    local D = { units = live("units"), entities = live("entities"), tribes = live("tribes"),
      mapTime = live("mapTime"), hotkeys = live("hotkeys"), unitHeads = live("unitHeads"),
      entityWords = live("entityWords"), entityBytes = live("entityBytes") }
    local units, entities = convert(T, S, D)
    log(INFO, string.format("%s: converted an Extreme map (%d units and %d objects left out).", MODULE_NAME,
      units, entities))
  end, "the Extreme map conversion")

  local sectionSite = scan(K.AOB_LOAD_SECTION, "the map loader's sections")
  local endSite = scan(K.AOB_LOAD_END, "the map loader's end")
  local free = readCallTarget(endSite, 4, "the map loader's end")
  local startStub = C.assemble("extremeLoadStart", { PAD = startPad, BLOCK = block, MANAGER = Q.manager,
    BACK = start + L.size, ASK_DONE = start + L.wait })
  local sectionStub = C.assemble("extremeLoadSection", { CONVERT = convertCell, BUFFERS = bufferCells,
    ID_UNITS = K.ID.units, ID_ENTITIES = K.ID.entities, ID_TRIBES = K.ID.tribes, ID_MAP_TIME = K.ID.mapTime,
    ID_HOTKEYS = K.ID.hotkeys, BACK = sectionSite + 5 })
  local endStub = C.assemble("extremeLoadEnd", { CONVERT = convertCell, PAD = loadPad, FREE = free,
    BACK = endSite + 9 })
  patchJump(self, sectionSite, 5, sectionStub)
  patchJump(self, endSite, 9, endStub)
  patchJump(self, start, L.size, startStub)
end

---------------------------------------------------------------------------------------
-- 77.2: the export copy (Save dialog toggle, a copy into the other game's maps folder)
---------------------------------------------------------------------------------------

-- The map writer: in Extreme the regular save's swap; at its end the export copy (Q.exported).
local function enableWriter(self, Q, regular, export)
  local writeSite = scan(K.AOB_WRITE_TABLE, "the map writer")
  local nothing = C.assemble("alwaysYes", {})
  local after = export and C.luaPad(function() Q.exported() end, "the map export copy") or nothing
  patchJump(self, writeSite, 9, C.assemble("regularWrite", { REQUESTED = Q.requested, REGULAR = Q.regular,
    TABLE = regular and regular.table or core.allocate(4, true), PAD = regular and regular.pad or nothing,
    END_PAD = regular and regular.endPad or nothing, AFTER = after, RETURN = core.allocate(4, true),
    BACK = writeSite + 9 }))
end

-- Finds this module's items again after another extension copied the item table.
local function findItems(init, renders)
  local item = rd32(init + 1)
  local found = {}
  for _ = 0, K.MOST_DIALOG_ITEMS + 8 do
    if rd32(item + ITEM_TYPE) == TYPE_END then break end
    for i, render in ipairs(renders) do
      if not found[i] and rd32(item + ITEM_RENDER) == render then found[i] = item end
    end
    item = item + MENU_ITEM_SIZE
  end
  return found
end

local function show(item, box, on)
  wr32(item + ITEM_WIDTH, on and box.width or 0)
  wr32(item + ITEM_HEIGHT, on and box.height or 0)
end

-- The yes/no box gets a third button, shown only for the export question.
local function enableAnswerButton(self, Q, draw)
  local anchor = scan(K.AOB_QUESTION_MENU, "the yes/no box")
  local init = scan("68 ? ? ? ? B9 " .. bytesOf(rd32(anchor + 1)) .. " E8", "the yes/no box constructor")
  local A = K.ANSWER
  local yes, no
  local function findAnswers()
    yes, no = nil, nil
    local item = rd32(init + 1)
    for _ = 0, K.MOST_DIALOG_ITEMS do
      if rd32(item + ITEM_TYPE) == TYPE_END then break end
      local param = rd32(item + ITEM_PARAM)
      -- by the answer code alone: another extension may give the buttons a picture
      if param == A.yes and not yes then yes = item end
      if param == A.no and not no then no = item end
      item = item + MENU_ITEM_SIZE
    end
  end
  local function place(three)
    if yes then wr32(yes + ITEM_X, three and A.threeYes or A.yesX) end
    if no then wr32(no + ITEM_X, three and A.threeNo or A.noX) end
  end
  Q.placeAnswers = place
  local items, publish, ensure = C.appendItems(self, init, 1, "the yes/no box")
  local third = items[1]
  local box = A.third
  C.luaItem(third, box.x, box.y, box.width, box.height,
    function()
      if not third or rd32(Q.pending) ~= K.CODE_EXPORT then return end
      local handler = Q.handlers[K.CODE_EXPORT]
      wr32(Q.pending, 0)
      Q.clear(Q.manager)
      Q.click()
      place(false)
      handler.third()
    end,
    function()
      if not third then return end
      local on = rd32(Q.pending) == K.CODE_EXPORT
      show(third, box, on)
      place(on)
      if on then draw.button(TEXT.appendNumber[language()], false, nil, K.SAVE_TEXT_FONT, K.SAVE_TEXT_DOWN) end
    end, "the Append number button")
  publish()
  ensure()
  findAnswers()
  local render = rd32(third + ITEM_RENDER)
  hooks.registerHookCallback("afterInit", function()
    ensure()
    third = findItems(init, { render })[1]
    findAnswers()
    if not third or not yes or not no then
      log(ERROR, "The export question's buttons could not be restored.")
      log(WARNING, string.format("yes/no box items at 0x%X: Append number %s, Yes %s, No %s", rd32(init + 1),
        third and "found" or "missing", yes and "found" or "missing", no and "found" or "missing"))
    end
  end)
end

local function enableExport(self, Q, draw, gameMode, extreme, G)
  win.prepare()
  local function inEditor() return rd32(gameMode) == K.MAP_EDITOR end
  local armed, requested = Q.armed, Q.requested
  local folders = extreme and K.EXPORT_FOLDER.extreme or K.EXPORT_FOLDER.regular
  local L = K.LOAD_START
  expectBytes(Q.loadStart + L.path, { 0xB9 }, "the map path")
  local pathSlot = rd32(Q.loadStart + L.path + 1) + K.MAP_PATH.at + K.MAP_PATH.type * K.MAP_PATH.stride

  -- The copy, and the question when the other folder has a map of that name.
  local pending
  local asking = core.allocate(4, true)
  local function failed(problem)
    log(ERROR, "The map export copy failed: " .. tostring(problem))
  end
  local function copy(from, to, replace)
    if win.copy(from, to, replace) then
      log(INFO, string.format("%s: exported the map to %s", MODULE_NAME, to))
    else
      failed(string.format("%s could not be written (Windows error %d).", to, win.lastError()))
    end
  end
  Q.handlers[K.CODE_EXPORT] = {
    lines = function()
      local lines = TEXT.exportQuestion[language()]
      return { string.format(lines[1], pending.name, pending.folder), lines[2] }
    end,
    closed = function() Q.placeAnswers(false) end,
    yes = function() copy(pending.from, pending.to, true) end,
    no = function() end,
    third = function()
      local base = pending.name:gsub("%.[Mm][Aa][Pp]$", "")
      for i = 1, 9999 do
        local to = pending.dir .. "\\" .. base .. "_E" .. i .. ".map"
        if not win.exists(to) then
          copy(pending.from, to, false)
          return
        end
      end
      failed(base .. "_E1.map to _E9999.map all exist in " .. pending.dir .. ".")
    end,
  }
  -- The map writer returned (templates.regularWrite) after a Save with the copy asked for.
  local function exported()
    if rd32(requested) == 0 then return end
    wr32(requested, 0)
    if not inEditor() then return end
    local path = readCString(pathSlot, K.MAP_PATH.stride)
    local dir, name = path:match("^(.-)([^/\\]+)$")
    if name == nil or not name:lower():match("%.map$") or not win.exists(path) then
      failed("the saved map was not found (" .. path .. ").")
      return
    end
    local parent, folder = dir:match("^(.-)([^/\\]+)[/\\]$")
    if folder == nil or folder:lower() ~= folders.from then
      failed("the map was not saved in a " .. folders.from .. " folder (" .. path .. ").")
      return
    end
    local target = parent .. folders.to
    if not win.exists(target) then win.createFolder(target) end
    local to = target .. "\\" .. name
    if win.exists(to) then
      -- asked on the next frame: the progress box closes every dialog after the write
      if not frame.running("exportAsk") then
        failed(to .. " exists and the question cannot be asked: the map drawing hook is off.")
        return
      end
      pending = { from = path, to = to, dir = target, name = name, folder = folders.to }
      wr32(asking, 1)
    else
      copy(path, to, false)
    end
  end
  Q.exported = function()
    local ok, problem = pcall(exported)
    if not ok then failed(problem) end
  end
  frame.add("exportAsk", core.allocateAssembly(templates.flaggedPad, { FLAG = asking, PAD = C.luaPad(function()
    wr32(asking, 0)
    local ok, problem = pcall(function()
      Q.placeAnswers(true)
      Q.ask(K.CODE_EXPORT)
    end)
    if not ok then failed(problem) end
  end, "the map export question") }))

  -- The Save action (also Return and Save (Non-Extreme)) asks for the copy.
  local anchor = scan(K.AOB_SAVE_MODAL, "the Save dialog")
  local init = scan("68 ? ? ? ? B9 " .. bytesOf(rd32(anchor + 1)) .. " E8", "the Save dialog constructor")
  local group = rd32(init + 1) + K.SAVE_GROUP * MENU_ITEM_SIZE
  if rd32(group + ITEM_TYPE) ~= TYPE_GROUP_START then
    error(MODULE_NAME .. ": the Save dialog is not the one this module knows")
  end
  local action = rd32(group + ITEM_ACTION)
  if not core.matchesAOB(K.AOB_SAVE_ACTION, action) then
    error(MODULE_NAME .. ": the Save action is not the one this module knows")
  end
  -- A map loaded (prepareMap's first call, not history's own calls): the toggle goes off.
  -- shared: the undo history patches these bytes
  C.prepareBlockAt = C.prepareBlockAt or scan(K.AOB_PREPARE_BLOCK, "the map preparation")
  local block = C.prepareBlockAt
  local resetStub = C.assemble("exportReset", { ARMED = armed, REQUESTED = requested, RETURN_SITE = block + 5, ORIGINAL = readCallTarget(block, 0, "the map preparation") })

  -- The toggle, under the dialog's frame.
  local items, publish, ensure = C.appendItems(self, init, 1, "the Save dialog")
  local toggle = items[1]
  local box = K.EXPORT_BUTTON
  local text = extreme and TEXT.exportExtreme or TEXT.exportRegular
  C.luaItem(toggle, box.x, box.y, box.width, box.height,
    function()
      if not toggle or not inEditor() then return end
      wr32(armed, rd32(armed) == 0 and 1 or 0)
    end,
    function()
      if not toggle then return end
      local on = inEditor()
      show(toggle, box, on)
      if not on then return end
      local ticked = rd32(armed) ~= 0
      local label = text[language()]
      if G.pixelFormat == nil then
        draw.button(label .. (ticked and " [x]" or " [ ]"), false, nil, K.SAVE_TEXT_FONT, K.SAVE_TEXT_DOWN)
      else
        draw.button(label, false, ticked, K.SAVE_TEXT_FONT, K.SAVE_TEXT_DOWN)
      end
    end, "the Export to button")
  publish()
  patchJump(self, action, 6, C.assemble("exportSave", { ARMED = armed, SAVE_PARAM = K.SAVE_PARAM,
    REQUESTED = requested, BACK = action + 6 }))
  self.saved = self.saved or {}
  table.insert(self.saved, { address = block + 1, bytes = core.readBytes(block + 1, 4) })
  core.writeCodeInteger(block + 1, resetStub - (block + 5))
  ensure()
  local render = rd32(toggle + ITEM_RENDER)
  hooks.registerHookCallback("afterInit", function()
    ensure()
    toggle = findItems(init, { render })[1]
    if not toggle then log(ERROR, "The map export copy is off: its Export to button could not be restored.") end
  end)
end

function C.enableExtremeMaps(self, G, O)
  O = O or { extreme = true }
  local T = resolveTools()
  local Q = resolveQuestion(self)
  Q.armed = core.allocate(4, true)
  local gameMode = rd32(scan(layout.AOB_GAME_MODE, "the game mode") + layout.GAME_MODE_OPERAND)
  local draw = C.buttonDrawer(C.resolveSettingsDrawing(), G)
  local regular
  if O.extreme then
    if T.extreme then regular = enableRegularSave(self, T, Q, draw, gameMode) else enableExtremeLoad(self, T, Q) end
  end
  if regular or O.export then enableWriter(self, Q, regular, O.export) end
  if O.export then
    enableAnswerButton(self, Q, draw)
    enableExport(self, Q, draw, gameMode, T.extreme, G)
  end
end

return C
