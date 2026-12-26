_G.LuauLoopToken = "rblx_0f3976710597a5e08d3db38aa2834dd7395538d0"
-- LuauLoop Quick Runner (Cloudflare Edge)
local HttpService = game:GetService("HttpService")
local LogService = game:GetService("LogService")
local SERVER_URL = "https://small-grass-bf9d.kkso882.workers.dev"
local TOKEN = tostring(_G.LuauLoopToken or "")
_G.LuauLoopToken = nil
if TOKEN == "" or string.sub(TOKEN, 1, 5) ~= "rblx_" then warn("[LuauLoop] Set _G.LuauLoopToken first") return end
local httpRequest = request or http_request or (http and http.request)
local function sendRequest(method, path, bodyTable)
  local headers = { ["Authorization"] = "Bearer " .. TOKEN, ["Content-Type"] = "application/json" }
  local bodyStr = bodyTable ~= nil and HttpService:JSONEncode(bodyTable) or nil
  if httpRequest then
    local ok, res = pcall(function() return httpRequest({ Url = SERVER_URL .. path, Method = method, Headers = headers, Body = bodyStr }) end)
    if ok and res then local st = res.StatusCode or 200 return st >= 200 and st < 300, res.Body, st end
    return false, tostring(res), 0
  end
  local ok, res = pcall(function() return HttpService:RequestAsync({ Url = SERVER_URL .. path, Method = method, Headers = headers, Body = bodyStr }) end)
  if ok and res then return res.Success, res.Body, res.StatusCode end
  return false, tostring(res), 0
end
local function nowSeconds()
  local ok, v = pcall(function() return time() end)
  if ok and type(v) == "number" then return v end
  local ok2, v2 = pcall(function() return tick() end)
  if ok2 and type(v2) == "number" then return v2 end
  return os.time()
end
_G.__LuauLoopRunId = (_G.__LuauLoopRunId or 0) + 1
local myRunId = _G.__LuauLoopRunId
local activeId, activeName = nil, nil
local captureUntil = 0
local lastRunKey = nil
if _G.__LuauLoopLogConn then pcall(function() _G.__LuauLoopLogConn:Disconnect() end) end
_G.__LuauLoopLogConn = LogService.MessageOut:Connect(function(msg, mtype)
  if _G.LuauLoopCaptureLogs == false then return end
  if _G.__LuauLoopRunId ~= myRunId or not activeId or nowSeconds() > captureUntil or string.find(msg, "[LuauLoop]", 1, true) then return end
  local lvl = mtype == Enum.MessageType.MessageError and "error" or (mtype == Enum.MessageType.MessageWarning and "warn" or "output")
  task.spawn(function() sendRequest("POST", "/api/bridge/console", { scriptId = activeId, scriptName = activeName or "Script", level = lvl, message = msg }) end)
end)
print("[LuauLoop] Connected to " .. SERVER_URL)
task.spawn(function()
local POLL_INTERVAL = 5
local function report(scriptId, scriptName, level, message)
  sendRequest("POST", "/api/bridge/console", { scriptId = scriptId, scriptName = scriptName, level = level, message = message })
end
local function snapshotNames(root)
  local names = {}
  local ok, kids = pcall(function() return root:GetChildren() end)
  if not ok or not kids then return names end
  for _, c in ipairs(kids) do names[c] = true end
  return names
end
local function diffCreated(before, root)
  local created = {}
  local ok, kids = pcall(function() return root:GetChildren() end)
  if not ok or not kids then return created end
  for _, c in ipairs(kids) do
    if not before[c] then table.insert(created, tostring(c.ClassName) .. ":" .. tostring(c.Name)) end
  end
  while #created > 12 do table.remove(created, 1) end
  return created
end
local function tracebackOf(err)
  if not (debug and debug.traceback) then return "" end
  local ok, tr = pcall(function() return debug.traceback(tostring(err), 2) end)
  if ok and tr then return "\n" .. tostring(tr) end
  return ""
end
report("runner", "Runner", "output", "[runner] online · polling every " .. POLL_INTERVAL .. "s")
local anomalyCount = 0
local lastPos = {}
local lastWarn = {}
local lastCreated = {}
-- Movement watchdog: flags teleports, impossible speed and big vertical jumps.
task.spawn(function()
  while _G.__LuauLoopRunId == myRunId do
    if activeId then
    local okPl, players = pcall(function() return game:GetService("Players"):GetPlayers() end)
    if okPl then
      for _, plr in ipairs(players) do
        local ch = plr.Character
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        if hrp and hum and hum.Health > 0 then
          local p = hrp.Position
          local prev = lastPos[plr.Name]
          if prev then
            local dt = math.max(0.05, nowSeconds() - prev.t)
            local dist = (p - prev.p).Magnitude
            local speed = dist / dt
            local dy = math.abs(p.Y - prev.p.Y)
            if speed > 120 or dist > 250 or dy > 60 then
              local last = lastWarn[plr.Name] or 0
              if nowSeconds() - last > 5 then
                lastWarn[plr.Name] = nowSeconds()
                anomalyCount = anomalyCount + 1
                report(activeId or "runner", activeName or "Monitor", "warn", string.format("[anomaly] %s moved %.0f studs (%.0f/s) dy=%.0f at (%.0f, %.0f, %.0f)", plr.Name, dist, speed, dy, p.X, p.Y, p.Z))
              end
            end
          end
          lastPos[plr.Name] = { p = p, t = nowSeconds() }
        else
          lastPos[plr.Name] = nil
        end
      end
    end
    end
    task.wait(1)
  end
end)
-- Telemetry heartbeat: server health + what the last script created.
task.spawn(function()
  while _G.__LuauLoopRunId == myRunId do
    local okPl, playerList = pcall(function() return game:GetService("Players"):GetPlayers() end)
    local okMem, mem = pcall(function() return game:GetService("Stats"):GetTotalMemoryUsageMb() end)
    local okParts, parts = pcall(function() return #workspace:GetChildren() end)
    sendRequest("POST", "/api/agent/telemetry", {
      scriptId = activeId or "runner",
      scriptName = activeName or "Runner",
      players = okPl and #playerList or 0,
      memoryMb = okMem and math.floor(mem) or 0,
      rootParts = okParts and parts or 0,
      anomalies = anomalyCount,
      created = lastCreated,
      ping = 0,
    })
    task.wait(300)
  end
end)
task.spawn(function()
  local netWarned = false
  while _G.__LuauLoopRunId == myRunId do
    local ok, body, status = sendRequest("GET", "/api/bridge/poll", nil)
    local authRejected = status == 401
    if authRejected then
      if not _G.__LuauLoopAuthWarned then
        warn("[LuauLoop] Token rejected (401). Retrying every 15s - check _G.LuauLoopToken.")
        _G.__LuauLoopAuthWarned = true
      end
    else
      _G.__LuauLoopAuthWarned = nil
    end
    if not authRejected and not ok then
      if not netWarned then
        report("runner", "Runner", "warn", "[runner] poll failed: " .. tostring(body))
        netWarned = true
      end
    elseif type(body) == "string" and body ~= "" then
      netWarned = false
      local dok, data = pcall(function() return HttpService:JSONDecode(body) end)
      local runKey = (dok and data and data.job) and (tostring(data.job.id) .. ":" .. tostring(data.job.version)) or nil
      if runKey and runKey == lastRunKey then
        report(data.job.id, data.job.name, "output", "[runner] skipped duplicate dispatch of " .. tostring(data.job.name))
      elseif runKey and data.job.code then
        lastRunKey = runKey
        local job = data.job
        local okRun, runErr = pcall(function()
          if type(_G.__LuauLoopCleanup) == "function" then pcall(_G.__LuauLoopCleanup) _G.__LuauLoopCleanup = nil end
          activeId, activeName = job.id, job.name
          captureUntil = math.huge
          local beforeWs = snapshotNames(workspace)
          local lp = game:GetService("Players").LocalPlayer
          local plrGui = lp and lp:FindFirstChildOfClass("PlayerGui") or nil
          local beforeGui = plrGui and snapshotNames(plrGui) or {}
          local fn, cerr = loadstring(job.code)
          if not fn then
            report(job.id, job.name, "error", "[compile error] " .. tostring(cerr))
            warn("[LuauLoop] compile error in " .. job.name .. ": " .. tostring(cerr))
          else
            local rok, rerr = pcall(fn)
            if rok then
              lastCreated = diffCreated(beforeWs, workspace)
              if plrGui then
                local guiCreated = diffCreated(beforeGui, plrGui)
                for _, item in ipairs(guiCreated) do table.insert(lastCreated, "Gui:" .. item) end
                while #lastCreated > 12 do table.remove(lastCreated, 1) end
              end
              if #lastCreated > 0 then report(job.id, job.name, "output", "[created] " .. table.concat(lastCreated, ", ")) end
              report(job.id, job.name, "output", "[" .. job.name .. "] OK · v" .. tostring(job.version or "?"))
            else
              local msg = "[runtime error] " .. tostring(rerr) .. tracebackOf(rerr)
              report(job.id, job.name, "error", msg)
              warn("[LuauLoop] " .. msg)
            end
          end
        end)
        if not okRun then
          report(job.id, job.name, "error", "[dispatch error] " .. tostring(runErr) .. tracebackOf(runErr))
          warn("[LuauLoop] dispatch error: " .. tostring(runErr))
        end
        captureUntil = nowSeconds() + 30
      end
    end
    task.wait(POLL_INTERVAL)
  end
end)
end)