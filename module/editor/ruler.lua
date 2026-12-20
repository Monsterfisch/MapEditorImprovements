local layout = require("editor.layout")
local templates = layout.templates
local ITEM_X = layout.ITEM_X
local ITEM_Y = layout.ITEM_Y
local ITEM_WIDTH = layout.ITEM_WIDTH
local ITEM_HEIGHT = layout.ITEM_HEIGHT
local ITEM_ACTION = layout.ITEM_ACTION
local ITEM_RENDER = layout.ITEM_RENDER
local ITEM_RENDER_TYPE = layout.ITEM_RENDER_TYPE
local ITEM_TEXT = layout.ITEM_TEXT
local ITEM_CONTROL = layout.ITEM_CONTROL
local ITEM_HIDDEN = layout.ITEM_HIDDEN
local ITEM_TYPE = layout.ITEM_TYPE
local TYPE_EVERY_FRAME = layout.TYPE_EVERY_FRAME
local TYPE_CLICKABLE = layout.TYPE_CLICKABLE
local RENDER_SIMPLE = layout.RENDER_SIMPLE
local PENCIL_TARGET = layout.PENCIL_TARGET
local K = layout.K
local C = layout.C
local memory = require("editor.memory")
local scanUnique = memory.scanUnique
local rd32 = memory.rd32
local rd16 = memory.rd16
local wr32 = memory.wr32
local wr16 = memory.wr16
local patchJump = require("editor.menu_install").patchJump
local images = require("editor.images")
local actions = require("editor.actions")

---------------------------------------------------------------------------------------
-- 64. Diagonal rulers: ruler modes 3 (a screen-vertical ruler) and 4 (screen-horizontal)
---------------------------------------------------------------------------------------

local function rulerMode()
  if C.rulerWord == nil then
    C.rulerWord = rd32(scanUnique(K.AOB_RULER_CYCLE, "the ruler button") + 1)
  end
  return C.rulerWord
end

-- The next ruler mode, as a click on the ruler button gives it.
function C.nextRuler(modes)
  modes = modes or K.RULER_MODES
  local word = rulerMode()
  local mode = rd32(word)
  wr32(word, (mode >= 0 and mode < modes - 1) and mode + 1 or 0)
end

-- The ruler button's picture for modes 3 and 4: an item of its own over the ruler button (M from
-- buildTable: G, O, data, added, guarded, button).
function C.rulerMenu(M)
  local G, O, added, guarded = M.G, M.O, M.added, M.guarded
  local word = rulerMode()
  if O.rulerKey then
    local hotkeys = actions.provider()
    if hotkeys ~= nil then
      local R = C.resolvePipette(G)
      actions.rulerMode(hotkeys, function()
        if rd32(R.gameMode) ~= K.MAP_EDITOR or rd32(R.menuGuard) ~= -1 then return false end
        C.nextRuler(O.rulers and K.RULER_MODES or K.RULER_MODES_GAME)
        return true
      end, O.rulerModeKey)
    end
  end
  if not O.rulers then return end
  local icon, tick = added.rulerIcon, added.rulerTick
  local ruler = M.button(K.RULER_BUTTON)
  local vertical = images.loadPicture("ruler_vertical")
  local horizontal = images.loadPicture("ruler_horizontal")
  local width, height = vertical.width, vertical.height
  local function store(name) return images.storePicture(images.loadPicture(name), width, height) end
  wr32(icon + ITEM_TYPE, TYPE_CLICKABLE)
  wr32(icon + ITEM_WIDTH, width)
  wr32(icon + ITEM_HEIGHT, height)
  wr32(icon + ITEM_ACTION, C.luaPad(function() C.nextRuler() end, "the ruler button"))
  wr32(icon + ITEM_RENDER, core.allocateAssembly(templates.rulerButton, {
    MODE = word, VERTICAL_MODE = K.RULER_VERTICAL,
    V_NORMAL = images.storePicture(vertical, width, height), V_HOVER = store("ruler_vertical_hover"),
    H_NORMAL = images.storePicture(horizontal, width, height), H_HOVER = store("ruler_horizontal_hover"),
    HOVER = G.hover, PENCIL = G.pencil, PENCIL_TARGET = PENCIL_TARGET, ITEM_X = G.itemX, ITEM_Y = G.itemY,
    BLIT = G.blit,
  }))
  wr32(icon + ITEM_RENDER_TYPE, RENDER_SIMPLE)
  wr32(icon + ITEM_TEXT, 0)
  wr16(icon + ITEM_CONTROL, -1)
  wr16(icon + ITEM_HIDDEN, 1)
  guarded[#guarded + 1] = icon
  guarded[#guarded + 1] = 0
  -- Every frame: modes 3 and 4 show the icon in the ruler button's place, the others the button.
  local shown = false
  wr32(tick + ITEM_TYPE, TYPE_EVERY_FRAME)
  wr32(tick + ITEM_ACTION, C.luaPad(function()
    local mode = rd32(word)
    local want = mode >= K.RULER_VERTICAL and mode < K.RULER_MODES
    wr32(icon + ITEM_X, rd32(ruler + ITEM_X))
    wr32(icon + ITEM_Y, rd32(ruler + ITEM_Y))
    if want ~= shown then
      shown = want
      wr16(ruler + ITEM_HIDDEN, want and 1 or 0)
      wr16(icon + ITEM_HIDDEN, want and 0 or 1)
    end
  end, "the ruler icon"))
end

-- The click cycles through 0-4, and the drag rule keeps the tile on the diagonal through the
-- tile the drag started on in modes 3 and 4.
function C.patchRulers(self)
  local cycle = scanUnique(K.AOB_RULER_CYCLE, "the ruler button")
  local word = rd32(cycle + 1)
  patchJump(self, cycle, 5, core.allocateAssembly(templates.rulerCycle, { MODE = word, MODES = K.RULER_MODES }))
  local rule = scanUnique(K.AOB_RULER_RULE, "the ruler's drag rule")
  local R = K.RULER_RULE
  local site = rule + R.site
  patchJump(self, site, R.size, core.allocateAssembly(templates.rulerDiagonal, {
    ANCHOR_X = rd32(rule + R.anchorX), ANCHOR_Y = rd32(rule + R.anchorY), VERTICAL_MODE = K.RULER_VERTICAL,
    LAST_MODE = K.RULER_MODES - 1, ORIGINAL = rd32(site + 2), BACK = site + R.size,
  }))
end

return {}
