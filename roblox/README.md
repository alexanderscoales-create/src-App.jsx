# Roblox games

Two original, small, shippable games. All world geometry is built by code, so each one works by
syncing into an **empty Baseplate** with Rojo: no models or uploaded assets needed.

| Game | Genre | Core loop | Why it can earn |
| --- | --- | --- | --- |
| [Skyward Seed](skyward-seed/) | Daily obby | A new 100-stage tower is generated every day (same on every server). Climb, hit checkpoints, race the daily speed board. | A new course every day gives players a reason to come back. Sells *Skip checkpoint*, *Coin pack* and a *2x Coins* pass. |
| [Glow Garden](glow-garden/) | Cosy idle | Claim a plot, unlock and upgrade six glowing pods, collect your lantern, then **Bloom** (rebirth) for a permanent multiplier. | Idle games keep players over long sessions and bring them back for offline earnings. Sells a *Glow pack*, plus *Auto-collect* and *2x Glow* passes. |

## Status: untested in Roblox Studio

This code was written outside Studio. **Nothing here has been run in-engine or type-checked yet.**
The generation and economy maths are verified by the Python mirrors in `tools/`. Your first job is
to open each game in Studio, press Play and fix anything the Output window reports.

```sh
python3 tools/check_course.py       # every daily tower is jumpable, no overlapping platforms
python3 tools/simulate_economy.py   # minutes of play to each Bloom
```

To type-check, install [luau-lsp](https://github.com/JohnnyMorganz/luau-lsp) (the VS Code
extension "Luau Language Server" does it for you). Open a game folder and fix anything it underlines.

## Quickest way to open a game (no Rojo)

Download `places/GlowGarden.rbxlx` (or `SkywardSeed.rbxlx`) and double-click it. It opens in
Roblox Studio with every script in place, plus a baseplate. Then:

1. File → Publish to Roblox.
2. Game Settings → Security → turn on **Enable Studio Access to API Services**.
3. Press Play, then check the Output window (View → Output) and send me any red errors.

These files are generated from `src/` by `python3 tools/build_place.py`, so rebuild them after
editing the code. Edits you make inside Studio won't flow back to `src/`: use Rojo (below) once
you're editing regularly.

## Opening a game with Rojo (for ongoing development)

1. Install Rojo. Either use the Studio plugin (Plugins tab, search "Rojo") plus the CLI from
   <https://rojo.space>, or use `rokit add rojo-rbx/rojo`.
2. In a terminal: `cd roblox/skyward-seed` (or `glow-garden`), then `rojo serve`.
3. In Studio, create a new **Baseplate**, then Plugins → Rojo → **Connect**.
4. File → Publish to Roblox. Then Game Settings → Security → turn on **Enable Studio Access to API
   Services**, so DataStores work while testing.
5. Press Play.

## Shared design rules (both games)

- **Server-authoritative.** Clients only *receive* state. Skyward Seed detects checkpoints with
  server-side touches and refuses to let you advance more than one checkpoint at a time. Glow
  Garden does every action through server-side ProximityPrompts. Neither game has a
  client-to-server remote to exploit.
- **Safe saving** (`PlayerData.luau`). Uses `UpdateAsync` only, with retries and backoff, a soft
  session lock, autosave every 60s, and saves on leave and on shutdown (`BindToClose`). New
  fields are reconciled into old saves.
- **Safe purchases** (`Purchases.luau`). `ProcessReceipt` is idempotent: each `PurchaseId` is
  recorded. The grant is saved *before* `PurchaseGranted` is returned, and rolled back if the
  save fails.
- **Monetisation IDs** live in each game's `src/shared/Config.luau`. A `0` hides that button, so
  the game is playable before you create any products.
