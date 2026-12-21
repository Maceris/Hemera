-- The suite driver's stand-ins for the libraries L5 brings, run ahead of each suite file (suite_tests.hsc) so that the
-- file runs as far as the libraries merged so far allow rather than stopping at its first 'require'. The port's own,
-- not upstream's. Each stands in only while its library is missing: once a library is opened, the file runs on the
-- real one, and the prelude goes when the last one is in.
--
-- Each stand-in is plain Lua over the libraries merged, and only as much of its library as the suite files need. A name the prelude doesn't stand in for raises "'lib.name' is not in the prelude (milestone)", so
-- a file that reaches one stops there, with the piece and its milestone named, rather than running on with a wrong
-- value. The collector (collectgarbage) and T are the port's own, never stood in for.

-- A table whose missing fields are functions raising that they're not stood in for, naming what brings them.
local function partial (lib, milestone, fields)
  return setmetatable(fields, {__index = function (_, name)
    return function ()
      error("'" .. lib .. "." .. tostring(name) .. "' is not in the prelude (" .. milestone .. ")", 2)
    end
  end})
end

-- debug (ldblib, L5): setmetatable on a table, as the base's (which is debug's but for __metatable and other types),
-- for tracegc.lua, which gc.lua and cstack.lua load, and getregistry in the test build; anything else raises
debug = debug or partial("debug", "ldblib, L5", {
  setmetatable = function (t, mt)
    if type(t) ~= "table" or (mt ~= nil and getmetatable(t) ~= nil and rawget(getmetatable(t), "__metatable") ~= nil) then
      error("'debug.setmetatable' on a " .. type(t) .. " is not in the prelude (ldblib, L5)", 2)
    end
    return setmetatable(t, mt)
  end,
  -- the registry, through T's stack interpreter, in the test build only (api.lua)
  getregistry = T and function () return T.testC("pushvalue R; return 1") end or nil,
})

-- os and io (loslib, liolib, L5)
os = os or partial("os", "loslib, L5", {})
io = io or partial("io", "liolib, L5", {})

-- require's file searcher (os_lib's package functions, oslib, L5): until tools/lua installs them, require finds no
-- file, so a searcher for the suite's own modules, <name>.lua in the current folder, as package.path's "./?.lua". And
-- the stand-ins above as loaded modules, which require gives before it searches.
if package and package.searchers then
  for _, name in ipairs{"debug", "os", "io"} do
    if package.loaded[name] == nil then package.loaded[name] = _G[name] end
  end
  local searchers = package.searchers
  searchers[#searchers + 1] = function (name)
    local file = name .. ".lua"
    local loader = loadfile(file)
    if loader == nil then return "\n\tno file '" .. file .. "' (the prelude's searcher)" end
    return loader, file
  end
end
