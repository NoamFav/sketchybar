-- ~/.config/sketchybar/items/widgets/weather.lua
local colors = require("core.colors")
local settings = require("core.settings")
local cache = require("helpers.cache")

-- One wttr.in request feeds both the chip and the popup, cached on disk so a
-- reload paints the last forecast instantly and only refetches when stale.
local CACHE_KEY = "weather"
local TTL = 600 -- 10 min

-- ── Compact chip (icon + temp) ───────────────────────────────────────────────
local weather = sbar.add("item", "widgets.weather", {
	position = "right",
	icon = { string = "􀇃" }, -- default cloud.sun
	label = { string = "…°", font = { style = settings.font.style_map["Bold"], size = 12 } },
	padding_left = 6,
	padding_right = 6,
	update_freq = TTL,
})

-- ── Popup bracket container ──────────────────────────────────────────────────
local weather_bracket = sbar.add("bracket", "widgets.weather.bracket", { weather.name }, {
	background = { color = colors.bg1 },
	popup = { align = "center" },
})

-- Popup rows are created on first open: every item costs a window per display
-- and window count is what makes sketchybar reloads slow.
local rows = nil -- name -> item, once created
local last_payload = nil -- last complete forecast, for filling rows on creation

-- Helper: add a popup row with fixed left/right columns
local function add_row(name, left, right, total_w, left_w, right_w)
	total_w = total_w or 260
	left_w = left_w or 120
	right_w = right_w or 140
	return sbar.add("item", name, {
		position = "popup." .. weather_bracket.name,
		icon = { string = left, align = "left", width = left_w },
		label = { string = right, align = "right", width = right_w },
		width = total_w,
	})
end

local function create_rows()
	rows = {}
	-- Header widths chosen so they never collide
	rows.header = sbar.add("item", "widgets.weather.row.header", {
		position = "popup." .. weather_bracket.name,
		icon = { align = "left", width = 170, string = "—" }, -- city
		label = { align = "right", width = 80, string = "—", max_chars = 6 }, -- "23°C"
		width = 250,
	})

	-- Conditions (full width; we can later add a marquee)
	rows.cond = sbar.add("item", "widgets.weather.row.cond", {
		position = "popup." .. weather_bracket.name,
		icon = { drawing = false },
		label = { string = "—", align = "left", width = 250, max_chars = 999 },
		width = 250,
	})

	rows.feels = add_row("widgets.weather.row.feels", "Feels like", "—")
	rows.humidity = add_row("widgets.weather.row.hum", "Humidity", "—")
	rows.wind = add_row("widgets.weather.row.wind", "Wind", "—")

	-- Simple separator line
	sbar.add("item", "widgets.weather.row.sep", {
		position = "popup." .. weather_bracket.name,
		background = { height = 1, color = colors.bg2 },
		width = 250,
	})

	rows.h1 = add_row("widgets.weather.row.h1", "Next 1h", "—")
	rows.h3 = add_row("widgets.weather.row.h3", "Next 3h", "—")
	rows.h6 = add_row("widgets.weather.row.h6", "Next 6h", "—")
end

-- ── Rendering ────────────────────────────────────────────────────────────────
local function icon_for(condition)
	local c = condition:lower()
	if c:find("storm") or c:find("thunder") then
		return "􀇏" -- cloud.bolt.rain
	elseif c:find("rain") or c:find("drizzle") then
		return "􀇈" -- cloud.rain
	elseif c:find("snow") or c:find("sleet") or c:find("hail") then
		return "􀇇" -- cloud.snow
	elseif c:find("clear") or c:find("sun") then
		return "􀆮" -- sun.max
	elseif c:find("cloud") or c:find("overcast") then
		return "􀇂" -- cloud
	end
	return "􀇃" -- cloud.sun
end

-- returns true if the payload was complete and got rendered
local function render(out)
	if type(out) ~= "string" or out == "" then
		return false
	end
	local lines = {}
	for line in string.gmatch(out, "[^\r\n]+") do
		lines[#lines + 1] = line
	end
	if #lines < 9 then
		return false
	end -- expect 9 fields

	local city, tempC, desc, feelC, humP, windStr, n1, n3, n6 =
		lines[1], lines[2], lines[3], lines[4], lines[5], lines[6], lines[7], lines[8], lines[9]

	-- chip: same "+12°C" style wttr's %t format used to give
	local t = tonumber(tempC)
	local temp = (t and t > 0 and "+" or "") .. tostring(tempC) .. "°C"
	weather:set({ icon = { string = icon_for(desc) }, label = { string = temp } })

	last_payload = out
	if not rows then
		return true
	end
	rows.header:set({
		icon = { string = city },
		label = { string = tostring(tempC) .. "°C" },
	})
	rows.cond:set({ label = { string = desc } })

	rows.feels:set({ label = { string = tostring(feelC) .. "°C" } })
	rows.humidity:set({ label = { string = tostring(humP) .. "%" } })
	rows.wind:set({ label = { string = windStr } })
	rows.h1:set({ label = { string = n1 } })
	rows.h3:set({ label = { string = n3 } })
	rows.h6:set({ label = { string = n6 } })
	return true
end

-- ── Fetch ────────────────────────────────────────────────────────────────────
-- PATH is set inline for jq when launched by services (no login shell needed)
local FETCH_CMD = [[PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
    curl -fsSL -m 15 "https://wttr.in/Paris?format=j1" | jq -r "
      def h(i): .weather[0].hourly[i] | \"\\(.tempC)°C, \\(.weatherDesc[0].value)\";
      [
        .nearest_area[0].areaName[0].value,         # city
        .current_condition[0].temp_C,               # tempC (no unit)
        .current_condition[0].weatherDesc[0].value, # condition
        .current_condition[0].FeelsLikeC,           # feels
        .current_condition[0].humidity,             # humidity
        (.current_condition[0].windspeedKmph|tostring + \" km/h\"), # wind
        h(1), h(3), h(6)
      ] | .[]
    "]]

local fetch_in_flight = false
local function refresh(force)
	if fetch_in_flight then
		return
	end
	local _, age = cache.read(CACHE_KEY)
	if not force and age < TTL - 30 then
		return
	end
	fetch_in_flight = true
	sbar.exec(FETCH_CMD, function(out)
		fetch_in_flight = false
		if render(out) then
			cache.write(CACHE_KEY, out)
		end
	end)
end

-- ── Click behavior ───────────────────────────────────────────────────────────
weather:subscribe("mouse.clicked", function(env)
	if env.BUTTON == "right" then
		sbar.exec([[open -a "Weather"]]) -- right click opens app
	else
		-- first open creates the rows and fills them from the last forecast
		if not rows then
			create_rows()
			render(last_payload)
		end
		sbar.set("widgets.weather.bracket", { popup = { drawing = "toggle" } })
		refresh(false)
	end
end)

-- ── Periodic updates ─────────────────────────────────────────────────────────
weather:subscribe({ "routine", "system_woke" }, function()
	refresh(false)
end)

sbar.add("item", { position = "right", width = settings.group_paddings })

-- Startup: paint the cached forecast immediately, fetch later only if stale
do
	local cached, age = cache.read(CACHE_KEY)
	local painted = render(cached)
	if age >= TTL then
		sbar.delay(painted and 3 or 0.5, function()
			refresh(false)
		end)
	end
end
