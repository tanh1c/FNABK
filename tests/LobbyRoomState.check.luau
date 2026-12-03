-- Pure-logic checks for LobbyRoomState (Sprint 14 lobby room state & run tickets).
local LobbyRoomState = require(game.ReplicatedStorage.FNABKShared.LobbyRoomState)

-- 1. isValidUserId
assert(LobbyRoomState.isValidUserId(1))
assert(LobbyRoomState.isValidUserId(12345))
assert(LobbyRoomState.isValidUserId(-1))
assert(LobbyRoomState.isValidUserId(-2))
assert(not LobbyRoomState.isValidUserId(0))
assert(not LobbyRoomState.isValidUserId(1.5))
assert(not LobbyRoomState.isValidUserId(0 / 0))
assert(not LobbyRoomState.isValidUserId(math.huge))
assert(not LobbyRoomState.isValidUserId("123"))
assert(not LobbyRoomState.isValidUserId(nil))

-- 2. normalizeCode
assert(LobbyRoomState.normalizeCode("bk-ab23") == "BK-AB23")
assert(LobbyRoomState.normalizeCode("  BKAB23 ") == "BK-AB23")
assert(LobbyRoomState.normalizeCode("ab23") == "BK-AB23")
assert(LobbyRoomState.normalizeCode("BK-I234") == "") -- I is excluded
assert(LobbyRoomState.normalizeCode("BK-O234") == "") -- O is excluded
assert(LobbyRoomState.normalizeCode("BK-0234") == "") -- 0 is excluded
assert(LobbyRoomState.normalizeCode("BK-1234") == "") -- 1 is excluded
assert(LobbyRoomState.normalizeCode("BK-AB2") == "")
assert(LobbyRoomState.normalizeCode("BK-AB234") == "")
assert(LobbyRoomState.normalizeCode(1234) == "")

-- 3. generateRoomCode
local code1 = LobbyRoomState.generateRoomCode(42)
assert(LobbyRoomState.normalizeCode(code1) == code1 and #code1 == 7)
local code2 = LobbyRoomState.generateRoomCode(42, { [code1] = true })
assert(code2 ~= code1 and LobbyRoomState.normalizeCode(code2) == code2)

-- 4. createRoom & clamping/defaults
local badRoom, badErr = LobbyRoomState.createRoom(0, "Zero", "Public", 4, "BK-AB23", 100)
assert(badRoom == nil and badErr == "InvalidHostUserId")

local badCodeRoom, badCodeErr = LobbyRoomState.createRoom(101, "Host", "Public", 4, "BAD!", 100)
assert(badCodeRoom == nil and badCodeErr == "InvalidCode")

local roomOpt, errOpt = LobbyRoomState.createRoom(-1, "StudioHost", "UnknownPrivacy", 99, "ab23", 1000, 2)
assert(roomOpt ~= nil and errOpt == nil)
local room = roomOpt :: LobbyRoomState.Room
assert(room.code == "BK-AB23")
assert(room.privacy == "Public")
assert(room.maxPlayers == 4)
assert(room.status == "Waiting")
assert(room.padIndex == 2)
assert(#room.members == 1 and room.members[1].userId == -1 and room.members[1].ready == true)

local clampedLow = LobbyRoomState.createRoom(10, "Solo", "Private", 0, "BK-CD34", 1000)
assert(clampedLow ~= nil and (clampedLow :: LobbyRoomState.Room).maxPlayers == 1)

-- 5. isMember & joinRoom (Public, Private, Friends, full, duplicate, locked)
assert(LobbyRoomState.isMember(room, -1))
assert(not LobbyRoomState.isMember(room, -2))

local okJoin, errJoin = LobbyRoomState.joinRoom(room, -1, "Dup", nil)
assert(not okJoin and errJoin == "AlreadyInRoom")

local okJoin2, errJoin2 = LobbyRoomState.joinRoom(room, -2, "Guest2", nil)
assert(okJoin2 and errJoin2 == nil)
assert(#room.members == 2 and room.members[2].ready == false)

-- Private room code checks
local privOpt = LobbyRoomState.createRoom(10, "PrivHost", "Private", 2, "BK-EF56", 2000)
assert(privOpt ~= nil)
local privRoom = privOpt :: LobbyRoomState.Room
local okPrivBad, errPrivBad = LobbyRoomState.joinRoom(privRoom, 20, "P2", "WRONG")
assert(not okPrivBad and errPrivBad == "InvalidCode")
local okPrivGood, errPrivGood = LobbyRoomState.joinRoom(privRoom, 20, "P2", "ef56")
assert(okPrivGood and errPrivGood == nil)
local okPrivFull, errPrivFull = LobbyRoomState.joinRoom(privRoom, 30, "P3", "BK-EF56")
assert(not okPrivFull and errPrivFull == "RoomFull")

-- Friends room checks
local frOpt = LobbyRoomState.createRoom(10, "FrHost", "Friends", 4, "BK-GH78", 2000)
assert(frOpt ~= nil)
local frRoom = frOpt :: LobbyRoomState.Room
local okFrNo, errFrNo = LobbyRoomState.joinRoom(frRoom, 21, "Stranger", nil, false)
assert(not okFrNo and errFrNo == "FriendsOnly")
local okFrYes, errFrYes = LobbyRoomState.joinRoom(frRoom, 22, "Pal", nil, true)
assert(okFrYes and errFrYes == nil)

-- 6. setReady & canLaunch (host vs pad auto-launch vs leader instant start)
local okLaunchNotReady, errNotReady = LobbyRoomState.canLaunch(room, -1)
assert(not okLaunchNotReady and errNotReady == "PlayersNotReady")
local okLaunchNotHost, errNotHost = LobbyRoomState.canLaunch(room, -2)
assert(not okLaunchNotHost and errNotHost == "NotHost")
local okLeaderInstant, errLeaderInstant = LobbyRoomState.canLaunch(room, -1, true)
assert(okLeaderInstant and errLeaderInstant == nil)
local okMemberInstant, errMemberInstant = LobbyRoomState.canLaunch(room, -2, true)
assert(not okMemberInstant and errMemberInstant == "NotHost")

-- Pad auto-launch (actorId == nil) ignores ready flags as long as #members >= 1
local okPadLaunch, errPadLaunch = LobbyRoomState.canLaunch(room, nil)
assert(okPadLaunch and errPadLaunch == nil)

local okSetBad, errSetBad = LobbyRoomState.setReady(room, 999, true)
assert(not okSetBad and errSetBad == "NotInRoom")
local okSetGood, errSetGood = LobbyRoomState.setReady(room, -2, true)
assert(okSetGood and errSetGood == nil)

local okLaunchHost, errLaunchHost = LobbyRoomState.canLaunch(room, -1)
assert(okLaunchHost and errLaunchHost == nil)

-- 7. kickMember
local okKickSelf, errKickSelf = LobbyRoomState.kickMember(room, -1, -1)
assert(not okKickSelf and errKickSelf == "CannotKickSelf")
local okKickNonHost, errKickNonHost = LobbyRoomState.kickMember(room, -2, -1)
assert(not okKickNonHost and errKickNonHost == "NotHost")
local okKickMissing, errKickMissing = LobbyRoomState.kickMember(room, -1, 999)
assert(not okKickMissing and errKickMissing == "NotInRoom")
local okKickOk, errKickOk = LobbyRoomState.kickMember(room, -1, -2)
assert(okKickOk and errKickOk == nil and #room.members == 1)

-- 8. leaveRoom & host promotion
assert(LobbyRoomState.joinRoom(room, -2, "NextHost", nil))
assert(LobbyRoomState.joinRoom(room, -3, "Third", nil))
local removedHost, isEmptyAfterHost = LobbyRoomState.leaveRoom(room, -1)
assert(removedHost and not isEmptyAfterHost)
assert(room.hostUserId == -2 and room.members[1].ready == true)

local removedMissing, isEmptyMissing = LobbyRoomState.leaveRoom(room, 999)
assert(not removedMissing and not isEmptyMissing)

LobbyRoomState.leaveRoom(room, -2)
local removedLast, isEmptyLast = LobbyRoomState.leaveRoom(room, -3)
assert(removedLast and isEmptyLast)

-- 9. markLaunching / rollbackLaunch / markLaunched & SquadLocked
local launchOpt = LobbyRoomState.createRoom(100, "Alpha", "Public", 4, "BK-JK23", 3000, 1)
assert(launchOpt ~= nil)
local launchRoom = launchOpt :: LobbyRoomState.Room
assert(LobbyRoomState.joinRoom(launchRoom, 200, "Beta", nil))
assert(LobbyRoomState.setReady(launchRoom, 200, true))

assert(not LobbyRoomState.rollbackLaunch(launchRoom))
assert(not LobbyRoomState.markLaunched(launchRoom))

local okMarkLaunching, errMarkLaunching = LobbyRoomState.markLaunching(launchRoom)
assert(okMarkLaunching and errMarkLaunching == nil and launchRoom.status == "Launching")

local okJoinLocked, errJoinLocked = LobbyRoomState.joinRoom(launchRoom, 300, "Late", nil)
assert(not okJoinLocked and errJoinLocked == "SquadLocked")
local okKickLocked, errKickLocked = LobbyRoomState.kickMember(launchRoom, 100, 200)
assert(not okKickLocked and errKickLocked == "SquadLocked")
local okReadyLocked, errReadyLocked = LobbyRoomState.setReady(launchRoom, 200, false)
assert(not okReadyLocked and errReadyLocked == "SquadLocked")
local okCanLaunchLocked, errCanLaunchLocked = LobbyRoomState.canLaunch(launchRoom, 100)
assert(not okCanLaunchLocked and errCanLaunchLocked == "SquadLocked")

assert(LobbyRoomState.rollbackLaunch(launchRoom) and launchRoom.status == "Waiting")
assert(LobbyRoomState.markLaunching(launchRoom))
assert(LobbyRoomState.markLaunched(launchRoom) and launchRoom.status == "Launched")
assert(not LobbyRoomState.rollbackLaunch(launchRoom))

-- 10. buildTicket, isValidTicket, canAdmitToLaunchedRun
local ticket = LobbyRoomState.buildTicket(launchRoom, 3050)
assert(ticket.version == 1 and ticket.lockedRoster == true and ticket.status == "Launching")
assert(#ticket.allowedUserIds == 2)
assert(LobbyRoomState.isValidTicket(ticket))
assert(not LobbyRoomState.isValidTicket({ version = 2 }))
assert(not LobbyRoomState.isValidTicket("invalid"))

local admit1, admitErr1 = LobbyRoomState.canAdmitToLaunchedRun(ticket, 100)
assert(admit1 and admitErr1 == nil)
local admit2, admitErr2 = LobbyRoomState.canAdmitToLaunchedRun(ticket, 200)
assert(admit2 and admitErr2 == nil)
local admit3, admitErr3 = LobbyRoomState.canAdmitToLaunchedRun(ticket, 999)
assert(not admit3 and admitErr3 == "RosterLocked")

ticket.status = "Ended"
local admitEnded, admitErrEnded = LobbyRoomState.canAdmitToLaunchedRun(ticket, 100)
assert(not admitEnded and admitErrEnded == "RunEnded")

-- 11. toPublicSummary
local summary = LobbyRoomState.toPublicSummary(launchRoom)
assert(summary.id == launchRoom.id)
assert(summary.code == "BK-JK23")
assert(summary.hostUserId == 100)
assert(summary.hostName == "Alpha")
assert(summary.title == "Alpha's Squad")
assert(summary.privacy == "Public")
assert(summary.memberCount == 2)
assert(summary.maxPlayers == 4)
assert(summary.status == "Launched")
assert(summary.padIndex == 1)

print("LobbyRoomState checks passed")
