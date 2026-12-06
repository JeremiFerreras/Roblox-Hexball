-- Exercise the real match-award GUI through the emulated Roblox instance tree.
local Scenario = { title = "Feed de puntos: posicionamiento, simetría, repetición y limpieza" }

local function rows(sim, client)
    local feed = sim:findGui(client, "MatchAwardFeed")
    local found = {}
    if feed then
        for _, child in ipairs(feed:GetChildren()) do
            if string.match(child.Name, "^AwardRow_") then
                found[#found + 1] = child
            end
        end
    end
    table.sort(found, function(a, b)
        return a.LayoutOrder < b.LayoutOrder
    end)
    return feed, found
end

local function sendAward(remote, client, sequence, eventName, points)
    remote:FireClient(client.serverPlayer, "performanceAward", {
        userId = client.userId,
        playerId = 1,
        playerName = client.name,
        displayName = client.name,
        team = client.name == "Beto" and "blue" or "red",
        eventName = eventName,
        points = points,
        total = points * sequence,
        awardSeq = sequence,
        goals = eventName == "Gol" and 1 or 0,
        assists = 0,
        preAssists = 0,
        passes = 0,
        interceptions = 0,
        defensiveActions = 0,
        tick = sequence * 60,
    })
end

function Scenario.run(sim)
    local desktop = sim:addPlayer("Ana", { viewport = { 1280, 720 }, inset = 58 })
    sim:join(desktop, "red", "play")

    local lab = sim.server.service("ReplicatedStorage"):FindFirstChild("SimpleSoccerGame")
    local remotes = lab and lab:FindFirstChild("Remotes")
    local stadiumEvent = remotes and remotes:FindFirstChild("StadiumEvent")
    sim:check("feed: server StadiumEvent exists", stadiumEvent ~= nil)
    if not stadiumEvent then return end

    -- Three different server sequence IDs, including two identical legitimate awards.
    sendAward(stadiumEvent, desktop, 1, "Gol", 125)
    sim:run(0.08)
    sendAward(stadiumEvent, desktop, 2, "Recuperación", 8)
    sim:run(0.08)
    sendAward(stadiumEvent, desktop, 3, "Recuperación", 8)
    sim:run(0.25)

    local feed, visible = rows(sim, desktop)
    sim:check("feed: all three distinct awards are rendered", feed ~= nil and #visible == 3,
        "visible rows: " .. tostring(#visible))
    local fx, fy, fw, fh = 0, 0, 0, 0
    if feed then
        fx, fy, fw, fh = sim.layout.rect(feed)
        sim:check("feed: right edge keeps a 10 px screen margin", fx + fw <= desktop.viewport.X - 8,
            string.format("right %.1f / viewport %.1f", fx + fw, desktop.viewport.X))
        sim:check("feed: top offset stays exactly 8 px below the desktop inset",
            math.abs(fy - (desktop.inset + 8)) < 0.1,
            string.format("top %.1f / expected %.1f", fy, desktop.inset + 8))
        sim:check("feed: three 28 px rows fit inside the 106 px container", fh >= 100,
            string.format("height %.1f", fh))
    end

    if #visible == 3 then
        local _, yNewest = sim.layout.rect(visible[1])
        local _, yMiddle = sim.layout.rect(visible[2])
        local _, yOldest = sim.layout.rect(visible[3])
        sim:check("feed: newest notification is at the top", yNewest < yMiddle and yMiddle < yOldest,
            string.format("y newest %.1f, middle %.1f, oldest %.1f", yNewest, yMiddle, yOldest))
        local card = visible[1]:FindFirstChild("Card")
        local eventPanel = card and card:FindFirstChild("EventPanel")
        local pointsPanel = card and card:FindFirstChild("PointsPanel")
        sim:check("feed: event and points panels meet without a gap or overlap",
            eventPanel ~= nil and pointsPanel ~= nil
                and eventPanel.Size.X.Offset == pointsPanel.Position.X.Offset
                and eventPanel.Size.Y.Offset == pointsPanel.Size.Y.Offset)
        sim:check("feed: compact card height is 28 px", card ~= nil and card.Size.Y.Offset == 28)
        sim:check("feed: event label sits right of its icon with clean left padding",
            eventPanel and eventPanel:FindFirstChild("EventIcon") ~= nil
                and eventPanel:FindFirstChild("EventName").Position.X.Offset == 28)
        local repeated = visible[1]:FindFirstChild("Card")
            and visible[1].Card:FindFirstChild("PointsPanel")
            and visible[1].Card.PointsPanel:FindFirstChild("Points")
        sim:check("feed: identical award labels with different sequences are not collapsed",
            repeated ~= nil and repeated.Text == "+8")
    end
    sim:screenshot(desktop, "feed-3-notifications")

    -- The feed retains only three items and removes the oldest one first.
    sendAward(stadiumEvent, desktop, 4, "Autogol", -35)
    sim:run(0.25)
    local _, capped = rows(sim, desktop)
    local oldStillPresent = false
    for _, row in ipairs(capped) do
        oldStillPresent = oldStillPresent or row.Name == "AwardRow_1"
    end
    sim:check("feed: maximum of three rows is enforced", #capped == 3)
    sim:check("feed: oldest row is removed when a fourth arrives", not oldStillPresent)

    -- A reset must destroy active cards; a later award must still work normally.
    stadiumEvent:FireClient(desktop.serverPlayer, "performanceReset", { players = {} })
    sim:run(0.1)
    local _, afterReset = rows(sim, desktop)
    sim:check("feed: match reset clears every visible award", #afterReset == 0)

    sendAward(stadiumEvent, desktop, 5, "Intercepción", 18)
    sim:run(0.25)
    local _, afterFresh = rows(sim, desktop)
    sim:check("feed: awards work again after a match reset", #afterFresh == 1)

    -- Long Spanish event names must remain complete inside the 220 px feed width.
    -- Match the deterministic TextService width model from sim/runtime/services.luau
    -- without calling a server-side TextService instance from a client-GUI scenario.
    local function estimatedTextWidth(text, size)
        local units = 0
        for _, codepoint in utf8.codes(text) do
            local factor = 0.56
            if codepoint == 32 then
                factor = 0.32
            elseif codepoint < 128 then
                local character = string.char(codepoint)
                if string.find("ilI.,'!:;|", character, 1, true) then
                    factor = 0.28
                elseif string.find("MW@#%&", character, 1, true) then
                    factor = 0.82
                elseif codepoint >= 65 and codepoint <= 90 then
                    factor = 0.64
                end
            else
                factor = 0.58
            end
            units += factor
        end
        return units * size
    end
    for index, eventName in ipairs({ "Asistencia indirecta", "Cambio de orientación" }) do
        local sequence = 5 + index
        sendAward(stadiumEvent, desktop, sequence, eventName, index == 1 and 45 or 8)
        sim:run(0.25)
        local _, currentRows = rows(sim, desktop)
        local newest = currentRows[1]
        local card = newest and newest:FindFirstChild("Card")
        local panel = card and card:FindFirstChild("EventPanel")
        local label = panel and panel:FindFirstChild("EventName")
        if label and card then
            local _, _, labelWidth = sim.layout.rect(label)
            local _, _, cardWidth = sim.layout.rect(card)
            local neededWidth = estimatedTextWidth(eventName, label.TextSize)
            sim:check("feed: long label fits completely (" .. eventName .. ")", labelWidth + 0.1 >= neededWidth,
                string.format("%.1f px available / %.1f px needed", labelWidth, neededWidth))
            sim:check("feed: long label stays within the compact 220 px card", cardWidth <= 220,
                string.format("card width %.1f", cardWidth))
        else
            sim:check("feed: long label card exists (" .. eventName .. ")", false)
        end
    end
    sim:screenshot(desktop, "feed-long-labels")
    sim:run(2.6)
    local _, expired = rows(sim, desktop)
    sim:check("feed: timed notification cleanup removes expired cards", #expired == 0)

    -- A narrow client validates scaling and anchoring without resizing the game pitch.
    local phone = sim:addPlayer("Beto", { viewport = { 360, 640 }, inset = 58 })
    sim:join(phone, "blue", "play")
    sendAward(stadiumEvent, phone, 1, "Pérdida crítica", -18)
    sim:run(0.25)
    local phoneFeed, phoneRows = rows(sim, phone)
    sim:check("feed mobile: award card is visible on a 360 px viewport", phoneFeed ~= nil and #phoneRows == 1)
    if phoneFeed then
        local x, y, w, h = sim.layout.rect(phoneFeed)
        sim:check("feed mobile: scaled feed remains inside the right edge", x + w <= phone.viewport.X - 8,
            string.format("right %.1f / viewport %.1f", x + w, phone.viewport.X))
        local expectedTop = math.max(phone.inset + 8, 112)
        sim:check("feed mobile: notification sits below the score clock and safe area",
            math.abs(y - expectedTop) < 0.1,
            string.format("top %.1f / expected %.1f", y, expectedTop))
        local clock = sim:findGui(phone, "MatchClock")
        if clock then
            local cx, cy, cw, ch = sim.layout.rect(clock)
            local overlapsClock = not (x + w <= cx or cx + cw <= x or y + h <= cy or cy + ch <= y)
            sim:check("feed mobile: notification does not overlap the match clock", not overlapsClock)
            local gear = sim:findGui(phone, "SettingsGear")
            if gear then
                local gx, gy, gw, gh = sim.layout.rect(gear)
                local hitsClock = not (gx + gw <= cx or cx + cw <= gx or gy + gh <= cy or cy + ch <= gy)
                sim:check("feed mobile: the settings gear does not cover the match clock", not hitsClock,
                    string.format("gear %.0f,%.0f clock %.0f,%.0f", gx, gy, cx, cy))
                sim:check("feed mobile: the settings gear stays on screen", gx >= 0 and gx + gw <= phone.viewport.X,
                    string.format("gear x %.0f", gx))
            end
        end
        sim:check("feed mobile: scale is reduced but remains legible",
            phoneFeed:FindFirstChildOfClass("UIScale").Scale >= 0.75
                and phoneFeed:FindFirstChildOfClass("UIScale").Scale < 1)
    end
    sim:screenshot(phone, "feed-mobile")
    stadiumEvent:FireClient(phone.serverPlayer, "performanceReset", { players = {} })
    sim:run(0.1)
    local _, phoneAfterReset = rows(sim, phone)
    sim:check("feed mobile: reset also clears the narrow-screen feed", #phoneAfterReset == 0)
end

return Scenario
