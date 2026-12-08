--!strict
-- Replace the 0 IDs with your own from Creator Dashboard (Monetization).

local Config = {
	DevProducts = {
		GlowPack = 0, -- grants GlowPackMinutes of current production (at least GlowPackMinimum)
		SummonStarfall = 0, -- starts (or extends) a server-wide Starfall for everyone
		RestockCart = 0, -- instantly restocks the Charm Cart for the whole server
		StarterPack = 0, -- one per player: StarterGlowMinutes of production (min StarterGlowMinimum) + a Rare charm
	},
	GamePasses = {
		AutoCollect = 0, -- lantern empties into your wallet automatically
		DoubleGlow = 0, -- x2 production
	},
	GlowPackMinutes = 15,
	GlowPackMinimum = 500,
	StarterGlowMinutes = 30,
	StarterGlowMinimum = 2000,

	StarfallEverySeconds = 12 * 60, -- natural event cadence
	StarfallDurationSeconds = 120,
	FirstStarfallSeconds = 4 * 60, -- first event after a server starts

	WaterBoost = 1.10, -- both players' glow ×1.10 while watered
	WaterBoostSeconds = 5 * 60,
	WaterCooldownSeconds = 5 * 60, -- per waterer

	MaxPlots = 8,
	PlotRadius = 90,

	DataStoreName = "GlowGarden_Player_v1",
	LeaderboardName = "GlowGarden_Lifetime_v1",
	AutosaveSeconds = 60,
	TickSeconds = 1,
}

return Config
