# Turbo Reel

Sport fishing for 1-4 riders (plus bots) on one shared ocean (docs/games/fishing.md). Your stationary bike drives a pedal boat and, once a fish bites, turns the big-game reel.

- **Free Roam** (the headline mode, competitive): drive out from the harbour across the shallows, the reef, the shelf and the deep to the abyss at the edge of the world. Ease off below 20 % FTP-equivalent and the boat drifts to a stop; a light menu offers the fish you can see there (cast), Drive on and Turn around. A cast dives the wobbler to the fish, then you jig: the lure comes home to the boat over about 40 s and is recast there, and while you hold your lure band at 40 % of your FTP or more the bites come sooner (about 15 s after the dive on average, against about 30 s without the jig). The bite starts a fight. Bigger fish live farther out and fight harder; points scale with weight, so many small fish near the dock and a few giants far out both pay. Most points when the clock runs out wins; a fight on at time-up may finish (at most 5 more minutes).
- **Big game trip** (`big_game_30`): the same race on its own short map, the harbour and then one stretch of bluewater where only yellowfin tuna and giant grouper live, and both bite from the first cast.
- **Workouts** (co-op): structured plans on an endless map; the boat trolls between fights and the plan's fish bite.

The fight (both modes): in ERG the trainer holds the fish's pull, so cadence is the skill: keep it inside the tension band; too slow strains the line (snap), too fast throws the hook. The fish tires while you are in band; runs and jumps are surges. At the boat a 30 s Landing in SIM gives a 15 s gaff sprint (a full gaff meter is a Trophy, x1.5 points).

You feel the fish on the trainer. The bigger the fish, the harder it hits:

- **The strike.** When a fish takes the lure, the trainer hits once, hard and short, then lets go. While you wait in Free Roam (SIM) it is a grade spike of 6 % for the smallest fish up to 14 % for the giants, for 1 to 1.5 s. In a workout's Troll (ERG) it is a pull of 60 % up to 120 % of your FTP on top of the target, for 1.5 to 2 s. The fight starts once the hit is over.
- **A run.** When a fish runs or jumps, the target steps straight to the run's peak and a pull of 20 % (small fish) up to 50 % (size 1) of your FTP comes on with it, at once. Both hold for the whole run (10-30 s, longer for bigger species) and drop away together the moment it ends. A strike is a knock; a run is a weight that stays.
- **The last lunge.** 3-6 s into the gaff sprint the fish fights once more: a 3-7 % grade for 5 s.

Your haptic strength setting scales every one of these, and with haptics off you get none of them (a run still raises the target to its peak). A fish's size for all of this is sqrt(kg / 200), from 0.15 up to 1: a 1 kg mackerel is the smallest, a 60 kg tuna about half way, a 200 kg grouper or marlin the top.

Trainer limits (BRIEF 4.6): the game changes trainer load only through `ctx.directives`, and the platform keeps every target between 50 W and the trainer's own maximum. Driving is SIM with a course grade of 0.5 % + 2 (v / 15 m/s)^2 (at most 3 %, the game's own cap; v without the planing gain); each fight is its own ERG phase, validated by the PlanValidator when it is replanned in; pull changes glide over six steps inside the phase's `range_pct`; by the game's own design no ERG target passes 110 % (the haptics ride on top), and a fight that may run past 300 s stays at or below 105 %. The giant grouper holds 105-110 % for 3-4.5 min, every time you hook one. The first 5 minutes are a SIM drive-out with no fights.

## Contents

| Content | What |
| --- | --- |
| `roam_30` (default), `roam_10`, `roam_20`, `roam_45`, `roam_60` | Free Roam: N minutes from the start, the first 5 the drive-out |
| `big_game_30` | Free Roam, 30 minutes on `map_big_game.json`: the dock, then bluewater with tuna and grouper only |
| `base_60` | 52 min of fishing, mackerel and mahi, nothing above 100 %, fights <= 25 % |
| `threshold` | 4 scheduled tuna at 95 % with 360 s Trolls between (55 min) |
| `e2e_2min` | the e2e content: 15 s ride out, 20 s Troll, one scheduled mackerel per rider, Landing (<= 135 s) |

`roam_30` is the zero-input and the first-run content (`first_run_priority` 10). Rider options: `reel_pct` (the workouts' Troll target, 50-70 %) and `relaxed_band` (a 22 rpm band instead of 16).

## Playing

Every other rider who is fighting gets a slim strip under the leaderboard: the fish and the line out, their target watts and the watts they ride now. While your lure is out a "Jig it home" panel sits under the boat: the bar is the lure coming home, "Hold" the watts that count (40 % of your FTP) and "now" yours. In band at that power, "In: bites come sooner" lights up.

Pedal to drive, ease off to stop. In the menu: left / right and confirm (keyboard, gamepad); with pedal navigation on (`PlayerSlot.pedal_nav`) the menu also scans every 1.6 s, a `surge` confirms and it auto-confirms after two scan cycles. Pedaling hard from a stop drives on. Confirm while waiting reels in. Autopilot riders and bots make every choice themselves; bots play one of four strategies (vibe, small, mixed, big).

```bash
. tools/env.sh
tools/godot.sh --path .                 # the app: pick Turbo Reel
tools/godot.sh --path . -- --game=fishing --content=roam_30 --mock-trainer=erg+band --autopilot
```

## Files

| Path | What |
| --- | --- |
| `game.json` | The manifest |
| `fishing_game.gd` | `FishingGame`: content, plans, the host sim, directives, snapshots, events, toasts, results (loads the view and HUD by path) |
| `contracts/` | `FishingWorld` (the roam map, the endless map), state and rider records, species, trip and slot defs, events, intents, snapshot schema v2, `FishingConst` |
| `rules/` | `FishingRules` (the Free Roam flow and the workouts), `FishingBoat` (rigid-body boat: surge, heave, pitch, planing, tow), `FishingFight` (fight, landing, points, hookups); pure, 0.05 s steps |
| `plan/` | `FishingPlanBuilder` (the roam plan and its fight tails, workout plans), `FishingPreroll` (roam slots at the bite, workout slots), `FishingPullScheduler` |
| `autopilot/` | `FishingAutopilot`: Autopilot's and the bots' choices and strategies |
| `net/`, `results/` | Snapshots (schema v2, 38 columns); results, Strava tag and lines, XP, unlocks, progress |
| `view/`, `hud/`, `audio/` | The one-ocean view, the HUD (minimap, leaderboard, crew strips, the fight and jig panels on one set of rows, `FishingPanelRows`) and synthesized audio |
| `tools/` | `FishingArtGrids` and `fishing_write_sprites.gd`: the hand-authored art (see `assets/fishing/README.md`) |
| `content/fishing/` | `species.json`, `map.json`, `map_big_game.json`, `trips/*.json` (a roam trip may name its map with `"map"`), `cosmetics.json`, `strings.csv` |

## Testing

```bash
. tools/env.sh
tools/run_tests --only=gut --gdir=res://tests/games/fishing
(cd tests/games/fishing && node --test)
tools/godot.sh --headless --path . -s tools/check_scripts.gd
node tools/e2e/run.mjs --games=fishing
```

## Simulations

`bash tests/games/fishing/sim/run_sims.sh` runs the matrix through `tools/run_game_sim` (reports in `build/fishing/sims/`) and checks it with `check_sims.mjs --fit`:

| Scenario | Run | Asserted |
| --- | --- | --- |
| R1 | `roam_30`, 1 band-tracker, Autopilot | >= 2 fish, no bite in the drive-out, one replan and one SIM strike per bite, time-up, trip over |
| R2 | `roam_30`, 4 riders | everyone lands fish |
| R3 | `roam_30`, 1 rider + 3 bots, seeds 1-5 | every bot fishes, all four strategies appear, small and big within x2.5 |
| R4 | `roam_10`, `erg:compliance=1.0` (no band), Autopilot | the zero-input session plays through |
| R5 | `roam_30`, `--ftp=300,200 --unverified --haptics-off=1` | an unverified FTP changes no target, no strike, pull or haptic to the opted-out rider |
| R6 | `roam_30`, rider 2 stops pedaling at 900 s for 60 s | paused or AFK, no load meanwhile, fishes again |
| R7 | `big_game_30`, 2 riders + 2 bots | everyone fishes, only tuna and grouper are cast at, bite and land, no bite in the drive-out |
| W1 / W2 / W3 | `threshold` / `base_60` / `e2e_2min` | 4 tuna, 240-420 s fights / the plan's fish / one mackerel each by 135 s, after one ERG strike |
| D | `roam_10` with bots, twice | the same `deterministic_hash` |
| FIT | every FIT | `tools/fit_check` with one lap per lap phase that ran |
| ALL | every run | no plan warnings, every directive accepted, requests inside their phase's range, strikes, run pulls and the last lunge inside their sizes (pulls applied or dropped only for haptics off or an unsafe rider, every run with its pull unless opted out), course grades 0-3 % only in roam SIM phases, only allowed clamps, ERG phases <= 110 % and those over 300 s <= 105 %, snapshots <= 2 KB |

`--quick` (CI) runs W3, D and FIT.

## Audio

All sound is rendered by `tools/audio` from `assets/fishing/audio/audio.json` (`docs/AUDIO_PIPELINE.md`); `audio/fishing_audio.gd` only maps the game to the bank's parameters and cues. Each boat is one `drivetrain` machine driven with `FishingBoatView.crank_clock`, the number its crank is drawn from, so strokes and the crank cannot drift. The sound locks to the on-screen crank exactly and to the rider's feet in rate only: FTMS reports cadence, not crank angle, about once a second.

| Param | From | Moves |
| --- | --- | --- |
| `prop` | the boat's speed, 0 once the clutch is halfway to the winch | the putt's gate, the water's level and pitch |
| `load` | `p_eff_w` over 250 W | the putt's level and pitch, the crackle, the gear whistle |
| `reel` | line coming in, smoothed, 0 unless fishing and not on a run | the ratchet |
| `tension` | the rod's shown tension | the line's creak, song and pitch, the rod's groan, the winch |
| `near` | distance to your boat, 1 within 150 m, out of earshot from 700 m | another boat's level |
| `swell` | where the boat is on the ocean, -1 .. 1, about 7 and 4 s a wave at speed | the engine's and the water's level and pitch; a hull slap off each wave |
| `near_dock`, `speed` | your boat (bed params); speed reads 0 under a pause | gulls, rigging and the harbour; wind and the resting hull's knock |
| `offshore` | your boat (bed param), 0 to 600 m out, 1 from 12 km | the sea's weight moves down; buoys stay near land |
| `far_db` | a cue's rider, 0 down to -26 dB with distance | another rider's routine cues, a bite among them; a catch and a double hookup carry no such var |

Listen: `node tools/audio/preview.mjs --game=fishing` writes `build/audio_preview/fishing.mp3` (out of the harbour, flat out, cast, bite, the fight, the catch) with a solo per rpm. `node tools/audio/scorecard.mjs --game=fishing` holds the mix to its numbers; `tests/games/fishing/audio/` holds the sync, the cue map and the sound list.
