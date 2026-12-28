--!nonstrict

local nm = require("./nmcli.luau")

local isOpen = false
local viewMode = "main" -- "main" (Devices | Wi-Fi) | "profiles" (Profiles | IPv4 Editor)

local devices = {}
local details = {}
local conns = {}
local savedSsids = {}
local aps = {}
local wifiRadioOn = true

local expandedDev = nil
local filterText = ""
local confirmDeleteUuid = nil

local passwordTarget = nil -- { ssid = string }
local passwordText = ""
local showHiddenForm = false
local hiddenSsid = ""
local hiddenPass = ""

-- IPv4 / DNS profile editor state
local editConn = nil -- { uuid, name, active }
local editRev = 0
local editLoading = false
local editMethod = "auto" -- "auto" | "manual"
local editAddr = ""
local editGw = ""
local editDns = ""
local editIgnoreAutoDns = false

-- Per-target async lock & Wi-Fi spin animation state
local pendingOps = {}
local scanning = false
local scanAngle = 0
local lastAutoScanMs = 0
local refreshInFlight = false
local wifiInFlight = false
local statusMsg = ""
local statusIsErr = false

local render

local function stopScanAnim()
  scanning = false
  scanAngle = 0
  panel.setNeedsFrameTick(false)
end

local function clearMemory()
  stopScanAnim()
  devices = {}
  details = {}
  conns = {}
  savedSsids = {}
  aps = {}
  pendingOps = {}
  expandedDev = nil
  filterText = ""
  confirmDeleteUuid = nil
  passwordTarget = nil
  passwordText = ""
  showHiddenForm = false
  hiddenSsid = ""
  hiddenPass = ""
  editConn = nil
  editLoading = false
  editMethod = "auto"
  editAddr = ""
  editGw = ""
  editDns = ""
  editIgnoreAutoDns = false
  statusMsg = ""
  statusIsErr = false
end

local function setStatus(msg, isErr)
  statusMsg = msg or ""
  statusIsErr = isErr == true
  if isOpen then
    render()
  end
end

local function firstWifiDevice()
  for _, d in ipairs(devices) do
    if d.type == "wifi" then
      return d.device
    end
  end
  return nil
end

local function findConnForDevice(devName, connName)
  for _, c in ipairs(conns) do
    if c.device == devName or (connName ~= "" and c.name == connName) then
      return c
    end
  end
  return nil
end

local function loadWifi(rescan, thenRescan)
  if not isOpen or wifiInFlight then
    return
  end
  wifiInFlight = true
  if rescan then
    lastAutoScanMs = noctalia.nowMs()
    scanning = true
    scanAngle = 0
    panel.setNeedsFrameTick(true)
    render()
  end
  local flag = rescan and "yes" or "no"
  noctalia.runAsync(
    { "nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY,FREQ", "device", "wifi", "list", "--rescan", flag },
    function(res)
      wifiInFlight = false
      if rescan then
        stopScanAnim()
      end
      if not isOpen then
        return
      end
      if res.exitCode == 0 then
        aps = nm.parseWifiList(res.stdout, savedSsids)
      else
        setStatus(noctalia.string.trim(res.stderr), true)
        return
      end
      render()
      if thenRescan and not rescan and wifiRadioOn then
        loadWifi(true, false)
      end
    end
  )
end

local function refreshAll(alsoWifi, autoRescan)
  if not isOpen or refreshInFlight then
    return
  end
  refreshInFlight = true
  local pending = 4

  local function finishOne()
    pending -= 1
    if pending > 0 then
      return
    end
    refreshInFlight = false
    if not isOpen then
      clearMemory()
      return
    end
    if alsoWifi or viewMode == "main" then
      loadWifi(false, autoRescan == true)
    end
    render()
  end

  noctalia.runAsync({ "nmcli", "-t", "-f", "DEVICE,TYPE,STATE,CONNECTION", "device", "status" }, function(res)
    if isOpen and res.exitCode == 0 then
      devices = nm.parseDevices(res.stdout)
    end
    finishOne()
  end)

  noctalia.runAsync(
    { "nmcli", "-t", "-f", "GENERAL.DEVICE,GENERAL.HWADDR,IP4.ADDRESS,IP4.GATEWAY,IP4.DNS", "device", "show" },
    function(res)
      if isOpen and res.exitCode == 0 then
        details = nm.parseDeviceDetails(res.stdout)
      end
      finishOne()
    end
  )

  noctalia.runAsync({ "nmcli", "-t", "-f", "NAME,UUID,TYPE,DEVICE,AUTOCONNECT", "connection", "show" }, function(res)
    if isOpen and res.exitCode == 0 then
      conns = nm.parseConnections(res.stdout)
      savedSsids = {}
      for _, c in ipairs(conns) do
        if c.type == "802-11-wireless" then
          savedSsids[c.name] = true
        end
      end
    end
    finishOne()
  end)

  noctalia.runAsync({ "nmcli", "radio", "wifi" }, function(res)
    if isOpen and res.exitCode == 0 then
      wifiRadioOn = (noctalia.string.trim(res.stdout) == "enabled")
    end
    finishOne()
  end)
end

local function runAction(opKey, argv, pendingMsg, okMsg, afterWifi, onSuccess)
  if pendingOps[opKey] then
    return
  end
  pendingOps[opKey] = true
  confirmDeleteUuid = nil
  setStatus(pendingMsg or "执行中...", false)

  noctalia.runAsync(argv, function(res)
    pendingOps[opKey] = nil
    if not isOpen then
      clearMemory()
      return
    end
    if res.exitCode ~= 0 then
      local err = noctalia.string.trim(res.stderr)
      if err == "" then
        err = "命令失败 (exit " .. tostring(res.exitCode) .. ")"
      end
      setStatus(err, true)
      noctalia.notifyError("NetMgr", err)
    else
      setStatus(okMsg or "", false)
      if onSuccess then
        onSuccess()
      end
      refreshAll(afterWifi == true)
    end
  end)
end

local function openProfileEditor(conn)
  viewMode = "profiles"
  editConn = { uuid = conn.uuid, name = conn.name, active = conn.active }
  editLoading = true
  editRev += 1
  render()

  noctalia.runAsync(
    { "nmcli", "-t", "-f", "ipv4.method,ipv4.addresses,ipv4.gateway,ipv4.dns,ipv4.ignore-auto-dns", "connection", "show", "uuid", conn.uuid },
    function(res)
      if not isOpen or not editConn or editConn.uuid ~= conn.uuid then
        return
      end
      editLoading = false
      if res.exitCode == 0 then
        local cfg = nm.parseIpv4Config(res.stdout)
        editMethod = (cfg.method == "manual") and "manual" or "auto"
        editAddr = cfg.addresses
        editGw = cfg.gateway
        editDns = cfg.dns
        editIgnoreAutoDns = cfg.ignoreAutoDns
        editRev += 1
      else
        setStatus(noctalia.string.trim(res.stderr), true)
      end
      render()
    end
  )
end

local function saveProfileIpv4()
  if not editConn then
    return
  end
  local uuid = editConn.uuid
  local name = editConn.name
  local wasActive = editConn.active
  local dnsNorm = string.gsub(noctalia.string.trim(editDns), ",", " ")

  local argv = { "nmcli", "connection", "modify", "uuid", uuid }
  if editMethod == "manual" then
    local addr = noctalia.string.trim(editAddr)
    local gw = noctalia.string.trim(editGw)
    if addr == "" or string.find(addr, "/", 1, true) == nil then
      setStatus("手动模式请填写带掩码的 IPv4，例如 192.168.1.50/24", true)
      return
    end
    table.insert(argv, "ipv4.method")
    table.insert(argv, "manual")
    table.insert(argv, "ipv4.addresses")
    table.insert(argv, addr)
    table.insert(argv, "ipv4.gateway")
    table.insert(argv, gw)
    table.insert(argv, "ipv4.dns")
    table.insert(argv, dnsNorm)
    table.insert(argv, "ipv4.ignore-auto-dns")
    table.insert(argv, editIgnoreAutoDns and "yes" or "no")
  else
    table.insert(argv, "ipv4.method")
    table.insert(argv, "auto")
    table.insert(argv, "ipv4.addresses")
    table.insert(argv, "")
    table.insert(argv, "ipv4.gateway")
    table.insert(argv, "")
    table.insert(argv, "ipv4.dns")
    table.insert(argv, dnsNorm)
    table.insert(argv, "ipv4.ignore-auto-dns")
    table.insert(argv, (dnsNorm ~= "" and editIgnoreAutoDns) and "yes" or "no")
  end

  local opKey = "edit:" .. uuid
  runAction(opKey, argv, "正在保存 " .. name .. "...", "已保存 " .. name, false, function()
    if wasActive then
      runAction("up:" .. uuid, { "nmcli", "--wait", "15", "connection", "up", "uuid", uuid }, "正在重新应用 " .. name .. "...", "已生效: " .. name)
    end
  end)
end

local function buildDevicesCard()
  local rows = {}
  if #devices == 0 then
    table.insert(rows, ui.label({ text = "未检测到网络接口", fontSize = 12, color = "on_surface_variant" }))
  else
    for _, d in ipairs(devices) do
      local info = details[d.device]
      local ip = (info and info.ip4[1]) or ""
      local plainIp = ip ~= "" and nm.stripCidr(ip) or ""
      local gw = (info and info.gateway) or ""
      local isExp = (expandedDev == d.device)
      local opKey = "dev:" .. d.device
      local isPending = pendingOps[opKey] == true
      local linkedConn = (not d.external) and findConnForDevice(d.device, d.connection) or nil

      local rowChildren = {
        ui.row({ gap = 6, align = "center" }, {
          ui.glyph({
            name = nm.deviceGlyph(d.type, d.connected),
            size = 15,
            color = d.connected and "primary" or "on_surface_variant",
          }),
          ui.column({ flexGrow = 1, gap = 2 }, {
            ui.row({ gap = 6, align = "center" }, {
              ui.label({
                text = d.device,
                fontWeight = "bold",
                fontSize = 13,
                color = d.connected and "on_surface" or "on_surface_variant",
                maxLines = 1,
              }),
              ui.label({
                text = d.external and "EXT" or nm.shortType(d.type),
                fontSize = 10,
                color = "on_surface_variant",
              }),
            }),
            ui.label({
              text = plainIp ~= "" and plainIp or (d.connection ~= "" and d.connection or d.state),
              fontSize = 11,
              color = d.connected and "primary" or "on_surface_variant",
              maxLines = 1,
            }),
          }),
          plainIp ~= "" and ui.button({
            glyph = "copy",
            glyphSize = 13,
            variant = "ghost",
            controlSize = "sm",
            tooltip = "复制 IP " .. plainIp,
            onClick = function()
              noctalia.copyToClipboard(plainIp, "text/plain")
              noctalia.osd.show("copy", plainIp)
            end,
          }) or ui.box({ width = 0, height = 0 }),
          ui.button({
            glyph = isExp and "chevron-up" or "chevron-down",
            glyphSize = 13,
            variant = "ghost",
            controlSize = "sm",
            tooltip = "详情 / 编辑 IP",
            onClick = function()
              if isExp then
                expandedDev = nil
              else
                expandedDev = d.device
              end
              render()
            end,
          }),
          (not d.external) and ui.button({
            glyph = d.connected and "plug-off" or "plug",
            glyphSize = 14,
            variant = d.connected and "destructive" or "primary",
            controlSize = "sm",
            enabled = not isPending,
            tooltip = d.connected and ("断开 " .. d.device) or ("连接 " .. d.device),
            onClick = function()
              if d.connected then
                runAction(opKey, { "nmcli", "--wait", "10", "device", "disconnect", d.device }, "正在断开 " .. d.device .. "...", "已断开 " .. d.device)
              else
                runAction(opKey, { "nmcli", "--wait", "15", "device", "connect", d.device }, "正在连接 " .. d.device .. "...", "已连接 " .. d.device)
              end
            end,
          }) or ui.box({ width = 0, height = 0 }),
        }),
      }

      if isExp and info then
        local detailLines = {}
        if d.connection ~= "" then
          table.insert(detailLines, ui.label({ text = "配置: " .. d.connection, fontSize = 11, color = "on_surface_variant", maxLines = 1 }))
        end
        if #info.ip4 > 0 then
          table.insert(detailLines, ui.label({ text = "IPv4: " .. table.concat(info.ip4, ", "), fontSize = 11, color = "on_surface_variant" }))
        end
        if gw ~= "" then
          table.insert(detailLines, ui.label({ text = "网关: " .. gw, fontSize = 11, color = "on_surface_variant" }))
        end
        if #info.dns > 0 then
          table.insert(detailLines, ui.label({ text = "DNS:  " .. table.concat(info.dns, ", "), fontSize = 11, color = "on_surface_variant" }))
        end
        if info.mac ~= "" then
          table.insert(detailLines, ui.label({ text = "MAC:  " .. info.mac, fontSize = 11, color = "on_surface_variant" }))
        end
        table.insert(
          detailLines,
          ui.row({ gap = 6 }, {
            linkedConn and ui.button({
              text = "编辑 IP/DNS",
              glyph = "pencil",
              glyphSize = 12,
              fontSize = 11,
              variant = "secondary",
              controlSize = "sm",
              onClick = function()
                openProfileEditor(linkedConn)
              end,
            }) or ui.box({ width = 0, height = 0 }),
            (not d.external and d.connected) and ui.button({
              text = "Reapply",
              glyph = "refresh",
              glyphSize = 12,
              fontSize = 11,
              variant = "outline",
              controlSize = "sm",
              enabled = not isPending,
              onClick = function()
                runAction(opKey, { "nmcli", "--wait", "10", "device", "reapply", d.device }, "正在重新应用 " .. d.device .. "...", "已 Reapply " .. d.device)
              end,
            }) or ui.box({ width = 0, height = 0 }),
            info.mac ~= "" and ui.button({
              glyph = "copy",
              glyphSize = 12,
              variant = "ghost",
              controlSize = "sm",
              tooltip = "复制 MAC",
              onClick = function()
                noctalia.copyToClipboard(info.mac, "text/plain")
                noctalia.osd.show("copy", info.mac)
              end,
            }) or ui.box({ width = 0, height = 0 }),
          })
        )
        table.insert(rowChildren, ui.separator({ thickness = 1, spacing = 2 }))
        table.insert(rowChildren, ui.column({ gap = 3 }, detailLines))
      end

      table.insert(
        rows,
        ui.column({
          key = "dev:" .. d.device,
          fill = "surface",
          radius = 6,
          paddingH = 12,
          paddingV = 8,
          gap = 6,
        }, rowChildren)
      )
    end
  end

  return ui.column({
    fill = "surface_container",
    border = "outline_variant",
    borderWidth = 1,
    radius = 9,
    paddingH = 12,
    paddingV = 12,
    gap = 8,
    flexGrow = 1,
  }, {
    ui.row({ align = "center", gap = 6 }, {
      ui.label({ text = "当前连接", fontWeight = "bold", fontSize = 14, flexGrow = 1 }),
      ui.label({ text = tostring(#devices) .. " 网卡", fontSize = 12, color = "on_surface_variant" }),
    }),
    ui.scroll({ flexGrow = 1, gap = 8 }, rows),
  })
end

local function submitWifiPassword()
  if not passwordTarget then
    return
  end
  local ssid = passwordTarget.ssid
  local psk = passwordText
  passwordTarget = nil
  passwordText = ""
  if psk == "" then
    setStatus("密码不能为空", true)
    return
  end
  runAction(
    "ap:" .. ssid,
    { "nmcli", "--wait", "15", "device", "wifi", "connect", ssid, "password", psk },
    "正在连接 " .. ssid .. "...",
    "已连接 " .. ssid,
    true
  )
end

local function submitHiddenWifi()
  local ssid = noctalia.string.trim(hiddenSsid)
  local psk = hiddenPass
  hiddenSsid = ""
  hiddenPass = ""
  showHiddenForm = false
  if ssid == "" then
    setStatus("SSID 不能为空", true)
    return
  end
  local argv = { "nmcli", "--wait", "15", "device", "wifi", "connect", ssid, "hidden", "yes" }
  if psk ~= "" then
    table.insert(argv, "password")
    table.insert(argv, psk)
  end
  runAction("ap:" .. ssid, argv, "正在连接 " .. ssid .. "...", "已连接 " .. ssid, true)
end

local function buildApRow(ap, wifiDev)
  local opKey = "ap:" .. ap.ssid
  local isPending = pendingOps[opKey] == true
  local rightLabel = isPending and "..." or (tostring(ap.signal) .. "%")

  return ui.row({
    key = "ap:" .. ap.ssid,
    fill = "surface",
    radius = 6,
    paddingH = 12,
    paddingV = 8,
    gap = 8,
    align = "center",
    onClick = function()
      if isPending then
        return
      end
      if ap.active then
        if wifiDev then
          runAction(opKey, { "nmcli", "--wait", "10", "device", "disconnect", wifiDev }, "正在断开 " .. ap.ssid .. "...", "已断开 " .. ap.ssid, true)
        end
      elseif ap.saved then
        runAction(opKey, { "nmcli", "--wait", "15", "connection", "up", "id", ap.ssid }, "正在连接 " .. ap.ssid .. "...", "已连接 " .. ap.ssid, true)
      elseif ap.secured then
        passwordTarget = { ssid = ap.ssid }
        passwordText = ""
        showHiddenForm = false
        render()
      else
        runAction(opKey, { "nmcli", "--wait", "15", "device", "wifi", "connect", ap.ssid }, "正在连接 " .. ap.ssid .. "...", "已连接 " .. ap.ssid, true)
      end
    end,
  }, {
    ui.glyph({
      name = nm.wifiGlyph(ap.signal),
      size = 15,
      color = ap.active and "primary" or "on_surface",
    }),
    ui.label({
      text = ap.ssid,
      fontWeight = ap.active and "bold" or "normal",
      fontSize = 13,
      flexGrow = 1,
      maxLines = 1,
    }),
    ap.band ~= "" and ui.label({ text = ap.band, fontSize = 10, color = "on_surface_variant" }) or ui.box({ width = 0, height = 0 }),
    ap.secured and ui.glyph({ name = "lock", size = 13, color = "on_surface_variant" }) or ui.box({ width = 0, height = 0 }),
    ui.label({
      text = rightLabel,
      fontSize = 12,
      color = ap.active and "on_surface" or "primary",
    }),
    ap.saved and ui.button({
      glyph = "trash",
      glyphSize = 13,
      variant = "ghost",
      controlSize = "sm",
      enabled = not isPending,
      tooltip = "忘记 " .. ap.ssid,
      onClick = function()
        runAction(opKey, { "nmcli", "connection", "delete", "id", ap.ssid }, "正在忘记 " .. ap.ssid .. "...", "已忘记 " .. ap.ssid, true)
      end,
    }) or ui.box({ width = 0, height = 0 }),
    ap.active and ui.glyph({ name = "check", size = 15, color = "primary" }) or ui.box({ width = 0, height = 0 }),
  })
end

local function buildWifiCard()
  local listRows = {}

  if showHiddenForm then
    table.insert(
      listRows,
      ui.column({ fill = "surface", radius = 8, padding = 10, gap = 8 }, {
        ui.label({ text = "连接隐藏网络", fontWeight = "bold", fontSize = 12 }),
        ui.input({
          key = "hidden-ssid",
          value = "",
          placeholder = "SSID",
          controlSize = "sm",
          focus = true,
          onChange = function(t)
            hiddenSsid = t or ""
          end,
        }),
        ui.input({
          key = "hidden-pass",
          value = "",
          placeholder = "密码（开放网络留空）",
          password = true,
          controlSize = "sm",
          onChange = function(t)
            hiddenPass = t or ""
          end,
          onSubmit = function()
            submitHiddenWifi()
          end,
        }),
        ui.row({ gap = 6, justify = "end" }, {
          ui.button({
            text = "取消",
            variant = "ghost",
            controlSize = "sm",
            onClick = function()
              showHiddenForm = false
              hiddenSsid = ""
              hiddenPass = ""
              render()
            end,
          }),
          ui.button({
            text = "连接",
            variant = "primary",
            controlSize = "sm",
            onClick = function()
              submitHiddenWifi()
            end,
          }),
        }),
      })
    )
  end

  if passwordTarget then
    table.insert(
      listRows,
      ui.column({
        key = "pw-card:" .. passwordTarget.ssid,
        fill = "surface",
        radius = 8,
        padding = 10,
        gap = 8,
      }, {
        ui.label({ text = "输入密码：" .. passwordTarget.ssid, fontWeight = "bold", fontSize = 12 }),
        ui.input({
          key = "pw-input:" .. passwordTarget.ssid,
          value = "",
          placeholder = "Wi-Fi 密码",
          password = true,
          controlSize = "sm",
          focus = true,
          onChange = function(t)
            passwordText = t or ""
          end,
          onSubmit = function()
            submitWifiPassword()
          end,
        }),
        ui.row({ gap = 6, justify = "end" }, {
          ui.button({
            text = "取消",
            variant = "ghost",
            controlSize = "sm",
            onClick = function()
              passwordTarget = nil
              passwordText = ""
              render()
            end,
          }),
          ui.button({
            text = "连接",
            variant = "primary",
            controlSize = "sm",
            onClick = function()
              submitWifiPassword()
            end,
          }),
        }),
      })
    )
  end

  if not wifiRadioOn then
    table.insert(listRows, ui.label({ text = "Wi-Fi 已关闭", fontSize = 12, color = "on_surface_variant" }))
  elseif #aps == 0 then
    table.insert(
      listRows,
      ui.label({
        text = scanning and "正在扫描附近网络..." or "暂无缓存网络，点击右上角刷新扫描",
        fontSize = 12,
        color = "on_surface_variant",
      })
    )
  else
    local wifiDev = firstWifiDevice()
    local addedSavedHeader = false
    local addedAvailHeader = false

    for _, ap in ipairs(aps) do
      if ap.active then
        table.insert(listRows, buildApRow(ap, wifiDev))
      elseif ap.saved then
        if not addedSavedHeader then
          addedSavedHeader = true
          table.insert(listRows, ui.label({ text = "已保存", fontSize = 11, color = "primary" }))
        end
        table.insert(listRows, buildApRow(ap, wifiDev))
      else
        if not addedAvailHeader then
          addedAvailHeader = true
          table.insert(listRows, ui.label({ text = "可用", fontSize = 11, color = "primary" }))
        end
        table.insert(listRows, buildApRow(ap, wifiDev))
      end
    end
  end

  return ui.column({
    fill = "surface_container",
    border = "outline_variant",
    borderWidth = 1,
    radius = 9,
    paddingH = 12,
    paddingV = 12,
    gap = 8,
    flexGrow = 1,
  }, {
    ui.row({ gap = 8, align = "center" }, {
      ui.label({ text = "Wi-Fi", fontWeight = "bold", fontSize = 14, flexGrow = 1 }),
      ui.button({
        glyph = "eye-off",
        glyphSize = 14,
        variant = showHiddenForm and "primary" or "ghost",
        controlSize = "sm",
        enabled = wifiRadioOn,
        tooltip = "连接隐藏 SSID",
        onClick = function()
          showHiddenForm = not showHiddenForm
          passwordTarget = nil
          passwordText = ""
          render()
        end,
      }),
      ui.button({
        key = "wifi-rescan-btn",
        glyph = "refresh",
        glyphSize = 14,
        variant = "ghost",
        controlSize = "sm",
        rotation = scanAngle,
        enabled = wifiRadioOn and not scanning,
        tooltip = scanning and "扫描中..." or "重新扫描 Wi-Fi",
        onClick = function()
          loadWifi(true)
        end,
      }),
      ui.toggle({
        checked = wifiRadioOn,
        enabled = not pendingOps["radio"],
        onChange = function(val)
          local on = (val == "true")
          runAction("radio", { "nmcli", "radio", "wifi", on and "on" or "off" }, on and "正在开启 Wi-Fi..." or "正在关闭 Wi-Fi...", on and "Wi-Fi 已开启" or "Wi-Fi 已关闭", on)
        end,
      }),
    }),
    ui.scroll({ flexGrow = 1, gap = 6 }, listRows),
  })
end

local function buildProfileEditorCard()
  if not editConn then
    return ui.column({
      fill = "surface_container",
      border = "outline_variant",
      borderWidth = 1,
      radius = 12,
      padding = 16,
      gap = 8,
      flexGrow = 1,
      justify = "center",
      align = "center",
    }, {
      ui.glyph({ name = "adjustments", size = 24, color = "on_surface_variant" }),
      ui.label({ text = "点击左侧配置的编辑按钮", fontSize = 13, color = "on_surface_variant" }),
      ui.label({ text = "可切换 DHCP / 手动静态 IP、网关与 DNS", fontSize = 11, color = "on_surface_variant" }),
    })
  end

  local isSaving = pendingOps["edit:" .. editConn.uuid] == true
  local kPrefix = editConn.uuid .. ":" .. tostring(editRev)
  local body = {
    ui.row({ align = "center", gap = 6 }, {
      ui.label({ text = editConn.name, fontWeight = "bold", fontSize = 14, flexGrow = 1, maxLines = 1 }),
      ui.button({
        glyph = "x",
        glyphSize = 13,
        variant = "ghost",
        controlSize = "sm",
        onClick = function()
          editConn = nil
          render()
        end,
      }),
    }),
  }

  if editLoading then
    table.insert(body, ui.label({ text = "正在读取 IPv4 配置...", fontSize = 12, color = "on_surface_variant" }))
  else
    table.insert(
      body,
      ui.row({ gap = 6 }, {
        ui.button({
          text = "自动 (DHCP)",
          fontSize = 12,
          flexGrow = 1,
          controlSize = "sm",
          variant = editMethod == "auto" and "primary" or "secondary",
          onClick = function()
            editMethod = "auto"
            render()
          end,
        }),
        ui.button({
          text = "手动 (Static)",
          fontSize = 12,
          flexGrow = 1,
          controlSize = "sm",
          variant = editMethod == "manual" and "primary" or "secondary",
          onClick = function()
            editMethod = "manual"
            render()
          end,
        }),
      })
    )

    if editMethod == "manual" then
      table.insert(body, ui.label({ text = "IPv4 地址 / 掩码", fontSize = 11, color = "on_surface_variant" }))
      table.insert(
        body,
        ui.input({
          key = "addr:" .. kPrefix,
          value = editAddr,
          placeholder = "例如 192.168.1.50/24",
          controlSize = "sm",
          onChange = function(t)
            editAddr = t or ""
          end,
        })
      )
      table.insert(body, ui.label({ text = "默认网关（可选）", fontSize = 11, color = "on_surface_variant" }))
      table.insert(
        body,
        ui.input({
          key = "gw:" .. kPrefix,
          value = editGw,
          placeholder = "例如 192.168.1.1",
          controlSize = "sm",
          onChange = function(t)
            editGw = t or ""
          end,
        })
      )
    end

    table.insert(body, ui.label({ text = "DNS 服务器（逗号或空格分隔）", fontSize = 11, color = "on_surface_variant" }))
    table.insert(
      body,
      ui.input({
        key = "dns:" .. kPrefix,
        value = editDns,
        placeholder = "例如 223.5.5.5, 1.1.1.1",
        controlSize = "sm",
        onChange = function(t)
          editDns = t or ""
        end,
        onSubmit = function()
          saveProfileIpv4()
        end,
      })
    )

    table.insert(
      body,
      ui.row({ align = "center", gap = 8 }, {
        ui.label({ text = "忽略 DHCP 下发的 DNS", fontSize = 12, flexGrow = 1 }),
        ui.toggle({
          checked = editIgnoreAutoDns,
          onChange = function(v)
            editIgnoreAutoDns = (v == "true")
            render()
          end,
        }),
      })
    )

    table.insert(body, ui.spacer({ flexGrow = 1 }))
    table.insert(
      body,
      ui.row({ gap = 8, justify = "end" }, {
        ui.button({
          text = "取消",
          variant = "ghost",
          controlSize = "sm",
          onClick = function()
            editConn = nil
            render()
          end,
        }),
        ui.button({
          text = editConn.active and "保存并应用" or "保存配置",
          glyph = "check",
          glyphSize = 13,
          variant = "primary",
          controlSize = "sm",
          enabled = not isSaving,
          onClick = function()
            saveProfileIpv4()
          end,
        }),
      })
    )
  end

  return ui.column({
    fill = "surface_container",
    border = "outline_variant",
    borderWidth = 1,
    radius = 12,
    paddingH = 14,
    paddingV = 12,
    gap = 8,
    flexGrow = 1,
  }, body)
end

local function buildProfilesCard()
  local rows = {}
  local needle = string.lower(noctalia.string.trim(filterText))
  local shown = 0

  for _, c in ipairs(conns) do
    local hay = string.lower(c.name .. " " .. nm.shortType(c.type) .. " " .. c.device)
    if needle == "" or string.find(hay, needle, 1, true) ~= nil then
      shown += 1
      local opKey = "conn:" .. c.uuid
      local isPending = pendingOps[opKey] == true
      local isEditing = (editConn ~= nil and editConn.uuid == c.uuid)
      local sub = nm.shortType(c.type)
      if c.active then
        sub = sub .. " · " .. c.device
      end
      if c.autoconnect then
        sub = sub .. " · auto"
      end
      local isConfirming = (confirmDeleteUuid == c.uuid)

      table.insert(
        rows,
        ui.row({
          key = "conn:" .. c.uuid,
          fill = "surface",
          border = isEditing and "primary" or nil,
          borderWidth = isEditing and 1 or 0,
          radius = 8,
          paddingH = 10,
          paddingV = 7,
          gap = 6,
          align = "center",
        }, {
          ui.glyph({
            name = nm.deviceGlyph(c.type, c.active),
            size = 15,
            color = c.active and "primary" or "on_surface_variant",
          }),
          ui.column({ flexGrow = 1, gap = 2 }, {
            ui.label({
              text = c.name,
              fontWeight = c.active and "bold" or "normal",
              fontSize = 13,
              maxLines = 1,
            }),
            ui.label({ text = sub, fontSize = 11, color = "on_surface_variant", maxLines = 1 }),
          }),
          ui.button({
            glyph = "pencil",
            glyphSize = 13,
            variant = isEditing and "primary" or "ghost",
            controlSize = "sm",
            tooltip = "编辑 IP / DNS",
            onClick = function()
              openProfileEditor(c)
            end,
          }),
          ui.button({
            glyph = c.autoconnect and "pin" or "pinned-off",
            glyphSize = 13,
            variant = c.autoconnect and "secondary" or "ghost",
            controlSize = "sm",
            enabled = not isPending,
            tooltip = c.autoconnect and "关闭自动连接" or "开启自动连接",
            onClick = function()
              local nextVal = c.autoconnect and "no" or "yes"
              runAction(opKey, { "nmcli", "connection", "modify", "uuid", c.uuid, "connection.autoconnect", nextVal }, "正在更新配置...", c.name .. " autoconnect=" .. nextVal)
            end,
          }),
          ui.button({
            glyph = isConfirming and "check" or "trash",
            glyphSize = 13,
            variant = isConfirming and "destructive" or "ghost",
            controlSize = "sm",
            enabled = not isPending,
            tooltip = isConfirming and "再次点击确认删除" or "删除配置",
            onClick = function()
              if isConfirming then
                if isEditing then
                  editConn = nil
                end
                runAction(opKey, { "nmcli", "connection", "delete", "uuid", c.uuid }, "正在删除 " .. c.name .. "...", "已删除 " .. c.name)
              else
                confirmDeleteUuid = c.uuid
                render()
              end
            end,
          }),
          ui.button({
            glyph = c.active and "plug-off" or "plug",
            glyphSize = 14,
            variant = c.active and "destructive" or "primary",
            controlSize = "sm",
            enabled = not isPending,
            tooltip = c.active and ("关闭 " .. c.name) or ("启用 " .. c.name),
            onClick = function()
              if c.active then
                runAction(opKey, { "nmcli", "--wait", "10", "connection", "down", "uuid", c.uuid }, "正在关闭 " .. c.name .. "...", "已关闭 " .. c.name)
              else
                runAction(opKey, { "nmcli", "--wait", "15", "connection", "up", "uuid", c.uuid }, "正在启用 " .. c.name .. "...", "已启用 " .. c.name)
              end
            end,
          }),
        })
      )
    end
  end

  if shown == 0 then
    table.insert(rows, ui.label({ text = "无匹配配置", fontSize = 12, color = "on_surface_variant" }))
  end

  return ui.column({
    fill = "surface_container",
    border = "outline_variant",
    borderWidth = 1,
    radius = 12,
    paddingH = 14,
    paddingV = 12,
    gap = 8,
    flexGrow = 1,
  }, {
    ui.input({
      key = "profiles-filter",
      value = filterText,
      placeholder = "筛选配置（名称 / 类型 / 网卡）...",
      controlSize = "sm",
      onChange = function(text)
        filterText = text or ""
        render()
      end,
    }),
    ui.scroll({ flexGrow = 1, gap = 6 }, rows),
  })
end

render = function()
  if not isOpen then
    return
  end

  local rootChildren = {
    ui.row({ gap = 6, align = "center" }, {
      ui.label({ text = "网络", fontWeight = "bold", fontSize = 16, color = "primary", flexGrow = 1 }),
      ui.button({
        text = viewMode == "profiles" and "返回总览" or "配置 & IP/DNS",
        glyph = viewMode == "profiles" and "arrow-left" or "adjustments",
        glyphSize = 13,
        fontSize = 12,
        variant = viewMode == "profiles" and "primary" or "secondary",
        controlSize = "sm",
        onClick = function()
          viewMode = (viewMode == "main") and "profiles" or "main"
          passwordTarget = nil
          passwordText = ""
          render()
        end,
      }),
      ui.button({
        glyph = "terminal-2",
        glyphSize = 14,
        variant = "ghost",
        controlSize = "sm",
        tooltip = "打开 nmtui",
        onClick = function()
          noctalia.runInTerminal("nmtui")
          panel.close()
        end,
      }),
      ui.button({
        glyph = "x",
        glyphSize = 14,
        variant = "outline",
        controlSize = "sm",
        tooltip = "关闭",
        onClick = function()
          panel.close()
        end,
      }),
    }),
  }

  if viewMode == "main" then
    table.insert(
      rootChildren,
      ui.row({ gap = 12, flexGrow = 1 }, {
        buildDevicesCard(),
        buildWifiCard(),
      })
    )
  else
    table.insert(
      rootChildren,
      ui.row({ gap = 12, flexGrow = 1 }, {
        buildProfilesCard(),
        buildProfileEditorCard(),
      })
    )
  end

  if statusMsg ~= "" then
    table.insert(
      rootChildren,
      ui.label({
        text = statusMsg,
        fontSize = 11,
        color = statusIsErr and "error" or "on_surface_variant",
        maxLines = 2,
      })
    )
  end

  panel.render(ui.column({ padding = 12, gap = 12, flexGrow = 1 }, rootChildren))
end

function onFrameTick(deltaMs)
  if not isOpen or not scanning then
    stopScanAnim()
    return
  end
  scanAngle = (scanAngle + deltaMs * 0.36) % 360
  render()
end

function update()
  if not isOpen or viewMode ~= "main" or not wifiRadioOn then
    return
  end
  if scanning or wifiInFlight or passwordTarget ~= nil or showHiddenForm then
    return
  end
  local now = noctalia.nowMs()
  if now - lastAutoScanMs >= 5000 then
    lastAutoScanMs = now
    loadWifi(true, false)
  end
end

noctalia.state.watch("net_rev", function()
  if isOpen then
    refreshAll(false)
  end
end)

function onOpen()
  isOpen = true
  statusMsg = ""
  lastAutoScanMs = noctalia.nowMs()
  panel.setWantsSecondTicks(true)
  render()
  refreshAll(true, true)
end

function onClose()
  isOpen = false
  panel.setWantsSecondTicks(false)
  clearMemory()
end
