# Governor-out decisions

## 2026-12-12: The governor keeps trainer limits only

- Decision: the owner's decision replaces BRIEF 4.6's gameplay caps with trainer limits. `SafetyGovernor` keeps a flat 50 W ERG floor, whole-watt targets (rounded down, the floor rounds up), the trainer's Supported Power Range maximum as the ceiling (`TrainerDevice.max_power_w()`, else 1800 W), the trainer's inclination range for SIM grade when it reports one (`TrainerDevice.inclination_range()`, new and additive), otherwise only the FTMS encoding range, panic (`emergency_safe()`), and safe on exit (SIM flat, then Stop). The 150 % FTP and 1000 W ceilings, the duration limits and their latch, the 105 % long-phase cap, the 0.85 unverified-FTP factor, the 30 W/s slew, rescue, coasting's ERG drop, warm-up, the fixed haptic caps (+3 %, 8 s, 15 s cooldown), the wind limit, the pull's +50 %/3 s cap and the crr/cw [0.5, 1] bounds are gone. crr and cw now only need to be finite and above 0.
- Precedence: panic overrides everything. Otherwise the applied ERG target is the plan or directive target plus the haptic pull, limited to [50 W, trainer max]. The rider's grade range applies to the base grade; haptics add on top.
- Kept: difficulty, haptic intensity, the haptic opt-out and the rider's grade range (settings now allow -327.68..0 and 0..327.67, the FTMS encoding range). The solo pause and the multiplayer AFK after 10 s still hold the floor in ERG and flat in SIM. The ramped ERG<->SIM entry (BRIEF 4.5) lasts one write slot, then the target follows at once. Switch spacing, the stale-sample watchdog and directive validation (format, finite, known kinds) stay. The network still never sends device commands.
- `GameModule.on_rescue` stays in the contract as a documented no-op the platform never calls, so game code still compiles. The `rescue` field of the roster and telemetry stays on the wire, always false. Old profiles with `skip_warmup` still load; the key is dropped.
- The sim checkers keep their row ids (the matrix needs them) with rewritten assertions: a cadence collapse (tank S5, siege S6) now asserts no rescue, the load on the plan and the plan running on. Fishing R5 asserts an unverified FTP is used as given. The e2e `warmup` check is now `trainer_limits` (whole watts, the 50 W floor, the encoding range).
- Alternatives: keep the caps behind a setting; keep rescue as an opt-in.
- Reason: the owner's call. The rider controls effort through difficulty, haptic strength and grade range; the trainer's own limits are the hard bounds.

## 2026-12-12: A Floor-Reset trailer restarts the test-count floor

- Decision: `tools/gate` reads a `Floor-Reset: <reason>` trailer on the commit that last set `tests/green_count_floor.txt`, and from that commit on takes the floor's value as the start of its history (no higher value from before it counts).
- Alternatives: lower the floor without a trailer; delete `build/green_count.txt` by hand.
- Reason: removing a rule removes its tests on purpose. The floor must be able to drop once, with a reason in the history, without letting a silent drop through.
