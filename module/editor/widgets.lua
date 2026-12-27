-- Rows of controls in a floating panel: texts, buttons, check boxes, sliders and drop-down lists,
-- for the panels of batch 79-81 (brush settings, ground options, moat brush, vegetation and rock
-- options, dead tree timer). A panel is one painter item (no size, so never under the mouse) and
-- the items of its controls, which the painter places, shows and draws every frame.
local layout = require("editor.layout")
local templates = layout.templates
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
local ALIGN_LEFT = layout.ALIGN_LEFT
local MAP_LAYER = layout.MAP_LAYER
local K = layout.K
local C = layout.C
local memory = require("editor.memory")
local writeCString = memory.writeCString
local rd32 = memory.rd32
local rd16 = memory.rd16
local wr32 = memory.wr32
local wr16 = memory.wr16
local lane = require("editor.lane")
local ui = require("editor.ui")

local M = {}

-- The spot above the main part of the menu (right of the category buttons): centred on it, right
-- of the hover texts when it fits, clear of the two menu tab buttons at its right end.
function M.mainSpot(width, height, bottom)
  local S = K.MAIN_SPOT
  bottom = bottom or S.bottom
  local right = bottom > S.tabsTop and S.tabsLeft or S.right
  local left = math.max(S.left, S.centre - width // 2)
  left = math.max(S.least, math.min(left, right - width))
  return left, bottom - height
end

-- P: G (menu: the menu the items belong to), data (its rects and floating panels), guarded, tab
-- (the block the items are shown in, 0 always), painter (its item), what (for the log), menu (when
-- it is not G.menu).
function M.new(P)
  local G, data = P.G, P.data
  local menu = P.menu or G.menu
  local W = K.WIDGETS
  local R = C.resolvePipette(G)
  local rect, listRect = C.takeRect(data), C.takeRect(data)
  local items = {}
  local owner = { items = items }
  local panel = { owner = owner, items = items, top = nil }
  local roundedBox = core.exposeCode(G.roundedBox, 6, 1)
  local colourBox = core.exposeCode(G.colourBox, 6, 1)
  local textWidth = core.exposeCode(G.textWidth, 4, 1)
  local shadowedText = core.exposeCode(G.shadowedText, 10, 1)
  local asyncKey = core.exposeCode(core.allocateAssembly(templates.undoKeyState, { IMPORT = R.keyState }), 1, 0)
  local buffer = core.allocate(160, true)
  local open, drag, closing, lastList = nil, nil, false, nil

  local function leftHeld() return (asyncKey(K.LEFT_BUTTON) % 0x10000) >= 0x8000 end
  local widths = {}
  local function width(text)
    local w = widths[text]
    if w == nil then
      writeCString(buffer, text)
      w = textWidth(G.textManager, buffer, #text, TOOLTIP_FONT)
      if w > 0 then widths[text] = w end       -- 0: the fonts are not loaded yet
    end
    return w
  end
  panel.width = width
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

  -- A control's item: `action` a lua function or the address of code.
  function panel.add(address, action, param)
    wr32(address + ITEM_TYPE, TYPE_CLICKABLE)
    wr32(address + ITEM_ACTION, type(action) == "function" and C.luaPad(action, P.what) or action)
    wr32(address + ITEM_PARAM, param or 0)
    wr32(address + ITEM_RENDER, 0)
    wr32(address + ITEM_RENDER_TYPE, RENDER_NONE)
    wr32(address + ITEM_TEXT, 0)
    wr16(address + ITEM_CONTROL, -1)
    wr16(address + ITEM_HIDDEN, 1)
    items[#items + 1] = address
    P.guarded[#P.guarded + 1] = address
    P.guarded[#P.guarded + 1] = P.tab or 0
  end
  local function mouseShare(address)
    local left = rd32(menu + MENU_X) - rd32(menu + MENU_SCROLL) + rd32(address + ITEM_X)
    local share = (C.mouseX(G) - left) / math.max(1, rd32(address + ITEM_WIDTH) - 1)
    return math.max(0, math.min(1, share))
  end
  -- A slider: set(share) gets 0 .. 1 while it is clicked or dragged.
  function panel.slider(address, set)
    panel.add(address, function()
      drag = { address = address, set = set }
      set(mouseShare(address))
    end)
  end
  -- A drop-down list: choose(i) gets the clicked option's number.
  function panel.list(address, options, choose)
    panel.add(address, function() open = open ~= address and address or nil end)
    for i, option in ipairs(options) do
      panel.add(option, function()
        open, closing = nil, true
        choose(i)
      end)
    end
  end

  local function measure(element)
    if element.text ~= nil then return width(element.text) end
    if element.item == nil then return element.space or 0 end
    if element.check ~= nil then return width(element.label) + W.padding + W.box end
    if element.part ~= nil then return width(element.widest or element.label) + W.padding + element.track end
    if element.options ~= nil then return element.listWidth + 3 * W.padding + width("v") end
    return math.max(element.least or 0, width(element.label) + 2 * W.padding)
  end

  -- rows() gives the rows to show this frame (nil or none: hidden), each a list of elements:
  --   { text = }                                   a text
  --   { item =, check = on, label = }              a text and a check box right of it
  --   { item =, label =, chosen =, least = }       a button
  --   { item =, part = 0..1, track = px, label =, widest = }   a text and a slider
  --   { item =, options = items, names =, selected =, listWidth =, columns = }   a drop-down list
  -- place(width, height) gives the panel's left and top (menu coordinates); by default above the
  -- main part of the menu.
  function panel.show(rows, spot)
    wr32(P.painter + ITEM_TYPE, TYPE_CLICKABLE)
    wr32(P.painter + ITEM_WIDTH, 0)
    wr32(P.painter + ITEM_HEIGHT, 0)
    wr32(P.painter + ITEM_TEXT, 0)
    wr16(P.painter + ITEM_CONTROL, -1)
    wr16(P.painter + ITEM_HIDDEN, 0)
    wr32(P.painter + ITEM_RENDER_TYPE, RENDER_SIMPLE)
    wr32(P.painter + ITEM_RENDER, C.luaPad(function()
      for _, address in ipairs(items) do wr16(address + ITEM_HIDDEN, 1) end
      if data.lateOwner == panel then data.lateOverlay, data.lateOwner = nil, nil end
      panel.top = nil
      if drag ~= nil then
        if leftHeld() then drag.set(mouseShare(drag.address)) else drag = nil end
      end
      local list = rows()
      if list == nil or #list == 0 then
        open, drag, closing = nil, nil, false
        C.markRect(rect, 0, 0, 0, 0)
        C.markRect(listRect, 0, 0, 0, 0)
        return
      end
      local inner = 0
      for _, row in ipairs(list) do
        row.width = W.gap * (#row - 1)
        for _, element in ipairs(row) do
          element.width = measure(element)
          row.width = row.width + element.width
        end
        inner = math.max(inner, row.width)
      end
      local total = inner + 2 * W.margin
      local height = #list * W.row + (#list - 1) * W.rowGap + 2 * W.edge
      local left, top
      if spot ~= nil then left, top = spot(total, height) else left, top = M.mainSpot(total, height) end
      left, top = math.floor(left), math.floor(top)
      lane.claim(data, owner, left, top, total, height)
      panel.top, panel.left, panel.total = top, left, total
      C.markRect(rect, left, top, total, height)
      local opened = nil
      for r, row in ipairs(list) do
        row.y = top + W.edge + (r - 1) * (W.row + W.rowGap)
        local x = left + W.margin + (inner - row.width) // 2
        for _, element in ipairs(row) do
          element.x = x
          if element.item ~= nil then
            if element.part ~= nil then
              place(element.item, x + element.width - element.track, row.y, element.track, W.row)
            else
              place(element.item, x, row.y, element.width, W.row)
            end
            if element.options ~= nil and open == element.item then opened = element end
          end
          x = x + element.width + W.gap
        end
      end
      -- the open list, above its head
      local L = nil
      if opened ~= nil then
        local columns = opened.columns or 1
        local lines = (#opened.names + columns - 1) // columns
        local cell = opened.listWidth + 2 * W.padding
        if columns == 1 then cell = opened.width end
        L = { element = opened, columns = columns, lines = lines, cell = cell, width = cell * columns,
          height = lines * W.option }
        L.x = math.max(4 - rd32(menu + MENU_X), math.min(opened.x, W.rightmost - L.width))
        L.y = top - 2 - L.height
        for i = 1, #opened.names do
          place(opened.options[i], L.x + ((i - 1) // lines) * cell, L.y + ((i - 1) % lines) * W.option, cell, W.option)
        end
        C.markRect(listRect, L.x, L.y, L.width, L.height)
        lastList, closing = L, false
      elseif closing and lastList ~= nil and leftHeld() then
        -- a choice just closed it: its click is kept off the map until the button is let go
        C.markRect(listRect, lastList.x, lastList.y, lastList.width, lastList.height)
      else
        closing = false
        C.markRect(listRect, 0, 0, 0, 0)
      end

      local offsetX = rd32(menu + MENU_X) - rd32(menu + MENU_SCROLL) + rd32(G.cameraX)
      local offsetY = rd32(menu + MENU_Y) + rd32(G.cameraY)
      local white = rd32(G.pixelFormat) == 0x565 and 0xFFFF or 0x7FFF
      local function outline(l, t, r, b)
        colourBox(G.pencil, l, t, r, t + 1, white)
        colourBox(G.pencil, l, b - 1, r, b, white)
        colourBox(G.pencil, l, t, l + 1, b, white)
        colourBox(G.pencil, r - 1, t, r, b, white)
      end
      local target = rd32(G.pencil + PENCIL_TARGET)
      wr32(G.pencil + PENCIL_TARGET, MAP_LAYER)
      roundedBox(G.pencil, offsetX + left, offsetY + top, offsetX + left + total, offsetY + top + height, BOX_BLEND)
      for _, row in ipairs(list) do
        local t = offsetY + row.y
        for _, element in ipairs(row) do
          local l = offsetX + element.x
          local r, b = l + element.width, t + W.row
          if element.item ~= nil and element.part == nil
              and (rd16(element.item + ITEM_HOVERED) ~= 0 or element.chosen) then
            roundedBox(G.pencil, l, t, r, b, BOX_BLEND)
          end
          if element.item == nil then
            -- a text: nothing but the text
          elseif element.check ~= nil then
            local bt = t + (W.row - W.box) // 2
            outline(r - W.box, bt, r, bt + W.box)
            if element.check then colourBox(G.pencil, r - W.box + 4, bt + 4, r - 4, bt + W.box - 4, white) end
          elseif element.part ~= nil then
            local sl, middle = r - element.track, t + W.row // 2
            roundedBox(G.pencil, sl, middle - 5, r, middle + 5, BOX_BLEND)
            local filled = sl + math.floor((element.track - 1) * element.part)
            colourBox(G.pencil, sl, middle - 1, math.max(sl + 1, filled), middle + 1, white)
            colourBox(G.pencil, filled - 2, middle - 8, filled + 2, middle + 8, white)
            outline(sl, middle - 5, r, middle + 5)
          else
            outline(l, t, r, b)
            if element.chosen then outline(l + 1, t + 1, r - 1, b - 1) end
          end
        end
      end
      wr32(G.pencil + PENCIL_TARGET, target)
      local layer = rd32(G.textLayer)
      wr32(G.textLayer, MAP_LAYER)
      for _, row in ipairs(list) do
        local y = offsetY + row.y + (W.row - TOOLTIP_LINE) // 2 + 2
        for _, element in ipairs(row) do
          local l = offsetX + element.x
          if element.text ~= nil then
            write(element.text, l, y)
          elseif element.options ~= nil then
            write(element.names[element.selected], l + W.padding, y)
            write("v", l + element.width - W.padding - width("v"), y)
          elseif element.check ~= nil or element.part ~= nil then
            write(element.label, l, y)
          elseif element.item ~= nil then
            write(element.label, l + (element.width - width(element.label)) // 2, y)
          end
        end
      end
      wr32(G.textLayer, layer)

      if L ~= nil then
        local element = L.element
        data.lateOwner = panel
        data.lateOverlay = function()
          for other in pairs(data.lanePlaced or {}) do     -- a click under the list is the list's
            if other ~= owner and other.items ~= nil then
              for _, address in ipairs(other.items) do
                local x, y = rd32(address + ITEM_X), rd32(address + ITEM_Y)
                if rd16(address + ITEM_HIDDEN) == 0 and x < L.x + L.width and x + rd32(address + ITEM_WIDTH) > L.x
                    and y < L.y + L.height and y + rd32(address + ITEM_HEIGHT) > L.y then
                  wr16(address + ITEM_HIDDEN, 1)
                end
              end
            end
          end
          local l, t = offsetX + L.x, offsetY + L.y
          local was = rd32(G.pencil + PENCIL_TARGET)
          wr32(G.pencil + PENCIL_TARGET, MAP_LAYER)
          for _ = 1, 3 do roundedBox(G.pencil, l, t, l + L.width, t + L.height, BOX_BLEND) end
          for i = 1, #element.names do
            local ol, ot = l + ((i - 1) // L.lines) * L.cell, t + ((i - 1) % L.lines) * W.option
            if rd16(element.options[i] + ITEM_HOVERED) ~= 0 then
              roundedBox(G.pencil, ol, ot, ol + L.cell, ot + W.option, BOX_BLEND)
            end
            if i == element.selected then outline(ol, ot, ol + L.cell, ot + W.option) end
          end
          wr32(G.pencil + PENCIL_TARGET, was)
          local textWas = rd32(G.textLayer)
          wr32(G.textLayer, MAP_LAYER)
          for i, name in ipairs(element.names) do
            write(name, l + ((i - 1) // L.lines) * L.cell + W.padding,
              t + ((i - 1) % L.lines) * W.option + (W.option - TOOLTIP_LINE) // 2 + 2)
          end
          wr32(G.textLayer, textWas)
        end
      end
      ui.drawTooltipOnTop(data)
    end, P.what))
  end
  -- The widest of some names (a list's width).
  function panel.widest(names)
    local most = 0
    for _, name in ipairs(names) do most = math.max(most, width(name)) end
    return most
  end
  return panel
end

return M
