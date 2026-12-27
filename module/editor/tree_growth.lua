-- 81. Tree growth in the map editor: a button under the compass that lets the trees live (grow,
-- spread and die) like in a match. The game's update of the trees runs in the editor too, but has
-- its stage step switched off there, and a second time while the landscape menu is open; both tests
-- let it through while the button is on. Loading or making a map switches it off again.
local layout = require("editor.layout")
local templates = layout.templates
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
local ITEM_HIDDEN = layout.ITEM_HIDDEN
local ITEM_HOVERED = layout.ITEM_HOVERED
local ITEM_MENU = layout.ITEM_MENU
local TYPE_CLICKABLE = layout.TYPE_CLICKABLE
local RENDER_SIMPLE = layout.RENDER_SIMPLE
local MENU_X = layout.MENU_X
local MENU_Y = layout.MENU_Y
local PENCIL_TARGET = layout.PENCIL_TARGET
local MAP_LAYER = layout.MAP_LAYER
local BOX_BLEND = layout.BOX_BLEND
local ALIGN_LEFT = layout.ALIGN_LEFT
local TOOLTIP_FONT = layout.TOOLTIP_FONT
local TOOLTIP_COLOUR = layout.TOOLTIP_COLOUR
local TOOLTIP_LINE = layout.TOOLTIP_LINE
local TOOLTIP_PADDING = layout.TOOLTIP_PADDING
local K = layout.K
local C = layout.C
local memory = require("editor.memory")
local scan = memory.scan
local expectBytes = memory.expectBytes
local rd32 = memory.rd32
local rd16 = memory.rd16
local wr32 = memory.wr32
local wr16 = memory.wr16
local writeCString = memory.writeCString
local images = require("editor.images")
local patchJump = require("editor.menu_install").patchJump

-- The two tests, and the switch going off for another map.
function C.patchTreeGrowth(self)
  if C.growthFlag ~= nil then return end
  local flag = core.allocate(4, true)
  local S, V = K.GROWTH_STEP, K.GROWTH_VIEW
  local step = scan(K.AOB_GROWTH_STEP, "the editor's test in the tree update")
  local view = scan(K.AOB_GROWTH_VIEW, "the landscape menu's test in the tree growth") + V.site
  local stepStub = core.allocateAssembly(templates.growthStep, {
    GAME_MODE = rd32(step + S.mode), GROWTH = flag, BACK = step + S.size })
  local viewStub = core.allocateAssembly(templates.growthView, {
    VIEW = rd32(view + V.view), LANDSCAPE = K.LANDSCAPE_VIEW, GROWTH = flag, BACK = view + V.size })
  if self.undo == nil then      -- otherwise the undo history's own hook there tells
    C.prepareBlockAt = C.prepareBlockAt or scan(K.AOB_PREPARE_BLOCK, "the map preparation")
    local at, P = C.prepareBlockAt, K.PREPARE
    expectBytes(at + P.forget, { 0xB9 }, "the map preparation")
    patchJump(self, at + P.forget, P.forgetSize, core.allocateAssembly(templates.undoForget, {
      PAD = C.luaPad(function() C.treeGrowthOff() end, "the tree growth switch"),
      PATHFINDING = rd32(at + P.pathFinding), BACK = at + P.forget + P.forgetSize,
    }))
  end
  patchJump(self, step, S.size, stepStub)
  patchJump(self, view, V.size, viewStub)
  C.growthFlag = flag
end
function C.treeGrowthOff()
  if C.growthFlag ~= nil then wr32(C.growthFlag, 0) end
end

local pictures = nil
local function loadPictures()
  if pictures ~= nil then return pictures end
  local list = {}
  for _, name in ipairs({ "growth_on", "growth_on_hover", "growth_off", "growth_off_hover" }) do
    list[name] = images.loadPicture(name)
  end
  local width, height = list.growth_on.width, list.growth_on.height
  pictures = { width = width, height = height }
  for name, picture in pairs(list) do pictures[name] = images.storePicture(picture, width, height) end
  return pictures
end

-- The button's item, under the compass (or the undo buttons, or on its own).
function C.growthButton(G, at, undo, compass, guarded)
  if G.blit == nil then
    G.blit = core.allocateAssembly(templates.blit, {
      PENCIL = G.pencil, SETUP_SURFACE = G.setupSurface, SETUP_PENCIL = G.setupPencil,
      SCRATCH = core.allocate(32, true), PIXEL_FORMAT = G.pixelFormat,
    })
  end
  local R = C.resolvePipette(G)
  local P, B = loadPictures(), K.UNDO_BUTTONS
  local blit = core.exposeCode(G.blit, 3, 0)
  local roundedBox = core.exposeCode(G.roundedBox, 6, 1)
  local textWidth = core.exposeCode(G.textWidth, 4, 1)
  local shadowedText = core.exposeCode(G.shadowedText, 10, 1)
  local buffer = core.allocate(64, true)
  wr32(at + ITEM_TYPE, TYPE_CLICKABLE)
  wr32(at + ITEM_Y, K.FAR_AWAY)
  wr32(at + ITEM_WIDTH, P.width)
  wr32(at + ITEM_HEIGHT, P.height)
  wr32(at + ITEM_TEXT, 0)
  wr16(at + ITEM_CONTROL, -1)
  wr16(at + ITEM_HIDDEN, 0)
  wr32(at + ITEM_ACTION, C.luaPad(function()
    if C.growthFlag ~= nil then wr32(C.growthFlag, rd32(C.growthFlag) ~= 0 and 0 or 1) end
  end, "the tree growth button"))
  wr32(at + ITEM_RENDER_TYPE, RENDER_SIMPLE)
  wr32(at + ITEM_RENDER, C.luaPad(function()
    local menu = rd32(at + ITEM_MENU)
    if menu == 0 or C.growthFlag == nil or rd32(R.gameMode) ~= K.MAP_EDITOR or C.uiHidden() then
      wr32(at + ITEM_Y, K.FAR_AWAY)
      return
    end
    local top = B.top
    if compass and C.compassBottom ~= nil then
      top = C.compassBottom + B.gap
    elseif undo ~= nil and undo.pictures ~= nil then
      top = top + math.max(undo.pictures.undo.height, undo.pictures.redo.height) + B.gap
    end
    wr32(at + ITEM_X, B.left - rd32(menu + MENU_X))
    wr32(at + ITEM_Y, top - rd32(menu + MENU_Y))
    local on, hovered = rd32(C.growthFlag) ~= 0, rd16(at + ITEM_HOVERED) ~= 0
    local x, y = B.left + rd32(G.cameraX), top + rd32(G.cameraY)
    local target = rd32(G.pencil + PENCIL_TARGET)
    wr32(G.pencil + PENCIL_TARGET, MAP_LAYER)
    blit(P[(on and "growth_on" or "growth_off") .. (hovered and "_hover" or "")], x, y)
    if hovered then
      local text = on and K.GROWTH_TEXT.on or K.GROWTH_TEXT.off
      writeCString(buffer, text)
      local left = x + P.width + B.gap
      local middle = y + P.height // 2
      local width = textWidth(G.textManager, buffer, #text, TOOLTIP_FONT)
      roundedBox(G.pencil, left, middle - TOOLTIP_LINE // 2 - TOOLTIP_PADDING, left + width + 2 * TOOLTIP_PADDING,
        middle + TOOLTIP_LINE // 2 + TOOLTIP_PADDING, BOX_BLEND)
      local layer = rd32(G.textLayer)
      wr32(G.textLayer, MAP_LAYER)
      shadowedText(G.textManager, buffer, left + TOOLTIP_PADDING, middle - TOOLTIP_LINE // 2 + 2, ALIGN_LEFT,
        TOOLTIP_COLOUR, 0, TOOLTIP_FONT, 0, 0)
      wr32(G.textLayer, layer)
    end
    wr32(G.pencil + PENCIL_TARGET, target)
  end, "the tree growth button"))
  guarded[#guarded + 1] = at
  guarded[#guarded + 1] = 0
end

return true
