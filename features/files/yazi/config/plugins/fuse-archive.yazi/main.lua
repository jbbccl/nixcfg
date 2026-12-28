local runtime = os.getenv("XDG_RUNTIME_DIR")
local base = ((runtime and runtime ~= "" and runtime or "/tmp"):gsub("/+$", "")) .. "/yazi-fuse-archive"
local cache = os.getenv("XDG_CACHE_HOME")
local home = os.getenv("HOME")
local index_dir = ((cache and cache ~= "" and cache) or (home and home ~= "" and (home .. "/.cache")) or "/tmp"):gsub("/+$", "") .. "/ratarmount"

local ARCHIVE_EXT = {}
for ext in ("7z tar rar zip tgz txz tzst tzstd tbz tbz2 tlz tlz4 tlzma taz gz xz zst zstd bz2 lz4 lzma br iso cab cpio deb rpm lha lzh ar xar jar war"):gmatch("%S+") do
	ARCHIVE_EXT[ext] = true
end

local LIST_KEYS = {
	{ on = "q",       run = "quit" },
	{ on = "<Esc>",   run = "quit" },
	{ on = "k",       run = "up" },
	{ on = "j",       run = "down" },
	{ on = "<Up>",    run = "up" },
	{ on = "<Down>",  run = "down" },
	{ on = "<Enter>", run = "enter" },
	{ on = "l",       run = "enter" },
	{ on = "<Right>", run = "enter" },
	{ on = "u",       run = "stop" },
	{ on = "x",       run = "stop" },
	{ on = "U",       run = "stop_all" },
}

local M = {}

local state = ya.sync(function(self, op, k, v)
	self.origins = self.origins or {}
	self.pending = self.pending or {}
	if op == "ctx" then
		local h = cx.active.current.hovered
		return {
			cwd = tostring(cx.active.current.cwd),
			url = h and tostring(h.url) or nil,
			is_dir = h and h.cha.is_dir or false,
		}
	elseif op == "set" then
		self.origins[k] = v
	elseif op == "get" then
		return self.origins[k]
	elseif op == "del" then
		self.origins[k] = nil
	elseif op == "origins" then
		local copy = {}
		for mnt, orig in pairs(self.origins) do copy[mnt] = orig end
		return copy
	elseif op == "p_set" then
		self.pending[k] = v
	elseif op == "p_get" then
		local p = self.pending[k]
		return p and { archive = p.archive, name = p.name, pid = p.pid, cancelled = p.cancelled } or nil
	elseif op == "p_cancel" then
		if self.pending[k] then self.pending[k].cancelled = true end
	elseif op == "p_del" then
		self.pending[k] = nil
	elseif op == "p_list" then
		local copy = {}
		for mnt, p in pairs(self.pending) do
			copy[#copy + 1] = { mnt = mnt, archive = p.archive, name = p.name, pid = p.pid, cancelled = p.cancelled }
		end
		return copy
	end
end)

local modal_set = ya.sync(function(self, items)
	self.items = items
	self.cursor = math.max(0, math.min(self.cursor or 0, math.max(0, #items - 1)))
	if not self.children then
		self.children = Modal:children_add(self, 10)
	end
	ui.render()
end)

local modal_close = ya.sync(function(self)
	if self.children then
		Modal:children_remove(self.children)
		self.children = nil
		ui.render()
	end
end)

local modal_move = ya.sync(function(self, delta)
	local n = #(self.items or {})
	self.cursor = n == 0 and 0 or ya.clamp(0, (self.cursor or 0) + delta, n - 1)
	ui.render()
end)

local modal_active = ya.sync(function(self)
	local item = self.items and self.items[(self.cursor or 0) + 1]
	return item and { state = item.state, mnt = item.mnt, name = item.name, origin = item.origin } or nil
end)

local function notify(level, msg, timeout)
	ya.notify { title = "fuse-archive", content = msg, timeout = timeout or 4, level = level }
end

local function norm(p)
	return p == "/" and "/" or p:gsub("/+$", "")
end

local function is_archive(path)
	local name = path:match("([^/]+)$") or ""
	local ext = name:match(".+%.([^.]+)$")
	return ext ~= nil and ARCHIVE_EXT[ext:lower()] == true
end

local function mount_path(archive)
	local name = (archive:match("([^/]+)$") or "archive"):gsub("[%s%c\\]+", "_"):gsub("^%.+", "_")
	local hash = ya.hash(archive):sub(1, 8)
	return base .. "/" .. (#name > 200 and hash or (name .. "." .. hash))
end

local function pid_alive(pid)
	if not pid then
		return false
	end
	local f = io.open("/proc/" .. tostring(pid) .. "/stat", "r")
	if not f then
		return false
	end
	local stat = f:read("*a") or ""
	f:close()
	local st = stat:match("%) (%S)")
	return st ~= nil and st ~= "Z"
end

local function active_mounts()
	local list, set = {}, {}
	local f = io.open("/proc/mounts", "r")
	if not f then
		return list, set
	end
	local prefix = base .. "/"
	for line in f:lines() do
		local mp = line:match("^%S+%s+(%S+)")
		if mp and mp:sub(1, #prefix) == prefix and not set[mp] then
			set[mp] = true
			list[#list + 1] = mp
		end
	end
	f:close()
	return list, set
end

local function current_mount(cwd)
	local prefix = base .. "/"
	if cwd:sub(1, #prefix) ~= prefix then
		return nil
	end
	local seg = cwd:sub(#prefix + 1):match("^([^/]+)")
	return seg and (prefix .. seg) or nil
end

local function unmount_one(mnt)
	local out, err = Command("fusermount3"):arg({ "-u", mnt }):output()
	if not out then
		return false, tostring(err)
	elseif not out.status.success then
		local msg = (out.stderr or ""):gsub("%s+$", "")
		return false, msg ~= "" and msg or ("exit " .. tostring(out.status.code))
	end
	fs.remove("dir", Url(mnt))
	state("del", mnt)
	return true
end

local function unmount_target(mnt)
	local ctx = state("ctx")
	local cur = current_mount(norm(ctx.cwd))
	if cur == mnt then
		local origin = state("get", cur)
		if origin and fs.cha(Url(origin)) then
			ya.emit("reveal", { origin })
		else
			ya.emit("cd", { os.getenv("HOME") or "/" })
		end
		ya.sleep(0.05)
	end
	return unmount_one(mnt)
end

local function cancel_pending(mnt)
	local p = state("p_get", mnt)
	if not p then
		return false
	end
	state("p_cancel", mnt)
	if p.pid and pid_alive(p.pid) then
		Command("kill"):arg({ "-TERM", tostring(p.pid) }):output()
		ya.sleep(0.05)
	end
	local _, mounted = active_mounts()
	if not mounted[mnt] then
		fs.remove("dir", Url(mnt))
	end
	if not pid_alive(p.pid) then
		state("p_del", mnt)
	end
	return true, p.name
end

local function read_stderr(child)
	local lines = {}
	while true do
		local line, ev = child:read_line()
		if ev == 1 then
			lines[#lines + 1] = line
		elseif ev ~= 0 then
			break
		end
	end
	return table.concat(lines):gsub("%s+$", "")
end

local function spawn_mount(prog, args, mnt, archive, name)
	local child, cerr = Command(prog):arg(args):stderr(Command.PIPED):spawn()
	if not child then
		return false, false, "spawn " .. prog .. " failed: " .. tostring(cerr)
	end

	state("p_set", mnt, { archive = archive, name = name, pid = child:id(), cancelled = false })

	local status, werr
	while true do
		status, werr = child:try_wait()
		if status or werr then
			break
		end
		local p = state("p_get", mnt)
		if p and p.cancelled then
			child:start_kill()
			child:wait()
			return false, true, nil
		end
		ya.sleep(0.15)
	end

	local p = state("p_get", mnt)
	if p and p.cancelled then
		return false, true, nil
	end
	if status and status.success then
		return true, false, nil
	end

	local msg = read_stderr(child)
	if msg == "" then
		msg = werr and tostring(werr) or ("exit " .. tostring(status and status.code))
	end
	return false, false, msg
end

local function cleanup_cancelled(mnt)
	state("p_del", mnt)
	local _, mounted = active_mounts()
	if not mounted[mnt] then
		fs.remove("dir", Url(mnt))
	end
end

local function run_mount_task(archive, mnt)
	local name = archive:match("([^/]+)$") or archive
	local ok, err = fs.create("dir_all", Url(mnt))
	if not ok then
		local msg = "mkdir failed: " .. tostring(err)
		notify("error", msg, 6)
		error(msg)
	end

	-- lazycache avoids upfront full decompression; fall back to ratarmount for Zip64/huge tar quirks
	local ok1, cancelled1, err1 = spawn_mount("fuse-archive", { "-o", "lazycache", archive, mnt }, mnt, archive, name)
	if ok1 then
		state("p_del", mnt)
		state("set", mnt, archive)
		return ya.emit("cd", { mnt })
	elseif cancelled1 then
		return cleanup_cancelled(mnt)
	end

	fs.create("dir_all", Url(index_dir))
	local ok2, cancelled2, err2 = spawn_mount("ratarmount", { "--index-folders", index_dir, "--", archive, mnt }, mnt, archive, name)
	if ok2 then
		state("p_del", mnt)
		state("set", mnt, archive)
		return ya.emit("cd", { mnt })
	elseif cancelled2 then
		return cleanup_cancelled(mnt)
	end

	state("p_del", mnt)
	fs.remove("dir", Url(mnt))
	local msg = "fuse-archive: " .. err1 .. "; ratarmount: " .. err2
	notify("error", msg, 6)
	error(msg)
end

local function do_mount(self, ctx)
	ctx = ctx or state("ctx")
	if not ctx.url or ctx.is_dir or ctx.url:sub(1, 1) ~= "/" then
		return notify("warn", "Select a local archive file first")
	end

	local mnt = mount_path(ctx.url)
	local _, mounted = active_mounts()
	if mounted[mnt] then
		state("set", mnt, ctx.url)
		return ya.emit("cd", { mnt })
	end

	local p = state("p_get", mnt)
	if p then
		if pid_alive(p.pid) then
			return notify("info", "Mounting " .. p.name .. "... (w -> x or M a to cancel)", 3)
		end
		state("p_del", mnt)
		fs.remove("dir", Url(mnt))
	end

	local name = ctx.url:match("([^/]+)$") or ctx.url
	if ya.task then
		ya.task("plugin", {
			self._id or "fuse-archive",
			args = { "mount-task", ctx.url, mnt },
		}):name("Mount " .. name):spawn()
	else
		run_mount_task(ctx.url, mnt)
	end
end

local function do_enter(self)
	local ctx = state("ctx")
	if not ctx.url then
		return
	elseif ctx.is_dir then
		return ya.emit("enter", {})
	elseif ctx.url:sub(1, 1) == "/" and is_archive(ctx.url) then
		return do_mount(self, ctx)
	end
end

local function do_leave()
	local ctx = state("ctx")
	local cwd = norm(ctx.cwd)
	local cur = current_mount(cwd)
	if cur and cwd == cur then
		local origin = state("get", cur)
		if origin and fs.cha(Url(origin)) then
			return ya.emit("reveal", { origin })
		end
	end
	ya.emit("leave", {})
end

local function do_leave_real()
	local ctx = state("ctx")
	local cwd = norm(ctx.cwd)
	if cwd:sub(1, 1) == "/" and cwd ~= "/" then
		local out = Command("realpath"):arg({ "--", cwd }):output()
		if out and out.status.success then
			local real = norm((out.stdout or ""):gsub("\n$", ""))
			if real ~= "" and real ~= "/" and real ~= cwd then
				return ya.emit("reveal", { real })
			end
		end
	end
	ya.emit("leave", {})
end

local function collect_items()
	local list, mounted = active_mounts()
	local origins = state("origins")
	local items = {}

	for _, p in ipairs(state("p_list")) do
		if mounted[p.mnt] then
			state("p_del", p.mnt)
		elseif pid_alive(p.pid) then
			items[#items + 1] = { state = "mounting", mnt = p.mnt, name = p.name, origin = p.archive }
		else
			state("p_del", p.mnt)
			fs.remove("dir", Url(p.mnt))
		end
	end

	for _, mnt in ipairs(list) do
		local origin = origins[mnt]
		local name = (origin and origin:match("([^/]+)$")) or mnt:match("([^/]+)$") or mnt
		items[#items + 1] = { state = "mounted", mnt = mnt, name = name, origin = origin or mnt }
	end
	return items
end

local function unmount_all()
	local cancelled = 0
	for _, p in ipairs(state("p_list")) do
		if cancel_pending(p.mnt) then
			cancelled = cancelled + 1
		end
	end

	local list = active_mounts()
	-- LIFO order so nested archives unmount before their parents
	local count, last_err = 0, nil
	for i = #list, 1, -1 do
		local ok, err = unmount_target(list[i])
		if ok then
			count = count + 1
		else
			last_err = err
		end
	end
	return count, #list, cancelled, last_err
end

local function do_unmount()
	local ctx = state("ctx")
	local list, mounted = active_mounts()

	local cur = current_mount(norm(ctx.cwd))
	if cur and mounted[cur] then
		local ok, err = unmount_target(cur)
		if not ok then
			return notify("error", "Unmount failed: " .. err, 6)
		end
		return notify("info", "Unmounted " .. (cur:match("([^/]+)$") or cur), 2)
	end

	if ctx.url and not ctx.is_dir and ctx.url:sub(1, 1) == "/" then
		local target = mount_path(ctx.url)
		if state("p_get", target) then
			local ok, name = cancel_pending(target)
			if ok then
				return notify("info", "Cancelled mount: " .. name, 2)
			end
		elseif mounted[target] then
			local ok, err = unmount_one(target)
			if not ok then
				return notify("error", "Unmount failed: " .. err, 6)
			end
			return notify("info", "Unmounted " .. (ctx.url:match("([^/]+)$") or ctx.url), 2)
		end
	end

	local pending = state("p_list")
	if #list == 0 and #pending == 0 then
		return notify("info", "No mounted archives", 2)
	end

	local count, total, cancelled, last_err = unmount_all()
	if last_err then
		notify("error", string.format("Unmounted %d/%d; error: %s", count, total, last_err), 6)
	elseif cancelled > 0 and count > 0 then
		notify("info", string.format("Unmounted %d, cancelled %d", count, cancelled), 2)
	elseif cancelled > 0 then
		notify("info", string.format("Cancelled %d mount(s)", cancelled), 2)
	else
		notify("info", string.format("Unmounted %d archive(s)", count), 2)
	end
end

local function do_list()
	local items = collect_items()
	if #items == 0 then
		return notify("info", "No mounted or mounting archives", 2)
	end

	modal_set(items)
	while true do
		local idx = ya.which { cands = LIST_KEYS, silent = true }
		local run = idx and LIST_KEYS[idx].run or "quit"
		if run == "quit" then
			break
		elseif run == "up" then
			modal_move(-1)
		elseif run == "down" then
			modal_move(1)
		elseif run == "enter" then
			local item = modal_active()
			if item and item.state == "mounted" then
				modal_close()
				return ya.emit("cd", { item.mnt })
			elseif item then
				notify("info", "Still mounting " .. item.name .. "...", 2)
			end
		elseif run == "stop" then
			local item = modal_active()
			if item then
				if item.state == "mounting" then
					cancel_pending(item.mnt)
					notify("info", "Cancelled mount: " .. item.name, 2)
				else
					local ok, err = unmount_target(item.mnt)
					if ok then
						notify("info", "Unmounted " .. item.name, 2)
					else
						notify("error", "Unmount failed: " .. err, 6)
					end
				end
				local next_items = collect_items()
				if #next_items == 0 then
					break
				end
				modal_set(next_items)
			end
		elseif run == "stop_all" then
			local count, total, cancelled, last_err = unmount_all()
			if last_err then
				notify("error", string.format("Unmounted %d/%d; error: %s", count, total, last_err), 6)
			else
				notify("info", string.format("Unmounted %d, cancelled %d", count, cancelled), 2)
			end
			break
		end
	end
	modal_close()
end

function M:new(area)
	local chunks = ui.Layout()
		:constraints({ ui.Constraint.Percentage(15), ui.Constraint.Percentage(70), ui.Constraint.Percentage(15) })
		:split(area)
	chunks = ui.Layout()
		:direction(ui.Layout.HORIZONTAL)
		:constraints({ ui.Constraint.Percentage(10), ui.Constraint.Percentage(80), ui.Constraint.Percentage(10) })
		:split(chunks[2])
	self._area = chunks[2]
	return self
end

function M:reflow() return { self } end

function M:redraw()
	local rows = {}
	for _, it in ipairs(self.items or {}) do
		rows[#rows + 1] = ui.Row { it.state, it.name, it.origin }
	end

	local border = ui.Border(ui.Edge.ALL)
	if th and th.input and th.input.border_set then
		border:set("rounded")
	else
		border:type(ui.Border.ROUNDED)
	end

	return {
		ui.Clear(self._area),
		border
			:area(self._area)
			:style(ui.Style():fg("blue"))
			:title(ui.Line("Archives  Enter:cd  u/x:stop  U:all  q:quit"):align(ui.Align.CENTER)),
		ui.Table(rows)
			:area(self._area:pad(ui.Pad(1, 2, 1, 2)))
			:header(ui.Row({ "State", "Archive", "Source" }):style(ui.Style():bold()))
			:row(self.cursor or 0)
			:row_style(ui.Style():fg("blue"):underline())
			:widths {
				ui.Constraint.Length(10),
				ui.Constraint.Percentage(30),
				ui.Constraint.Percentage(70),
			},
	}
end

function M:click() end
function M:scroll() end
function M:touch() end

function M:entry(job)
	local action = job.args[1]
	if action == "enter" then
		do_enter(self)
	elseif action == "leave" then
		do_leave()
	elseif action == "leave-real" then
		do_leave_real()
	elseif action == "unmount" then
		do_unmount()
	elseif action == "list" then
		do_list()
	elseif action == "mount-task" then
		run_mount_task(job.args[2], job.args[3])
	else
		do_mount(self)
	end
end

return M
