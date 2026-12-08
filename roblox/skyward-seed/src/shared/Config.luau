--!strict
-- Every tunable in one place. Replace the 0 IDs with your own after you
-- create the products in Creator Dashboard (Monetization > Passes / Developer Products).

local Config = {
	-- Monetisation (0 = disabled; the buttons hide themselves)
	DevProducts = {
		SkipCheckpoint = 0, -- jump to the next checkpoint (run no longer counts for the leaderboard)
		CoinPack = 0, -- +CoinPackAmount coins
	},
	GamePasses = {
		DoubleCoins = 0,
	},
	CoinPackAmount = 500,
	SkipFallbackCoins = 150, -- if a skip is bought with no checkpoint ahead

	-- Course
	StageCount = 100, -- platforms per daily tower; the last one is the summit
	CheckpointEvery = 10,
	StartPosition = { x = 0, y = 6, z = 0 },
	FallDistance = 35, -- studs below your checkpoint before you are returned to it
	MinSecondsPerCheckpoint = 6, -- anti-teleport: faster than this between checkpoints is ignored

	-- Rewards
	CoinsPerCheckpoint = 10,
	SummitCoins = 250,
	DailyFirstSummitBonus = 250,

	-- Data
	DataStoreName = "SkywardSeed_Player_v1",
	LeaderboardPrefix = "SkywardSeed_Daily_v1_",
	AutosaveSeconds = 60,
}

return Config
