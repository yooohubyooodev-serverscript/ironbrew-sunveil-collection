-- Sample Luau Module
local Players = game:GetService("Players")

local function greetPlayer(targetPlayer: Player)
    local welcomeMessage = "Welcome to the server, " .. targetPlayer.Name
    print(welcomeMessage)
    return true
end

local isReady = true
if isReady then
    greetPlayer(Players.LocalPlayer)
end
