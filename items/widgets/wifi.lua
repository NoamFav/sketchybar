local icons = require("core.icons")
local colors = require("core.colors")
local settings = require("core.settings")

-- kills any stale instance first, then starts the provider that fires "network_update" every 2s for en8
sbar.exec(
	"killall network_load >/dev/null 2>&1; exec $CONFIG_DIR/helpers/event_providers/network_load/bin/network_load en8 network_update 2.0"
)

local popup_width = 250

local wifi_up = sbar.add("item", "widgets.wifi1", {
	position = "right",
	padding_left = -5,
	width = 0,
	icon = {
		padding_right = 0,
		font = {
			style = settings.font.style_map["Bold"],
			size = 9.0,
		},
		string = icons.wifi.upload,
	},
	label = {
		font = {
			family = settings.font.numbers,
			style = settings.font.style_map["Bold"],
			size = 9.0,
		},
		color = colors.red,
		string = "??? Bps",
	},
	y_offset = 4,
})

local wifi_down = sbar.add("item", "widgets.wifi2", {
	position = "right",
	padding_left = -5,
	icon = {
		padding_right = 0,
		font = {
			style = settings.font.style_map["Bold"],
			size = 9.0,
		},
		string = icons.wifi.download,
	},
	label = {
		font = {
			family = settings.font.numbers,
			style = settings.font.style_map["Bold"],
			size = 9.0,
		},
		color = colors.blue,
		string = "??? Bps",
	},
	y_offset = -4,
})

local wifi = sbar.add("item", "widgets.wifi.padding", {
	position = "right",
	label = { drawing = false },
})

local wifi_bracket = sbar.add("bracket", "widgets.wifi.bracket", {
	wifi.name,
	wifi_up.name,
	wifi_down.name,
}, {
	background = { color = colors.bg1 },
	popup = { align = "center", height = 30 },
})

-- Detail rows are created on first open: every item costs a window per
-- display, and window count is what makes sketchybar reloads slow.
local ssid, hostname, ip, mask, router
local copy_label_to_clipboard -- defined below

local function create_rows()
	ssid = sbar.add("item", {
		position = "popup." .. wifi_bracket.name,
		icon = {
			font = {
				style = settings.font.style_map["Bold"],
			},
			string = icons.wifi.router,
		},
		width = popup_width,
		align = "center",
		label = {
			font = {
				size = 15,
				style = settings.font.style_map["Bold"],
			},
			max_chars = 18,
			string = "????????????",
		},
		background = {
			height = 2,
			color = colors.grey,
			y_offset = -15,
		},
	})

	hostname = sbar.add("item", {
		position = "popup." .. wifi_bracket.name,
		icon = {
			align = "left",
			string = "Hostname:",
			width = popup_width / 2,
		},
		label = {
			max_chars = 20,
			string = "????????????",
			width = popup_width / 2,
			align = "right",
		},
	})

	ip = sbar.add("item", {
		position = "popup." .. wifi_bracket.name,
		icon = {
			align = "left",
			string = "IP:",
			width = popup_width / 2,
		},
		label = {
			string = "???.???.???.???",
			width = popup_width / 2,
			align = "right",
		},
	})

	mask = sbar.add("item", {
		position = "popup." .. wifi_bracket.name,
		icon = {
			align = "left",
			string = "Subnet mask:",
			width = popup_width / 2,
		},
		label = {
			string = "???.???.???.???",
			width = popup_width / 2,
			align = "right",
		},
	})

	router = sbar.add("item", {
		position = "popup." .. wifi_bracket.name,
		icon = {
			align = "left",
			string = "Router:",
			width = popup_width / 2,
		},
		label = {
			string = "???.???.???.???",
			width = popup_width / 2,
			align = "right",
		},
	})

	for _, row in ipairs({ ssid, hostname, ip, mask, router }) do
		row:subscribe("mouse.clicked", copy_label_to_clipboard)
	end
end

sbar.add("item", { position = "right", width = settings.group_paddings })

wifi_up:subscribe("network_update", function(env)
	local up_color = (env.upload == "000 Bps") and colors.grey or colors.red
	local down_color = (env.download == "000 Bps") and colors.grey or colors.blue
	wifi_up:set({
		icon = { color = up_color },
		label = {
			string = env.upload,
			color = up_color,
		},
	})
	wifi_down:set({
		icon = { color = down_color },
		label = {
			string = env.download,
			color = down_color,
		},
	})
end)

wifi:subscribe({ "wifi_change", "system_woke" }, function(env)
	sbar.exec("ipconfig getifaddr en0", function(ip)
		local connected = not (ip == "")
		wifi:set({
			icon = {
				string = connected and icons.wifi.connected or icons.wifi.disconnected,
				color = connected and colors.white or colors.red,
			},
		})
	end)
end)

local function hide_details()
	wifi_bracket:set({ popup = { drawing = false } })
end

local function toggle_details()
	-- rows first: a bracket with no popup items has no "popup" in its query
	if not ssid then
		create_rows()
	end
	local should_draw = wifi_bracket:query().popup.drawing == "off"
	if should_draw then
		wifi_bracket:set({ popup = { drawing = true } })
		sbar.exec("networksetup -getcomputername", function(result)
			hostname:set({ label = result })
		end)
		sbar.exec("ipconfig getifaddr en0", function(result)
			ip:set({ label = result })
		end)
		sbar.exec("ipconfig getsummary en0 | awk -F ' SSID : '  '/ SSID : / {print $2}'", function(result)
			ssid:set({ label = result })
		end)
		sbar.exec("networksetup -getinfo Wi-Fi | awk -F 'Subnet mask: ' '/^Subnet mask: / {print $2}'", function(result)
			mask:set({ label = result })
		end)
		sbar.exec("networksetup -getinfo Wi-Fi | awk -F 'Router: ' '/^Router: / {print $2}'", function(result)
			router:set({ label = result })
		end)
	else
		hide_details()
	end
end

wifi_up:subscribe("mouse.clicked", toggle_details)
wifi_down:subscribe("mouse.clicked", toggle_details)
wifi:subscribe("mouse.clicked", toggle_details)
wifi:subscribe("mouse.exited.global", hide_details)

function copy_label_to_clipboard(env)
	local label = sbar.query(env.NAME).label.value
	sbar.exec('echo "' .. label .. '" | pbcopy')
	sbar.set(env.NAME, { label = { string = icons.clipboard, align = "center" } })
	sbar.delay(1, function()
		sbar.set(env.NAME, { label = { string = label, align = "right" } })
	end)
end
