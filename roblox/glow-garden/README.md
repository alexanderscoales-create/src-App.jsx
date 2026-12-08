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
6. Every 12 minutes a **Starfall** hits the whole server for 2 minutes. During it, all glow is
   doubled and every unlocked pod has a ~21% chance to **mutate**: Starlit (1.5×), then Radiant
   (2×), then Celestial (3×). Mutations are permanent and survive Bloom, so they're a collection.
   The server announces each mutation, so other players see it.
7. The **Charm Cart** in the middle of the map restocks every 5 minutes with 4 random charms. The
   stock is the same for everyone in the server. Charms are bought with glow, never with Robux.
   Each one is a permanent production bonus that survives Bloom: Common +3%, Rare +7%, Epic +15%,
   Legendary +35%. Prices scale with your production, so the cart stays relevant all game. Your
   charm and mutation count is shown on your garden's sign for everyone to see.

8. **Daily gift:** the first join each UTC day gives free glow. It's 5 minutes of production on day 1, growing
   by 5 minutes a day up to 35 minutes on a 7-day streak, and a missed day resets the streak. This is aimed
   at Roblox's 28-day retention ranking.

9. The **Brightest Gardens** board beside the cart shows the all-time top 10 by lifetime glow, across every server.

10. **Starter quests:** seven quests in order (unlock a pod, collect the lantern, reach level 5, unlock the
    second pod, buy a charm, catch a Starfall, Bloom), each paying glow. They teach every feature and speed
    up the slow first two minutes, which matters because Roblox penalises games people leave quickly.

11. **Watering:** every garden has a watering can by its front path. Watering someone else's garden gives you
    both +10% glow for 5 minutes (it stacks to 30 minutes at most), and each player can water once every 5 minutes.
    It gives players a reason to visit each other's gardens, and the research found social play drives retention.

### Published odds (Charm Cart, per restock; from 200k simulated restocks)
Contains at least one Epic: **42%**. Contains a Legendary: **12% (about 1 in 8)**. Per slot,
the rarity weights are Common 60, Rare 28, Epic 10 and Legendary 2.5. Each rarity's weight is
shared between that rarity's charms, and the 4 slots never repeat a charm. In December, three
**winter charms** (Frost Lantern, Snowglobe Garden, Winter Star) join the pool and share their
rarity's weight, so the rarity odds above don't change. They never stock in any other month.

## Balance
`../tools/simulate_economy.py` gives the minutes of active play a greedy player needs per Bloom:
**~48, ~77, ~140 and ~285**. To retune, edit `src/shared/Economy.luau` and the constants at the top
of the script together.

## Files
| File | What it does |
| --- | --- |
| `src/shared/Economy.luau` | Costs, rates, bloom and mutation maths, number formatting (pure) |
| `src/shared/Charms.luau` | Charm list (including winter charms), cart stock rolling, prices and bonuses (pure) |
| `src/shared/Config.luau` | Product IDs, plot count, save keys |
| `src/server/Main.server.luau` | Plots, pods, lantern, Bloom, production tick, offline earnings, purchases |
| `src/server/PlayerData.luau` / `Purchases.luau` | Saving and receipts (see the top-level README) |
| `src/client/Hud.client.luau` | Wallet, rate, lantern and bloom meters, shop buttons, toasts |

## Setting up monetisation
- **Developer products:**
  - *Glow pack* (suggested 25–49 R$). It grants 15 minutes of your current production, so it
    stays useful at every stage of the game.
  - *Summon Starfall* (suggested 49–99 R$). Starts or extends a Starfall for **the whole server**
    and announces who bought it. One purchase helps everyone, so buying gets public credit (why
    people pay), and buyers get extra rolls at rare mutations (what they get).
  - *Starter Pack* (suggested 49 R$, shown until bought). Fixed contents: 30 minutes of production
    (at least 2,000 glow) plus the Rare **Moon Moth** charm. Nothing in it is random.
  - *Restock cart* (suggested 25–49 R$). Restocks the Charm Cart for the whole server right now.

**Paid random items (UK).** *Summon Starfall* (random mutation rolls) and *Restock cart* (random
stock) can count as paid random items under Roblox policy. The game asks `PolicyService` for each
player and **only shows these two buttons when `ArePaidRandomItemsRestricted` is false**. It fails
closed: if the check errors, the buttons stay hidden. In the Experience Questionnaire, declare
paid random items and paste the odds above into the description. Everything random can also be
earned for free (natural Starfalls every 12 minutes, timed restocks).

- **Passes:** *Auto-collect* (suggested 149 R$) and *2x Glow* (suggested 199 R$).

Paste the IDs into `src/shared/Config.luau`.

## Publish checklist
- [ ] Play-test in Studio with 2+ players and check that plots and ownership are correct
- [ ] Night-time lighting looks best: set Lighting.ClockTime to about 20 in Studio for screenshots
- [ ] Icon and thumbnails of a fully glowing garden
- [ ] Description, Experience Questionnaire, and genre (Simulator / Idle)
- [ ] Create the products and paste the IDs

## Next updates, ranked
Ranked by the research: Roblox discovery now rewards **28-day retention**, and the top earners run
on scarcity, shared server events and visible collections.

1. ~~Server-wide events~~ (Starfall), ~~timed restock shop~~ (Charm Cart) and ~~visible collection on signs~~: done.
2. ~~Winter charms~~ (December only) and ~~Starter Pack~~: done.
3. **Gifting**: buy a Glow pack for another player in the server. Social, and good for buyers' standing.
4. **Mutation and charm trading** between players. Plan moderation before shipping it.
5. **Pod skins and garden decorations** bought with glow. The cosmetic sink keeps players around after Bloom 3.
7. ~~Visiting / watering~~: done.
8. **Seventh pod tier** unlocked at Bloom 3.
9. **Skyward Seed tower as a mini-game** that pays out glow, so one live game carries both.
