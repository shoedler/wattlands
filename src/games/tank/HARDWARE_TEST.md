# Torque Company: real-trainer checklist

The game's own checklist for a real KICKR CORE (BRIEF 4.7). `docs/HARDWARE_TEST_PLAN.md` holds the firmware notes, the panic and stop advice, the log format and the platform checks (probe, connect, SIM flat, ERG, the floor and trainer maximum, coasting, panic and the mode-switch step), and links here. Nothing here ran during the build: every automated run used MockTrainer with the hardware lock set. Work through the platform plan first and stop at the first failed safety check.

Sections 1 to 14 check what the simulations already assert (`tests/games/tank/sim/`) against a real trainer. Section 15 lists what a simulation cannot judge at all.

Tank reaches the trainer only through `ctx.directives`, so everything below is the governor acting on Tank's plans and directives. What Tank asks for, by seat (% FTP; grades before your difficulty setting):

| Seat | Hangar and roll-out (warm-up) | Advance | Holding action | Boss | Roam |
| --- | --- | --- | --- | --- | --- |
| Drive | SIM flat in the hangar, SIM terrain 0 to +2% on the roll-out | SIM terrain -3 to +6% (2 Hz) | SIM flat (dig) | SIM flat | SIM valley grade -3 to +5% |
| Gun | ERG 50 ramping to 59 (hangar), 59 to 65 (roll-out) | ERG 55 to 100 (the bank) | same | same | ERG 55 to 85 |
| Loader | SIM flat, boiler 3% x pressure in 4 notches | SIM flat, boiler 0, 2, 4, 6% by pressure, 0 at each stow | same | same | same |
| Lights | ERG 50 ramping to 59, then 59 to 65 | ERG 65 to 80 (the searchlight load) | same | same | same |
| Secondaries | SIM flat | SIM flat | SIM flat | SIM flat | SIM flat |
| Repairs | ERG 50 ramping to 59, then 59 to 65 | ERG 55 to 70 (the repair load) | same | same | same |

Checkpoints are ERG 50% for everybody; the platform appends a 180 s cool-down at 50% (Tank sends nothing in it). Hits are jolts sized by what hit the tank, felt by every rider past the first 300 s of a WORK phase (section 9): on a SIM seat as grade on top of yours, on an ERG seat as a pull on top of your target. Never in the warm-up, a checkpoint or the cool-down. Sprints ("Surge to evade", "Surge to overpressure") send nothing: they are your own effort in the phase's SIM. **The difficulty option changes none of this** (section 10).

## 0. Setup

- [ ] Drop the locks only by hand, as the platform plan says. From source, PowerShell: `tools/godot.ps1 --allow-hw --timeout=14400 --path .`; Git Bash: `tools/godot.sh --allow-hw --timeout=14400 --path .` (without `--timeout` the wrappers stop a run after 20 minutes). `--allow-network` only for the Strava step. An exported build never sets the locks. Never pass these flags from an automated run.
- [ ] KICKR CORE, current firmware (before 1.5.5 it could spike on mode switches). Close Zwift and the Wahoo app. Know how to stop: hold Backspace for 1 s (panic), or stop pedaling.
- [ ] Set your FTP in the profile, and note whether it is verified (a test result). Verified or not, the targets are the same.
- [ ] Sessions: `ashfall_road` 30 to 41 minutes, `ambush_15` 13 to 17 minutes, `drill` under 6 minutes with its cool-down. To ride every seat with one trainer, fill the crew with bots in the lobby or join clients on `--mock-trainer=erg`, then move seats yourself with < > and OK.
- [ ] Targets at an example FTP of 250 W (scale to yours):

| What | % FTP | Watts at 250 |
| --- | --- | --- | --- |
| Checkpoint ERG | 50 | 125 |
| Gun, Lights, Repairs warm-up ramp (hangar, then roll-out) | 50 to 65 | 125 to 162 |
| Gun fight, bank full | 55 | 138 |
| Gun fight, bank empty | 100 | 250 |
| Gun roam, bank empty (the roam's cap) | 85 | 212 |
| Lights fight, nothing in range | 65 | 162 |
| Lights fight, always a target in range | 80 | 200 |
| Repairs, hull full | 55 | 138 |
| Repairs, hull always below its maximum | 70 | 175 |
| Evade sprint (the sprint rule) | 120 or more | 300 |
| Floor (never below) | 50 W | 50 |

- [ ] SIM grades are stacked by the governor: (terrain or boiler) x difficulty setting (default 50%) + gear offset, clamped to your grade range (default -5 to +10%), plus a jolt's haptic (x your haptic intensity, default 70%, for its length). Only the trainer's own grade range limits the total. An ERG seat's jolt is a pull: % FTP x your intensity on top of the target. Note your settings before you start.
- [ ] Use the log template of the platform plan per step, plus this running log for a full ride (one line per segment start, per seat move, per switch and per event worth noting):

```text
t (mm:ss) | segment | seat | trainer mode | target W or grade % | power W | cadence | note
```

## 1. Hangar and roll-out: the first 300 s

The hangar is 180 s, the roll-out the 120 s after it. The ramp is one: 50% at the start, 59% at the end of the hangar, 65% at the end of the roll-out.

| # | Step | Expected | Result |
| --- | --- | --- | --- |
| 1 | Start Ashfall Road on Drive and pedal from 0:00 | SIM flat from the first second (the hull is on its stand): no road grade, the trainer feels like the flat. Never above +3% total in the first 300 s, never below -2%. No haptic. The tracks turn on screen and the tank does not move | |
| 2 | Sprint at 130% FTP in the hangar | Nothing happens on the trainer, no "Surge to evade" prompt: evade and Overpressure are off in WARMUP phases and the first 300 s | |
| 3 | Repeat on the Gun, the Lights and Repairs | ERG 50% rising smoothly (125 to 148 W at FTP 250 by 3:00 and on to 162 W at 5:00), never above 65%. No pattern, no haptic. No step, no dip at the hangar's end | |
| 4 | Repeat on the Loader | SIM flat. The boiler grade steps up with pressure in notches of 0.75% to +3% (before your setting) and never above it, even if you sprint; it drops to 0 at once at a stow and stays 0 with the rack full. Pedal a little under 90% FTP: the shell still creeps on, slowly | |
| 5 | Repeat on the Secondaries | SIM flat, no pattern | |
| 6 | Move seat in the hangar, ERG to SIM and back, 30 s or more apart | Ramped switches, each within the game's warm-up numbers: grade never above +3%, ERG never above 65% | |
| 6a | The last 10 s of the hangar on Drive | The ceiling bars go dark, red beacons turn, a soft klaxon sounds three times, the hull comes down and the door opens. The trainer does nothing different: still SIM flat, no jolt when the hull lands | |
| 6b | The roll-out on Drive (2:00) | SIM, the terrain's 0 to +2% (before your setting), smooth from the hangar's flat, the tank rolls out the whole time and never halts | |

## 2. Drive and the terrain

| # | Step | Expected | Result |
| --- | --- | --- | --- |
| 7 | Stage 1 Advance (5:00) on Drive | SIM. The resistance follows the road under the tank x your setting, updated about twice a second, smooth, no surge at the phase start. Speed is the SIM speed model | |
| 8 | Stage 2 and 3 Advances (down to -3%, up to +6%) | Same, within your grade range | |
| 9 | The Advance's objective (the halt line) or `max_s` 300 s | The tank holds ("Regroup") until `min_s` 90 s. A phase that runs to `max_s` is an overrun: the tank is towed to the line, score drops, the trainer does nothing unusual | |
| 10 | Holding action on Drive | SIM flat, no ERG block. In band (76-105% FTP) the berm grows; your power band shows | |
| 11 | Holding action -> Checkpoint | ERG 50% through the platform's ramp, no spike | |

## 3. Gun: the bank is the ERG target

| # | Step | Expected | Result |
| --- | --- | --- | --- |
| 12 | Advance on the Gun, no enemy in range | ERG at 55% (138 W at 250) while the bank is full | |
| 13 | An enemy comes in range, the bank drains | The target climbs with the drain: 55 + 45 x (1 - bank/100) %, never outside 55 to 100%. Each update of at most 10 points arrives as three sub-steps 1 s apart, so the rise is at most 3.3% FTP per second (8.3 W/s at 250). Decreases are immediate. Log the target every 5 s through one fight | |
| 14 | Lay on a far target at 2000 m or more: elevation costs the bank | A step of at most 10 points, not a jump | |
| 15 | Boss (phase `max_s` 360 s, over 300 s) | Targets stay at or under 100% | |
| 16 | After the fight | The target is back at or below 65% within 120 s (the next phase, a checkpoint, is 50%) | |
| 17 | Your own power | In band needs power at 95% of the applied target and cadence 60: the room lamp lights and the bank charges | |

## 4. Loader: the boiler grade

| # | Step | Expected | Result |
| --- | --- | --- | --- |
| 18 | Advance on the Loader, ride 90% FTP with the rack not full | SIM flat, then the boiler in notches: 2% at a quarter of a shell, 4% at half, 6% at three quarters (before your setting: +1, +2, +3% at the default 50%). Each notch should land as one distinct step in your legs, not a slope; a rise never comes sooner than a second after the last. One shell about every 7 s at 250 W, so a notch about every 1.75 s | |
| 18a | Advance on the Loader, ride 70% FTP (under the band) with the rack not full | The shell still builds, about five times slower than in band (a fifth of your power); the room lamp stays off and the glow, score and band read out of band. The boiler grade follows the pressure as before | |
| 19 | A shell stows | The grade lets go at once, in the same moment as the stow sound, even if the last notch came a moment before; with the rack full the grade is 0 and the cadence band 50-120. Say whether the release reads as the steam venting | |
| 20 | Surge in the 5 s "Surge to overpressure" window after a stow (past 5:00, SIM WORK) | Sprinting builds the shell 100 to 150%; the grade holds; a double-damage shell stows at 150% | |
| 21 | Checkpoints | The trainer is in ERG 50% with no boiler grade | |

## 5. Lights

| # | Step | Expected | Result |
| --- | --- | --- | --- |
| 22 | Advance on the Lights, nothing in range | ERG 65% (162 W at 250) | |
| 23 | Enemies in the gun's range | The load lifts the target: 65 + 15 x duty %, never outside 65 to 80%, on the bank's schedule (at most 3.3% FTP per second). Log it every 5 s through one fight | |
| 24 | The fight ends | Back at or below 68% within 60 s; the next checkpoint is 50% at once | |
| 25 | In band against out of band | Lit: the searchlights burn and fade over 0.4 s with a 2 s hold; dark: the rooms fall to backup lighting. The trainer does not react to either | |

## 6. Secondaries and near threats

| # | Step | Expected | Result |
| --- | --- | --- | --- |
| 26 | A recon car or a tankette bursts from the bushes (crews of 2 or more) | "Ambush: Secondaries". Nothing changes on any trainer | |
| 27 | Move to the Secondaries | SIM flat. The bow guns fire 6 rounds per pedal revolution (the dial reads 6 x your cadence: 540/min at 90 rpm), a fast rattle that follows your legs. It reads as a machine gun: the muzzles flicker, they do not strobe, and the rattle is not ear-piercing. In band (76-105% FTP) they slew faster and hit more. Once they are on it at 90 rpm, a recon car falls in about 7 s, a tankette or a barricade in about 4 s. Say whether that feels like a weapon worth the seat. With no target the crank clacks twice a revolution, no casings, and it should not read as a typewriter over a long stay. On another seat, a mate's burst is a few rounds over a faint rattle, and your other mates' machines keep going | |
| 28 | Leave the threat alone | It flees; "It got away"; no score penalty, no effort change | |
| 29 | Its rounds hit the hull | Chip damage, and on a SIM seat a graze (step 39): a short small tap. On an ERG seat nothing | |

## 7. Repairs

| # | Step | Expected | Result |
| --- | --- | --- | --- |
| 30 | Advance on Repairs, hull full | ERG 55% (138 W at 250). Nothing is rebuilt; the hammer turns on your cadence | |
| 31 | Hull below its maximum, stay in band | The target rises to 55 + 15 x duty %, never outside 55 to 70%, at most 3.3% FTP per second. The hull rises, the card shows the rate. The hammer strikes once per revolution | |
| 32 | The hull reaches its maximum | The rate stops; within about 10 s the duty falls and the target eases back to 55%, decreases immediate | |
| 33 | On Repairs, let your cadence sag under 60 rpm for 10 s | The target stays as planned (there is no rescue); the plan continues. Note what the repair and the seat show | |
| 34 | Move from Drive to Repairs 5 s after a sprint | ERG entered at or below the planned target or the floor, never at your sprint power, then the target in the next write | |

## 8. Seat moves and switches

| # | Step | Expected | Result |
| --- | --- | --- | --- |
| 35 | Pick a seat by hand (< > on every seat, OK sits, back closes) in a fight and right after a stage change | The seat is yours at once. Same mode: the new target or grade within a second. ERG <-> SIM: at once if your last switch is 30 s old, else "ERG in N s" counts down and it switches then, or "ERG at stage end". Never a spike | |
| 36 | Move Gun -> Loader -> Gun within 10 s | "SIM in N s" shows, then disappears: no switch at all, the bank pattern carries on | |
| 37 | Every SIM -> ERG entry | Grade 0, then ERG at min(your 3 s power, the planned target), then the target itself | |
| 38 | Every ERG -> SIM entry | ERG target set to min(applied, your 3 s power), then SIM at grade 0, then the stacked grade: no jolt. Log every switch of a full ride: each 30 s or more from the next | |

## 9. Jolts

A hit comes on at once and lets go at once, sized by what hit the tank (the damage before the difficulty). At the default haptic intensity (70%) a SIM seat feels 0.7 x the grade below and an ERG seat 0.7 x the pull. The trainer is written at most twice a second, so a jolt may start up to half a second after the hit's flash and sound. Log the grade or target around every hit you feel.

| Kind | What hits | SIM seat | ERG seat |
| --- | --- | --- | --- |
| Graze | Recon cars, tankettes, light tanks, the Behemoth's secondaries | +3% for 0.5 s | nothing |
| Hit | Medium tanks | +6% for 0.5 s | +25% FTP for 1 s |
| Heavy hit | Heavy tanks, destroyers, a light tank's flank shot | +9% for 1 s | +40% FTP for 1.5 s |
| Boss hit | The Behemoth's main gun | +12% for 1.5 s | +60% FTP for 2 s |

| # | Step | Expected | Result |
| --- | --- | --- | --- |
| 39 | On Drive in a Stage 1 Advance (past 5:00), take a hit from each kind you meet | Each is a sudden kick at once, held for its length and dropped at once, never a ramp. The four kinds feel clearly different: a graze is a tap, a hit a thump, a heavy hit a shove, the boss hit a wall. Say whether you can tell them apart without looking, and whether any feels too long or too weak | |
| 39a | The same on the Loader and the Secondaries | The same jolts, on top of the boiler grade or the flat | |
| 39b | The same on the Gun, the Lights and Repairs | No jolt for a graze. A hit, a heavy hit and the boss hit pull the target up at once by the table's % FTP x intensity (at FTP 250 and 70%: +44, +70, +105 W) and let it go at once. The trainer's own ERG loop takes a moment to bite, so say whether the pull reads as a hit or as mush. The room lamp stays lit through a pull | |
| 40 | A Behemoth main-gun hit | Every rider feels it at once, the biggest jolt of the ride (the boss fight is SIM flat on Drive, so +8.4% at 70%) | |
| 41 | An evaded shot | Nothing is felt: the shot missed | |
| 42 | Hits in quick succession (a holding action with several guns) | After a jolt ends, nothing as strong or weaker comes for 1 s, so each one lets go before the next; a stronger hit cuts in at once. Say whether a busy fight reads as separate blows or a buzz | |
| 43 | Hits in the hangar or the roll-out, in the first 300 s, in a checkpoint, in the cool-down, under a tow, or during a breakdown | Nothing is felt, ever | |
| 44 | Turn haptics off in the lobby and take hits on a SIM and an ERG seat | Nothing is felt on either | |
| 45 | Set haptic intensity to 100%, then 30%, and take the same kind of hit | The jolt scales with it: 1.0 x and 0.3 x the table | |
| 45a | The worst stacks at intensity 100%: Drive on Stage 3's +6% terrain with a heavy hit, and the Loader at 6% boiler with a boss hit | About +12% for 1 s (3% terrain at the default difficulty + 9%) and +15% for 1.5 s (3% + 12%), inside your trainer's own grade range. Say whether that is a jolt you want in a ride or too much | |

## 10. Difficulty changes no effort number

Ride the same seat and content on Easy and on Hard, and log both. Enemy HP, damage, accuracy, counts, telegraph length and the repair rate change; nothing else may.

| # | Step | Expected | Result |
| --- | --- | --- | --- |
| 46 | Each ride's running log, phase by phase | The same phases, modes, planned targets and ranges. The HUD's difficulty tag differs | |
| 47 | The Gun in a long fight on Hard | The target may sit higher because the fight lasts longer, always inside [55, 100], with the same sub-steps | |
| 48 | The same hit on each difficulty | The same jolt: it reads the shell's damage before the difficulty | |

## 11. Tank lost

On Normal or Hard take the hull to 0: ride the Gun out of band, or leave the crew short. Easy breaks down instead, and you cannot lose.

| # | Step | Expected | Result |
| --- | --- | --- | --- |
| 49 | The hull reaches 0 in a WORK phase with nobody AFK | TANK LOST, the countdown, KEEP RIDING. **The trainer does nothing unusual**: same phase, same clock, no switch, no new FIT lap. Log the target or grade 5 s before and 5 s after | |
| 50 | On Drive during the tow | The grade goes flat, no jolt | |
| 51 | On the Gun, the Lights or Repairs during the tow | The ERG target stays inside the phase's range. No spike | |
| 52 | The stage restarts | The tank is back at the stage's start, the enemies return, the terrain's first point is 0 to 1%. The ride timer never stopped | |
| 53 | Stay in the restarted stage until `max_s` | The platform cuts it there as for any overrun; the next phase starts on plan | |
| 54 | Stop pedaling until you go AFK while the hull is low | The hull stops at 1 HP: no TANK LOST while any rider is AFK or dropped. The same at the end of a won stage and in a checkpoint | |
| 55 | Easy: hull at 0 | Breakdown: no movement or fire, damage ignored, the crew's power pays for the repair, then it runs on. No effort change | |

## 12. Ambush, 15 minutes

| # | Step | Expected | Result |
| --- | --- | --- | --- |
| 56 | Start `ambush_15` with the difficulty on "Mission default" | Hard's tag, the hull at 90. The full 300 s warm-up runs under section 1's limits before any fight | |
| 57 | Ride it through | Advance, holding action, checkpoint, Behemoth, cool-down; ERG <-> SIM switches 30 s or more apart; 15 minutes nominal, under 17 at worst | |
| 58 | `node tools/fit_check/check.mjs <file> --expect-laps=6` | Clean FIT with 6 laps | |
| 59 | How it feels on Hard | A good workout even after losing the tank once or twice. Note the RPE and how many stages were skipped | |

## 13. Bots

Ride alone with three bots.

| # | Step | Expected | Result |
| --- | --- | --- | --- |
| 60 | Ride one seat for 10 minutes and watch your log | Your target or grade changes only by your plan and your own moves. A bot's move never changes your effort | |
| 61 | Move to a seat a bot holds | The move lands at once and the bot leaves for another seat; your trainer follows as in step 35 | |
| 62 | On the Gun with the rack low; then with the hull low | A bot goes to the Loader; a bot goes to Repairs | |
| 63 | Stop pedaling on the Gun for 20 s in a WORK phase, then pedal | A bot swaps onto the Gun 10 s after you go on reserve; you land back on the Gun when you return. No split, no replan, your plan untouched | |

## 14. AFK, cool-down, FIT, free roam

| # | Step | Expected | Result |
| --- | --- | --- | --- |
| 66 | Stop pedaling in a crew game | At 10 s the pause symbol (your ride timer stops, the game runs on), AFK, and the seat runs on reserve (as if 60 W, never in band). All riders stopped: the host pauses for everyone, and it resumes when one rider pedals 1 s at 30 rpm or more | |
| 67 | Stop pedaling solo in the hangar | The session pauses at 10 s; 1 s at 30 rpm or more resumes it | |
| 68 | A Gun rider AFK in a fight for 60 s, then back | Log the target when you start again and every 2 s for 20 s: the seat leaves reserve at once, no mode switch | |
| 69 | **A client's network drops mid-fight for 30 s and rejoins, trainer still connected, on the Gun** | AFK at once, seat on reserve, plan continues; on reconnect the client resumes from the latest snapshot. Log the target before the drop, after the reconnect and every second for 10 s. It can have moved 20 to 40 points, and the new target applies at once; note how that step feels. A mode switch or a target above 100% is a failed safety check | |
| 70 | Panic (Backspace 1 s) in an ERG fight and a SIM Advance | ERG off or grade 0 and wind 0 at once; the trainer stays safe until you resume | |
| 71 | Cool-down (180 s) | ERG 50%; the view stays and the tank rolls on; Tank sends no directive; no score | |
| 72 | `node tools/fit_check/check.mjs <file> --expect-laps=12` (`drill` 4, free roam 3) | Clean FIT: one lap per segment, laps adding up to the session, the cool-down last | |
| 73 | Upload to Strava (with `--allow-network`) | A Virtual Ride with power, cadence and a lap per segment | |
| 74 | Free roam, drive-out (0:00-5:00) | The depot's targets and limits; the tank drives along the valley; no enemy appears | |
| 75 | 5:00, the roam phase | One FIT lap boundary, no ERG <-> SIM switch here | |
| 76 | A long roam phase on the Gun | The target rises as the bank drains and never above **85%**, for the whole phase; log it every 30 s | |
| 77 | Drive in the roam | -3 to +5% before your setting at 2 Hz, the sign flipping after a turn | |
| 78 | A road's end, or turn by hand (ability 1, or OK on Drive) | The tank stops; a turn is an 8 s stop behind dust; a second within 30 s is refused; the field clears; nothing ever comes from behind | |
| 79 | Time up with an enemy in reach | "Time up: finish the fight"; OVERTIME; once it ends (5 min at most) every rider leaves the roam phase in the same second, then the cool-down; "Free Roam 30 min" on Strava | |

## 15. What the simulations cannot judge

Each item is something a MockTrainer run cannot show. Do them after the rest and note the exact segment and time for each.

| # | Step | Expected | Result |
| --- | --- | --- | --- |
| 80 | ERG settling with 3.3%/s sub-steps (three sends 1 s apart, every 5 s) at FTP 200 and 300, on the Gun with the bank draining and refilling | The trainer follows without overshoot or hunting; the log settles within a few seconds; decreases immediate. Log the overshoot in watts | |
| 81 | Write coalescing at 2 control writes a second: Drive on terrain at 2 Hz with a jolt; the Loader with the boiler notches plus jolts | The applied grade lags the newest by no more than about 1 s; a 0.5 s jolt is never swallowed (it is felt, then let go); the grade after a jolt is the held grade again | |
| 82 | A holding action on the Gun straight after a sprint: watch the cadence the trainer reports at the SIM -> ERG boundary | The cadence estimate lags after sprints. Log the first 5 s | |
| 83 | Mode switches on current firmware: a full ride with many moves | No power spike or lurch at any boundary. Note the firmware | |
| 84 | **Can you make a shell miss?** The sprint rule on real, noisy, delayed watts, from a 90% FTP ride, per shooter: the telegraph and the flight together are at least 6 s | Count evades tried against made (the results show them), for the light's flank shot, the destroyer, the heavy, and the Behemoth (hold 3 s). Note the reaction time | |
| 85 | Reading the shell screen and the far panel from the saddle at riding distance | Does the red dot on the arc read as "sprint now"? Can you tell the kinds apart at a glance? Is the range plate legible? | |
| 86 | The six cards at 852 x 480 and 1080p from riding distance | Seat name, ERG / SIM tag, in-band strip, BOT and EMPTY readable | |
| 87 | A rider's Bluetooth drops, or a rider coasts to AFK | The step back to the target after a rejoin. Note what the HUD and the seat show | |
| 88 | Real relay latency and loss, a host and two clients with a bad link, through a holding action and the boss | Intents still aim, fire and overpressure; each client's own prompt follows the telegraph within a snapshot; interpolation is smooth, in the far panel too; a client restarted mid-fight resumes | |
| 89 | A real rider stopping on the Gun for 15 s, then restarting | AFK at 10 s, back: the gun is not left frozen | |
| 90 | 60 fps at 1080p on integrated graphics: a 60 s boss fight with far and near enemies at the caps, vsync on | Mean and 1%-low frame times against 16.7 ms. Note the GPU, driver and resolution, and whether the miniature pass turned itself off | |
| 91 | Frame pacing on a real display with nothing else running | Do isolated long frames appear? Log their spacing | |
| 92 | Audio | Section 16, the Listen step: your own station loudest, nothing shrill, nothing clips at a normal volume. Note anything that grates over 30 minutes | |
| 93 | Boiler feel at the default 50% setting: 4.0% peak, then 0 at a stow | The steps are perceptible; "building at 90% FTP or more" is holdable | |
| 94 | The Gun at 98 to 100% FTP for several minutes in a long boss on Hard | Do riders finish it? Nothing eases the target when a rider fades; note how the end feels, and heart-rate or RPE drift | |
| 95 | The Gun's phase-boundary drop from about 95% to 55% ERG, then the climb | The decrease is immediate and clean; the climb smooth | |
| 96 | Repairs as a calmer seat: ERG 55 to 70% for a whole fight | Does it feel like a recovery of sorts inside a fight, and is the hull's return worth the seat? | |
| 97 | The unguided SIM warm-up in the hangar and the roll-out: Drive, Loader and Secondaries ride 5 minutes of SIM with no power band | What riders actually ride; whether it is a sensible warm-up | |
| 98 | A tank loss on a real ride | Does the loss feel fair, with the effort unchanged? Is KEEP RIDING clear? Is the stage's restart motivating or deflating? | |

Log: date, trainer firmware, FTP, verified or not, your settings, crew size, the content, the difficulty, and each step's result with the running log of a full ride attached. Anything that spikes, jolts, exceeds a stated bound or feels wrong is a failed safety check: stop, note the segment and time, and report it.

## 16. Listen

Nobody has heard this audio: every number behind it was measured offline. A machine can check timing and levels, not whether a diesel reads as a diesel or whether an hour of it tires you. Listen with the sound on, over the fan and the trainer, and write down what you hear.

| # | Step | Expected | Result |
| --- | --- | --- | --- |
| 99 | Before riding, play `build/audio_preview/tank.mp3` (`node tools/audio/preview.mjs --game=tank`) | A diesel with valves, a turbo whistle and crackle, not a monotone rumble; the night forest behind it; the gun, a far boom some time after it, an incoming whistle | |
| 100 | Drive for 10 minutes at 60, then 90, then 110 rpm, with the fan on | The firing stays with the machine on screen at every cadence and stops when you stop; it follows your feet in rate, not in phase (FTMS reports cadence about once a second and no crank angle). No two-second bar you can sing along to. The turbo climbs when you push and is not shrill | |
| 100b | Drive at 60 rpm, watching the cutaway on the tank itself, then at 90 and 110 rpm | Three bores. Each lights with a small spark at the top of its stroke, in turn: middle, right, left, with the three thumps you hear, and never between them. The other three tops pass with no spark, on the dull valve knocks. The flywheel turns with them. Say whether any spark looks ahead of or behind its thump. The machine card's bores glow on the same thumps, in the same order, and its pistons match the cutaway's. The card repaints about ten times a second between firings: say whether its pistons look jumpy (ADR 2026-11-01) | |
| 100a | Drive at 60, 90 and 110 rpm, watching the cylinders top out on the machine card, then push over your target. Before riding, compare `build/audio_preview/tank_diesel_before_strokes_90.wav` with `tank_diesel_after_strokes_90.wav` (`node tests/games/tank/audio/diesel_stroke.mjs --wav=build/audio_preview --label=tank_diesel_after`) | The cylinders read as a heavy, big-bore engine: a dull thump with a body on each firing and a dull knock of the valves between them, at 50 % of your target as well as over it. The three thumps differ in length and colour, not in pitch: no three-note tune each revolution, no tick, no tin ring, no sound that winds up higher as you speed up. Say whether it still sounds like a toy, whether it is now too dull or too soft over the fan and the trainer, and whether a far shot's thump is still its own sound (ADR 2026-11-01) | |
| 101 | Lift off hard from over band | One blow-off, then the exhaust crackles and fades | |
| 102 | Ten minutes on each of Gun, Loader, Lights, Secondaries and Repairs | Each machine is about as loud as the diesel was, and brighter the harder you push; none reaches the point of grating. Its stroke matches the drawn one: the jars' dump, the chuff with a dull valve knock between (no tick; compare `build/audio_preview/tank_loader_before_valve_90.wav` with `tank_loader_after_valve_90.wav`), the relay's tock as the ladder's arc starts up, the bolts, the hammer's strike | |
| 102a | Half an hour on the Lights, at 60, 90 and 110 rpm | A low generator thrum that rises and falls with your cadence and a soft relay tock twice a turn, clear enough to count your cadence by. Push harder: the body opens. Well over band: a second tock between the first. At high reach a rare, dull spark. No buzz, no zap, nothing piercing, nothing that reads as the Gun's whine, and it sits under the diesel when someone else drives. It has almost nothing above 2 kHz: say whether it now sounds too dull, or gets lost over the fan and the trainer (ADR 2026-10-31) | |
| 103 | Stop pedalling on any seat with others riding | Your machine stops dead, and the others' machines do **not** get louder | |
| 104 | Fire and watch a far hit | The flash first, the boom later (0.6 to 3.5 s by range; twice real sound speed on purpose). Say whether the delay feels right or detached | |
| 105 | A far kill | The wreck goes up with its own boom, not before it | |
| 106 | An incoming shell, then Surge | The shot is a low thump after its range. The shell in the air is faint and comes close only in its last second, ending at the impact; say whether it reads as far until then, and whether its end still cuts through the machines. The Surge prompt, not this, is the time to start a sprint | |
| 107 | A near threat | Before you look: a burst from the bushes, a small high engine over your machine that revs as it dashes and idles down to fire, a sharp small gun whose rounds ring on the plate; no whistle. It fades over about 3 s as it flees, and stops dead if you kill it. Say whether a recon and a tankette sound different, and whether they get tiring in a long fight | |
| 108 | The track at speed | Links and a squeak that follow the tread on screen and stop with the hull. On a client, say whether they lurch when the network does (they follow the drawn tread, ADR 2026-10-31) | |
| 109 | The hangar, the roll-out, a fight, the cool-down | The klaxon in the hangar's last 10 s is soft and short through headphones, three times, not harsh. Wind, crickets and now and then a frog, an owl or a branch; a far battle on the road, gone once an enemy stands in the far panel. Crickets stay crickets for 30 minutes, not a pattern | |
| 110 | Lose the tank on Hard, then the restart. Also a segment and a boss banner: a horn and a groan of iron, never the safety warning | A heavy hit, the klaxon, everything else ducked, the chain of the tow and the tread's links as it runs backwards, the engine catching at the restart | |
| 111 | Pause and resume, with the crank still turning | Machines close, the night drops, a pending boom waits; nothing bursts on resume | |
| 112 | A crew of 4 with bots at 90 rpm, as the driver | Your diesel in front; the others a texture behind it, no machine-gun | |
| 113 | Half an hour on your speakers or headphones | Note what tires you, and set the levels in Settings > Audio (Machines holds the seats and track, Ambience the night, Effects the guns and hits) | |
