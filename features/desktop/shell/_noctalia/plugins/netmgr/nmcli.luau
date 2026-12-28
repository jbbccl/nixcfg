--!nonstrict

local M = {}

-- Split a single `nmcli -t` line on unescaped ':' while unescaping '\:' and '\\'.
function M.splitTerse(line)
  local fields = {}
  local buf = {}
  local i = 1
  local len = #line
  while i <= len do
    local ch = string.sub(line, i, i)
    if ch == "\\" and i < len then
      local nxt = string.sub(line, i + 1, i + 1)
      if nxt == ":" or nxt == "\\" then
        table.insert(buf, nxt)
        i += 2
      else
        table.insert(buf, ch)
        i += 1
      end
    elseif ch == ":" then
      table.insert(fields, table.concat(buf))
      buf = {}
      i += 1
    else
      table.insert(buf, ch)
      i += 1
    end
  end
  table.insert(fields, table.concat(buf))
  return fields
end

function M.eachLine(text, fn)
  if not text or text == "" then
    return
  end
  for line in string.gmatch(text, "([^\r\n]+)") do
    fn(line)
  end
end

-- Parse `nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device status`
function M.parseDevices(stdout)
  local list = {}
  M.eachLine(stdout, function(line)
    local f = M.splitTerse(line)
    local dev = f[1] or ""
    local typ = f[2] or ""
    local state = f[3] or ""
    local conn = f[4] or ""
    if dev ~= "" and typ ~= "loopback" and typ ~= "wifi-p2p" then
      local external = (state == "connected (externally)")
      local connected = (state == "connected") or external
      local connecting = string.sub(state, 1, 10) == "connecting"
      table.insert(list, {
        device = dev,
        type = typ,
        state = state,
        connection = (conn ~= "--") and conn or "",
        connected = connected,
        external = external,
        connecting = connecting,
      })
    end
  end)

  local function rank(d)
    local r = d.connected and 0 or (d.connecting and 10 or 20)
    if d.type == "ethernet" then
      r += 1
    elseif d.type == "wifi" then
      r += 2
    elseif d.type == "wireguard" or d.type == "tun" or d.type == "vpn" then
      r += 3
    else
      r += 4
    end
    return r
  end

  table.sort(list, function(a, b)
    local ra, rb = rank(a), rank(b)
    if ra ~= rb then
      return ra < rb
    end
    return a.device < b.device
  end)
  return list
end

-- Parse `nmcli -t -f GENERAL.DEVICE,GENERAL.HWADDR,IP4.ADDRESS,IP4.GATEWAY,IP4.DNS device show`
function M.parseDeviceDetails(stdout)
  local map = {}
  local cur = nil
  M.eachLine(stdout, function(line)
    local f = M.splitTerse(line)
    local key = f[1] or ""
    local val = f[2] or ""
    if key == "GENERAL.DEVICE" then
      if val ~= "" then
        cur = { ip4 = {}, gateway = "", dns = {}, mac = "" }
        map[val] = cur
      else
        cur = nil
      end
    elseif cur ~= nil and val ~= "" and val ~= "--" then
      if key == "GENERAL.HWADDR" then
        cur.mac = val
      elseif key == "IP4.GATEWAY" then
        cur.gateway = val
      elseif string.sub(key, 1, 11) == "IP4.ADDRESS" then
        table.insert(cur.ip4, val)
      elseif string.sub(key, 1, 7) == "IP4.DNS" then
        table.insert(cur.dns, val)
      end
    end
  end)
  return map
end

-- Parse `nmcli -t -f NAME,UUID,TYPE,DEVICE,AUTOCONNECT connection show`
function M.parseConnections(stdout)
  local list = {}
  M.eachLine(stdout, function(line)
    local f = M.splitTerse(line)
    local name = f[1] or ""
    local uuid = f[2] or ""
    local typ = f[3] or ""
    local dev = f[4] or ""
    local auto = (f[5] == "yes")
    if uuid ~= "" and typ ~= "loopback" then
      local active = (dev ~= "" and dev ~= "--")
      table.insert(list, {
        name = name,
        uuid = uuid,
        type = typ,
        device = active and dev or "",
        active = active,
        autoconnect = auto,
      })
    end
  end)

  table.sort(list, function(a, b)
    if a.active ~= b.active then
      return a.active
    end
    if a.type ~= b.type then
      return a.type < b.type
    end
    return string.lower(a.name) < string.lower(b.name)
  end)
  return list
end

-- Parse `nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY,FREQ device wifi list`
-- Deduplicates by SSID, keeping active entry or highest signal.
function M.parseWifiList(stdout, savedSsids)
  local bySsid = {}
  M.eachLine(stdout, function(line)
    local f = M.splitTerse(line)
    local inUse = (f[1] == "*")
    local ssid = f[2] or ""
    local signal = tonumber(f[3]) or 0
    local sec = f[4] or ""
    local freq = f[5] or ""
    if ssid ~= "" then
      local prev = bySsid[ssid]
      local replace = (prev == nil)
        or (inUse and not prev.active)
        or (inUse == prev.active and signal > prev.signal)
      if replace then
        local band = ""
        local mhz = tonumber(string.match(freq, "(%d+)"))
        if mhz then
          if mhz >= 5900 then
            band = "6G"
          elseif mhz >= 4900 then
            band = "5G"
          elseif mhz >= 2400 then
            band = "2.4G"
          end
        end
        bySsid[ssid] = {
          ssid = ssid,
          active = inUse,
          signal = signal,
          secured = (sec ~= "" and sec ~= "--"),
          security = sec,
          band = band,
          saved = savedSsids[ssid] == true,
        }
      end
    end
  end)

  local list = {}
  for _, ap in pairs(bySsid) do
    table.insert(list, ap)
  end
  table.sort(list, function(a, b)
    if a.active ~= b.active then
      return a.active
    end
    if a.saved ~= b.saved then
      return a.saved
    end
    if a.signal ~= b.signal then
      return a.signal > b.signal
    end
    return a.ssid < b.ssid
  end)
  return list
end

function M.deviceGlyph(typ, connected)
  if typ == "ethernet" then
    return connected and "network" or "plug-off"
  elseif typ == "wifi" then
    return connected and "wifi" or "wifi-off"
  elseif typ == "wireguard" or typ == "vpn" or typ == "tun" then
    return "shield-lock"
  elseif typ == "bridge" or typ == "vlan" or typ == "bond" then
    return "git-merge"
  end
  return "router"
end

function M.wifiGlyph(signal)
  if signal >= 75 then
    return "wifi"
  elseif signal >= 40 then
    return "wifi-2"
  elseif signal >= 15 then
    return "wifi-1"
  end
  return "wifi-0"
end

function M.shortType(typ)
  if typ == "802-3-ethernet" or typ == "ethernet" then
    return "ETH"
  elseif typ == "802-11-wireless" or typ == "wifi" then
    return "Wi-Fi"
  elseif typ == "wireguard" then
    return "WG"
  elseif typ == "vpn" then
    return "VPN"
  elseif typ == "tun" then
    return "TUN"
  elseif typ == "bridge" then
    return "BR"
  elseif typ == "vlan" then
    return "VLAN"
  end
  return typ
end

-- Parse `nmcli -t -f ipv4.method,ipv4.addresses,ipv4.gateway,ipv4.dns,ipv4.ignore-auto-dns connection show uuid <uuid>`
function M.parseIpv4Config(stdout)
  local cfg = {
    method = "auto",
    addresses = "",
    gateway = "",
    dns = "",
    ignoreAutoDns = false,
  }
  M.eachLine(stdout, function(line)
    local f = M.splitTerse(line)
    local k = f[1] or ""
    local v = f[2] or ""
    if v == "--" then
      v = ""
    end
    if k == "ipv4.method" and v ~= "" then
      cfg.method = v
    elseif k == "ipv4.addresses" then
      cfg.addresses = v
    elseif k == "ipv4.gateway" then
      cfg.gateway = v
    elseif k == "ipv4.dns" then
      cfg.dns = v
    elseif k == "ipv4.ignore-auto-dns" then
      cfg.ignoreAutoDns = (v == "yes")
    end
  end)
  return cfg
end

function M.stripCidr(addr)
  return string.match(addr, "^([^/]+)") or addr
end

return M
