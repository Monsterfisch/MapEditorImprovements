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
  if O.burnt then list[#list + 1] = { tool = K.BURNT_TOOL, label = K.BURNT.label, burnt = true } end
  return list
end

function C.brushItems(O)
  local panel = {}
  for i = 1, #groundTools(O) do panel[#panel + 1] = "ruin" .. i end
  if O.brushShapes then
    panel[#panel + 1] = "brushShape"
    for i = 1, #K.BRUSH_SHAPES do panel[#panel + 1] = "brushOption" .. i end
  end
  if O.brushChance then panel[#panel + 1] = "brushChance" end
  if O.brushShapes and O.brushSmooth then panel[#panel + 1] = "brushAngle" end
  if O.keepHeightBox then panel[#panel + 1] = "brushKeep" end
  if #panel > 0 then panel[#panel + 1] = "brushPanel" end
  local ticks = {}
  if #panel > 0 or O.sizeKeys then ticks[1] = "brushTick" end
  return ticks, panel
end

-- The panel, the tick and the size keys (while the landscape menu's new table is built; M holds
-- what buildTable has at hand). The code patches follow in C.patchBrushes.
function C.brushMenu(M)
  local G, O, data, added, guarded = M.G, M.O, M.data, M.added, M.guarded
  local R = C.resolvePipette(G)
  local T = R.tileMap
  local B = { tools = {}, state = {}, hooked = O.brushShapes or O.brushChance }
  data.brushes = B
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
  end
  local function stateOf(tool)
    local S = B.state[tool]
    if S == nil then
      S = { shape = 1, chance = 100, angle = K.BRUSH_ANGLE_DEFAULT }
      B.state[tool] = S
    end
    return S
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
    if not B.hooked or not B.installed then return end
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
  B.restore = restore

  -- 63.3 The size keys: the brush button's steps, both ways, with its wrap-around (rocks skip
  -- the even sizes, as the button does for them).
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
  local function stepBrush(step)
    local n = wrap(rd32(brush) + step)
    local tool = rd32(G.subtype)
    if tool >= K.FIRST_ROCK_COMMAND and tool <= K.LAST_ROCK_COMMAND and n % 2 == 0 then n = wrap(n + step) end
    wr32(brush, n)
    wr32(half, n >> 1)
    wr32(reset, 0)
  end
  local function editor() return rd32(R.gameMode) == K.MAP_EDITOR end
  local function typing() return rd32(R.menuGuard) ~= -1 end
  -- A key press only asks for the step; the brush tick (in the game's own frame) makes it.
  local ownSizeKeys, pendingStep = false, 0
  if O.sizeKeys then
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
  local lastTile = nil
  local ruinWait = false      -- a ruin entry was just clicked: no painting until that click is let go
  local function paintRuins(kind, x, y)
    local base = rd32(R.rows + y * 12) + x
    local count = rd32(R.brushSizes + rd32(T + R.brushField) * 4)
    if O.undo ~= nil then O.undo.beginEdit() end
    for i = 0, count - 1 do
      tileForBrush(T, 1, i, out, out + 4, base, y)
      local tile = rd32(out)
      if tile > 0 and tile < K.MAP_TILES then
        core.writeByte(T + ruin.type + tile, kind.type)
        local flags = rd16(T + ruin.flags + tile * 2) & 0xFFFF
        wr16(T + ruin.flags + tile * 2, (flags & ~K.RUIN_EDGE & 0xFFFF) | K.RUIN_INNER)
        core.writeByte(T + ruin.mark + tile, K.RUIN_MARK)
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

  local panel = added.brushPanel
  if panel == nil then return end
  -- The panel: the ruin entries while the Textures menu is shown, the shape list and the chance
  -- slider while a brush tool is chosen.
  local items = { all = {}, ruins = {}, options = {}, shape = added.brushShape, chance = added.brushChance,
    angle = added.brushAngle, keep = added.brushKeep }
  local function clickable(address, fn, what)
    wr32(address + ITEM_TYPE, TYPE_CLICKABLE)
    wr32(address + ITEM_ACTION, C.luaPad(fn, what))
    wr32(address + ITEM_RENDER_TYPE, RENDER_NONE)
    wr32(address + ITEM_TEXT, 0)
    wr16(address + ITEM_CONTROL, -1)
    wr16(address + ITEM_HIDDEN, 1)
    items.all[#items.all + 1] = address
    guarded[#guarded + 1] = address
    guarded[#guarded + 1] = 0
  end
  local open = false
  local drag = false
  local chosenRect = nil     -- the list just closed by a choice: kept off the map until the button is up
  for i, kind in ipairs(tools) do
    items.ruins[i] = added["ruin" .. i]
    clickable(items.ruins[i], function()
      wr32(G.subtype, kind.tool)
      ruinWait = true
    end, "the ruin ground entries")
  end
  if items.shape ~= nil then
    clickable(items.shape, function() open = not open end, "the brush shape list")
    for i = 1, #K.BRUSH_SHAPES do
      items.options[i] = added["brushOption" .. i]
      clickable(items.options[i], function()
        local tool = rd32(G.subtype)
        if B.tools[tool] then stateOf(tool).shape = i end
        open = false
        chosenRect = chosenRect or {}
      end, "the brush shape list")
    end
  end
  local valueAt
  if items.chance ~= nil then
    clickable(items.chance, function()
      local tool = rd32(G.subtype)
      if not B.tools[tool] then return end
      stateOf(tool).chance = valueAt(items.chance)
      drag = "chance"
    end, "the random chance slider")
  end
  local function angleAt()
    local step = K.BRUSH_ANGLE_STEP
    return (((valueAt(items.angle) - 1) * K.BRUSH_ANGLE_MOST // 99 + step // 2) // step) * step
  end
  if items.angle ~= nil then
    clickable(items.angle, function()
      local tool = rd32(G.subtype)
      if not B.tools[tool] then return end
      stateOf(tool).angle = angleAt()
      drag = "angle"
    end, "the line angle slider")
  end
  local keepFlag = nil
  if items.keep ~= nil then
    keepFlag = C.keepHeightFlag(false)
    clickable(items.keep, function() core.writeByte(keepFlag, 1 - core.readByte(keepFlag)) end, "the Keep ground height check box")
  end
  local leftHeld = function() return down(K.LEFT_BUTTON) end

  local rect, listRect = C.takeRect(data), C.takeRect(data)
  local owner = { items = items.all }
  local roundedBox = core.exposeCode(G.roundedBox, 6, 1)
  local colourBox = core.exposeCode(G.colourBox, 6, 1)
  local textWidth = core.exposeCode(G.textWidth, 4, 1)
  local shadowedText = core.exposeCode(G.shadowedText, 10, 1)
  local buffer = core.allocate(128, true)
  local P = K.HEIGHT_PANEL
  local box = K.CHECK_BOX_SIZE
  local function width(text)
    writeCString(buffer, text)
    return textWidth(G.textManager, buffer, #text, TOOLTIP_FONT)
  end
  local function write(text, x, y)
    writeCString(buffer, text)
    shadowedText(G.textManager, buffer, x, y, ALIGN_LEFT, TOOLTIP_COLOUR, 0, TOOLTIP_FONT, 0, 0)
  end
  local function place(address, x, y, w, h)
    wr32(address + ITEM_X, x)
    wr32(address + ITEM_Y, y)
    wr32(address + ITEM_WIDTH, w)
    wr32(address + ITEM_HEIGHT, h)
    wr16(address + ITEM_HIDDEN, 0)
  end
  valueAt = function(address)
    local left = rd32(G.menu + MENU_X) + rd32(address + ITEM_X)
    local w = math.max(1, rd32(address + ITEM_WIDTH))
    local value = 1 + ((C.mouseX(G) - left) * 99 + w // 2) // w
    return math.max(1, math.min(100, value))
  end
  local shapeLabel = "Brush shape:"
  local lastList = nil
  local shapeWidth = nil

  wr32(panel + ITEM_TYPE, TYPE_CLICKABLE)    -- no size, so never under the mouse
  wr32(panel + ITEM_WIDTH, 0)
  wr32(panel + ITEM_HEIGHT, 0)
  wr32(panel + ITEM_TEXT, 0)
  wr16(panel + ITEM_CONTROL, -1)
  wr16(panel + ITEM_HIDDEN, 0)
  wr32(panel + ITEM_RENDER_TYPE, RENDER_SIMPLE)
  wr32(panel + ITEM_RENDER, C.luaPad(function()
    for _, address in ipairs(items.all) do wr16(address + ITEM_HIDDEN, 1) end
    data.lateOverlay = nil
    local tool = rd32(G.subtype)
    local S = B.tools[tool] and stateOf(tool) or nil
    if drag then
      if not leftHeld() or S == nil then drag = false
      elseif drag == "angle" then S.angle = angleAt()
      else S.chance = valueAt(items.chance) end
    end
    local rows = {}
    if #items.ruins > 0 and rd32(G.activeTab) == TEXTURES then
      local row = {}
      for i, kind in ipairs(tools) do
        row[i] = { item = items.ruins[i], button = true, label = kind.label, chosen = tool == kind.tool }
      end
      rows[#rows + 1] = row
    end
    if keepFlag ~= nil and (rd32(G.activeTab) == K.WATER or K.KEEP_HEIGHT_TOOLS[tool]) then
      rows[#rows + 1] = { { item = items.keep, check = core.readByte(keepFlag) ~= 0, label = "Keep ground height" } }
    end
    if S ~= nil and items.angle ~= nil and S.shape == K.BRUSH_FOLLOW then
      rows[#rows + 1] = { { item = items.angle, slider = true, label = string.format("Angle to the drag %d", S.angle),
        widest = "Angle to the drag 180", part = S.angle / K.BRUSH_ANGLE_MOST } }
    end
    if S ~= nil and (items.shape ~= nil or items.chance ~= nil) then
      local row = {}
      if items.shape ~= nil then row[#row + 1] = { item = items.shape, list = true } end
      if items.chance ~= nil then
        row[#row + 1] = { item = items.chance, slider = true, label = string.format("Random chance %d%%", S.chance),
          widest = "Random chance 100%", part = (S.chance - 1) / 99 }
      end
      rows[#rows + 1] = row
    else
      open = false
    end
    if #rows == 0 then
      C.markRect(rect, 0, 0, 0, 0)
      C.markRect(listRect, 0, 0, 0, 0)
      return
    end
    if shapeWidth == nil then
      shapeWidth = 0
      for _, name in ipairs(K.BRUSH_SHAPES) do shapeWidth = math.max(shapeWidth, width(name)) end
    end
    local panelWidth = 0
    for _, row in ipairs(rows) do
      row.width = 0
      for _, element in ipairs(row) do
        if element.list then
          element.width = width(shapeLabel) + TOOLTIP_PADDING + shapeWidth + 3 * TOOLTIP_PADDING + width("v")
        elseif element.slider then
          element.track = P.slider
          element.width = width(element.widest) + TOOLTIP_PADDING + P.slider
        elseif element.check ~= nil then
          element.width = box + TOOLTIP_PADDING + width(element.label)
        else
          element.width = width(element.label) + 2 * TOOLTIP_PADDING
        end
        row.width = row.width + element.width
      end
      row.width = row.width + P.gap * (#row - 1)
      panelWidth = math.max(panelWidth, row.width)
    end
    local total = panelWidth + 2 * TOOLTIP_PADDING
    local height = #rows * box + (#rows - 1) * P.rowGap + 2 * TOOLTIP_PADDING
    local left, top = lane.spot(G, data, owner, total, height)
    local bottom = top + height
    C.markRect(rect, left, top, total, height)
    local list = nil
    for r, row in ipairs(rows) do
      row.y = top + TOOLTIP_PADDING + (r - 1) * (box + P.rowGap)
      local x = left + TOOLTIP_PADDING + (panelWidth - row.width) // 2
      for _, element in ipairs(row) do
        element.x = x
        if element.track ~= nil then
          place(element.item, x + element.width - element.track, row.y, element.track, box)
        else
          place(element.item, x, row.y, element.width, box)
        end
        if element.list then list = element end
        x = x + element.width + P.gap
      end
    end
    local options = #K.BRUSH_SHAPES
    local listTop = top - P.dropdown - options * P.optionHeight
    if open and list ~= nil then
      for i = 1, options do
        place(items.options[i], list.x, listTop + (i - 1) * P.optionHeight, list.width, P.optionHeight)
      end
      C.markRect(listRect, list.x, listTop, list.width, options * P.optionHeight)
      chosenRect = nil
      lastList = { list.x, listTop, list.width, options * P.optionHeight }
    elseif chosenRect ~= nil and lastList ~= nil and leftHeld() then
      C.markRect(listRect, lastList[1], lastList[2], lastList[3], lastList[4])
    else
      chosenRect = nil
      C.markRect(listRect, 0, 0, 0, 0)
    end

    local offsetX = rd32(G.menu + MENU_X) - rd32(G.menu + MENU_SCROLL) + rd32(G.cameraX)
    local offsetY = rd32(G.menu + MENU_Y) + rd32(G.cameraY)
    local white = rd32(G.pixelFormat) == 0x565 and 0xFFFF or 0x7FFF
    local function outline(l, t, r, b)
      colourBox(G.pencil, l, t, r, t + 1, white)
      colourBox(G.pencil, l, b - 1, r, b, white)
      colourBox(G.pencil, l, t, l + 1, b, white)
      colourBox(G.pencil, r - 1, t, r, b, white)
    end
    local target = rd32(G.pencil + PENCIL_TARGET)
    wr32(G.pencil + PENCIL_TARGET, MAP_LAYER)
    roundedBox(G.pencil, offsetX + left, offsetY + top, offsetX + left + total, offsetY + bottom, BOX_BLEND)
    for _, row in ipairs(rows) do
      for _, element in ipairs(row) do
        local address = element.item
        local l, t = offsetX + element.x, offsetY + row.y
        if element.track == nil and (rd16(address + ITEM_HOVERED) ~= 0 or element.chosen) then
          roundedBox(G.pencil, l, t, l + element.width, t + box, BOX_BLEND)
        end
        if element.list then
          element.headX = l + width(shapeLabel) + TOOLTIP_PADDING
          outline(element.headX, t + 3, l + element.width, t + box - 3)
        elseif element.check ~= nil then
          outline(l + 5, t + 5, l + box - 5, t + box - 5)
          if element.check then colourBox(G.pencil, l + 9, t + 9, l + box - 9, t + box - 9, white) end
        elseif element.button then
          outline(l, t + 3, l + element.width, t + box - 3)
          if element.chosen then outline(l + 1, t + 4, l + element.width - 1, t + box - 4) end
        elseif element.track ~= nil then
          local sl = offsetX + rd32(address + ITEM_X)
          local middle = t + box // 2
          local st, sb = middle - P.sliderHeight // 2, middle + P.sliderHeight // 2
          roundedBox(G.pencil, sl, st, sl + element.track, sb, BOX_BLEND)
          local filled = sl + math.floor(element.track * element.part)
          colourBox(G.pencil, sl, middle - 1, filled, middle + 1, white)
          colourBox(G.pencil, filled - 2, st - 3, filled + 2, sb + 3, white)
          outline(sl, st, sl + element.track, sb)
        end
      end
    end
    wr32(G.pencil + PENCIL_TARGET, target)

    local layer = rd32(G.textLayer)
    wr32(G.textLayer, MAP_LAYER)
    for _, row in ipairs(rows) do
      local textY = offsetY + row.y + (box - TOOLTIP_LINE) // 2 + 2
      for _, element in ipairs(row) do
        local l = offsetX + element.x
        if element.list then
          write(shapeLabel, l, textY)
          write(K.BRUSH_SHAPES[S.shape], element.headX + TOOLTIP_PADDING, textY)
          write("v", l + element.width - TOOLTIP_PADDING - width("v"), textY)
        elseif element.check ~= nil then
          write(element.label, l + box + TOOLTIP_PADDING, textY)
        elseif element.button then
          write(element.label, l + TOOLTIP_PADDING, textY)
        else
          write(element.label, l, textY)
        end
      end
    end
    wr32(G.textLayer, layer)
    -- The open list: drawn last (again after each floating panel drawn later this frame), and the
    -- items of the other panels under it are hidden so a click goes to the list only.
    if open and list ~= nil then
      local listX, listWidth, listBottom, shape = list.x, list.width, top - P.dropdown, S.shape
      data.lateOverlay = function()
        for other in pairs(data.lanePlaced or {}) do
          if other ~= owner and type(other) == "table" and other.items ~= nil then
            for _, address in ipairs(other.items) do
              if rd16(address + ITEM_HIDDEN) == 0 then
                local x, y = rd32(address + ITEM_X), rd32(address + ITEM_Y)
                if x < listX + listWidth and x + rd32(address + ITEM_WIDTH) > listX
                    and y < listBottom and y + rd32(address + ITEM_HEIGHT) > listTop then
                  wr16(address + ITEM_HIDDEN, 1)
                end
              end
            end
          end
        end
        local l = offsetX + listX
        local was = rd32(G.pencil + PENCIL_TARGET)
        wr32(G.pencil + PENCIL_TARGET, MAP_LAYER)
        for _ = 1, 3 do      -- darker than one box: the panels under it stay readable through one
          roundedBox(G.pencil, l, offsetY + listTop, l + listWidth, offsetY + listBottom, BOX_BLEND)
        end
        for i = 1, options do
          local ot = offsetY + listTop + (i - 1) * P.optionHeight
          if rd16(items.options[i] + ITEM_HOVERED) ~= 0 then
            roundedBox(G.pencil, l, ot, l + listWidth, ot + P.optionHeight, BOX_BLEND)
          end
          if i == shape then outline(l, ot, l + listWidth, ot + P.optionHeight) end
        end
        wr32(G.pencil + PENCIL_TARGET, was)
        local textWas = rd32(G.textLayer)
        wr32(G.textLayer, MAP_LAYER)
        for i = 1, options do
          local ot = offsetY + listTop + (i - 1) * P.optionHeight
          write(K.BRUSH_SHAPES[i], l + TOOLTIP_PADDING, ot + (P.optionHeight - TOOLTIP_LINE) // 2 + 2)
        end
        wr32(G.textLayer, textWas)
      end
    else
      data.lateOverlay = nil
    end
    drawTooltipOnTop(data)
  end, "the brush panel"))
end

-- The brush hook at getTileForBrush's entry and its frame routine (after the table is in).
-- Painted ruins: no hover text.
function C.patchRuinTypes(self)
  local hover = scanUnique(K.AOB_RUIN_HOVER, "the ruin hover text")
  patchJump(self, hover, K.RUIN_HOVER_SIZE, C.assemble("ruinHover", {
    TYPES = rd32(hover + 3), WOOD_PAINTED = K.RUIN_TOOLS[1].type, STONE_PAINTED = K.RUIN_TOOLS[2].type,
    BACK = hover + K.RUIN_HOVER_SIZE,
  }))
end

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
