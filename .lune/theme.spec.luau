-- Checks the starter theme's shape. Run from the repo root: lune run theme.spec
local fs = require("@lune/fs")
local luau = require("@lune/luau")

local checks = 0
local function check(name: string, condition: boolean)
	checks += 1
	assert(condition, "FAILED: " .. name)
end

local function colour(r: number, g: number, b: number): any
	local self = { R = r, G = g, B = b }
	function self:Lerp(goal: any, alpha: number): any
		return colour(r + (goal.R - r) * alpha, g + (goal.G - g) * alpha, b + (goal.B - b) * alpha)
	end
	return self
end

local environment = {
	Color3 = {
		new = function(r: number?, g: number?, b: number?)
			return colour(r or 0, g or 0, b or 0)
		end,
		fromHex = function(hex: string)
			local value = tonumber(hex, 16) :: number
			return colour((value // 65536) / 255, (value // 256 % 256) / 255, (value % 256) / 255)
		end,
	},
	Font = {
		fromName = function(name: string, weight: any)
			return { Name = name, Weight = weight }
		end,
	},
	Enum = { FontWeight = { Bold = "Bold", Medium = "Medium", Heavy = "Heavy" } },
}
local Theme =
	luau.load(fs.readFile("src/shared/Modules/Theme.luau"), { debugName = "Theme", environment = environment })()

check("ink is darker than paper", Theme.Ink.R < Theme.Paper.R)
check("shade up lightens", Theme.Shade(Theme.Ink, 0.5).R > Theme.Ink.R)
check("shade down darkens", Theme.Shade(Theme.Paper, -0.5).R < Theme.Paper.R)
check("shade by nothing keeps the colour", Theme.Shade(Theme.Accent, 0).G == Theme.Accent.G)
for name, face in Theme.Faces do
	check(`{name} has a top and a bottom`, #face == 2)
	check(`{name} is darker at the bottom`, face[2].R + face[2].G + face[2].B < face[1].R + face[1].G + face[1].B)
end
for _, name in { "Title", "Text", "Number" } do
	check(`{name} is a font`, Theme[name].Name ~= nil)
end

print(`theme.spec: {checks} checks passed`)
