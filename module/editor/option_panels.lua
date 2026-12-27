-- 80.6-80.8: the options of the Vegetation and Rocks menus in a panel of their own, between the menu
-- and the panel of variants: check boxes with their names, and the Remove lost button.
local layout = require("editor.layout")
local MODULE_NAME = layout.MODULE_NAME
local VEGETATION = layout.VEGETATION
local K = layout.K
local C = layout.C
local memory = require("editor.memory")
local rd8 = memory.rd8
local widgets = require("editor.widgets")

-- The items a tab's panel needs.
function C.optionPanelItems(O, tab)
  local list = {}
  local function want(wanted, name) if wanted then list[#list + 1] = name .. tab end end
  if tab == VEGETATION then
    want(O.obstacles, "optionObstacles")
    want(O.rocksAndWater, "optionLoose")
    want(O.lostShrubs, "optionLost")
  else
    want(O.invisibleRocks, "optionInvisible")
    want(O.rockGround, "optionGround")
    want(O.lostRocks, "optionLost")
  end
  if #list > 0 then list[#list + 1] = "optionPanel" .. tab end
  return list
end

function C.optionPanels(M)
  local G, O, data, added = M.G, M.O, M.data, M.added
  local R = C.resolvePipette(G)
  if O.rockGround and data.rockGround == nil then
    data.rockGround = core.allocate(4, true)
    core.writeByte(data.rockGround, 1)             -- the game's way: on
  end
  for _, tab in ipairs({ VEGETATION, layout.ROCKS, K.ROCKS_SKIRMISH }) do
    local painter = added["optionPanel" .. tab]
    if painter ~= nil then
      local panel = widgets.new({ G = G, data = data, guarded = M.guarded, tab = tab, painter = painter,
        what = "the menu's options" })
      local row = {}
      local function box(name, flag, label)
        local address = added[name .. tab]
        if address == nil then return end
        panel.add(address, function() core.writeByte(flag, 1 - core.readByte(flag)) end)
        row[#row + 1] = function() return { item = address, check = rd8(flag) ~= 0, label = label } end
      end
      box("optionObstacles", data.nearObstacles, K.OPTION_LABELS.obstacles)
      box("optionLoose", data.rocksAndWater, K.OPTION_LABELS.loose)
      box("optionInvisible", data.invisibleRocks, K.OPTION_LABELS.invisible)
      box("optionGround", data.rockGround, K.OPTION_LABELS.ground)
      local lost = added["optionLost" .. tab]
      if lost ~= nil then
        local plants = tab == VEGETATION
        local report = plants and "Takes trees and shrubs off the map's list that no tile has any more"
          or "Takes rocks off the map's list that no tile has any more"
        panel.add(lost, function()
          if O.undo ~= nil then O.undo.beginEdit() end
          local removed = plants and C.removeLostShrubs(G, R) or not plants and C.removeLostRocks(G, R) or 0
          local what = plants and "shrub" or "rock"
          report = removed == 0 and string.format("No lost %ss on this map", what)
            or string.format("Removed %d lost %s%s", removed, what, removed == 1 and "" or "s")
          log(INFO, MODULE_NAME .. ": " .. report)
        end)
        M.tooltips[#M.tooltips + 1] = { item = lost, lines = function() return { report } end,
          raise = K.CHECK_BOX_TOOLTIP_RAISE }
        row[#row + 1] = function() return { item = lost, label = plants and K.LOST_SHRUBS_LABEL or K.LOST_ROCKS_LABEL } end
      end
      panel.show(function()
        local elements = {}
        for i, make in ipairs(row) do elements[i] = make() end
        return { elements }
      end)
    end
  end
end

return true
