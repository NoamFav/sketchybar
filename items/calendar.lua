local settings = require("core.settings")
local colors = require("core.colors")

-- the spacers on both sides are folded into its padding (fewer windows)
local cal = sbar.add("item", {
  icon = {
    color = colors.white,
    padding_left = 8,
    font = {
      style = settings.font.style_map["Bold"],
      size = 12.0,
    },
  },
  label = {
    color = colors.white,
    padding_right = 8,
    width = 49,
    align = "right",
    font = { family = settings.font.numbers },
  },
  position = "right",
  update_freq = 30,
  padding_left = 1 + settings.group_paddings,
  padding_right = 1 + settings.group_paddings,
  background = {
    color = colors.bg1,
    border_color = colors.bg2,
    border_width = 1,
  },
  click_script = "open -a 'Calendar'"
})

cal:subscribe({ "forced", "routine", "system_woke" }, function(env)
  cal:set({ icon = os.date("%a. %d %b."), label = os.date("%H:%M") })
end)
