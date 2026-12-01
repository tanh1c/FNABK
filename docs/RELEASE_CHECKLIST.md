# FNABK Release Readiness & QA Runbook

This runbook defines the end-to-end release-readiness procedure for **Five Nights at Bách Khoa (FNABK)** before any student-team sign-off, CO3045 submission, or Roblox Studio publication. All acceptance statuses in [ACCEPTANCE.md](ACCEPTANCE.md) (`SURV-01`–`SURV-13`) remain `NOT TESTED` until verified in live Roblox Studio with recorded evidence.

---

## Phase 1: Automated Pre-Flight Gate

Run the local release-readiness gate from the repository root before opening Roblox Studio:

```powershell
powershell -ExecutionPolicy Bypass -File tools/Verify-ReleaseReadiness.ps1
```

Confirm the following checks pass with zero errors:

1. **GitHub Actions `Repository validation`:** Verify the latest commit on the target branch is green on GitHub Actions.
2. **Rojo build & sourcemap:** `rojo build default.project.json -o build/FNABK_SourceOnly.rbxl`, `rojo build campus-tools.project.json -o build/FNABK_CampusTools.rbxl`, and `rojo sourcemap default.project.json -o build/sourcemap.json`.
3. **Headless pure-logic suite (`lune run tools/run_pure_tests.luau`):** Confirm all **22/22** pure-logic checks pass (`AnimationCurves`, `AssetSanitizerRules`, `AudioCatalog`, `BagLocation`, `BandageCraft`, `Barricade`, `BaseProposal`, `ClockSnapshot`, `EnemyPresentationConfig`, `Firearm`, `HostIdentity`, `Inventory`, `InventorySnapshot`, `MapBounds`, `MapFootprintCodec`, `Needs`, `RescueHint`, `ReviveSettings`, `SessionLease`, `StorageCapacity`, `SurvivalClock`, `SurvivorTrade`).
4. **Static analysis & linting:** Confirm `selene src tools` reports 0 errors/warnings and `luau-lsp analyze --platform=standard` passes on the pure shared modules.
5. **Git & upload-policy hygiene:** Confirm no external upload URLs exist in `src/` and no `.rbxl`/`.rbxlx` binaries are staged or committed unintentionally.

---

## Phase 2: Safe `.rbxl` Place Baking & Legacy Asset Audit

Never modify or overwrite the source place file directly without a backup.

1. **Create a release working copy:**
   ```powershell
   Copy-Item Final_Version_HCMUT_MAP.rbxl Final_Version_HCMUT_MAP_Release.rbxl
   ```
   Keep `Final_Version_HCMUT_MAP.rbxl` untouched as the rollback baseline.
2. **Sync scripts via Rojo:**
   - Run `rojo serve default.project.json` in a terminal.
   - Open `Final_Version_HCMUT_MAP_Release.rbxl` in Roblox Studio and connect the Rojo plugin (`Sync In`).
3. **Run Edit-mode place asset sanitizer (`SanitizePlaceAssets.luau`):**
   - In Studio Edit mode on `Final_Version_HCMUT_MAP_Release.rbxl`, run `tools/studio-maintenance/SanitizePlaceAssets.luau` first as a dry run (`APPLY = false`), then with `APPLY = true` to permanently clear broken legacy Sound/Asset IDs (`137948790`, `1489924400`, `90`, `203785492`) and empty `http://` / `https://` URLs across `Workspace` and `ServerStorage`.
4. **Enable Workspace Streaming on the release copy:**
   - Set `Workspace.StreamingEnabled = true` with `StreamingMinRadius = 96` and `StreamingTargetRadius = 256` (supported by `MapFootprintPublisher` -> `RescueMap` so objective map footprints remain available when distant buildings stream out).
5. **Verify runtime legacy asset sanitization & live place QA in Playtest:**
   - Start a Solo Play session in Studio and inspect the Output window for `[FNABK][Sanitizer]` logs from `src/server/AssetSanitizer.server.luau` (backed by `src/shared/AssetSanitizerRules.luau`), confirming zero broken legacy asset-load errors remain.
   - Run `tools/studio-qa/VerifyLivePlace.luau` in Playtest to verify live place invariants and confirm zero failures.
6. **Optional place optimization:**
   - If geometry/instance cleanup is needed on the release copy, run `tools/studio-maintenance/OptimizePlace.luau` in Studio Edit mode on `Final_Version_HCMUT_MAP_Release.rbxl` only (never on the original backup). Save the release `.rbxl` locally.

---

## Phase 3: Live Studio Solo & 2–4 Player Team Test Matrix (`SURV-01`–`SURV-13`)

Headless Lune tests and Studio Edit checks do **not** satisfy `SURV-01`–`SURV-13`. Execute live Studio Play (Solo) and `Test -> Local Server -> 2 Players` / `4 Players` sessions against the exact `tests/*.check.luau` harnesses below.

> [!IMPORTANT]
> Before changing any `Status` in [ACCEPTANCE.md](ACCEPTANCE.md) from `NOT TESTED`, record the **date**, **tester name**, **configuration** (Solo / 2P / 4P, hardware), and **Output log or video evidence** in [ACCEPTANCE.md](ACCEPTANCE.md).

| SURV ID | Scope & Studio Mode | Exact `tests/*.check.luau` Harnesses |
|---|---|---|
| **SURV-01** | Solo 5-day survival-to-rescue loop, random objectives, clock (`Solo Play`) | `SurvivalClock.check.luau`, `ClockSnapshot.check.luau`, `RoundClockRestore.check.luau`, `RescueCandidates.check.luau`, `RescueObjectives.check.luau`, `RescuePowerHold.check.luau`, `RescueSnapshot.check.luau`, `RescueHint.check.luau`, `RescueMapPlayer.check.luau`, `RescueMapSignal.check.luau`, `RescueStationVisuals.check.luau` |
| **SURV-02** | Five-day schedule & 0–2–2–3–4 warned night waves (`Solo` + `2P/4P Local Server`) | `SurvivalClock.check.luau`, `WaveService.check.luau`, `WaveComposition.check.luau`, `WaveEligibility.check.luau`, `WaveWarning.check.luau`, `WaveTransition.check.luau`, `WaveOuterSpawn.check.luau`, `WaveCampusSpawn.check.luau`, `WaveSpawnSpacing.check.luau`, `WaveBlockedRetry.check.luau`, `WaveBlockedTarget.check.luau`, `WaveCancellation.check.luau`, `WaveMovementTiming.check.luau`, `WaveNoBase.check.luau`, `WaveRoundEnd.check.luau` |
| **SURV-03** | All 23 campus buildings selectable as base (`Solo` + `2P Local Server`) | `BaseClaim.check.luau`, `BaseProposal.check.luau`, `BasePower.check.luau`, `BasePowerPresentation.check.luau`, `BaseRestore.check.luau`, `CampusGameplayAdapter.check.luau`, `MapBounds.check.luau` |
| **SURV-04** | Base relocation with physical supplies & retained fixed upgrades (`Solo` + `2P`) | `StorageCapacity.check.luau`, `StorageLateUpdate.check.luau`, `Barricade.check.luau`, `BarricadeRestore.check.luau`, `BarricadeWave.check.luau`, `BaseRestore.check.luau` |
| **SURV-05** | Food/water needs, 8-slot inventory, crafting & daily supply (`Solo` + `2P/4P`) | `Needs.check.luau`, `HealthRegeneration.check.luau`, `Inventory.check.luau`, `InventoryClose.check.luau`, `InventoryNotice.check.luau`, `InventorySnapshot.check.luau`, `BandageCraft.check.luau`, `DailySupply.check.luau`, `DailySupplySlots.check.luau`, `DailySupplyLive.check.luau`, `DailySupplyConstrainedLive.check.luau`, `DailySupplyRestore.check.luau`, `CuratedMedkit.check.luau`, `AmmoPickup.check.luau`, `WalkRun.check.luau` |
| **SURV-06** | Mimics impersonating NPCs & players with fair tells (`Solo` + `2P/4P`) | `MimicDisguise.check.luau`, `MimicPlayerDisguise.check.luau`, `MimicTell.check.luau`, `MimicReveal.check.luau`, `MimicAppearancePreview.check.luau`, `MimicHearing.check.luau`, `MimicNoiseMovement.check.luau`, `MimicCampusNoise.check.luau`, `MimicStairs.check.luau`, `MimicElevatedPath.check.luau`, `MimicCampusStairDescent.check.luau`, `WaveMimicStun.check.luau` |
| **SURV-07** | Experimental-machine & ambushing-creature behaviors (`Solo` + `2P`) | `AmbushCreature.check.luau`, `PatrolMachine.check.luau`, `PatrolMachinePath.check.luau`, `WaveCreatureWindup.check.luau`, `WaveMachineSight.check.luau`, `WaveSight.check.luau`, `WaveHearing.check.luau`, `PistolHearing.check.luau`, `WaveTypeDamage.check.luau` |
| **SURV-08** | Validated combat, friendly fire, revive, respawn & recovery bags (`Solo` + `2P/4P`) | `Firearm.check.luau`, `Pistol.check.luau`, `BatonAim.check.luau`, `BatonFriendlyFire.check.luau`, `UserBaton.check.luau`, `EnemyHealth.check.luau`, `PlayerDamageValidation.check.luau`, `ReviveSettings.check.luau`, `RespawnImmunity.check.luau`, `RoundDownedRespawns.check.luau`, `BagLocation.check.luau`, `WaveIncapacitatedTarget.check.luau` |
| **SURV-09** | Solo through 4-player cooperation & disconnect tolerance (`2P/4P Local Server`) | `StaleShare.check.luau`, `SessionLease.check.luau`, `HostIdentity.check.luau`, `ReviveSettings.check.luau`, `RescueObjectives.check.luau` |
| **SURV-10** | Host-owned world save/resume, 60s host pause & non-host disconnect (`2P/4P`) | `HostIdentity.check.luau`, `SessionLease.check.luau`, `SessionLife.check.luau`, `SessionSupplies.check.luau`, `PlayerLifeRestore.check.luau`, `ClockSnapshot.check.luau`, `RoundClockRestore.check.luau`, `BaseRestore.check.luau`, `BarricadeRestore.check.luau`, `DailySupplyRestore.check.luau`, `HelicopterRestore.check.luau`, `SurvivorRestore.check.luau` |
| **SURV-11** | Individual helicopter rescue outcomes, grace waves & majority vote (`Solo` + `2P/4P`) | `Helicopter.check.luau`, `HelicopterCharacterState.check.luau`, `HelicopterDepartureBoundary.check.luau`, `HelicopterLifeResults.check.luau`, `HelicopterProtection.check.luau`, `HelicopterRestore.check.luau`, `WaveBeacon.check.luau` |
| **SURV-12** | Accessible presentation, deliverable & target-device FPS (`Solo` + `4P` + `PerfOverlay`) | `AudioCatalog.check.luau`, `AnimationCurves.check.luau`, `EnemyPresentationConfig.check.luau`, `PlayerAnimation.check.luau`, `PlayerInteractionAnimation.check.luau`, `R6Locomotion.check.luau`, `TrustHud.check.luau`, `RescueHud.check.luau` |
| **SURV-13** | Survivor NPCs, Trust tiers, repeatable help & self-defense (`Solo` + `2P`) | `SurvivorHealth.check.luau`, `SurvivorHelp.check.luau`, `SurvivorTrade.check.luau`, `SurvivorDefense.check.luau`, `SurvivorDefenseWall.check.luau`, `SurvivorRestore.check.luau`, `TrustHud.check.luau` |

### 15-Minute 2–4 Player Team Test Script (`Test -> Local Server`)

Run this structured multiplayer smoke script in `Test -> Local Server -> 2 Players` (and repeat step 5 in `4 Players`):

1. **2P Friendly-Fire 5 HP & Shotgun Single-Hit Cap (`SURV-08`):** Shoot/strike a teammate with Pistol/Baton and verify teammate damage is capped at **5 HP**; fire a Shotgun at close range and confirm a teammate takes at most **one** 5 HP hit per shot (no multi-pellet stack) and Trust deducts once.
2. **2P Downed Revive 5s Hold + Attack/Move Interrupt (`SURV-08` / `SURV-09`):** Down Player 2, have Player 1 hold revive for **5 seconds** to restore them, then repeat and verify that taking an enemy attack or moving out of range/line-of-sight immediately cancels the revive hold.
3. **2P Simultaneous Supply Pickup Race (`SURV-05`):** Position both players at the same supply pickup and interact simultaneously; confirm only **one** player receives the item and no duplicate item is created.
4. **2P Host Disconnect 60s Pause & Reconnect (`SURV-10`):** Close/disconnect the host client in a 2P session, verify the **60-second** host-disconnect pause activates for the remaining player, and reconnect the host within the window to confirm state resumes.
5. **2–4P Helicopter Majority Departure Vote & Individual Results (`SURV-11`):** Board the helicopter during Extraction, trigger an early departure vote, verify strict majority / 10-second vote resolution, and confirm individual outcomes (`Rescued` for aboard players, `LeftBehind` for non-aboard players, `Disconnected` for absent players).

---

## Phase 4: Target Hardware FPS Profiling (`SURV-12`)

Target performance is **>= 30 FPS on Intel Iris Xe** integrated graphics (`AGENTS.md` Rule 6, `SURV-12`).

> [!IMPORTANT]
> **Studio Playtest vs. Standalone Player Client:** Roblox Studio Playtest shares local server simulation and Studio viewport/dock overhead (often **~12–15 FPS** on a development machine even with 0 client scripts). Official `SURV-12` FPS profiling **MUST** be measured in the standalone **Roblox Player Client** on target **Intel Iris Xe** hardware, not in Studio Playtest.

1. Publish/join the release place in the standalone **Roblox Player Client** on the target Intel Iris Xe machine (or equivalent integrated-GPU test profile).
2. Press **`F3`** to toggle `PerfOverlay` (`src/client/PerfOverlay.client.luau`) and monitor live FPS, frame time, and instance/draw load.
3. Press **`Shift+F3`** to run the **15-second benchmark** in each of the three required scenarios:
   - **Scenario A — Campus Day:** Normal daylight traversal across the campus quad and building interiors.
   - **Scenario B — Active Night Wave:** 20+ active wave enemies, combat VFX, lighting, and projectiles/tracers.
   - **Scenario C — 4-Player Extraction & Boarding:** 4 connected players at the sports field helicopter landing zone.
4. Copy the `[FNABK][Perf][SURV-12]` summary lines from the client log (`F9` Developer Console) and paste them directly into the `## Automated & Partial Smoke Verification Log` section of [ACCEPTANCE.md](ACCEPTANCE.md).

---

## Phase 5: Pre-Publish Policy, Team Sign-Off & Moderation Check

Before any submission or Roblox place publish:

1. **`AGENTS.md` No-Upload Policy:** Confirm zero unauthorized image, mesh, decal, or audio uploads were performed.
2. **Moderation Safety:** Confirm the previously moderated campus reference asset ID (`99414320491769`) is never referenced, re-uploaded, or worked around anywhere in the place or source tree.
3. **Animation Flag Guard:** Confirm `GameConfig.enablePrivateCustomAnimations` remains `false` unless Group-owned animations have been explicitly approved and configured for the target Roblox Group.
4. **Experience & Server Settings:**
   - Set **Max Players = 4** (`SURV-09`).
   - Enable **Private Servers** so `PrivateServerOwnerId` can supply host identity (`HostIdentity`, `SURV-10`).
5. **Sign-Off:** Obtain explicit **student-team** and **CO3045 instructor** sign-off before marking the release candidate approved.
