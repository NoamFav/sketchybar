local colors = require("core.colors")
local settings = require("core.settings")
local app_icons = require("helpers.app_icons")
local cache = require("helpers.cache")

-- AeroSpace emits this on workspace changes; we subscribe to it below
sbar.add("event", "aerospace_workspace_change")

local minimal = os.getenv("SKETCHYBAR_MINIMAL") == "1"

-- Why so few items: sketchybar gives every item (brackets and drawing=off items
-- included) its own window on every display, and on macOS 26 a reload costs
-- WindowServer time that grows with the square of the window count. Each
-- workspace used to be 3 items (chip + invisible bracket + padding) = 9 windows,
-- and all 30 existed up front. Now a workspace is one item, created the first
-- time it has windows or focus (the set in use is cached for the next start).

-- ── Configuration ────────────────────────────────────────────────────────────

-- Display mapping: 3 = left monitor, 1 = middle monitor, 2 = right monitor,
-- each workspace only shows on its designated monitor's bar
local WORKSPACE_LAYOUT = minimal
		and {
			{ display = 1, workspaces = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0" } },
		}
	or {
		{ display = 2, workspaces = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0" } },
		{ display = 1, workspaces = { "Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P" } },
		{ display = 3, workspaces = { "A", "S", "D", "F", "G", "Z", "X", "C", "V", "B" } },
	}

local function make_style(display_num)
	return {
		chip_bg = colors.bg1,
		chip_border = colors.black,
		chip_height = 26,
		bracket_border = colors.bg2,
		active_icon_highlight = colors.blue,
		active_label_highlight = colors.white,
		inactive_icon_color = colors.white,
		inactive_label_color = colors.grey,
	}
end

local DISPLAY_STYLES = {}
for _, group in ipairs(WORKSPACE_LAYOUT) do
	if not DISPLAY_STYLES[group.display] then
		DISPLAY_STYLES[group.display] = make_style(group.display)
	end
end
local STYLE = DISPLAY_STYLES[1] or make_style(1)

-- ── State ────────────────────────────────────────────────────────────────────

local workspace_items = {} -- workspace -> { item, display, style, visible, label, focused }
local separator_items = {} -- display -> separator item name

-- workspace -> display, built once so lookups don't walk WORKSPACE_LAYOUT every time
local workspace_to_display = {}
local workspace_group = {} -- workspace -> { group, index in group, order in layout }
do
	local order = 0
	for _, group in ipairs(WORKSPACE_LAYOUT) do
		for i, ws in ipairs(group.workspaces) do
			order = order + 1
			workspace_to_display[ws] = group.display
			workspace_group[ws] = { group = group, index = i, order = order }
		end
	end
end

-- ── Item creation ────────────────────────────────────────────────────────────

local function create_workspace_item(ws, style)
	style = style or STYLE
	local display = workspace_to_display[ws] or "active"

	local item = sbar.add("item", "aws." .. ws, {
		position = "left",
		display = display,
		icon = {
			font = { family = settings.font.numbers },
			string = ws,
			padding_left = 15,
			padding_right = 8,
			color = STYLE.inactive_icon_color,
			highlight_color = STYLE.active_icon_highlight,
		},
		label = {
			padding_right = 20,
			color = STYLE.inactive_label_color,
			highlight_color = STYLE.active_label_highlight,
			font = "sketchybar-app-font:Regular:16.0",
			y_offset = -1,
		},
		-- the chip's own padding replaces the separate per-workspace padding item:
		-- every item costs one window per display, and window count is what makes
		-- reloads slow (see the note at the top of this file)
		padding_right = 1 + settings.group_paddings,
		padding_left = 1,
		background = {
			color = STYLE.chip_bg,
			border_width = 1,
			height = STYLE.chip_height,
			border_color = STYLE.chip_border,
		},
		click_script = "aerospace workspace " .. ws,
		drawing = "off",
	})

	item:subscribe("mouse.clicked", function(env)
		if env.BUTTON == "right" then
			sbar.exec("aerospace move-node-to-workspace " .. ws)
		end
	end)

	return item
end

local separators_created = false
local move_queue, move_in_flight = {}, false
local update_separators -- defined with the separator logic below

-- name of the item a late-created chip must sit before: the next existing chip
-- of its group, else its display's separator (which closes every group)
local function anchor_for(ws)
	local pos = workspace_group[ws]
	if pos then
		for j = pos.index + 1, #pos.group.workspaces do
			local next_ws = pos.group.workspaces[j]
			if workspace_items[next_ws] then
				return workspace_items[next_ws].item.name
			end
		end
		return separator_items[pos.group.display]
	end
	return nil
end

local function ensure_workspace_exists(ws)
	if workspace_items[ws] then
		return workspace_items[ws]
	end

	local display = workspace_to_display[ws] or "active"
	local style = DISPLAY_STYLES[display] or STYLE
	local item = create_workspace_item(ws, style)

	-- items are created with drawing=off; tracking that lets refreshes skip no-op sets
	local workspace = { item = item, display = display, style = style, visible = false }
	workspace_items[ws] = workspace

	-- created after startup: sbar.add appends at the end of the left side, so
	-- it is queued to be moved into place (flush_moves) before it is shown
	if separators_created and workspace_group[ws] then
		workspace.pending = true
		move_queue[#move_queue + 1] = ws
	end

	return workspace
end

-- One `sketchybar --move` call per batch, at most one in flight. Moves run last
-- chip first, each before its next existing chip (or the separator), so chips
-- created together land in layout order.
local function flush_moves()
	if move_in_flight or #move_queue == 0 then
		return
	end
	local batch = move_queue
	move_queue = {}
	table.sort(batch, function(a, b)
		return workspace_group[a].order > workspace_group[b].order
	end)
	local args = {}
	for _, ws in ipairs(batch) do
		args[#args + 1] = "--move " .. workspace_items[ws].item.name .. " before " .. anchor_for(ws)
	end
	move_in_flight = true
	sbar.exec("sketchybar " .. table.concat(args, " "), function()
		move_in_flight = false
		for _, ws in ipairs(batch) do
			local workspace = workspace_items[ws]
			workspace.pending = false
			if workspace.want_visible then
				workspace.want_visible = nil
				workspace.visible = true
				workspace.item:set({ drawing = "on" })
			end
		end
		update_separators()
		flush_moves()
	end)
end

-- returns the first separator, which also carries the event subscriptions
-- (a dedicated observer item would cost another window per display)
local function create_separators()
	local first
	for _, group in ipairs(WORKSPACE_LAYOUT) do
		local display = group.display
		if not separator_items[display] then
			local sep = sbar.add("item", string.format("aws.sep.%d", display), {
				position = "left",
				display = display,
				width = settings.group_paddings * 2,
				drawing = "off",
				updates = true,
			})
			separator_items[display] = sep.name
			first = first or sep
		end
	end
	separators_created = true
	return first
end

-- ── Visibility and styling ───────────────────────────────────────────────────
--
-- Everything below works off one `aerospace` call per refresh (it used to be
-- 1 + 30 + N separate processes every 5s) and remembers what it last pushed to
-- sketchybar, so an unchanged workspace costs zero IPC.

-- stderr is dropped: while AeroSpace isn't running every refresh failed with
-- "Can't connect to AeroSpace server" (1.8 GB of sketchybar.err.log)
local REFRESH_CMD = "aerospace list-workspaces --focused 2>/dev/null; "
	.. "aerospace list-windows --all --format '%{workspace}|%{app-name}' 2>/dev/null"
local WINDOWS_CMD = "aerospace list-windows --all --format '%{workspace}|%{app-name}' 2>/dev/null"

local separator_drawing = {} -- display -> last pushed drawing bool

local function set_workspace_visibility(ws, visible)
	local workspace = workspace_items[ws]
	if not workspace then
		if not visible then
			return -- never used: don't create it just to hide it
		end
		workspace = ensure_workspace_exists(ws)
	end
	if workspace.pending then
		workspace.want_visible = visible
		return
	end
	if workspace.visible == visible then
		return
	end
	workspace.visible = visible
	local drawing_state = visible and "on" or "off"

	workspace.item:set({ drawing = drawing_state })
end

local function update_workspace_appearance(ws, is_focused, label)
	local workspace = workspace_items[ws]
	if not workspace or (workspace.label == label and workspace.focused == is_focused) then
		return
	end
	workspace.label = label
	workspace.focused = is_focused
	local style = workspace.style or STYLE

	workspace.item:set({
		icon = { highlight = is_focused },
		label = { string = label, highlight = is_focused },
		background = {
			color = is_focused and colors.with_alpha(style.active_icon_highlight, 0.18) or style.chip_bg,
			border_color = is_focused and style.active_icon_highlight or style.bracket_border,
		},
	})
end

-- ── Separators ───────────────────────────────────────────────────────────────

local function group_has_visible(workspaces)
	for _, ws in ipairs(workspaces) do
		if workspace_items[ws] and workspace_items[ws].visible then
			return true
		end
	end
	return false
end

function update_separators()
	for i = 1, (#WORKSPACE_LAYOUT - 1) do
		-- only show the separator when both neighboring groups actually have something to separate
		local drawing = group_has_visible(WORKSPACE_LAYOUT[i].workspaces)
			and group_has_visible(WORKSPACE_LAYOUT[i + 1].workspaces)
		local sep_name = separator_items[i]
		if sep_name and separator_drawing[i] ~= drawing then
			separator_drawing[i] = drawing
			sbar.set(sep_name, { drawing = drawing and "on" or "off" })
		end
	end
end

-- ── Main update loop ─────────────────────────────────────────────────────────

-- the workspaces in use are cached so the next start creates exactly those up
-- front, in order, with no moves
local CACHE_KEY = "aws"
local last_shown = cache.read(CACHE_KEY)
local function remember_shown(list)
	if list ~= last_shown then
		last_shown = list
		cache.write(CACHE_KEY, list)
	end
end

local icon_cache = {} -- app name -> glyph, so the app_icons lookup chain runs once per app
local function icon_for(app_name)
	local icon = icon_cache[app_name]
	if not icon then
		icon = app_icons[app_name] or app_icons["Default"] or "·"
		icon_cache[app_name] = icon
	end
	return icon
end

local function apply(focused_workspace, output)
	-- workspace -> icon string, in window order, one icon per app
	local labels, seen = {}, {}
	for line in string.gmatch(output or "", "[^\r\n]+") do
		local ws, app_name = line:match("^([^|]*)|(.*)$")
		if ws then
			app_name = app_name:match("^%s*(.-)%s*$")
			if app_name ~= "" then
				local seen_ws = seen[ws]
				if not seen_ws then
					seen_ws = {}
					seen[ws] = seen_ws
				end
				-- skip dupes so a workspace with 5 terminal windows doesn't show 5 terminal icons
				if not seen_ws[app_name] then
					seen_ws[app_name] = true
					labels[ws] = (labels[ws] or "") .. icon_for(app_name)
				end
			end
		elseif not focused_workspace then
			focused_workspace = line:gsub("%s+", "")
		end
	end

	local shown = {}
	for _, group in ipairs(WORKSPACE_LAYOUT) do
		for _, ws in ipairs(group.workspaces) do
			local is_focused = (ws == focused_workspace)
			local should_show = is_focused or seen[ws] ~= nil
			set_workspace_visibility(ws, should_show)
			if should_show then
				shown[#shown + 1] = ws
				update_workspace_appearance(ws, is_focused, labels[ws] or " —")
			end
		end
	end

	flush_moves()
	update_separators()
	remember_shown(table.concat(shown, " "))
end

-- Coalesce bursts (workspace switch + front app switch fire together): at most
-- one aerospace call in flight, plus one queued follow-up.
local in_flight, queued, queued_focus = false, false, nil

local function update_all_workspaces(focused_hint)
	if in_flight then
		queued, queued_focus = true, focused_hint
		return
	end
	in_flight = true
	sbar.exec(focused_hint and WINDOWS_CMD or REFRESH_CMD, function(output)
		apply(focused_hint, type(output) == "string" and output or "")
		in_flight = false
		if queued then
			queued = false
			update_all_workspaces(queued_focus)
		end
	end)
end

-- ── Init ─────────────────────────────────────────────────────────────────────

do
	local cached = {}
	for ws in string.gmatch(last_shown or "", "%S+") do
		cached[ws] = true
	end
	for _, group in ipairs(WORKSPACE_LAYOUT) do
		for _, ws in ipairs(group.workspaces) do
			if cached[ws] then
				ensure_workspace_exists(ws)
			end
		end
	end
end

local observer = create_separators()

observer:subscribe("aerospace_workspace_change", function(env)
	local focused = env.FOCUSED_WORKSPACE
	update_all_workspaces((focused and focused ~= "") and focused or nil)
end)

-- opening/closing a window almost always moves app focus, so this catches most
-- window changes immediately instead of waiting for the poll
observer:subscribe({ "front_app_switched", "system_woke" }, function(_)
	update_all_workspaces()
end)

-- AeroSpace doesn't emit an event for windows opening/closing within a workspace,
-- so keep a slow safety-net poll (one cheap aerospace call each tick)
local POLL_SECONDS = 10
local function periodic_refresh()
	update_all_workspaces()
	sbar.delay(POLL_SECONDS, periodic_refresh)
end

periodic_refresh()
