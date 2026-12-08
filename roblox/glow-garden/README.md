# Glow Garden

A cosy idle game. Each player gets a garden plot with six glass pods. Grow them into glowing
plants that fill your lantern with **glow**. Spend glow on upgrades, then **Bloom** your garden
(rebirth) for a permanent multiplier.

## Core loop
1. Join and you're placed on a free plot (up to 8 per server). When a plot frees up, stand on its
   glowing pad to claim it.
2. Walk up to a pod and press **E** to unlock or upgrade it. There are six tiers: Moss Bulb, Dew
   Lily, Dusk Fern, Petal Lamp, Sun Seed and Star Bloom. Every 25 levels doubles a pod's output.
3. Pods fill your **Lantern**, which holds 10 minutes of glow. Press E on it to collect.
4. When this Bloom's earnings reach the threshold, press E on the **Bloom Tree**. Your pods
   reset, and you gain a permanent +0.5× multiplier.
5. While you're away, the garden grows at 50% speed, for up to 2 hours.

## Balance
`../tools/simulate_economy.py` gives the minutes of active play a greedy player needs per Bloom:
**~48, ~77, ~140 and ~285**. To retune, edit `src/shared/Economy.luau` and the constants at the top
of the script together.

## Files
| File | What it does |
| --- | --- |
| `src/shared/Economy.luau` | Costs, rates, bloom maths and number formatting (pure) |
| `src/shared/Config.luau` | Product IDs, plot count, save keys |
| `src/server/Main.server.luau` | Plots, pods, lantern, Bloom, production tick, offline earnings, purchases |
| `src/server/PlayerData.luau` / `Purchases.luau` | Saving and receipts (see the top-level README) |
| `src/client/Hud.client.luau` | Wallet, rate, lantern and bloom meters, shop buttons, toasts |

## Setting up monetisation
- **Developer product:** *Glow pack* (suggested 25–49 R$). It grants 15 minutes of your current
  production, so it stays useful at every stage of the game.
- **Passes:** *Auto-collect* (suggested 149 R$) and *2x Glow* (suggested 199 R$).

Paste the IDs into `src/shared/Config.luau`.

## Publish checklist
- [ ] Play-test in Studio with 2+ players and check that plots and ownership are correct
- [ ] Night-time lighting looks best: set Lighting.ClockTime to about 20 in Studio for screenshots
- [ ] Icon and thumbnails of a fully glowing garden
- [ ] Description, Experience Questionnaire, and genre (Simulator / Idle)
- [ ] Create the products and paste the IDs

## Next updates, ranked
1. **Pod skins and garden decorations** bought with glow. The cosmetic sink keeps players around after Bloom 3.
2. **Daily login gift** at the Bloom Tree.
3. **Visiting**: walk into other gardens and "water" them, which gives both players a 5% boost for 5 minutes.
4. **Seventh pod tier** unlocked at Bloom 3.
5. **Leaderboard** of lifetime glow.
