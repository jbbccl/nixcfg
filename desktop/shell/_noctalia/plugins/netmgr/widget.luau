--!nonstrict

local nm = require("./nmcli.luau")

local PANEL_ID = "local/netmgr:panel"
local DEBOUNCE_MS = 350

local inFlight = false
local dirty = true
local lastEventMs = 0
local rev = 0

local function applyBar(devices, details)
  local hasWired = false
  local hasWifi = false
  local hasVpn = false
  local rows = {}

  for _, d in ipairs(devices) do
    if d.connected then
      if d.type == "ethernet" then
        hasWired = true
      elseif d.type == "wifi" then
        hasWifi = true
      elseif d.type == "wireguard" or d.type == "vpn" or d.type == "tun" then
        hasVpn = true
      end
      local info = details[d.device]
      local ip = (info and info.ip4[1]) and nm.stripCidr(info.ip4[1]) or ""
      local label = d.connection ~= "" and d.connection or d.state
      if ip ~= "" then
        label = label .. " · " .. ip
      end
      table.insert(rows, { key = d.device, value = label })
    end
  end

  if hasWired then
    barWidget.setGlyph("network")
  elseif hasWifi then
    barWidget.setGlyph("wifi")
  elseif hasVpn then
    barWidget.setGlyph("shield-lock")
  else
    barWidget.setGlyph("wifi-off")
  end

  barWidget.setText("")
  if #rows > 0 then
    barWidget.setTooltip(rows)
  else
    barWidget.setTooltip("Disconnected")
  end
end

local function refresh()
  if inFlight then
    dirty = true
    return
  end
  inFlight = true
  dirty = false

  noctalia.runAsync({ "nmcli", "-t", "-f", "DEVICE,TYPE,STATE,CONNECTION", "device", "status" }, function(res)
    if res.exitCode ~= 0 then
      inFlight = false
      barWidget.setGlyph("wifi-off")
      barWidget.setTooltip("nmcli unavailable")
      return
    end
    local devices = nm.parseDevices(res.stdout)
    noctalia.runAsync(
      { "nmcli", "-t", "-f", "GENERAL.DEVICE,GENERAL.HWADDR,IP4.ADDRESS,IP4.GATEWAY,IP4.DNS", "device", "show" },
      function(detRes)
        inFlight = false
        local details = (detRes.exitCode == 0) and nm.parseDeviceDetails(detRes.stdout) or {}
        applyBar(devices, details)
        rev += 1
        noctalia.state.set("net_rev", rev)
      end
    )
  end)
end

-- Event-driven updates via NetworkManager's D-Bus monitor (0% CPU when idle).
noctalia.runStream("nmcli monitor", function(_line)
  dirty = true
  lastEventMs = noctalia.nowMs()
end)

-- Lightweight debounce timer: returns immediately with zero allocation when clean.
noctalia.setUpdateInterval(400)

function update()
  if not dirty or inFlight then
    return
  end
  if noctalia.nowMs() - lastEventMs >= DEBOUNCE_MS then
    refresh()
  end
end

function onClick()
  noctalia.togglePanel(PANEL_ID)
end

function onRightClick()
  dirty = false
  refresh()
end

barWidget.setGlyph("network")
barWidget.setText("")
refresh()
