-- Under launchd stdout is a log file, so it is block-buffered. SbarLua runs every
-- sbar.exec in a fork() whose child ends with exit(), which flushes the copy of
-- that buffer it inherited: each exec re-wrote whatever was still unflushed
-- (that grew sketchybar.out.log to 28 GB). Line buffering keeps it empty.
io.stdout:setvbuf("line")

-- so core/init.lua's require("sketchybar") can find the compiled lib
package.cpath = package.cpath .. ";/Users/" .. os.getenv("USER") .. "/.local/share/sketchybar_lua/?.so"

-- Only shell out to make when a helper binary is actually missing: running
-- make on every launch blocked startup for ~50ms+ just to find nothing to do.
-- After editing the C sources, rebuild with `make -C ~/.config/sketchybar/helpers`.
local BINARIES = {
	"helpers/menus/bin/menus",
	"helpers/event_providers/cpu_load/bin/cpu_load",
	"helpers/event_providers/network_load/bin/network_load",
}

for _, bin in ipairs(BINARIES) do
	local f = io.open(bin, "r")
	if not f then
		os.execute("(cd helpers && make)")
		break
	end
	f:close()
end
