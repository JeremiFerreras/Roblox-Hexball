-- Match HUD presentation state: scoreboard names/scores, timer and match-status copy.
-- Rules are injected from MatchTiming; this module does not own or change match state.
local MatchHudStatus = {}
MatchHudStatus.__index = MatchHudStatus

function MatchHudStatus.new(options)
    assert(type(options) == "table", "MatchHudStatus options are required")
    for _, key in ipairs({
        "redScoreLabel", "blueScoreLabel", "redTeamChip", "blueTeamChip",
        "clockPill", "clockLabel", "statusLabel", "teamName",
        "matchTiming", "timingConfig", "clockStyle", "colorFromRGB",
    }) do
        assert(options[key] ~= nil, "MatchHudStatus missing " .. key)
    end
    assert(type(options.teamName) == "function", "teamName must be a function")
    assert(type(options.colorFromRGB) == "function", "colorFromRGB must be a function")

    return setmetatable({
        options = options,
        shownRed = nil,
        shownBlue = nil,
        shownPhase = nil,
        shownTeam = nil,
        shownSeconds = nil,
        shownDetail = nil,
        shownTheme = nil,
        clockSecond = nil,
        clockPhase = nil,
        clockTied = nil,
        clockOvertime = false,
        status = "",
    }, MatchHudStatus)
end

-- Refresh names, team colours and chips after the room/map theme changes.
function MatchHudStatus:refreshTheme(theme, palette)
    local options = self.options
    local teamName = options.teamName
    options.redScoreLabel.Text = string.format("%s  %d", teamName("red"), self.shownRed or 0)
    options.blueScoreLabel.Text = string.format("%d  %s", self.shownBlue or 0, teamName("blue"))

    if theme == "blackWhite" then
        -- Keep the black side legible on the dark scoreboard while retaining its identity.
        options.redScoreLabel.TextColor3 = options.colorFromRGB(198, 205, 197)
        options.blueScoreLabel.TextColor3 = options.colorFromRGB(245, 247, 240)
    else
        options.redScoreLabel.TextColor3 = options.colorFromRGB(213, 139, 128)
        options.blueScoreLabel.TextColor3 = options.colorFromRGB(143, 172, 210)
    end

    local redRgb, blueRgb = palette.red, palette.blue
    options.redTeamChip.BackgroundColor3 = options.colorFromRGB(redRgb[1], redRgb[2], redRgb[3])
    options.blueTeamChip.BackgroundColor3 = options.colorFromRGB(blueRgb[1], blueRgb[2], blueRgb[3])
end

local function matchStatusText(teamName, phase, team, seconds, detail)
    local name = team and teamName(team)
    if phase == "finished" then
        if not name then
            return "FINAL · EMPATE"
        end
        return "FINAL · GANA " .. name .. (detail == "mercy" and " POR GOLEADA" or "")
    elseif phase == "goalPause" then
        return name and ("¡GOL DEL " .. name .. "!") or "¡GOL!"
    elseif phase == "kickoff" then
        return string.format("SAQUE %s EN %d", name or "-", seconds)
    end
    if detail == "overtime" then
        return "GOL DE ORO · EL PRIMERO GANA"
    end
    return name and ("SACA " .. name) or "EN JUEGO"
end

-- Called once per accepted/rendered snapshot. UI properties only change when their visible
-- values change, matching the previous SimpleSoccerClient update cadence.
function MatchHudStatus:update(state, theme)
    local options = self.options
    local phase = state.matchPhase
    local team = state.kickoffTeam
    if phase == "finished" then
        team = state.winner
    elseif phase == "goalPause" then
        team = state.lastGoal and state.lastGoal.team
    end

    local seconds = phase == "kickoff" and math.ceil(state.pauseTicksRemaining / 60) or 0
    local elapsed = state.elapsedMatchTicks or 0
    local second = elapsed // 60
    local tied = state.score.red == state.score.blue

    if second ~= self.clockSecond or phase ~= self.clockPhase or tied ~= self.clockTied then
        self.clockSecond, self.clockPhase, self.clockTied = second, phase, tied
        local clock = options.matchTiming.clock(elapsed, phase, state.score, options.timingConfig)
        self.clockOvertime = clock.overtime
        local style = options.clockStyle[clock.mode]
        options.clockPill.BackgroundColor3 = style.fill
        options.clockLabel.TextColor3 = style.text
        options.clockLabel.Text = clock.suffix ~= ""
            and string.format('%s <font size="14" color="%s">%s</font>', clock.main, style.soft, clock.suffix)
            or clock.main
    end

    -- A finished match ended by the mercy rule if time was still left on the clock.
    local detail = nil
    if phase == "finished" and elapsed < options.timingConfig.timeLimitTicks then
        detail = "mercy"
    elseif phase ~= "finished" and self.clockOvertime then
        detail = "overtime"
    end

    if phase ~= self.shownPhase or team ~= self.shownTeam or seconds ~= self.shownSeconds
        or detail ~= self.shownDetail or theme ~= self.shownTheme then
        self.shownPhase, self.shownTeam, self.shownSeconds = phase, team, seconds
        self.shownDetail, self.shownTheme = detail, theme
        self.status = matchStatusText(options.teamName, phase, team, seconds, detail)
        options.statusLabel.Text = self.status
    end

    if state.score.red ~= self.shownRed then
        self.shownRed = state.score.red
        options.redScoreLabel.Text = string.format("%s  %d", options.teamName("red"), self.shownRed)
    end
    if state.score.blue ~= self.shownBlue then
        self.shownBlue = state.score.blue
        options.blueScoreLabel.Text = string.format("%d  %s", self.shownBlue, options.teamName("blue"))
    end

    return self.status
end

function MatchHudStatus:getStatus()
    return self.status
end

return MatchHudStatus
