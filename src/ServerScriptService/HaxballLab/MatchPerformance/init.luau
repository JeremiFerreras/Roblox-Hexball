-- Server-authoritative match scoring. Points are per match, never lifetime totals.
local Performance = {}
Performance.__index = Performance

Performance.Points = {
    Goal = 125,
    DirectAssist = 65,
    IndirectAssist = 45,
    PreAssist = 25,
    KeyPass = 15,
    ProgressivePass = 9,
    SwitchPass = 8,
    Interception = 18,
    OwnGoal = -50,
    DangerousLoss = -12,
    CriticalLoss = -18,
    Recovery = 8,
    KeyCut = 28,
    DecisiveSave = 40,
    WonTackle = 12,
    Clearance = 5,
    ProgressiveCarry = 7,
    ShotOnTarget = 8,
}

-- Rewards are based on the match's final points, with additive achievement bonuses.
-- Percentages stack; the own-goal deduction applies once per match.
function Performance.CalculateMoney(record, context)
    record = record or {}
    context = context or {}
    local points = math.max(0, tonumber(record.points) or 0)
    local base = points / 4 + (record.playedFullMatch == true and 80 or 0)
    local bonusPercent = 0
    local penaltyPercent = 0

    if context.won == true then bonusPercent += 0.15 end
    if context.isMvp == true then bonusPercent += 0.10 end
    if (record.goals or 0) >= 1 then bonusPercent += 0.05 end
    if (record.assists or 0) > 1 then bonusPercent += 0.03 end
    if (record.preAssists or 0) >= 1 then bonusPercent += 0.02 end
    if (record.passes or 0) >= 5 then bonusPercent += 0.02 end
    if (record.interceptions or 0) >= 2 then bonusPercent += 0.03 end
    if (record.defensiveActions or 0) >= 2 then bonusPercent += 0.02 end
    if (record.keyPasses or 0) >= 1 then bonusPercent += 0.02 end
    if (record.recoveries or 0) >= 2 then bonusPercent += 0.01 end
    if (record.progressiveCarries or 0) >= 2 then bonusPercent += 0.01 end
    if (record.ownGoals or 0) >= 1 then penaltyPercent = 0.12 end

    local multiplier = math.max(0, 1 + bonusPercent - penaltyPercent)
    local earned = math.floor(base * multiplier + 0.5)
    return earned, {
        base = base,
        bonusPercent = bonusPercent,
        penaltyPercent = penaltyPercent,
        multiplier = multiplier,
    }
end

-- Distance a disc covers per tick at full speed on the default profile (acceleration 0.1, damping 0.96).
Performance.RunSpeedPerTick = 2.4

-- Thresholds of the rating metrics that are not points: movement, beaten rivals and body duels.
Performance.Contest = {
    -- Movement: a gap of more than this many ticks, or a jump faster than this per tick, is a reset or a
    -- teleport (kickoff, rejoin), never running.
    MaxSampleGapTicks = 5,
    MaxSpeedPerTick = 6,
    -- Body duels: a contact between rivals counts when it happens beside the ball carrier, and is settled
    -- once DuelWindowTicks have passed by looking at who has the ball.
    CarrierBallRange = 60,
    DuelWindowTicks = 48,
    DuelCooldownTicks = 90,
    DuelKeepRange = 90,
    -- Beating a rival: he was within DribbleRange and level or ahead; he ends up DribbleBeatDistance behind.
    DribbleRange = 45,
    DribbleBeatDistance = 25,
    DribbleControlRange = 70,
    DribbleWindowTicks = 150,
    DribbleCooldownTicks = 180,
    DribbleTouchTicks = 60,
    -- Moving: faster than this per tick counts as being on the move (idling and nudging do not).
    MovingSpeedPerTick = 0.3,
    -- Positioning: standing this far towards the rival goal (world units from the centre) counts as the attack.
    AttackZoneX = 120,
    -- Long shots: an on-target shot taken from further than this from the goal line (the detector's reach is 250).
    LongShotDistance = 150,
}

local function magnitude(x, y)
    return math.sqrt((x or 0) * (x or 0) + (y or 0) * (y or 0))
end

local function playerSlotForBallContact(event, ballId)
    if event.kind ~= "discContact" then
        return nil
    end
    if event.discA == ballId and type(event.discB) == "number" then
        return event.discB
    elseif event.discB == ballId and type(event.discA) == "number" then
        return event.discA
    end
    return nil
end

function Performance.new(profile, options)
    assert(type(profile) == "table" and type(profile.Goals) == "table", "stadium goal profile is required")
    options = options or {}
    return setmetatable({
        profile = profile,
        tickRate = options.tickRate or 60,
        records = {},
        slotUsers = {},
        pendingPass = nil,
        pendingShot = nil,
        passChain = {},
        lastPossessionTeam = nil,
        lastPossessionSlot = nil,
        -- Furthest confirmed forward point reached during the current possession.
        -- Passing back to the same teammate cannot mint points again.
        possessionFrontier = nil,
        -- Where, when and how the current possessor last touched the ball. A turnover is judged at that
        -- moment (not where the player stands later) and only if the rival wins it soon enough.
        lastPossessionX = nil,
        lastPossessionTick = nil,
        lastPossessionSafe = false, -- last touch was a clearance or a shot: giving it away is not a loss
        lastKickTick = nil,
        lastShot = nil, -- last on-target shot { slot, userId, team, tick } while it can still be credited
        dribbles = {},
        cooldowns = {},
        awardSequence = 0,
        anchors = {},        -- slot -> { x, y, tick }: last accepted position, for movement
        touchTicks = {},     -- slot -> tick of its last touch of the ball
        duels = {},          -- "a:b" -> open body duel
        duelCooldowns = {},  -- "a:b" -> tick when the pair may duel again
        challenges = {},     -- "carrier:rival" -> open attempt to beat a rival
        challengeCooldowns = {},
    }, Performance)
end

function Performance:RegisterPlayer(userId, name, displayName, slot, team, isBot, playedFullMatch)
    if type(userId) ~= "number" or type(slot) ~= "number" then
        return false
    end
    if team ~= "red" and team ~= "blue" then
        return false
    end
    local record = self.records[userId]
    if not record then
        record = {
            userId = userId,
            name = tostring(name or "Jugador"),
            displayName = tostring(displayName or name or "Jugador"),
            slot = slot,
            team = team,
            isBot = isBot == true,
            points = 0,
            goals = 0,
            ownGoals = 0,
            losses = 0,
            assists = 0,
            preAssists = 0,
            passes = 0,
            passesCompleted = 0, -- todo pase que llega a un compañero (solo para Precisión)
            passesFailed = 0,    -- todo pase que se queda un rival
            shotsOnTarget = 0,
            interceptions = 0,
            defensiveActions = 0,
            keyPasses = 0,
            recoveries = 0,
            progressiveCarries = 0,
            -- Rating inputs (see RatingInputs); not part of the points or of the snapshot.
            activeTicks = 0,
            distance = 0,
            dribblesWon = 0,
            dribblesLost = 0,
            duelsWon = 0,
            duelsLost = 0,
            movingTicks = 0,
            possessionTicks = 0, -- ticks the player's team had the ball
            attackTicks = 0,     -- ... of which the player stood in the attacking zone
            longShotsOnTarget = 0,
            longGoals = 0,
            shotPowerSum = 0,    -- ball speed right after each on-target shot
            playedFullMatch = playedFullMatch == true,
        }
        self.records[userId] = record
    else
        record.name = tostring(name or record.name)
        record.displayName = tostring(displayName or name or record.displayName)
        record.slot = slot
        record.team = team
        record.isBot = isBot == true
    end
    self.slotUsers[slot] = userId
    return true
end

function Performance:UnregisterSlot(slot, userId, removeRecord)
    local ownsSlot = self.slotUsers[slot] == userId
    if ownsSlot then
        self.slotUsers[slot] = nil
        local departingRecord = self.records[userId]
        if departingRecord and not removeRecord then
            departingRecord.playedFullMatch = false
        end
        -- The departing player keeps their historical record unless explicitly
        -- removed, but live state belongs to the slot and must not leak to its
        -- next occupant (which may be a balancing bot).
        self.dribbles[slot] = nil
        self.anchors[slot] = nil
        self.touchTicks[slot] = nil
        self:_dropContests(slot)
        if self.lastPossessionSlot == slot then
            self.lastPossessionSlot = nil
            self.lastPossessionTeam = nil
            self.possessionFrontier = nil
        end
        if self.pendingPass and (
            self.pendingPass.passerSlot == slot
            or self.pendingPass.opponentTouchSlot == slot
        ) then
            self.pendingPass = nil
        end
        if self.pendingShot and self.pendingShot.shooterSlot == slot then
            self.pendingShot = nil
        end
        for index = #self.passChain, 1, -1 do
            if self.passChain[index].passerSlot == slot or self.passChain[index].receiverSlot == slot then
                table.remove(self.passChain, index)
            end
        end
    end
    if removeRecord then
        self.records[userId] = nil
        self.cooldowns[userId] = nil
        if self.pendingPass and self.pendingPass.passerUserId == userId then
            self.pendingPass = nil
        end
        for index = #self.passChain, 1, -1 do
            if self.passChain[index].passerUserId == userId or self.passChain[index].receiverUserId == userId then
                table.remove(self.passChain, index)
            end
        end
    end
end

function Performance:Reset(roster)
    self.records = {}
    self.slotUsers = {}
    self.pendingPass = nil
    self.pendingShot = nil
    self.passChain = {}
    self.lastPossessionTeam = nil
    self.lastPossessionSlot = nil
    self.possessionFrontier = nil
    self.lastPossessionX, self.lastPossessionTick, self.lastPossessionSafe = nil, nil, false
    self.lastKickTick, self.lastShot = nil, nil
    self.dribbles = {}
    self.cooldowns = {}
    self.awardSequence = 0
    self.anchors, self.touchTicks = {}, {}
    self.duels, self.duelCooldowns, self.challenges, self.challengeCooldowns = {}, {}, {}, {}
    for _, player in ipairs(roster or {}) do
        self:RegisterPlayer(player.userId, player.name, player.displayName, player.slot, player.team, player.isBot, true)
    end
    return self:Snapshot()
end

function Performance:Snapshot()
    local players = {}
    for _, record in pairs(self.records) do
        table.insert(players, {
            userId = record.userId,
            name = record.name,
            displayName = record.displayName,
            slot = record.slot,
            team = record.team,
            isBot = record.isBot == true,
            points = record.points,
            goals = record.goals,
            ownGoals = record.ownGoals,
            losses = record.losses,
            assists = record.assists,
            preAssists = record.preAssists,
            passes = record.passes,
            shotsOnTarget = record.shotsOnTarget or 0,
            interceptions = record.interceptions,
            defensiveActions = record.defensiveActions,
            keyPasses = record.keyPasses,
            recoveries = record.recoveries,
            progressiveCarries = record.progressiveCarries,
            playedFullMatch = record.playedFullMatch == true,
        })
    end
    table.sort(players, function(a, b)
        if a.points ~= b.points then return a.points > b.points end
        if a.goals ~= b.goals then return a.goals > b.goals end
        if a.assists ~= b.assists then return a.assists > b.assists end
        if a.interceptions ~= b.interceptions then return a.interceptions > b.interceptions end
        return a.userId < b.userId
    end)
    return { players = players }
end

function Performance:_award(slot, eventName, points, tick, cooldownKey, cooldownTicks, expectedUserId)
    local userId = self.slotUsers[slot]
    if expectedUserId and userId ~= expectedUserId then return nil end
    local record = userId and self.records[userId]
    if not record or points == 0 then
        return nil
    end
    if cooldownKey and cooldownTicks then
        local byUser = self.cooldowns[userId]
        if not byUser then
            byUser = {}
            self.cooldowns[userId] = byUser
        end
        if tick - (byUser[cooldownKey] or -math.huge) < cooldownTicks then
            return nil
        end
        byUser[cooldownKey] = tick
    end

    record.points += points
    if eventName == "Pase clave" then
        record.keyPasses += 1
    elseif eventName == "Recuperación" then
        record.recoveries += 1
    elseif eventName == "Conducción progresiva" then
        record.progressiveCarries += 1
    end
    if eventName == "Gol" then
        record.goals += 1
    elseif eventName == "Autogol" then
        record.ownGoals += 1
    elseif eventName == "Pérdida peligrosa" or eventName == "Pérdida crítica" then
        record.losses += 1
    elseif eventName == "Asistencia directa" or eventName == "Asistencia indirecta" then
        record.assists += 1
    elseif eventName == "Preasistencia" then
        record.preAssists += 1
    elseif string.find(eventName, "Pase", 1, true) or eventName == "Cambio de orientación" then
        record.passes += 1
    elseif string.find(eventName, "Intercepción", 1, true) then
        record.interceptions += 1
    elseif eventName == "Corte clave" or eventName == "Parada decisiva"
        or eventName == "Entrada ganada" or eventName == "Despeje" then
        record.defensiveActions += 1
    end

    self.awardSequence += 1
    return {
        userId = userId,
        playerId = slot,
        playerName = record.name,
        displayName = record.displayName,
        team = record.team,
        isBot = record.isBot == true,
        eventName = eventName,
        points = points,
        total = record.points,
        awardSeq = self.awardSequence,
        goals = record.goals,
        assists = record.assists,
        preAssists = record.preAssists,
        passes = record.passes,
        shotsOnTarget = record.shotsOnTarget or 0,
        interceptions = record.interceptions,
        defensiveActions = record.defensiveActions,
        keyPasses = record.keyPasses,
        recoveries = record.recoveries,
        progressiveCarries = record.progressiveCarries,
        tick = tick,
    }
end

local function isOnTargetShot(profile, ball, shooter)
    if not ball or not shooter then return nil end
    local vx, vy = ball.vx or 0, ball.vy or 0
    local speed = magnitude(vx, vy)
    if speed < 3 or math.abs(vx) < 2.4 then return nil end
    local goals = profile.Goals
    local side, scoringTeam, distance
    if vx > 0 then
        side, scoringTeam = "right", goals.scoringTeams.right
        distance = goals.rightX - (ball.x or 0)
    else
        side, scoringTeam = "left", goals.scoringTeams.left
        distance = (ball.x or 0) - goals.leftX
    end
    if scoringTeam ~= shooter.team or distance <= 16 or distance > 250 then
        return nil
    end
    local projectedY = (ball.y or 0) + vy * (distance / math.abs(vx))
    if math.abs(projectedY) > goals.halfHeight then return nil end
    return {
        shooterSlot = shooter.id,
        shooterTeam = shooter.team,
        targetSide = side,
        distance = distance,
        speed = speed,
        projectedY = projectedY,
        tick = 0,
        blocked = false,
    }
end

-- A turnover is only a loss when it is a real one, judged where it happened:
--  * at the spot of the player's last touch, not where they stand when the rival gets the ball;
--  * only if the rival got it soon after (a ball that rolled free for seconds is no longer that player's loss);
--  * never after a clearance or a shot: sending the ball away is the right play, whoever gets it next.
local LOSS_WINDOW_SECONDS = 2.5

function Performance:_penalizeDangerousLoss(slot, player, tick, awards, expectedUserId, touchX, touchTick, safe)
    if not player or not expectedUserId or safe then return end
    if touchTick and tick - touchTick > self.tickRate * LOSS_WINDOW_SECONDS then return end
    local direction = player.team == "red" and 1 or -1
    local ownTerritory = (touchX or player.x) * direction
    -- Only punish a confirmed turnover in the defensive half. Midfield and attacking
    -- losses are part of normal play and never subtract points.
    if ownTerritory >= 0 then return end
    local label = "Pérdida peligrosa"
    local amount = Performance.Points.DangerousLoss
    if ownTerritory <= -140 then
        label = "Pérdida crítica"
        amount = Performance.Points.CriticalLoss
    end
    local award = self:_award(slot, label, amount, tick, "dangerousLoss", self.tickRate * 4, expectedUserId)
    if award then table.insert(awards, award) end
end

function Performance:_finishInterception(flight, tick, awards)
    if not flight or not flight.opponentTouchSlot or flight.interceptionAwarded then
        return
    end
    flight.interceptionAwarded = true
    local direction = flight.team == "red" and 1 or -1
    local progress = (flight.opponentX - flight.startX) * direction
    -- A harmless ricochet or a pass that had not gained ground is not a scored interception.
    if progress >= 50 and flight.opponentTouchUserId then
        local amount = Performance.Points.Interception
        local label = "Intercepción"
        if progress >= 110 then
            label = "Intercepción clave"
            amount += 4
        end
        local award = self:_award(flight.opponentTouchSlot, label, amount, tick, "interception", self.tickRate * 2, flight.opponentTouchUserId)
        if award then table.insert(awards, award) end
    elseif flight.opponentTouchUserId then
        local award = self:_award(flight.opponentTouchSlot, "Recuperación", Performance.Points.Recovery, tick,
            "recovery", self.tickRate * 4, flight.opponentTouchUserId)
        if award then table.insert(awards, award) end
    end

    local passer = self.records[flight.passerUserId]
    if passer then
        -- Un despeje o un tiro no son un pase fallado.
        if not flight.isClearance then passer.passesFailed = (passer.passesFailed or 0) + 1 end
        self:_penalizeDangerousLoss(flight.passerSlot, {
            team = flight.team,
            x = flight.startX,
        }, tick, awards, flight.passerUserId, flight.startX, flight.tick, flight.isClearance)
    end

    local opponent = flight.opponentTouchTeam
    self.lastPossessionTeam = opponent
    self.lastPossessionSlot = flight.opponentTouchSlot
    self.possessionFrontier = flight.opponentX * (opponent == "red" and 1 or -1)
    self.passChain = {}
end

function Performance:_completePass(flight, receiverSlot, receiver, tick, awards)
    if not flight or flight.isShot or receiverSlot == flight.passerSlot then
        return false
    end
    local direction = flight.team == "red" and 1 or -1
    local frontier = self.possessionFrontier
    if frontier == nil then
        frontier = flight.startX * direction
    end
    -- Count only new territory beyond the best forward point already reached in this
    -- possession. A -> B -> A -> B passing loops therefore cannot farm the same meters.
    local receiverProgress = receiver.x * direction
    local progress = receiverProgress - frontier
    local lateral = math.abs(receiver.y - flight.startY)
    local travel = magnitude(receiver.x - flight.startX, receiver.y - flight.startY)
    local eventName, points
    local goalX = flight.team == "red" and self.profile.Goals.rightX or self.profile.Goals.leftX
    local goalDistance = math.abs(goalX - receiver.x)

    if progress >= 100 and goalDistance <= 300 then
        eventName, points = "Pase clave", Performance.Points.KeyPass
    elseif progress >= 55 then
        eventName, points = "Pase progresivo", Performance.Points.ProgressivePass
    elseif progress >= 35 and lateral >= 105 and travel >= 115 then
        eventName, points = "Cambio de orientación", Performance.Points.SwitchPass
    end

    if eventName then
        if flight.passerUserId then
            local award = self:_award(flight.passerSlot, eventName, points, tick, nil, nil, flight.passerUserId)
            if award then table.insert(awards, award) end
        end
        self.possessionFrontier = math.max(frontier, receiverProgress)
    end

    local passerRecord = flight.passerUserId and self.records[flight.passerUserId]
    if passerRecord then passerRecord.passesCompleted = (passerRecord.passesCompleted or 0) + 1 end

    -- Keep every completed pass in the goal-assist chain, even when it earns no
    -- standalone points. A pass that directly creates a goal is still an assist.
    table.insert(self.passChain, {
        passerSlot = flight.passerSlot,
        passerUserId = flight.passerUserId,
        receiverSlot = receiverSlot,
        receiverUserId = self.slotUsers[receiverSlot],
        indirect = flight.deflected == true or flight.opponentTouchSlot ~= nil,
        qualifying = eventName ~= nil,
        tick = tick,
    })
    while #self.passChain > 3 do
        table.remove(self.passChain, 1)
    end
    return true
end

function Performance:_recordGoal(event, tick, awards)
    local team = event.team
    local touch = event.lastTouch
    if touch and type(touch.playerId) == "number" then
        local scorerSlot, scorerTeam = touch.playerId, touch.team
        -- A defender who only deflects a shot that was already going in did not score an own goal:
        -- the goal belongs to the shooter.
        local shot = self.lastShot
        if scorerTeam ~= nil and scorerTeam ~= team and shot and shot.team == team
            and shot.userId == self.slotUsers[shot.slot]
            and tick - shot.tick <= self.tickRate * 4 then
            scorerSlot, scorerTeam = shot.slot, team
        end
        if scorerTeam == team then
            local award = self:_award(scorerSlot, "Gol", Performance.Points.Goal, tick)
            if award then table.insert(awards, award) end
            if shot and shot.long and shot.slot == scorerSlot and shot.team == team then
                local scorerRecord = self.records[self.slotUsers[scorerSlot]]
                if scorerRecord then scorerRecord.longGoals = (scorerRecord.longGoals or 0) + 1 end
            end
        elseif scorerTeam ~= nil then
            local ownGoal = self:_award(scorerSlot, "Autogol", Performance.Points.OwnGoal, tick)
            if ownGoal then table.insert(awards, ownGoal) end
        end
        local scorerUserId = self.slotUsers[scorerSlot]
        local last = self.passChain[#self.passChain]
        if scorerTeam == team and last and last.passerUserId and last.receiverUserId == scorerUserId and last.passerUserId ~= scorerUserId
            and tick - last.tick <= self.tickRate * 4 then
            local assistLabel = last.indirect and "Asistencia indirecta" or "Asistencia directa"
            local assistPoints = last.indirect and Performance.Points.IndirectAssist or Performance.Points.DirectAssist
            local assist = self:_award(last.passerSlot, assistLabel, assistPoints, tick, nil, nil, last.passerUserId)
            if assist then table.insert(awards, assist) end
            local previous = self.passChain[#self.passChain - 1]
            if previous and previous.qualifying and previous.passerUserId and previous.receiverUserId == last.passerUserId
                and previous.passerUserId ~= scorerUserId and previous.passerUserId ~= last.passerUserId then
                local pre = self:_award(previous.passerSlot, "Preasistencia", Performance.Points.PreAssist, tick, nil, nil, previous.passerUserId)
                if pre then table.insert(awards, pre) end
            end
        end
    end
    self.pendingPass = nil
    self.pendingShot = nil
    self.lastShot = nil
    self.passChain = {}
    self.lastPossessionTeam = nil
    self.lastPossessionSlot = nil
    self.possessionFrontier = nil
    self.lastPossessionX, self.lastPossessionTick, self.lastPossessionSafe = nil, nil, false
    self.dribbles = {}
    self.duels, self.challenges = {}, {}
end

function Performance:_observeBallContact(event, slot, state, tick, awards)
    local player = state.players and state.players[slot]
    local ball = state.ball
    if not player or not ball then return end
    local approach = math.max(0, -(event.normalSpeedBefore or 0))
    local impulse = event.impulse or 0
    local flight = self.pendingPass
    local shot = self.pendingShot
    local blockedThisContact = false
    local deflectionOnly = false

    if shot and not shot.blocked and shot.shooterTeam ~= player.team and tick - shot.tick <= self.tickRate * 2
        and (approach >= 0.65 or impulse >= 0.2)
        -- A touch that leaves the shot still heading into the goal is a deflection, not a save or a block.
        and not isOnTargetShot(self.profile, ball, { id = shot.shooterSlot, team = shot.shooterTeam }) then
        local ownGoalX = player.team == "red" and self.profile.Goals.leftX or self.profile.Goals.rightX
        local distance = math.abs(player.x - ownGoalX)
        local inGoalArea = distance <= 115 and math.abs(player.y) <= self.profile.Goals.halfHeight + 32
        local label = inGoalArea and "Parada decisiva" or "Corte clave"
        local points = inGoalArea and Performance.Points.DecisiveSave or Performance.Points.KeyCut
        local award = self:_award(slot, label, points, tick, "shotBlock", self.tickRate * 2)
        if award then table.insert(awards, award) end
        shot.blocked = true
        self.pendingShot = nil
        self.lastShot = nil
        self.pendingPass = nil
        self.passChain = {}
        self.lastPossessionTeam = player.team
        self.lastPossessionSlot = slot
        self.possessionFrontier = player.x * (player.team == "red" and 1 or -1)
        blockedThisContact = true
    elseif shot and shot.shooterTeam == player.team then
        self.pendingShot = nil
        if flight and flight.isShot then self.pendingPass = nil end
    end

    flight = self.pendingPass
    if not blockedThisContact and flight and tick - flight.tick <= self.tickRate * 4 then
        if player.team == flight.team then
            -- A deflected ball that still reaches a teammate remains an indirect pass.
            self:_completePass(flight, slot, player, tick, awards)
            self.pendingPass = nil
            self.pendingShot = nil
        elseif not flight.isShot then
            if flight.opponentTouchSlot then
                local heldLongEnough = flight.opponentTouchSlot == slot
                    and tick - flight.opponentTouchTick >= math.max(8, self.tickRate * 0.15)
                if flight.opponentTouchSlot ~= slot or heldLongEnough then
                    self:_finishInterception(flight, tick, awards)
                    self.pendingPass = nil
                else
                    -- Repeated solver contacts in the same tick are still just a deflection.
                    deflectionOnly = true
                end
            else
                flight.deflected = true
                flight.opponentTouchSlot = slot
                flight.opponentTouchUserId = self.slotUsers[slot]
                flight.opponentTouchTeam = player.team
                flight.opponentTouchTick = tick
                flight.opponentX = player.x
                deflectionOnly = true
            end
        end
    elseif not blockedThisContact and not flight and self.lastPossessionTeam and self.lastPossessionTeam ~= player.team
        and approach < 0.3 and impulse < 0.1 then
        -- A feather-light brush is not winning the ball: nobody gains or loses anything.
        deflectionOnly = true
    elseif not blockedThisContact and not flight and self.lastPossessionTeam and self.lastPossessionTeam ~= player.team then
        local previousSlot = self.lastPossessionSlot
        local previousPlayer = previousSlot and state.players and state.players[previousSlot]
        -- Picking up a ball that rolled free for seconds is not taking it from anybody.
        local fresh = not self.lastPossessionTick or tick - self.lastPossessionTick <= self.tickRate * LOSS_WINDOW_SECONDS
        local award = fresh and self:_award(slot, "Recuperación", Performance.Points.Recovery, tick, "recovery", self.tickRate * 4)
        if award then table.insert(awards, award) end
        self:_penalizeDangerousLoss(
            previousSlot,
            previousPlayer,
            tick,
            awards,
            previousPlayer and (previousPlayer.ownerUserId or self.slotUsers[previousSlot]),
            self.lastPossessionX, self.lastPossessionTick, self.lastPossessionSafe
        )
        self.possessionFrontier = player.x * (player.team == "red" and 1 or -1)
        self.passChain = {}
    end

    if self.lastPossessionSlot ~= slot then
        self.dribbles[slot] = { startX = player.x, startY = player.y, startTick = tick, lastTick = tick, awarded = false }
    else
        local track = self.dribbles[slot]
        if not track or tick - track.lastTick > 15 then
            track = { startX = player.x, startY = player.y, startTick = tick, lastTick = tick, awarded = false }
            self.dribbles[slot] = track
        else
            track.lastTick = tick
            local direction = player.team == "red" and 1 or -1
            local progress = (player.x - track.startX) * direction
            if not track.awarded and tick - track.startTick >= 24 and progress >= 42 then
                local carry = self:_award(slot, "Conducción progresiva", Performance.Points.ProgressiveCarry, tick, "progressiveCarry", self.tickRate * 3)
                if carry then
                    table.insert(awards, carry)
                    track.awarded = true
                    self.possessionFrontier = math.max(
                        self.possessionFrontier or (player.x * direction),
                        player.x * direction
                    )
                end
            end
        end
    end
    if not deflectionOnly then
        if self.lastPossessionTeam ~= player.team then
            self.possessionFrontier = player.x * (player.team == "red" and 1 or -1)
        end
        self.lastPossessionTeam = player.team
        self.lastPossessionSlot = slot
        self.lastPossessionX = player.x
        self.lastPossessionTick = tick
        -- The contact that comes with a kick keeps the kick's flag; any later touch is ordinary play.
        if not self.lastKickTick or tick > self.lastKickTick then
            self.lastPossessionSafe = false
        end
    end
end

local function otherTeam(team)
    return team == "red" and "blue" or "red"
end

-- Distance covered and time on the pitch, per registered human. Only consecutive samples count: a reset,
-- a rejoin or a kickoff teleport re-anchors instead of adding "running" that never happened.
function Performance:_trackMovement(players, tick)
    local contest = Performance.Contest
    for slot, userId in pairs(self.slotUsers) do
        local record = self.records[userId]
        local player = players[slot]
        if record and not record.isBot and player and type(player.x) == "number" and type(player.y) == "number" then
            local anchor = self.anchors[slot]
            if anchor then
                local gap = tick - anchor.tick
                local moved = magnitude(player.x - anchor.x, player.y - anchor.y)
                if gap >= 1 and gap <= contest.MaxSampleGapTicks and moved / gap <= contest.MaxSpeedPerTick then
                    record.activeTicks += gap
                    record.distance += moved
                    if moved / gap >= contest.MovingSpeedPerTick then
                        record.movingTicks += gap
                    end
                    if self.lastPossessionTeam ~= nil and self.lastPossessionTeam == record.team then
                        record.possessionTicks += gap
                        local direction = record.team == "red" and 1 or -1
                        if player.x * direction >= contest.AttackZoneX then
                            record.attackTicks += gap
                        end
                    end
                end
            end
            self.anchors[slot] = { x = player.x, y = player.y, tick = tick }
        end
    end
end

-- A player left a slot: whatever duel or attempt involved it is void.
function Performance:_dropContests(slot)
    for key, duel in pairs(self.duels) do
        if duel.carrier == slot or duel.challenger == slot then self.duels[key] = nil end
    end
    for key, challenge in pairs(self.challenges) do
        if challenge.carrier == slot or challenge.rival == slot then self.challenges[key] = nil end
    end
end

function Performance:_recordOf(slot)
    local userId = self.slotUsers[slot]
    return userId and self.records[userId] or nil
end

-- Body duels and beaten rivals. Both are judged by what happens to the ball afterwards, never by the contact
-- alone: bumping a rival who has nothing to do with the ball earns and costs nothing.
function Performance:_observeContests(result, state, tick, carrierBefore)
    local contest = Performance.Contest
    local players = state.players or {}
    local ball = state.ball
    if not ball then return end
    local ballId = ball.id or "ball"

    for _, event in ipairs(result.physicsEvents or {}) do
        if event.kind == "kick" and event.targetId == ballId and type(event.playerId) == "number" then
            self.touchTicks[event.playerId] = tick
        elseif event.kind == "discContact" then
            local touch = playerSlotForBallContact(event, ballId)
            if touch then
                self.touchTicks[touch] = tick
            elseif carrierBefore and type(event.discA) == "number" and type(event.discB) == "number" then
                local challengerSlot = event.discA == carrierBefore and event.discB
                    or event.discB == carrierBefore and event.discA
                local carrier = players[carrierBefore]
                local challenger = challengerSlot and players[challengerSlot]
                if carrier and challenger and carrier.team ~= challenger.team
                    and magnitude(ball.x - carrier.x, ball.y - carrier.y) <= contest.CarrierBallRange then
                    local key = math.min(carrierBefore, challengerSlot) .. ":" .. math.max(carrierBefore, challengerSlot)
                    if not self.duels[key] and tick >= (self.duelCooldowns[key] or 0) then
                        self.duels[key] = { carrier = carrierBefore, challenger = challengerSlot, team = carrier.team, tick = tick }
                    end
                    local attempt = self.challenges[carrierBefore .. ":" .. challengerSlot]
                    if attempt then attempt.contact = true end
                end
            end
        end
    end

    -- Settle the duels that have run their course.
    for key, duel in pairs(self.duels) do
        if tick - duel.tick >= contest.DuelWindowTicks then
            self.duels[key] = nil
            self.duelCooldowns[key] = tick + contest.DuelCooldownTicks
            local carrier = players[duel.carrier]
            local carrierWon
            if self.lastPossessionTeam == duel.team then
                local keptBall = (self.lastPossessionTick or -math.huge) >= duel.tick
                    or (carrier ~= nil and magnitude(ball.x - carrier.x, ball.y - carrier.y) <= contest.DuelKeepRange)
                if keptBall then carrierWon = true end
            elseif self.lastPossessionTeam == otherTeam(duel.team) then
                carrierWon = false
            end
            if carrierWon ~= nil then
                local carrierRecord, challengerRecord = self:_recordOf(duel.carrier), self:_recordOf(duel.challenger)
                if carrierRecord then
                    if carrierWon then carrierRecord.duelsWon += 1 else carrierRecord.duelsLost += 1 end
                end
                if challengerRecord then
                    if carrierWon then challengerRecord.duelsLost += 1 else challengerRecord.duelsWon += 1 end
                end
            end
        end
    end

    -- Open an attempt to beat a rival: the carrier controls the ball with a rival close, level or ahead of him.
    local holder = self.lastPossessionSlot
    local holderPlayer = holder and players[holder]
    if holderPlayer and magnitude(ball.x - holderPlayer.x, ball.y - holderPlayer.y) <= contest.CarrierBallRange then
        local direction = holderPlayer.team == "red" and 1 or -1
        for rivalSlot, rival in pairs(players) do
            if rival.team ~= holderPlayer.team and type(rivalSlot) == "number"
                and magnitude(rival.x - holderPlayer.x, rival.y - holderPlayer.y) <= contest.DribbleRange
                and (holderPlayer.x - rival.x) * direction < 10 then
                local key = holder .. ":" .. rivalSlot
                if not self.challenges[key] and tick >= (self.challengeCooldowns[key] or 0) then
                    self.challenges[key] = { carrier = holder, rival = rivalSlot, team = holderPlayer.team, tick = tick, contact = false }
                end
            end
        end
    end

    -- Settle the attempts: the rival got the ball (lost), the carrier left him behind with the ball still
    -- his team's (won), or neither happened in time (nothing).
    local lostBy = {}
    for key, attempt in pairs(self.challenges) do
        local carrier, rival = players[attempt.carrier], players[attempt.rival]
        local direction = attempt.team == "red" and 1 or -1
        if not carrier or not rival then
            self.challenges[key] = nil
        elseif self.lastPossessionTeam ~= attempt.team and (self.lastPossessionTick or -math.huge) > attempt.tick then
            self.challenges[key] = nil
            self.challengeCooldowns[key] = tick + contest.DribbleCooldownTicks
            local record = not attempt.contact and self:_recordOf(attempt.carrier)
            if record and not lostBy[attempt.carrier] then
                lostBy[attempt.carrier] = true
                record.dribblesLost += 1
            end
        elseif tick - attempt.tick > contest.DribbleWindowTicks then
            self.challenges[key] = nil
        elseif self.lastPossessionTeam == attempt.team
            and (carrier.x - rival.x) * direction >= contest.DribbleBeatDistance
            and magnitude(ball.x - carrier.x, ball.y - carrier.y) <= contest.DribbleControlRange
            and (self.lastPossessionSlot == attempt.carrier
                or tick - (self.touchTicks[attempt.carrier] or -math.huge) <= contest.DribbleTouchTicks) then
            self.challenges[key] = nil
            self.challengeCooldowns[key] = tick + contest.DribbleCooldownTicks
            local record = self:_recordOf(attempt.carrier)
            if record then record.dribblesWon += 1 end
        end
    end
end

-- What PlayerRatings needs, per registered player (bots included, flagged): the match as numbers.
function Performance:RatingInputs()
    local list = {}
    local fullSpeed = Performance.RunSpeedPerTick
    for _, record in pairs(self.records) do
        local activeTicks = record.activeTicks or 0
        local ratio = activeTicks > 0 and (record.distance or 0) / (activeTicks * fullSpeed) or 0
        table.insert(list, {
            userId = record.userId,
            isBot = record.isBot == true,
            team = record.team,
            playedFullMatch = record.playedFullMatch == true,
            inputs = {
                activeSeconds = activeTicks / self.tickRate,
                activityRatio = ratio,
                goals = record.goals,
                shotsOnTarget = record.shotsOnTarget or 0,
                passes = record.passesCompleted or 0,
                keyPasses = record.keyPasses,
                assists = record.assists,
                preAssists = record.preAssists,
                losses = math.max(record.losses, record.passesFailed or 0),
                interceptions = record.interceptions,
                defensiveActions = record.defensiveActions,
                recoveries = record.recoveries,
                ownGoals = record.ownGoals,
                progressiveCarries = record.progressiveCarries,
                dribblesWon = record.dribblesWon or 0,
                dribblesLost = record.dribblesLost or 0,
                duelsWon = record.duelsWon or 0,
                duelsLost = record.duelsLost or 0,
                movingSeconds = (record.movingTicks or 0) / self.tickRate,
                possessionSeconds = (record.possessionTicks or 0) / self.tickRate,
                attackSeconds = (record.attackTicks or 0) / self.tickRate,
                longShotsOnTarget = record.longShotsOnTarget or 0,
                longGoals = record.longGoals or 0,
                shotPowerSum = record.shotPowerSum or 0,
                shotPowerCount = record.shotsOnTarget or 0,
            },
        })
    end
    table.sort(list, function(a, b) return a.userId < b.userId end)
    return list
end

function Performance:Observe(result, state)
    local awards = {}
    if type(result) ~= "table" or type(state) ~= "table" then return awards end
    local tick = state.tick or (state.coreWorld and state.coreWorld.tick) or 0
    local ball = state.ball
    local players = state.players or {}
    local previousPossessionSlot = self.lastPossessionSlot

    -- Goal confirmation is emitted on the transition into goalPause. All other
    -- non-playing phases (kickoff, intermission, finished) are deliberately scoreless.
    if result.phase ~= "playing" or result.freeKick then
        -- Positions are re-anchored after every pause: a kickoff reset is not running.
        self.anchors = {}
    end
    if result.phase ~= "playing" and result.phase ~= "goalPause" then
        return awards
    end
    if result.phase == "playing" and not result.freeKick then
        self:_trackMovement(players, tick)
    end

    if self.pendingPass and tick - self.pendingPass.tick > self.tickRate * 4 then
        if self.pendingPass.opponentTouchSlot then
            self:_finishInterception(self.pendingPass, tick, awards)
        end
        self.pendingPass = nil
    end
    if self.pendingShot and tick - self.pendingShot.tick > self.tickRate * 2 then
        self.pendingShot = nil
    end

    for _, event in ipairs(result.physicsEvents or {}) do
        if event.kind == "kick" and event.targetId == (ball and ball.id or "ball") then
            local shooterSlot = event.playerId
            local shooter = players[shooterSlot]
            if shooter then
                local previous = self.pendingPass
                local confirmedInterception = false
                if previous and previous.opponentTouchSlot and shooter.team == previous.opponentTouchTeam then
                    self:_finishInterception(previous, tick, awards)
                    self.pendingPass = nil
                    confirmedInterception = true
                end
                -- A new opponent kick is itself confirmed control. Do not depend on a
                -- second disc-contact event to record the turnover or its field position.
                if self.lastPossessionTeam and self.lastPossessionTeam ~= shooter.team and not confirmedInterception then
                    local previousSlot = self.lastPossessionSlot
                    local previousPlayer = previousSlot and players[previousSlot]
                    local fresh = not self.lastPossessionTick
                        or tick - self.lastPossessionTick <= self.tickRate * LOSS_WINDOW_SECONDS
                    local recovery = fresh and self:_award(
                        shooterSlot,
                        "Recuperación",
                        Performance.Points.Recovery,
                        tick,
                        "recovery",
                        self.tickRate * 4
                    )
                    if recovery then table.insert(awards, recovery) end
                    self:_penalizeDangerousLoss(
                        previousSlot,
                        previousPlayer,
                        tick,
                        awards,
                        previousPlayer and (previousPlayer.ownerUserId or self.slotUsers[previousSlot]),
                        self.lastPossessionX, self.lastPossessionTick, self.lastPossessionSafe
                    )
                end
                local chainLast = self.passChain[#self.passChain]
                if chainLast and chainLast.receiverSlot ~= shooterSlot then
                    if chainLast.receiverUserId ~= self.slotUsers[shooterSlot] then
                        self.passChain = {}
                    end
                end
                if self.lastPossessionTeam ~= shooter.team then
                    self.possessionFrontier = shooter.x * (shooter.team == "red" and 1 or -1)
                    self.lastPossessionTeam = shooter.team
                    self.lastPossessionSlot = shooterSlot
                    self.passChain = {}
                end
                local shot = isOnTargetShot(self.profile, ball, shooter)
                if shot then
                    shot.tick = tick
                    self.pendingShot = shot
                    local long = shot.distance > Performance.Contest.LongShotDistance
                    self.lastShot = { slot = shooterSlot, userId = self.slotUsers[shooterSlot], team = shooter.team, tick = tick,
                        long = long }
                    -- Every on-target shot counts for the stats, even when the points cooldown skips its award.
                    local shooterRecord = self.records[self.slotUsers[shooterSlot]]
                    if shooterRecord then
                        shooterRecord.shotsOnTarget = (shooterRecord.shotsOnTarget or 0) + 1
                        shooterRecord.shotPowerSum = (shooterRecord.shotPowerSum or 0) + shot.speed
                        if long then
                            shooterRecord.longShotsOnTarget = (shooterRecord.longShotsOnTarget or 0) + 1
                        end
                    end
                    local onTarget = self:_award(shooterSlot, "Tiro a puerta", Performance.Points.ShotOnTarget, tick,
                        "shotOnTarget", self.tickRate * 3)
                    if onTarget then table.insert(awards, onTarget) end
                else
                    self.pendingShot = nil
                end
                local direction = shooter.team == "red" and 1 or -1
                local ownGoalX = shooter.team == "red" and self.profile.Goals.leftX or self.profile.Goals.rightX
                local isClearance = math.abs(shooter.x - ownGoalX) <= 150 and (ball.vx or 0) * direction >= 1.5
                self.lastPossessionSlot = shooterSlot
                self.lastPossessionTeam = shooter.team
                self.lastPossessionX = shooter.x
                self.lastPossessionTick = tick
                self.lastKickTick = tick
                self.lastPossessionSafe = isClearance or shot ~= nil
                self.pendingPass = {
                    passerSlot = shooterSlot,
                    passerUserId = self.slotUsers[shooterSlot],
                    team = shooter.team,
                    startX = shooter.x,
                    startY = shooter.y,
                    tick = tick,
                    deflected = false,
                    isShot = shot ~= nil,
                    isClearance = isClearance,
                }

                if isClearance then
                    local clearance = self:_award(shooterSlot, "Despeje", Performance.Points.Clearance, tick,
                        "clearance", self.tickRate * 4)
                    if clearance then table.insert(awards, clearance) end
                end
            end
        elseif event.kind == "segmentContact" or event.kind == "planeContact" then
            if event.discId == (ball and ball.id or "ball") and self.pendingPass then
                self.pendingPass.deflected = true
            end
            if event.discId == (ball and ball.id or "ball") and self.pendingShot then
                self.pendingShot.deflected = true
            end
        elseif event.kind == "discContact" then
            local slot = playerSlotForBallContact(event, ball and ball.id or "ball")
            if slot then
                self:_observeBallContact(event, slot, state, tick, awards)
            end
        end
    end

    -- A body challenge only counts when it happens right beside the current ball carrier.
    for _, event in ipairs(result.physicsEvents or {}) do
        if event.kind == "discContact" and type(event.discA) == "number" and type(event.discB) == "number"
            and self.lastPossessionSlot then
            local carrierSlot = previousPossessionSlot
            local tacklerSlot = event.discA == carrierSlot and event.discB
                or event.discB == carrierSlot and event.discA
            local carrier = carrierSlot and players[carrierSlot]
            local tackler = tacklerSlot and players[tacklerSlot]
            -- The challenge only counts as won if the challenger actually takes the ball
            -- during this same simulation tick.
            if carrier and tackler and carrier.team ~= tackler.team and ball
                and self.lastPossessionSlot == tacklerSlot then
                local near = magnitude(ball.x - carrier.x, ball.y - carrier.y) <= 55
                if near then
                    local tackle = self:_award(tacklerSlot, "Entrada ganada", Performance.Points.WonTackle, tick,
                        "wonTackle:" .. tostring(carrierSlot), self.tickRate * 1.5)
                    if tackle then table.insert(awards, tackle) end
                end
            end
        end
    end

    if result.phase == "playing" then
        self:_observeContests(result, state, tick, previousPossessionSlot)
    end

    for _, event in ipairs(result.ruleEvents or {}) do
        if event.kind == "goalScored" then
            self:_recordGoal(event, event.tick or tick, awards)
        end
    end
    return awards
end

return Performance
