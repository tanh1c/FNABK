--!strict
-- Pure-Luau lobby room state machine and run ticket validation (no Roblox services or datatypes).

export type Privacy = "Public" | "Private" | "Friends"
export type RoomStatus = "Waiting" | "Launching" | "Launched"
export type TicketStatus = "Launching" | "Running" | "Ended"

export type Member = {
	userId: number,
	displayName: string,
	ready: boolean,
}

export type Room = {
	id: string,
	code: string,
	hostUserId: number,
	privacy: Privacy,
	maxPlayers: number,
	status: RoomStatus,
	padIndex: number?,
	members: { Member },
	createdAt: number,
}

export type RunTicket = {
	version: number,
	roomCode: string,
	hostUserId: number,
	privacy: Privacy,
	maxPlayers: number,
	lockedRoster: boolean,
	allowedUserIds: { number },
	status: TicketStatus,
	createdAt: number,
}

export type PublicSummary = {
	id: string,
	code: string,
	hostUserId: number,
	hostName: string,
	title: string,
	privacy: Privacy,
	memberCount: number,
	maxPlayers: number,
	status: RoomStatus,
	padIndex: number?,
}

local CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
local VALID_CODE_CHAR: { [string]: boolean } = {}
for i = 1, #CODE_ALPHABET do
	VALID_CODE_CHAR[string.sub(CODE_ALPHABET, i, i)] = true
end

local function isFiniteNumber(value: unknown): boolean
	if type(value) ~= "number" then
		return false
	end
	return value == value and math.abs(value) ~= math.huge
end

local function sanitizeDisplayName(raw: unknown, userId: number): string
	if type(raw) == "string" then
		local trimmed = string.match(raw, "^%s*(.-)%s*$")
		if trimmed ~= nil and #trimmed > 0 then
			return trimmed
		end
	end
	return "Player " .. tostring(userId)
end

local function normalizePrivacy(raw: unknown): Privacy
	if raw == "Private" then
		return "Private" :: Privacy
	elseif raw == "Friends" then
		return "Friends" :: Privacy
	end
	return "Public" :: Privacy
end

local function clampMaxPlayers(raw: unknown): number
	if isFiniteNumber(raw) then
		local n = math.floor(raw :: number)
		return math.clamp(n, 1, 4)
	end
	return 4
end

local function findMemberIndex(room: Room, userId: number): number?
	for index, member in room.members do
		if member.userId == userId then
			return index
		end
	end
	return nil
end

local LobbyRoomState = {}

function LobbyRoomState.isValidUserId(id: unknown): boolean
	if not isFiniteNumber(id) then
		return false
	end
	local num = id :: number
	return num ~= 0 and math.floor(num) == num
end

function LobbyRoomState.normalizeCode(raw: unknown): string
	if type(raw) ~= "string" then
		return ""
	end
	local trimmed = string.match(raw, "^%s*(.-)%s*$")
	if trimmed == nil then
		return ""
	end
	local upper = string.upper(trimmed)
	local suffix = ""
	if #upper == 7 and string.sub(upper, 1, 3) == "BK-" then
		suffix = string.sub(upper, 4, 7)
	elseif #upper == 6 and string.sub(upper, 1, 2) == "BK" then
		suffix = string.sub(upper, 3, 6)
	elseif #upper == 4 then
		suffix = upper
	else
		return ""
	end
	for i = 1, 4 do
		if not VALID_CODE_CHAR[string.sub(suffix, i, i)] then
			return ""
		end
	end
	return "BK-" .. suffix
end

function LobbyRoomState.generateRoomCode(seed: number, existingCodes: { [string]: boolean }?): string
	local state = if isFiniteNumber(seed) then math.floor(math.abs(seed)) % 4294967296 else 1
	if state == 0 then
		state = 1
	end
	local alphabetLen = #CODE_ALPHABET
	local maxAttempts = 2048
	for _ = 1, maxAttempts do
		local chars = table.create(4)
		for i = 1, 4 do
			-- Pure-Luau 32-bit LCG step (Numerical Recipes constants).
			state = (state * 1664525 + 1013904223) % 4294967296
			local idx = (bit32.rshift(state, 16) % alphabetLen) + 1
			chars[i] = string.sub(CODE_ALPHABET, idx, idx)
		end
		local candidate = "BK-" .. table.concat(chars)
		if existingCodes == nil or not existingCodes[candidate] then
			return candidate
		end
	end
	return "BK-AAAA"
end

function LobbyRoomState.createRoom(
	hostUserId: number,
	hostDisplayName: string,
	privacy: unknown,
	maxPlayers: unknown,
	code: string,
	now: number,
	padIndex: number?
): (Room?, string?)
	if not LobbyRoomState.isValidUserId(hostUserId) then
		return nil, "InvalidHostUserId"
	end
	local normalizedCode = LobbyRoomState.normalizeCode(code)
	if normalizedCode == "" then
		return nil, "InvalidCode"
	end
	local resolvedPrivacy: Privacy = normalizePrivacy(privacy)
	local resolvedMax = clampMaxPlayers(maxPlayers)
	local resolvedNow = if isFiniteNumber(now) then now else 0
	local resolvedPad: number? = if isFiniteNumber(padIndex) then math.floor(padIndex :: number) else nil
	local hostName = sanitizeDisplayName(hostDisplayName, hostUserId)

	local room: Room = {
		id = string.format("%s-%d-%d", normalizedCode, math.floor(resolvedNow), hostUserId),
		code = normalizedCode,
		hostUserId = hostUserId,
		privacy = resolvedPrivacy,
		maxPlayers = resolvedMax,
		status = "Waiting",
		padIndex = resolvedPad,
		members = {
			{
				userId = hostUserId,
				displayName = hostName,
				ready = true,
			},
		},
		createdAt = resolvedNow,
	}
	return room, nil
end

function LobbyRoomState.isMember(room: Room, userId: number): boolean
	return findMemberIndex(room, userId) ~= nil
end

function LobbyRoomState.joinRoom(
	room: Room,
	userId: number,
	displayName: string,
	suppliedCode: unknown,
	isFriendOfHost: boolean?
): (boolean, string?)
	if not LobbyRoomState.isValidUserId(userId) then
		return false, "InvalidUserId"
	end
	if room.status ~= "Waiting" then
		return false, "SquadLocked"
	end
	if LobbyRoomState.isMember(room, userId) then
		return false, "AlreadyInRoom"
	end
	if #room.members >= room.maxPlayers then
		return false, "RoomFull"
	end
	if room.privacy == "Private" then
		if LobbyRoomState.normalizeCode(suppliedCode) ~= room.code then
			return false, "InvalidCode"
		end
	elseif room.privacy == "Friends" then
		if isFriendOfHost ~= true then
			return false, "FriendsOnly"
		end
	end

	table.insert(room.members, {
		userId = userId,
		displayName = sanitizeDisplayName(displayName, userId),
		ready = false,
	})
	return true, nil
end

function LobbyRoomState.leaveRoom(room: Room, userId: number): (boolean, boolean)
	local index = findMemberIndex(room, userId)
	if index == nil then
		return false, #room.members == 0
	end
	table.remove(room.members, index)
	if #room.members == 0 then
		return true, true
	end
	if room.hostUserId == userId then
		room.hostUserId = room.members[1].userId
		room.members[1].ready = true
	end
	return true, false
end

function LobbyRoomState.kickMember(room: Room, actorId: number, targetId: number): (boolean, string?)
	if actorId ~= room.hostUserId then
		return false, "NotHost"
	end
	if room.status ~= "Waiting" then
		return false, "SquadLocked"
	end
	if targetId == actorId then
		return false, "CannotKickSelf"
	end
	local index = findMemberIndex(room, targetId)
	if index == nil then
		return false, "NotInRoom"
	end
	table.remove(room.members, index)
	return true, nil
end

function LobbyRoomState.setReady(room: Room, userId: number, ready: boolean): (boolean, string?)
	if room.status ~= "Waiting" then
		return false, "SquadLocked"
	end
	local index = findMemberIndex(room, userId)
	if index == nil then
		return false, "NotInRoom"
	end
	room.members[index].ready = ready == true
	return true, nil
end

function LobbyRoomState.canLaunch(room: Room, actorId: number?, allowUnready: boolean?): (boolean, string?)
	if room.status ~= "Waiting" then
		return false, "SquadLocked"
	end
	local count = #room.members
	if count < 1 then
		return false, "EmptyRoom"
	end
	if count > room.maxPlayers then
		return false, "RoomFull"
	end
	if actorId ~= nil then
		if actorId ~= room.hostUserId then
			return false, "NotHost"
		end
		if allowUnready ~= true then
			for _, member in room.members do
				if not member.ready then
					return false, "PlayersNotReady"
				end
			end
		end
	end
	return true, nil
end

function LobbyRoomState.markLaunching(room: Room): (boolean, string?)
	if room.status ~= "Waiting" then
		return false, "InvalidState"
	end
	room.status = "Launching"
	return true, nil
end

function LobbyRoomState.rollbackLaunch(room: Room): boolean
	if room.status ~= "Launching" then
		return false
	end
	room.status = "Waiting"
	return true
end

function LobbyRoomState.markLaunched(room: Room): boolean
	if room.status ~= "Launching" then
		return false
	end
	room.status = "Launched"
	return true
end

function LobbyRoomState.buildTicket(room: Room, now: number): RunTicket
	local allowed: { number } = table.create(#room.members)
	for i, member in room.members do
		allowed[i] = member.userId
	end
	local resolvedNow = if isFiniteNumber(now) then now else 0
	return {
		version = 1,
		roomCode = room.code,
		hostUserId = room.hostUserId,
		privacy = room.privacy,
		maxPlayers = room.maxPlayers,
		lockedRoster = true,
		allowedUserIds = allowed,
		status = "Launching",
		createdAt = resolvedNow,
	}
end

function LobbyRoomState.isValidTicket(ticket: unknown): boolean
	if type(ticket) ~= "table" then
		return false
	end
	local t = ticket :: { [string]: any }
	if t.version ~= 1 then
		return false
	end
	if type(t.roomCode) ~= "string" or LobbyRoomState.normalizeCode(t.roomCode) ~= t.roomCode or t.roomCode == "" then
		return false
	end
	if not LobbyRoomState.isValidUserId(t.hostUserId) then
		return false
	end
	if t.privacy ~= "Public" and t.privacy ~= "Private" and t.privacy ~= "Friends" then
		return false
	end
	if not isFiniteNumber(t.maxPlayers) then
		return false
	end
	local maxPlayers = t.maxPlayers :: number
	if math.floor(maxPlayers) ~= maxPlayers or maxPlayers < 1 or maxPlayers > 4 then
		return false
	end
	if type(t.lockedRoster) ~= "boolean" then
		return false
	end
	if type(t.allowedUserIds) ~= "table" then
		return false
	end
	local allowed = t.allowedUserIds :: { unknown }
	if #allowed < 1 or #allowed > maxPlayers then
		return false
	end
	for _, uid in allowed do
		if not LobbyRoomState.isValidUserId(uid) then
			return false
		end
	end
	if t.status ~= "Launching" and t.status ~= "Running" and t.status ~= "Ended" then
		return false
	end
	if not isFiniteNumber(t.createdAt) then
		return false
	end
	return true
end

function LobbyRoomState.canAdmitToLaunchedRun(ticket: RunTicket, userId: number): (boolean, string?)
	if ticket.status == "Ended" then
		return false, "RunEnded"
	end
	if not LobbyRoomState.isValidUserId(userId) then
		return false, "RosterLocked"
	end
	for _, allowedId in ticket.allowedUserIds do
		if allowedId == userId then
			return true, nil
		end
	end
	return false, "RosterLocked"
end

function LobbyRoomState.toPublicSummary(room: Room): PublicSummary
	local hostName = "Host"
	local hostIdx = findMemberIndex(room, room.hostUserId)
	if hostIdx ~= nil then
		hostName = room.members[hostIdx].displayName
	elseif #room.members > 0 then
		hostName = room.members[1].displayName
	end
	return {
		id = room.id,
		code = room.code,
		hostUserId = room.hostUserId,
		hostName = hostName,
		title = hostName .. "'s Squad",
		privacy = room.privacy,
		memberCount = #room.members,
		maxPlayers = room.maxPlayers,
		status = room.status,
		padIndex = room.padIndex,
	}
end

return LobbyRoomState
