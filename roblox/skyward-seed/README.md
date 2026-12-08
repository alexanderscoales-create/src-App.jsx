# Skyward Seed

A daily procedurally generated obby tower. Every UTC day, a new seed grows a 100-platform spiral
into the sky. The tower is identical on every server, so the **daily speed leaderboard** is fair.

## Core loop
1. Spawn on the start platform. The board beside it shows today's fastest summits.
2. Climb. Platforms get smaller, gaps get wider, and hazards appear more often the higher you go:
   - **Narrow**: wooden beams
   - **Phase**: glassy platforms that blink, then vanish for 1.4s
   - **Crumble**: shake, then drop away for 3s after you touch them
   - **Bounce**: pink pads that launch you up to a high platform
3. Every 10th platform is a green **checkpoint**, worth coins. If you fall, you go straight back
   to your last checkpoint, with no death screen.
4. Reach the gold **summit** to earn coins and get your time posted. The first summit of the day
   pays a bonus. Then start again.

Coins buy **trails** (Shop button). Common and rare trails are always on sale. Two **limited**
trails from a pool of six rotate every UTC day, the same on every server, so players check in daily.
Summiting on consecutive days builds a **streak** that unlocks trails which can't be bought
(3, 7 and 30 days). These are pure status items.

Every jump is checked by `../tools/check_course.py` against default character physics: 400 days,
0 impossible jumps.

## Files
| File | What it does |
| --- | --- |
| `src/shared/Rng.luau` | Deterministic xorshift RNG, the same on every server |
| `src/shared/Course.luau` | Seed → platform list (pure, testable) |
| `src/shared/Config.luau` | All tunables and product IDs |
| `src/shared/Cosmetics.luau` | Trails, daily limited rotation, streak rules |
| `src/server/CourseBuilder.luau` | Builds parts and runs the phase, crumble and bounce behaviours |
| `src/server/Main.server.luau` | Runs, checkpoints, rewards, leaderboard, purchases |
| `src/server/PlayerData.luau` / `Purchases.luau` | Saving and receipts (see the top-level README) |
| `src/client/Hud.client.luau` | Progress bar, timer, coins, shop buttons, toasts |

## Setting up monetisation
In Creator Dashboard → your experience → Monetization:
- **Developer products:** *Skip checkpoint* (suggested 25 R$) and *Coin pack* (suggested 49 R$).
- **Pass:** *2x Coins* (suggested 99 R$).

Paste the IDs into `src/shared/Config.luau`. A run that uses a skip still pays coins but is marked
*assisted* and isn't ranked, so the leaderboard can't be bought.

## Publish checklist
- [ ] Play-test in Studio (solo, then Test → 2 players) and fix any Output errors
- [ ] Icon (512×512) and 3 thumbnails (1920×1080): screenshot the spiral at dusk
- [ ] Description: "A brand new tower grows every day. Can you top today's leaderboard?"
- [ ] Complete the Experience Questionnaire (age rating), and set genre to Obby / Platformer
- [ ] Turn on API services and set max players (suggested 20)
- [ ] Create the products and paste the IDs
- [ ] Post a 15s clip of a summit run on TikTok and Shorts (use the clipper)

## Next updates, ranked
1. ~~Coin shop for trails~~ and ~~daily streak~~: done.
2. ~~Limited trail billboard at spawn~~: done (today's two limited trails and a countdown to the rotation).
3. **Hard mode**: tower 2 from the same seed with faster phases and smaller platforms.
4. **All-time leaderboard** of total summits.
5. **Spectate the leader** button.
6. **Weekly "giant tower"** event of 300 stages.
