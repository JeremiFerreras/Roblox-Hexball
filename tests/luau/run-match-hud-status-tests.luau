local MatchHudStatus = require("../../src/ReplicatedStorage/HaxballLab/MatchHudStatus")
local MatchTiming = require("../../src/ReplicatedStorage/HaxballLab/MatchTiming")

local theme = "redBlue"
local function teamName(team)
    if theme == "blackWhite" then
        return team == "red" and "NEGRO" or "BLANCO"
    end
    return team == "red" and "ROJO" or "AZUL"
end

local palette = {
    red = { 210, 80, 70 },
    blue = { 70, 110, 210 },
}
local clockStyle = {
    regular = { fill = "regular-fill", text = "regular-text", soft = "#AABBCC" },
    warning = { fill = "warning-fill", text = "warning-text", soft = "#DDEEFF" },
    overtime = { fill = "overtime-fill", text = "overtime-text", soft = "#112233" },
    final = { fill = "final-fill", text = "final-text", soft = "#445566" },
}
local labels = {
    redScoreLabel = { Text = "", TextColor3 = nil },
    blueScoreLabel = { Text = "", TextColor3 = nil },
    redTeamChip = { BackgroundColor3 = nil },
    blueTeamChip = { BackgroundColor3 = nil },
    clockPill = { BackgroundColor3 = nil },
    clockLabel = { Text = "", TextColor3 = nil },
    statusLabel = { Text = "" },
}
local timingConfig = MatchTiming.config({
    timeLimitSeconds = 240,
    overtimeSeconds = 40,
    restartSeconds = 3,
    mercyLead = 5,
})
local hud = MatchHudStatus.new({
    redScoreLabel = labels.redScoreLabel,
    blueScoreLabel = labels.blueScoreLabel,
    redTeamChip = labels.redTeamChip,
    blueTeamChip = labels.blueTeamChip,
    clockPill = labels.clockPill,
    clockLabel = labels.clockLabel,
    statusLabel = labels.statusLabel,
    teamName = teamName,
    colorFromRGB = function(r, g, b)
        return { r = r, g = g, b = b }
    end,
    matchTiming = MatchTiming,
    timingConfig = timingConfig,
    clockStyle = clockStyle,
})

local passed = 0
local function check(name, condition)
    assert(condition, "FAIL " .. name)
    passed += 1
    print("PASS " .. name)
end

local function state(phase, red, blue, elapsed, extra)
    local result = {
        matchPhase = phase,
        kickoffTeam = nil,
        winner = nil,
        lastGoal = nil,
        pauseTicksRemaining = 0,
        elapsedMatchTicks = elapsed,
        score = { red = red, blue = blue },
    }
    for key, value in pairs(extra or {}) do
        result[key] = value
    end
    return result
end

hud:refreshTheme(theme, palette)
check("initial theme sets names, colours and team chips",
    labels.redScoreLabel.Text == "ROJO  0"
    and labels.blueScoreLabel.Text == "0  AZUL"
    and labels.redScoreLabel.TextColor3 ~= nil
    and labels.redTeamChip.BackgroundColor3 ~= nil
    and labels.blueTeamChip.BackgroundColor3 ~= nil)

local playing = state("playing", 0, 0, 0)
check("playing snapshot sets neutral status and initial clock",
    hud:update(playing, theme) == "EN JUEGO"
    and labels.statusLabel.Text == "EN JUEGO"
    and string.find(labels.clockLabel.Text, "0:00", 1, true) == 1
    and labels.clockPill.BackgroundColor3 == clockStyle.regular.fill)

hud:update(state("playing", 1, 0, 60), theme)
check("score changes update only the scoreboard values",
    labels.redScoreLabel.Text == "ROJO  1"
    and labels.blueScoreLabel.Text == "0  AZUL")

hud:update(state("kickoff", 1, 0, 120, {
    kickoffTeam = "red",
    pauseTicksRemaining = 65,
}), theme)
check("kickoff status preserves the ceil-based countdown",
    hud:getStatus() == "SAQUE ROJO EN 2")

hud:update(state("goalPause", 1, 1, 180, {
    lastGoal = { team = "blue" },
}), theme)
check("goal pause identifies the last-goal team",
    hud:getStatus() == "¡GOL DEL AZUL!")

theme = "blackWhite"
hud:refreshTheme(theme, palette)
hud:update(state("playing", 1, 1, 240), theme)
check("black-white theme refreshes labels without losing score",
    labels.redScoreLabel.Text == "NEGRO  1"
    and labels.blueScoreLabel.Text == "1  BLANCO"
    and labels.redScoreLabel.TextColor3 ~= nil
    and labels.blueScoreLabel.TextColor3 ~= nil)

local overtime = state("playing", 2, 2, timingConfig.timeLimitTicks)
hud:update(overtime, theme)
check("tied full-time state enters golden-goal presentation",
    hud:getStatus() == "GOL DE ORO · EL PRIMERO GANA"
    and labels.clockPill.BackgroundColor3 == clockStyle.overtime.fill
    and string.find(labels.clockLabel.Text, "GOL DE ORO", 1, true) == 1)

local mercy = state("finished", 5, 0, 180 * 60, { winner = "red" })
hud:update(mercy, theme)
check("mercy finish keeps the winner and goleada copy",
    hud:getStatus() == "FINAL · GANA NEGRO POR GOLEADA"
    and labels.clockPill.BackgroundColor3 == clockStyle.final.fill)

local draw = state("finished", 3, 3, timingConfig.timeLimitTicks + timingConfig.overtimeTicks)
hud:update(draw, theme)
check("full-time golden-goal timeout remains a draw",
    hud:getStatus() == "FINAL · EMPATE")

print(string.format("MATCH_HUD_STATUS_TESTS_OK passed=%d", passed))
