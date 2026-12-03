--!strict
-- Entry script for the FNABK Central Lobby Hub place.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("FNABKShared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))

local LobbyCourtyardBuilder = require(script.Parent:WaitForChild("LobbyCourtyardBuilder"))
local LobbyRoomService = require(script.Parent:WaitForChild("LobbyRoomService"))

local maxLobbyPlayers = tonumber((GameConfig :: { [string]: any }).lobbyMaxPlayers) or 24
local padCount = tonumber((GameConfig :: { [string]: any }).lobbyPadCount) or 4

Players.PlayerAdded:Connect(function(player: Player)
	if #Players:GetPlayers() > maxLobbyPlayers then
		player:Kick("The Night Watch Lobby is currently full (" .. tostring(maxLobbyPlayers) .. " players max).")
	end
end)

local courtyard = LobbyCourtyardBuilder.Build(padCount)
LobbyRoomService.Start(GameConfig :: { [string]: any }, courtyard.pads)
