--!strict
-- Authoritative lobby room, squad pad, and multi-place teleport service.
local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Shared = ReplicatedStorage:WaitForChild("FNABKShared")
local LobbyRoomState = require(Shared:WaitForChild("LobbyRoomState"))
local LobbyCourtyardBuilder = require(script.Parent:WaitForChild("LobbyCourtyardBuilder"))

type PadRefs = LobbyCourtyardBuilder.PadRefs
type Room = LobbyRoomState.Room

local RATE_LIMIT_SECONDS = 0.25
local STUDIO_DRY_RUN_SECONDS = 3
local LAUNCH_TIMEOUT_SECONDS = 15
local LAUNCHED_CODE_TTL_SECONDS = 300

local COLORS = {
	Open = Color3.fromRGB(34, 193, 168),
	Countdown = Color3.fromRGB(224, 164, 72),
	Launching = Color3.fromRGB(96, 232, 208),
	Locked = Color3.fromRGB(165, 108, 255),
}

local LobbyRoomService = {}

local function mapErrorMessage(code: string?): string
	if code == "SquadLocked" then
		return "This squad has already launched and its roster is locked."
	elseif code == "RoomFull" then
		return "This squad is already full."
	elseif code == "InvalidCode" then
		return "Invalid squad code."
	elseif code == "FriendsOnly" then
		return "Only friends of the host can join this squad."
	elseif code == "AlreadyInRoom" then
		return "You are already in this squad."
	elseif code == "NotHost" then
		return "Only the squad leader can do that."
	elseif code == "PlayersNotReady" or code == "MembersNotReady" then
		return "All squad members must be ready before launching."
	elseif code == "InvalidTarget" then
		return "Cannot kick that player."
	end
	return "Action could not be completed."
end

function LobbyRoomService.Start(config: { [string]: any }, pads: { PadRefs })
	local remotes = ReplicatedStorage:FindFirstChild("FNABKLobbyRemotes")
	if remotes then
		remotes:Destroy()
	end
	local remotesFolder = Instance.new("Folder")
	remotesFolder.Name = "FNABKLobbyRemotes"
	remotesFolder.Parent = ReplicatedStorage

	local actionRemote = Instance.new("RemoteEvent")
	actionRemote.Name = "LobbyAction"
	actionRemote.Parent = remotesFolder

	local stateRemote = Instance.new("RemoteEvent")
	stateRemote.Name = "LobbyState"
	stateRemote.Parent = remotesFolder

	local roomsById: { [string]: Room } = {}
	local roomByCode: { [string]: Room } = {}
	local playerRoomId: { [number]: string } = {}
	local padRoomId: { [number]: string } = {}
	local padCountdownEnd: { [number]: number } = {}
	local launchedCodes: { [string]: number } = {}
	local lastActionAt: { [number]: number } = {}
	local codeSeed = math.floor(os.clock() * 1000) + 17

	local padCountdownSeconds = tonumber(config.lobbyPadCountdownSeconds) or 15
	local survivalPlaceId = tonumber(config.survivalPlaceId) or 0
	local ticketTtlSeconds = tonumber(config.lobbyTicketTtlSeconds) or 3600
	local maxSquadSize = tonumber(config.maxPlayers) or 4

	local function getExistingCodesMap(): { [string]: boolean }
		local map: { [string]: boolean } = {}
		for code in pairs(roomByCode) do
			map[code] = true
		end
		return map
	end

	local function sendToast(player: Player, message: string, isError: boolean?)
		stateRemote:FireClient(player, {
			kind = "Toast",
			message = message,
			isError = isError == true,
		})
	end

	local function getPadRemaining(padIndex: number?): number?
		if not padIndex then
			return nil
		end
		local endsAt = padCountdownEnd[padIndex]
		if not endsAt then
			return nil
		end
		return math.max(0, math.ceil(endsAt - os.clock()))
	end

	local function buildSyncPayload(player: Player)
		local publicRooms = {}
		for _, room in pairs(roomsById) do
			if room.status == "Waiting" then
				local visible = (room.privacy == "Public")
				if not visible and room.privacy == "Friends" then
					if room.hostUserId == player.UserId then
						visible = true
					else
						local okFriend, resFriend = pcall(function()
							return player:IsFriendsWith(room.hostUserId)
						end)
						visible = okFriend and resFriend == true
					end
				end
				if visible then
					table.insert(publicRooms, LobbyRoomState.toPublicSummary(room))
				end
			end
		end
		table.sort(publicRooms, function(a, b)
			return a.title < b.title
		end)

		local myRoomSnapshot: any = nil
		local rId = playerRoomId[player.UserId]
		local myRoom = if rId then roomsById[rId] else nil
		if myRoom then
			local membersCopy = {}
			for _, m in ipairs(myRoom.members) do
				table.insert(membersCopy, {
					userId = m.userId,
					displayName = m.displayName,
					ready = m.ready,
				})
			end
			myRoomSnapshot = {
				id = myRoom.id,
				code = myRoom.code,
				hostUserId = myRoom.hostUserId,
				privacy = myRoom.privacy,
				maxPlayers = myRoom.maxPlayers,
				status = myRoom.status,
				padIndex = myRoom.padIndex,
				members = membersCopy,
				countdownRemaining = getPadRemaining(myRoom.padIndex),
			}
		end

		local padSummaries = {}
		for _, pad in ipairs(pads) do
			local pRoomId = padRoomId[pad.index]
			local pRoom = if pRoomId then roomsById[pRoomId] else nil
			table.insert(padSummaries, {
				index = pad.index,
				roomCode = if pRoom then pRoom.code else nil,
				memberCount = if pRoom then #pRoom.members else 0,
				maxPlayers = if pRoom then pRoom.maxPlayers else maxSquadSize,
				status = if pRoom then pRoom.status else "Open",
				countdown = getPadRemaining(pad.index),
			})
		end

		return {
			kind = "Sync",
			publicRooms = publicRooms,
			myRoom = myRoomSnapshot,
			pads = padSummaries,
		}
	end

	local function getLeaderName(room: Room): string
		for _, m in ipairs(room.members) do
			if m.userId == room.hostUserId then
				return m.displayName
			end
		end
		return if #room.members > 0 then room.members[1].displayName else "Leader"
	end

	local function updatePadVisuals()
		for _, pad in ipairs(pads) do
			local rId = padRoomId[pad.index]
			local room = if rId then roomsById[rId] else nil
			local light = pad.ring:FindFirstChild("PadLight")
			if not room then
				pad.titleLabel.Text = "DEPARTURE PAD " .. tostring(pad.index)
				pad.statusLabel.Text = string.format("OPEN (0/%d)", maxSquadSize)
				pad.ring.Color = COLORS.Open
				if light and light:IsA("PointLight") then
					light.Color = COLORS.Open
				end
			elseif room.status == "Waiting" then
				local rem = getPadRemaining(pad.index)
				local leaderName = getLeaderName(room)
				pad.titleLabel.Text = "DEPARTURE PAD " .. tostring(pad.index)
				if rem ~= nil then
					pad.statusLabel.Text = string.format("LEADER: %s • %d/%d (%ds)", leaderName, #room.members, room.maxPlayers, rem)
				else
					pad.statusLabel.Text = string.format("LEADER: %s • %d/%d", leaderName, #room.members, room.maxPlayers)
				end
				pad.ring.Color = COLORS.Countdown
				if light and light:IsA("PointLight") then
					light.Color = COLORS.Countdown
				end
			elseif room.status == "Launching" then
				pad.titleLabel.Text = "DEPARTURE PAD " .. tostring(pad.index)
				pad.statusLabel.Text = "LAUNCHING..."
				pad.ring.Color = COLORS.Launching
				if light and light:IsA("PointLight") then
					light.Color = COLORS.Launching
				end
			else
				pad.titleLabel.Text = "DEPARTURE PAD " .. tostring(pad.index)
				pad.statusLabel.Text = "LAUNCHED [LOCKED]"
				pad.ring.Color = COLORS.Locked
				if light and light:IsA("PointLight") then
					light.Color = COLORS.Locked
				end
			end
		end
	end

	local function broadcastAll()
		updatePadVisuals()
		for _, player in ipairs(Players:GetPlayers()) do
			stateRemote:FireClient(player, buildSyncPayload(player))
		end
	end

	local function cleanupRoom(room: Room)
		roomsById[room.id] = nil
		roomByCode[room.code] = nil
		if room.padIndex and padRoomId[room.padIndex] == room.id then
			padRoomId[room.padIndex] = nil
			padCountdownEnd[room.padIndex] = nil
		end
		for _, m in ipairs(room.members) do
			if playerRoomId[m.userId] == room.id then
				playerRoomId[m.userId] = nil
			end
		end
	end

	local function removePlayerFromCurrentRoom(userId: number): boolean
		local rId = playerRoomId[userId]
		if not rId then
			return true
		end
		local room = roomsById[rId]
		if not room then
			playerRoomId[userId] = nil
			return true
		end
		if room.status ~= "Waiting" then
			return false
		end
		local removed, isEmpty = LobbyRoomState.leaveRoom(room, userId)
		if removed then
			playerRoomId[userId] = nil
			if isEmpty then
				cleanupRoom(room)
			end
		end
		return removed
	end

	local function hasAnyMemberPresent(room: Room): boolean
		for _, m in ipairs(room.members) do
			local plr = Players:GetPlayerByUserId(m.userId)
			if plr and plr.Parent == Players then
				return true
			end
		end
		return false
	end

	local function rollbackLaunchingRoom(room: Room, message: string)
		LobbyRoomState.rollbackLaunch(room)
		for _, m in ipairs(room.members) do
			local plr = Players:GetPlayerByUserId(m.userId)
			if plr and plr.Parent == Players then
				stateRemote:FireClient(plr, { kind = "Deploying", deploying = false })
				sendToast(plr, message, true)
			end
		end
		broadcastAll()
	end

	local function launchRoom(room: Room, actorId: number?)
		local okCan, errCan = LobbyRoomState.canLaunch(room, actorId, true)
		if not okCan then
			if actorId then
				local actor = Players:GetPlayerByUserId(actorId)
				if actor then
					sendToast(actor, mapErrorMessage(errCan), true)
				end
			end
			return
		end

		local okMark = LobbyRoomState.markLaunching(room)
		if not okMark then
			return
		end
		if room.padIndex then
			padCountdownEnd[room.padIndex] = nil
		end

		local memberPlayers: { Player } = {}
		local rosterNames: { string } = {}
		for _, m in ipairs(room.members) do
			table.insert(rosterNames, m.displayName)
			local plr = Players:GetPlayerByUserId(m.userId)
			if plr then
				table.insert(memberPlayers, plr)
				stateRemote:FireClient(plr, {
					kind = "Deploying",
					deploying = true,
				})
			end
		end
		broadcastAll()

		if RunService:IsStudio() or survivalPlaceId <= 0 then
			task.spawn(function()
				task.wait(STUDIO_DRY_RUN_SECONDS)
				if roomsById[room.id] ~= room then
					return
				end
				LobbyRoomState.markLaunched(room)
				broadcastAll()
				for _, plr in ipairs(memberPlayers) do
					if plr.Parent == Players then
						stateRemote:FireClient(plr, {
							kind = "DryRunLaunched",
							deploying = false,
							message = string.format(
								"Studio Dry-Run: Squad [%s] launched (%s).",
								room.code,
								table.concat(rosterNames, ", ")
							),
							dryRun = {
								roomCode = room.code,
								rosterNames = rosterNames,
							},
						})
					end
				end
				cleanupRoom(room)
				broadcastAll()
			end)
			return
		end

		task.spawn(function()
			local okReserve, accessCode, privateServerId = pcall(function()
				return TeleportService:ReserveServer(survivalPlaceId)
			end)
			if not okReserve or type(accessCode) ~= "string" or type(privateServerId) ~= "string" then
				warn(string.format(
					"[FNABK][Lobby] ReserveServer failed for squad %s (placeId=%d): %s",
					room.code,
					survivalPlaceId,
					tostring(accessCode)
				))
				rollbackLaunchingRoom(room, "Teleport reservation failed. Please try again.")
				return
			end

			local ticket = LobbyRoomState.buildTicket(room, os.time())
			local okStore, storeErr = pcall(function()
				local hashMap = MemoryStoreService:GetHashMap("FNABK_RunTickets")
				hashMap:SetAsync(privateServerId, ticket, ticketTtlSeconds)
			end)
			if not okStore then
				warn(string.format(
					"[FNABK][Lobby] MemoryStore SetAsync failed for squad %s: %s",
					room.code,
					tostring(storeErr)
				))
				rollbackLaunchingRoom(room, "Could not register squad run ticket. Please try again.")
				return
			end

			local options = Instance.new("TeleportOptions")
			options.ReservedServerAccessCode = accessCode

			local okTeleport, teleportErr = pcall(function()
				TeleportService:TeleportAsync(survivalPlaceId, memberPlayers, options)
			end)
			if not okTeleport then
				warn(string.format(
					"[FNABK][Lobby] TeleportAsync failed for squad %s: %s",
					room.code,
					tostring(teleportErr)
				))
				rollbackLaunchingRoom(room, "Teleport failed to start. Squad launch rolled back.")
				return
			end

			-- Keep room.status == "Launching" while teleport is in flight so TeleportInitFailed can roll back.
			task.delay(LAUNCH_TIMEOUT_SECONDS, function()
				if roomsById[room.id] ~= room or room.status ~= "Launching" then
					return
				end
				if not hasAnyMemberPresent(room) then
					launchedCodes[room.code] = os.clock()
					LobbyRoomState.markLaunched(room)
					cleanupRoom(room)
					broadcastAll()
				else
					warn(string.format("[FNABK][Lobby] Launch watchdog timed out for squad %s", room.code))
					rollbackLaunchingRoom(room, "Teleport timed out. Please try launching again.")
				end
			end)
		end)
	end

	TeleportService.TeleportInitFailed:Connect(function(player: Player, result: Enum.TeleportResult, errorMessage: string)
		warn(string.format(
			"[FNABK][Lobby] TeleportInitFailed for %s (%s): %s",
			player.Name,
			tostring(result),
			errorMessage
		))
		local rId = playerRoomId[player.UserId]
		local room = if rId then roomsById[rId] else nil
		if room and room.status == "Launching" then
			rollbackLaunchingRoom(room, "Teleport failed: " .. errorMessage)
		end
	end)

	local function createRoomForPlayer(player: Player, privacy: unknown, maxPlayers: unknown, padIndex: number?): Room?
		if not removePlayerFromCurrentRoom(player.UserId) then
			sendToast(player, "Cannot leave a squad while it is launching.", true)
			return nil
		end
		codeSeed += 1
		local code = LobbyRoomState.generateRoomCode(codeSeed, getExistingCodesMap())
		local room, err = LobbyRoomState.createRoom(
			player.UserId,
			player.DisplayName,
			privacy,
			maxPlayers or maxSquadSize,
			code,
			os.time(),
			padIndex
		)
		if not room then
			sendToast(player, mapErrorMessage(err), true)
			return nil
		end
		roomsById[room.id] = room
		roomByCode[room.code] = room
		playerRoomId[player.UserId] = room.id
		if padIndex then
			padRoomId[padIndex] = room.id
			padCountdownEnd[padIndex] = os.clock() + padCountdownSeconds
		end
		return room
	end

	local function joinTargetRoom(player: Player, room: Room?, suppliedCode: unknown)
		if not room then
			sendToast(player, "Squad not found.", true)
			return
		end
		if room.status ~= "Waiting" then
			sendToast(player, mapErrorMessage("SquadLocked"), true)
			return
		end
		if playerRoomId[player.UserId] == room.id then
			sendToast(player, mapErrorMessage("AlreadyInRoom"), true)
			return
		end
		if not removePlayerFromCurrentRoom(player.UserId) then
			sendToast(player, "Cannot switch squads while launching.", true)
			return
		end

		local isFriend = false
		if room.privacy == "Friends" and player.UserId ~= room.hostUserId then
			local okFriend, result = pcall(function()
				return player:IsFriendsWith(room.hostUserId)
			end)
			isFriend = okFriend and result == true
		end

		local okJoin, errJoin = LobbyRoomState.joinRoom(room, player.UserId, player.DisplayName, suppliedCode, isFriend)
		if not okJoin then
			sendToast(player, mapErrorMessage(errJoin), true)
			return
		end
		playerRoomId[player.UserId] = room.id
		if room.padIndex and #room.members >= room.maxPlayers then
			local existing = padCountdownEnd[room.padIndex]
			local capped = os.clock() + 3
			padCountdownEnd[room.padIndex] = if existing then math.min(existing, capped) else capped
		end
		broadcastAll()
	end

	local function handleTogglePad(player: Player, padIndex: number)
		if padIndex < 1 or padIndex > #pads then
			return
		end
		local existingRoomId = padRoomId[padIndex]
		local existingRoom = if existingRoomId then roomsById[existingRoomId] else nil

		if existingRoom and playerRoomId[player.UserId] == existingRoom.id then
			if not removePlayerFromCurrentRoom(player.UserId) then
				sendToast(player, "Cannot leave a squad while it is launching.", true)
				return
			end
			broadcastAll()
			return
		end

		if existingRoom then
			joinTargetRoom(player, existingRoom, nil)
		else
			local created = createRoomForPlayer(player, "Public", maxSquadSize, padIndex)
			if created then
				broadcastAll()
			end
		end
	end

	for _, pad in ipairs(pads) do
		pad.prompt.Triggered:Connect(function(player: Player)
			local now = os.clock()
			if lastActionAt[player.UserId] and (now - lastActionAt[player.UserId]) < RATE_LIMIT_SECONDS then
				return
			end
			lastActionAt[player.UserId] = now
			handleTogglePad(player, pad.index)
		end)
	end

	actionRemote.OnServerEvent:Connect(function(player: Player, payload: unknown)
		if type(payload) ~= "table" then
			return
		end
		local now = os.clock()
		local action = (payload :: { [string]: any }).action
		if action ~= "RequestSync" then
			if lastActionAt[player.UserId] and (now - lastActionAt[player.UserId]) < RATE_LIMIT_SECONDS then
				return
			end
			lastActionAt[player.UserId] = now
		end

		local data = payload :: { [string]: any }
		if action == "RequestSync" then
			stateRemote:FireClient(player, buildSyncPayload(player))
		elseif action == "CreateRoom" then
			local created = createRoomForPlayer(player, data.privacy, data.maxPlayers, nil)
			if created then
				broadcastAll()
			end
		elseif action == "JoinRoom" then
			local rId = if type(data.roomId) == "string" then data.roomId else ""
			joinTargetRoom(player, roomsById[rId], nil)
		elseif action == "JoinByCode" then
			local normalized = LobbyRoomState.normalizeCode(data.code)
			if normalized == "" then
				sendToast(player, "Enter a valid 4-character code (e.g. BK-7X4Q).", true)
				return
			end
			local launchedAt = launchedCodes[normalized]
			if roomByCode[normalized] == nil and launchedAt ~= nil then
				if (os.clock() - launchedAt) <= LAUNCHED_CODE_TTL_SECONDS then
					sendToast(player, mapErrorMessage("SquadLocked"), true)
					return
				end
				launchedCodes[normalized] = nil
			end
			joinTargetRoom(player, roomByCode[normalized], normalized)
		elseif action == "LeaveRoom" then
			if not removePlayerFromCurrentRoom(player.UserId) then
				sendToast(player, "Cannot leave a squad while it is launching.", true)
				return
			end
			broadcastAll()
		elseif action == "KickMember" then
			local rId = playerRoomId[player.UserId]
			local room = if rId then roomsById[rId] else nil
			local targetId = tonumber(data.targetUserId)
			if not room or not targetId then
				return
			end
			local okKick, errKick = LobbyRoomState.kickMember(room, player.UserId, targetId)
			if not okKick then
				sendToast(player, mapErrorMessage(errKick), true)
				return
			end
			playerRoomId[targetId] = nil
			local kickedPlayer = Players:GetPlayerByUserId(targetId)
			if kickedPlayer then
				sendToast(kickedPlayer, "You were removed from the squad.", true)
			end
			broadcastAll()
		elseif action == "SetReady" then
			local rId = playerRoomId[player.UserId]
			local room = if rId then roomsById[rId] else nil
			if not room then
				return
			end
			local readyVal = data.ready == true
			local okReady, errReady = LobbyRoomState.setReady(room, player.UserId, readyVal)
			if not okReady then
				sendToast(player, mapErrorMessage(errReady), true)
				return
			end
			broadcastAll()
		elseif action == "LaunchRoom" then
			local rId = playerRoomId[player.UserId]
			local room = if rId then roomsById[rId] else nil
			if not room then
				return
			end
			launchRoom(room, player.UserId)
		elseif action == "TogglePad" then
			local padIndex = tonumber(data.padIndex)
			if padIndex then
				handleTogglePad(player, math.floor(padIndex))
			end
		end
	end)

	Players.PlayerAdded:Connect(function(player: Player)
		task.defer(function()
			if player.Parent == Players then
				stateRemote:FireClient(player, buildSyncPayload(player))
			end
		end)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		lastActionAt[player.UserId] = nil
		local rId = playerRoomId[player.UserId]
		local room = if rId then roomsById[rId] else nil
		if room and room.status == "Waiting" then
			removePlayerFromCurrentRoom(player.UserId)
			broadcastAll()
		elseif room and room.status == "Launching" then
			playerRoomId[player.UserId] = nil
			task.defer(function()
				if roomsById[room.id] == room and room.status == "Launching" and not hasAnyMemberPresent(room) then
					launchedCodes[room.code] = os.clock()
					LobbyRoomState.markLaunched(room)
					cleanupRoom(room)
					broadcastAll()
				end
			end)
		else
			playerRoomId[player.UserId] = nil
		end
	end)

	-- 1 Hz pad countdown tick
	task.spawn(function()
		while true do
			task.wait(1)
			local changed = false
			local now = os.clock()
			for _, pad in ipairs(pads) do
				local rId = padRoomId[pad.index]
				local room = if rId then roomsById[rId] else nil
				local endsAt = padCountdownEnd[pad.index]
				if room and room.status == "Waiting" and endsAt then
					changed = true
					if now >= endsAt then
						launchRoom(room, nil)
					end
				end
			end
			if changed then
				broadcastAll()
			end
		end
	end)

	broadcastAll()
end

return LobbyRoomService
