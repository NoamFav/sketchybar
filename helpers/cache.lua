-- Tiny on-disk cache so expensive scans (brew, git, weather) survive reloads:
-- the bar paints the last known values instantly and only rescans when stale.
-- Each file is "<unix ts>\n<payload>"; pure Lua io, no process spawns.

local DIR = (os.getenv("XDG_CACHE_HOME") or (os.getenv("HOME") .. "/.cache")) .. "/sketchybar"

local cache = {}
local dir_ready = false

local function path(name)
	return DIR .. "/" .. name
end

-- returns payload, age_in_seconds  (nil, math.huge when missing)
function cache.read(name)
	local f = io.open(path(name), "r")
	if not f then
		return nil, math.huge
	end
	local ts = tonumber(f:read("l") or "")
	local payload = f:read("a")
	f:close()
	if not ts then
		return nil, math.huge
	end
	return payload, os.time() - ts
end

function cache.write(name, payload)
	local tmp = path(name) .. ".tmp"
	local f = io.open(tmp, "w")
	if not f and not dir_ready then
		os.execute("mkdir -p '" .. DIR .. "'")
		f = io.open(tmp, "w")
	end
	if not f then
		return
	end
	dir_ready = true
	f:write(os.time(), "\n", payload or "")
	f:close()
	os.rename(tmp, path(name))
end

-- mark stale without dropping the payload (still usable for instant paint)
function cache.invalidate(name)
	local payload = cache.read(name)
	if payload then
		local f = io.open(path(name), "w")
		if f then
			f:write(0, "\n", payload)
			f:close()
		end
	end
end

return cache
