-- Leaving a live match: confirmation, keyboard shortcut, server membership and teammate continuity.
local Scenario = { title = "Salida voluntaria de una partida activa" }

function Scenario.run(sim)
    local a = sim:addPlayer("Sale")
    local b = sim:addPlayer("Sigue")
    sim:join(a, "red", "play")
    sim:join(b, "blue", "play")
    a.bot, b.bot = true, true
    sim:run(1)

    local coreSettings = sim.system.record(a.service("StarterGui")).world.coreSettings
    sim:check("leave: Roblox reset button remains disabled during an active match",
        coreSettings ~= nil and coreSettings.ResetButtonCallback == false)
    sim:check("leave: automatic character loading remains disabled", sim.server.service("Players").CharacterAutoLoads == false)

    local tab = sim:findGui(a, "LeaveMatchButton")
    sim:check("leave: compact L exit tab is visible during a match",
        tab ~= nil and tab.Visible and tab:FindFirstChild("KeyHint") ~= nil
            and tab.KeyHint.Text == "L")
    sim:check("leave: exit tab stays at the top-left edge away from the score panel",
        tab ~= nil and tab.Position.X.Offset == 12)
    local leaveLabel = tab and tab:FindFirstChild("Label")
    sim:check("leave: resting exit control exposes only the key hint",
        tab ~= nil and tab.Size.X.Offset == 38 and tab.ClipsDescendants == true
            and leaveLabel ~= nil and leaveLabel.TextTransparency >= 0.99)

    sim:fireOn(tab, "MouseEnter")
    sim:run(0.2)
    sim:check("leave: hover expands the tab and reveals its label",
        tab ~= nil and tab.Size.X.Offset >= 80 and leaveLabel.TextTransparency < 0.1)
    sim:fireOn(tab, "MouseLeave")
    sim:run(0.2)
    sim:check("leave: leaving the tab collapses it again",
        tab ~= nil and tab.Size.X.Offset == 38 and leaveLabel.TextTransparency >= 0.99)

    sim:fireOn(a.service("UserInputService"), "InputBegan", { KeyCode = sim.enum.KeyCode.L, UserInputType = sim.enum.UserInputType.Keyboard }, false)
    sim:run(0.25)
    local confirm = sim:findGui(a, "LeaveMatchConfirm")
    sim:check("leave: L opens the animated confirmation",
        confirm ~= nil and confirm.Visible and confirm.GroupTransparency < 1)
    sim:check("leave: opening the prompt does not leave the server match",
        a.serverPlayer:GetAttribute("SimpleSoccerInMatch") == true)

    sim:tap(a, "CancelLeaveMatch")
    sim:run(0.25)
    sim:check("leave: cancel keeps the player in the match",
        not confirm.Visible and a.serverPlayer:GetAttribute("SimpleSoccerInMatch") == true)

    sim:tap(a, "LeaveMatchButton")
    sim:run(0.25)
    sim:tap(a, "ConfirmLeaveMatch")
    local left = sim:waitUntil(8, function()
        return a.serverPlayer:GetAttribute("SimpleSoccerInMatch") == nil
    end)
    sim:check("leave: confirming releases the departing player's membership", left)
    sim:run(0.5)
    local backInHub = sim:waitUntil(8, function()
        return a.menu ~= nil and sim.system.record(a.menu.gui).destroyed ~= true
    end)
    sim:check("leave: the departing client returns to the Hub menu", backInHub)
    local returnNotice = a.menu and a.menu.hubStatus
    sim:check("leave: Hub confirms the voluntary departure",
        returnNotice ~= nil and string.find(returnNotice.Text, "SALISTE", 1, true) ~= nil,
        returnNotice and returnNotice.Text or "missing Hub notice")
    sim:check("leave: the other player remains in the same live match",
        b.serverPlayer:GetAttribute("SimpleSoccerInMatch") == true)

    local root = sim.server.service("ServerScriptService")
    local managerFolder = root:WaitForChild("SimpleSoccerServerCore")
    local Manager = sim.server.require(managerFolder:WaitForChild("MatchSessionManager"))
    local liveSession = Manager.Current:SessionOf(b.serverPlayer)
    sim:check("leave: the server frees only the departing slot",
        liveSession ~= nil and liveSession:SlotOf(a.serverPlayer) == nil
            and liveSession:SlotOf(b.serverPlayer) ~= nil)
    sim:screenshot(a, "01-regreso-al-hub")
    sim:screenshot(b, "02-companero-sigue")
end

return Scenario
