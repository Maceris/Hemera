local function join(...)
  local s = ""
  for i = 1, select('#', ...) do s = s .. tostring((select(i, ...))) .. " | " end
  return s
end
local P = function(...) print(join(...)) end

-- self close inside a non-yieldable pcall (luaD_pcall's path), inside a __close during the pcall's error
do
  local co = coroutine.create(function()
    local r = tostring(setmetatable({}, {__tostring = function()
      local ok, e = pcall(function()
        local a <close> = setmetatable({}, {__close = function() coroutine.close() end})
        error("x")
      end)
      return "not reached " .. tostring(ok)
    end}))
    return "after", r
  end)
  P("nny selfclose in close", coroutine.resume(co))
  P("status", coroutine.status(co))
end

-- self close directly inside a non-yieldable call
do
  local log = ""
  local co = coroutine.create(function()
    local z <close> = setmetatable({}, {__close = function(_, e) log = log .. "z(" .. tostring(e) .. ")" end})
    local r = tostring(setmetatable({}, {__tostring = function()
      local y <close> = setmetatable({}, {__close = function(_, e) log = log .. "y(" .. tostring(e) .. ")" end})
      coroutine.close()
      return "no"
    end}))
    return "after", r
  end)
  P("nny selfclose", coroutine.resume(co))
  P("log", log, coroutine.status(co))
end

-- self close whose closing errs, inside nny pcall
do
  local co = coroutine.create(function()
    local z <close> = setmetatable({}, {__close = function(_, e) error("zerr", 0) end})
    local r = tostring(setmetatable({}, {__tostring = function()
      local ok, e = pcall(coroutine.close)
      return "no " .. tostring(ok) .. tostring(e)
    end}))
    return "after", r
  end)
  P("selfclose err nny pcall", coroutine.resume(co))
  P("status", coroutine.status(co))
end

-- self close twice: a __close run by the self close closes itself again
do
  local log = ""
  local co = coroutine.create(function()
    local a <close> = setmetatable({}, {__close = function(_, e) log = log .. "a" end})
    local b <close> = setmetatable({}, {__close = function(_, e) log = log .. "b"; coroutine.close() end})
    local c <close> = setmetatable({}, {__close = function(_, e) log = log .. "c" end})
    coroutine.close()
  end)
  P("double selfclose", coroutine.resume(co))
  P("log", log, coroutine.status(co))
end

-- after a self close, the thread that resumed goes on, its own pcalls work
do
  local co = coroutine.wrap(function() coroutine.close() end)
  P("wrap selfclose", pcall(co))
  P("pcall after", pcall(error, "e2", 0))
  P("xpcall after", xpcall(function() error("e3", 0) end, function(m) return "h" .. m end))
  local outer = coroutine.create(function()
    local inner = coroutine.create(function() coroutine.close() end)
    local r = {coroutine.resume(inner)}
    local ok, e = pcall(error, "in outer", 0)
    return r[1], coroutine.status(inner), ok, e
  end)
  P("nested", coroutine.resume(outer))
end

-- yields across nested pcalls with errors and closes
do
  local co = coroutine.create(function()
    local r1 = {pcall(function()
      local r2 = {pcall(function()
        local c <close> = setmetatable({}, {__close = function(_, e) coroutine.yield("c-close", e) end})
        coroutine.yield("inner")
        error("ie", 0)
      end)}
      coroutine.yield("mid", r2[1], r2[2])
      error("oe", 0)
    end)}
    return "done", r1[1], r1[2]
  end)
  for i = 1, 6 do P("nest" .. i, coroutine.resume(co)) end
end

-- error in xpcall handler inside a coroutine, handler yields
do
  local co = coroutine.create(function()
    return xpcall(function() error("a", 0) end, function(m) coroutine.yield("from handler") return m end)
  end)
  P("handler yields", coroutine.resume(co))
  P("status", coroutine.status(co))
end

-- wrap's error position prefix and close of wrapped coroutines
do
  local w = coroutine.wrap(function() local x = nil; return x.y end)
  P("wrap index", pcall(w))
  local co = coroutine.create(function() coroutine.yield() end)
  coroutine.resume(co)
  P("status suspended", coroutine.status(co), coroutine.close(co), coroutine.status(co))
  P("close running main", pcall(coroutine.close, (coroutine.running())))
end
