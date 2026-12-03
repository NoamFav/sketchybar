local colors = require("core.colors")
local icons = require("core.icons")
local settings = require("core.settings")

-- named: menus.lua moves its items in right after it. The spacers that used to
-- sit on both sides are folded into its padding (one window per display less each).
local apple = sbar.add("item", "apple", {
  icon = {
    font = { size = 15.0 },
    string = icons.apple,
    padding_right = 8,
    padding_left = 8,
  },
  label = { drawing = false },
  background = {
    color = colors.bg1,
    border_color = colors.bg2,
    border_width = 1,
  },
  padding_left = 1 + settings.paddings,
  padding_right = 1 + settings.paddings,
  click_script = "$CONFIG_DIR/helpers/menus/bin/menus -s 0"
})
