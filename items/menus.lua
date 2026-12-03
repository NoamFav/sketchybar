local colors = require("core.colors")
local icons = require("core.icons")
local settings = require("core.settings")

-- The 15 menu slots, their bracket and padding only exist once menus are first
-- shown (clicking the front app name): every item costs a window per display,
-- and window count is what makes sketchybar reloads slow.

local max_items = 15
local menu_items = {}
local menu_padding = nil
local menus_shown = false

-- one hidden item carries both subscriptions (was a watcher + a swap item)
local menu_controller = sbar.add("item", "menus_controller", {
  drawing = false,
  updates = true,
})
sbar.add("event", "swap_menus_and_spaces")

local function update_menus()
  sbar.exec("$CONFIG_DIR/helpers/menus/bin/menus -l", function(menus)
    if not menus_shown then return end
    sbar.set('/menu\\..*/', { drawing = false })
    menu_padding:set({ drawing = true })
    local id = 1
    for menu in string.gmatch(menus, '[^\r\n]+') do
      if id < max_items then
        menu_items[id]:set( { label = menu, drawing = true } )
      else break end
      id = id + 1
    end
  end)
end

-- creates the slots (appended at the end of the left side), moves them right
-- after the apple item in one CLI call, then calls `done`
local function create_menus(done)
  local moves = {}
  local previous = "apple"
  for i = 1, max_items, 1 do
    menu_items[i] = sbar.add("item", "menu." .. i, {
      padding_left = settings.paddings,
      padding_right = settings.paddings,
      drawing = false,
      icon = { drawing = false },
      label = {
        font = {
          style = settings.font.style_map[i == 1 and "Heavy" or "Semibold"]
        },
        padding_left = 6,
        padding_right = 6,
      },
      click_script = "$CONFIG_DIR/helpers/menus/bin/menus -s " .. i,
    })
    moves[#moves + 1] = "--move menu." .. i .. " after " .. previous
    previous = "menu." .. i
  end

  sbar.add("bracket", { '/menu\\..*/' }, {
    background = { color = colors.bg1 }
  })

  menu_padding = sbar.add("item", "menu.padding", {
    drawing = false,
    width = 5
  })
  moves[#moves + 1] = "--move menu.padding after " .. previous

  sbar.exec("sketchybar " .. table.concat(moves, " "), done)
end

menu_controller:subscribe("front_app_switched", function(env)
  if menus_shown then update_menus() end
end)

menu_controller:subscribe("swap_menus_and_spaces", function(env)
  if menus_shown then
    menus_shown = false
    sbar.set("/menu\\..*/", { drawing = false })
    sbar.set("/space\\..*/", { drawing = true })
    sbar.set("front_app", { drawing = true })
  else
    menus_shown = true
    sbar.set("/space\\..*/", { drawing = false })
    sbar.set("front_app", { drawing = false })
    if menu_items[1] then
      update_menus()
    else
      create_menus(update_menus)
    end
  end
end)

return menu_controller
