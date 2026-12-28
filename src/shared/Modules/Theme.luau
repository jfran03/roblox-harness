--!strict
local Theme = {}

Theme.Ink = Color3.fromHex("1B2440")
Theme.InkSoft = Color3.fromHex("5B6785")
Theme.Paper = Color3.fromHex("FFFFFF")
Theme.Outline = Color3.fromHex("0B0B12")
Theme.Disabled = Color3.fromHex("8A90A3")
Theme.DisabledText = Color3.fromHex("D5D9E4")

Theme.Positive = Color3.fromHex("2BB673")
Theme.Negative = Color3.fromHex("E5484D")
Theme.Accent = Color3.fromHex("3E7BFA")
Theme.Reward = Color3.fromHex("F5B83D")

Theme.Title = Font.fromName("BuilderSans", Enum.FontWeight.Bold)
Theme.Text = Font.fromName("BuilderSans", Enum.FontWeight.Medium)
Theme.Number = Font.fromName("BuilderSans", Enum.FontWeight.Heavy)

function Theme.Shade(color: Color3, amount: number): Color3
	return color:Lerp(if amount > 0 then Color3.new(1, 1, 1) else Color3.new(), math.abs(amount))
end

Theme.Faces = {
	Confirm = { Theme.Positive, Theme.Shade(Theme.Positive, -0.16) },
	Cancel = { Theme.Negative, Theme.Shade(Theme.Negative, -0.16) },
	Primary = { Theme.Accent, Theme.Shade(Theme.Accent, -0.16) },
	Off = { Theme.Disabled, Theme.Shade(Theme.Disabled, -0.16) },
}

return Theme
