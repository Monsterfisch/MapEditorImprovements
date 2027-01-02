local layout = require("editor.layout")
local templates = layout.templates
local MODULE_NAME = layout.MODULE_NAME
local K = layout.K
local C = layout.C
local memory = require("editor.memory")
local scan = memory.scan
local scanUnique = memory.scanUnique
local expectBytes = memory.expectBytes
local rd32 = memory.rd32
local native = require("editor.native")
local resolveMenu = native.resolveMenu
local resolveDrawing = native.resolveDrawing
local resolveRocks = native.resolveRocks
local resolveHerds = native.resolveHerds
local buildTable = require("editor.landscape_menu").buildTable
local menu_install = require("editor.menu_install")
local installTable = menu_install.installTable
local patchJump = menu_install.patchJump
local patchTrees = require("editor.vegetation").patchTrees
local patchRocks = require("editor.terrain_patches").patchRocks
local patchHerds = require("editor.landscape_controls").patchHerds

local function reportFrameFailure(data, problem)
  if data.brushes ~= nil and data.brushes.installed then log(ERROR, "Brush shapes and random chance are off.") end
  if data.groupWarning ~= nil then log(ERROR, "The herd limit warning is off.") end
  if data.treePreviewItem ~= nil then log(WARNING, "Vegetation preview is only available while the editor menu is open.") end
  if data.heights ~= nil then log(WARNING, "Height brush settings will stay set when leaving the editor.") end
  log(WARNING, tostring(problem))
end

local function hasMenuOptions(O)
  return O.counts or O.growth or O.apple or O.shrubs or O.felled or O.obstacles or O.rocksAndWater or O.sortedRows
    or O.textures or O.variants or O.herds or O.invisibleRocks or O.noStacking or O.noHeightsIron or O.waterDecorations
    or O.undo or O.pipette or O.treePreview or O.maxHeight or O.heightTools or O.lostRocks
    or O.lostShrubs or O.textureMask or O.birdButtons or O.animalBin or O.groupWarning or O.eraserChoice or O.eraseGulls
    or O.spreadOrder or O.spreadOutlines or O.compass or O.rockPlaced or O.tileTools or O.belowObjects or O.rockGround
    or O.plantVariants or O.plantColours or O.appleVariants or O.deadStay or O.deadTimer or O.stumps or O.ruins or O.burnt or O.frozenGround or O.frozenWater or O.youngApple or O.eraseEntities or O.brushShapes or O.brushChance or O.keepHeightBox or O.sizeKeys
    or O.rulers or O.rulerKey or O.treeGrowth or O.wavesBrush
end

local function enableMenu(self, O)
  if not hasMenuOptions(O) then return end
  local G = {}
  resolveMenu(G)
  resolveDrawing(G)
  local checked = {}
  local function requireBindings(option, name, ...)
    if not O[option] then return end
    for _, bind in ipairs({ ... }) do
      if checked[bind] == nil then
        local ok, problem = pcall(bind, G)
        checked[bind] = ok and true or tostring(problem)
      end
      if checked[bind] ~= true then
        log(ERROR, name .. " is off. " .. checked[bind])
        O[option] = false
        return
      end
    end
  end
  local placement, treeSlots, rockSlots = native.resolveTreePlacement, native.resolveTreeSlots, native.resolveRockSlots
  local plantTypes, treePictures = native.resolvePlantTypes, native.resolveTreePictures
  requireBindings("counts", "Landscape counts", native.resolveUnitLimits, native.resolveCounts,
    placement, treeSlots, rockSlots, native.resolveGroupSlots, plantTypes)
  requireBindings("groupWarning", "The herd limit warning", native.resolveUnitLimits, native.resolveGroupSlots)
  requireBindings("birdButtons", "The bird removal buttons", placement, treeSlots)
  requireBindings("eraserChoice", "The eraser mode panel", placement, treeSlots)
  requireBindings("eraseGulls", "Erasing flying seagulls", C.resolveBirds)
  requireBindings("treePreview", "The vegetation preview", placement, treeSlots, plantTypes, treePictures)
  requireBindings("pipette", "The terrain pipette", placement, treeSlots, rockSlots, plantTypes)
  requireBindings("shrubs", "The shrub picker", placement, plantTypes, treePictures)
  requireBindings("felled", "The felled tree panel", placement, plantTypes, treePictures)
  requireBindings("apple", "The apple tree button", placement, plantTypes)
  requireBindings("plantVariants", "The shrub colour and cactus panels", placement, plantTypes, treePictures)
  requireBindings("plantColours", "The vegetation colour row", placement, plantTypes, treePictures)
  requireBindings("appleVariants", "The apple tree colours", placement, plantTypes, treePictures)
  requireBindings("deadStay", "Dead trees that stay", placement, plantTypes, treePictures)
  requireBindings("deadTimer", "Dead trees that despawn after a number of months", placement, plantTypes, treePictures)
  requireBindings("stumps", "The tree stumps", placement, plantTypes, treePictures)
  requireBindings("growth", "Tree growth from the brush", placement)
  requireBindings("obstacles", "Planting near obstacles", placement)
  requireBindings("noStacking", "Preventing shrub stacking", placement, treeSlots)
  requireBindings("rocksAndWater", "Planting vegetation on rocks and water", placement, C.gameModeOf)
  requireBindings("textureMask", "The texture mask", C.gameModeOf)
  requireBindings("heightTools", "The height brush controls", rockSlots)
  requireBindings("lostRocks", "Clearing lost rock records", rockSlots)
  requireBindings("lostShrubs", "Clearing lost shrub records", placement, treeSlots)
  if O.variants then
    local ok, problem = pcall(resolveRocks, G)
    if not ok then
      log(ERROR, "The rock variant row is off.")
      log(WARNING, tostring(problem))
      O.variants = false
    end
  end
  if O.herds then
    local ok, problem = pcall(resolveHerds, G)
    if not ok then
      log(ERROR, "The herd size and behavior panel is off.")
      log(WARNING, tostring(problem))
      O.herds = false
    end
  end
  local bins = C.resolveAnimalBins(G, O)
  if #bins == 0 then O.birdButtons, O.animalBin = false, false end
  if not hasMenuOptions(O) then return end
  C.owner = C.owner or self               -- for patches the frozen ground panel makes
  local newTable, data = buildTable(G, O, bins)
  installTable(G, newTable)
  patchTrees(self, G, O, data)
  if data.rockTabs > 0 then patchRocks(self, G, data) end
  if O.herds then patchHerds(self, G, data) end
  if O.invisibleRocks or O.burnt or O.frozenGround or O.frozenWater or O.youngApple then C.patchInvisibleRocks(self, data) end
  if data.belowPanel then
    local ok, problem = pcall(C.patchBelowObjects, self, data)
    if not ok then
      log(ERROR, "Textures below objects is off.")
      log(WARNING, tostring(problem))
    end
  end
  if data.rockGround ~= nil then
    local ok, problem = pcall(C.patchRockGround, self, data.rockGround)
    if not ok then
      log(ERROR, "The Reset ground box does nothing; placed rocks reset the ground.")
      log(WARNING, tostring(problem))
    end
  end
  if data.mask ~= nil then
    local ok, problem = pcall(C.patchTextureMask, self, G, data)
    if not ok then
      log(ERROR, "The texture mask is off.")
      log(WARNING, tostring(problem))
    end
  end
  if data.heights ~= nil then
    local ok, problem = pcall(C.patchHeightTools, self, G, data)
    if not ok then log(WARNING, tostring(problem) .. "; the height tools keep breaking rocks") end
  end
  if data.heights ~= nil or data.mask ~= nil then
    local ok, problem = pcall(C.patchHeightFilters, self, G, data)
    if not ok then log(WARNING, tostring(problem) .. "; the height tools change every tile under the brush") end
  end
  if data.pipette ~= nil then
    local ok, problem = pcall(C.patchPipettePreview, self, data.pipette, data.pipetteRead)
    if not ok then log(WARNING, tostring(problem) .. "; the pipette shows the whole brush while taking a tile") end
  end
  if O.rulers then
    local ok, problem = pcall(C.patchRulers, self)
    if not ok then
      log(ERROR, "The diagonal rulers are off.")
      log(WARNING, tostring(problem))
    end
  end
  if O.wavesBrush then
    local ok, problem = pcall(C.patchWavesBrush, self)
    if not ok then
      log(ERROR, "Small waves on the whole brush are off.")
      log(WARNING, tostring(problem))
    end
  end
  if O.ruins then
    local ok, problem = pcall(C.patchRuinTypes, self)
    if not ok then log(ERROR, tostring(problem) .. "; painted ruins show a building's hover text") end
  end
  if data.brushes ~= nil and data.brushes.hooked then
    local ok, problem = pcall(C.patchBrushes, self, G, data)
    if not ok then
      log(ERROR, "Brush shapes and random chance are off.")
      log(WARNING, tostring(problem))
    end
  end
  if data.eraserChoice or O.eraseGulls then
    local ok, problem = pcall(C.patchEraserChoice, self, G, data.eraserChoice, O.eraseGulls, data.eraserChoice and O.eraseEntities)
    if ok then
      data.eraserReady = data.eraserChoice
      data.eraserEntities = problem == nil
      if problem ~= nil and data.eraserChoice and O.eraseEntities then
        log(ERROR, "The eraser's Entities choice is off.")
        log(WARNING, tostring(problem))
      end
    else
      if data.eraserChoice then log(ERROR, "The eraser mode choices are off.") end
      if O.eraseGulls then log(ERROR, "Erasing flying seagulls is off.") end
      log(WARNING, tostring(problem))
    end
  end
  self.shownFlag = data.shown
  self.landscape = G
  data.installed = true          -- the menu is in: the module's actions may act on it
  if data.heights ~= nil or data.treePreviewPad ~= nil or data.groupWarning ~= nil then
    local ok, problem = pcall(C.patchFrame, self, G, data)
    if ok then return data end
    reportFrameFailure(data, problem)
  end
end

-- Skirmish maps get the Rocks tab with the signpost: the jl past `mov eax, 239` always jumps.
local function enableSignpost(self)
  local site = scan(K.AOB_SIGNPOST, "the Rocks button") + K.SIGNPOST_JUMP
  expectBytes(site, { K.JL_SHORT }, "the Rocks button")
  self.saved = self.saved or {}
  table.insert(self.saved, { address = site, bytes = { K.JL_SHORT } })
  core.writeCode(site, { K.JMP_SHORT })
end

-- The editor's random mode turns after each rock placement instead of on a timer (randomMode);
-- the rocks placed are counted either way (the variant panel's Random entry reads the count).
local function enableRandomPreview(self, randomMode)
  local site = randomMode and (scanUnique(K.AOB_RANDOM_ROCK, "the random rock button") + K.RANDOM_ROCK_MODE) or nil
  local turn = scanUnique(K.AOB_ROCK_TURN, "placeRock's rotation")
  local gameMode = C.gameModeOf()
  if rd32(turn + 2) ~= K.TILE_MAP.rotation then
    error(MODULE_NAME .. ": placeRock uses a different rotation field")
  end
  local placed = core.allocate(4, true)
  local stub = core.allocateAssembly(templates.rockTurn, {
    GAME_MODE = gameMode, MAP_EDITOR = K.MAP_EDITOR, ROTATION = K.TILE_MAP.rotation,
    MODE = K.TILE_MAP.mode, TURN_MODE = K.ROCK_TURN_MODE, BACK = turn + 6, PLACED = placed,
  })
  patchJump(self, turn, 6, stub)
  if randomMode then
    patchJump(self, site, K.RANDOM_ROCK_MODE_SIZE, core.allocateAssembly(templates.randomRockMode, {
      MODE = rd32(site + 2), TURN_MODE = K.ROCK_TURN_MODE, BACK = site + K.RANDOM_ROCK_MODE_SIZE,
    }))
  end
  return placed
end

return {
  enableMenu = enableMenu,
  reportFrameFailure = reportFrameFailure,
  enableSignpost = enableSignpost,
  enableRandomPreview = enableRandomPreview,
}
