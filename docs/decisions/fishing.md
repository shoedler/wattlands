# Decisions: fishing

Short ADRs for Turbo Reel (game id `fishing`): date, decision, alternatives, reason. "Brief" is docs/games/fishing.md; "SDK n" is a section of docs/GAME_SDK.md. Where the brief and the code or the SDK disagree, the code and the SDK win.

## 2026-10-24 Free Roam fights are built at the bite: replan, then end_phase

- Decision: a Free Roam plan starts as a fixed 300 s drive-out (WARMUP SIM, grade_source game) and one open-ended Roam phase (FREE SIM game, min_s 5, max_s = play left + 5 min + 60 s). At each bite the rules build the fight from the hooked hint (FishingPreroll.roam_slot), call `ctx.directives.replan` with Fight (WORK ERG, open-ended), Landing (WORK SIM flat 30 s) and a new Roam, and `end_phase` in the same tick; the pending plan swaps in at that phase change.
- Alternatives: a pre-rolled plan as in v0.1 (the species and size the rider picks are unknown in advance); ERG blocks inside one long SIM phase (directive SIM blocks are 10-30 s, and the PlanValidator could not see the fights).
- Reason: every fight is a real ERG phase the PlanValidator checks (SDK 7.2) and the FIT records as a lap.

## 2026-10-24 No fish bite in the first 5 minutes of Free Roam

- Decision: the drive-out is a fixed phase, so no Fight can start before 300 s; a rider may stop and cast, and the bite comes once the Roam phase opens. roam_N counts N minutes from the start, the drive-out included.
- Alternatives: fights capped at 65 % during the warm-up. The validator places open-ended phases at min_s, so later fights would also land in its warm-up window and be capped long after real time passed 300 s.
- Reason: BRIEF 4.6.8 holds by construction and the 105 % accounting stays simple.

## 2026-10-24 The 105 % budget is the PlanValidator's, mirrored in the rules

- Decision: each rider keeps acc105_s, the seconds above 105 % its plan has accrued (open-ended phases at max_s, the validator's rule). A fight whose max_s would push it past 300 s caps every target at 105 %. Only the giant grouper (pull 105-110 %, max_s 300) and the oarfish's runs (108-110 %) go above 105 %, so a rider gets one such fight per session. Species with max_s over 300 s cap at 105 % (FishingPreroll._top). A slot whose base pull stays above 105 % has hold_above_105: its pull changes may stay above 105 % within its range; every other slot keeps pull changes <= 105 % and passes 105 % only in runs (<= 30 s each, <= 90 s per fight).
- Alternatives: insert a 120 s recovery after a hard fight (the user decided against mandatory recovery); refuse the second giant.
- Reason: no replan is ever refused, and the governor's own 4.6.1 limits never need to clamp a fish.

## 2026-10-24 Boat physics and the driving load

- Decision: thrust = P_eff / max(|v|, 1 m/s), drag 1.6 v|v| + 2 v, mass 400 kg: 250 W of P_eff holds 5 m/s and crosses the 9 km map in 30 min. With the prop free a linear drag of 80 N per m/s stops the boat within 15 s. The trainer load while driving is the course grade 0.5 % + 0.08 v^2, at most 3 % (inside the governor's warm-up range), sent when it moves 0.1 % and at most twice a second; 0 % while stopped, casting or waiting. Pitch: 2.5 deg per 100 % throttle plus 20 deg per m/s^2, at most 14 deg. Wake: 0.6 |v| / 7 + 0.4 x throttle.
- Alternatives: the platform SpeedModel (cycling physics, wrong feel for a boat); the trainer's own speed.
- Reason: P_eff makes the lobby's scaling mode the fairness choice; small grades keep the resistance gentle.

## 2026-10-24 Roam flow: drift, the light menu, auto-hooking bites

- Decision: under 20 % FTP-equivalent the prop disengages (DRIFT); stopped, the menu offers up to three fish from the zone (species by rarity, depth from the species, near_floor fish 3-10 m above the floor), Drive on and Turn around. Pedaling >= 80 % for 2 s from the menu drives on. Casting takes 1.5 s + depth / 60 m/s (<= 8 s); bites come at 1 / 25 s in the lure band (a quarter outside), never in the first 5 s, forced at 90 s. The hook sets itself (no strike prompt). Driving into the edge or the dock wall opens the menu.
- Alternatives: the v0.1 strike prompt (a missed strike stalls a zero-input rider).
- Reason: the spec's DRIVE -> DRIFT -> STOPPED -> CAST -> WAIT -> FIGHT loop with the fewest states.

## 2026-10-24 pedal_nav decides scan, surge and auto-confirm

- Decision: PlayerSlot.pedal_nav true: the menu scans every 1.6 s, a surge confirms and the menu auto-confirms after two scan cycles. False: left/right and confirm only; a surge is ignored. Autopilot riders and bots pick after 1 s. The v0.1 zero-input fallback (play as Autopilot until a deliberate key) is gone.
- Reason: the spec; zero input is pedal_nav or Autopilot.

## 2026-10-24 Autopilot and bots run inside the host rules

- Decision: `autopilot_intents()` returns `[]`. FishingAutopilot plays the menu for Autopilot riders and bots: one strategy per bot from ctx.rng in configure (vibe, small, mixed, big; Autopilot humans play mixed), a stop x inside the strategy's zone (falling back to a nearer zone when it is out of reach in the time left), cast by its pick rule, move on or turn around. An Autopilot rider's prop disengages only at its stop, whatever its power. Bots ride the power band the rules publish (`ctx.hud.power_band`): the strategy's effort while driving, 45 % otherwise, 130 % in the Landing's gaff window (vibe never sprints).
- Alternatives: autopilot intents from the module (the platform never calls it for Autopilot-off humans, and menu timing lives in the rules).
- Reason: deterministic sims and one place for every choice.

## 2026-10-24 Points by weight

- Decision: points = round(15 + 12 x kg^0.55) x trophy (1.5) x hookup (workouts only). A 1 kg mackerel scores 27, a 13 kg mahi 64, a 60 kg tuna 128, a 200 kg grouper 237.
- Alternatives: 20 sqrt(kg) (giants dominate); linear in kg.
- Reason: the base term pays many small fish near the dock, the exponent pays the giants far out; the bots' sims (check_sims R3) keep both strategies within a factor of 2.5.

## 2026-10-24 Workouts on the endless map, trolling

- Decision: workouts keep their pre-rolled plans (Ride out, Troll, Fight, Landing). The Troll phase drives the boat with the lure out behind it (no menu); the plan's fish bites (Base: after R_min with the hazard, forced at R_min + 240 s, refused by last call; Threshold and e2e: 4 s before the fixed Troll ends) and hooks itself. The map is FishingWorld.endless_for(seed): the zones cycle with seeded lengths, no edge. Double Hookups stay (co-op); Free Roam has none (competitive). Frenzies are gone.
- Reason: the spec (fish from the plan, nobody turns around) with the v0.1 bite rules kept.

## 2026-10-24 One snapshot row per rider (v2)

- Decision: snapshot v2 drops lanes: 31 integer columns per rider (boat, menu, lure, fish, meters, flags), the team row and the last five catches; the worst case at 4 riders stays under 1 KB. Clients restore the fish's jump from F_JUMP (FishingFishState.jumping). The view keeps its own interpolation from the `snapshot_applied` signal.
- Reason: the shared ocean; ints only, under 2 KB.

## 2026-10-24 The view and HUD load by path

- Decision: FishingGame.make_view and hud_spec load `view/fishing_view.gd` and `hud/fishing_hud.gd` with load() instead of naming their classes.
- Reason: the module, the rules and their tests parse while the view is rebuilt; the module has no compile-time dependency on presentation code.

## 2026-10-24 Strava lines per rider

- Decision: results() sets ride_tag ("Free Roam N min" or the workout's name) and each row's "ride_lines" (fish caught, biggest fish with kg, points, rank in Free Roam with 2+ riders, furthest out in km); res.ride_lines holds the host rider's. Results are never changed per peer.
- Alternatives: apply_progress replacing res.ride_lines with the local rider's (the e2e harness requires identical results on every peer).
- Reason: GameResults carries one ride_lines list but every peer uploads its own ride; the platform can read the local row's "ride_lines".

## 2026-10-23 Fight model kept from v0.1

- Decision: the tension band (preferred + species offset + run shift - 10 (1 - S), sliding <= 3 rpm/s; low edge max(65, centre - 8), high = low + 16, or 22 relaxed), strain and slack (fill 1/6 s, drain 1/12 s), tiring (in band -min(1.2, P / applied target) / T_nom, out of band +0.25 / T_nom), runs at S = 1 - k / (n + 1), replacements after a snap or thrown hook (x0.75 kg, never a trophy), the 15 s gaff sprint (max(0, P - FTP) / (0.4 FTP x 15 s) while P >= 1.2 FTP) and one 3 % last-run haptic 3-6 s into the Landing (never in the first 300 s, to an opted-out, rescued, AFK, paused or stale rider). Fight min_s = max(floor(0.8 T_nom), 30). The cadence EMA (tau 1 s) starts at the first sample.
- Reason: the fight mechanics were judged good and stay (spec).

## 2026-10-23 Every published band keeps 65 rpm and its width

- Decision: every band (lure, tension) has its low edge at max(65, centre - half) and its high edge low + width; the width is rounded on its own so a published band keeps it.
- Reason: BRIEF 4.6.3: never coach a rider toward the 45 rpm rescue trigger, whatever the preferred cadence (30-160 rpm).

## 2026-10-23 Pull scheduler models the governor channel

- Decision: FishingPullState tracks the ERG channel as the governor holds it (target, expiry back to the base pull). Pull changes every 8-16 s ramp in >= 6 steps 0.5 s apart, no step adding more than 12.5 W (25 W/s); every directive is >= 0.5 s after the previous one. One run at a time (jumps also 90 s apart); a run above 105 % reserves its whole length. While staggered nothing is sent and queued ramps drop; the pull clock stops from a run's start to its end and from a stagger's start to 10 s after its end. The rules forward every stagger edge whatever the action.
- Reason: BRIEF 4.5 (2 writes/s) and SDK 8 expiry semantics; a stagger outliving its fight must not mute the next one.

## 2026-10-23 Staggers

- Decision: a stagger is on while rescue (on_rescue or telemetry), AFK (on_afk, telemetry, or stale telemetry: age > 3 s or disconnected) or the platform's pause is on. Meters, S and the band freeze, the fish swims out at 1 m/s, no bites, runs that come due are skipped, play resumes 10 s after the cause ends. A paused or AFK boat drifts.
- Reason: SDK 14 (a stagger, never a wipe); the spec (a paused boat drifts).

## 2026-10-23 e2e mackerel band offset +3

- Decision: e2e_2min's scheduled mackerel uses band_offset 3.
- Reason: the e2e harness and conformance ride a constant ~90 rpm; with +3 the band runs from [85, 101] at S = 1 to [75, 91] at S = 0, so that rider stays in band and lands the fish in T_nom.

## 2026-10-23 Event toasts: one routing rule

- Decision: team-wide event toasts (landed or trophy, double hookup, time up) go out from the host with peer 0; a rider's own (hookup, snap, thrown, replacement) are raised only on that rider's peer (the host with ctx.local_peer, a client in apply_event).
- Reason: SDK 10.2 routing with no duplicates.

## 2026-10-23 Summary intent, progress and catch-log dates

- Decision: configure sends the local rider's summary (XP, species records, equipped look as 1-based per-kind cosmetics indexes, 0 = default) on every peer; the host applies it, exempt from the 5-per-second intent limit. Results rows carry catches and records so every peer writes its own progress (xp, unlocks, equipped, records, trophies, catch_log, sessions). The catch-log date is the UTC day of the session id's nonce, never a clock.
- Reason: SDK 15; determinism.

## 2026-10-23 Allowed clamps in the sims

- Decision: applied records and trace rows may show only slew, floor, unverified, rescue, coasting, haptic_intensity and warmup; switch_ramp, paused, the SIM grade bounds and haptic_pull (a surge's pull, exempt from the 105 % long-phase cap) are noted. ceiling, long_phase, limit_105 and limit_120 fail by name.
- Reason: the plans must never need the governor's caps; rule names from wl.gd.

## 2026-10-27 The boat is a rigid body on the water

- Decision: FishingBoat simulates surge, heave and pitch with forces (turbo thrust 150 x P_eff / (u + 6 m/s), hull drag tuned to keep 15 m/s x (P_eff / 250 W)^0.6 in displacement, a displacement hump, line tension) and force-driven spring-dampers, plus a planing latch (on at 11.9 m/s, about 70 % FTP-equivalent; off under 11.3 m/s) that cuts drag for a 7 % faster cruise. The prop depth is part of the state and never above 0.2 m.
- Alternatives: keep the scripted trim spring with kicks; a pose table by speed.
- Reason: the owner asked for a boat that reacts to pedalling exactly; poses, wake and tow follow from one model the view reads through the snapshot.

## 2026-10-27 Big-fish surges as an ERG haptic pull

- Decision: a run or jump by a fish of 30 kg or more requests haptic_pull +50 % FTP for 2 s (haptics on, not in the first 300 s or a stagger, one per 15 s) and shows F_SURGE for 2 s either way. The governor applies it: the sims and the e2e check want every surge pull applied (at most 3 s and +50 % FTP) or dropped only for haptics off, warm-up, the haptic cooldown or an unsafe rider, and at least one applied across the matrix.
- Alternatives: a SIM haptic grade (not available in an ERG phase); a target change (would be a ride target, not a feel).
- Reason: owner-approved BRIEF 4.6.6 amendment; the governor bounds and spaces it.

## 2026-11-08 The jig: the wait gets something to do, in SIM

- Decision: while a Free Roam lure waits at depth it is retrieved to the boat over JIG_HOME_S (40 s, `lure_dx` animated linearly from the cast hint's dx to 0) and recast to the same spot at the boat (a CAST, then WAIT again, cast event included). `wait_t` keeps counting across a recast, so the 90 s forced bite stands. The hazard is 1 / 10 s (JIG_BITE_MEAN_S) while the jig is on (EMA cadence in the lure band and power at 40 % of the rider's own FTP or more), else the old 1 / 25 s in band and a quarter of that outside it. Nothing goes to the trainer: no ERG, no replan, no new directive until the bite. Bots rest at 45 % FTP, so their wait is a jig.
- Alternatives: retrieve only while jigging (a rider who stops pedaling would see the lure stall); an ERG load for the jig (the wait is a free phase, and ERG there would need a plan change); a toast to say "pedal harder".
- Reason: the owner and a friend found the wait empty. The owner's spec is a mean wait of about 15 s while jigging, counted as a rider feels it, so with the 5 s minimum at depth the hazard is 1 / 10 s: 5 s plus an exponential of 10 s is 15 s on average, against about 30 s without the jig (5 s plus 25 s), so the jig is a clear reward without turning the wait into an effort block (BRIEF 4.6 is untouched). The 40 % threshold is a share of the rider's FTP, so it is fair across riders.

## 2026-11-08 Crew strips and the target column

- Decision: one strip per other rider with a fish on (the board's order, at most three) under the leaderboard, as wide as it, drawn by `FishingCrewStrips` from `FishingHudModel.crew()`. The snapshot gets R_TARGET_W (column 37, so R_COLUMNS is 38; schema v2 stays, the change is additive: both ends of a room run the same release) carrying `applied_target_w`. The worst-case four-rider snapshot is 941 bytes with the column, well under 2048.
- Alternatives: a text line in the board's rows (no room for a bar); carrying the target as a share of FTP (the strip shows watts, and the rider's own FTP is the same on every peer, but a W column is simpler and cannot drift from the host's applied value).
- Reason: seeing a friend's fight is half the fun of a room; "Target" and "now" use the fight panel's own 5 % NOW_BAND so the strip and the panel agree.

## 2026-11-08 Shared panel rows, and the HudLayer stacks controls of one rect

- Decision: the fight panel's metrics and rows (right-aligned text, the label row over the big numbers, the cadence row) moved into `FishingPanelRows`, and the panel placement into `FishingBoatPanel`, which the fight panel and the new jig panel share. The jig panel's rect is the view less 4 rows, not the fight panel's: the HudLayer stacks controls with an identical rect in one VBox and halves their heights. The panels read the cadence band from the published band (`pub_lo`, `pub_hi`), which every peer has, instead of the host-only fight band: a joined rider's fight panel had no band drawn before.
- Reason: one drawing for the same rows keeps the boxes in step; the band fix is a real bug found while reading the code.

## 2026-11-08 The big game trip: one new zone and a trip `map` field

- Decision: `FishingWorld.ZONES` gets "bluewater" last (so no index moves), with its depth, colour, landmark, terrace and prop entries. Tuna and grouper list it beside their own zones, and no other species does. The trip gets an optional `map` field (a plain lower-case `*.json` name; missing means map.json; an invalid name is a trip error and an unknown file is a load error naming it). `content/fishing/map_big_game.json` is the dock then the biome, 9 km, 180 m deep at the end. Bots' strategy zone lists name bluewater last: on the roam map it does not exist and is skipped. The ride tag of a trip on its own map is the trip's label.
- Alternatives: a new species mix per zone in the trip file (species.json stays the one source for what lives where); reusing the shelf and deep zones on a shorter map (the owner asked for one mixed biome where tuna and grouper both bite directly).
- Reason: Free Roam on the open ocean means a 9 minute ride before the first tuna and a 13 minute one before a grouper; the big game trip puts both at the harbour mouth. The card is the Free Roam card until the card art is redrawn.

## 2026-11-08 The jig's mean wait is 15 s, counted as a rider feels it

- Decision: JIG_BITE_MEAN_S is 10: with the 5 s minimum at depth the whole wait averages 15 s while the jig is on (a test measures it over 60 seeds: 12.5-17.5 s; without the jig 24-36 s). The forced bite stays at 90 s with no other cap. The jig is never on without an FTP (FTP 0 or missing), in the rules and in the panel.
- Alternatives: keep 1 / 15 s (a 20 s wait, the first reading of the owner's "15 s").
- Reason: the owner's number is the wait a rider feels, not the hazard's mean. The sim matrix moved little: R1 7 fish (470 points before the jig change, 447 now), R2 8/7/7/8 fish, R3 median points small 359, vibe 400, mixed 472, big 683 (small 316, vibe 340 at 1 / 25 s), so the small : big ratio fell from 2.17 to 1.90.

## 2026-11-08 The recast has its own quiet cue, and the jig panel says why it is off

- Decision: the recast is the `cast` event with `rc: 1` (an optional extra, not a declared int field, so a first cast and old streams are unchanged) and plays the `recast` cue: the cast whip (a little higher) and the plop 12 dB under the cast's level, no clunk. The state-edge path does the same for WAIT to CAST. In the panel the "now" number is in the accent whenever the jig is off for a reason the rider can fix (under the hold, or out of the band), and "In: bites come sooner" stays bright only while the jig is on (ready and the bites open: not in the drive-out).
- Reason: a full cast sound every 40 s of waiting would wear; being "on" should be readable at a glance without new words.

## 2026-11-08 Crew strips: slot order, short species names, the mockup's colours

- Decision: strips follow slot order (they never swap when the leaderboard re-ranks mid-fight), use `FISHING_SPECIES_<ID>_SHORT` names ("Grouper", "Tuna": the full names were cut to "Giant group..."; the ellipsis stays as the last fallback), sit 2 art px in from the board's edges, 5 art px under it, with the distance dim, "Target" and "now" dim labels around a bright target and a dim or accent now.
- Reason: the art critic's list.

## 2026-11-08 Bluewater is open deep water; the map's end is one wall

- Decision: the big game map's floor lies at 150-300 m (the dark band) with rocks, ledges and basalt and almost no kelp; plants (kelp, grass) are not drawn under a fish on a line (`FishingScenery.fish_x`); the grouper's tail joins the body through a short stalk instead of a detached disc. The edge: the water bands and the floor run on to the wall (a lit foam strip standing the full height), the floor runs 8 m past `length_m` to reach it, and everything past the wall is one flat field of sky. This is shared code: the open sea map's edge had the same short bands, a haze gap and a stepped pool, and is fixed too.
- Reason: the art critic's list.

## 2026-11-08 Duty cycle of the big game trip, and what the minimum-wait knob did

- Decision: trips get an optional `bite_min_s` (5..60, content only, default 5). big_game_30 keeps the default. In R7 (seed 5, 2 humans on erg+band, 2 bots) the human riders spent 87-89 % of the ride at or above 90 % FTP, which is above 80 %, but 29-44 % of that is the sim rider's SIM riding at exactly 90 % FTP (180 W of 200); the fights at or above 90 % are 45-56 % of the ride (roam_30's R2: 11-15 %), the fights 47-61 %. Raising the minimum wait to 20, 40 and 60 s moved the fights at or above 90 % (rider 1 / rider 2) from 55/56 % at 5 s to 45/56, 45/49 and 45/50 %, and the share at or above 90 % overall not at all (87-89 %) and 60 s gives a 70 s wait against the owner's 15 s, so it is not set.
- Reason: no value of the knob that keeps the jig's 15 s brings that figure under 80 %; the lead decides whether the trip is too hard.
- **2026-11-08 (v1.1.0): The big game trip is a hard ride, and says so.** Decision: big_game_30 keeps the 5 s minimum wait and the jig's 15 s mean; its card says it is a hard ride where you fight more than you wait. Measured on R7 (seed 5): the sim riders spend about 55 % of the ride in fights at or above 90 % FTP (roam_30: 11-15 %); every fight stays inside the governor's 105 %/120 % budgets and long-phase cap. *Alternatives:* a longer minimum wait on this trip (`bite_min_s` 20-60 s barely moved the fight share and broke the 15 s jig the owner asked for); fewer groupers (the trip exists for them). *Reason:* the owner asked for a big-game trip; the card lets a rider choose it knowing what it is.

## 2026-12-12 The fish hits hard: a strike at every bite, a run as one step with a pull

- Decision: with the platform's governor limits gone (50 W floor, the trainer's maximum, panic and safe exit stay), Fishing makes the bite and the run abrupt, through `ctx.directives` only. A fish's size is clamp(sqrt(kg / 200), 0.15, 1). The strike goes out on the bite tick in the waiting phase's own mode: in a Free Roam wait (SIM) a haptic grade of 6-14 % for 1-1.5 s; in a workout's Troll (ERG) a haptic pull of 60-120 % FTP for 1.5-2 s. The waiting phase ends only once the strike is over, so the fight's ERG follows the hit instead of resetting it (every channel resets on a phase change). A run or a jump is one ERG step straight to its peak for the whole run, and the same request carries a haptic pull of 20-50 % FTP by size, so the load and the surge come on together and drop together when the request expires. The rod's surge cue (`F_SURGE`, 2 s) now marks every run and jump. The Landing's last lunge grows from 3 % to 7 % by size. The rider's haptic strength scales all of it; opted-out, AFK and paused riders get none of the haptics, and a run still steps to its peak for them. Mackerel (1 kg): strike 6 % / 1 s or +60 % / 1.5 s. Tuna (60 kg): strike 9.7 % / 1.25 s, run pull 34 %, last lunge 4.9 %. Size 1 (200 kg and up): strike 14 % / 1.5 s or +120 % / 2 s, run pull 50 %, last lunge 7 %.
- Removed (they only existed for the old governor caps): the 105 % budgets (30 s per run, 90 s per fight, 300 s per plan, the second giant capped at 105 %), the 25 W/s ramp stretch, the surge (+50 % for 2 s, 30 kg and up, 15 s apart), the 300 s hold on landing haptics and the whole rescue path (the rescue flag, `on_rescue`, the snapshot bit, which stays unused).
- Kept as the game's own design, with comments saying so: no ERG target above 110 % (the haptics ride on top); a fight that may run past 300 s stays at or below 105 % (a long fight is a grind; the swordfish and the marlin, the only fights that long, top out near 105 % by their own pulls anyway); course grades of at most 3 % (water stays light, so the strike stands out); the 5 minute SIM drive-out with no fish; ride-out targets at most 65 %; runs of at most 30 s; the six-step glide between background pulls, 0.5 s apart (only strikes and runs come at once); the cadence band floor of 65 rpm; the fight's 30 s minimum (the ERG/SIM switch spacing).
- Alternatives: a strike as an ERG pull in Free Roam too (the governor drops a pull outside ERG, and switching the wait to ERG first would lose the bite's surprise); ending the wait on the bite tick (the phase change would reset the strike before it lands); a run as a ramp plus a separate 2 s pull (the owner asked for a surge that comes on and lets go at once, and two requests at once replace each other).
- Reason: the owner asked for much more abrupt feedback, above all at the bite and on a run while reeling. A strike is a short knock and a run a weight that stays, so a rider can tell them apart by feel.
