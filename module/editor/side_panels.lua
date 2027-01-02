--[[
  The pictures left and right of the editor's bottom panel (edge<width>l.tgx).

  In a game the right side has its own picture, edge<width>r.tgx. The map editor loads the left one
  twice: two routines, one block per screen width, each `push name; mov ecx; mov [slot], esi;
  call load; push name; mov ecx; call load`. The soldiers, barracks and mercenary menus
  (edge_military_<width>l.tgx) and the routine for the menu's other tabs choose the second picture by
  GameMode2: the left one again for 1 (the map editor) and 6, else the right one. A texture plugin that supplies edge<width>e.tgx or edge_military_<width>e.tgx (as big
  as the left picture) asks for it with setEditorSidePanels; the second push then names that file.

  One of the two military routines also places the repeated picture 16 pixels left of where the right
  one goes. That suits only the 1024 picture, which is 128 wide instead of 112; every other width
  covers a strip of the panel and leaves a gap at the screen's edge, so it gets the right one's place.

  The other military routine (a selection of units) sets the picture counter back to 0 before the
  repeated picture: `mov [slot], esi`. The second picture then replaces the first, and the right side
  is drawn from whatever the last menu left in slot 1. That instruction is taken out.
]]
local memory = require("editor.memory")

local PATTERN = "68 ? ? ? ? B9 ? ? ? ? 89 35 ? ? ? ? E8 ? ? ? ? 68 ? ? ? ? B9 ? ? ? ? E8 ? ? ? ?"
local FIRST, SECOND, LOADS = 1, 22, 64
-- je left; cmp eax, 6; je left; push right; jmp load; left: (mov [slot], esi;) push left
local CHOICES = {
  { "74 ? 83 F8 06 74 ? 68 ? ? ? ? EB ? 68 ? ? ? ?", 8, 15 },
  { "74 ? 83 F8 06 74 ? 68 ? ? ? ? EB ? 89 35 ? ? ? ? 68 ? ? ? ?", 8, 21, 14 },   -- 14: the counter's reset
}

local PLACES, SHIFT = 0xB0, 16      -- bytes after a choice that hold its two `push x`, and their difference

-- The address of the repeated picture's x and the right picture's x, when they differ by SHIFT.
local function misplaced(site, width)
  local code, places = core.readBytes(site, PLACES), {}
  for i = 1, PLACES - 4 do
    if code[i] & 0xFF == 0x68 and code[i + 3] & 0xFF == 0 and code[i + 4] & 0xFF == 0 then
      local x = (code[i + 1] & 0xFF) + (code[i + 2] & 0xFF) * 256
      if x > width // 2 and x < width then
        if places.x == x + SHIFT then return site + i, places.x end
        places.x = x
      end
    end
  end
end

local function nameAt(address)
  local name = core.readInteger(address)
  local first, last = memory.mainImage()
  return name >= first and name <= last and core.readString(name) or ""
end

-- widths, military: the screen widths the plugin has a picture for. Returns the number of loads changed.
local function enable(self, widths, military)
  if self.sidePanels then return 0 end
  local known, problem = pcall(memory.mainImage)
  if not known then
    log(ERROR, "The editor's own side pictures are off: " .. tostring(problem))
    return 0
  end
  local names, files, changed = {}, {}, 0
  for prefix, list in pairs({ edge = widths or {}, edge_military_ = military or {} }) do
    for _, width in pairs(list) do
      if math.type(width) == "integer" then
        names[string.format("%s%dl.tgx", prefix, width)] = string.format("%s%de.tgx", prefix, width)
      end
    end
  end
  local function change(address, text)
    if not files[text] then
      files[text] = core.allocate(32, true)
      core.writeString(files[text], names[text] .. "\0")
    end
    self.saved = self.saved or {}
    table.insert(self.saved, { address = address, bytes = core.readBytes(address, 4) })
    core.writeCodeInteger(address, files[text])
    changed = changed + 1
  end
  for _, site in ipairs(memory.scanAll(PATTERN, LOADS)) do
    local text = nameAt(site + SECOND)
    if names[text] and nameAt(site + FIRST) == text then change(site + SECOND, text) end
  end
  for _, choice in ipairs(CHOICES) do
    for _, site in ipairs(memory.scanAll(choice[1], LOADS)) do
      local text = nameAt(site + choice[3])
      if names[text] and nameAt(site + choice[2]) == text:gsub("l%.tgx$", "r.tgx") then
        change(site + choice[3], text)
        if choice[4] then
          table.insert(self.saved, { address = site + choice[4], bytes = core.readBytes(site + choice[4], 6) })
          core.writeCode(site + choice[4], { 0x90, 0x90, 0x90, 0x90, 0x90, 0x90 })
        end
        local width = tonumber(text:match("^edge_military_(%d+)l"))
        if width and width ~= 1024 then
          local at, x = misplaced(site, width)
          if at then
            table.insert(self.saved, { address = at, bytes = core.readBytes(at, 4) })
            core.writeCodeInteger(at, x)
          end
        end
      end
    end
  end
  self.sidePanels = changed > 0
  if changed == 0 then log(ERROR, "The editor's own side pictures are off: their loads were not found.") end
  return changed
end

return { enable = enable }
