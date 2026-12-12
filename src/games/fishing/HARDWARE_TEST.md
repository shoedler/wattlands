# Turbo Reel: real-trainer checklist

The game's own checklist for a real KICKR CORE (BRIEF 4.7). `docs/HARDWARE_TEST_PLAN.md` holds the setup, the safety notes and the log template, and links here: work through its sections 1-8 first. Automated runs use MockTrainer with the hardware lock on, so these steps are for a ride on the real trainer. Start the app as that plan says (the exported build, or `tools/godot.ps1 --allow-hw --timeout=14400 --path .`), never from an automated run. Stop at the first failed safety check, and hold Backspace for 1 s (panic) whenever something feels wrong.

Before you start: set your FTP and preferred cadence in your profile, haptics on, and note whether your FTP is verified. Numbers are % of FTP.

## 1. Drive-out (warm-up, Free Roam)

- [ ] Start `roam_30` solo and pedal. Expected: SIM for the first 5 minutes, no ERG, no haptics, no bites; the resistance rises gently with boat speed (about 2.5 % grade at cruise; log the highest grade you see); the boat moves off the dock and speeds up with your power, the bow lifts when you hammer; at about 70 % FTP or more it climbs onto the plane (bow down to a flat ride, a little faster), the prop always in the water.
- [ ] Ease off below about 20 % FTP. Expected: the boat drifts to a stop within a few seconds and the resistance drops to flat; the menu chips appear next to the boat.
- [ ] Panic once while driving, then resume. Expected: trainer safe at once; the session goes on after resume.

## 2. The menu, casting, waiting

- [ ] Keyboard or gamepad: left / right moves the highlight, confirm picks. Cast at a fish: the wobbler dives (longer for deeper fish), then you wait in the lure band. Confirm while waiting reels in.
- [ ] The jig: cast after 5:00 and pedal at about 60 % FTP inside the lure band. Expected: the trainer stays in SIM the whole wait, with no change in load at all (no ERG, no jolt) while the panel says "Jig it home"; the lure comes back to the boat over about 40 s (the bar fills, the distance counts down), then casts out again to the same spot and the wait goes on. "Hold" reads 40 % of your FTP in watts; "now" turns orange when the jig is off, under the hold or out of the band, and "In: bites come sooner" dims with it. The recast at the boat should be a quiet whip and plop, not the full cast sound. A bite should come about 15 s after the lure dives with the jig on (anywhere from 5 s to 40 s), and about 30 s after it without.
- [ ] Pedal hard (about 80 % FTP) for 2 s in the menu. Expected: Drive on.
- [ ] Pedal navigation on (Settings): the menu scans every 1.6 s, a surge picks, nothing touched auto-picks after two cycles. Pedal navigation off: none of that.
- [ ] Turn around, drive back to the dock wall. Expected: the boat stops at the wall and the menu opens.

## 3. The strike

Haptic strength at 100 % for these steps, then once more at your usual setting. Log each hit's peak power or the cadence dip you see.

- [ ] Free Roam: cast at a mackerel in the shallows and jig until it bites. Expected: the instant the bite bell rings, one hard knock through the pedals (a 6 % grade spike) for about 1 s, then the load lets go; about a second later the trainer goes to ERG for the fight. No second knock.
- [ ] Free Roam: the same with a tuna (shelf or `big_game_30`) and, if you can reach one, a grouper or marlin. Expected: the knock is clearly harder (about 10 % for a tuna, 14 % for a giant) and a little longer (up to 1.5 s). Note whether the hardest one stalls your cadence or only slows it, and whether it is fun or too much.
- [ ] `threshold` or `base_60`: let a fish bite during a Troll. Expected: the strike is a power hit on top of the Troll's ERG target (about +60 % FTP for a mackerel, about +90 % for a tuna, times your strength) for 1.5-2 s, then the target drops straight back; the fight starts after it.
- [ ] Haptic strength at 50 %: the knocks are about half as hard. Haptics off: the bite rings and the fight starts, with no knock at all.

## 4. A fight: SIM -> ERG and the pulls

- [ ] After the strike: the switch to ERG has no power spike of its own (the platform's ramped entry); the target is the fish's pull (shallows 60-75 %, reef up to about 90 %, shelf 90-100 %); a new pull every 8-16 s, gliding over about 3 s. These background changes should never feel like a hit, so the strike and the runs stand out.
- [ ] Note your power at one target at 75 and at 95 rpm. Expected: the same watts; the lower cadence feels heavier (the strain side of the band).

## 5. Runs, jumps and the giants

- [ ] A run (a sea bream or snapper first, then a tuna or wahoo). Expected: when the drag screams, the load jumps at once (within about half a second) to the run's peak plus a pull of 20 % (bream) up to about 34 % (60 kg tuna) of your FTP, times your strength; it holds for the whole run (10-30 s) and drops away at once when the screaming stops. Log the run's watts against your FTP.
- [ ] Tell them apart: after a few fish, can you say from your legs alone whether it was a strike (one short knock) or a run (a heavy load that stays for seconds)? Note any run that felt like a strike or the other way round.
- [ ] Deep jumps (swordfish, marlin). Expected: the same as a run, the pull up to 50 % for the biggest marlin, 15-30 s, at least 90 s apart; the fish breaks the surface on screen.
- [ ] Haptics off: a run still raises the target to its peak (a few % over the base pull), with no extra pull on top.
- [ ] Giant grouper (deep, near the floor). Expected: 105-110 % for 3-4.5 minutes, never longer than 5 minutes; a second giant in the same session fights just as hard.

## 6. Tension band readability

- [ ] Ride 10 rpm below the band, then 10 rpm above it. Expected: the strain meter fills in about 6 s, then the slack meter; a full meter snaps the line or throws the hook, and a replacement fish hooks itself 5 s later. The phase never ends early.
- [ ] Check readability at 1080p from the bike; try `relaxed_band` (22 rpm wide).

## 7. The Landing: ERG -> SIM and back to the menu

- [ ] Land a fish. Expected: SIM flat with no spike; the gaff meter fills only at or above 1.2 x FTP in the first 15 s (about 140 % of CP for 15 s makes a Trophy).
- [ ] The last lunge 3-6 s into the sprint: one grade bump for 5 s, 3 % for a small fish up to 7 % for a giant, times your strength; never with haptics off. Note whether 7 % in the middle of a sprint is a good fight or a wall.
- [ ] After 30 s you are back in the menu with fresh fish; ERG/SIM switches are always at least 30 s apart.

## 8. Pause, AFK

- [ ] Stop pedaling while driving. Expected: the boat drifts; after 10 s the platform pauses you and the boat keeps drifting.
- [ ] Stop pedaling during a run. Expected: once the platform pauses you the load drops to its paused level (note whether the run's pull stops with it); no new strike or run is sent while you are paused, and none until 10 s after you ride again.

## 9. Time-up and the ride file

- [ ] Let `roam_10` run out during a fight. Expected: no new bites, the fight may finish (at most 5 minutes more), then the cool-down (3 minutes at 50 %) heads home.
- [ ] Save the ride and open the FIT (or upload it to Strava). Expected: laps Drive out, each Free roam stretch and each fish (species name), and the cool-down; the Strava title "WATTLANDS: Turbo Reel - Free Roam 10 min" and lines with fish caught, the biggest fish, points, rank and the furthest distance out.

## 10. Workouts and multiplayer

- [ ] `threshold`: the boat trolls during the Trolls (ERG at your `reel_pct`), four tuna at about 95 %, each fight 4-7 minutes.
- [ ] Two PCs (`docs/HARDWARE_TEST_PLAN.md` section 10): host `roam_30` with a bot, join. Expected: every boat on the same ocean, your camera on your boat; each rider's pull is a share of their own FTP.
- [ ] Kill the client mid-fight and restart it. Expected: its boat goes AFK (no pulls, no snap), it rejoins and the fight continues.

## 11. Listen

No machine can judge these, so they stay open until someone has ridden with sound on. First play `build/audio_preview/fishing.mp3` (`node tools/audio/preview.mjs --game=fishing`) on the speakers you ride with.

- [ ] Pedal at 60, then 110 rpm while driving. Expected: one putt per foot, in step with the crank on screen; it stops as soon as the reading reaches 0 (on a real KICKR that lags your feet by up to about a second, BRIEF 4.5; the sound locks to the screen).
- [ ] Sprint, then lift off. Expected: the gear whistle and crackle rise with your power; lifting off burbles once, even if you keep easing off. Stop dead instead: no burble after the crank stands still.
- [ ] Land a fish. Expected: a clunk as the clutch lever flips back to the prop. Pause at speed: the engine stops, and the sea does not keep slapping as if the boat still ran.
- [ ] Reel in a fight. Expected: the ratchet and the line's creak keep time with your feet; the line sings higher as the pull rises, the rod groans near the top; on a run the clicks stop and the drag screams.
- [ ] Ride the boat out of the harbour. Expected: gulls and rigging fade with the dock; the open sea has swell, foam, wind by speed and an occasional far gull. Do the waves read as waves and the gull as a gull?
- [ ] Trigger a warning while cruising near other boats. Expected: the safety prompt is plainly over everything, and the mix dips under it.
- [ ] Hold 250 W for several minutes on a long crossing. Expected: the engine and the water rise and fall every few seconds with a hull slap off the waves, with no tape-like repeat in the wash, and the strokes stay on the crank.
- [ ] Reach a Landing. Expected: a call at the start of the gaff sprint, and the catch's fanfare 15 s later. Snap a line in a fight: the new fish hooks itself aloud 5 s on.
- [ ] Wait for a bite with another rider far off. Expected: the bell you hear loud is yours.
- [ ] After an hour: is the tick a texture, or does it tire? Note the balance over your fan and trainer, and any setting you changed in the audio sliders.

## 12. The crew strips and the big game trip

- [ ] Two PCs: while the other rider fights, a strip under the leaderboard shows their fish, the line out, a reel bar, "Target N W" and "now N W" (orange when more than 5 % off their target); it stays up while you fight yourself, next to your own fight panel, and goes away when their fish is landed or lost.
- [ ] A joined rider's fight panel shows the cadence band lit with its limits, like the host's.
- [ ] `big_game_30` solo: the same 5 minute SIM drive-out; past it every cast is a tuna or a giant grouper (groupers on the floor), the zone tag says Bluewater, and every giant grouper holds 105-110 % FTP. Check two grouper fights in a row (3-4.5 minutes each, with tuna strikes and runs between) against your comfort before trusting the trip in a room.

Log: date, trainer firmware, FTP (verified or not), preferred cadence, haptic intensity, pedal navigation on or off, and each step's result in the plan's template.
