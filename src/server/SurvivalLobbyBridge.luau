--!strict
-- Validates lobby-issued run tickets on startup, enforces locked squad admission,
-- publishes room state, handles ReturnToLobby teleports, and renews/ends MemoryStore tickets.
local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local LobbyRoomState = require(ReplicatedStorage:WaitForChild("FNABKShared"):WaitForChild("LobbyRoomState"))
local HostIdentity = require(script.Parent:WaitForChild("HostIdentity"))

export type RunTicket = LobbyRoomState.RunTicket
export type BridgeHandle = {
	MarkEnded: () -> (),
}

local TICKET_MAP_NAME = "FNABK_RunTickets"
local RESOLVE_MAX_ATTEMPTS = 3
local RESOLVE_RETRY_DELAY_SECONDS = 0.4
local RENEW_INTERVAL_SECONDS = 300
local RUNNING_TTL_SECONDS = 1800
local ENDED_TTL_SECONDS = 300
local RETURN_COOLDOWN_SECONDS = 2

local SurvivalLobbyBridge = {}

local function getOrCreateFolder(parent: Instance, name: string): Folder
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

local function getOrCreateIntValue(parent: Instance, name: string, defaultValue: number): IntValue
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("IntValue") then
		return existing
	end
	local val = Instance.new("IntValue")
	val.Name = name
	val.Value = defaultValue
	val.Parent = parent
	return val
end

local function getOrCreateStringValue(parent: Instance, name: string, defaultValue: string): StringValue
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("StringValue") then
		return existing
	end
	local val = Instance.new("StringValue")
	val.Name = name
	val.Value = defaultValue
	val.Parent = parent
	return val
end

local function getOrCreateBoolValue(parent: Instance, name: string, defaultValue: boolean): BoolValue
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("BoolValue") then
		return existing
	end
	local val = Instance.new("BoolValue")
	val.Name = name
	val.Value = defaultValue
	val.Parent = parent
	return val
end

local function getOrCreateRemoteEvent(parent: Instance, name: string): RemoteEvent
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("RemoteEvent") then
		return existing
	end
	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote.Parent = parent
	return remote
end

local function getLobbyPlaceId(config: { [string]: any }): number
	local raw = config.lobbyPlaceId
	if type(raw) == "number" and raw == raw and math.abs(raw) ~= math.huge and raw > 0 then
		return math.floor(raw)
	end
	return 0
end

local function updateTicketInMemoryStore(
	ticketKey: string,
	nextStatus: LobbyRoomState.TicketStatus,
	fallbackTicket: RunTicket,
	ttlSeconds: number
): boolean
	local ok, err = pcall(function()
		local ticketMap = MemoryStoreService:GetHashMap(TICKET_MAP_NAME)
		ticketMap:UpdateAsync(ticketKey, function(current: any)
			if type(current) == "table" then
				current.status = nextStatus
				return current
			end
			fallbackTicket.status = nextStatus
			return fallbackTicket
		end, ttlSeconds)
	end)
	if not ok then
		warn(string.format("[SurvivalLobbyBridge] MemoryStore update (%s) failed: %s", nextStatus, tostring(err)))
	end
	return ok
end

function SurvivalLobbyBridge.ResolveStartupTicket(_config: { [string]: any }): RunTicket?
	if RunService:IsStudio() or game.PrivateServerId == "" or game.PrivateServerOwnerId > 0 then
		return nil
	end

	local ticketKey = game.PrivateServerId
	for attempt = 1, RESOLVE_MAX_ATTEMPTS do
		local ok, result = pcall(function()
			local ticketMap = MemoryStoreService:GetHashMap(TICKET_MAP_NAME)
			return ticketMap:GetAsync(ticketKey)
		end)
		if ok then
			if LobbyRoomState.isValidTicket(result) then
				return result :: RunTicket
			end
			if result ~= nil then
				warn("[SurvivalLobbyBridge] Startup ticket failed validation; ignoring.")
				return nil
			end
		else
			warn(string.format(
				"[SurvivalLobbyBridge] Startup ticket lookup attempt %d/%d failed: %s",
				attempt,
				RESOLVE_MAX_ATTEMPTS,
				tostring(result)
			))
		end

		if attempt < RESOLVE_MAX_ATTEMPTS then
			task.wait(RESOLVE_RETRY_DELAY_SECONDS * attempt)
		end
	end

	return nil
end

function SurvivalLobbyBridge.CanAdmit(
	ticket: RunTicket?,
	player: Player,
	currentCount: number,
	maxPlayers: number,
	ownerPresent: boolean
): boolean
	if ticket ~= nil then
		local allowed = LobbyRoomState.canAdmitToLaunchedRun(ticket, player.UserId)
		return allowed and currentCount < maxPlayers
	end
	return HostIdentity.canAdmit(currentCount, maxPlayers, player.UserId, game.PrivateServerOwnerId, ownerPresent)
end

function SurvivalLobbyBridge.Start(config: { [string]: any }, ticket: RunTicket?): BridgeHandle
	local roundState = getOrCreateFolder(ReplicatedStorage, "FNABKRoundState")
	local hostUserId = getOrCreateIntValue(roundState, "HostUserId", 0)
	if ticket ~= nil then
		hostUserId.Value = ticket.hostUserId
	end

	local roomCode = getOrCreateStringValue(roundState, "RoomCode", "")
	roomCode.Value = if ticket ~= nil then ticket.roomCode else ""

	local squadLocked = getOrCreateBoolValue(roundState, "SquadLocked", false)
	squadLocked.Value = (ticket ~= nil)

	local remotes = getOrCreateFolder(ReplicatedStorage, "FNABKRemotes")
	local returnToLobby = getOrCreateRemoteEvent(remotes, "ReturnToLobby")

	local lastReturnAt: { [Player]: number } = {}
	Players.PlayerRemoving:Connect(function(player: Player)
		lastReturnAt[player] = nil
	end)

	returnToLobby.OnServerEvent:Connect(function(player: Player)
		if player.Parent ~= Players then
			return
		end
		local now = os.clock()
		local prev = lastReturnAt[player]
		if prev ~= nil and (now - prev) < RETURN_COOLDOWN_SECONDS then
			return
		end
		lastReturnAt[player] = now

		local lobbyPlaceId = getLobbyPlaceId(config)
		if not RunService:IsStudio() and lobbyPlaceId > 0 then
			local ok, err = pcall(function()
				TeleportService:TeleportAsync(lobbyPlaceId, { player })
			end)
			if not ok then
				warn(string.format("[SurvivalLobbyBridge] TeleportAsync failed for %s: %s", player.Name, tostring(err)))
			end
		else
			print(string.format(
				"[SurvivalLobbyBridge] ReturnToLobby Studio dry-run for %s (lobbyPlaceId=%d, isStudio=%s)",
				player.Name,
				lobbyPlaceId,
				tostring(RunService:IsStudio())
			))
		end
	end)

	local ended = false
	local ticketKey = game.PrivateServerId

	local function markEnded()
		if ended then
			return
		end
		ended = true
		if ticket ~= nil and ticketKey ~= "" and not RunService:IsStudio() then
			ticket.status = "Ended"
			updateTicketInMemoryStore(ticketKey, "Ended", ticket, ENDED_TTL_SECONDS)
		end
	end

	if ticket ~= nil and ticketKey ~= "" and not RunService:IsStudio() then
		task.spawn(function()
			if not ended then
				ticket.status = "Running"
				updateTicketInMemoryStore(ticketKey, "Running", ticket, RUNNING_TTL_SECONDS)
			end
			while not ended do
				task.wait(RENEW_INTERVAL_SECONDS)
				if ended then
					break
				end
				updateTicketInMemoryStore(ticketKey, "Running", ticket, RUNNING_TTL_SECONDS)
			end
		end)
		game:BindToClose(markEnded)
	end

	return {
		MarkEnded = markEnded,
	}
end

return SurvivalLobbyBridge
