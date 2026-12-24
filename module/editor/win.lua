-- Windows' own ANSI file functions, for work UCP's io cannot do (absolute paths): the game's
-- kernel32 imports where it has them, kernel32's export table for the rest.

local W = {}

local IMAGE_BASE = 0x400000
local PATH_SIZE = 1024
local MAX_FORWARDS = 4

local loadLibrary, kernel32, buffers
local functions = {}

local function importSlot(name)
  local nt = IMAGE_BASE + core.readInteger(IMAGE_BASE + 0x3C)
  local descriptor = IMAGE_BASE + core.readInteger(nt + 0x80)
  while core.readInteger(descriptor + 12) ~= 0 do
    if core.readString(IMAGE_BASE + core.readInteger(descriptor + 12)):lower() == "kernel32.dll" then
      local lookup = core.readInteger(descriptor)
      local addresses = core.readInteger(descriptor + 16)
      if lookup == 0 then lookup = addresses end
      local index = 0
      local entry = core.readInteger(IMAGE_BASE + lookup)
      while entry ~= 0 do
        if entry > 0 and core.readString(IMAGE_BASE + entry + 2) == name then
          return IMAGE_BASE + addresses + index * 4
        end
        index = index + 1
        entry = core.readInteger(IMAGE_BASE + lookup + index * 4)
      end
    end
    descriptor = descriptor + 20
  end
  return nil
end

-- A cdecl function that passes its arguments on to the stdcall function at [slot].
local function thunk(slot, count)
  local code = {}
  for _ = 1, count do
    for _, byte in ipairs({ 0xFF, 0x74, 0x24, 4 * count }) do code[#code + 1] = byte end
  end
  code[#code + 1] = 0xFF
  code[#code + 1] = 0x15
  for _, byte in ipairs(core.itob(slot)) do code[#code + 1] = byte end
  code[#code + 1] = 0xC3
  return core.exposeCode(core.allocateCode(code), count, 0)
end

local function cstring(index, text)
  if #text >= PATH_SIZE then error("path too long: " .. text) end
  core.writeString(buffers[index], text)
  core.writeByte(buffers[index] + #text, 0)
  return buffers[index]
end

local function exportOf(base, name, depth)
  local nt = base + core.readInteger(base + 0x3C)
  local rva, size = core.readInteger(nt + 0x78), core.readInteger(nt + 0x7C)
  local directory = base + rva
  local count = core.readInteger(directory + 0x18)
  local addresses = base + core.readInteger(directory + 0x1C)
  local names = base + core.readInteger(directory + 0x20)
  local ordinals = base + core.readInteger(directory + 0x24)
  for i = 0, count - 1 do
    if core.readString(base + core.readInteger(names + i * 4)) == name then
      local at = core.readInteger(addresses + (core.readSmallInteger(ordinals + i * 2) & 0xFFFF) * 4)
      if at >= rva and at < rva + size then          -- a forwarder, "OTHER.Function"
        local dll, forwarded = core.readString(base + at):match("^(.-)%.(.+)$")
        if dll == nil or depth >= MAX_FORWARDS then return nil end
        local other = loadLibrary(cstring(3, dll .. ".dll")) & 0xFFFFFFFF
        if other == 0 then return nil end
        return exportOf(other, forwarded, depth + 1)
      end
      return base + at
    end
  end
  return nil
end

local function fn(name, count)
  if functions[name] then return functions[name] end
  if loadLibrary == nil then
    buffers = { core.allocate(PATH_SIZE, true), core.allocate(PATH_SIZE, true), core.allocate(PATH_SIZE, true) }
    local slot = importSlot("LoadLibraryA")
    if slot == nil then error("the game does not import LoadLibraryA") end
    loadLibrary = thunk(slot, 1)
    kernel32 = loadLibrary(cstring(3, "kernel32.dll")) & 0xFFFFFFFF
  end
  local slot = importSlot(name)
  if slot == nil then
    local address = kernel32 ~= 0 and exportOf(kernel32, name, 0) or nil
    if address == nil then error("kernel32 has no " .. name) end
    slot = core.allocate(4, true)
    core.writeInteger(slot, address)
  end
  functions[name] = thunk(slot, count)
  return functions[name]
end

-- Whether a file or folder exists.
function W.exists(path)
  return (fn("GetFileAttributesA", 1)(cstring(1, path)) & 0xFFFFFFFF) ~= 0xFFFFFFFF
end

function W.createFolder(path)
  return fn("CreateDirectoryA", 2)(cstring(1, path), 0) ~= 0
end

-- Copies a file; replace = false keeps an existing target. True when copied.
function W.copy(from, to, replace)
  return fn("CopyFileA", 3)(cstring(1, from), cstring(2, to), replace and 0 or 1) ~= 0
end

function W.lastError()
  return fn("GetLastError", 0)() & 0xFFFFFFFF
end

-- Look everything up now (at enable), so nothing is searched while the game runs.
function W.prepare()
  fn("GetFileAttributesA", 1)
  fn("CreateDirectoryA", 2)
  fn("CopyFileA", 3)
  fn("GetLastError", 0)
end

return W
