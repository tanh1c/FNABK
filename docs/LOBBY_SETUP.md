# Multi-Place Lobby Setup Guide — FNABK

This guide explains how to configure the **FNABK** multi-place experience on Roblox Creator Hub and Roblox Studio so players enter through the **Central Lobby Hub** (`FNABK-Lobby`) and teleport into locked-roster **Survival** runs (`FNABK`).

> **Note:** Never commit or publish `.rbxl`/`.rbxlx` binaries or upload external assets without explicit team/owner approval (see [AGENTS.md](../AGENTS.md)).

---

## 1. Experience Structure

| Place Role | Project File | Recommended Max Players | Purpose |
| :--- | :--- | :--- | :--- |
| **Start Place** (`FNABK-Lobby`) | `lobby.project.json` | **24** | Central Courtyard Hub: create/join 1–4 player rooms, toggle Ready, and launch runs. |
| **Sub-Place** (`FNABK` Survival) | `default.project.json` | **4** | Authoritative 5-day survival campus (`Workspace.FNABK_Campus_PixelBuildings_PhaseC_v6`). |

---

## 2. Setting Up Places in Roblox Studio & Creator Hub

1. **Create or open the Experience (Start Place — `FNABK-Lobby`):**
   - Build or sync the lobby place using `lobby.project.json`:
     ```powershell
     rojo build lobby.project.json -o build/FNABK_Lobby.rbxl
     ```
     Or sync into an empty Studio place with:
     ```powershell
     rojo serve lobby.project.json
     ```
   - Publish this place as the **Start Place** (`FNABK-Lobby`) of your Roblox Experience.
   - In **Creator Hub → Creations → Experiences → \<Your Experience\> → Places → FNABK-Lobby → Settings** (or **Game Settings → Places** in Studio):
     - Set **Max Players** to **`24`**.
     - Record the **Place ID** for `FNABK-Lobby` (`lobbyPlaceId`).

2. **Add the Survival Sub-Place (`FNABK`):**
   - In Roblox Studio, open **View → Asset Manager → Places**.
   - Right-click and select **Add New Place** (name it `FNABK`), or link an existing sub-place under the same Experience.
   - Open that sub-place in Studio with the team's campus `.rbxl` (`FNABK_Campus_PixelBuildings_PhaseC_v6`) and sync `default.project.json` via `rojo serve default.project.json`.
   - In **Creator Hub / Studio Place Settings** for the Survival sub-place:
     - Set **Max Players** to **`4`**.
     - Record the **Place ID** for `FNABK` (`survivalPlaceId`).

3. **Enable Studio Access to API Services:**
   - In Studio **Game Settings → Security**, enable **Enable Studio Access to API Services** so `MemoryStoreService` can be accessed during authorized tests.

---

## 3. Configuring `src/shared/GameConfig.luau`

Update the lobby/multi-place settings in `src/shared/GameConfig.luau` with your recorded Place IDs:

```lua
lobbyPlaceId = <YOUR_FNABK_LOBBY_PLACE_ID>,
survivalPlaceId = <YOUR_FNABK_SURVIVAL_PLACE_ID>,
lobbyAllowJoinInProgress = false,
```

- Setting `lobbyPlaceId` and `survivalPlaceId` to `0` keeps the project in offline/dry-run mode.
- Keep `lobbyAllowJoinInProgress = false` to enforce strict locked-roster survival runs.

---

## 4. Studio Dry-Run vs. Live Published Teleport Testing

### Studio Dry-Run (Local `Play` / `Team Test`)
- Roblox Studio cannot execute `TeleportService` transitions between two separate places.
- When `RunService:IsStudio()` is `true` or `survivalPlaceId == 0` / `lobbyPlaceId == 0`:
  - **`LobbyRoomService`** performs a **Studio Dry-Run** when the host clicks **Launch**: it validates the room state via `LobbyRoomState` and logs the dry-run teleport payload without calling `TeleportService`.
  - **`SurvivalLobbyBridge`** logs a Studio dry-run notice when a player triggers `ReturnToLobby`, and the Briefing / Results UI surfaces an offline/Studio label (`LOBBY (STUDIO)` / `LOBBY (OFFLINE)`).

### Live Published Teleport Testing
- To test real `TeleportService` reserved-server launches, `FNABK_RunTickets` cross-server validation, and `ReturnToLobby`:
  1. Publish both `FNABK-Lobby` (Start Place) and `FNABK` (Sub-Place) under the same Experience with updated scripts and `GameConfig.luau` Place IDs.
  2. Join the published Experience through the Roblox Player client (1–4 accounts).
  3. Create a room in `FNABK-Lobby`, ready up, launch into `FNABK`, and verify `ReturnToLobby` from the Briefing menu or Win/Loss results panel.

---

## 5. Locked-Roster & `FNABK_RunTickets` Behavior

- **Server-to-Server Ticket Handoff:** When a room launches in `FNABK-Lobby`, `LobbyRoomService` reserves a private server on `survivalPlaceId` and stores a run ticket in `MemoryStoreService` (`FNABK_RunTickets`) keyed by the reserved `PrivateServerId`.
- **Admission Enforcement:** On startup in `FNABK`, `SurvivalLobbyBridge.ResolveStartupTicket` fetches and validates the ticket with `LobbyRoomState.isValidTicket`. `SurvivalLobbyBridge.CanAdmit` enforces `LobbyRoomState.canAdmitToLaunchedRun`:
  - With `lobbyAllowJoinInProgress = false`, only `UserId`s listed on the launched ticket roster are admitted (and `"Ended"` runs reject all new joins).
  - If no ticket is present (e.g., direct Studio Playtest or non-lobby private server), `SurvivalLobbyBridge.CanAdmit` falls back to `HostIdentity.canAdmit`.
- **Replicated Run Metadata:** `SurvivalLobbyBridge.Start` populates `HostUserId`, `RoomCode`, and `SquadLocked` in `ReplicatedStorage/FNABKRoundState`, renews the `FNABK_RunTickets` entry periodically while the run is active, and marks the ticket `"Ended"` when `RoundStatus` reaches `"Won"` or `"Lost"` (or on `game:BindToClose`).
