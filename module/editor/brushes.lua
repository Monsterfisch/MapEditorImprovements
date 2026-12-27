-- 61. Hiding the module's always-visible UI and the occupation icons with the game's menu (Tab).
-- 62. Ruin ground: two entries above the Textures menu that paint the ground a destroyed wooden or
--     stone building leaves; and the demolish tool destroying (no refund, rubble and ruins left,
--     any player's building) while a key is held.
-- 63. Brushes: a shape (diamond, square, circle, plus, X) and a random chance per brush tool, and
--     keys that make the brush smaller or larger.
--
-- The brush shape takes getTileForBrush's mode 1 (the brush walk every brush tool and its preview
-- use): while a tool with its own shape or chance is chosen, tile i of the walk is tile i of the
-- shape's list (nearest first, so each size is a prefix of the next) and BrushSizeArray holds the
-- shape's tile count per size. The game's sizes go back as soon as another tool is chosen
-- (templates.brushFrame).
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
local MENU_X = layout.MENU_X
local MENU_Y = layout.MENU_Y
local MENU_SCROLL = layout.MENU_SCROLL
local TEXTURES = layout.TEXTURES
local GRAVEL_COMMAND = layout.GRAVEL_COMMAND
local IRON_COMMAND = layout.IRON_COMMAND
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
local scanUnique = memory.scanUnique
local expectBytes = memory.expectBytes
local writeCString = memory.writeCString
local rd32 = memory.rd32
local rd16 = memory.rd16
local rd8 = memory.rd8
local wr32 = memory.wr32
local wr16 = memory.wr16
local patchJump = require("editor.menu_install").patchJump
local drawTooltipOnTop = require("editor.ui").drawTooltipOnTop
local lane = require("editor.lane")
local actions = require("editor.actions")
local frame = require("editor.frame")
local widgets = require("editor.widgets")

local function byteAt(address) return rd8(address) & 0xFF end
local function signed8(value) return value >= 0x80 and value - 0x100 or value end

---------------------------------------------------------------------------------------
-- 61. Hiding with the menu
---------------------------------------------------------------------------------------

local hiddenTab = nil

-- Whether the game's menu is hidden (Tab) and the module's own UI should hide with it.
function C.uiHidden()
  if hiddenTab == nil then return false end
  local tab = rd32(hiddenTab)
  return tab == K.HIDDEN_TABS[1] or tab == K.HIDDEN_TABS[2]
end

-- newUI: the undo and redo buttons, the compass, the rotation list and the keep crests check
-- C.uiHidden; icons: the sleeping and "not accessible" icons are skipped while the menu is hidden.
function C.enableHideUI(self, G, newUI, icons)
  if icons then
    local sites = {}
    for i, pattern in ipairs(K.AOB_OCCUPATION_ICONS) do
      local site = scanUnique(pattern, "the building occupation icons")
      expectBytes(site, { 0x83, 0x3D }, "the building occupation icons")
      expectBytes(site + K.OCCUPATION_ICONS.skip - 2, { 0x0F, 0x84 }, "the building occupation icons")
      sites[i] = site
    end
    for _, site in ipairs(sites) do
      local skip = K.OCCUPATION_ICONS.skip
      patchJump(self, site, K.OCCUPATION_ICONS.size, C.assemble("occupationIcons", {
        ACTIVE_TAB = G.activeTab, HIDDEN_A = K.HIDDEN_TABS[1], HIDDEN_B = K.HIDDEN_TABS[2],
        MODE_WORD = rd32(site + 2), MODE_VALUE = byteAt(site + 6),
        BACK = site + K.OCCUPATION_ICONS.size, SKIP = site + skip + 4 + rd32(site + skip),
      }))
    end
  end
  if newUI then hiddenTab = G.activeTab end
end

---------------------------------------------------------------------------------------
-- 62.2 Destroying with the demolish tool
---------------------------------------------------------------------------------------

function C.enableDestroy(self, G, key)
  local code = C.keyCode(key, "hold")
  if code == nil then error(MODULE_NAME .. ": no key for destroying buildings", 0) end
  local R = C.resolvePipette(G)
  local D = K.DEMOLISH_CLICK
  local click = scanUnique(K.AOB_DEMOLISH_CLICK, "the demolish click")
  local site = click + D.site
  expectBytes(site, { 0xC7, 0x05 }, "the demolish click")
  expectBytes(click + D.jne, { 0x75 }, "the demolish click")
  local param = rd32(click + D.param)
  local refund = rd32(site + 6)
  local notErase = click + D.jne + 2 + signed8(byteAt(click + D.jne + 1))
  local rubble = {}
  for i, entry in ipairs(K.AOB_DEMOLISH_RUBBLE) do
    local at = scanUnique(entry[1], "command 0x1D's rubble flag") + entry[2]
    expectBytes(at, { 0xC7, 0x05 }, "command 0x1D's rubble flag")
    rubble[i] = at
    if rd32(at + 2) ~= rd32(rubble[1] + 2) then error(MODULE_NAME .. ": command 0x1D sets different rubble flags", 0) end
  end
  local read = K.DEMOLISH_PARAM_READ
  expectBytes(rubble[1] + read[1], read[2], "command 0x1D's refund")
  if rd32(rubble[1] + read[1] + 2) ~= param then
    error(MODULE_NAME .. ": command 0x1D reads its refund from elsewhere", 0)
  end
  local readSite = scanUnique(K.AOB_DESTROY_RUBBLE_READ, "destroyBuilding's rubble flag")
  local DR = K.DESTROY_RUBBLE_READ
  local read2 = readSite + DR.site
  if rd32(readSite + 2) ~= rd32(rubble[1] + 2) then error(MODULE_NAME .. ": destroyBuilding reads another flag", 0) end
  local lastCall = scanUnique(K.AOB_DELETE_LAST_CALL, "command 0x1D's last destroyBuilding") + K.DELETE_LAST_CALL
  if lastCall + 5 + rd32(lastCall + 1) ~= readSite + DR.start then
    error(MODULE_NAME .. ": command 0x1D's last call is not destroyBuilding", 0)
  end
  local owner = scanUnique(K.AOB_DEMOLISH_OWNER, "the editor's delete test")
  patchJump(self, site, D.size, C.assemble("demolishClick", {
    PARAM = param, REFUND = refund, GAME_MODE = R.gameMode, MAP_EDITOR = K.MAP_EDITOR, KEY_CODE = code,
    KEY_STATE = R.keyState, NOT_ERASE = notErase, BACK = site + D.size,
  }))
  for _, at in ipairs(rubble) do
    patchJump(self, at, K.DEMOLISH_RUBBLE_SIZE, C.assemble("demolishRubble", {
      FLAG = rd32(at + 2), GAME_MODE = R.gameMode, MAP_EDITOR = K.MAP_EDITOR, PARAM = param,
      BACK = at + K.DEMOLISH_RUBBLE_SIZE,
    }))
  end
  patchJump(self, read2, DR.size, C.assemble("destroyRubbleRead", {
    GAME_MODE = R.gameMode, MAP_EDITOR = K.MAP_EDITOR, PARAM = param,
    LAST_RETURN = lastCall + 5, MARK = readSite + DR.mark, AFTER = readSite + DR.after,
  }))
  patchJump(self, owner, K.DEMOLISH_OWNER.size, C.assemble("demolishOwner", {
    OWNER = rd32(owner + K.DEMOLISH_OWNER.owner), GAME_MODE = R.gameMode, MAP_EDITOR = K.MAP_EDITOR,
    KEY_CODE = code, KEY_STATE = R.keyState, BACK = owner + K.DEMOLISH_OWNER.size,
  }))
end

---------------------------------------------------------------------------------------
-- 63. Brush shapes
---------------------------------------------------------------------------------------

-- Each shape's tiles, nearest first by the shape's own measure, and how many each size takes.
local function shapeList(shape)
  local most = K.BRUSH_RADII[#K.BRUSH_RADII]
  local function measure(dx, dy)
    local ax, ay = math.abs(dx), math.abs(dy)
    if shape == 1 then return ax + ay end
    if shape == 2 then return math.max(ax, ay) end
    if shape == 3 then return dx * dx + dy * dy end
    if shape == 4 then return (dx == 0 or dy == 0) and ax + ay or nil end
    if shape == 5 then return ax == ay and ax or nil end
    if shape == 6 then return dx == dy and ax or nil end
    if shape == 7 then return dx == -dy and ax or nil end
    if shape == 8 then return dy == 0 and ax or nil end
    return dx == 0 and ay or nil
  end
  local function inside(m, radius)
    if shape == 3 then return m * 4 <= (2 * radius + 1) * (2 * radius + 1) end   -- distance <= radius + 0.5
    return m <= radius
  end
  local entries = {}
  for dy = -most, most do
    for dx = -most, most do
      local m = measure(dx, dy)
      if m ~= nil and inside(m, most) then entries[#entries + 1] = { dx, dy, m } end
    end
  end
  table.sort(entries, function(a, b)
    if a[3] ~= b[3] then return a[3] < b[3] end
    if a[2] ~= b[2] then return a[2] < b[2] end
    return a[1] < b[1]
  end)
  local counts = {}
  for size, radius in ipairs(K.BRUSH_RADII) do
    local n = 0
    for _, entry in ipairs(entries) do if inside(entry[3], radius) then n = n + 1 end end
    counts[size] = n
  end
  local bytes = {}
  for _, entry in ipairs(entries) do
    bytes[#bytes + 1] = entry[1] & 0xFF
    bytes[#bytes + 1] = entry[2] & 0xFF
  end
  local address = core.allocate(#bytes, true)
  core.writeBytes(address, bytes)
  return { address = address, counts = counts, entries = entries }
end

-- The line at an angle (radians, map tiles) through the middle, nearest first, as long as the
-- other shapes' radius in every direction.
local function nearest(v) return v < 0 and -math.floor(0.5 - v) or math.floor(v + 0.5) end
local function lineAt(angle, radius)
  local ux, uy = math.cos(angle), math.sin(angle)
  local major = math.max(math.abs(ux), math.abs(uy))
  local list = { { 0, 0 } }
  for i = 1, nearest(radius * major) do
    local dx, dy = nearest(i * ux / major), nearest(i * uy / major)
    list[#list + 1] = { dx, dy }
    list[#list + 1] = { -dx, -dy }
  end
  return list
end

-- The panel's items (before the info button, so every tab has them) and the tick (before the
-- map click handler).
-- The ground entries above the Textures menu: the two ruin grounds (62.1) and Burnt ground (71.5).
local function groundTools(O)
  local list = {}
  if O.ruins then for _, kind in ipairs(K.RUIN_TOOLS) do list[#list + 1] = kind end end
  if O.ruins and O.ruinsRemove then list[#list + 1] = K.RUIN_REMOVE end
  if O.burnt then list[#list + 1] = { tool = K.BURNT_TOOL, label = K.BURNT.label, burnt = true } end
  return list
end

-- The brush settings' items (a panel in the landscape menu, one for the moat in the castle menu).
local function settingItems(O, prefix)
  local list = {}
  if O.brushSync then list[#list + 1] = prefix .. "Sync" end
  if O.brushShapes then
    list[#list + 1] = prefix .. "Shape"
    for i = 1, #K.BRUSH_SHAPES do list[#list + 1] = prefix .. "Option" .. i end
  end
  if O.brushChance then list[#list + 1] = prefix .. "Chance" end
  if O.brushShapes and O.brushSmooth then list[#list + 1] = prefix .. "Angle" end
  return list
end

function C.brushItems(O)
  local panel = {}
  if O.brushShapes or O.brushChance then
    panel = settingItems(O, "brush")
    panel[#panel + 1] = "brushPanel"
  end
  local ground = {}
  for i = 1, #groundTools(O) do ground[#ground + 1] = "ruin" .. i end
  if O.ruins and O.ruinsHover then
    ground[#ground + 1] = "ruinHover"
    for i = 1, K.RUIN_TEXTS.items do ground[#ground + 1] = "ruinHover" .. i end
  end
  if O.keepHeightBox then ground[#ground + 1] = "brushKeep" end
  if O.belowObjects then ground[#ground + 1] = "belowBox" end
  if #ground > 0 then
    ground[#ground + 1] = "groundPanel"
    for _, kind in ipairs(ground) do panel[#panel + 1] = kind end
  end
  local ticks = {}
  if #panel > 0 or O.sizeKeys then ticks[1] = "brushTick" end
  return ticks, panel
end

-- The shape list, density, angle and Sync of the chosen tool on a panel of editor/widgets.lua;
-- returns what adds their rows. (80.11: slim enough for the main part of the menu.)
local function settingRows(panel, added, prefix, B)
  local P = K.BRUSH_PANEL
  local sync, shape, chance, angle = added[prefix .. "Sync"], added[prefix .. "Shape"], added[prefix .. "Chance"],
    added[prefix .. "Angle"]
  local options = {}
  if sync ~= nil then panel.add(sync, function() B.setSync(not B.sync) end) end
  if shape ~= nil then
    for i = 1, #K.BRUSH_SHAPES do options[i] = added[prefix .. "Option" .. i] end
    panel.list(shape, options, function(i)
      local S = B.chosenState()
      if S ~= nil then S.shape = i end
    end)
  end
  if chance ~= nil then
    panel.slider(chance, function(share)
      local S = B.chosenState()
      if S ~= nil then S.chance = 1 + math.floor(share * 99 + 0.5) end
    end)
  end
  if angle ~= nil then
    panel.slider(angle, function(share)
      local S, step = B.chosenState(), K.BRUSH_ANGLE_STEP
      if S ~= nil then S.angle = math.floor(share * K.BRUSH_ANGLE_MOST / step + 0.5) * step end
    end)
  end
  return function(rows, S, sizes)
    local title = { { text = P.title } }
    if sync ~= nil then title[2] = { item = sync, check = B.sync, label = P.sync } end
    rows[#rows + 1] = title
    if sizes ~= nil then rows[#rows + 1] = sizes end
    if angle ~= nil and S.shape == K.BRUSH_FOLLOW then
      rows[#rows + 1] = { { item = angle, part = S.angle / K.BRUSH_ANGLE_MOST, track = P.angleTrack,
        label = string.format(P.angle, S.angle), widest = P.angleWidest } }
    end
    local row = {}
    if shape ~= nil then
      row[1] = { text = P.shape }
      row[2] = { item = shape, options = options, names = K.BRUSH_SHAPES, selected = S.shape,
        listWidth = panel.widest(K.BRUSH_SHAPES) }
    end
    if chance ~= nil then
      row[#row + 1] = { item = chance, part = (S.chance - 1) / 99, track = P.chance,
        label = string.format(P.density, S.chance), widest = P.widest }
    end
    rows[#rows + 1] = row
  end
end

-- 79.2: the moat's brush settings, above the row of moat kinds in the castle menu.
function C.moatBrushItems(O)
  if not (O.brushShapes or O.brushChance) then
    log(ERROR, "The moat's brush settings are off: they need the brush shapes or the random chance.")
    O.moatBrush = false
    return {}
  end
  local list = settingItems(O, "moatBrush")
  for size = 1, #K.BRUSH_RADII do list[#list + 1] = "moatBrushSize" .. size end
  list[#list + 1] = "moatBrushPanel"
  return list
end
function C.moatBrushPanel(M)
  local G, B, data, added = M.G, C.brushState, M.data, M.added
  if B == nil or not B.installed then error("the brush shapes are not on", 0) end
  B.tools[K.MOAT_TOOL], B.tools[K.MOAT_REMOVE_TOOL] = true, true
  local panel = widgets.new({ G = G, data = data, guarded = M.guarded, tab = 0, menu = M.B.menu,
    painter = added.moatBrushPanel, what = "the moat's brush settings" })
  local add = settingRows(panel, added, "moatBrush", B)
  local size = C.moatSizeWord()
  for n = 1, #K.BRUSH_RADII do panel.add(added["moatBrushSize" .. n], function() wr32(size, n) end) end
  panel.show(function()
    local tool = rd32(G.subtype)
    if rd32(G.gameMode) ~= K.MAP_EDITOR or not C.moatBrushOn or rd32(G.activeTab) ~= K.TAB_GATEHOUSES
        or (tool ~= K.MOAT_TOOL and tool ~= K.MOAT_REMOVE_TOOL) then return nil end
    B.update()
    local sizes = { { text = K.BRUSH_PANEL.size } }
    for n = 1, #K.BRUSH_RADII do
      sizes[#sizes + 1] = { item = added["moatBrushSize" .. n], label = tostring(n), least = K.WIDGETS.row,
        chosen = rd32(size) == n }
    end
    local rows = {}
    add(rows, B.chosenState(), sizes)
    return rows
  end, function(width, height)
    local over = data.moatPanel ~= nil and rd32(G.subtype) == K.MOAT_TOOL and data.moatPanel.top or nil
    local bottom = over ~= nil and over - 3 * K.PANEL_ROW_SPACE or layout.PANEL_BOTTOM
    return rd32(G.screenWidth) // 2 - rd32(M.B.menu + MENU_X) + K.PANEL_SHIFT[K.TAB_GATEHOUSES] - width // 2, bottom - height
  end)
end

-- The panel, the tick and the size keys (while the landscape menu's new table is built; M holds
-- what buildTable has at hand). The code patches follow in C.patchBrushes.
function C.brushMenu(M)
  local G, O, data, added, guarded = M.G, M.O, M.data, M.added, M.guarded
  local R = C.resolvePipette(G)
  local T = R.tileMap
  local B = { tools = {}, state = {}, hooked = O.brushShapes or O.brushChance }
  data.brushes = B
  C.brushState = B
  -- The tools that paint with the brush.
  for _, tool in ipairs(K.HEIGHT_TOOLS) do B.tools[tool] = true end
  for param, button in pairs(G.buttons) do
    if button.block == TEXTURES or button.block == K.WATER then B.tools[param] = true end
  end
  B.tools[GRAVEL_COMMAND], B.tools[IRON_COMMAND] = true, true
  for _, decoration in ipairs(K.WATER_DECORATIONS) do B.tools[decoration.command] = true end
  if O.pipette then B.tools[K.PIPETTE_TOOL] = true end
  if O.ruins then
    for _, ruin in ipairs(K.RUIN_TOOLS) do B.tools[ruin.tool] = true end
    if O.ruinsRemove then B.tools[K.RUIN_REMOVE.tool] = true end
  end
  local function stateOf(tool)
    if tool == K.MOAT_REMOVE_TOOL then tool = K.MOAT_TOOL end
    if B.sync then return B.shared end
    local S = B.state[tool]
    if S == nil then
      S = { shape = tool == K.MOAT_TOOL and K.MOAT_BRUSH_SHAPE or 1, chance = 100, angle = K.BRUSH_ANGLE_DEFAULT }
      B.state[tool] = S
    end
    return S
  end
  function B.chosenState()
    local tool = rd32(G.subtype)
    if tool == K.PICK_TOOL and C.heightWords().pick ~= nil then tool = C.heightWords().pick.tool end
    return B.tools[tool] and stateOf(tool) or nil
  end
  -- 79.5 Sync: the chosen tool's settings go to every tool, which then share them; switched off,
  -- each tool keeps them as its own.
  function B.setSync(on)
    if on then
      B.shared = B.chosenState()
      if B.shared == nil then return end
      B.sync = true
      return
    end
    B.sync = false
    local S = B.shared
    for tool in pairs(B.tools) do B.state[tool] = { shape = S.shape, chance = S.chance, angle = S.angle } end
  end

  -- The brush hook's words and the lists (the hook itself goes in with C.patchBrushes).
  if B.hooked then
    local S = K.BRUSH_STATE
    B.block = core.allocate(S.size, true)
    B.painted, B.sweep = B.block + S.painted, core.allocate(K.BRUSH_SWEEP_MOST * 2, true)
    B.active, B.list, B.chance = B.block + S.active, B.block + S.list, B.block + S.chance
    B.seed, B.tool, B.saved = B.block + S.seed, B.block + S.tool, B.block + S.saved
    B.lists = {}
    for shape = 1, #K.BRUSH_SHAPES do B.lists[shape] = shapeList(shape) end
    for size = 0, 7 do wr32(B.saved + size * 4, rd32(R.brushSizes + size * 4)) end
  end
  local current = nil
  local function restore()
    for size = 0, 7 do wr32(R.brushSizes + size * 4, rd32(B.saved + size * 4)) end
    wr32(B.active, 0)
    current = nil
  end
  -- The line across the way the mouse moves over the map (map tiles), kept while it stands still.
  local follow, lastX, lastY = 9, nil, nil
  local followSetup, followFlat = core.exposeCode(R.mouseSetup, 1, 1), core.exposeCode(R.flatSetup, 1, 1)
  local function cursorTile()
    if rd32(G.onMap) == 0 then return nil end
    if rd32(R.flatView) ~= 0 then followFlat(R.viewport) else followSetup(R.viewport) end
    local x, y = rd32(R.mouseX), rd32(R.mouseY)
    if x < 0 or y < 0 or x >= K.MAP_SIZE or y >= K.MAP_SIZE then return nil end
    return x, y
  end
  local function followLine()
    local x, y = cursorTile()
    if x == nil then return follow end
    if lastX ~= nil and (x ~= lastX or y ~= lastY) then
      local dx, dy = x - lastX, y - lastY
      local ax, ay = math.abs(dx), math.abs(dy)
      if ax > 2 * ay then follow = 9
      elseif ay > 2 * ax then follow = 8
      elseif (dx > 0) == (dy > 0) then follow = 7
      else follow = 6 end
    end
    lastX, lastY = x, y
    return follow
  end
  local asyncKey = core.exposeCode(core.allocateAssembly(templates.undoKeyState, { IMPORT = R.keyState }), 1, 0)
  local function down(key) return (asyncKey(key) % 0x10000) >= 0x8000 end

  -- The smooth line across the drag: the way the mouse goes, from a point it pulls along behind it.
  local tailX, tailY, way = nil, nil, 0
  local function followWay(x, y)
    if tailX == nil then tailX, tailY = x, y end
    local dx, dy = x - tailX, y - tailY
    local far = math.sqrt(dx * dx + dy * dy)
    if far >= K.BRUSH_LEASH_LEAST then way = math.atan(dy, dx) end
    if far > K.BRUSH_LEASH then
      tailX, tailY = x - dx * K.BRUSH_LEASH / far, y - dy * K.BRUSH_LEASH / far
    end
  end
  -- The lines while dragging: the brush also takes every tile the line passes on its way from where
  -- the tool last painted (the brush hook notes that) to the mouse, so a fast drag leaves no gaps.
  local wroteX, wroteY, wroteAngle = nil, nil, 0       -- what the last list was made for
  local fromX, fromY, fromAngle = nil, nil, 0          -- where the tool last painted, and how
  local missedX, missedY = nil, nil                    -- painted elsewhere than its list was made for
  local strokeTool = nil
  local function updateLine(tool, S, shape)
    local size = math.max(1, math.min(#K.BRUSH_RADII, rd32(T + R.brushField)))
    local x, y = cursorTile()
    if x == nil then x, y = wroteX, wroteY end
    if x == nil then return false end
    local smooth = shape == K.BRUSH_FOLLOW
    local angle = 0
    if smooth then
      followWay(x, y)
      angle = math.floor(math.deg(way) + S.angle + 0.5) % 180
    end
    if not down(K.LEFT_BUTTON) or tool ~= strokeTool then
      wr32(B.painted, 0)
      fromX, missedX, strokeTool = nil, nil, tool
    elseif rd32(B.painted) == 1 then
      wr32(B.painted, 2)
      local px, py = rd32(B.painted + 4), rd32(B.painted + 8)
      missedX, missedY = nil, nil
      if fromX ~= nil and (px ~= wroteX or py ~= wroteY) then missedX, missedY = fromX, fromY end
      fromX, fromY, fromAngle = px, py, wroteAngle
    end
    local sweeping = O.brushFill and fromX ~= nil and (fromX ~= x or fromY ~= y or missedX ~= nil)
    local key = string.format("%d/%d/%d/%d/%d", tool, shape, S.chance, size, angle)
    if sweeping then
      key = string.format("%s/%d/%d/%d/%d/%d", key, fromX - x, fromY - y, fromAngle,
        missedX and missedX - x or 999, missedX and missedY - y or 999)
    end
    wroteX, wroteY, wroteAngle = x, y, angle
    if key == current then return true end
    local radius = K.BRUSH_RADII[size]
    local fixed = nil
    if not smooth then
      fixed = {}
      for i = 1, B.lists[shape].counts[size] do fixed[i] = B.lists[shape].entries[i] end
    end
    local function lineFor(degrees) return fixed or lineAt(math.rad(degrees), radius) end
    local bytes, seen = {}, {}
    local function add(line, ox, oy)
      for _, entry in ipairs(line) do
        local dx, dy = entry[1] + ox, entry[2] + oy
        local id = dx * 1024 + dy
        if not seen[id] and math.abs(dx) <= K.BRUSH_REACH and math.abs(dy) <= K.BRUSH_REACH
            and #bytes < K.BRUSH_SWEEP_MOST * 2 then
          seen[id] = true
          bytes[#bytes + 1] = dx & 0xFF
          bytes[#bytes + 1] = dy & 0xFF
        end
      end
    end
    add(lineFor(angle), 0, 0)
    if sweeping then
      -- the height tools add up: their last line is not painted a second time
      local once = false
      for _, heightTool in ipairs(K.HEIGHT_TOOLS) do once = once or heightTool == tool end
      local turn = smooth and (fromAngle - angle + 90) % 180 - 90 or 0
      if once then
        for _, entry in ipairs(lineFor(fromAngle)) do
          seen[(entry[1] + fromX - x) * 1024 + entry[2] + fromY - y] = true
        end
      end
      -- from the mouse back, one tile along x or y at a time, turning on the way
      local function walkBack(ax, ay, bx, by, startTurn, endTurn)
        local nx, ny = math.abs(bx - ax), math.abs(by - ay)
        local steps = math.max(1, nx + ny)
        local parts = math.max(1, math.ceil(math.abs(endTurn - startTurn) * math.pi / 180 * radius * 2 / steps))
        local i, j = 0, 0
        for step = 1, steps do
          for part = 1, parts do
            local degrees = angle + startTurn + (endTurn - startTurn) * (step - 1 + part / parts) / steps
            local line = lineFor(degrees)
            add(line, ax + (bx > ax and i or -i), ay + (by > ay and j or -j))
          end
          if i < nx and (j >= ny or (i + 0.5) * ny <= (j + 0.5) * nx) then i = i + 1 elseif j < ny then j = j + 1 end
          add(lineFor(angle + startTurn + (endTurn - startTurn) * step / steps),
            ax + (bx > ax and i or -i), ay + (by > ay and j or -j))
        end
      end
      walkBack(0, 0, fromX - x, fromY - y, 0, turn)
      if missedX ~= nil and not once then
        walkBack(fromX - x, fromY - y, missedX - x, missedY - y, turn, turn)
      end
      -- a single tile the rounded, turning lines leave out between them
      for i = 1, #bytes, 2 do
        local dx, dy = signed8(bytes[i]) + 1, signed8(bytes[i + 1])
        local id = dx * 1024 + dy
        if not seen[id] and seen[id + 1024] and seen[id + 1] and seen[id - 1] then add({ { dx, dy } }, 0, 0) end
      end
    end
    core.writeBytes(B.sweep, bytes)
    for n = 1, #K.BRUSH_RADII do wr32(R.brushSizes + n * 4, #bytes // 2) end
    wr32(B.list, B.sweep)
    wr32(B.chance, S.chance)
    wr32(B.tool, tool)
    wr32(B.active, 1)
    current = key
    return true
  end

  local function updateBrush()
    if not B.hooked or not B.installed or not frame.running("brushes") then return end
    if rd32(B.active) == 0 then current = nil end           -- put back by the frame routine
    local tool = rd32(G.subtype)
    local S = B.tools[tool] and stateOf(tool) or nil
    local wanted = S ~= nil and (S.shape ~= 1 or S.chance < 100)
    local shape = S ~= nil and S.shape or 1
    local line = K.BRUSH_LINES[shape]
    if line ~= nil then shape = line[K.QUARTER_TURNS[rd32(T + K.TILE_MAP.orientation)] and 2 or 1] end
    if shape == K.BRUSH_FOLLOW and not O.brushSmooth then shape = followLine() end       -- map tile lists already
    if shape == K.BRUSH_FOLLOW or (O.brushFill and shape >= K.BRUSH_FIRST_LINE) then
      if updateLine(tool, S, shape) then return end
      shape = 9
    end
    local key = wanted and string.format("%d/%d/%d", tool, shape, S.chance) or nil
    if key == current then return end
    if not wanted then
      if rd32(B.active) ~= 0 then restore() end
      return
    end
    local list = B.lists[shape]
    for size = 1, #K.BRUSH_RADII do wr32(R.brushSizes + size * 4, list.counts[size]) end
    wr32(B.list, list.address)
    wr32(B.chance, S.chance)
    wr32(B.tool, tool)
    wr32(B.active, 1)
    current = key
  end
  B.restore, B.update = restore, updateBrush

  -- 63.3 The size keys: the brush button's steps, both ways, with its wrap-around (rocks skip
  -- the even sizes, as the button does for them). Without the button only the size keys are off.
  local stepBrush
  local function bindSizeButton()
    local button = scanUnique(K.AOB_BRUSH_BUTTON, "the brush size button")
    local BB = K.BRUSH_BUTTON
    expectBytes(button + BB.halfBytes[1], BB.halfBytes[2], "the brush size button")
    expectBytes(button + BB.resetBytes[1], BB.resetBytes[2], "the brush size button")
    local brush, half, reset = rd32(button + BB.brush), rd32(button + BB.half), rd32(button + BB.reset)
    local function wrap(n)
      if n > K.BRUSH_LARGEST then return K.BRUSH_SMALLEST end
      if n < K.BRUSH_SMALLEST then return K.BRUSH_LARGEST end
      return n
    end
    stepBrush = function(step)
      local n = wrap(rd32(brush) + step)
      local tool = rd32(G.subtype)
      if tool >= K.FIRST_ROCK_COMMAND and tool <= K.LAST_ROCK_COMMAND and n % 2 == 0 then n = wrap(n + step) end
      wr32(brush, n)
      wr32(half, n >> 1)
      wr32(reset, 0)
    end
  end
  local function editor() return rd32(R.gameMode) == K.MAP_EDITOR end
  local function typing() return rd32(R.menuGuard) ~= -1 end
  local ownSizeKeys, pendingStep = false, 0
  local sizeButton, sizeProblem = O.sizeKeys and pcall(bindSizeButton)
  if O.sizeKeys and not sizeButton then
    log(ERROR, "The brush size keys are off.")
    log(WARNING, tostring(sizeProblem))
  elseif O.sizeKeys then
    -- A key press only asks for the step; the brush tick (in the game's own frame) makes it.
    local hotkeys = actions.provider()
    ownSizeKeys = hotkeys == nil or not actions.brushSize(hotkeys, function(step)
      if not editor() or typing() then return false end
      pendingStep = step
      return true
    end, O.smallerKey, O.largerKey)
  end
  -- the module's own keys without Custom Hotkeys: { virtual key, with Shift } per choice
  local function ownKey(name)
    if name == "oem_102" then return { K.VK_OEM_102, false } end
    if name == "shift_oem_102" then return { K.VK_OEM_102, true } end
    local code = name ~= nil and C.keyCode(name, "select") or nil
    return code ~= nil and { code, false } or nil
  end
  local smallerOwn, largerOwn = ownKey(O.smallerKey), ownKey(O.largerKey)
  local sizeKeyWas = false

  -- 62.1 Ruin ground: the bytes clearBuildingFootprintWithEdgeRubble leaves on a destroyed
  -- building's inner tiles, on every tile of the brush.
  local ruin
  if O.ruins then
    local site = scanUnique(K.AOB_RUIN_GROUND, "the ruin ground")
    local RG = K.RUIN_GROUND
    expectBytes(site + RG.typeBytes[1], RG.typeBytes[2], "the ruin ground")
    ruin = { flags = rd32(site + RG.flags), mark = rd32(site + RG.mark), type = rd32(site + RG.type) }
  end
  local tileForBrush = core.exposeCode(R.tileForBrush, 7, 1)
  local redraw = core.exposeCode(R.redraw, 2, 1)
  local walk = core.exposeCode(R.walk, 4, 1)
  local mouseSetup, flatSetup = core.exposeCode(R.mouseSetup, 1, 1), core.exposeCode(R.flatSetup, 1, 1)
  local out = core.allocate(8, true)
  -- 79.9: the hover texts for a ruin picture: { type, name } (first: none), read from the game's
  -- texts; the words they all start with ("This was ") are left out.
  local ruinTexts, ruinChoice = {}, {}
  local getText = O.ruinsHover and O.ruins and core.exposeCode(scanUnique(K.AOB_GET_TEXT, "the game's texts"), 3, 1) or nil
  local function textsFor(kind)
    if ruinTexts[kind.tool] ~= nil then return ruinTexts[kind.tool] end
    local W = K.RUIN_TEXTS
    local list, seen = {}, {}
    for type = 1, W.last do
      if (K.RUIN_STONE_TYPES[type] or false) == (K.RUIN_STONE_TYPES[kind.type] or false)
          and type ~= K.RUIN_TOOLS[1].type and type ~= K.RUIN_TOOLS[2].type then
        local at, name = getText(G.textManager, W.group, W.sent[type] or type), ""
        while at ~= 0 and #name < 60 and byteAt(at + #name) ~= 0 do name = name .. string.char(byteAt(at + #name)) end
        if name ~= "" and tonumber(name) == nil and not seen[name] and #list < W.items - 1 then
          seen[name] = true
          list[#list + 1] = { type = type, name = name }
        end
      end
    end
    local common = list[1] ~= nil and list[1].name or ""
    for _, entry in ipairs(list) do
      while common ~= "" and entry.name:sub(1, #common) ~= common do common = common:sub(1, -2) end
    end
    common = common:match("^.* ") or ""
    for _, entry in ipairs(list) do entry.name = entry.name:sub(#common + 1) end
    table.insert(list, 1, { type = kind.type, name = W.none })
    list.names = {}
    for i, entry in ipairs(list) do list.names[i] = entry.name end
    ruinTexts[kind.tool] = list
    return list
  end
  local lastTile = nil
  local ruinWait = false      -- a ruin entry was just clicked: no painting until that click is let go
  local function paintRuins(kind, x, y)
    local base = rd32(R.rows + y * 12) + x
    local count = rd32(R.brushSizes + rd32(T + R.brushField) * 4)
    local ruinType = kind.type
    if ruinChoice[kind.tool] ~= nil then ruinType = textsFor(kind)[ruinChoice[kind.tool]].type end
    if O.undo ~= nil then O.undo.beginEdit() end
    for i = 0, count - 1 do
      tileForBrush(T, 1, i, out, out + 4, base, y)
      local tile = rd32(out)
      if tile > 0 and tile < K.MAP_TILES then
        local flags = rd16(T + ruin.flags + tile * 2) & 0xFFFF
        if not kind.remove then
          core.writeByte(T + ruin.type + tile, ruinType)
          wr16(T + ruin.flags + tile * 2, (flags & ~K.RUIN_EDGE & 0xFFFF) | K.RUIN_INNER)
          core.writeByte(T + ruin.mark + tile, K.RUIN_MARK)
        elseif rd32(T + K.TILE_LOGIC + tile * 4) & K.RUIN_STANDING == 0 and byteAt(T + ruin.type + tile) ~= 0 then
          core.writeByte(T + ruin.type + tile, 0)
          wr16(T + ruin.flags + tile * 2, flags & ~(K.RUIN_EDGE | K.RUIN_INNER) & 0xFFFF)
          core.writeByte(T + ruin.mark + tile, K.RUIN_MARK)
        end
      end
    end
    wr32(T + R.logicFlag, 1)
    wr32(R.macroFlag, 1)
    walk(R.pathFinding, K.WALK_RADIUS, x, y)     -- also redraws the ground there
    redraw(R.minimap, 2)
  end
  -- 71.5 Burnt ground: one patch per click, frozen under invisible rocks.
  local tools = groundTools(O)
  local burnt = nil
  if O.burnt then
    burnt = { invisible = C.invisibleRockFlag() }
    C.placeRockAt = C.placeRockAt or scanUnique(K.AOB_PLACE_ROCK, "placeRock")
    burnt.placeRock = core.exposeCode(C.placeRockAt, 4, 1)
  end
  local burntDone = false
  local function paintBurnt(x, y)
    local first, after = rd32(G.firstPictures + K.BURNT.gm * 4), rd32(G.firstPictures + (K.BURNT.gm + 1) * 4)
    if first <= 0 or after - first ~= K.BURNT.pictures then
      log(WARNING, MODULE_NAME .. ": tile_burnt is not loaded as 64 pictures; nothing painted")
      return
    end
    local turns = (rd32(T + K.TILE_MAP.orientation) // 2) % 4
    if O.undo ~= nil then O.undo.beginEdit() end
    local was = rd32(burnt.invisible)
    wr32(burnt.invisible, 1)
    for i, offset in ipairs(K.BURNT_PATCH) do
      local dx, dy = offset[1], offset[2]
      for _ = 1, turns do dx, dy = dy, -dx end
      local tx, ty = x + dx, y + dy
      if tx >= 0 and ty >= 0 and tx < K.MAP_SIZE and ty < K.MAP_SIZE then
        local tile = rd32(R.rows + ty * 12) + tx
        if tile >= 0 and tile < K.MAP_TILES then
          burnt.placeRock(T, tx, ty, 0)
          -- only where the rock went down (not on buildings, walls, water or other rocks)
          if rd16(T + K.FARM_DELETE.numbers + tile * 2) == K.FARM_DELETE.invisible then
            wr16(T + K.TILE_MAP.gfx + tile * 2, first + i - 1)
            wr16(T + K.TILE_MAP.gfxFlags + tile * 2, rd16(T + K.TILE_MAP.gfxFlags + tile * 2) & K.TILE_MAP.gfxKeep)
          end
        end
      end
    end
    wr32(burnt.invisible, was)
    redraw(R.minimap, 2)
  end
  local function ruinKind(tool)
    for _, kind in ipairs(tools) do if kind.tool == tool then return kind end end
    return nil
  end
  local function ruinTick()
    local kind = ruinKind(rd32(G.subtype))
    if kind ~= nil and not kind.burnt and ruin == nil then kind = nil end
    if kind == nil or rd32(R.clickHeld) == 0 then
      lastTile = nil
      burntDone = false
      if not down(K.LEFT_BUTTON) then ruinWait = false end
      return
    end
    if ruinWait then
      if not down(K.LEFT_BUTTON) then ruinWait = false end
      return
    end
    if rd32(G.onMap) == 0 then return end
    if rd32(R.flatView) ~= 0 then flatSetup(R.viewport) else mouseSetup(R.viewport) end
    local x, y = rd32(R.mouseX), rd32(R.mouseY)
    if x < 0 or y < 0 or x >= K.MAP_SIZE or y >= K.MAP_SIZE then return end
    local tile = rd32(R.rows + y * 12) + x
    if tile == lastTile then return end
    lastTile = tile
    if kind.burnt then
      if not burntDone then paintBurnt(x, y) end
      burntDone = true
      return
    end
    paintRuins(kind, x, y)
  end

  local tick = added.brushTick
  if tick ~= nil then
    wr32(tick + ITEM_TYPE, TYPE_EVERY_FRAME)
    wr32(tick + ITEM_ACTION, C.luaPad(function()
      if not editor() then return end
      if pendingStep ~= 0 then
        stepBrush(pendingStep)
        pendingStep = 0
      end
      if ownSizeKeys then
        local shift = down(K.VK_SHIFT)
        local step = 0
        if largerOwn ~= nil and down(largerOwn[1]) and shift == largerOwn[2] then step = 1
        elseif smallerOwn ~= nil and down(smallerOwn[1]) and shift == smallerOwn[2] then step = -1 end
        if step ~= 0 and not sizeKeyWas and not typing() then stepBrush(step) end
        sizeKeyWas = step ~= 0
      end
      updateBrush()
      ruinTick()
    end, "the brush tick"))
  end

  -- The brush settings (80.11), right above the menu while a brush tool is chosen.
  local brushPanel = nil
  if added.brushPanel ~= nil then
    brushPanel = widgets.new({ G = G, data = data, guarded = guarded, tab = 0, painter = added.brushPanel,
      what = "the brush settings" })
    local add = settingRows(brushPanel, added, "brush", B)
    brushPanel.show(function()
      local S, tool = B.chosenState(), rd32(G.subtype)
      if S == nil or tool == K.MOAT_TOOL or tool == K.MOAT_REMOVE_TOOL then return nil end
      local rows = {}
      add(rows, S)
      return rows
    end)
  end
  -- The ground options (80.9, 80.10) above them: the ruin entries, their hover text, Burnt ground,
  -- Below objects and Keep ground height, in the Textures and Water menus.
  if added.groundPanel == nil then return end
  local ground = widgets.new({ G = G, data = data, guarded = guarded, tab = 0, painter = added.groundPanel,
    what = "the ground options" })
  for i, kind in ipairs(tools) do
    ground.add(added["ruin" .. i], function()
      wr32(G.subtype, kind.tool)
      ruinWait = true
    end)
  end
  local hoverOptions = {}
  if added.ruinHover ~= nil then
    for i = 1, K.RUIN_TEXTS.items do hoverOptions[i] = added["ruinHover" .. i] end
    ground.list(added.ruinHover, hoverOptions, function(i)
      local kind = ruinKind(rd32(G.subtype))
      if kind ~= nil then ruinChoice[kind.tool] = i > 1 and i or nil end
    end)
  end
  local keepFlag = nil
  if added.brushKeep ~= nil then
    keepFlag = C.keepHeightFlag(false)
    ground.add(added.brushKeep, function() core.writeByte(keepFlag, 1 - core.readByte(keepFlag)) end)
  end
  if added.belowBox ~= nil then
    ground.add(added.belowBox, function() core.writeByte(data.belowObjects, 1 - core.readByte(data.belowObjects)) end)
  end
  ground.show(function()
    local tab, tool = rd32(G.activeTab), rd32(G.subtype)
    local rows, row = {}, {}
    if tab == TEXTURES and #tools > 0 then
      local entries = {}
      for i, kind in ipairs(tools) do
        entries[i] = { item = added["ruin" .. i], label = kind.label, chosen = tool == kind.tool }
      end
      rows[1] = entries
      local kind = ruinKind(tool)
      if kind ~= nil and added.ruinHover ~= nil and not kind.burnt and not kind.remove then
        local texts = textsFor(kind)
        row[1] = { text = K.RUIN_TEXTS.label }
        row[2] = { item = added.ruinHover, options = hoverOptions, names = texts.names,
          selected = ruinChoice[kind.tool] or 1, listWidth = ground.widest(texts.names), columns = K.RUIN_TEXTS.columns }
      end
    end
    if added.belowBox ~= nil and data.belowObjects ~= nil and data.belowTools ~= nil and data.belowTools[tool]
        and (tab == TEXTURES or tab == K.WATER) then
      row[#row + 1] = { item = added.belowBox, check = core.readByte(data.belowObjects) ~= 0, label = K.BELOW_OBJECTS_LABEL }
    end
    if keepFlag ~= nil and (tab == K.WATER or K.KEEP_HEIGHT_TOOLS[tool]) then
      row[#row + 1] = { item = added.brushKeep, check = core.readByte(keepFlag) ~= 0, label = "Keep ground height" }
    end
    if #row > 0 then rows[#rows + 1] = row end
    return rows
  end, function(width, height)
    return widgets.mainSpot(width, height, brushPanel ~= nil and brushPanel.top ~= nil and brushPanel.top - K.PANEL_ROW_SPACE or nil)
  end)
end

-- Painted ruins without a hover text: hidden wherever the hover reads the tile's type.
function C.patchRuinTypes(self)
  local patches = {}
  for _, entry in ipairs(K.AOB_RUIN_HOVERS) do
    local hover = scanUnique(entry[1], "the ruin hover text")
    local script = templates.ruinHover:gsub("INTO", entry[2]):gsub("FROM", entry[3])
    patches[#patches + 1] = { hover, core.allocateAssembly(script, {
      TYPES = rd32(hover + 3), WOOD_PAINTED = K.RUIN_TOOLS[1].type, STONE_PAINTED = K.RUIN_TOOLS[2].type,
      BACK = hover + K.RUIN_HOVER_SIZE,
    }) }
  end
  for _, P in ipairs(patches) do patchJump(self, P[1], K.RUIN_HOVER_SIZE, P[2]) end
end

-- The brush hook at getTileForBrush's entry and its frame routine (after the table is in).
function C.patchBrushes(self, G, data)
  local B = data.brushes
  if B == nil or not B.hooked then return end
  local R = C.resolvePipette(G)
  local entry = R.tileForBrush
  expectBytes(entry, K.BRUSH_ENTRY.bytes, "getTileForBrush")
  local E = K.BRUSH_ENTRY
  local modeZero = entry + E.size + signed8(byteAt(entry + E.size - 1))
  local routine = C.assemble("brushFrame", {
    BR_SEED = B.seed, BR_ACTIVE = B.active, BR_TOOL = B.tool, BR_SAVED = B.saved, SIZES = R.brushSizes,
    SUBTYPE = G.subtype, GAME_MODE = R.gameMode, MAP_EDITOR = K.MAP_EDITOR,
  })
  patchJump(self, entry, E.size, C.assemble("brushShape", {
    BR_ACTIVE = B.active, BR_LIST = B.list, BR_CHANCE = B.chance, BR_SEED = B.seed, BR_PAINTED = B.painted,
    ROWS = R.rows, VALID = C.resolveValidTiles(), MAP_SIZE = K.MAP_SIZE,
    PREVIEW_START = R.previewSite, PREVIEW_SPAN = K.BRUSH_PREVIEW_SPAN,
    MODE_ZERO = modeZero, BACK = entry + E.size,
  }))
  frame.add("brushes", routine)
  B.installed = true
end
