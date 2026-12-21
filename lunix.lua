--[[
  Lunix 1.3 "Real Boy" - a Unix-like Linux distro in one TI-Nspire Lua file.

  Run: paste into TI-Nspire Script Editor (or computer software), save the
  document (.tns), then send it to the calculator.

  Login accounts:  user / user    root / root
  The desktop has overlapping windows, a taskbar, a start menu, a login
  screen, a root filesystem with permissions, and a shell with pipes,
  redirection, scripts, tab completion, and about 57 commands.
  Apps: Files, Editor, Calculator, Terminal, Paint, Monitor, Logs, Settings.
  Maximize (or double-click the title bar) makes a window fullscreen.
  The panel has a shutdown button (power icon, right end).
  User accounts: 'adduser NAME' and 'deluser NAME' (root), 'passwd', 'su'.
  Settings and 'setres' change the resolution (auto, or custom WxH from
  250x185 to 476x316) and scale it to fit the real window.
  Disk image saves to TI variables lnosc, lnos1..lnos40 (max ~240 KB).
  RAM file system budget: 64 MB.  Version 1.3 "Real Boy".
]]

local RAM_LIMIT  = 64 * 1024 * 1024
local DISK_CHUNK = 6000
local MAX_CHUNKS = 40

local TH, PB = 15, 18          -- window title bar height, panel height
local floor, ceil, abs = math.floor, math.ceil, math.abs

-- Screen resolution.  W,H are the logical (layout) size.  The view layer
-- maps logical pixels onto the real window with a scale factor, so a
-- custom resolution like 424x282 fits inside the 318x212 host window.
local RES_MIN_W, RES_MIN_H = 250, 185
local RES_MAX_W, RES_MAX_H = 476, 316
local PW, PH = 318, 212        -- real window size from the host
local W, H = 318, 212          -- logical resolution
local V = { w = 318, h = 212, custom = false, loaded = false }
local VS = { s = 1, ox = 0, oy = 0 }
local applyResolution, resolutionLabel -- forward, set below

local function clampRes(w, h)
  w = floor(tonumber(w) or 0)
  h = floor(tonumber(h) or 0)
  if w < RES_MIN_W then w = RES_MIN_W end
  if w > RES_MAX_W then w = RES_MAX_W end
  if h < RES_MIN_H then h = RES_MIN_H end
  if h > RES_MAX_H then h = RES_MAX_H end
  return w, h
end

local C = {
  bg1 = {18, 34, 52}, bg2 = {6, 12, 20},
  wall1 = {22, 52, 72}, wall2 = {8, 16, 28}, moon = {228, 236, 240},
  panel = {14, 20, 30}, panel2 = {32, 44, 60}, panel3 = {50, 66, 90},
  edge = {60, 80, 104}, text = {230, 238, 246}, dim = {136, 154, 176},
  white = {250, 252, 254}, black = {6, 8, 12},
  accent = {72, 200, 150}, accent2 = {36, 128, 96},
  title = {40, 52, 72}, titleOn = {34, 104, 92},
  sel = {38, 78, 70}, ok = {96, 214, 150}, warn = {246, 184, 82},
  danger = {240, 100, 100},
}

--//////// Graphics helpers ////////

local function rgb(gc, c) gc:setColorRGB(c[1], c[2], c[3]) end

local function px(x) return VS.ox + x * VS.s end
local function py(y) return VS.oy + y * VS.s end

local function fontPx(size)
  local fs = floor((size or 9) * VS.s + 0.5)
  if fs < 6 then fs = 6 end
  return fs
end

local function fill(gc, c, x, y, w, h)
  if w <= 0 or h <= 0 then return end
  local x0, y0 = floor(px(x)), floor(py(y))
  local x1, y1 = ceil(px(x + w)), ceil(py(y + h))
  if x1 <= x0 then x1 = x0 + 1 end
  if y1 <= y0 then y1 = y0 + 1 end
  rgb(gc, c)
  gc:fillRect(x0, y0, x1 - x0, y1 - y0)
end

local function frame(gc, c, x, y, w, h)
  if w < 0 or h < 0 then return end
  local x0, y0 = floor(px(x)), floor(py(y))
  local x1, y1 = floor(px(x + w)), floor(py(y + h))
  if x1 < x0 then x1 = x0 end
  if y1 < y0 then y1 = y0 end
  rgb(gc, c)
  gc:drawRect(x0, y0, x1 - x0, y1 - y0)
end

local function line(gc, c, x1, y1, x2, y2)
  rgb(gc, c)
  gc:drawLine(floor(px(x1)), floor(py(y1)), floor(px(x2)), floor(py(y2)))
end

local function arcFill(gc, c, x, y, w, h)
  rgb(gc, c)
  gc:fillArc(floor(px(x)), floor(py(y)), floor(w * VS.s), floor(h * VS.s), 0, 360)
end

local function setFont(gc, style, size)
  gc:setFont("sansserif", style or "r", fontPx(size))
end

local function strW(gc, s)
  return gc:getStringWidth(s) / VS.s
end

local function text(gc, c, s, x, y, style, size)
  rgb(gc, c)
  setFont(gc, style, size)
  gc:drawString(s, floor(px(x)), floor(py(y)), "top")
end

local function textRight(gc, c, s, rightX, y, style, size)
  setFont(gc, style, size)
  local tw = strW(gc, s)
  rgb(gc, c)
  gc:drawString(s, floor(px(rightX - tw)), floor(py(y)), "top")
end

local function textCenter(gc, c, s, cx, y, style, size)
  setFont(gc, style, size)
  local tw = strW(gc, s)
  rgb(gc, c)
  gc:drawString(s, floor(px(cx - tw / 2)), floor(py(y)), "top")
end

local function fitText(gc, s, maxpx, style, size)
  setFont(gc, style, size)
  if strW(gc, s) <= maxpx then return s end
  local n = #s
  while n > 1 do
    n = n - 1
    if strW(gc, string.sub(s, 1, n) .. "..") <= maxpx then break end
  end
  return string.sub(s, 1, n) .. ".."
end

local function fitTail(gc, s, maxpx, style, size)
  setFont(gc, style, size)
  if strW(gc, s) <= maxpx then return s end
  local n = 0
  while n < #s - 1 do
    n = n + 1
    if strW(gc, ".." .. string.sub(s, #s - n + 1)) > maxpx then
      n = n - 1
      break
    end
  end
  return ".." .. string.sub(s, #s - n + 1)
end

--//////// Text helpers ////////

local function trim(s)
  return (string.gsub(string.gsub(s, "^%s+", ""), "%s+$", ""))
end

local function fitPlain(s, n)
  if #s <= n then return s end
  return string.sub(s, 1, n - 2) .. ".."
end

local function sizeStr(n)
  n = n or 0
  if n < 1024 then return n .. " B" end
  if n < 1048576 then return string.format("%.1f KB", n / 1024) end
  return string.format("%.1f MB", n / 1048576)
end

local function fmtClock(sec)
  sec = floor(sec or 0)
  local hh = floor(sec / 3600)
  local mm = floor((sec % 3600) / 60)
  local ss = sec % 60
  if hh > 0 then return string.format("%d:%02d:%02d", hh, mm, ss) end
  return string.format("%02d:%02d", mm, ss)
end

local function luaMemKB()
  local ok, kb = pcall(collectgarbage, "count")
  if ok and type(kb) == "number" then return kb end
  return 0
end

local function uptimeMs()
  local ok, ms = pcall(timer.getMilliSecCounter)
  if ok and type(ms) == "number" then return ms end
  return 0
end

local function uptimeSec()
  return floor(uptimeMs() / 1000) % 864000
end

local function fmtNum(v)
  if v == 0 then return "0" end
  if v == floor(v) and abs(v) < 1e15 then return string.format("%.0f", v) end
  return string.format("%.10g", v)
end

local function splitLines(data)
  local out = {}
  if data == nil or data == "" then return out end
  if string.sub(data, -1) == "\n" then data = string.sub(data, 1, -2) end
  for line in string.gmatch(data .. "\n", "([^\r\n]*)\n") do out[#out + 1] = line end
  return out
end

local function wrapText(text, cols)
  local out = {}
  local pos = 1
  while true do
    local nl = string.find(text, "\n", pos, true)
    local ln
    if nl then
      ln = string.sub(text, pos, nl - 1)
      pos = nl + 1
    else
      ln = string.sub(text, pos)
      pos = nil
    end
    if #ln == 0 then
      out[#out + 1] = ""
    else
      local i = 1
      while i <= #ln do
        if #ln - i + 1 <= cols then
          out[#out + 1] = string.sub(ln, i)
          break
        end
        local window = string.sub(ln, i, i + cols - 1)
        local sp = nil
        for k = #window, 1, -1 do
          if string.sub(window, k, k) == " " then sp = k break end
        end
        if sp and sp > 1 then
          out[#out + 1] = string.sub(ln, i, i + sp - 2)
          i = i + sp
        else
          out[#out + 1] = window
          i = i + cols
        end
      end
    end
    if not pos then break end
  end
  return out
end

--//////// Users and accounts ////////

local function hashPw(s)
  local h = 7
  for i = 1, #s do h = (h * 131 + string.byte(s, i)) % 1000000007 end
  return string.format("%d", floor(h))
end

local function parseColonFile(txt)
  local rows = {}
  if not txt then return rows end
  for line in string.gmatch(txt .. "\n", "([^\r\n]*)\n") do
    if line ~= "" and string.sub(line, 1, 1) ~= "#" then
      local f = {}
      for part in string.gmatch(line .. ":", "([^:]*):") do f[#f + 1] = part end
      rows[#rows + 1] = f
    end
  end
  return rows
end

--//////// Kernel state ////////

local K = {
  version = "1.3.0-lunix",
  hostname = "nspire",
  session = { user = "root", uid = 0, home = "/root" },
  procs = {},
  nextPid = 1,
  ttyN = 0,
  logs = {},
}
K.onKill = nil

local function klog(msg)
  K.logs[#K.logs + 1] = string.format("[%6.3f] %s", uptimeMs() / 1000, msg)
  if #K.logs > 80 then table.remove(K.logs, 1) end
end

local function spawn(name, cmd, user, uid)
  local pid = K.nextPid
  K.nextPid = pid + 1
  K.procs[pid] = { pid = pid, name = name, cmd = cmd or name, user = user or "root", uid = uid or 0 }
  return pid
end

local function reap(pid)
  if pid then K.procs[pid] = nil end
end

--//////// File system ////////
-- RAM disk up to RAM_LIMIT.  Nodes carry Unix-style mode bits and an owner.

local M755, M644, M600, M700, M777, M444 = 493, 420, 384, 448, 511, 292
local FS = { nodes = {}, used = 0, limit = RAM_LIMIT, dirty = false, saveMsg = "", persisted = 0, uid = 0 }
local fs = {}

local function splitPath(p)
  local parts = {}
  for seg in string.gmatch(p, "[^/]+") do parts[#parts + 1] = seg end
  return parts
end

local function normalize(path)
  local parts = splitPath(path or "/")
  local out = {}
  for i = 1, #parts do
    local s = parts[i]
    if s == ".." then
      if #out > 0 then out[#out] = nil end
    elseif s ~= "." then
      out[#out + 1] = s
    end
  end
  return "/" .. table.concat(out, "/")
end

local function parentPath(path)
  if path == "/" then return "/" end
  local p = string.match(path, "^(.*)/[^/]+$")
  if not p or p == "" then return "/" end
  return p
end

local function baseName(path)
  return string.match(path, "([^/]+)$") or "/"
end

local function joinPath(dir, name)
  if dir == "/" then return "/" .. name end
  return dir .. "/" .. name
end

local function under(path, root)
  return path == root or string.sub(path, 1, #root + 1) == root .. "/"
end

local function permOK(n, perm)
  if FS.uid == 0 or not n then return true end
  local m = n.mode or M644
  local shift
  if n.uid == FS.uid then shift = 6
  elseif n.gid == FS.uid then shift = 3
  else shift = 0 end
  local triad = floor(m / (2 ^ (shift))) % 8
  return floor(triad / perm) % 2 == 1
end

local function dirOK(p, needW)
  local pn = FS.nodes[p]
  if not pn or not pn.d then return false end
  if not permOK(pn, 1) then return false end
  if needW and not permOK(pn, 2) then return false end
  return true
end

local function validFsName(path)
  return string.find(path, ":") == nil
end

function fs.isdir(path) local n = FS.nodes[path]; return n ~= nil and n.d == true end
function fs.isfile(path) local n = FS.nodes[path]; return n ~= nil and n.d == false end
function fs.exists(path) return FS.nodes[path] ~= nil end
function fs.stat(path) return FS.nodes[path] end

local procContent -- forward

function fs.read(path)
  path = normalize(path)
  if path == "/dev/null" then return "" end
  if path == "/dev/zero" then return string.rep("\0", 64) end
  if path == "/dev/random" then
    local t = {}
    for i = 1, 16 do t[i] = string.char(math.random(0, 255)) end
    return table.concat(t)
  end
  local n = FS.nodes[path]
  if not n then return nil, "not found" end
  if n.d then return nil, "is a folder" end
  if not permOK(n, 4) then return nil, "permission denied" end
  if string.sub(path, 1, 6) == "/proc/" and procContent then
    local v = procContent(path)
    if v then return v end
  end
  return n.data
end

function fs.write(path, data)
  path = normalize(path)
  data = data or ""
  if path == "/dev/null" then return true end
  if path == "/" then return nil, "cannot write to /" end
  if not validFsName(path) then return nil, "bad name" end
  if under(path, "/proc") or under(path, "/dev") then return nil, "read-only" end
  local n = FS.nodes[path]
  if n and n.d then return nil, "is a folder" end
  if not dirOK(parentPath(path), true) then
    if FS.nodes[path] then return nil, "permission denied" end
    if not FS.nodes[parentPath(path)] then return nil, "no parent folder" end
    return nil, "permission denied"
  end
  if n and not permOK(n, 2) then return nil, "permission denied" end
  local old = 0
  if n then old = #n.data end
  local newUsed = FS.used - old + #data
  if newUsed > FS.limit then return nil, "out of memory" end
  if n then
    n.data = data
  else
    FS.nodes[path] = { d = false, data = data, mode = M644, uid = FS.uid, gid = FS.uid }
  end
  FS.used = newUsed
  FS.dirty = true
  return path
end

function fs.append(path, data)
  path = normalize(path)
  local n = FS.nodes[path]
  if n and n.d then return nil, "is a folder" end
  local old = ""
  if n then
    if not permOK(n, 4) or not permOK(n, 2) then return nil, "permission denied" end
    old = n.data
  end
  return fs.write(path, old .. (data or ""))
end

function fs.mkdir(path, mode)
  path = normalize(path)
  if not validFsName(path) then return nil, "bad name" end
  if path == "/" or FS.nodes[path] then return nil, "already exists" end
  local p = FS.nodes[parentPath(path)]
  if not p or not p.d then return nil, "no parent folder" end
  if not dirOK(parentPath(path), true) then return nil, "permission denied" end
  FS.nodes[path] = { d = true, mode = mode or M755, uid = FS.uid, gid = FS.uid }
  FS.dirty = true
  return path
end

local BUSY = {
  ["/"] = true, ["/bin"] = true, ["/etc"] = true, ["/home"] = true,
  ["/proc"] = true, ["/dev"] = true, ["/usr"] = true, ["/var"] = true,
  ["/tmp"] = true, ["/root"] = true, ["/mnt"] = true,
}

function fs.remove(path, recursive)
  path = normalize(path)
  local n = FS.nodes[path]
  if not n then return nil, "not found" end
  if BUSY[path] then return nil, "busy" end
  if not dirOK(parentPath(path), true) then return nil, "permission denied" end
  if n.d then
    local prefix = path .. "/"
    local kids = {}
    for q in pairs(FS.nodes) do
      if string.sub(q, 1, #prefix) == prefix then kids[#kids + 1] = q end
    end
    if #kids > 0 and not recursive then return nil, "folder not empty" end
    for i = 1, #kids do
      local k = FS.nodes[kids[i]]
      if k and not k.d then FS.used = FS.used - #k.data end
      FS.nodes[kids[i]] = nil
    end
  else
    FS.used = FS.used - #n.data
  end
  FS.nodes[path] = nil
  FS.dirty = true
  return true
end

function fs.rename(a, b)
  a, b = normalize(a), normalize(b)
  if a == b then return true end
  if not FS.nodes[a] then return nil, "not found" end
  if BUSY[a] then return nil, "busy" end
  if not validFsName(b) then return nil, "bad name" end
  if FS.nodes[b] then return nil, "target exists" end
  local pb = FS.nodes[parentPath(b)]
  if not pb or not pb.d then return nil, "no parent folder" end
  if not dirOK(parentPath(a), true) then return nil, "permission denied" end
  if not dirOK(parentPath(b), true) then return nil, "permission denied" end
  if string.sub(b, 1, #a + 1) == a .. "/" then return nil, "cannot move into itself" end
  local items = {}
  local prefix = a .. "/"
  for p, n in pairs(FS.nodes) do
    if p == a then
      items[#items + 1] = { p, b, n }
    elseif string.sub(p, 1, #prefix) == prefix then
      items[#items + 1] = { p, b .. string.sub(p, #a), n }
    end
  end
  for i = 1, #items do FS.nodes[items[i][1]] = nil end
  for i = 1, #items do FS.nodes[items[i][2]] = items[i][3] end
  FS.dirty = true
  return true
end

function fs.copy(a, b, recursive)
  a, b = normalize(a), normalize(b)
  local na = FS.nodes[a]
  if not na then return nil, "not found" end
  if a == "/" then return nil, "cannot copy /" end
  if not validFsName(b) then return nil, "bad name" end
  if FS.nodes[b] then return nil, "target exists" end
  local pb = FS.nodes[parentPath(b)]
  if not pb or not pb.d then return nil, "no parent folder" end
  if not dirOK(parentPath(b), true) then return nil, "permission denied" end
  if string.sub(b, 1, #a + 1) == a .. "/" then return nil, "cannot copy into itself" end
  if na.d then
    if not permOK(na, 4) or not permOK(na, 1) then return nil, "permission denied" end
    if not recursive then return nil, "is a folder" end
  elseif not permOK(na, 4) then
    return nil, "permission denied"
  end
  local items, added = {}, 0
  local prefix = a .. "/"
  for p, n in pairs(FS.nodes) do
    if p == a then
      items[#items + 1] = { b, n }
      if not n.d then added = added + #n.data end
    elseif string.sub(p, 1, #prefix) == prefix then
      items[#items + 1] = { b .. string.sub(p, #a), n }
      if not n.d then added = added + #n.data end
    end
  end
  if FS.used + added > FS.limit then return nil, "out of memory" end
  for i = 1, #items do
    local n, nb = items[i][2], items[i][1]
    if n.d then
      FS.nodes[nb] = { d = true, mode = n.mode or M755, uid = FS.uid, gid = FS.uid }
    else
      FS.nodes[nb] = { d = false, data = n.data, mode = n.mode or M644, uid = FS.uid, gid = FS.uid }
    end
  end
  FS.used = FS.used + added
  FS.dirty = true
  return true
end

function fs.children(dir)
  dir = normalize(dir)
  local dn = FS.nodes[dir]
  if not dn or not dn.d then return {}, "not a folder" end
  if not permOK(dn, 4) or not permOK(dn, 1) then return {}, "permission denied" end
  local prefix = "/"
  if dir ~= "/" then prefix = dir .. "/" end
  local plen = #prefix
  local out = {}
  for p, n in pairs(FS.nodes) do
    if #p > plen and string.sub(p, 1, plen) == prefix then
      local rest = string.sub(p, plen + 1)
      if rest ~= "" and not string.find(rest, "/", 1, true) then
        out[#out + 1] = {
          name = rest, path = p, dir = n.d == true,
          size = n.d and 0 or #n.data, mode = n.mode or (n.d and M755 or M644), uid = n.uid or 0,
        }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.dir ~= b.dir then return a.dir end
    return string.lower(a.name) < string.lower(b.name)
  end)
  return out
end

function fs.chmod(path, mode)
  local n = FS.nodes[normalize(path)]
  if not n then return nil, "not found" end
  if FS.uid ~= 0 and n.uid ~= FS.uid then return nil, "permission denied" end
  n.mode = mode
  FS.dirty = true
  return true
end

function fs.chown(path, uid)
  if FS.uid ~= 0 then return nil, "need root" end
  local n = FS.nodes[normalize(path)]
  if not n then return nil, "not found" end
  n.uid = uid
  n.gid = uid
  FS.dirty = true
  return true
end

local function resolve(cwd, p)
  if p == nil or p == "" then return cwd end
  if string.sub(p, 1, 1) == "/" then return normalize(p) end
  return normalize(cwd .. "/" .. p)
end

fs.normalize = normalize
fs.parent = parentPath
fs.base = baseName
fs.join = joinPath
fs.resolve = resolve

local function rawRead(path)
  local old = FS.uid
  FS.uid = 0
  local d = fs.read(path)
  FS.uid = old
  return d
end

local function userRows()
  return parseColonFile(rawRead("/etc/passwd"))
end

local function userByName(name)
  local rows = userRows()
  for i = 1, #rows do
    local f = rows[i]
    if f[1] == name then
      return { name = f[1], uid = tonumber(f[3]) or 0, gid = tonumber(f[4]) or 0, home = f[6] or "/", shell = f[7] or "/bin/sh" }
    end
  end
  return nil
end

local function userNameByUid(uid)
  local rows = userRows()
  for i = 1, #rows do
    local f = rows[i]
    if tonumber(f[3]) == uid then return f[1] end
  end
  return nil
end

local function authCheck(name, pw)
  local u = userByName(name)
  if not u then return nil end
  local rows = parseColonFile(rawRead("/etc/shadow"))
  for i = 1, #rows do
    local f = rows[i]
    if f[1] == name then
      if f[2] == hashPw(pw) then return u end
      return nil
    end
  end
  return nil
end

local function setPassword(name, pw)
  local old = FS.uid
  FS.uid = 0
  local txt = fs.read("/etc/shadow") or ""
  local lines, found = {}, false
  for line in string.gmatch(txt .. "\n", "([^\r\n]*)\n") do
    local n = string.match(line, "^([^:]+):")
    if n == name then
      lines[#lines + 1] = name .. ":" .. hashPw(pw)
      found = true
    elseif line ~= "" then
      lines[#lines + 1] = line
    end
  end
  if not found then lines[#lines + 1] = name .. ":" .. hashPw(pw) end
  local ok, err = fs.write("/etc/shadow", table.concat(lines, "\n") .. "\n")
  FS.uid = old
  if ok then fsSave() end
  return ok, err
end

--//////// /proc and /dev virtual files ////////

procContent = function(path)
  if path == "/proc/version" then
    return "Lunix version " .. K.version .. " (builder@nspire) #1 " .. _VERSION .. "\n"
  elseif path == "/proc/uptime" then
    local s = uptimeMs() / 1000
    return string.format("%.2f %.2f\n", s, s)
  elseif path == "/proc/cpuinfo" then
    return table.concat({
      "processor\t: 0",
      "model name\t: TI-Nspire CX (ARM)",
      "BogoMIPS\t: 42.00",
      "Features\t: lua ramdisk gui lcd",
      "",
    }, "\n")
  elseif path == "/proc/meminfo" then
    local kb = floor(luaMemKB())
    local total = 65536
    local freek = total - kb
    if freek < 0 then freek = 0 end
    return table.concat({
      "MemTotal:       " .. total .. " kB",
      "MemFree:        " .. floor(freek) .. " kB",
      "MemUsed:        " .. kb .. " kB",
      "RamDiskTotal:   65536 kB",
      "RamDiskUsed:    " .. floor(FS.used / 1024) .. " kB",
      "",
    }, "\n")
  elseif path == "/proc/loadavg" then
    local n = 0
    for _ in pairs(K.procs) do n = n + 1 end
    local u = uptimeMs() / 1000
    return string.format("%.2f %.2f %.2f 1/%d %d\n", 0.01 + (u % 3) * 0.01, 0.02, 0.00, n, 2)
  elseif path == "/proc/mounts" then
    return "ramfs / ramfs rw,size=65536k 0 0\nproc /proc proc rw 0 0\ndevtmpfs /dev devtmpfs rw 0 0\ntmpfs /tmp tmpfs rw 0 0\n"
  elseif path == "/proc/filesystems" then
    return "nodev\tproc\nnodev\tdevtmpfs\nnodev\ttmpfs\n\tramfs\n"
  end
  return nil
end

--//////// Persistence ////////
-- LFS2: "LFS2\n" then records without newlines except D records.
-- D: D<plen>:<path>:<mode>:<uid>\n
-- F: F<plen>:<path>:<dlen>:<mode>:<uid>:<data>

local function fsSerialize()
  local list = {}
  for p in pairs(FS.nodes) do list[#list + 1] = p end
  table.sort(list)
  local parts = { "LFS2\n" }
  for i = 1, #list do
    local p = list[i]
    local n = FS.nodes[p]
    if n.d then
      parts[#parts + 1] = "D" .. #p .. ":" .. p .. ":" .. floor(n.mode or M755) .. ":" .. floor(n.uid or 0) .. ":\n"
    else
      parts[#parts + 1] = "F" .. #p .. ":" .. p .. ":" .. #n.data .. ":" .. floor(n.mode or M644) .. ":" .. floor(n.uid or 0) .. ":" .. n.data
    end
  end
  return table.concat(parts)
end

local function fsDeserialize(s)
  if string.sub(s, 1, 5) ~= "LFS2\n" then return nil end
  local pos, total = 6, #s
  local nodes, used = {}, 0
  local function readNum()
    local c = string.find(s, ":", pos, true)
    if not c then return nil end
    local num = tonumber(string.sub(s, pos, c - 1))
    if not num then return nil end
    pos = c + 1
    return num
  end
  while pos <= total do
    local t = string.sub(s, pos, pos)
    pos = pos + 1
    local plen = readNum()
    if not plen then return nil end
    local path = string.sub(s, pos, pos + plen - 1)
    pos = pos + plen
    if string.sub(s, pos, pos) == ":" then pos = pos + 1 end
    if t == "D" then
      local mode = readNum()
      local uid = readNum()
      if not mode or not uid then return nil end
      if string.sub(s, pos, pos) == ":" then pos = pos + 1 end
      if string.sub(s, pos, pos) == "\n" then pos = pos + 1 end
      nodes[path] = { d = true, mode = mode, uid = uid, gid = uid }
    elseif t == "F" then
      local dlen = readNum()
      local mode = readNum()
      local uid = readNum()
      if not dlen or not mode or not uid then return nil end
      local data = string.sub(s, pos, pos + dlen - 1)
      pos = pos + dlen
      nodes[path] = { d = false, data = data, mode = mode, uid = uid, gid = uid }
      used = used + dlen
    else
      return nil
    end
  end
  return nodes, used
end

function fsSave()
  local blob = fsSerialize()
  local n = ceil(#blob / DISK_CHUNK)
  if n > MAX_CHUNKS then
    FS.saveMsg = "too big to save (max " .. sizeStr(MAX_CHUNKS * DISK_CHUNK) .. ")"
    return false, FS.saveMsg
  end
  local ok, err = pcall(function()
    local e = var.store("lnosc", tostring(n))
    if e ~= nil then error(tostring(e), 0) end
    for i = 1, n do
      local chunk = string.sub(blob, (i - 1) * DISK_CHUNK + 1, i * DISK_CHUNK)
      e = var.store("lnos" .. i, chunk)
      if e ~= nil then error(tostring(e), 0) end
    end
  end)
  if not ok then
    FS.saveMsg = "save failed: " .. tostring(err)
    return false, FS.saveMsg
  end
  FS.dirty = false
  FS.persisted = #blob
  FS.saveMsg = "saved " .. #blob .. " bytes"
  return true
end

function fsLoad()
  local ok, res = pcall(function()
    local count = tonumber(var.recall("lnosc"))
    if not count or count < 1 then return nil end
    local parts = {}
    for i = 1, count do
      local s = var.recall("lnos" .. i)
      if s == nil then return nil end
      parts[#parts + 1] = tostring(s)
    end
    return table.concat(parts)
  end)
  if not ok or not res then return false end
  local nodes, used = fsDeserialize(res)
  if not nodes then return false end
  FS.nodes = nodes
  FS.used = used
  FS.persisted = #res
  FS.dirty = false
  return true
end

local fsFormat -- assigned after the shell command table exists

--//////// Expression evaluator (Calculator) ////////

local CALC_FUNCS = {
  sqrt = math.sqrt, sin = math.sin, cos = math.cos, tan = math.tan,
  asin = math.asin, acos = math.acos, atan = math.atan, exp = math.exp,
  ln = math.log, log = function(v) return math.log(v) / math.log(10) end,
  abs = math.abs, floor = math.floor, ceil = math.ceil,
  round = function(v) return floor(v + 0.5) end,
}

local function evalExpr(src, ans)
  local pos = 1
  local function skip()
    while true do
      local c = string.sub(src, pos, pos)
      if c == " " or c == "\t" then pos = pos + 1 else break end
    end
  end
  local parseExpr, parseTerm, parseUnary, parsePower, parsePrimary
  parsePrimary = function()
    skip()
    local c = string.sub(src, pos, pos)
    if c == "(" then
      pos = pos + 1
      local v = parseExpr()
      skip()
      if string.sub(src, pos, pos) ~= ")" then error("missing )") end
      pos = pos + 1
      return v
    end
    local rest = string.sub(src, pos)
    local nm = string.match(rest, "^%d+%.?%d*") or string.match(rest, "^%.%d+")
    if nm and nm ~= "" then
      pos = pos + #nm
      return tonumber(nm)
    end
    local name = string.match(rest, "^[%a]+")
    if name then
      pos = pos + #name
      if name == "pi" then return math.pi end
      if name == "e" then return math.e end
      if name == "ans" then return ans or 0 end
      local fn = CALC_FUNCS[name]
      if not fn then error("unknown " .. name) end
      skip()
      if string.sub(src, pos, pos) ~= "(" then error("need ( )") end
      pos = pos + 1
      local v = parseExpr()
      skip()
      if string.sub(src, pos, pos) ~= ")" then error("missing )") end
      pos = pos + 1
      return fn(v)
    end
    error("bad input")
  end
  parsePower = function()
    local base = parsePrimary()
    skip()
    if string.sub(src, pos, pos) == "^" then
      pos = pos + 1
      return base ^ parseUnary()
    end
    return base
  end
  parseUnary = function()
    skip()
    local c = string.sub(src, pos, pos)
    if c == "-" then pos = pos + 1; return -parseUnary() end
    if c == "+" then pos = pos + 1; return parseUnary() end
    return parsePower()
  end
  parseTerm = function()
    local v = parseUnary()
    while true do
      skip()
      local c = string.sub(src, pos, pos)
      if c == "*" then pos = pos + 1; v = v * parseUnary()
      elseif c == "/" then pos = pos + 1; v = v / parseUnary()
      elseif c == "%" then pos = pos + 1; v = v % parseUnary()
      else break end
    end
    return v
  end
  parseExpr = function()
    local v = parseTerm()
    while true do
      skip()
      local c = string.sub(src, pos, pos)
      if c == "+" then pos = pos + 1; v = v + parseTerm()
      elseif c == "-" then pos = pos + 1; v = v - parseTerm()
      else break end
    end
    return v
  end
  local v = parseExpr()
  skip()
  if pos <= #src then error("unexpected " .. string.sub(src, pos, pos)) end
  return v
end

--//////// App registry ////////

local appList, appById = {}, {}
local pushLines -- forward, set by the Terminal app
local SH -- forward, set by the shell
local modeStr -- forward, set by the shell

local function defApp(t)
  appList[#appList + 1] = t
  appById[t.id] = t
end

--//////// Shell core ////////

do
SH = { cmds = {}, order = {}, installed = {} }

local ERRMAP = {
  ["permission denied"] = "Permission denied",
  ["not found"] = "No such file or directory",
  ["no parent folder"] = "No such file or directory",
  ["target exists"] = "File exists",
  ["already exists"] = "File exists",
  ["is a folder"] = "Is a directory",
  ["folder not empty"] = "Directory not empty",
  ["out of memory"] = "No space left on device",
  ["bad name"] = "Invalid argument",
  ["read-only"] = "Read-only file system",
  ["busy"] = "Device or resource busy",
  ["cannot write to /"] = "Is a directory",
  ["cannot remove /"] = "Device or resource busy",
  ["cannot copy /"] = "Device or resource busy",
  ["cannot move /"] = "Device or resource busy",
  ["cannot copy into itself"] = "Invalid argument",
  ["cannot move into itself"] = "Invalid argument",
  ["need root"] = "Operation not permitted",
}

local function fsErr(e) return ERRMAP[e or ""] or tostring(e or "error") end

local function defcmd(name, desc, usage, fn, pkg)
  SH.cmds[name] = { name = name, desc = desc, usage = usage, fn = fn, pkg = pkg }
  SH.order[#SH.order + 1] = name
end

local function expandLine(line, env)
  line = string.gsub(line, "%$%?", env.__status or "0")
  line = string.gsub(line, "%${([%a_][%w_]*)}", function(k) return env[k] or "" end)
  line = string.gsub(line, "%$([%a_][%w_]*)", function(k) return env[k] or "" end)
  return line
end

local function splitTop(s, sep)
  local parts, buf, q = {}, {}, nil
  for i = 1, #s do
    local ch = string.sub(s, i, i)
    if q then
      buf[#buf + 1] = ch
      if ch == q then q = nil end
    elseif ch == '"' or ch == "'" then
      q = ch
      buf[#buf + 1] = ch
    elseif ch == sep then
      parts[#parts + 1] = table.concat(buf)
      buf = {}
    else
      buf[#buf + 1] = ch
    end
  end
  parts[#parts + 1] = table.concat(buf)
  return parts
end

local function tokenize(s)
  local toks, buf, i, n = {}, nil, 1, #s
  local function push()
    if buf ~= nil then toks[#toks + 1] = buf; buf = nil end
  end
  while i <= n do
    local ch = string.sub(s, i, i)
    if ch == " " or ch == "\t" then
      push(); i = i + 1
    elseif ch == '"' or ch == "'" then
      local q = ch; i = i + 1
      local b = {}
      while i <= n and string.sub(s, i, i) ~= q do
        b[#b + 1] = string.sub(s, i, i); i = i + 1
      end
      i = i + 1
      buf = (buf or "") .. table.concat(b)
    elseif ch == ">" then
      push()
      if string.sub(s, i + 1, i + 1) == ">" then toks[#toks + 1] = ">>"; i = i + 2
      else toks[#toks + 1] = ">"; i = i + 1 end
    elseif ch == "<" then
      push(); toks[#toks + 1] = "<"; i = i + 1
    else
      local j = i
      while j <= n do
        local c = string.sub(s, j, j)
        if c == " " or c == "\t" or c == ">" or c == "<" or c == '"' or c == "'" then break end
        j = j + 1
      end
      buf = (buf or "") .. string.sub(s, i, j - 1)
      i = j
    end
  end
  push()
  return toks
end

local function runCmdTokens(toks, stdin, ctx)
  if #toks == 0 then return "" end
  local name = toks[1]
  local args = {}
  for i = 2, #toks do args[#args + 1] = toks[i] end
  if name == "ll" then
    name = "ls"
    table.insert(args, 1, "-l")
  end
  local def = SH.cmds[name]
  if not def or (def.pkg and not SH.installed[name]) then
    ctx.status = "127"
    return name .. ": command not found\n"
  end
  ctx.status = "0"
  local out, sig = def.fn(args, stdin, ctx)
  if FS.dirty then fsSave() end
  return out or "", sig
end

local function runSegment(seg, stdin, ctx)
  local toks = tokenize(seg)
  local ctoks, inFile, outFile, append, bad = {}, nil, nil, false, false
  local i = 1
  while i <= #toks do
    local t = toks[i]
    if t == ">" or t == ">>" then
      if toks[i + 1] == nil then bad = true break end
      outFile = toks[i + 1]; append = (t == ">>"); i = i + 2
    elseif t == "<" then
      if toks[i + 1] == nil then bad = true break end
      inFile = toks[i + 1]; i = i + 2
    else
      ctoks[#ctoks + 1] = t; i = i + 1
    end
  end
  if bad then return "sh: syntax error: missing redirection target\n" end
  if #ctoks == 0 then return "" end
  if inFile then
    local d, err = fs.read(resolve(ctx.cwd, inFile))
    if d == nil then return "sh: " .. inFile .. ": " .. fsErr(err) .. "\n" end
    stdin = d
  end
  local out, sig = runCmdTokens(ctoks, stdin or "", ctx)
  if sig then return out, sig end
  if outFile then
    local p = resolve(ctx.cwd, outFile)
    local ok, err
    if append then ok, err = fs.append(p, out) else ok, err = fs.write(p, out) end
    if not ok then return "sh: " .. outFile .. ": " .. fsErr(err) .. "\n" end
    return ""
  end
  return out
end

local function runLine(st, raw)
  local line = trim(raw)
  if line == "" or string.sub(line, 1, 1) == "#" then return end
  line = expandLine(line, st.env)
  local cmds = splitTop(line, ";")
  for ci = 1, #cmds do
    local cl = trim(cmds[ci])
    if cl ~= "" then
      local segs = splitTop(cl, "|")
      local input = ""
      for si = 1, #segs do
        local out, sig = runSegment(segs[si], input, st)
        if sig then return sig end
        input = out or ""
      end
      if trim(input) ~= "" then pushLines(st, input) end
    end
  end
  return nil
end

local function outOrEmpty(res)
  if #res == 0 then return "" end
  return table.concat(res, "\n") .. "\n"
end

local function ownerOf(uid)
  return userNameByUid(uid or 0) or tostring(uid or 0)
end

modeStr = function(n)
  local m = n.mode or M644
  local s = n.d and "d" or "-"
  local bits = { 4, 2, 1 }
  local letters = { "r", "w", "x" }
  for shift = 6, 0, -3 do
    local triad = floor(m / (2 ^ (shift))) % 8
    for k = 1, 3 do
      if floor(triad / bits[k]) % 2 == 1 then s = s .. letters[k] else s = s .. "-" end
    end
  end
  return s
end

local function lsLong(name, node, size)
  return string.format("%s %-7s %6d %s", modeStr(node), ownerOf(node.uid), floor(size or 0), name)
end

defcmd("help", "show this help or one command", "help [cmd]", function(args, stdin, ctx)
  if args[1] then
    local d = SH.cmds[args[1]]
    if not d then return "help: no such command: " .. args[1] .. "\n" end
    return d.usage .. "\n  " .. d.desc .. "\n"
  end
  local names = {}
  for i = 1, #SH.order do
    local n = SH.order[i]
    local d = SH.cmds[n]
    if not d.pkg or SH.installed[n] then names[#names + 1] = n end
  end
  return table.concat(names, " ") .. "\nuse 'help <cmd>' for details\n"
end)

defcmd("ls", "list directory contents", "ls [-l] [-a] [path...]", function(args, stdin, ctx)
  local flags, paths = {}, {}
  for i = 1, #args do
    local a = args[i]
    if string.sub(a, 1, 1) == "-" and #a > 1 then
      for j = 2, #a do flags[string.sub(a, j, j)] = true end
    else
      paths[#paths + 1] = a
    end
  end
  if #paths == 0 then paths[1] = "." end
  local res = {}
  local multi = #paths > 1
  for pi = 1, #paths do
    local p = paths[pi]
    local full = resolve(ctx.cwd, p)
    local node = FS.nodes[full]
    if not node then
      res[#res + 1] = "ls: cannot access '" .. p .. "': No such file or directory"
    elseif not node.d then
      if flags.l then res[#res + 1] = lsLong(p, node, #node.data) else res[#res + 1] = p end
    else
      local list, err = fs.children(full)
      if err then
        res[#res + 1] = "ls: cannot open '" .. p .. "': " .. fsErr(err)
      else
        if multi then res[#res + 1] = p .. ":" end
        if flags.l then
          if flags.a then
            res[#res + 1] = lsLong(".", node, 0)
            res[#res + 1] = lsLong("..", node, 0)
          end
          for k = 1, #list do
            local e = list[k]
            res[#res + 1] = lsLong(e.name, { d = e.dir, mode = e.mode, uid = e.uid }, e.size)
          end
        else
          local names = {}
          if flags.a then names[#names + 1] = "."; names[#names + 1] = ".." end
          for k = 1, #list do
            local e = list[k]
            names[#names + 1] = e.dir and (e.name .. "/") or e.name
          end
          if #names > 0 then res[#res + 1] = table.concat(names, "  ") end
        end
      end
    end
  end
  return outOrEmpty(res)
end)

defcmd("cd", "change directory", "cd [dir]", function(args, stdin, ctx)
  local target = args[1]
  if target == nil or target == "" then target = ctx.env.HOME or "/" end
  if target == "-" then target = ctx.env.OLDPWD or ctx.cwd end
  local full = resolve(ctx.cwd, target)
  local n = FS.nodes[full]
  if not n then return "cd: " .. target .. ": No such file or directory\n" end
  if not n.d then return "cd: " .. target .. ": Not a directory\n" end
  if not (permOK(n, 4) and permOK(n, 1)) then return "cd: " .. target .. ": Permission denied\n" end
  ctx.env.OLDPWD = ctx.cwd
  ctx.cwd = full
  ctx.env.PWD = full
  return ""
end)

defcmd("pwd", "print working directory", "pwd", function(args, stdin, ctx)
  return ctx.cwd .. "\n"
end)

defcmd("cat", "print file contents", "cat [file...]", function(args, stdin, ctx)
  if #args == 0 then return stdin or "" end
  local res = {}
  for i = 1, #args do
    local p = args[i]
    local d, err = fs.read(resolve(ctx.cwd, p))
    if d == nil then res[#res + 1] = "cat: " .. p .. ": " .. fsErr(err) else res[#res + 1] = d end
  end
  local s = table.concat(res)
  if s ~= "" and string.sub(s, -1) ~= "\n" then s = s .. "\n" end
  return s
end)

defcmd("echo", "print text", "echo [-n] [text...]", function(args, stdin, ctx)
  local nl = "\n"
  local first = 1
  if args[1] == "-n" then nl = ""; first = 2 end
  local parts = {}
  for i = first, #args do parts[#parts + 1] = args[i] end
  return table.concat(parts, " ") .. nl
end)

defcmd("grep", "search lines for text", "grep [-i] [-v] [-n] [-c] PAT [file...]", function(args, stdin, ctx)
  local icase, inv, showN, count = false, false, false, false
  local pat, files = nil, {}
  for i = 1, #args do
    local a = args[i]
    if pat == nil and string.sub(a, 1, 1) == "-" and #a > 1 then
      for j = 2, #a do
        local c = string.sub(a, j, j)
        if c == "i" then icase = true elseif c == "v" then inv = true elseif c == "n" then showN = true elseif c == "c" then count = true end
      end
    elseif pat == nil then
      pat = a
    else
      files[#files + 1] = a
    end
  end
  if pat == nil then return "grep: need a pattern\n" end
  local needle = pat
  if icase then needle = string.lower(needle) end
  local sources = {}
  if #files == 0 then
    sources[1] = { data = stdin or "" }
  else
    for i = 1, #files do
      local d, err = fs.read(resolve(ctx.cwd, files[i]))
      if d == nil then sources[#sources + 1] = { name = files[i], err = err }
      else sources[#sources + 1] = { name = files[i], data = d } end
    end
  end
  local multi = #sources > 1
  local res = {}
  for si = 1, #sources do
    local sc = sources[si]
    if sc.err then
      res[#res + 1] = "grep: " .. sc.name .. ": " .. fsErr(sc.err)
    else
      local lines = splitLines(sc.data)
      local found = 0
      for ln = 1, #lines do
        local hay = lines[ln]
        if icase then hay = string.lower(hay) end
        local hit = string.find(hay, needle, 1, true) ~= nil
        if inv then hit = not hit end
        if hit then
          found = found + 1
          if not count then
            local pre = ""
            if multi then pre = sc.name .. ":" end
            if showN then pre = pre .. ln .. ":" end
            res[#res + 1] = pre .. lines[ln]
          end
        end
      end
      if count then
        if multi then res[#res + 1] = sc.name .. ":" .. found else res[#res + 1] = tostring(found) end
      end
    end
  end
  return outOrEmpty(res)
end)

defcmd("wc", "count lines, words, bytes", "wc [-l|-w|-c] [file...]", function(args, stdin, ctx)
  local want = nil
  local files = {}
  for i = 1, #args do
    local a = args[i]
    if string.sub(a, 1, 1) == "-" and #a > 1 and #files == 0 then
      want = string.sub(a, 2, 2)
    else files[#files + 1] = a end
  end
  local function counts(data)
    local lines = 0
    for _ in string.gmatch(data, "\n") do lines = lines + 1 end
    if #data > 0 and string.sub(data, -1) ~= "\n" then lines = lines + 1 end
    local words = 0
    for _ in string.gmatch(data, "%S+") do words = words + 1 end
    return lines, words, #data
  end
  local res = {}
  local function one(data, name)
    local l, w, c = counts(data)
    local s
    if want == "l" then s = string.format("%5d", l)
    elseif want == "w" then s = string.format("%5d", w)
    elseif want == "c" then s = string.format("%6d", c)
    else s = string.format("%5d %5d %6d", l, w, c) end
    if name then s = s .. " " .. name end
    res[#res + 1] = s
  end
  if #files == 0 then one(stdin or "") end
  for i = 1, #files do
    local d, err = fs.read(resolve(ctx.cwd, files[i]))
    if d == nil then res[#res + 1] = "wc: " .. files[i] .. ": " .. fsErr(err) else one(d, files[i]) end
  end
  return outOrEmpty(res)
end)

defcmd("sort", "sort lines of text", "sort [-r] [-n] [file]", function(args, stdin, ctx)
  local rev, num, file = false, false, nil
  for i = 1, #args do
    local a = args[i]
    if string.sub(a, 1, 1) == "-" and #a > 1 then
      if string.find(a, "r", 1, true) then rev = true end
      if string.find(a, "n", 1, true) then num = true end
    else file = a end
  end
  local d, err = stdin or "", nil
  if file then d, err = fs.read(resolve(ctx.cwd, file)) end
  if d == nil then return "sort: " .. file .. ": " .. fsErr(err) .. "\n" end
  local lines = splitLines(d)
  local function cmp(a, b)
    if num then
      local na = tonumber(string.match(a, "^%s*%-?%d+%.?%d*") or "")
      local nb = tonumber(string.match(b, "^%s*%-?%d+%.?%d*") or "")
      if na and nb and na ~= nb then return na < nb end
    end
    return a < b
  end
  table.sort(lines, function(a, b) if rev then return cmp(b, a) else return cmp(a, b) end end)
  return outOrEmpty(lines)
end)

defcmd("uniq", "remove repeated lines", "uniq [-c] [file]", function(args, stdin, ctx)
  local count, file = false, nil
  for i = 1, #args do
    if args[i] == "-c" then count = true else file = args[i] end
  end
  local d, err = stdin or "", nil
  if file then d, err = fs.read(resolve(ctx.cwd, file)) end
  if d == nil then return "uniq: " .. file .. ": " .. fsErr(err) .. "\n" end
  local lines = splitLines(d)
  local res = {}
  local last, n = nil, 0
  local function flush()
    if last ~= nil then
      if count then res[#res + 1] = string.format("%7d %s", n, last) else res[#res + 1] = last end
    end
  end
  for i = 1, #lines do
    if lines[i] == last then n = n + 1
    else flush(); last = lines[i]; n = 1 end
  end
  flush()
  return outOrEmpty(res)
end)

local function headTail(isHead, args, stdin, ctx)
  local n, file = 10, nil
  local i = 1
  if args[1] == "-n" and args[2] then n = tonumber(args[2]) or 10; i = 3 end
  file = args[i]
  local d, err = stdin or "", nil
  if file then d, err = fs.read(resolve(ctx.cwd, file)) end
  local name = isHead and "head" or "tail"
  if d == nil then return name .. ": " .. file .. ": " .. fsErr(err) .. "\n" end
  local lines = splitLines(d)
  local res = {}
  if isHead then
    for k = 1, math.min(n, #lines) do res[#res + 1] = lines[k] end
  else
    for k = math.max(1, #lines - n + 1), #lines do res[#res + 1] = lines[k] end
  end
  return outOrEmpty(res)
end

defcmd("head", "first lines of a file", "head [-n N] [file]", function(a, s, c) return headTail(true, a, s, c) end)
defcmd("tail", "last lines of a file", "tail [-n N] [file]", function(a, s, c) return headTail(false, a, s, c) end)

defcmd("touch", "create empty files", "touch file...", function(args, stdin, ctx)
  if #args == 0 then return "touch: missing operand\n" end
  local res = {}
  for i = 1, #args do
    local p = args[i]
    local full = resolve(ctx.cwd, p)
    if not FS.nodes[full] then
      local ok, err = fs.write(full, "")
      if not ok then res[#res + 1] = "touch: cannot touch '" .. p .. "': " .. fsErr(err) end
    end
  end
  return outOrEmpty(res)
end)

defcmd("mkdir", "make directories", "mkdir [-p] dir...", function(args, stdin, ctx)
  local parents, dirs = false, {}
  for i = 1, #args do
    if args[i] == "-p" then parents = true else dirs[#dirs + 1] = args[i] end
  end
  if #dirs == 0 then return "mkdir: missing operand\n" end
  local res = {}
  for i = 1, #dirs do
    local d = dirs[i]
    local full = resolve(ctx.cwd, d)
    if parents then
      local acc = ""
      for seg in string.gmatch(full, "[^/]+") do
        acc = acc .. "/" .. seg
        if not FS.nodes[acc] then
          local ok, err = fs.mkdir(acc)
          if not ok then res[#res + 1] = "mkdir: cannot create directory '" .. d .. "': " .. fsErr(err) break end
        end
      end
    else
      local ok, err = fs.mkdir(full)
      if not ok then res[#res + 1] = "mkdir: cannot create directory '" .. d .. "': " .. fsErr(err) end
    end
  end
  return outOrEmpty(res)
end)

defcmd("rmdir", "remove empty directories", "rmdir dir...", function(args, stdin, ctx)
  if #args == 0 then return "rmdir: missing operand\n" end
  local res = {}
  for i = 1, #args do
    local p = args[i]
    local full = resolve(ctx.cwd, p)
    local n = FS.nodes[full]
    if not n then res[#res + 1] = "rmdir: failed to remove '" .. p .. "': No such file or directory"
    elseif not n.d then res[#res + 1] = "rmdir: failed to remove '" .. p .. "': Not a directory"
    else
      local ok, err = fs.remove(full, false)
      if not ok then res[#res + 1] = "rmdir: failed to remove '" .. p .. "': " .. fsErr(err) end
    end
  end
  return outOrEmpty(res)
end)

defcmd("rm", "remove files or folders", "rm [-r] [-f] path...", function(args, stdin, ctx)
  local rec, force, paths = false, false, {}
  for i = 1, #args do
    local a = args[i]
    if string.sub(a, 1, 1) == "-" and #a > 1 then
      if string.find(a, "r", 1, true) or string.find(a, "R", 1, true) then rec = true end
      if string.find(a, "f", 1, true) then force = true end
    else paths[#paths + 1] = a end
  end
  if #paths == 0 then return "rm: missing operand\n" end
  local res = {}
  for i = 1, #paths do
    local p = paths[i]
    local full = resolve(ctx.cwd, p)
    if not FS.nodes[full] then
      if not force then res[#res + 1] = "rm: cannot remove '" .. p .. "': No such file or directory" end
    else
      local ok, err = fs.remove(full, rec)
      if not ok then res[#res + 1] = "rm: cannot remove '" .. p .. "': " .. fsErr(err) end
    end
  end
  return outOrEmpty(res)
end)

defcmd("cp", "copy files or folders", "cp [-r] src dst", function(args, stdin, ctx)
  local rec, rest = false, {}
  for i = 1, #args do
    local a = args[i]
    if #rest == 0 and string.sub(a, 1, 1) == "-" and #a > 1 then
      if string.find(a, "r", 1, true) then rec = true end
    else rest[#rest + 1] = a end
  end
  if #rest < 2 then return "cp: missing operand\n" end
  local sfull = resolve(ctx.cwd, rest[1])
  local dfull = resolve(ctx.cwd, rest[2])
  local dn = FS.nodes[dfull]
  if dn and dn.d then dfull = joinPath(dfull, baseName(sfull)) end
  local ok, err = fs.copy(sfull, dfull, rec)
  if not ok then return "cp: cannot copy '" .. rest[1] .. "' to '" .. rest[2] .. "': " .. fsErr(err) .. "\n" end
  return ""
end)

defcmd("mv", "move or rename", "mv src dst", function(args, stdin, ctx)
  local rest = {}
  for i = 1, #args do
    local a = args[i]
    if #rest == 0 and string.sub(a, 1, 1) == "-" and #a > 1 then
    else rest[#rest + 1] = a end
  end
  if #rest < 2 then return "mv: missing operand\n" end
  local sfull = resolve(ctx.cwd, rest[1])
  local dfull = resolve(ctx.cwd, rest[2])
  local dn = FS.nodes[dfull]
  if dn and dn.d then dfull = joinPath(dfull, baseName(sfull)) end
  local ok, err = fs.rename(sfull, dfull)
  if not ok then return "mv: cannot move '" .. rest[1] .. "' to '" .. rest[2] .. "': " .. fsErr(err) .. "\n" end
  return ""
end)

defcmd("chmod", "change permissions (e.g. 755)", "chmod MODE path...", function(args, stdin, ctx)
  if #args < 2 then return "chmod: usage: chmod MODE path...\n" end
  local mode = tonumber(args[1], 8)
  if not mode then return "chmod: invalid mode: '" .. args[1] .. "'\n" end
  local res = {}
  for i = 2, #args do
    local ok, err = fs.chmod(resolve(ctx.cwd, args[i]), mode)
    if not ok then res[#res + 1] = "chmod: cannot access '" .. args[i] .. "': " .. fsErr(err) end
  end
  return outOrEmpty(res)
end)

defcmd("chown", "change owner (root only)", "chown USER path...", function(args, stdin, ctx)
  if #args < 2 then return "chown: usage: chown USER path...\n" end
  local u = userByName(args[1])
  if not u then return "chown: unknown user: " .. args[1] .. "\n" end
  local res = {}
  for i = 2, #args do
    local ok, err = fs.chown(resolve(ctx.cwd, args[i]), u.uid)
    if not ok then res[#res + 1] = "chown: changing ownership of '" .. args[i] .. "': " .. fsErr(err) end
  end
  return outOrEmpty(res)
end)

defcmd("find", "find files by name", "find [path] [-name PAT]", function(args, stdin, ctx)
  local start, pat = ".", nil
  if args[1] and args[1] ~= "-name" then start = args[1] end
  for i = 1, #args do
    if args[i] == "-name" and args[i + 1] then pat = args[i + 1] end
  end
  local root = resolve(ctx.cwd, start)
  if not FS.nodes[root] then return "find: '" .. start .. "': No such file or directory\n" end
  local gp = nil
  if pat then
    gp = string.gsub(pat, "[%^%$%(%)%%%.%[%]%*%+%-%?]", function(c)
      if c == "*" then return ".*" elseif c == "?" then return "." else return "%" .. c end
    end)
    gp = "^" .. gp .. "$"
  end
  local res = {}
  local function walk(p, depth)
    if depth > 10 then return end
    if not pat or (gp and string.match(baseName(p), gp)) then res[#res + 1] = p end
    local n = FS.nodes[p]
    if n and n.d then
      local list = fs.children(p)
      for k = 1, #list do walk(list[k].path, depth + 1) end
    end
  end
  walk(root, 0)
  return outOrEmpty(res)
end)

defcmd("tree", "show folder tree", "tree [dir]", function(args, stdin, ctx)
  local dir = resolve(ctx.cwd, args[1] or ".")
  local n = FS.nodes[dir]
  if not n or not n.d then return "tree: '" .. (args[1] or ".") .. "': Not a directory\n" end
  local res = { dir }
  local nd, nf = 0, 0
  local function walk(p, depth, prefix)
    if depth > 6 then return end
    local list = fs.children(p)
    for i = 1, #list do
      local e = list[i]
      res[#res + 1] = prefix .. (e.dir and "+-- " or "|-- ") .. e.name .. (e.dir and "/" or "")
      if e.dir then
        nd = nd + 1
        walk(e.path, depth + 1, prefix .. (e.dir and "|   " or "    "))
      else nf = nf + 1 end
    end
  end
  walk(dir, 1, "")
  res[#res + 1] = string.format("%d directories, %d files", nd, nf)
  return outOrEmpty(res)
end)

defcmd("stat", "show file details", "stat path", function(args, stdin, ctx)
  if not args[1] then return "stat: missing operand\n" end
  local full = resolve(ctx.cwd, args[1])
  local n = FS.nodes[full]
  if not n then return "stat: cannot stat '" .. args[1] .. "': No such file or directory\n" end
  local u = ownerOf(n.uid)
  return table.concat({
    "  File: " .. full,
    "  Size: " .. (n.d and 0 or #n.data) .. "   Type: " .. (n.d and "directory" or "regular file"),
    "  Mode: " .. modeStr(n) .. "  Owner: " .. u .. "(" .. floor(n.uid or 0) .. ")",
  }, "\n") .. "\n"
end)

defcmd("df", "show disk space", "df", function(args, stdin, ctx)
  local used = FS.used
  local avail = FS.limit - used
  local pct = floor(used * 100 / FS.limit)
  return table.concat({
    "Filesystem    Size   Used  Avail Use% Mounted on",
    string.format("ramfs       %5s %6s %6s %3d%% /", sizeStr(FS.limit), sizeStr(used), sizeStr(avail), pct),
    "proc             0      0      0    - /proc",
    "devtmpfs         0      0      0    - /dev",
  }, "\n") .. "\n"
end)

defcmd("du", "show folder size", "du [path]", function(args, stdin, ctx)
  local p = args[1] or "."
  local full = resolve(ctx.cwd, p)
  local n = FS.nodes[full]
  if not n then return "du: cannot access '" .. p .. "': No such file or directory\n" end
  local total = 0
  local prefix = full .. "/"
  if not n.d then total = #n.data
  else
    for q, nn in pairs(FS.nodes) do
      if string.sub(q, 1, #prefix) == prefix and not nn.d then total = total + #nn.data end
    end
  end
  return string.format("%6d  %s\n", floor(total), full)
end)

defcmd("free", "show memory use", "free", function(args, stdin, ctx)
  local kb = floor(luaMemKB())
  local freek = 65536 - kb
  if freek < 0 then freek = 0 end
  return table.concat({
    "        total    used    free",
    string.format("Mem:    %5dK  %4dK  %5dK", 65536, kb, freek),
    "Swap:        0K     0K     0K",
    string.format("Disk:   %6s  %5s  %6s", sizeStr(FS.limit), sizeStr(FS.used), sizeStr(FS.limit - FS.used)),
  }, "\n") .. "\n"
end)

defcmd("mount", "show mounted filesystems", "mount", function(args, stdin, ctx)
  return table.concat({
    "ramfs on / type ramfs (rw,size=64m)",
    "proc on /proc type proc (rw)",
    "devtmpfs on /dev type devtmpfs (rw)",
    "tmpfs on /tmp type tmpfs (rw)",
  }, "\n") .. "\n"
end)

defcmd("ps", "list processes", "ps", function(args, stdin, ctx)
  local res = { "  PID USER     STAT   RSS COMMAND" }
  local pids = {}
  for pid in pairs(K.procs) do pids[#pids + 1] = pid end
  table.sort(pids)
  for i = 1, #pids do
    local p = K.procs[pids[i]]
    res[#res + 1] = string.format("%5d %-8s %-4s %5d %s", floor(p.pid), string.sub(p.user, 1, 8), "S", floor(900 + p.pid * 37), p.cmd)
  end
  return outOrEmpty(res)
end)

defcmd("kill", "stop a process", "kill [-9] PID", function(args, stdin, ctx)
  local pid = tonumber(args[#args] or "")
  if not pid then return "kill: usage: kill PID\n" end
  pid = floor(pid)
  local p = K.procs[pid]
  if not p then return "kill: (" .. pid .. ") - No such process\n" end
  if pid == 1 then return "kill: (1) - Operation not permitted\n" end
  if ctx.uid ~= 0 and p.uid ~= ctx.uid then return "kill: (" .. pid .. ") - Operation not permitted\n" end
  if p.pid == ctx.pid then return "Terminated\n", { action = "close" } end
  if K.onKill then K.onKill(p) end
  K.procs[pid] = nil
  return ""
end)

defcmd("whoami", "print your user name", "whoami", function(args, stdin, ctx)
  return ctx.user .. "\n"
end)

defcmd("id", "print user and group ids", "id", function(args, stdin, ctx)
  local u = ctx.user
  return string.format("uid=%d(%s) gid=%d(%s)\n", floor(ctx.uid), u, floor(ctx.uid), u)
end)

defcmd("who", "list logged in users", "who", function(args, stdin, ctx)
  local res = {}
  if K.session and K.procs[K.session.pid] then
    res[#res + 1] = string.format("%-8s %-8s %-7s up %s", K.session.user, "lde", "tty1", fmtClock(uptimeSec()))
  end
  local pids = {}
  for pid in pairs(K.procs) do pids[#pids + 1] = pid end
  table.sort(pids)
  for i = 1, #pids do
    local p = K.procs[pids[i]]
    if p.tty and p.tty ~= "tty1" then
      res[#res + 1] = string.format("%-8s %-8s %-7s up %s", p.user, p.name, p.tty, fmtClock(uptimeSec()))
    end
  end
  return outOrEmpty(res)
end)

defcmd("su", "switch user (default root)", "su [user]", function(args, stdin, ctx)
  local target = args[1] or "root"
  local u = userByName(target)
  if not u then return "su: unknown user: " .. target .. "\n" end
  local function switchTo()
    ctx.user = u.name
    ctx.uid = u.uid
    ctx.cwd = u.home
    ctx.env.USER = u.name
    ctx.env.LOGNAME = u.name
    ctx.env.HOME = u.home
    ctx.env.PWD = u.home
    if ctx.proc then
      ctx.proc.user = u.name
      ctx.proc.uid = u.uid
    end
  end
  if u.uid == ctx.uid then return "" end
  if ctx.uid == 0 then switchTo(); return "" end
  ctx.ask = {
    label = "Password: ", hidden = true,
    fn = function(text)
      if authCheck(u.name, text) then
        switchTo()
        pushLines(ctx, "su: switched to " .. u.name .. " (" .. u.home .. ")")
      else
        pushLines(ctx, "su: Authentication failure")
      end
    end,
  }
  return ""
end)

defcmd("passwd", "change a password", "passwd [user]", function(args, stdin, ctx)
  local target = args[1] or ctx.user
  if target ~= ctx.user and ctx.uid ~= 0 then
    return "passwd: you may not change the password of " .. target .. "\n"
  end
  local u = userByName(target)
  if not u then return "passwd: unknown user " .. target .. "\n" end
  local function askNew()
    ctx.ask = {
      label = "New password: ", hidden = true,
      fn = function(t1)
        if #t1 < 1 then pushLines(ctx, "passwd: password unchanged") return end
        ctx.ask = {
          label = "Retype new password: ", hidden = true,
          fn = function(t2)
            if t1 ~= t2 then pushLines(ctx, "passwd: passwords do not match") return end
            local ok, err = setPassword(target, t1)
            if ok then pushLines(ctx, "passwd: password updated successfully")
            else pushLines(ctx, "passwd: " .. fsErr(err)) end
          end,
        }
      end,
    }
  end
  if ctx.uid == 0 then askNew() return "" end
  ctx.ask = {
    label = "Current password: ", hidden = true,
    fn = function(t0)
      if authCheck(target, t0) then askNew()
      else pushLines(ctx, "passwd: Authentication failure") end
    end,
  }
  return ""
end)

defcmd("adduser", "add a user account (root)", "adduser NAME", function(args, stdin, ctx)
  if ctx.uid ~= 0 then return "adduser: you must be root (try 'su root')\n" end
  local name = args[1]
  if not name then return "adduser: usage: adduser NAME\n" end
  if #name > 16 or not string.match(name, "^[a-z][a-z0-9_%-]*$") then
    return "adduser: invalid name (use lowercase letters, digits, _ and -)\n"
  end
  if userByName(name) then return "adduser: user '" .. name .. "' already exists\n" end
  local rows = userRows()
  local uid = 1000
  for i = 1, #rows do
    local v = tonumber(rows[i][3]) or 0
    if v >= uid then uid = v + 1 end
  end
  if uid < 1001 then uid = 1001 end
  local home = "/home/" .. name
  local function create(pw)
    local old = FS.uid
    FS.uid = 0
    local function append(path, line)
      local txt = fs.read(path) or ""
      if txt ~= "" and string.sub(txt, -1) ~= "\n" then txt = txt .. "\n" end
      return fs.write(path, txt .. line .. "\n")
    end
    local ok, err = append("/etc/passwd", name .. ":x:" .. uid .. ":" .. uid .. ":" .. name .. ":" .. home .. ":/bin/sh")
    if ok then ok, err = append("/etc/group", name .. ":x:" .. uid .. ":") end
    if ok and not FS.nodes[home] then
      local mok = fs.mkdir(home, M755)
      if mok then fs.chown(home, uid) end
    end
    FS.uid = old
    if not ok then return nil, err end
    setPassword(name, pw)
    return true
  end
  ctx.ask = {
    label = "New password for " .. name .. ": ", hidden = true,
    fn = function(t1)
      if #t1 < 1 then pushLines(ctx, "adduser: empty password, account not created") return end
      ctx.ask = {
        label = "Retype password: ", hidden = true,
        fn = function(t2)
          if t1 ~= t2 then pushLines(ctx, "adduser: passwords do not match") return end
          local ok, err = create(t1)
          if ok then
            klog("adduser: new user " .. name .. " uid " .. uid)
            pushLines(ctx, "adduser: user '" .. name .. "' added (uid " .. uid .. ")")
            pushLines(ctx, "adduser: home " .. home .. " created")
            pushLines(ctx, "adduser: change the password with 'passwd " .. name .. "'")
          else
            pushLines(ctx, "adduser: " .. fsErr(err))
          end
        end,
      }
    end,
  }
  return ""
end)

defcmd("deluser", "delete a user account (root)", "deluser NAME", function(args, stdin, ctx)
  if ctx.uid ~= 0 then return "deluser: you must be root (try 'su root')\n" end
  local name = args[1]
  if not name then return "deluser: usage: deluser NAME\n" end
  if name == "root" or name == "user" then return "deluser: cannot delete system account '" .. name .. "'\n" end
  if not userByName(name) then return "deluser: user '" .. name .. "' does not exist\n" end
  if K.session and K.session.user == name then return "deluser: user '" .. name .. "' is logged in\n" end
  local old = FS.uid
  FS.uid = 0
  for _, path in ipairs({ "/etc/passwd", "/etc/shadow", "/etc/group" }) do
    local txt = fs.read(path) or ""
    local out = {}
    for line in string.gmatch(txt .. "\n", "([^\r\n]*)\n") do
      if line ~= "" and string.match(line, "^([^:]+):") ~= name then out[#out + 1] = line end
    end
    fs.write(path, table.concat(out, "\n") .. (#out > 0 and "\n" or ""))
  end
  FS.uid = old
  fsSave()
  klog("deluser: removed user " .. name)
  return "deluser: user '" .. name .. "' removed (home " .. "/home/" .. name .. " kept)\n"
end)

defcmd("uname", "print system name", "uname [-a|-r|-s|-m|-n]", function(args, stdin, ctx)
  local f = args[1] or "-s"
  if f == "-a" then
    return "Lunix " .. K.hostname .. " " .. K.version .. " #1 TI-Nspire CX " .. _VERSION .. "\n"
  elseif f == "-r" then return K.version .. "\n"
  elseif f == "-n" then return K.hostname .. "\n"
  elseif f == "-m" then return "nspire\n"
  elseif f == "-o" then return "Lunix\n"
  end
  return "Lunix\n"
end)

defcmd("hostname", "show or set host name", "hostname [name]", function(args, stdin, ctx)
  if args[1] then
    if ctx.uid ~= 0 then return "hostname: you must be root\n" end
    if not string.match(args[1], "^[%w%-]+$") then return "hostname: invalid name\n" end
    K.hostname = args[1]
    local old = FS.uid
    FS.uid = 0
    fs.write("/etc/hostname", args[1] .. "\n")
    FS.uid = old
    fsSave()
    return ""
  end
  return K.hostname .. "\n"
end)

defcmd("uptime", "show time since boot", "uptime", function(args, stdin, ctx)
  return "up " .. fmtClock(uptimeSec()) .. ",  1 user,  load average: 0.01, 0.02, 0.00\n"
end)

defcmd("date", "show system time (uptime)", "date", function(args, stdin, ctx)
  return "up " .. fmtClock(uptimeSec()) .. "  (TI-Lua has no hardware clock)\n"
end)

defcmd("env", "show environment variables", "env", function(args, stdin, ctx)
  local keys = {}
  for k in pairs(ctx.env) do if string.sub(k, 1, 2) ~= "__" then keys[#keys + 1] = k end end
  table.sort(keys)
  local res = {}
  for i = 1, #keys do res[#res + 1] = keys[i] .. "=" .. tostring(ctx.env[keys[i]]) end
  return outOrEmpty(res)
end)

defcmd("export", "set an environment variable", "export NAME=value", function(args, stdin, ctx)
  if #args == 0 then
    local d = SH.cmds["env"]
    return d.fn({}, stdin, ctx)
  end
  for i = 1, #args do
    local k, v = string.match(args[i], "^([%a_][%w_]*)=(.*)$")
    if k then ctx.env[k] = v end
  end
  return ""
end)

defcmd("unset", "remove a variable", "unset NAME", function(args, stdin, ctx)
  for i = 1, #args do ctx.env[args[i]] = nil end
  return ""
end)

defcmd("set", "show all variables", "set", function(args, stdin, ctx)
  local d = SH.cmds["env"]
  return d.fn({}, stdin, ctx)
end)

defcmd("history", "show command history", "history", function(args, stdin, ctx)
  local res = {}
  local h = ctx.hist or {}
  local first = math.max(1, #h - 19)
  for i = first, #h do res[#res + 1] = string.format("%4d  %s", i, h[i]) end
  return outOrEmpty(res)
end)

defcmd("clear", "clear the screen", "clear", function(args, stdin, ctx)
  ctx.lines = {}
  return ""
end)

defcmd("dmesg", "show boot messages", "dmesg", function(args, stdin, ctx)
  if #K.logs == 0 then return "" end
  return table.concat(K.logs, "\n") .. "\n"
end)

defcmd("neofetch", "show system info with logo", "neofetch", function(args, stdin, ctx)
  local kb = floor(luaMemKB())
  local lines = {
    "   ___",
    "  /   \\     " .. ctx.user .. "@" .. K.hostname,
    " | o o |    ---------------",
    " |  ^  |    OS: Lunix 1.3 (Real Boy)",
    " | \\_/ |    Kernel: " .. K.version,
    "  \\___/     Uptime: " .. fmtClock(uptimeSec()),
    "  /|_|\\     Shell: lsh 1.3",
    "            Desktop: LDE 1.3",
    "            Memory: " .. kb .. " KB / 64 MB",
  }
  return table.concat(lines, "\n") .. "\n"
end)

defcmd("which", "show where a command lives", "which cmd", function(args, stdin, ctx)
  local c = args[1]
  if not c then return "which: missing operand\n" end
  local d = SH.cmds[c]
  if d and (not d.pkg or SH.installed[c]) then return "/bin/" .. c .. "\n" end
  return ""
end)

-- packages
local PKGS = {
  cowsay = { ver = "1.0", desc = "a cow says your text" },
  fortune = { ver = "1.0", desc = "prints a random saying" },
}

local function loadPkgs()
  SH.installed = {}
  local old = FS.uid
  FS.uid = 0
  local txt = fs.read("/var/lib/pkg/list") or ""
  FS.uid = old
  for line in string.gmatch(txt, "[^\r\n]+") do SH.installed[line] = true end
end
SH.loadPkgs = loadPkgs

defcmd("pkg", "package manager", "pkg list|install|remove NAME", function(args, stdin, ctx)
  local sub = args[1] or "list"
  local name = args[2]
  local function saveList()
    local names = {}
    for k in pairs(SH.installed) do names[#names + 1] = k end
    table.sort(names)
    local old = FS.uid
    FS.uid = 0
    fs.write("/var/lib/pkg/list", table.concat(names, "\n") .. (#names > 0 and "\n" or ""))
    FS.uid = old
    fsSave()
  end
  if sub == "list" or sub == "search" then
    local res = { "Name      Version  Status    Description" }
    local names = {}
    for k in pairs(PKGS) do names[#names + 1] = k end
    table.sort(names)
    for i = 1, #names do
      local n = names[i]
      res[#res + 1] = string.format("%-9s %-8s %-9s %s", n, PKGS[n].ver, SH.installed[n] and "installed" or "available", PKGS[n].desc)
    end
    return outOrEmpty(res)
  elseif sub == "update" then
    return "pkg: package lists are up to date\n"
  elseif sub == "install" then
    if ctx.uid ~= 0 then return "pkg: error: you need root (try 'su root')\n" end
    local p = name and PKGS[name]
    if not p then return "pkg: unknown package: " .. tostring(name or "") .. "\n" end
    if SH.installed[name] then return "pkg: " .. name .. " is already installed\n" end
    local old = FS.uid
    FS.uid = 0
    local ok, err = fs.write("/bin/" .. name, "#!/bin/sh\n# " .. name .. " (Lunix package " .. p.ver .. ")\n")
    if ok then fs.chmod("/bin/" .. name, M755) end
    FS.uid = old
    if not ok then return "pkg: " .. fsErr(err) .. "\n" end
    SH.installed[name] = true
    saveList()
    return "Setting up " .. name .. " (" .. p.ver .. ") ... done\n"
  elseif sub == "remove" then
    if ctx.uid ~= 0 then return "pkg: error: you need root (try 'su root')\n" end
    if not name or not SH.installed[name] then return "pkg: " .. tostring(name or "") .. " is not installed\n" end
    local old = FS.uid
    FS.uid = 0
    local node = FS.nodes["/bin/" .. name]
    if node then FS.used = FS.used - #node.data end
    FS.nodes["/bin/" .. name] = nil
    FS.dirty = true
    FS.uid = old
    SH.installed[name] = nil
    saveList()
    return "Removing " .. name .. " ... done\n"
  end
  return "pkg: usage: pkg list | install NAME | remove NAME\n"
end)

local FORTUNES = {
  "Talk is cheap. Show me the code.",
  "Given enough eyeballs, all bugs are shallow.",
  "Unix is user friendly. It is just picky about its friends.",
  "There is no place like ~",
  "Keep it simple, stupid.",
  "On a clear disk you can seek forever.",
  "Never trust a computer you cannot lift.",
}

defcmd("fortune", "print a random saying", "fortune", function(args, stdin, ctx)
  return FORTUNES[math.random(1, #FORTUNES)] .. "\n"
end, true)

defcmd("cowsay", "a cow says your text", "cowsay text...", function(args, stdin, ctx)
  local msg = trim(table.concat(args, " "))
  if msg == "" then msg = "moo" end
  local w = math.min(#msg, 32)
  local top, bot = " ", " "
  for i = 1, w do top = top .. "_"; bot = bot .. "-" end
  local lines = { top, "< " .. msg .. " >", bot, "        \\   ^__^", "         \\  (oo)\\_______", "            (__)\\       )\\/\\", "                ||----w |", "                ||     ||" }
  return table.concat(lines, "\n") .. "\n"
end, true)

defcmd("sh", "run a shell script", "sh script.sh", function(args, stdin, ctx)
  local file = args[1]
  if not file then return "sh: need a script file\n" end
  local full = resolve(ctx.cwd, file)
  local d, err = fs.read(full)
  if d == nil then return "sh: " .. file .. ": " .. fsErr(err) .. "\n" end
  local savedCwd = ctx.cwd
  local lines = splitLines(d)
  for i = 1, #lines do
    local sig = runLine(ctx, lines[i])
    if sig then ctx.cwd = savedCwd; return "", sig end
  end
  ctx.cwd = savedCwd
  ctx.env.PWD = savedCwd
  return ""
end)

defcmd("setres", "show or set the screen resolution", "setres [WxH|auto]", function(args, stdin, ctx)
  if not args[1] then return "resolution: " .. resolutionLabel() .. "\n" end
  if args[1] == "auto" or args[1] == "native" then
    applyResolution(nil)
    return "resolution: " .. resolutionLabel() .. "\n"
  end
  local w, h = string.match(args[1], "^(%d+)[xX%*](%d+)$")
  if not w then return "setres: use WxH (for example 424x282) or auto\n" end
  local ok, err = applyResolution(tonumber(w), tonumber(h))
  if not ok then return "setres: " .. tostring(err) .. "\n" end
  return "resolution: " .. resolutionLabel() .. "\n"
end)

defcmd("edit", "open a file in the Editor", "edit [file]", function(args, stdin, ctx)
  return "", { action = "launch", id = "editor", arg = args[1] }
end)

defcmd("exit", "close this terminal", "exit", function(args, stdin, ctx)
  return "", { action = "close" }
end)

defcmd("logout", "end the desktop session", "logout", function(args, stdin, ctx)
  return "", { action = "logout" }
end)

defcmd("reboot", "restart the computer", "reboot", function(args, stdin, ctx)
  return "", { action = "reboot" }
end)

defcmd("poweroff", "shut down the computer", "poweroff", function(args, stdin, ctx)
  return "", { action = "poweroff" }
end)

defcmd("halt", "shut down the computer", "halt", function(args, stdin, ctx)
  return "", { action = "poweroff" }
end)

SH.runLine = runLine

defcmd("shutdown", "shut down the computer", "shutdown", function(args, stdin, ctx)
  return "", { action = "poweroff" }
end)

--//////// Default file system image ////////

local README = table.concat({
  "Welcome to Lunix 1.3 (Real Boy) - a Unix-like Linux distro for TI-Nspire.",
  "",
  "Accounts:  user / user     root / root",
  "",
  "Desktop: click an icon to select, click again to open. Drag a title bar",
  "to move a window, drag the bottom-right corner to resize. Use the panel",
  "button to open the start menu. Right buttons: _ minimize, box maximize,",
  "X close. ESC on the desktop opens the menu.",
  "",
  "Shell (Terminal): 'help' lists commands. It has pipes |, redirection",
  "> and >>, ; and shell scripts: sh hello.sh",
  "",
  "File system: /bin /dev /etc /home /proc /tmp /usr /var.",
  "Files have Unix permissions. 'su root' needs the root password.",
  "'pkg install cowsay' or 'pkg install fortune' as root.",
  "",
  "Disk image saves to TI variables lnosc, lnos1..lnos40 (max ~240 KB).",
  "File system lives in RAM up to 64 MB.",
}, "\n") .. "\n"

fsFormat = function()
  local old = FS.uid
  FS.uid = 0
  FS.nodes = {}
  FS.used = 0
  FS.nodes["/"] = { d = true, mode = M755, uid = 0, gid = 0 }
  local dirs = {
    "/bin", "/dev", "/etc", "/home", "/home/user", "/home/user/Documents",
    "/mnt", "/proc", "/root", "/tmp", "/usr", "/usr/bin", "/usr/share",
    "/usr/share/doc", "/var", "/var/log", "/var/lib", "/var/lib/pkg", "/var/tmp",
  }
  for i = 1, #dirs do
    local p = dirs[i]
    local owner = string.sub(p, 1, 10) == "/home/user" and 1000 or 0
    FS.nodes[p] = { d = true, mode = (p == "/root" and M700 or (p == "/tmp" and M777 or M755)), uid = owner, gid = owner }
  end
  local function put(path, data, mode, uid)
    uid = uid or 0
    FS.nodes[path] = { d = false, data = data, mode = mode or M644, uid = uid, gid = uid }
    FS.used = FS.used + #data
  end
  put("/etc/os-release", "NAME=\"Lunix\"\nVERSION=\"1.3 (Real Boy)\"\nID=lunix\nPRETTY_NAME=\"Lunix 1.3\"\n")
  put("/etc/hostname", "nspire\n")
  put("/etc/issue", "Lunix 1.3 (Real Boy)  nspire tty1\n")
  put("/etc/motd", "Welcome to Lunix 1.3 (Real Boy)!\n\n * Docs: /usr/share/doc/readme.txt\n * Type 'help' for shell commands\n")
  put("/etc/passwd", "root:x:0:0:root:/root:/bin/sh\nuser:x:1000:1000:Lunix User:/home/user:/bin/sh\n")
  put("/etc/shadow", "root:" .. hashPw("root") .. "\nuser:" .. hashPw("user") .. "\n", M600)
  put("/etc/group", "root:x:0:\nuser:x:1000:\n")
  put("/etc/fstab", "ramfs / ramfs defaults 0 0\nproc /proc proc defaults 0 0\ntmpfs /tmp tmpfs defaults 0 0\n")
  put("/etc/hosts", "127.0.0.1 localhost nspire\n")
  put("/etc/profile", "export PATH=/bin:/usr/bin\nexport HOME=/home/user\n")
  put("/etc/shells", "/bin/sh\n")
  put("/etc/lde.conf", "resolution=auto\n")
  put("/var/lib/pkg/list", "")
  put("/var/log/messages", "")
  put("/proc/version", "", M444)
  put("/proc/cpuinfo", "", M444)
  put("/proc/meminfo", "", M444)
  put("/proc/uptime", "", M444)
  put("/proc/loadavg", "", M444)
  put("/proc/mounts", "", M444)
  put("/proc/filesystems", "", M444)
  put("/dev/null", "", M666)
  put("/dev/zero", "", M666)
  put("/dev/random", "", M666)
  for i = 1, #SH.order do
    local n = SH.order[i]
    if not SH.cmds[n].pkg then put("/bin/" .. n, "#!/bin/sh\n# " .. n .. " - built in to lsh\n", M755) end
  end
  put("/usr/share/doc/readme.txt", README)
  put("/home/user/readme.txt", README, M644, 1000)
  put("/home/user/Documents/notes.txt", "My notes\n\n- [ ] Try the Terminal app\n- [ ] Draw something in Paint\n- [ ] Read /usr/share/doc/readme.txt\n", M644, 1000)
  put("/home/user/hello.sh", "#!/bin/sh\n# hello.sh - a demo Lunix shell script\necho \"Hello, $USER! Welcome to Lunix.\"\nuname -a\necho \"Your home folder:\"\nls\n", M755, 1000)
  FS.uid = old
  FS.dirty = true
end

end

--//////// Files app ////////

local FROW = 13

local function filesClamp(st)
  if #st.entries < 1 then st.sel = 1 else
    if st.sel < 1 then st.sel = 1 end
    if st.sel > #st.entries then st.sel = #st.entries end
  end
  local rows = st.rows or 8
  if st.sel < st.scroll + 1 then st.scroll = st.sel - 1 end
  if st.sel > st.scroll + rows then st.scroll = st.sel - rows end
  if st.scroll < 0 then st.scroll = 0 end
end

local function filesRefresh(st, keepName)
  st.entries = {}
  if st.dir ~= "/" then
    st.entries[1] = { name = "..", path = parentPath(st.dir), dir = true, size = 0, up = true }
  end
  local list, err = fs.children(st.dir)
  if err then st.msg = err end
  for i = 1, #list do st.entries[#st.entries + 1] = list[i] end
  if keepName then
    for i = 1, #st.entries do
      if st.entries[i].name == keepName then st.sel = i end
    end
  end
  filesClamp(st)
end

local function validName(name)
  if name == "" or name == "." or name == ".." then return false end
  return string.find(name, "[/\\:]") == nil
end

local function filesApplyPrompt(st)
  local p = st.prompt
  if not p then return end
  st.prompt = nil
  local name = trim(p.text or "")
  if p.kind == "newfile" then
    if not validName(name) then st.msg = "bad name" return end
    local path = joinPath(st.dir, name)
    if fs.exists(path) then st.msg = "already exists" return end
    local ok, err = fs.write(path, "")
    if not ok then st.msg = tostring(err) return end
    local sok, serr = fsSave()
    st.msg = sok and ("created " .. name) or tostring(serr)
    filesRefresh(st, name)
  elseif p.kind == "newdir" then
    if not validName(name) then st.msg = "bad name" return end
    local path = joinPath(st.dir, name)
    local ok, err = fs.mkdir(path)
    if not ok then st.msg = tostring(err) return end
    local sok, serr = fsSave()
    st.msg = sok and ("made folder " .. name) or tostring(serr)
    filesRefresh(st, name)
  elseif p.kind == "rename" then
    if not validName(name) then st.msg = "bad name" return end
    local target = joinPath(st.dir, name)
    if target == p.path then return end
    local ok, err = fs.rename(p.path, target)
    if not ok then st.msg = tostring(err) return end
    local sok, serr = fsSave()
    st.msg = sok and ("renamed to " .. name) or tostring(serr)
    filesRefresh(st, name)
  end
end

local FILE_BTNS = { "New", "Folder", "Rename", "Delete" }

local function filesButtonRect(i, w)
  local bw = floor((w - 8) / 4)
  return 4 + (i - 1) * bw, 2, bw - 1, 13
end

local function filesOpenSelected(st)
  local e = st.entries[st.sel]
  if not e then return nil end
  if e.dir then
    st.dir = e.path
    st.sel = 1
    st.scroll = 0
    st.msg = ""
    filesRefresh(st)
    if st.dir ~= "/" then st.sel = 1 end
    return nil
  end
  return { action = "launch", id = "editor", arg = e.path }
end

defApp({
  id = "files", name = "Files", w = 252, h = 162, minW = 170, minH = 90,
  new = function(arg)
    local dir = normalize(arg or (K.session.home or "/home/user"))
    if not fs.isdir(dir) then dir = K.session.home or "/home/user" end
    local st = { dir = dir, sel = 1, scroll = 0, rows = 8, entries = {}, prompt = nil, msg = "" }
    filesRefresh(st)
    st.msg = ""
    return st
  end,
  key = function(st, ev, a)
    if st.prompt then
      local p = st.prompt
      if p.kind == "confirm" then
        if ev == "char" and (a == "y" or a == "Y") then
          local ok, err = fs.remove(p.path, true)
          if not ok then st.msg = tostring(err) else
            local sok, serr = fsSave()
            st.msg = sok and ("deleted " .. baseName(p.path)) or tostring(serr)
            filesRefresh(st)
          end
        end
        st.prompt = nil
        return
      end
      if ev == "char" then
        if #p.text < 28 and string.match(a, "^[%w%._%- ]$") then p.text = p.text .. a end
      elseif ev == "back" then
        p.text = string.sub(p.text, 1, -2)
      elseif ev == "esc" then
        st.prompt = nil
      elseif ev == "enter" then
        filesApplyPrompt(st)
      end
      return
    end
    if ev == "arrow" then
      if a == "up" then st.sel = st.sel - 1
      elseif a == "down" then st.sel = st.sel + 1 end
      filesClamp(st)
      st.msg = ""
    elseif ev == "enter" then
      return filesOpenSelected(st)
    elseif ev == "back" or ev == "esc" then
      if st.dir == "/" then
        if ev == "esc" then return "close" end
      else
        local old = baseName(st.dir)
        st.dir = parentPath(st.dir)
        st.scroll = 0
        st.msg = ""
        filesRefresh(st, old)
      end
    elseif ev == "char" then
      local c = string.lower(a)
      local e = st.entries[st.sel]
      if c == "n" then
        st.prompt = { kind = "newfile", label = "New file name", text = "" }
      elseif c == "m" then
        st.prompt = { kind = "newdir", label = "New folder name", text = "" }
      elseif c == "r" and e and not e.up then
        st.prompt = { kind = "rename", label = "Rename to", text = e.name, path = e.path }
      elseif c == "x" and e and not e.up then
        st.prompt = { kind = "confirm", label = "Delete " .. fitPlain(e.name, 20) .. "? (Y/N)", path = e.path }
      elseif c == "u" and st.dir ~= "/" then
        local old = baseName(st.dir)
        st.dir = parentPath(st.dir)
        st.scroll = 0
        filesRefresh(st, old)
      end
    end
  end,
  mouse = function(st, ev, cx, cy, x, y, w, h)
    if ev ~= "down" then return end
    if st.prompt then return end
    if cy >= 2 and cy <= 15 then
      for i = 1, 4 do
        local bx, by, bw, bh = filesButtonRect(i, w)
        if cx >= bx and cx <= bx + bw and cy >= by and cy <= by + bh then
          local e = st.entries[st.sel]
          if i == 1 then st.prompt = { kind = "newfile", label = "New file name", text = "" } end
          if i == 2 then st.prompt = { kind = "newdir", label = "New folder name", text = "" } end
          if i == 3 and e and not e.up then st.prompt = { kind = "rename", label = "Rename to", text = e.name, path = e.path } end
          if i == 4 and e and not e.up then st.prompt = { kind = "confirm", label = "Delete " .. fitPlain(e.name, 20) .. "? (Y/N)", path = e.path } end
          return
        end
      end
      return
    end
    local ly = 19
    local rows = st.rows or 8
    if cy >= ly then
      local r = floor((cy - ly) / FROW)
      if r >= 0 and r < rows then
        local i = st.scroll + 1 + r
        if st.entries[i] then
          if i == st.sel then return filesOpenSelected(st) end
          st.sel = i
          filesClamp(st)
          st.msg = ""
        end
      end
    end
  end,
  draw = function(gc, st, x, y, w, h)
    fill(gc, {18, 24, 34}, x, y, w, h)
    for i = 1, 4 do
      local bx, by, bw, bh = filesButtonRect(i, w)
      fill(gc, C.panel2, x + bx, y + by, bw, bh)
      frame(gc, C.edge, x + bx, y + by, bw, bh)
      textCenter(gc, C.text, fitText(gc, FILE_BTNS[i], bw - 4, "r", 8), x + bx + bw / 2, y + by + 2, "r", 8)
    end
    local rows = floor((h - 19 - 16) / FROW)
    if rows < 1 then rows = 1 end
    st.rows = rows
    filesClamp(st)
    text(gc, C.accent, fitText(gc, st.dir, w - 12, "b", 8), x + 6, y + 17, "b", 8)
    local ly = y + 29
    local lh = rows * FROW
    fill(gc, {12, 16, 24}, x + 4, ly - 2, w - 8, lh + 2)
    frame(gc, C.edge, x + 4, ly - 2, w - 8, lh + 2)
    for r = 0, rows - 1 do
      local i = st.scroll + 1 + r
      local e = st.entries[i]
      if not e then break end
      local ry = ly + r * FROW
      if i == st.sel then fill(gc, C.sel, x + 5, ry, w - 10, FROW) end
      local col = C.text
      local label = e.name
      if e.dir then
        col = {240, 200, 96}
        if not e.up then label = label .. "/" end
      end
      text(gc, col, fitText(gc, label, w - 104, "r", 9), x + 9, ry + 1, "r", 9)
      textRight(gc, C.dim, e.dir and "folder" or sizeStr(e.size), x + w - 9, ry + 2, "r", 8)
      if e.up == nil and (e.dir or e.size > 0) then
        local m = modeStr({ d = e.dir, mode = e.mode })
        textRight(gc, {96, 110, 132}, fitText(gc, m, 60, "r", 7), x + w - 48, ry + 3, "r", 7)
      end
    end
    if #st.entries == 0 then text(gc, C.dim, "(empty)", x + 10, ly + 4, "r", 9) end
    local fy = y + h - 13
    fill(gc, C.panel, x, fy, w, 13)
    fill(gc, C.edge, x, fy, w, 1)
    if st.msg ~= "" then
      text(gc, C.ok, fitText(gc, st.msg, w - 100, "r", 8), x + 6, fy + 3, "r", 8)
    else
      text(gc, C.dim, "FS " .. sizeStr(FS.used) .. " / " .. sizeStr(FS.limit), x + 6, fy + 3, "r", 8)
    end
    textRight(gc, C.dim, "user: " .. (userNameByUid(FS.uid) or "?"), x + w - 6, fy + 3, "r", 8)
    if st.prompt then
      local p = st.prompt
      fill(gc, C.bg2, x + 2, fy - 26, w - 4, 24)
      frame(gc, C.accent, x + 2, fy - 26, w - 4, 24)
      text(gc, C.text, fitText(gc, p.label, w - 16, "r", 8), x + 7, fy - 23, "r", 8)
      if p.kind ~= "confirm" then
        fill(gc, C.panel2, x + 7, fy - 11, w - 14, 8 + 4)
        frame(gc, C.edge, x + 7, fy - 11, w - 14, 12)
        text(gc, C.white, fitTail(gc, p.text .. "_", w - 20, "r", 8), x + 10, fy - 9, "r", 8)
      end
    end
  end,
})

--//////// Editor app ////////

local function editorSave(st)
  local ok, err = fs.write(st.path, st.text)
  if not ok then
    st.err = "save failed: " .. tostring(err)
    return false
  end
  st.dirty = false
  st.err = ""
  local sok, serr = fsSave()
  if not sok then st.err = tostring(serr) end
  return true
end

defApp({
  id = "editor", name = "Editor", w = 252, h = 164, minW = 160, minH = 90,
  title = function(st)
    if st.dirty then return "Editor - " .. baseName(st.path) .. " *" end
    return "Editor - " .. baseName(st.path)
  end,
  new = function(arg)
    local home = K.session.home or "/home/user"
    local path = normalize(arg or (home .. "/untitled.txt"))
    if fs.isdir(path) then path = home .. "/untitled.txt" end
    if not fs.exists(path) then
      local ok = fs.write(path, "")
      if not ok then
        path = home .. "/untitled.txt"
        fs.write(path, "")
      end
    end
    local data = fs.read(path)
    if data == nil then data = "" end
    local st = { path = path, text = data, dirty = false, cols = 46, wrap = {}, err = "", lastW = 0 }
    st.wrap = wrapText(st.text, st.cols)
    return st
  end,
  key = function(st, ev, a)
    local changed = false
    if ev == "char" then
      if #st.text < 200000 then
        st.text = st.text .. a
        changed = true
      else
        st.err = "file too big for the editor"
      end
    elseif ev == "enter" then
      st.text = st.text .. "\n"
      changed = true
    elseif ev == "tab" then
      st.text = st.text .. "  "
      changed = true
    elseif ev == "back" then
      if #st.text > 0 then
        st.text = string.sub(st.text, 1, -2)
        changed = true
      end
    elseif ev == "esc" then
      if editorSave(st) then return "close" end
      return
    end
    if changed then
      st.dirty = true
      st.err = ""
      st.wrap = wrapText(st.text, st.cols)
    end
  end,
  mouse = function(st, ev, cx, cy, x, y, w, h)
    if ev ~= "down" then return end
    if cx >= 4 and cx <= 46 and cy >= 1 and cy <= 13 then
      editorSave(st)
    end
  end,
  leave = function(st)
    if st.dirty then editorSave(st) end
  end,
  draw = function(gc, st, x, y, w, h)
    fill(gc, {15, 19, 30}, x, y, w, h)
    fill(gc, C.panel, x, y, w, 14)
    fill(gc, C.edge, x, y + 13, w, 1)
    fill(gc, C.panel2, x + 4, y + 1, 42, 11)
    frame(gc, C.edge, x + 4, y + 1, 42, 11)
    textCenter(gc, C.text, "Save", x + 25, y + 3, "r", 8)
    text(gc, C.dim, fitText(gc, st.path, w - 60, "r", 8), x + 52, y + 3, "r", 8)
    local cols = floor((w - 10) / 4.8)
    if cols < 20 then cols = 20 end
    if cols ~= st.cols then
      st.cols = cols
      st.wrap = wrapText(st.text, cols)
    end
    local LH = 11
    local top = y + 15
    local rows = floor((h - 15 - 13 - 3) / LH)
    if rows < 1 then rows = 1 end
    local total = #st.wrap
    local first = total - rows + 1
    if first < 1 then first = 1 end
    for i = first, total do
      local ly = top + (i - first) * LH
      local ln = st.wrap[i] or ""
      if i == total then
        text(gc, C.white, ln, x + 5, ly, "r", 9)
        setFont(gc, "r", 9)
        local cw = gc:getStringWidth(ln)
        fill(gc, C.accent, x + 6 + cw, ly + 1, 2, 8)
      else
        text(gc, C.text, ln, x + 5, ly, "r", 9)
      end
    end
    local sy = y + h - 13
    fill(gc, C.panel2, x, sy, w, 13)
    fill(gc, C.edge, x, sy, w, 1)
    local lines = 1
    for _ in string.gmatch(st.text, "\n") do lines = lines + 1 end
    text(gc, C.dim, baseName(st.path) .. "  Ln " .. lines .. "  " .. #st.text .. " B", x + 5, sy + 3, "r", 8)
    if st.err ~= "" then
      textRight(gc, C.danger, fitText(gc, st.err, w - 130, "b", 8), x + w - 5, sy + 3, "b", 8)
    elseif st.dirty then
      textRight(gc, C.warn, "modified", x + w - 5, sy + 3, "r", 8)
    else
      textRight(gc, C.ok, "saved", x + w - 5, sy + 3, "r", 8)
    end
  end,
})

--//////// Calculator app ////////

local CALC_ANS = 0

local function calcUpdate(st)
  local src = trim(st.expr)
  if src == "" then
    st.result = "0"
    st.bad = false
    st.val = 0
    return
  end
  local ok, v = pcall(evalExpr, src, CALC_ANS)
  if ok and type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge then
    st.result = fmtNum(v)
    st.bad = false
    st.val = v
  else
    st.result = "?"
    st.bad = true
    st.val = nil
  end
end

defApp({
  id = "calc", name = "Calculator", w = 190, h = 150, minW = 150, minH = 110,
  new = function()
    return { expr = "", result = "0", bad = false, val = 0, hist = {} }
  end,
  key = function(st, ev, a)
    if ev == "char" then
      if string.match(a, "^[%w%.%+%-%*%/%(%)%^%%%s]$") and #st.expr < 60 then
        st.expr = st.expr .. a
        calcUpdate(st)
      end
    elseif ev == "back" then
      if #st.expr > 0 then
        st.expr = string.sub(st.expr, 1, -2)
        calcUpdate(st)
      end
    elseif ev == "enter" then
      if trim(st.expr) ~= "" and not st.bad and st.val ~= nil then
        st.hist[#st.hist + 1] = { expr = st.expr, res = st.result }
        if #st.hist > 8 then table.remove(st.hist, 1) end
        CALC_ANS = st.val
        st.expr = st.result
        calcUpdate(st)
      end
    elseif ev == "esc" then
      if trim(st.expr) ~= "" then
        st.expr = ""
        calcUpdate(st)
      else
        return "close"
      end
    end
  end,
  draw = function(gc, st, x, y, w, h)
    fill(gc, {14, 18, 30}, x, y, w, h)
    fill(gc, {10, 14, 24}, x + 6, y + 6, w - 12, 44)
    frame(gc, C.edge, x + 6, y + 6, w - 12, 44)
    local shown = st.expr
    if shown == "" then shown = "0" end
    textRight(gc, C.dim, fitTail(gc, shown, w - 24, "r", 9), x + w - 12, y + 9, "r", 9)
    local rc = C.white
    if st.bad then rc = C.warn end
    textRight(gc, rc, fitTail(gc, st.result, w - 24, "b", 16), x + w - 12, y + 24, "b", 16)
    local hy = y + 56
    local first = 1
    if #st.hist > 4 then first = #st.hist - 3 end
    for i = first, #st.hist do
      local e = st.hist[i]
      textRight(gc, {120, 132, 158}, e.expr .. " = " .. e.res, x + w - 10, hy, "r", 8)
      hy = hy + 11
    end
    text(gc, C.dim, "sqrt sin cos tan ln log pi ans", x + 8, y + h - 24, "r", 8)
    text(gc, C.dim, "ESC clear/close  DEL  ENTER =", x + 8, y + h - 13, "r", 8)
  end,
})

--//////// Terminal app ////////

local TERM_COLS = 50

local function pushRawLine(st, l)
  if #l == 0 then
    st.lines[#st.lines + 1] = ""
    return
  end
  local i = 1
  while i <= #l do
    if #l - i + 1 <= TERM_COLS then
      st.lines[#st.lines + 1] = string.sub(l, i)
      break
    end
    local chunk = string.sub(l, i, i + TERM_COLS - 1)
    local sp = nil
    for k = #chunk, 20, -1 do
      if string.sub(chunk, k, k) == " " then sp = k break end
    end
    if sp then
      st.lines[#st.lines + 1] = string.sub(l, i, i + sp - 2)
      i = i + sp
    else
      st.lines[#st.lines + 1] = chunk
      i = i + TERM_COLS
    end
  end
end

pushLines = function(st, s)
  for l in string.gmatch(tostring(s) .. "\n", "([^\r\n]*)\n") do
    pushRawLine(st, l)
  end
  while #st.lines > 200 do table.remove(st.lines, 1) end
end

local function termCwd(st)
  local home = st.env.HOME or ""
  local p = st.cwd
  if home ~= "" and p == home then return "~" end
  if home ~= "" and string.sub(p, 1, #home + 1) == home .. "/" then return "~" .. string.sub(p, #home + 1) end
  return p
end

local function termPrompt(st)
  return st.user .. "@" .. K.hostname .. ":" .. termCwd(st) .. "$ "
end

local function termComplete(st)
  local inp = st.input
  local head, frag = string.match(inp, "^(.-)([%w%._/%-]*)$")
  local oldUid = FS.uid
  FS.uid = st.uid
  local function result(r)
    FS.uid = oldUid
    return r
  end
  if not string.find(head, "%S") then
    local found = {}
    for i = 1, #SH.order do
      local n = SH.order[i]
      local d = SH.cmds[n]
      if (not d.pkg or SH.installed[n]) and string.sub(n, 1, #frag) == frag then found[#found + 1] = n end
    end
    if string.sub("ll", 1, #frag) == frag then found[#found + 1] = "ll" end
    table.sort(found)
    if #found == 1 then return result(head .. found[1] .. " ") end
    if #found > 1 then
      local pre = found[1]
      for i = 2, #found do
        local w = found[i]
        local k = 1
        while k <= #pre and k <= #w and string.sub(pre, k, k) == string.sub(w, k, k) do k = k + 1 end
        pre = string.sub(pre, 1, k - 1)
      end
      if #pre > #frag then return result(head .. pre) end
      pushLines(st, table.concat(found, "  "))
    end
    return result(inp)
  end
  local dirPart, basePart = string.match(frag, "^(.*/)([^/]*)$")
  if not dirPart then dirPart, basePart = "", frag end
  local dir = resolve(st.cwd, dirPart ~= "" and dirPart or ".")
  local list = fs.children(dir)
  local found = {}
  for i = 1, #list do
    local e = list[i]
    if string.sub(e.name, 1, #basePart) == basePart then found[#found + 1] = e.name .. (e.dir and "/" or "") end
  end
  table.sort(found)
  if #found == 1 then
    local c = found[1]
    return result(head .. dirPart .. c .. (string.sub(c, -1) == "/" and "" or " "))
  elseif #found > 1 then
    local pre = found[1]
    for i = 2, #found do
      local w = found[i]
      local k = 1
      while k <= #pre and k <= #w and string.sub(pre, k, k) == string.sub(w, k, k) do k = k + 1 end
      pre = string.sub(pre, 1, k - 1)
    end
    if #pre > #basePart then return result(head .. dirPart .. pre) end
    pushLines(st, table.concat(found, "  "))
  end
  return result(inp)
end

defApp({
  id = "terminal", name = "Terminal", w = 262, h = 164, minW = 170, minH = 90,
  new = function()
    local u = userByName(K.session.user)
    local user = u and u.name or "user"
    local uid = u and u.uid or 1000
    local home = u and u.home or "/home/user"
    K.ttyN = K.ttyN + 1
    local tty = "pts/" .. K.ttyN
    local proc = { pid = 0, name = "sh", cmd = "/bin/sh", user = user, uid = uid, tty = tty }
    local pid = spawn("sh", "/bin/sh", user, uid)
    proc.pid = pid
    K.procs[pid] = proc
    local st = {
      cwd = home, user = user, uid = uid, pid = pid, proc = proc, tty = tty,
      env = { USER = user, LOGNAME = user, HOME = home, PATH = "/bin:/usr/bin", SHELL = "/bin/sh", TERM = "lunix", HOSTNAME = K.hostname, PWD = home }, 
      input = "", hist = {}, hpos = 1, lines = {}, ask = nil, status = "0",
    }
    st.env.__status = "0"
    pushLines(st, fs.read("/etc/motd") or "Lunix 1.3")
    pushLines(st, "Shell: type 'help' for commands.")
    return st
  end,
  leave = function(st)
    if st.pid then reap(st.pid) end
  end,
  key = function(st, ev, a)
    if st.ask then
      local ask = st.ask
      if ev == "char" then
        if #st.input < 40 and string.match(a, "^[%w%p ]$") then st.input = st.input .. a end
      elseif ev == "back" then
        st.input = string.sub(st.input, 1, -2)
      elseif ev == "esc" then
        pushLines(st, ask.label .. "^C")
        st.ask = nil
        st.input = ""
      elseif ev == "enter" then
        local text = st.input
        st.input = ""
        st.ask = nil
        pushLines(st, ask.label .. (ask.hidden and string.rep("*", #text) or text))
        ask.fn(text)
      end
      return
    end
    if ev == "char" then
      if #st.input < 100 and string.match(a, "^[%w%p ]$") then st.input = st.input .. a end
    elseif ev == "back" then
      st.input = string.sub(st.input, 1, -2)
    elseif ev == "tab" then
      st.input = termComplete(st)
    elseif ev == "arrow" then
      if a == "up" and #st.hist > 0 then
        if st.hpos > 1 then st.hpos = st.hpos - 1 end
        st.input = st.hist[st.hpos] or ""
      elseif a == "down" then
        if st.hpos < #st.hist then
          st.hpos = st.hpos + 1
          st.input = st.hist[st.hpos] or ""
        else
          st.hpos = #st.hist + 1
          st.input = ""
        end
      end
    elseif ev == "enter" then
      local line = trim(st.input)
      pushRawLine(st, termPrompt(st) .. line)
      if line ~= "" then
        st.hist[#st.hist + 1] = line
        if #st.hist > 40 then table.remove(st.hist, 1) end
      end
      st.hpos = #st.hist + 1
      st.input = ""
      if line ~= "" then
        local oldUid = FS.uid
        FS.uid = st.uid
        local ok, sig = pcall(SH.runLine, st, line)
        FS.uid = oldUid
        if not ok then pushLines(st, "sh: internal error: " .. tostring(sig)) sig = nil end
        st.env.__status = st.status or "0"
        if sig then return sig end
      end
    elseif ev == "esc" then
      return "close"
    end
  end,
  draw = function(gc, st, x, y, w, h)
    fill(gc, {9, 11, 16}, x, y, w, h)
    local LH = 11
    local rows = floor((h - 18) / LH)
    if rows < 1 then rows = 1 end
    local start = #st.lines - rows + 1
    if start < 1 then start = 1 end
    for i = start, #st.lines do
      local ly = y + 3 + (i - start) * LH
      text(gc, C.text, st.lines[i], x + 5, ly, "r", 8)
    end
    local iy = y + h - 15
    fill(gc, {16, 20, 30}, x, iy, w, 15)
    fill(gc, C.edge, x, iy, w, 1)
    local prompt = st.ask and st.ask.label or termPrompt(st)
    local shown = st.input
    if st.ask and st.ask.hidden then shown = string.rep("*", #st.input) end
    prompt = fitTail(gc, prompt, w - 14, "b", 8)
    setFont(gc, "b", 8)
    local pw = gc:getStringWidth(prompt)
    text(gc, C.accent, prompt, x + 5, iy + 3, "b", 8)
    local room = w - 12 - pw
    if room > 14 then
      text(gc, C.white, fitTail(gc, shown .. "_", room, "r", 8), x + 5 + pw, iy + 3, "r", 8)
    end
  end,
})

--//////// Paint app ////////

local P_COLS, P_ROWS, P_CELL = 50, 25, 6
local P_PAL = {
  {235, 90, 90}, {246, 184, 82}, {96, 214, 140},
  {86, 156, 255}, {200, 140, 255}, {40, 46, 62},
}

local function paintBlank(st)
  st.grid = {}
  for r = 1, P_ROWS do st.grid[r] = string.rep("0", P_COLS) end
end

local function paintSet(st, r, c, v)
  local row = st.grid[r]
  st.grid[r] = string.sub(row, 1, c - 1) .. v .. string.sub(row, c + 1)
end

local function paintCell(w)
  local cell = floor((w - 4) / P_COLS)
  if cell > P_CELL then cell = P_CELL end
  if cell < 2 then cell = 2 end
  return cell
end

local function paintOrigin(w)
  local cell = paintCell(w)
  local cw = P_COLS * cell
  local x0 = floor((w - cw) / 2)
  if x0 < 2 then x0 = 2 end
  return x0, 15, cell
end

defApp({
  id = "paint", name = "Paint", w = 310, h = 174, minW = 150, minH = 120,
  new = function()
    local st = { cx = 25, cy = 13, color = 1, msg = "", path = (K.session.home or "/home/user") .. "/art.txt" }
    paintBlank(st)
    return st
  end,
  key = function(st, ev, a)
    if ev == "arrow" then
      if a == "left" and st.cx > 1 then st.cx = st.cx - 1
      elseif a == "right" and st.cx < P_COLS then st.cx = st.cx + 1
      elseif a == "up" and st.cy > 1 then st.cy = st.cy - 1
      elseif a == "down" and st.cy < P_ROWS then st.cy = st.cy + 1 end
      st.msg = ""
    elseif ev == "enter" then
      paintSet(st, st.cy, st.cx, tostring(st.color))
      st.msg = ""
    elseif ev == "char" then
      local c = string.lower(a)
      if a == " " then
        paintSet(st, st.cy, st.cx, tostring(st.color))
        st.msg = ""
      elseif c == "c" then
        st.color = st.color % #P_PAL + 1
        st.msg = ""
      elseif c == "x" then
        paintSet(st, st.cy, st.cx, "0")
        st.msg = ""
      elseif c == "n" then
        paintBlank(st)
        st.msg = "canvas cleared"
      elseif c == "s" then
        local data = "LPAINT1\n" .. table.concat(st.grid, "\n") .. "\n"
        local ok, err = fs.write(st.path, data)
        if not ok then st.msg = tostring(err) else
          local sok, serr = fsSave()
          st.msg = sok and "saved art.txt" or tostring(serr)
        end
      elseif c == "l" then
        local data = fs.read(st.path)
        if not data then st.msg = "no saved art"
        else
          local rows = splitLines(data)
          local ok = rows[1] == "LPAINT1"
          if ok then
            for r = 1, P_ROWS do
              local l = rows[r + 1] or ""
              if #l ~= P_COLS or string.find(l, "[^0-6]") then ok = false break end
            end
          end
          if ok then
            for r = 1, P_ROWS do st.grid[r] = rows[r + 1] end
            st.msg = "loaded art.txt"
          else
            st.msg = "bad art file"
          end
        end
      end
    elseif ev == "back" then
      paintSet(st, st.cy, st.cx, "0")
      st.msg = ""
    elseif ev == "esc" then
      return "close"
    end
  end,
  mouse = function(st, ev, cx, cy, x, y, w, h)
    local x0, y0, cell = paintOrigin(w)
    if ev == "down" and cy >= 2 and cy <= 14 then
      for i = 1, #P_PAL do
        if cx >= x0 + (i - 1) * 16 and cx < x0 + (i - 1) * 16 + 13 then
          st.color = i
          st.msg = ""
          return
        end
      end
    end
    if ev == "down" or ev == "move" then
      local c = floor((cx - x0) / cell) + 1
      local r = floor((cy - y0) / cell) + 1
      if c >= 1 and c <= P_COLS and r >= 1 and r <= P_ROWS then
        paintSet(st, r, c, tostring(st.color))
        st.cx = c
        st.cy = r
        st.msg = ""
      end
      if ev == "down" then return "capture" end
    end
  end,
  draw = function(gc, st, x, y, w, h)
    fill(gc, C.panel, x, y, w, h)
    local lo, ly, cell = paintOrigin(w)
    local x0 = x + lo
    local y0 = y + ly
    local cw, chh = P_COLS * cell, P_ROWS * cell
    for i = 1, #P_PAL do
      local sx = x0 + (i - 1) * 16
      fill(gc, P_PAL[i], sx, y + 2, 12, 12)
      if i == st.color then frame(gc, C.white, sx - 1, y + 1, 14, 14) end
    end
    text(gc, C.dim, "C colour", x0 + #P_PAL * 16 + 4, y + 4, "r", 8)
    fill(gc, {244, 246, 250}, x0, y0, cw, chh)
    for r = 1, P_ROWS do
      local row = st.grid[r]
      local yy = y0 + (r - 1) * cell
      for c = 1, P_COLS do
        local ch = string.sub(row, c, c)
        if ch ~= "0" then
          local col = P_PAL[tonumber(ch)]
          if col then fill(gc, col, x0 + (c - 1) * cell, yy, cell, cell) end
        end
      end
    end
    local step = cell * 5
    for i = 0, 10 do line(gc, {224, 228, 238}, x0 + i * step, y0, x0 + i * step, y0 + chh) end
    for i = 0, 5 do line(gc, {224, 228, 238}, x0, y0 + i * step, x0 + cw, y0 + i * step) end
    frame(gc, C.edge, x0, y0, cw, chh)
    local ccx = x0 + (st.cx - 1) * cell
    local ccy = y0 + (st.cy - 1) * cell
    line(gc, C.black, ccx, ccy, ccx + cell, ccy)
    line(gc, C.black, ccx, ccy + cell, ccx + cell, ccy + cell)
    line(gc, C.black, ccx, ccy, ccx, ccy + cell)
    line(gc, C.black, ccx + cell, ccy, ccx + cell, ccy + cell)
    local fy = y + h - 10
    local hint = "drag to draw  S save  L load  N clear"
    if st.msg ~= "" then hint = st.msg end
    text(gc, st.msg ~= "" and C.ok or C.dim, fitText(gc, hint, w - 60, "r", 8), x + 8, fy, "r", 8)
    textRight(gc, C.dim, st.cx .. "," .. st.cy, x + w - 8, fy, "r", 8)
  end,
})

--//////// Monitor app ////////

defApp({
  id = "monitor", name = "Monitor", w = 252, h = 166, minW = 180, minH = 100,
  new = function()
    return { sel = 1, msg = "" }
  end,
  key = function(st, ev, a)
    local pids = {}
    for pid in pairs(K.procs) do pids[#pids + 1] = pid end
    table.sort(pids)
    if #pids < 1 then return end
    if st.sel < 1 then st.sel = 1 end
    if st.sel > #pids then st.sel = #pids end
    if ev == "arrow" then
      if a == "up" then st.sel = st.sel - 1
      elseif a == "down" then st.sel = st.sel + 1 end
      if st.sel < 1 then st.sel = 1 end
      if st.sel > #pids then st.sel = #pids end
      st.msg = ""
    elseif ev == "char" and (a == "k" or a == "K") then
      local p = K.procs[pids[st.sel]]
      if p then
        if p.pid == 1 then st.msg = "cannot kill init"
        elseif p.name == "lde" then st.msg = "cannot kill the desktop"
        elseif FS.uid ~= 0 and p.uid ~= FS.uid then st.msg = "permission denied"
        else
          if K.onKill then K.onKill(p) end
          K.procs[p.pid] = nil
          st.msg = "killed " .. p.pid .. " " .. p.name
        end
      end
    elseif ev == "char" and (a == "r" or a == "R") then
      st.msg = "list refreshed"
    elseif ev == "esc" then
      return "close"
    end
  end,
  mouse = function(st, ev, cx, cy, x, y, w, h)
    if ev ~= "down" then return end
    if cy >= 38 then
      local r = floor((cy - 38) / 11) + 1
      local pids = {}
      for pid in pairs(K.procs) do pids[#pids + 1] = pid end
      table.sort(pids)
      if r >= 1 and r <= #pids then
        st.sel = r
        st.msg = ""
      end
    end
  end,
  draw = function(gc, st, x, y, w, h)
    fill(gc, C.panel, x, y, w, h)
    local pids = {}
    for pid in pairs(K.procs) do pids[#pids + 1] = pid end
    table.sort(pids)
    if st.sel > #pids then st.sel = #pids end
    if st.sel < 1 then st.sel = 1 end
    local kb = floor(luaMemKB())
    text(gc, C.white, "Processes: " .. #pids, x + 6, y + 4, "b", 9)
    textRight(gc, C.dim, "Mem " .. kb .. " KB / 64 MB", x + w - 6, y + 5, "r", 8)
    local bw = w - 12
    fill(gc, C.panel2, x + 6, y + 16, bw, 5)
    local used = floor(bw * kb / 65536)
    if used < 1 then used = 1 end
    if used > bw then used = bw end
    fill(gc, C.accent, x + 6, y + 16, used, 5)
    fill(gc, {12, 16, 26}, x + 4, y + 26, w - 8, h - 26 - 14)
    frame(gc, C.edge, x + 4, y + 26, w - 8, h - 26 - 14)
    text(gc, C.dim, "  PID USER    STAT   RSS COMMAND", x + 8, y + 28, "r", 7)
    local rows = floor((h - 26 - 14 - 13) / 11)
    if rows < 1 then rows = 1 end
    local first = 1
    if st.sel > rows then first = st.sel - rows + 1 end
    for r = 0, rows - 1 do
      local i = first + r
      local p = K.procs[pids[i]]
      if not p then break end
      local ry = y + 39 + r * 11
      if i == st.sel then fill(gc, C.sel, x + 5, ry - 1, w - 10, 11) end
      local ln = string.format("%5d %-7s %-4s %5d %s", floor(p.pid), string.sub(p.user, 1, 7), "S", floor(900 + p.pid * 37), p.cmd)
      text(gc, i == st.sel and C.white or C.text, fitText(gc, ln, w - 16, "r", 8), x + 8, ry, "r", 8)
    end
    local fy = y + h - 11
    if st.msg ~= "" then
      text(gc, C.ok, fitText(gc, st.msg, w - 12, "r", 8), x + 6, fy, "r", 8)
    else
      text(gc, C.dim, "K kill  R refresh  ESC close", x + 6, fy, "r", 8)
    end
  end,
})

--//////// Logs app ////////

defApp({
  id = "logs", name = "Logs", w = 264, h = 164, minW = 180, minH = 90,
  new = function()
    return { scroll = 0, msg = "" }
  end,
  key = function(st, ev, a)
    if ev == "arrow" then
      if a == "up" then st.scroll = st.scroll - 1
      elseif a == "down" then st.scroll = st.scroll + 1 end
      if st.scroll < 0 then st.scroll = 0 end
      st.msg = ""
    elseif ev == "char" then
      local c = string.lower(a)
      if c == "s" then
        local home = K.session.home or "/home/user"
        local ok, err = fs.write(home .. "/dmesg.log", table.concat(K.logs, "\n") .. "\n")
        if ok then
          fsSave()
          st.msg = "saved " .. home .. "/dmesg.log"
        else
          st.msg = tostring(err)
        end
      elseif c == "g" then
        st.scroll = 0
        st.msg = ""
      end
    elseif ev == "esc" then
      return "close"
    end
  end,
  mouse = function(st, ev, cx, cy, x, y, w, h)
    if ev ~= "down" then return end
    if cy < 15 then return end
    if cy < h * 0.45 then st.scroll = st.scroll - 3
    else st.scroll = st.scroll + 3 end
    if st.scroll < 0 then st.scroll = 0 end
  end,
  draw = function(gc, st, x, y, w, h)
    fill(gc, {12, 15, 22}, x, y, w, h)
    fill(gc, C.panel, x, y, w, 15)
    fill(gc, C.edge, x, y + 14, w, 1)
    text(gc, C.white, "System log", x + 6, y + 3, "b", 8)
    textRight(gc, C.dim, #K.logs .. " lines", x + w - 6, y + 4, "r", 8)
    local cols = floor((w - 12) / 4.4)
    if cols < 20 then cols = 20 end
    local all = {}
    for i = 1, #K.logs do
      local wl = wrapText(K.logs[i], cols)
      for k = 1, #wl do all[#all + 1] = wl[k] end
    end
    local rows = floor((h - 15 - 12) / 10)
    if rows < 1 then rows = 1 end
    local maxScroll = #all - rows
    if maxScroll < 0 then maxScroll = 0 end
    if st.scroll > maxScroll then st.scroll = maxScroll end
    if st.scroll < 0 then st.scroll = 0 end
    for r = 0, rows - 1 do
      local ln = all[st.scroll + r + 1]
      if not ln then break end
      local col = C.text
      if string.find(ln, "session", 1, true) or string.find(ln, "lde:", 1, true) then col = C.accent end
      text(gc, col, ln, x + 5, y + 18 + r * 10, "r", 8)
    end
    local fy = y + h - 11
    if st.msg ~= "" then
      text(gc, C.ok, fitText(gc, st.msg, w - 12, "r", 8), x + 6, fy, "r", 8)
    else
      text(gc, C.dim, "arrows/click scroll  G top  S save  ESC close", x + 6, fy, "r", 8)
    end
  end,
})

--//////// Settings app ////////

local SET_ROWS = { "Save disk image", "Change resolution", "Format disk", "Log out", "Reboot", "Power off" }
local SET_KEYS = { "S", "R", "F", "", "", "" }

local function setRowRect(i, w)
  return 8, 80 + (i - 1) * 14, w - 16, 13
end

local function settingsDoResolution(st, text)
  text = trim(text)
  if text == "auto" or text == "native" then
    applyResolution(nil)
    st.msg = "resolution: " .. resolutionLabel()
    return
  end
  local w, h = string.match(text, "^(%d+)[xX%*](%d+)$")
  if not w then
    st.msg = "bad format: use WxH like 424x282"
    return
  end
  local ok, err = applyResolution(tonumber(w), tonumber(h))
  if ok then st.msg = "resolution: " .. resolutionLabel()
  else st.msg = tostring(err) end
end

local function settingsFormat(st)
  if FS.uid ~= 0 then
    st.msg = "need root (su root in Terminal)"
    return
  end
  fsFormat()
  SH.loadPkgs()
  applyResolution(nil)
  local ok, err = fsSave()
  st.msg = ok and "disk formatted" or tostring(err)
end

local function settingsAct(st, i)
  if i == 1 then
    local ok, err = fsSave()
    st.msg = ok and "disk image saved" or tostring(err)
  elseif i == 2 then
    st.prompt = { text = V.w .. "x" .. V.h }
    st.msg = ""
  elseif i == 3 then
    if FS.uid ~= 0 then st.msg = "need root (su root in Terminal)" else st.confirm = true end
  elseif i == 4 then
    return { action = "logout" }
  elseif i == 5 then
    return { action = "reboot" }
  elseif i == 6 then
    return { action = "poweroff" }
  end
end

defApp({
  id = "settings", name = "Settings", w = 252, h = 176, minW = 200, minH = 150,
  new = function()
    return { confirm = false, msg = "", prompt = nil }
  end,
  key = function(st, ev, a)
    if st.prompt then
      local p = st.prompt
      if ev == "char" then
        if #p.text < 16 and string.match(a, "^[%w]$") then p.text = p.text .. a end
      elseif ev == "back" then
        p.text = string.sub(p.text, 1, -2)
      elseif ev == "esc" then
        st.prompt = nil
        st.msg = "resolution unchanged"
      elseif ev == "enter" then
        st.prompt = nil
        settingsDoResolution(st, p.text)
      end
      return
    end
    if st.confirm then
      st.confirm = false
      if ev == "char" and (a == "y" or a == "Y") then
        settingsFormat(st)
      else
        st.msg = "format cancelled"
      end
      return
    end
    if ev == "char" then
      local c = string.lower(a)
      if c == "s" then
        settingsAct(st, 1)
      elseif c == "r" then
        st.prompt = { text = V.w .. "x" .. V.h }
        st.msg = ""
      elseif c == "f" then
        settingsAct(st, 3)
      end
    elseif ev == "esc" then
      return "close"
    end
  end,
  mouse = function(st, ev, cx, cy, x, y, w, h)
    if ev ~= "down" then return end
    if st.prompt then return end
    if st.confirm then
      local by = h - 20
      if cy >= by and cy <= by + 13 then
        if cx >= 8 and cx <= 56 then
          st.confirm = false
          settingsFormat(st)
        elseif cx >= 62 and cx <= 110 then
          st.confirm = false
          st.msg = "format cancelled"
        end
      end
      return
    end
    for i = 1, #SET_ROWS do
      local bx, by, bw, bh = setRowRect(i, w)
      if cx >= bx and cx <= bx + bw and cy >= by and cy <= by + bh then
        return settingsAct(st, i)
      end
    end
  end,
  draw = function(gc, st, x, y, w, h)
    fill(gc, C.panel, x, y, w, h)
    text(gc, C.white, "Lunix 1.3 (Real Boy)", x + 10, y + 3, "b", 11)
    local files, dirs, nproc = 0, 0, 0
    for _, n in pairs(FS.nodes) do
      if n.d then dirs = dirs + 1 else files = files + 1 end
    end
    for _ in pairs(K.procs) do nproc = nproc + 1 end
    local nusers = #userRows()
    local lines = {
      "Kernel " .. K.version .. "  Lua " .. _VERSION .. "  LDE 1.3",
      K.session.user .. "@" .. K.hostname .. " (" .. (FS.uid == 0 and "root" or "user") .. ")  mem " .. string.format("%.0f", luaMemKB()) .. " KB",
      "Disk " .. sizeStr(FS.used) .. " / " .. sizeStr(FS.limit) .. "  " .. files .. " files  " .. dirs .. " dirs",
      "Image " .. sizeStr(FS.persisted) .. " / " .. sizeStr(MAX_CHUNKS * DISK_CHUNK) .. "  ps " .. nproc .. "  users " .. nusers,
      "Screen " .. resolutionLabel(),
      "Window " .. floor(PW) .. "x" .. floor(PH) .. "  up " .. fmtClock(uptimeSec()),
    }
    for i = 1, #lines do
      local col = C.text
      if i == 5 then col = C.accent end
      text(gc, col, fitText(gc, lines[i], w - 20, "r", 8), x + 10, y + 16 + (i - 1) * 10, "r", 8)
    end
    for i = 1, #SET_ROWS do
      local bx, by, bw, bh = setRowRect(i, w)
      fill(gc, C.panel2, x + bx, y + by, bw, bh)
      frame(gc, C.edge, x + bx, y + by, bw, bh)
      local col = C.text
      if i == 3 then col = C.warn end
      text(gc, col, SET_ROWS[i], x + bx + 6, y + by + 2, "r", 8)
      if i == 2 then
        textRight(gc, C.dim, V.w .. "x" .. V.h, x + bx + bw - 20, y + by + 3, "r", 8)
      end
      if SET_KEYS[i] ~= "" then
        textRight(gc, C.dim, SET_KEYS[i], x + bx + bw - 6, y + by + 3, "r", 8)
      end
    end
    local m = st.msg
    if m == "" and FS.saveMsg ~= "" then m = FS.saveMsg end
    local fy = y + h - 11
    if m ~= "" then
      text(gc, C.ok, fitText(gc, m, w - 12, "r", 8), x + 8, fy, "r", 8)
    else
      text(gc, C.dim, "S save  R resolution  F format", x + 8, fy, "r", 8)
    end
    if st.prompt then
      local p = st.prompt
      fill(gc, C.bg2, x + 4, y + h - 36, w - 8, 32)
      frame(gc, C.accent, x + 4, y + h - 36, w - 8, 32)
      text(gc, C.text, "Resolution: WxH (250..476 x 185..316) or auto", x + 9, y + h - 33, "r", 7)
      fill(gc, C.panel2, x + 9, y + h - 20, w - 18, 12)
      frame(gc, C.edge, x + 9, y + h - 20, w - 18, 12)
      text(gc, C.white, fitTail(gc, p.text .. "_", w - 24, "r", 8), x + 12, y + h - 18, "r", 8)
    elseif st.confirm then
      fill(gc, {58, 24, 24}, x + 2, y + h - 44, w - 4, 40)
      frame(gc, C.danger, x + 2, y + h - 44, w - 4, 40)
      textCenter(gc, C.white, "Format the disk? All files will be lost.", x + w / 2, y + h - 40, "b", 8)
      fill(gc, C.danger, x + 8, y + h - 20, 48, 13)
      textCenter(gc, C.white, "Yes", x + 32, y + h - 18, "b", 9)
      fill(gc, C.panel2, x + 62, y + h - 20, 48, 13)
      frame(gc, C.edge, x + 62, y + h - 20, 48, 13)
      textCenter(gc, C.text, "No", x + 86, y + h - 18, "b", 9)
    end
  end,
})

--//////// Desktop state and drawing ////////

local G = {
  mode = "boot", bootT = 0, sel = 1, menu = false, menuSel = 1, power = false,
  windows = {}, focus = nil, drag = nil, capture = nil,
  mx = 0, my = 0, mouseSeen = false, shownSec = -1, pending = nil,
  login = { user = "", pass = "", field = "user", err = "" },
  lastIcon = { idx = 0, t = 0 }, lastTitle = { win = nil, t = 0 },
  drawErr = nil,
}

local function redraw()
  platform.window:invalidate()
end

--//////// Resolution management ////////

local function saveResolutionCfg()
  local old = FS.uid
  FS.uid = 0
  fs.write("/etc/lde.conf", "resolution=" .. (V.custom and (V.w .. "x" .. V.h) or "auto") .. "\n")
  FS.uid = old
  fsSave()
end

local function updateView()
  if not V.custom then
    local w, h = PW, PH
    if w > RES_MAX_W then w = RES_MAX_W end
    if h > RES_MAX_H then h = RES_MAX_H end
    if w < RES_MIN_W and PW >= RES_MIN_W then w = RES_MIN_W end
    if h < RES_MIN_H and PH >= RES_MIN_H then h = RES_MIN_H end
    V.w, V.h = w, h
  end
  W, H = V.w, V.h
  local s = PW / W
  local sy = PH / H
  if sy < s then s = sy end
  if s > 3 then s = 3 end
  if s <= 0 then s = 1 end
  VS.s = s
  VS.ox = floor((PW - W * s) / 2)
  VS.oy = floor((PH - H * s) / 2)
end

local function loadResolutionCfg()
  V.custom = false
  V.loaded = true
  local old = FS.uid
  FS.uid = 0
  local txt = fs.read("/etc/lde.conf") or ""
  FS.uid = old
  local mode = string.match(txt, "resolution=([^\r\n]+)")
  if mode and mode ~= "auto" then
    local w, h = string.match(mode, "^(%d+)[xX%*](%d+)$")
    if w then
      V.w, V.h = clampRes(w, h)
      V.custom = true
    end
  end
  updateView()
end

local function clampWindows()
  for i = 1, #G.windows do
    local win = G.windows[i]
    if win.max then win.x, win.y, win.w, win.h = 0, 0, W, H - TH end
    local minW = win.def.minW or 140
    local minH = win.def.minH or 70
    if win.w > W - 2 then win.w = math.max(minW, W - 2) end
    if win.h > H - PB - TH - 2 then win.h = math.max(minH, H - PB - TH - 2) end
    if win.x + win.w > W then win.x = W - win.w end
    if win.x < 0 then win.x = 0 end
    if win.y + TH + win.h > H - PB then win.y = H - PB - TH - win.h end
    if win.y < 0 then win.y = 0 end
  end
end

applyResolution = function(w, h)
  if w == nil or w == "auto" then
    V.custom = false
    V.loaded = true
    updateView()
    saveResolutionCfg()
  else
    w = tonumber(w)
    h = tonumber(h)
    if not w or not h then return false, "use WxH, for example 424x282" end
    if w < RES_MIN_W or w > RES_MAX_W or h < RES_MIN_H or h > RES_MAX_H then
      return false, "range " .. RES_MIN_W .. ".." .. RES_MAX_W .. " x " .. RES_MIN_H .. ".." .. RES_MAX_H
    end
    V.w, V.h = floor(w), floor(h)
    V.custom = true
    V.loaded = true
    updateView()
    saveResolutionCfg()
  end
  clampWindows()
  redraw()
  return true
end

resolutionLabel = function()
  return V.w .. "x" .. V.h .. (V.custom and " custom " or " auto ") .. floor(VS.s * 100 + 0.5) .. "%"
end

local function appTitle(def, st)
  local t = def.title
  if type(t) == "function" then t = t(st) end
  return t or def.name
end

local function winTitle(win)
  return appTitle(win.def, win.st)
end

local ICON_COLS = 3

local function iconLayout()
  local n = #appList
  if n < 1 then n = 1 end
  local rows = ceil(n / ICON_COLS)
  local cw = floor(W / ICON_COLS)
  local ch = floor((H - PB - 4) / rows)
  if ch > 56 then ch = 56 end
  return cw, ch
end

local function iconRect(i)
  local cw, ch = iconLayout()
  local col = (i - 1) % ICON_COLS
  local row = floor((i - 1) / ICON_COLS)
  return col * cw + 2, 4 + row * ch, cw - 4, ch - 2
end

local function drawWallpaper(gc)
  local areaH = H - PB
  local bands = 14
  for i = 0, bands - 1 do
    local t = i / (bands - 1)
    local col = {
      floor(C.wall1[1] + (C.wall2[1] - C.wall1[1]) * t),
      floor(C.wall1[2] + (C.wall2[2] - C.wall1[2]) * t),
      floor(C.wall1[3] + (C.wall2[3] - C.wall1[3]) * t),
    }
    local y0 = floor(i * areaH / bands)
    local y1 = floor((i + 1) * areaH / bands)
    fill(gc, col, 0, y0, W, y1 - y0 + 1)
  end
  for i = 1, 30 do
    local sx = (i * 73 + 17) % W
    local sy = (i * 41 + 7) % (areaH - 12)
    local bright = 70 + (i * 13) % 60
    fill(gc, {bright, bright + 10, bright + 24}, sx, sy, 1, 1)
  end
  -- crescent moon
  local mx, my = W - 58, 30
  arcFill(gc, {200, 214, 226}, mx - 20, my - 20, 40, 40)
  arcFill(gc, {34, 76, 100}, mx - 10, my - 24, 38, 38)
  textRight(gc, {150, 186, 196}, "Lunix 1.3", W - 8, areaH - 14, "b", 8)
end

local function drawIcon(gc, id, x, y)
  if id == "files" then
    fill(gc, {238, 190, 64}, x + 2, y + 6, 12, 5)
    fill(gc, {250, 208, 84}, x + 1, y + 9, 30, 19)
    fill(gc, {224, 174, 52}, x + 1, y + 26, 30, 2)
    frame(gc, {132, 98, 26}, x + 1, y + 9, 30, 19)
  elseif id == "editor" then
    fill(gc, {244, 246, 250}, x + 6, y + 1, 20, 29)
    frame(gc, {150, 160, 178}, x + 6, y + 1, 20, 29)
    fill(gc, {86, 156, 255}, x + 9, y + 6, 14, 2)
    fill(gc, {150, 160, 178}, x + 9, y + 11, 14, 1)
    fill(gc, {150, 160, 178}, x + 9, y + 15, 14, 1)
    fill(gc, {150, 160, 178}, x + 9, y + 19, 10, 1)
    fill(gc, {150, 160, 178}, x + 9, y + 23, 12, 1)
  elseif id == "calc" then
    fill(gc, {40, 46, 62}, x + 4, y + 1, 24, 30)
    frame(gc, {120, 132, 160}, x + 4, y + 1, 24, 30)
    fill(gc, {150, 210, 170}, x + 7, y + 4, 18, 6)
    for r = 0, 2 do
      for c = 0, 2 do
        fill(gc, {200, 208, 224}, x + 7 + c * 6, y + 13 + r * 5, 5, 4)
      end
    end
  elseif id == "terminal" then
    fill(gc, {10, 12, 16}, x + 2, y + 3, 28, 26)
    frame(gc, {90, 102, 128}, x + 2, y + 3, 28, 26)
    line(gc, {96, 214, 140}, x + 6, y + 7, x + 10, y + 10)
    line(gc, {96, 214, 140}, x + 6, y + 13, x + 10, y + 10)
    fill(gc, {96, 214, 140}, x + 13, y + 14, 8, 2)
  elseif id == "paint" then
    fill(gc, {244, 246, 250}, x + 3, y + 3, 26, 26)
    frame(gc, {150, 160, 178}, x + 3, y + 3, 26, 26)
    fill(gc, {235, 90, 90}, x + 7, y + 8, 5, 5)
    fill(gc, {246, 184, 82}, x + 16, y + 6, 5, 5)
    fill(gc, {96, 214, 140}, x + 20, y + 15, 5, 5)
    fill(gc, {86, 156, 255}, x + 10, y + 18, 5, 5)
    fill(gc, {200, 140, 255}, x + 15, y + 21, 5, 5)
  elseif id == "monitor" then
    fill(gc, {16, 20, 30}, x + 2, y + 3, 28, 26)
    frame(gc, {90, 102, 128}, x + 2, y + 3, 28, 26)
    fill(gc, {96, 214, 140}, x + 5, y + 8, 15, 2)
    fill(gc, {86, 156, 255}, x + 5, y + 13, 21, 2)
    fill(gc, {246, 184, 82}, x + 5, y + 18, 10, 2)
    fill(gc, {235, 90, 90}, x + 5, y + 23, 17, 2)
  elseif id == "logs" then
    fill(gc, {244, 246, 250}, x + 6, y + 1, 20, 29)
    frame(gc, {150, 160, 178}, x + 6, y + 1, 20, 29)
    fill(gc, {120, 132, 158}, x + 9, y + 5, 14, 1)
    fill(gc, {120, 132, 158}, x + 9, y + 9, 14, 1)
    fill(gc, {235, 90, 90}, x + 9, y + 13, 14, 1)
    fill(gc, {120, 132, 158}, x + 9, y + 17, 10, 1)
    fill(gc, {120, 132, 158}, x + 9, y + 21, 12, 1)
  elseif id == "settings" then
    for i = 0, 2 do
      local yy = y + 9 + i * 8
      fill(gc, {150, 162, 186}, x + 4, yy, 24, 2)
    end
    fill(gc, {86, 156, 255}, x + 9, y + 6, 6, 8)
    fill(gc, {96, 214, 140}, x + 18, y + 14, 6, 8)
    fill(gc, {246, 184, 82}, x + 12, y + 22, 6, 8)
  end
end

local function drawDesktopIcons(gc)
  for i = 1, #appList do
    local def = appList[i]
    local x, y, iw, ih = iconRect(i)
    local selected = (i == G.sel)
    if selected then
      fill(gc, {30, 56, 64}, x, y, iw, ih)
      frame(gc, C.accent, x, y, iw, ih)
    end
    local ix = x + floor((iw - 32) / 2)
    drawIcon(gc, def.id, ix, y + 3)
    textCenter(gc, selected and C.white or C.text, def.name, x + iw / 2, y + 37, selected and "b" or "r", 8)
  end
end

local function panelSlots()
  local slots = {}
  local n = #G.windows
  if n == 0 then return slots end
  local x0, x1 = 46, W - 72
  local avail = x1 - x0
  local tw = floor(avail / n)
  if tw > 78 then tw = 78 end
  if tw < 28 then tw = 28 end
  local maxn = floor(avail / (tw + 2))
  if maxn < 1 then maxn = 1 end
  local shown = n
  if shown > maxn then shown = maxn end
  for i = 1, shown do
    slots[#slots + 1] = { win = G.windows[i], x = x0 + (i - 1) * (tw + 2), w = tw - 2 }
  end
  return slots, n - shown
end

local function drawPanel(gc)
  local py = H - PB
  fill(gc, C.panel, 0, py, W, PB)
  fill(gc, C.edge, 0, py, W, 1)
  local btn = { 28, 40, 58 }
  if G.menu then btn = C.accent2 end
  fill(gc, btn, 2, py + 2, 42, PB - 4)
  fill(gc, C.accent, 6, py + 6, 7, 7)
  text(gc, C.white, "Lunix", 16, py + 5, "b", 8)
  local slots, extra = panelSlots()
  for i = 1, #slots do
    local s = slots[i]
    local win = s.win
    local active = (win == G.focus) and not win.min
    local bg = active and C.titleOn or C.panel2
    fill(gc, bg, s.x, py + 2, s.w, PB - 4)
    if active then frame(gc, C.accent, s.x, py + 2, s.w, PB - 4) end
    local col = active and C.white or (win.min and C.dim or C.text)
    text(gc, col, fitText(gc, winTitle(win), s.w - 6, "r", 8), s.x + 3, py + 5, "r", 8)
  end
  if extra and extra > 0 then
    textRight(gc, C.dim, "+" .. extra, W - 74, py + 5, "r", 8)
  end
  if #G.windows == 0 then
    text(gc, C.dim, "Desktop  -  ESC = menu", 52, py + 5, "r", 8)
  end
  local sec = G.shownSec
  if sec < 0 then sec = uptimeSec() end
  fill(gc, C.panel2, W - 68, py + 2, 44, PB - 4)
  textCenter(gc, C.dim, "UP " .. fmtClock(sec), W - 46, py + 5, "r", 8)
  -- Shutdown button (power icon) at the right end of the panel
  local pbg = G.power and {150, 54, 54} or {78, 32, 38}
  fill(gc, pbg, W - 21, py + 2, 19, PB - 4)
  if G.power then frame(gc, C.warn, W - 21, py + 2, 19, PB - 4) end
  local cx, cy = W - 12, py + floor(PB / 2)
  frame(gc, C.white, cx - 4, cy - 3, 8, 8)
  fill(gc, pbg, cx - 1, cy - 5, 3, 5)
  fill(gc, C.white, cx, cy - 5, 1, 5)
end

local function menuItems()
  local items = {}
  for i = 1, #appList do
    items[#items + 1] = { label = appList[i].name, action = { action = "launch", id = appList[i].id } }
  end
  items[#items + 1] = { sep = true }
  items[#items + 1] = { label = "Log out", action = { action = "logout" } }
  items[#items + 1] = { label = "Reboot", action = { action = "reboot" } }
  items[#items + 1] = { label = "Power off", action = { action = "poweroff" } }
  return items
end

local MENU_W = 124

local function menuGeom()
  local items = menuItems()
  local maxh = H - PB - 6
  local rowh = floor((maxh - 19) / #items)
  if rowh > 14 then rowh = 14 end
  if rowh < 9 then rowh = 9 end
  local mh = 15 + #items * rowh + 4
  return 2, H - PB - mh, MENU_W, mh, items, rowh
end

local function drawMenu(gc)
  local mx, my, mw, mh, items, rowh = menuGeom()
  fill(gc, C.panel, mx, my, mw, mh)
  frame(gc, C.accent, mx, my, mw, mh)
  fill(gc, C.accent2, mx + 1, my + 1, mw - 2, 13)
  text(gc, C.white, "Lunix 1.3", mx + 6, my + 3, "b", 8)
  textRight(gc, C.white, K.session.user, mx + mw - 6, my + 3, "r", 8)
  local sel = 0
  for i = 1, #items do if not items[i].sep then sel = sel + 1; if sel == G.menuSel then items[i].sel = true end end end
  for i = 1, #items do
    local it = items[i]
    local ry = my + 15 + (i - 1) * rowh
    local ty = ry + floor((rowh - 10) / 2)
    if ty < ry then ty = ry end
    if it.sep then
      fill(gc, C.edge, mx + 6, ry + floor(rowh / 2), mw - 12, 1)
    else
      if it.sel then fill(gc, C.sel, mx + 3, ry, mw - 6, rowh - 1) end
      fill(gc, it.sel and C.accent or C.dim, mx + 8, ry + floor(rowh / 2) - 2, 4, 4)
      text(gc, it.sel and C.white or C.text, it.label, mx + 17, ty, it.sel and "b" or "r", 8)
    end
  end
end

local BOOT_LINES = {
  "[    0.000000] Lunix version 1.3.0-lunix (builder@nspire) #1",
  "[    0.000000] Command line: root=/dev/ram0 rw quiet",
  "[    0.004000] TI-Nspire Lua virtual machine ready",
  "[    0.006000] RAM disk: 64 MB, 6000-byte save chunks",
  "[    0.010000] Host: nspire (TI-Nspire CX, ARM)",
  "[    0.020000] mounting devtmpfs on /dev",
  "[    0.021000] mounting proc on /proc",
  "[    0.023000] mounting tmpfs on /tmp",
  "[    0.030000] root filesystem mounted (ramfs, rw)",
  "[    0.041000] udevd[2]: started device manager",
  "[    0.052000] syslogd[3]: started system logger",
  "[    0.060000] init[1]: starting local services ...",
  "[    0.071000] init[1]: loading userland from /etc",
  "[    0.080000] lunix login: starting login manager",
  "",
  "Lunix 1.3 (Real Boy)  nspire tty1",
}

local function drawBoot(gc)
  fill(gc, C.black, 0, 0, W, H)
  local shown = 1 + floor(G.bootT * 1.6)
  if shown > #BOOT_LINES then shown = #BOOT_LINES end
  for i = 1, shown do
    local l = BOOT_LINES[i]
    local col = C.accent
    if string.sub(l, 1, 1) ~= "[" then col = C.white end
    if l ~= "" then text(gc, col, l, 5, 5 + (i - 1) * 12, "r", 8) end
  end
  if G.bootT > 5 then textRight(gc, C.dim, "ENTER = skip", W - 6, H - 12, "r", 7) end
end

local function loginRect(who)
  local pw, ph = 214, 128
  local px, py = floor((W - pw) / 2), floor((H - ph) / 2)
  if who == "user" then return px + 56, py + 34, 148, 15 end
  if who == "pass" then return px + 56, py + 54, 148, 15 end
  if who == "button" then return px + 56, py + 75, 64, 15 end
  return px, py, pw, ph
end

local function drawLogin(gc)
  local bands = 10
  for i = 0, bands - 1 do
    local t = i / (bands - 1)
    local col = { floor(14 - 8 * t), floor(30 - 20 * t), floor(46 - 28 * t) }
    local y0 = floor(i * (H - PB) / bands)
    local y1 = floor((i + 1) * (H - PB) / bands)
    fill(gc, col, 0, y0, W, y1 - y0 + 1)
  end
  fill(gc, {6, 10, 18}, 0, H - PB, W, PB)
  local px, py, pw, ph = loginRect("panel")
  fill(gc, C.panel, px, py, pw, ph)
  frame(gc, C.accent, px, py, pw, ph)
  fill(gc, C.accent2, px + 1, py + 1, pw - 2, 16)
  text(gc, C.white, "Lunix 1.3 (Real Boy)", px + 8, py + 4, "b", 9)
  textRight(gc, C.white, "tty1", px + pw - 8, py + 5, "r", 8)
  local lg = G.login
  text(gc, C.text, "login:", px + 10, py + 38, "r", 9)
  local ux, uy, uw, uh = loginRect("user")
  fill(gc, {12, 16, 26}, ux, uy, uw, uh)
  frame(gc, lg.field == "user" and C.accent or C.edge, ux, uy, uw, uh)
  local us = lg.user
  if lg.field == "user" then us = us .. "_" end
  text(gc, C.white, fitTail(gc, us, uw - 8, "r", 9), ux + 4, uy + 2, "r", 9)
  text(gc, C.text, "password:", px + 10, py + 58, "r", 8)
  local fx, fy, fw, fh = loginRect("pass")
  fill(gc, {12, 16, 26}, fx, fy, fw, fh)
  frame(gc, lg.field == "pass" and C.accent or C.edge, fx, fy, fw, fh)
  local ps = string.rep("*", #lg.pass)
  if lg.field == "pass" then ps = ps .. "_" end
  text(gc, C.white, ps, fx + 4, fy + 2, "r", 9)
  local bx, by, bw, bh = loginRect("button")
  fill(gc, C.accent2, bx, by, bw, bh)
  frame(gc, C.accent, bx, by, bw, bh)
  textCenter(gc, C.white, "Log in", bx + bw / 2, by + 3, "b", 8)
  if lg.err ~= "" then text(gc, C.danger, lg.err, px + 126, py + 78, "r", 8) end
  local names = {}
  local rows = userRows()
  for i = 1, #rows do names[#names + 1] = rows[i][1] end
  local acc = "accounts:  "
  for i = 1, #names do
    acc = acc .. names[i] .. (i < #names and "  " or "")
  end
  textCenter(gc, C.dim, fitText(gc, acc, pw - 20, "r", 8), px + pw / 2, py + 98, "r", 8)
  textCenter(gc, C.dim, "TAB = next field   ENTER = log in", px + pw / 2, py + 110, "r", 7)
end

local function powerGeom()
  local w, h = 122, 46
  local px, py = W - w - 2, H - PB - h - 2
  return px, py, w, h, px + 6, py + 26, 60, 15, px + 70, py + 26, 46, 15
end

local function drawPowerDialog(gc)
  local px, py, w, h, sx, sy, sw, sh, cx, cy, cw, ch = powerGeom()
  fill(gc, {4, 6, 10}, px + 2, py + 2, w, h)
  fill(gc, C.panel, px, py, w, h)
  frame(gc, C.danger, px, py, w, h)
  text(gc, C.white, "Power off the computer?", px + 8, py + 7, "b", 8)
  fill(gc, C.danger, sx, sy, sw, sh)
  frame(gc, C.warn, sx, sy, sw, sh)
  textCenter(gc, C.white, "Shut down", sx + sw / 2, sy + 3, "b", 8)
  fill(gc, C.panel2, cx, cy, cw, ch)
  frame(gc, C.edge, cx, cy, cw, ch)
  textCenter(gc, C.text, "Cancel", cx + cw / 2, cy + 3, "b", 8)
end

local function drawShutdown(gc)
  fill(gc, C.black, 0, 0, W, H)
  textCenter(gc, C.accent, "Lunix 1.3", W / 2, 62, "b", 16)
  textCenter(gc, C.white, "System halted.", W / 2, 92, "b", 11)
  textCenter(gc, C.dim, "It is now safe to turn off your calculator.", W / 2, 112, "r", 8)
  textCenter(gc, C.dim, "Press ENTER to start again.", W / 2, 130, "r", 8)
end

--//////// Window manager ////////

local BTN = 13

local function winBtnRect(win, i)
  return win.x + win.w - (4 - i) * 14, win.y + 1, BTN, BTN
end

local function wmFocus(win)
  if not win then G.focus = nil return end
  for i = 1, #G.windows do
    if G.windows[i] == win then
      table.remove(G.windows, i)
      G.windows[#G.windows + 1] = win
      break
    end
  end
  G.focus = win
end

local function wmTopNonMin()
  for i = #G.windows, 1, -1 do
    if not G.windows[i].min then return G.windows[i] end
  end
  return nil
end

local function wmOpen(id, arg)
  local def = appById[id]
  if not def then return nil end
  local ok, st = pcall(def.new, arg)
  if not ok or not st then
    G.drawErr = tostring(st)
    if not ok then return nil end
  end
  local w = def.w or 252
  local h = def.h or 150
  if w > W - 4 then w = W - 4 end
  if h > H - PB - TH - 4 then h = H - PB - TH - 4 end
  if w < (def.minW or 140) and w < W - 4 then w = math.min(def.minW or 140, W - 4) end
  if h < (def.minH or 70) and h < H - PB - TH - 4 then h = math.min(def.minH or 70, H - PB - TH - 4) end
  local n = #G.windows
  local x = 6 + (n % 5) * 10
  local y = 4 + (n % 5) * 8
  if x + w > W - 2 then x = W - 2 - w end
  if x < 2 then x = 2 end
  if y + TH + h > H - PB - 2 then y = H - PB - 2 - TH - h end
  if y < 0 then y = 0 end
  local win = { id = id, def = def, st = st, x = x, y = y, w = w, h = h, min = false, max = false, restore = nil }
  G.windows[#G.windows + 1] = win
  G.focus = win
  G.menu = false
  klog("lde: open " .. def.name)
  return win
end

local function wmClose(win)
  if not win then return end
  if win.def.leave then pcall(win.def.leave, win.st) end
  for i = 1, #G.windows do
    if G.windows[i] == win then table.remove(G.windows, i) break end
  end
  if G.focus == win then G.focus = wmTopNonMin() end
  if G.capture == win then G.capture = nil end
  if G.drag and G.drag.win == win then G.drag = nil end
  redraw()
end

local function winAt(x, y)
  for i = #G.windows, 1, -1 do
    local win = G.windows[i]
    if not win.min then
      if x >= win.x and x <= win.x + win.w and y >= win.y and y <= win.y + TH + win.h then
        return win
      end
    end
  end
  return nil
end

-- Maximize fills the whole screen (fullscreen): the panel is hidden.
local function wmToggleMax(win)
  if win.max then
    local r = win.restore or { x = 6, y = 4, w = 240, h = 150 }
    win.x, win.y, win.w, win.h = r.x, r.y, r.w, r.h
    win.max = false
    win.restore = nil
  else
    win.restore = { x = win.x, y = win.y, w = win.w, h = win.h }
    win.x, win.y, win.w, win.h = 0, 0, W, H - TH
    win.max = true
    G.power = false
  end
  redraw()
end

local function wmAction(win, r)
  if not r then return end
  if r == "close" then
    wmClose(win)
    return
  end
  if r == "capture" then return end
  if type(r) == "table" then
    local a = r.action
    if a == "launch" then
      wmOpen(r.id, r.arg)
    elseif a == "close" then
      wmClose(win)
    elseif a == "logout" then
      G.pending = "logout"
    elseif a == "reboot" then
      G.pending = "reboot"
    elseif a == "poweroff" then
      G.pending = "poweroff"
    end
  end
end

local function drawWindow(gc, win)
  local x, y, w, h = win.x, win.y, win.w, win.h
  local active = (win == G.focus)
  fill(gc, {4, 6, 10}, x + 2, y + 2, w + 1, TH + h + 1)
  fill(gc, C.panel, x, y, w, TH + h)
  fill(gc, active and C.titleOn or C.title, x, y, w, TH)
  fill(gc, active and C.accent or C.edge, x, y + TH - 1, w, 1)
  text(gc, active and C.white or C.dim, fitText(gc, winTitle(win), w - 48, "b", 8), x + 5, y + 4, "b", 8)
  if not win.min then
    local bc = active and C.white or C.dim
    local bx, by, bw, bh = winBtnRect(win, 3)
    line(gc, bc, bx + 3, by + 3, bx + 9, by + 9)
    line(gc, bc, bx + 9, by + 3, bx + 3, by + 9)
    bx, by = winBtnRect(win, 2)
    frame(gc, bc, bx + 3, by + 3, 7, 7)
    bx, by = winBtnRect(win, 1)
    line(gc, bc, bx + 3, by + 9, bx + 9, by + 9)
  end
  local ok, err = pcall(win.def.draw, gc, win.st, x, y + TH, w, h)
  if not ok then
    G.drawErr = tostring(err)
    fill(gc, {60, 20, 20}, x, y + TH, w, h)
    text(gc, C.white, fitText(gc, "app error: " .. tostring(err), w - 8, "r", 8), x + 4, y + TH + 4, "r", 8)
  end
  frame(gc, active and C.accent or C.edge, x, y, w, TH + h)
  if active and not win.max and w > 16 and h > 16 then
    local gx, gy = x + w - 8, y + TH + h - 8
    line(gc, C.dim, gx, gy + 5, gx + 5, gy)
    line(gc, C.dim, gx + 3, gy + 5, gx + 5, gy + 3)
  end
end

local function drawWindows(gc)
  for i = 1, #G.windows do
    local win = G.windows[i]
    if not win.min and not win.max then drawWindow(gc, win) end
  end
end

local function hasFullscreen()
  for i = 1, #G.windows do
    local win = G.windows[i]
    if not win.min and win.max then return true end
  end
  return false
end

local function drawFullscreen(gc)
  local top = nil
  for i = 1, #G.windows do
    local win = G.windows[i]
    if not win.min and win.max then
      if win == G.focus then top = win else drawWindow(gc, win) end
    end
  end
  if top then drawWindow(gc, top) end
end

local function drawPointer(gc)
  if not G.mouseSeen then return end
  local x, y = G.mx, G.my
  line(gc, C.black, x, y, x, y + 7)
  line(gc, C.black, x + 1, y + 1, x + 1, y + 7)
  line(gc, C.white, x - 1, y - 1, x - 1, y + 5)
  line(gc, C.white, x - 1, y - 1, x + 3, y + 3)
  line(gc, C.white, x - 1, y + 5, x + 1, y + 4)
end

--//////// Boot, login and session ////////

local function bootSystem()
  K.procs = {}
  K.nextPid = 1
  K.ttyN = 0
  K.logs = {}
  for i = 1, 14 do K.logs[i] = BOOT_LINES[i] end
  spawn("init", "/sbin/init", "root", 0)
  spawn("udevd", "/sbin/udevd", "root", 0)
  spawn("syslogd", "/sbin/syslogd", "root", 0)
  K.loginPid = spawn("login", "/bin/login", "root", 0)
  K.session = { user = "root", uid = 0, home = "/root" }
  FS.uid = 0
  G.windows = {}
  G.focus = nil
  G.drag = nil
  G.capture = nil
  G.menu = false
  G.sel = 1
  G.menuSel = 1
  G.pending = nil
  G.power = false
  if SH.loadPkgs then SH.loadPkgs() end
end

local function beginBoot()
  bootSystem()
  G.mode = "boot"
  G.bootT = 0
  G.shownSec = -1
  redraw()
end

local function gotoLogin()
  G.mode = "login"
  G.power = false
  G.login = { user = "", pass = "", field = "user", err = "" }
  G.bootT = 0
  redraw()
end

local function closeAllWindows()
  while #G.windows > 0 do
    wmClose(G.windows[#G.windows])
  end
end

local function startSession(u)
  reap(K.loginPid)
  K.session = { user = u.name, uid = u.uid, home = u.home }
  local pid = spawn("lde", "/usr/bin/lde", u.name, u.uid)
  K.procs[pid].tty = "tty1"
  K.session.pid = pid
  FS.uid = u.uid
  G.mode = "desktop"
  G.windows = {}
  G.focus = nil
  G.sel = 1
  G.menu = false
  G.menuSel = 1
  G.power = false
  G.shownSec = -1
  G.drawErr = nil
  klog("session opened for user " .. u.name)
  redraw()
end

local function attemptLogin()
  local lg = G.login
  local u = authCheck(lg.user, lg.pass)
  if not u then
    lg.err = "Login incorrect"
    lg.pass = ""
    lg.field = "pass"
    return
  end
  startSession(u)
end

local function doLogout()
  closeAllWindows()
  if K.session and K.session.pid then reap(K.session.pid) end
  if FS.dirty then fsSave() end
  klog("session closed")
  FS.uid = 0
  K.session = { user = "root", uid = 0, home = "/root" }
  K.loginPid = spawn("login", "/bin/login", "root", 0)
  gotoLogin()
end

local function doPoweroff()
  closeAllWindows()
  if K.session and K.session.pid then reap(K.session.pid) end
  if FS.dirty then fsSave() end
  G.mode = "shutdown"
  redraw()
end

--//////// Input handling ////////

K.onKill = function(proc)
  for i = 1, #G.windows do
    local win = G.windows[i]
    if win.st and win.st.pid == proc.pid then
      wmClose(win)
      return
    end
  end
end

local function processPending()
  local p = G.pending
  if not p then return end
  G.pending = nil
  if p == "logout" then doLogout()
  elseif p == "reboot" then beginBoot()
  elseif p == "poweroff" then doPoweroff() end
end

local function menuSelItem()
  local items = menuItems()
  local n = 0
  for i = 1, #items do
    if not items[i].sep then
      n = n + 1
      if n == G.menuSel then return items[i] end
    end
  end
  return nil
end

local function menuStep(dir)
  local items = menuItems()
  local total = 0
  for i = 1, #items do if not items[i].sep then total = total + 1 end end
  G.menuSel = G.menuSel + dir
  if G.menuSel < 1 then G.menuSel = total end
  if G.menuSel > total then G.menuSel = 1 end
end

local function menuRunSel()
  local it = menuSelItem()
  G.menu = false
  if it and it.action then wmAction(G.focus, it.action) end
end

local function desktopKey(ev, a)
  local n = #appList
  if ev == "arrow" then
    local idx = G.sel - 1
    local col, row = idx % ICON_COLS, floor(idx / ICON_COLS)
    local rows = ceil(n / ICON_COLS)
    if a == "left" then col = col - 1
    elseif a == "right" then col = col + 1
    elseif a == "up" then row = row - 1
    elseif a == "down" then row = row + 1 end
    if col < 0 then col = ICON_COLS - 1 end
    if col >= ICON_COLS then col = 0 end
    if row < 0 then row = rows - 1 end
    if row >= rows then row = 0 end
    local ni = row * ICON_COLS + col + 1
    if ni > n then ni = n end
    if ni < 1 then ni = 1 end
    G.sel = ni
  elseif ev == "enter" then
    if appList[G.sel] then wmOpen(appList[G.sel].id) end
  elseif ev == "esc" then
    G.menu = true
    G.menuSel = 1
    G.power = false
  end
  redraw()
end

local function loginKey(ev, a)
  local lg = G.login
  if ev == "char" then
    local f = lg.field
    if #lg[f] < 24 and string.match(a, "^[%w%._%-]$") then
      lg[f] = lg[f] .. a
      lg.err = ""
    end
  elseif ev == "back" then
    lg[lg.field] = string.sub(lg[lg.field], 1, -2)
  elseif ev == "tab" or (ev == "arrow" and (a == "up" or a == "down")) then
    if lg.field == "user" then lg.field = "pass" else lg.field = "user" end
  elseif ev == "enter" then
    attemptLogin()
  end
  redraw()
end

local function sendKey(win, ev, a)
  local ok, r = pcall(win.def.key, win.st, ev, a)
  if not ok then
    G.drawErr = tostring(r)
    return
  end
  if r and r ~= "capture" then wmAction(win, r) end
end

local function handleKey(ev, a)
  if G.mode == "boot" then
    if (ev == "enter" or ev == "char") and G.bootT > 3 then gotoLogin() end
    return
  end
  if G.mode == "shutdown" then
    if ev == "enter" then beginBoot() end
    return
  end
  if G.mode == "login" then
    loginKey(ev, a)
    return
  end
  if G.menu then
    if ev == "arrow" then
      if a == "up" then menuStep(-1) elseif a == "down" then menuStep(1) end
      redraw()
    elseif ev == "enter" then
      menuRunSel()
      processPending()
      redraw()
    elseif ev == "esc" then
      G.menu = false
      redraw()
    end
    return
  end
  if G.power then
    if ev == "enter" or (ev == "char" and (a == "y" or a == "Y")) then
      G.power = false
      G.pending = "poweroff"
      processPending()
    elseif ev == "esc" or (ev == "char" and (a == "n" or a == "N")) then
      G.power = false
    end
    redraw()
    return
  end
  if G.focus then
    sendKey(G.focus, ev, a)
    processPending()
    redraw()
    return
  end
  desktopKey(ev, a)
  processPending()
end

local function mouseDown(x, y)
  G.mx, G.my, G.mouseSeen = x, y, true
  if G.mode == "boot" then
    if G.bootT > 3 then gotoLogin() end
    return
  end
  if G.mode == "shutdown" then return end
  if G.mode == "login" then
    local ux, uy, uw, uh = loginRect("user")
    if x >= ux and x <= ux + uw and y >= uy and y <= uy + uh then G.login.field = "user" end
    local fx, fy, fw, fh = loginRect("pass")
    if x >= fx and x <= fx + fw and y >= fy and y <= fy + fh then G.login.field = "pass" end
    local bx, by, bw, bh = loginRect("button")
    if x >= bx and x <= bx + bw and y >= by and y <= by + bh then
      attemptLogin()
      return
    end
    redraw()
    return
  end
  if G.power then
    local px, py, pw, ph, sx, sy, sw, sh, cx, cy, cw, ch = powerGeom()
    G.power = false
    if x >= sx and x <= sx + sw and y >= sy and y <= sy + sh then
      G.pending = "poweroff"
      processPending()
      return
    end
    redraw()
    return
  end
  if G.menu then
    local mx, my, mw, mh, items, rowh = menuGeom()
    if x >= mx and x <= mx + mw and y >= my and y <= my + mh then
      local idx = floor((y - (my + 15)) / rowh) + 1
      if items[idx] and not items[idx].sep then
        G.menu = false
        wmAction(G.focus, items[idx].action)
        processPending()
        redraw()
        return
      end
    end
    if not (y >= H - PB and x <= 44) then G.menu = false end
  end
  if y >= H - PB then
    if x >= W - 22 then
      G.power = not G.power
      G.menu = false
      redraw()
      return
    end
    if x >= 0 and x <= 44 then
      G.power = false
      G.menu = not G.menu
      G.menuSel = 1
      redraw()
      return
    end
    local slots = panelSlots()
    for i = 1, #slots do
      local s = slots[i]
      if x >= s.x and x <= s.x + s.w then
        local win = s.win
        if win.min then
          win.min = false
          wmFocus(win)
        elseif G.focus == win then
          win.min = true
          G.focus = wmTopNonMin()
        else
          wmFocus(win)
        end
        redraw()
        return
      end
    end
    return
  end
  local win = winAt(x, y)
  if win then
    wmFocus(win)
    if y <= win.y + TH - 1 then
      for i = 1, 3 do
        local bx, by, bw, bh = winBtnRect(win, i)
        if x >= bx and x <= bx + bw and y >= by and y <= by + bh then
          if i == 1 then
            win.min = true
            G.focus = wmTopNonMin()
          elseif i == 2 then
            wmToggleMax(win)
          elseif i == 3 then
            wmClose(win)
          end
          redraw()
          return
        end
      end
      local now = uptimeMs()
      local dbl = (G.lastTitle.win == win and now - G.lastTitle.t < 500)
      G.lastTitle.win = win
      G.lastTitle.t = now
      if dbl then
        wmToggleMax(win)
        G.lastTitle.win = nil
      elseif not win.max then
        G.drag = { win = win, mode = "move", dx = x - win.x, dy = y - win.y }
      end
      redraw()
      return
    end
    local gx, gy = win.x + win.w - 10, win.y + TH + win.h - 10
    if not win.max and x >= gx and y >= gy and x <= win.x + win.w and y <= win.y + TH + win.h then
      G.drag = { win = win, mode = "resize", ow = win.w, oh = win.h, sx = x, sy = y }
      redraw()
      return
    end
    if win.def.mouse then
      local ok, r = pcall(win.def.mouse, win.st, "down", x - win.x, y - win.y - TH, win.x, win.y + TH, win.w, win.h)
      if not ok then G.drawErr = tostring(r) end
      if r and r ~= "capture" then wmAction(win, r) end
    end
    G.capture = win
    processPending()
    redraw()
    return
  end
  for i = 1, #appList do
    local rx, ry, rw, rh = iconRect(i)
    if x >= rx and x <= rx + rw and y >= ry and y <= ry + rh then
      local now = uptimeMs()
      local dbl = (G.lastIcon.idx == i and now - G.lastIcon.t < 600)
      G.sel = i
      G.lastIcon.idx = i
      G.lastIcon.t = now
      G.focus = nil
      if dbl then
        G.lastIcon.idx = 0
        wmOpen(appList[i].id)
      end
      redraw()
      return
    end
  end
  G.focus = nil
  redraw()
end

local function mouseMove(x, y)
  G.mx, G.my, G.mouseSeen = x, y, true
  if G.drag then
    local d = G.drag
    local win = d.win
    if d.mode == "move" then
      local nx, ny = x - d.dx, y - d.dy
      if nx < -(win.w - 40) then nx = -(win.w - 40) end
      if nx > W - 40 then nx = W - 40 end
      if ny < 0 then ny = 0 end
      if ny > H - PB - TH - 12 then ny = H - PB - TH - 12 end
      win.x, win.y = nx, ny
    else
      local nw = d.ow + (x - d.sx)
      local nh = d.oh + (y - d.sy)
      local minW = win.def.minW or 140
      local minH = win.def.minH or 70
      if nw < minW then nw = minW end
      if nh < minH then nh = minH end
      if win.x + nw > W then nw = W - win.x end
      if win.y + TH + nh > H - PB then nh = H - PB - TH - win.y end
      win.w, win.h = nw, nh
    end
    redraw()
    return
  end
  if G.capture then
    local win = G.capture
    if win.def.mouse then
      local ok = pcall(win.def.mouse, win.st, "move", x - win.x, y - win.y - TH, win.x, win.y + TH, win.w, win.h)
      if not ok then G.drawErr = "mouse move error" end
    end
    redraw()
  end
end

local function mouseUp(x, y)
  if G.drag then
    G.drag = nil
    redraw()
    return
  end
  if G.capture then
    local win = G.capture
    if win.def.mouse then
      pcall(win.def.mouse, win.st, "up", x - win.x, y - win.y - TH, win.x, win.y + TH, win.w, win.h)
    end
    G.capture = nil
    redraw()
  end
end

--//////// TI-Nspire event handlers ////////

local inited = false

local function initOS()
  if inited then return end
  inited = true
  FS.uid = 0
  if not fsLoad() then
    fsFormat()
    fsSave()
  end
  SH.loadPkgs()
  loadResolutionCfg()
  bootSystem()
  G.mode = "boot"
  G.bootT = 0
end

function on.construction()
  initOS()
end

function on.activate()
  initOS()
  PW = platform.window:width() or 318
  PH = platform.window:height() or 212
  if not V.loaded then loadResolutionCfg() end
  updateView()
  timer.start(0.1)
  redraw()
end

function on.deactivate()
  for i = 1, #G.windows do
    local win = G.windows[i]
    if win.id == "editor" and win.st and win.st.dirty then pcall(editorSave, win.st) end
  end
  if FS.dirty then fsSave() end
end

function on.destroy()
  on.deactivate()
end

function on.resize(w, h)
  if w and h then PW, PH = w, h end
  updateView()
  clampWindows()
  redraw()
end

function on.timer()
  if G.pending then processPending() return end
  if G.mode == "boot" then
    G.bootT = G.bootT + 1
    if G.bootT >= #BOOT_LINES + 3 then
      gotoLogin()
    else
      redraw()
    end
    return
  end
  if G.mode == "desktop" then
    local sec = uptimeSec()
    if sec ~= G.shownSec then
      G.shownSec = sec
      redraw()
    end
  end
end

function on.paint(gc)
  local pw = platform.window:width()
  local ph = platform.window:height()
  if pw and ph and (pw ~= PW or ph ~= PH) then
    PW, PH = pw, ph
    if not V.loaded then loadResolutionCfg() end
    updateView()
  end
  rgb(gc, C.black)
  gc:fillRect(0, 0, floor(PW), floor(PH))
  if G.mode == "boot" then drawBoot(gc) return end
  if G.mode == "login" then drawLogin(gc) return end
  if G.mode == "shutdown" then drawShutdown(gc) return end
  drawWallpaper(gc)
  drawDesktopIcons(gc)
  drawWindows(gc)
  local full = hasFullscreen()
  if not full then
    drawPanel(gc)
    if G.menu then drawMenu(gc) end
    if G.power then drawPowerDialog(gc) end
  end
  drawFullscreen(gc)
  drawPointer(gc)
end

function on.charIn(ch) handleKey("char", ch) end
function on.enterKey() handleKey("enter") end
function on.returnKey() handleKey("enter") end
function on.escapeKey() handleKey("esc") end
function on.tabKey() handleKey("tab") end
function on.backspaceKey() handleKey("back") end
function on.deleteKey() handleKey("back") end
function on.arrowKey(k) handleKey("arrow", k) end

local function toLogical(x, y)
  return (x - VS.ox) / VS.s, (y - VS.oy) / VS.s
end

function on.mouseDown(x, y)
  if type(x) ~= "number" or type(y) ~= "number" then return end
  local lx, ly = toLogical(x, y)
  mouseDown(lx, ly)
end

function on.mouseMove(x, y)
  if type(x) ~= "number" or type(y) ~= "number" then return end
  local lx, ly = toLogical(x, y)
  mouseMove(lx, ly)
end

function on.mouseUp(x, y)
  if type(x) ~= "number" or type(y) ~= "number" then return end
  local lx, ly = toLogical(x, y)
  mouseUp(lx, ly)
end

