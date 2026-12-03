local colors = require("core.colors")
local icons = require("core.icons")
local settings = require("core.settings")

-- ── Tuning ───────────────────────────────────────────────────────────────────
local COVER_SIZE = 26
local COVER_SCALE = 0.04
local COVER_RADIUS = 5
local SHOW_ON_RIGHT = true
local STARTUP_DELAY = 0.5 -- avoid login race when launched by brew services

local function side()
	return SHOW_ON_RIGHT and "right" or "left"
end

-- temp artwork files (writable even when started by launchd). Music hands out
-- PNG or JPEG data and sketchybar picks its decoder from the file extension
-- (a PNG in a .jpg failed to load and logged "Could not open image file"), so
-- the raw data goes to ART_RAW and is renamed to the extension it really has.
local ART_BASE = "/tmp/sketchybar_music_art"
local ART_RAW = ART_BASE .. ".raw"

-- returns the path of the artwork from a previous run, if any, as long as its
-- content matches its extension (older versions wrote PNG data to .jpg)
local function existing_art()
	for _, ext in ipairs({ ".png", ".jpg" }) do
		local f = io.open(ART_BASE .. ext, "rb")
		if f then
			local is_png = (f:read(4) or "") == "\137PNG"
			f:close()
			if is_png == (ext == ".png") then
				return ART_BASE .. ext
			end
		end
	end
	return nil
end

-- renames ART_RAW to .png/.jpg after its magic bytes; returns the new path
local function adopt_raw_art()
	local f = io.open(ART_RAW, "rb")
	if not f then
		return nil
	end
	local head = f:read(4) or ""
	f:close()
	local ext = (head == "\137PNG") and ".png" or ".jpg"
	os.remove(ART_BASE .. (ext == ".png" and ".jpg" or ".png"))
	if not os.rename(ART_RAW, ART_BASE .. ext) then
		return nil
	end
	return ART_BASE .. ext
end
local initial_art = existing_art()

-- ── Items ────────────────────────────────────────────────────────────────────
-- Cover first so text aligns right after it
local cover = sbar.add("item", "widgets.music.cover", {
	position = side(),
	background = {
		image = initial_art and { string = initial_art, scale = COVER_SCALE, corner_radius = COVER_RADIUS } or nil,
		color = colors.transparent,
		height = COVER_SIZE,
	},
	icon = { drawing = false },
	label = { drawing = false },
	padding_left = 0,
	padding_right = 6,
	updates = true,
})

-- Two-line stack (artist top, title bottom)
local MAX_CHARS = 26

local artist = sbar.add("item", "widgets.music.artist", {
	position = side(),
	width = 0, -- overlay
	padding_left = -5,
	padding_right = 0,
	y_offset = -6, -- top line
	icon = { drawing = false },
	label = {
		max_chars = MAX_CHARS,
		align = "left",
		font = { style = settings.font.style_map["Semibold"], size = 11 },
		color = colors.grey,
	},
})

local title = sbar.add("item", "widgets.music.title", {
	position = side(),
	padding_left = -5,
	padding_right = 6,
	y_offset = 6, -- bottom line
	icon = { drawing = false },
	label = {
		max_chars = MAX_CHARS,
		align = "left",
		font = { style = settings.font.style_map["Bold"], size = 13 },
		color = colors.white,
	},
})

-- Controls
local btn_next = sbar.add("item", "widgets.music.next", {
	position = side(),
	icon = { string = icons.media.forward, font = { size = 12.0 } },
	label = { drawing = false },
	padding_left = 2,
	padding_right = 0,
})
local btn_pp = sbar.add("item", "widgets.music.pp", {
	position = side(),
	icon = { string = icons.media.play_pause, font = { size = 12.0 } },
	label = { drawing = false },
	padding_left = 2,
	padding_right = 2,
})
local btn_prev = sbar.add("item", "widgets.music.prev", {
	position = side(),
	icon = { string = icons.media.back, font = { size = 12.0 } },
	label = { drawing = false },
	padding_left = 4,
	padding_right = 2,
})

-- Chip bracket around (cover + texts + controls)
sbar.add(
	"bracket",
	"widgets.music.bracket",
	{ btn_prev.name, btn_pp.name, btn_next.name, artist.name, title.name, cover.name },
	{ background = { color = colors.bg1, border_color = colors.black, border_width = 1, height = 26 } }
)

sbar.add("item", "widgets.music.padding", {
	position = SHOW_ON_RIGHT and "right" or "left",
	width = settings.group_paddings,
})

-- ── Actions ──────────────────────────────────────────────────────────────────
btn_prev:subscribe("mouse.clicked", function()
	sbar.exec([[/usr/bin/osascript -e 'tell application "Music" to previous track']])
end)
btn_pp:subscribe("mouse.clicked", function()
	sbar.exec([[/usr/bin/osascript -e 'tell application "Music" to playpause']])
end)
btn_next:subscribe("mouse.clicked", function()
	sbar.exec([[/usr/bin/osascript -e 'tell application "Music" to next track']])
end)

for _, it in ipairs({ cover, title, artist }) do
	it:subscribe("mouse.clicked", function()
		sbar.exec([[open -a "Music"]])
	end)
end

-- ── AppleScript helpers (resilient) ──────────────────────────────────────────
-- Return title, artist, player_state even if stopped/not running.
local APPLESCRIPT_INFO = [[
if application "Music" is running then
  tell application "Music"
    set ps to (player state as string)
    if ps is "stopped" then
      return "" & linefeed & "" & linefeed & ps
    end if
    try
      set t to name of current track
      set ar to artist of current track
      return t & linefeed & ar & linefeed & ps
    on error
      return "" & linefeed & "" & linefeed & ps
    end try
  end tell
end if
return "" & linefeed & "" & linefeed & "not_running"
]]

-- Writes current artwork to ART_RAW (returns "ok"/"")
local APPLESCRIPT_ART = ([[
if application "Music" is running then
  tell application "Music"
    try
      if (player state as string) is "stopped" then return ""
      if (count of artworks of current track) is 0 then return ""
      set outFile to POSIX file "%s"
      set d to data of artwork 1 of current track
      try
        set fh to open for access outFile with write permission
        set eof of fh to 0
        write d to fh
        close access fh
      on error
        try
          close access outFile
        end try
        return ""
      end try
      return "ok"
    on error
      return ""
    end try
  end tell
end if
return ""
]]):format(ART_RAW)

-- ── Rendering ────────────────────────────────────────────────────────────────
-- Event-driven: Music.app broadcasts com.apple.Music.playerInfo on every
-- play/pause/skip, and sketchybar hands its userInfo to us as env.INFO. That
-- replaces polling two osascripts every 2s. osascript only runs once at
-- startup/wake, and artwork is only re-extracted when the track changes.

sbar.add("event", "music_change", "com.apple.Music.playerInfo")

local last = { title = nil, artist = nil, art_key = nil }

local function render(t, ar)
	t = (t and t ~= "") and t or "—"
	ar = ar or ""
	if t ~= last.title then
		last.title = t
		title:set({ label = { string = t } })
	end
	if ar ~= last.artist then
		last.artist = ar
		artist:set({ label = { string = ar } })
	end
end

local art_in_flight = false
local function refresh_art(key)
	if key == last.art_key or art_in_flight then
		return
	end
	art_in_flight = true
	-- Try to fetch art; keep previous art on failure
	sbar.exec("/usr/bin/osascript -e '" .. APPLESCRIPT_ART:gsub("'", [["]]) .. "'", function(ok)
		art_in_flight = false
		local path = type(ok) == "string" and ok:match("ok") and adopt_raw_art()
		if path then
			last.art_key = key
			cover:set({
				background = {
					height = COVER_SIZE,
					image = { string = path, scale = COVER_SCALE, corner_radius = COVER_RADIUS },
				},
			})
		end
	end)
end

local function handle(t, ar, st)
	render(t, ar)
	if t and t ~= "" and st ~= "stopped" and st ~= "not_running" then
		refresh_art(t .. "\31" .. (ar or ""))
	end
end

-- one-shot query, for startup and wake (no notification has fired yet)
local function refresh_once()
	sbar.exec("/usr/bin/osascript -e '" .. APPLESCRIPT_INFO:gsub("'", [["]]) .. "'", function(meta)
		if type(meta) ~= "string" then
			render(nil, nil)
			return
		end
		-- title \n artist \n state; keep empty fields (no artist, stopped, ...)
		local t, ar, st = meta:gsub("\r", ""):match("^(.-)\n(.-)\n([^\n]*)")
		handle(t, ar, st or "not_running")
	end)
end

cover:subscribe("music_change", function(env)
	local info = env.INFO
	if type(info) ~= "table" then
		refresh_once()
		return
	end
	local st = (info["Player State"] or ""):lower()
	if st == "stopped" then
		handle(nil, nil, st)
	else
		handle(info["Name"], info["Artist"], st)
	end
end)

-- small delay at login helps when started by brew services
sbar.delay(STARTUP_DELAY, refresh_once)

-- also refresh on wake
cover:subscribe("system_woke", refresh_once)
