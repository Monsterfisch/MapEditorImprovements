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
local ITEM_IMAGE = layout.ITEM_IMAGE
local ITEM_TEXT = layout.ITEM_TEXT
local ITEM_CONTROL = layout.ITEM_CONTROL
local ITEM_HIDDEN = layout.ITEM_HIDDEN
local TYPE_EVERY_FRAME = layout.TYPE_EVERY_FRAME
local TYPE_CLICKABLE = layout.TYPE_CLICKABLE
local TYPE_GROUP_MEMBER_MASK = layout.TYPE_GROUP_MEMBER_MASK
local TYPE_GROUP_MEMBER = layout.TYPE_GROUP_MEMBER
local RENDER_SIMPLE = layout.RENDER_SIMPLE
local IMAGE_INDEX_MASK = layout.IMAGE_INDEX_MASK
local IMAGE_SIZE = layout.IMAGE_SIZE
local MENU_X = layout.MENU_X
local MENU_Y = layout.MENU_Y
local MENU_SCROLL = layout.MENU_SCROLL
local K = layout.K
local C = layout.C
C.panelRedraw = C.panelRedraw or core.allocate(4, true)   -- 56: not 0: the panel redrawn every frame
local memory = require("editor.memory")
local scan = memory.scan
local item = memory.item
local rd32 = memory.rd32
local rd8 = memory.rd8
local wr32 = memory.wr32
local wr16 = memory.wr16
local makeSpriteBoxes = require("editor.sprites").makeSpriteBoxes
local patchJump = require("editor.menu_install").patchJump
local images = require("editor.images")
local buttonPictures = images.buttonPictures
local native = require("editor.native")

---------------------------------------------------------------------------------------
-- 52, 55, 56, 57: editor tools in single player games
---------------------------------------------------------------------------------------

-- The editor flag (GameMode2, 1 in the map editor) and the kind of game (currentGameMode). The
-- game's own test for a multiplayer game, in its Alt key handler: the kind is neither 0
-- (campaign missions, custom scenarios) nor 99 (skirmish, Crusader trail).
local modes
function C.resolveModes()
  if modes == nil then
    local hold = scan(K.AOB_HOLD_KEY, "the Alt + H pause key")
    modes = { editor = rd32(hold + K.HOLD_KEY.editor),
      game = rd32(scan(K.AOB_GAME_KIND, "the game kind") + K.GAME_KIND_OPERAND) }
  end
  return modes
end

function C.singlePlayer()
  local M = C.resolveModes()
  local kind = rd32(M.game)
  return kind == 0 or kind == K.SKIRMISH_KIND
end

-- Spectator mode (UCP2's or Spectator Switch's): their patch turns the popularity face's read of
-- the local player's popularity (`mov ecx, [esi + popularity]`, 8B 8E) into `mov ecx, <fixed>`
-- (B9 .. 90). The site is found from the bytes after it, so it is found patched or not. 0 when
-- it cannot be found: then nothing waits for spectator mode.
local spectatorSite
function C.spectatorSite()
  if spectatorSite == nil then
    spectatorSite = 0
    local from = 0x400000
    for _ = 1, 4 do
      local ok, at = pcall(core.scanForAOB, K.AOB_FACE_TAIL, from, 0x700000)
      if not ok or not at then break end
      local site = at - 6
      local a, b = rd8(site) & 0xFF, rd8(site + 1) & 0xFF
      if (a == 0x8B and b == 0x8E) or (a == 0xB9 and (rd8(site + 5) & 0xFF) == 0x90) then
        spectatorSite = site
        break
      end
      from = at + 1
    end
    if spectatorSite == 0 then
      log(WARNING, layout.MODULE_NAME .. ": spectator mode cannot be told apart, the Select Player "
        .. "toggle and unit tabs show in every single player game")
    end
  end
  return spectatorSite
end

function C.spectating()
  local site = C.spectatorSite()
  return site == 0 or (rd8(site) & 0xFF) == 0xB9
end

local always
local function alwaysOn()
  if always == nil then
    always = core.allocate(4, true)
    core.writeByte(always, 1)
  end
  return always
end

local function signed(v)
  v = v & 0xFFFFFFFF
  return v >= 0x80000000 and v - 0x100000000 or v
end

-- An editor-only test (`cmp [GameMode2],1 / jne leave` or the like, size bytes at site) that
-- also passes in single player games while the byte at allow is not 0. shields: the test
-- passes in games for the player shields only (param in esi above K.LAST_SHIELD_PARAM).
local function gate(self, site, size, go, leave, allow, otherEditor, shields, spectate)
  local M = C.resolveModes()
  patchJump(self, site, size, C.assemble(shields and "shieldGate" or "singlePlayerGate", {
    SPECTATE = spectate and C.spectatorSite() or 0,
    EDITOR = M.editor, MAP_EDITOR = K.MAP_EDITOR, OTHER_EDITOR = otherEditor or K.MAP_EDITOR,
    ALLOW = allow, GAME_MODE = M.game, SKIRMISH = K.SKIRMISH_KIND, LAST_SHIELD = K.LAST_SHIELD_PARAM,
    GO = go, NOT_HERE = leave,
  }))
end

-- 52: the Alt + D case takes the game view only in the map editor (`cmp [GameMode2],ebp /
-- jne leave`, ebp = 1).
function C.patchPathViews(self)
  local site = scan(K.AOB_PATH_VIEW_KEY, "the Alt + D view key") + K.PATH_VIEW_KEY.gate
  local after = site + K.PATH_VIEW_KEY.size
  gate(self, site, K.PATH_VIEW_KEY.size, after, after + signed(rd32(after - 4)), alwaysOn())
end

-- 57: Alt + H toggles the editor pause only in the map editor, and processGameTick skips the
-- tick for it only there (`cmp [GameMode2],1 / jne <no pause test>`).
function C.patchEditorPause(self)
  local key = scan(K.AOB_HOLD_KEY, "the Alt + H pause key")
  local H = K.HOLD_KEY
  gate(self, key, H.size, key + H.size, key + H.size + signed(rd32(key + H.size - 4)), alwaysOn())
  local tick = scan(K.AOB_TICK_PAUSE, "the game tick's pause test")
  local T = K.TICK_PAUSE
  gate(self, tick, T.size, tick + T.size, tick + T.size + (rd8(tick + T.size - 1) & 0xFF), alwaysOn())
end

-- 55: the main buttons' renderer shows the European units, Arabian units and ruins tab buttons
-- (params 26, 29, 27) only for GameMode2 1 or 6 (`cmp ecx,ebx / je show / cmp ecx,6 / jne hide`).
function C.patchEditorTabs(self)
  local site = scan(K.AOB_EDITOR_TABS, "the editor tab buttons") + K.EDITOR_TABS.gate
  local after = site + K.EDITOR_TABS.size
  -- the unit and ruin tabs (placing units) only while spectating
  gate(self, site, K.EDITOR_TABS.size, after, after + (rd8(after - 1) & 0xFF), alwaysOn(), K.OTHER_EDITOR,
    false, true)
  local ok, problem = pcall(C.patchTabPictures, self)
  if not ok then
    log(WARNING, "The grey unit and ruin tabs are off (the game's hand shows instead): " .. tostring(problem))
  end
  C.patchMapperInGames(self)
end

local function expect(at, bytes, what)
  for i, b in ipairs(bytes) do
    if rd8(at + i - 1) & 0xFF ~= b then error(layout.MODULE_NAME .. ": " .. what .. " is not the code this module knows") end
  end
end

-- 55: while the player has no keep and granary, the main buttons' renderer draws picture 1 of the
-- button's gm (a hand) for buttons without a grey picture of their own; the unit and ruin tabs get
-- grey copies of their pictures (images/tab_*_grey.png) instead.
function C.patchTabPictures(self)
  local site = scan(K.AOB_TAB_GREYED, "the greyed main buttons")
  local T = K.TAB_GREYED
  expect(site + T.itemY - 2, { 0x8B, 0x0D }, "the greyed main buttons")
  expect(site + T.itemX - 2, { 0x8B, 0x15 }, "the greyed main buttons")
  expect(site + T.done, { 0x89, 0x3D }, "the greyed main buttons")
  local G = self.landscape
  if G == nil then
    G = {}
    native.resolveMenu(G)
    native.resolveDrawing(G)
  end
  local blit = G.blit or core.allocateAssembly(templates.blit, {
    PENCIL = G.pencil, SETUP_SURFACE = G.setupSurface, SETUP_PENCIL = G.setupPencil,
    SCRATCH = core.allocate(32, true), PIXEL_FORMAT = G.pixelFormat,
  })
  local function grey(name)
    local picture = images.loadPicture(name)
    return images.storePicture(picture, picture.width, picture.height)
  end
  patchJump(self, site, T.size, C.assemble("tabGrey", {
    EUROPEAN = grey("tab_european_grey"), RUINS = grey("tab_ruins_grey"), ARABIAN = grey("tab_arabian_grey"),
    TAB_EUROPEAN = K.TAB_EUROPEAN, TAB_RUINS = K.TAB_RUINS, TAB_ARABIAN = K.TAB_ARABIAN,
    CLICKABLE = rd32(site + T.clickable), SHADED = rd32(site + T.shaded), ALPHA_MODE = rd32(site + T.alpha),
    PENCIL = G.pencil, PENCIL_TARGET = layout.PENCIL_TARGET, ITEM_X = rd32(site + T.itemX),
    ITEM_Y = rd32(site + T.itemY), BLIT = blit, BACK = site + T.size, DONE = site + T.done,
  }))
end

-- 55: the build menu offers a unit or ruin only when isMapperAvailable says so; in games that
-- reads the map's own table, which has no units or ruins.
function C.patchMapperInGames(self)
  local site = scan(K.AOB_MAPPER_AVAILABLE, "the build menu's availability test")
  local M = C.resolveModes()
  local R = K.MAPPER_IN_GAMES
  patchJump(self, site, R.size, C.assemble("mapperInGames", {
    EDITOR = M.editor, MAP_EDITOR = K.MAP_EDITOR, GAME_MODE = M.game, SKIRMISH = K.SKIRMISH_KIND,
    FIRST_RUIN = R.firstRuin, RUIN_SPAN = R.lastRuin - R.firstRuin,
    FIRST_UNIT = R.firstUnit, UNIT_SPAN = R.lastUnit - R.firstUnit,
    FIRST_ARABIAN = R.firstArabian, ARABIAN_SPAN = R.lastArabian - R.firstArabian,
    BACK = site + R.size,
  }))
end

-- 56: the player shields beside the minimap, drawn and clicked in games too while the Select
-- Player toggle (flag) is on. The renderer's `cmp ecx,ebx / jne hide` and the click handler's
-- `cmp [GameMode2],ebx / jne leave` for params up to -10.
function C.patchPlayerSelect(self, flag)
  local draw = scan(K.AOB_SHIELD_DRAW, "the player shield renderer")
  local D = K.SHIELD_DRAW
  gate(self, draw, D.size, draw + D.size, draw + D.size + signed(rd32(draw + D.size - 4)), flag, nil, true)
  local click = scan(K.AOB_SHIELD_CLICK, "the player shield clicks")
  local S = K.SHIELD_CLICK
  gate(self, click, S.size, click + S.size, click + S.size + signed(rd32(click + S.size - 4)), flag, nil, true)
end

-- The patches made at start, each on its own.
function C.enableInGame(self, wanted)
  local function try(on, patch, message)
    if not on then return end
    local ok, problem = pcall(patch, self)
    if not ok then
      log(ERROR, message)
      log(WARNING, tostring(problem))
    end
  end
  try(wanted.pathViews, C.patchPathViews, "The path views in games are off.")
  try(wanted.pause, C.patchEditorPause, "The editor pause in games is off.")
  try(wanted.tabs, C.patchEditorTabs, "The unit and ruin menus in games are off.")
end

-- 56: the Select Player toggle, on the advisor's hood right above the minimap's top right
-- corner, in single player games only, and only while spectating. It shows the local player's shield (the chosen look
-- while on). M: { G, B, data, added, guarded }.
function C.playerSelect(M)
  local G, B, data, added = M.G, M.B, M.data, M.added
  local flag = data.playerSelect
  local modes = C.resolveModes()
  local player = rd32(scan(K.AOB_PLAYER_CHOICE, "the player shields") + K.PLAYER_CHOICE.current)
  local shields = {}
  for i = 0, B.count - 1 do
    local param = signed(rd32(item(B.table, i, ITEM_PARAM)))
    if (rd32(item(B.table, i, ITEM_TYPE)) & TYPE_GROUP_MEMBER_MASK) == TYPE_GROUP_MEMBER
        and param <= K.SHIELD_ZERO.firstParam and param > K.LAST_SHIELD_PARAM then
      local p = K.SHIELD_ZERO.firstParam + 1 - param
      shields[p] = rd32(item(B.table, i, ITEM_IMAGE)) & IMAGE_INDEX_MASK
    end
  end
  if next(shields) == nil then error(layout.MODULE_NAME .. ": the player shields could not be found") end
  local renderGM = core.exposeCode(G.renderGM, 5, 1)
  local blit = core.exposeCode(G.blit or core.allocateAssembly(templates.blit, {
    PENCIL = G.pencil, SETUP_SURFACE = G.setupSurface, SETUP_PENCIL = G.setupPencil,
    SCRATCH = core.allocate(32, true), PIXEL_FORMAT = G.pixelFormat,
  }), 3, 0)
  local spriteBox = makeSpriteBoxes(G)
  local P = K.PLAYER_TOGGLE
  local toggle, tick = added.playerToggle, added.playerTick

  local function shown()
    return rd32(modes.editor) ~= K.MAP_EDITOR and C.singlePlayer() and C.spectating()
  end
  -- 56: in games the game's own shields stay hidden (they are the editor's, and would not move);
  -- eight copies sit in a 4 x 2 grid above the minimap instead (players 1-4, then 5-8). A click
  -- does what the game's shield click does: every player's choice flag -1, the clicked one's 1,
  -- and the local player set.
  local choice = scan(K.AOB_PLAYER_CHOICE, "the player shields")
  local flags = rd32(choice + K.PLAYER_CHOICE.flags)
  local S = K.GAME_SHIELDS
  local copies, drawnOnce = {}, {}
  local zero = buttonPictures("shield0")     -- player 0 (spectating): the white shield, top row's right end
  for p = 0, K.PLAYERS do
    local copy = added["playerShield" .. p]
    copies[p] = copy
    local column, row = (p - 1) % S.columns, (p - 1) // S.columns
    if p == 0 then column, row = S.columns, 0 end
    local x, y = S.x + column * S.stepX, S.y + row * S.stepY
    wr32(copy + ITEM_TYPE, TYPE_CLICKABLE)
    wr32(copy + ITEM_X, x)
    wr32(copy + ITEM_Y, y)
    wr32(copy + ITEM_WIDTH, S.width)
    wr32(copy + ITEM_HEIGHT, S.height)
    wr32(copy + ITEM_TEXT, 0)
    wr16(copy + ITEM_CONTROL, -1)
    wr16(copy + ITEM_HIDDEN, 1)
    wr32(copy + ITEM_ACTION, C.luaPad(function()
      core.writeByte(flag, 1)
      for q = 0, K.PLAYERS do wr32(flags + q * 4, p == 0 and 0 or -1) end   -- as the editor's own
      wr32(flags + p * 4, 1)
      wr32(player, p)
    end, "a player shield"))
    wr32(copy + ITEM_RENDER_TYPE, RENDER_SIMPLE)
    wr32(copy + ITEM_RENDER, C.luaPad(function()
      local gm, picture
      if p ~= 0 then
        local index = shields[p]
        if index == nil then return end
        local entry = G.buttonImages + index * IMAGE_SIZE
        gm = rd32(entry)
        picture = rd32(entry + 4) + (rd32(player) == p and P.chosen or 0)
        if spriteBox(gm, picture) == nil then return end
      end
      -- Above the panel's top edge, so drawn on the map surface (the panel's own one ends at its
      -- edge), like the unit display crests.
      local l = rd32(B.menu + MENU_X) + rd32(G.cameraX) + x
      local t = rd32(B.menu + MENU_Y) + rd32(G.cameraY) + y
      if not drawnOnce[p] then
        drawnOnce[p] = true
        log(INFO, string.format("%s: player %d shield drawn at %d, %d", layout.MODULE_NAME, p, l, t))
      end
      local target = rd32(G.pencil + layout.PENCIL_TARGET)
      wr32(G.pencil + layout.PENCIL_TARGET, layout.MAP_LAYER)
      local textures = G.textures
      local mode = rd32(textures + layout.TEXTURES_MODE)
      wr32(textures + layout.TEXTURES_MODE, layout.MAP_LAYER)
      if p == 0 then
        blit(rd32(player) == 0 and zero.chosen or zero.normal, l, t)
      else
        renderGM(textures, gm, picture, l, t)
      end
      wr32(textures + layout.TEXTURES_MODE, mode)
      wr32(G.pencil + layout.PENCIL_TARGET, target)
    end, "a player shield"))
    M.guarded[#M.guarded + 1] = copy
    M.guarded[#M.guarded + 1] = 0
  end
  local shownOnce = false
  local rect = C.takeRect(M.data)          -- clicks on the shields do not reach the map
  local function placeShields(on)
    on = on and rd8(flag) ~= 0
    -- in games the panel is only redrawn when something on it changes; while the shields are
    -- open it is redrawn every frame (the stub of "menu always kept up to date")
    core.writeByte(C.panelRedraw, on and 1 or 0)
    if on then
      C.markRect(rect, S.x, S.y, (S.columns - 1) * S.stepX + S.width, S.stepY + S.height)
    else
      C.markRect(rect, 0, 0, 0, 0)
    end
    if on and not shownOnce then
      shownOnce = true
      log(INFO, string.format("%s: %d player shields opened above the minimap", layout.MODULE_NAME, #copies + 1))
    end
    local show = on and 0 or 1
    for p = 0, K.PLAYERS do wr16(copies[p] + ITEM_HIDDEN, show) end
  end
  -- What the game makes of the clicks, logged when it changes: the player played, the menu shown
  -- and its tab, and the item chosen to place (ucp3.log, to see where a click gets stuck).
  local chosenItem = rd32(scan(K.AOB_CHOSEN_ITEM, "the chosen build item") + 2)
  local last, lastPlayer = "", nil
  -- 56: a player without keep and granary (player 0 too) leaves the build menu on its "place your
  -- keep" tab, where every category is grey; switching to a player who has both opens the first
  -- category the way its button does (`mov [category],esi / call setMenuView(this, 14, 0)`).
  local view = scan(K.AOB_OPEN_CATEGORY, "the build category buttons")
  local V = K.OPEN_CATEGORY
  local menuThis, category = rd32(view + V.this), rd32(view + V.category)
  local setMenuView = core.exposeCode(view + V.call + 5 + signed(rd32(view + V.call + 1)), 3, 1)
  local function leaveKeepTab()
    local now = rd32(player)
    if now == lastPlayer then return end
    lastPlayer = now
    if now ~= 0 and rd32(G.activeTab - K.MENU_VIEW_BEFORE_TAB) == K.BUILD_VIEW
        and rd32(G.activeTab) == K.KEEP_FIRST_TAB then
      wr32(category, K.FIRST_CATEGORY)
      setMenuView(menuThis, K.BUILD_VIEW, 0)
    end
  end
  local function report()
    local now = string.format("player %d, menu %d, tab %d, chosen item %d", rd32(player),
      rd32(G.activeTab - K.MENU_VIEW_BEFORE_TAB), rd32(G.activeTab), signed(rd32(chosenItem)))
    if now ~= last then
      last = now
      log(INFO, layout.MODULE_NAME .. ": in game: " .. now)
    end
  end
  wr32(tick + ITEM_TYPE, TYPE_EVERY_FRAME)
  wr32(tick + ITEM_ACTION, C.luaPad(function()
    local on = shown()
    placeShields(on)
    if on and leaveKeepTab ~= nil then
      local ok, problem = pcall(leaveKeepTab)
      if not ok then
        leaveKeepTab = nil
        log(WARNING, layout.MODULE_NAME .. ": leaving the keep tab stopped: " .. tostring(problem))
      end
    end
    if on and report ~= nil then
      local ok, problem = pcall(report)
      if not ok then
        report = nil
        log(WARNING, layout.MODULE_NAME .. ": in-game click log stopped: " .. tostring(problem))
      end
    end
    wr16(toggle + ITEM_HIDDEN, on and 0 or 1)
    if not on and rd32(modes.editor) ~= K.MAP_EDITOR then core.writeByte(flag, 0) end
  end, "the Select Player toggle"))

  wr32(toggle + ITEM_TYPE, TYPE_CLICKABLE)
  local scribe = K.SCRIBE_TOGGLE
  wr32(toggle + ITEM_X, scribe.x)
  wr32(toggle + ITEM_Y, scribe.y)
  wr32(toggle + ITEM_WIDTH, scribe.width)
  wr32(toggle + ITEM_HEIGHT, scribe.height)
  wr32(toggle + ITEM_ACTION, core.allocateAssembly(templates.flip, { FLAG = flag }))
  wr32(toggle + ITEM_TEXT, 0)
  wr16(toggle + ITEM_CONTROL, -1)
  wr16(toggle + ITEM_HIDDEN, 1)
  wr32(toggle + ITEM_RENDER_TYPE, layout.RENDER_NONE)   -- the scribe himself is the button
  wr32(toggle + ITEM_RENDER, 0)
  M.guarded[#M.guarded + 1] = toggle
  M.guarded[#M.guarded + 1] = 0
end

return true
