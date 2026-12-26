require("gvfs"):setup({})

local last_url, last_time = nil, 0

function Current:click(event, up)
	if up then return end
	local y = event.y - self._area.y + 1
	if self._folder.window[y] then
		Entity:new(self._folder.window[y]):click(event, up)
	end
end

function Entity:click(event, up)
	if up then return end

	if event.is_middle then
		last_url, last_time = nil, 0
		if self._file.cha.is_dir then
			ya.emit("tab_create", { self._file.url })
		else
			ya.emit("reveal", { self._file.url })
			ya.emit("toggle", {})
		end
		return
	end

	ya.emit("reveal", { self._file.url })
	if event.is_right then
		last_url, last_time = nil, 0
		ya.emit("open", {})
		return
	end

	if event.is_left then
		local url, now = tostring(self._file.url), ya.time()
		if url == last_url and now - last_time <= 0.4 then
			last_url, last_time = nil, 0
			ya.emit(self._file.cha.is_dir and "enter" or "open", { hovered = true })
		else
			last_url, last_time = url, now
		end
	end
end

function Tabs:click(event, up)
	if up then return end
	for i = #cx.tabs, 1, -1 do
		if self._offsets[i] and event.x >= self._offsets[i] then
			if event.is_middle then
				if #cx.tabs > 1 then
					ya.emit("tab_close", { i - 1 })
				end
			elseif event.is_left then
				ya.emit("tab_switch", { i - 1 })
			end
			break
		end
	end
end

function Tabs:scroll(_, step)
	if step ~= 0 then
		ya.emit("tab_switch", { step > 0 and 1 or -1, relative = true })
	end
end
