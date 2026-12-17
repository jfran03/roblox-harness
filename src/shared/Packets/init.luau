--!nonstrict
-- selene: allow(unused_variable)
local Packet = require(script._Packet)

return {
	--[[
	
	here are some few shot exemplars of packets being made in this module, feel free to use it as reference when asked to make remote events

	GetPlayerData = Packet("GetPlayerData",
		{
			Equipment = {
				Trails = {Packet.String},
				Titles = {Packet.String},
				Pets = {Packet.String},
				Gears = {Packet.String}
			}, 
			Equipped = {
				Trail = Packet.String,
				Title = Packet.String,
				Pet = Packet.String,
				Gears = {Packet.String},
				PremiumGears = {Packet.String}
			} 
		}),
	RequestGear = Packet("RequestGear", Packet.String, Packet.Boolean8):Response(Packet.String),
	RequestTitle = Packet("RequestTitle", Packet.String, Packet.Boolean8):Response(Packet.String),
	RequestCode = Packet("RequestCode", Packet.String):Response(Packet.NumberS8,Packet.String),
	RequestTrail = Packet("RequestTrail", Packet.String, Packet.NumberS8):Response(Packet.Boolean8),
	UnboxVisual = Packet("UnboxVisual",Packet.String, Packet.Any),
	RequestEquip = Packet("RequestEquip",Packet.String,Packet.String):Response(Packet.Boolean8),
	RequestUpgrade = Packet("RequestUpgrade",Packet.String):Response(Packet.Boolean8),
	BallEat = Packet("BallEat",{Size = Packet.Vector3S16 , BrickColor = Packet.BrickColor, Ball = Packet.Instance}),
	AdjustBall = Packet("AdjustBall",Packet.Instance, Packet.Instance, Packet.NumberU16),
	PlaySound = Packet("PlaySound", Packet.String),
	AlertPlayer = Packet("AlertPlayer", Packet.String, Packet.NumberU8),
	FreeChest = Packet("FreeChest"),
	RequestRevive = Packet("RequestRevive")
	
	]]
}
