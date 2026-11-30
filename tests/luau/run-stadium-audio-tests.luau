local Catalog = require("../../src/ReplicatedStorage/HaxballLab/StadiumAudioCatalog")
local MatchAudioEvents = require("../../src/ServerScriptService/HaxballLab/MatchAudioEvents")
local KickoffTimer = require("../../src/ServerScriptService/HaxballLab/KickoffPossessionTimer")
local ChantDirector = require("../../src/ReplicatedStorage/HaxballLab/CrowdChantDirector")
local Profile = require("../../src/ReplicatedStorage/HaxballLab/StadiumReference2D")
local BallSoundGate = require("../../src/ReplicatedStorage/HaxballLab/BallSoundGate")

local passed = 0
local function check(name, condition)
    if not condition then error("FAIL " .. name, 2) end
    passed += 1
    print("PASS " .. name)
end
local function hasKind(events, expected)
    for _, event in ipairs(events) do
        if event.kind == expected then return true end
    end
    return false
end

local valid, errors = Catalog.Validate()
check("eight uploaded assets and all playback regions are valid", valid)
local assets = 0
for key, asset in pairs(Catalog.Assets) do
    assets += 1
    check(key .. " has a valid ID and at least one region", asset.soundId > 0 and #asset.regions > 0)
end
check("catalog has exactly eight assets", assets == 8)

local ambientSelections = 0
local normalAmbientSelections = 0
local loop7Asset, loop7Region
for selectionIndex = 1, #Catalog.AmbientPlaylist do
    local asset, region, key, regionIndex = Catalog.GetAmbientSelection(selectionIndex)
    ambientSelections += 1
    check(string.format("ambient selection %d resolves to a valid asset region", selectionIndex),
        asset ~= nil and region ~= nil and region[2] > region[1])
    if key == "Normal" then
        normalAmbientSelections += 1
    elseif key == "AmbientLoop7" then
        loop7Asset, loop7Region = asset, region
        check("Loop 7 is selected as its full uploaded clip", regionIndex == 1 and region[1] == 0 and math.abs(region[2] - 45.035) < 0.001)
    end
end
check("ambient playlist contains six existing beds plus Loop 7",
    ambientSelections == 7 and normalAmbientSelections == 6)
check("Loop 7 catalog uses the supplied Roblox audio ID",
    loop7Asset ~= nil and loop7Asset.soundId == 89486278963713)
check("Loop 7 is catalogued at the measured 45.035-second MP3 duration",
    loop7Asset ~= nil and math.abs(loop7Asset.duration - 45.035) < 0.001 and loop7Region ~= nil)

local ballAsset = Catalog.Get("BallImpact")
check("ball-effect asset uses the supplied Roblox ID", ballAsset ~= nil and ballAsset.soundId == 105073190508472)
check("all seven isolated ball-impact regions are catalogued", ballAsset ~= nil and #ballAsset.regions == 7)
check("selected ball effects are exactly clips 1, 3, 4, 5 and 6",
    #Catalog.BallImpactSelections == 5
    and Catalog.BallImpactSelections[1] == 1
    and Catalog.BallImpactSelections[2] == 3
    and Catalog.BallImpactSelections[3] == 4
    and Catalog.BallImpactSelections[4] == 5
    and Catalog.BallImpactSelections[5] == 6)
check("clip 2 is excluded", table.find(Catalog.BallImpactSelections, 2) == nil)
check("clip 7 is excluded", table.find(Catalog.BallImpactSelections, 7) == nil)
check("dribble touches use the three short, higher-energy variants",
    #Catalog.BallTouchSelections == 3
    and Catalog.BallTouchSelections[1] == 1
    and Catalog.BallTouchSelections[2] == 5
    and Catalog.BallTouchSelections[3] == 6)
for _, regionIndex in ipairs(Catalog.BallTouchSelections) do
    local region = ballAsset.regions[regionIndex]
    check("dribble variant is a short one-shot", region ~= nil and region[2] - region[1] <= 0.25)
end
local previousChoice = nil
for randomChoice = 1, #Catalog.BallImpactSelections do
    local nextChoice = Catalog.NextBallImpactChoice(previousChoice, randomChoice)
    check(string.format("ball impact choice %d resolves to a region", randomChoice),
        Catalog.GetBallImpactSelection(nextChoice) ~= nil)
    previousChoice = nextChoice
end
check("ball impact choice avoids immediate repeats",
    Catalog.NextBallImpactChoice(3, 3) == 4)
check("all clip regions fit within the measured source duration",
    ballAsset ~= nil and math.abs(ballAsset.duration - 8.594286) < 0.000001
    and ballAsset.regions[6][2] <= ballAsset.duration)

local ballImpactClassifier = MatchAudioEvents.new(Profile, { ballSoundGate = BallSoundGate })
local firstImpact = ballImpactClassifier:ObserveBallKick(
    { vx = 4.2, vy = 1.1 }, { id = 2, team = "red" }, 100
)
check("confirmed physics kick produces a ballImpact event",
    hasKind(firstImpact, "ballImpact") and firstImpact[1].impactType == "kick"
    and firstImpact[1].shooterId == 2 and firstImpact[1].ballSpeed > 4)
check("kick and collision in the same tick do not produce duplicate sounds",
    #ballImpactClassifier:ObserveBallContact(
        { vx = 4.2, vy = 1.1 }, { id = 2, team = "red" }, { impulse = 0.5 }, 100
    ) == 0)
check("8-tick cooldown suppresses rapid player-ball contacts",
    #ballImpactClassifier:ObserveBallContact(
        { vx = 4, vy = 0 }, { id = 2, team = "red" }, { impulse = 0.3 }, 107
    ) == 0)
local touchImpact = ballImpactClassifier:ObserveBallContact(
    { vx = 0.8, vy = 0.2 }, { id = 2, team = "red" },
    { impulse = 0.4, normalSpeedBefore = -1.2 }, 108
)
check("real player-ball contact produces a touch ballImpact event",
    hasKind(touchImpact, "ballImpact") and touchImpact[1].impactType == "touch"
    and touchImpact[1].shooterId == 2 and touchImpact[1].ballSpeed > 0.8)
check("touch event keeps measured collision details",
    touchImpact[1] ~= nil and touchImpact[1].contactImpulse == 0.4
    and touchImpact[1].normalSpeedBefore == -1.2)
check("a later kick is audible after another eight ticks",
    hasKind(ballImpactClassifier:ObserveBallKick(
        { vx = 3, vy = 0 }, { id = 2, team = "red" }, 116
    ), "ballImpact"))

-- A player pushing the ball touches it on every tick.
local gate = BallSoundGate.new()
check("the first contact of a push is heard", gate:Touch(1, 10, 1.7, 1.9))
local resting = 0
for tick = 11, 70 do
    if gate:Touch(1, tick, 0.4, 0.2) then resting += 1 end
end
check("resting against or squeezing a slow ball stays silent", resting == 0)
local taps = 0
for tick = 71, 190 do
    if gate:Touch(1, tick, 0.03, 2.0) then taps += 1 end
end
check("a travelling dribble taps at a steady, limited pace",
    taps >= 2 and taps <= 120 / BallSoundGate.DribbleTicks + 1)
check("a firm hit in the middle of a push is heard", gate:Touch(1, 220, 1.2, 0.2) and not gate:Touch(1, 221, 1.2, 0.2))
check("another player's new contact is heard", gate:Touch(2, 240, 0.01, 0.1))
check("a kick is never swallowed by the touch just before it", gate:Kick(241))
check("a second kick inside the cooldown is merged", not gate:Kick(244))
check("a contact right after a kick is merged", not gate:Touch(3, 245, 2, 5))
check("contact after a pause counts as a new hit", gate:Touch(1, 300, 0.01, 0.1))

local classifier = MatchAudioEvents.new(Profile)
local initial = classifier:Step({ x = 250, y = 0, vx = 5.1, vy = 0 }, "playing", 1)
check("fast attack toward goal is detected", hasKind(initial, "fastBreak"))
local duplicate = classifier:Step({ x = 260, y = 0, vx = 5.1, vy = 0 }, "playing", 2)
check("continuous attack does not spam a start event", #duplicate == 0)
local pressure = false
for tick = 3, 185 do
    local emitted = classifier:Step({ x = 270, y = 0, vx = 5.1, vy = 0 }, "playing", tick)
    pressure = pressure or hasKind(emitted, "sustainedPressure")
end
check("sustained pressure fires after three seconds", pressure)
local later = classifier:Step({ x = 280, y = 0, vx = 5.1, vy = 0 }, "playing", 186)
check("sustained pressure does not fire each tick", not hasKind(later, "sustainedPressure"))

local nearMiss = MatchAudioEvents.new(Profile):Step({
    x = 358, y = 78, vx = 3.2, vy = 0,
}, "playing", 10)
check("ball just outside the goal opening is a near miss", hasKind(nearMiss, "nearMiss"))
local quiet = MatchAudioEvents.new(Profile):Step({
    x = 0, y = 0, vx = 1, vy = 0,
}, "playing", 1)
check("ordinary midfield movement creates no crowd event", #quiet == 0)
check("non-playing phase clears pressure tracking",
    #classifier:Step({ x = 280, y = 0, vx = 5.1, vy = 0 }, "kickoff", 190) == 0)

local shotClassifier = MatchAudioEvents.new(Profile)
local onTarget = shotClassifier:ObserveKick(
    { x = 200, y = 0, vx = 5.2, vy = 0 },
    { id = 3, team = "red" },
    100
)
check("a real kick projected inside the goal is registered as a shot on target",
    hasKind(onTarget, "shotOnTarget"))
check("shot event includes its shooter and target side",
    onTarget[1] ~= nil and onTarget[1].shooterId == 3 and onTarget[1].targetSide == "right")
check("same shooter cannot spam duplicate shot reactions inside the cooldown",
    #shotClassifier:ObserveKick({ x = 205, y = 0, vx = 5.0, vy = 0 }, { id = 3, team = "red" }, 101) == 0)

local boxThreat = MatchAudioEvents.new(Profile):Step({
    x = 300, y = 0, vx = 3.2, vy = 0,
}, "playing", 20)
check("a fast ball entering the goalmouth danger area creates a box threat",
    hasKind(boxThreat, "boxThreat"))

local kickoff = {}
KickoffTimer.Start(kickoff, "blue")
local expiredTeam = nil
for _ = 1, 419 do
    expiredTeam = KickoffTimer.Advance(kickoff, 420)
end
check("kickoff owner retains possession restriction for the first 419 ticks",
    expiredTeam == nil and kickoff.kickoffTeam == "blue" and kickoff.kickoffWaitTicks == 419)
expiredTeam = KickoffTimer.Advance(kickoff, 420)
check("kickoff expires exactly at 420 ticks (7 seconds at 60 Hz)", expiredTeam == "blue")
check("opponent is allowed to take the ball after timeout",
    kickoff.kickoffTeam == nil and kickoff.kickoffWaitTicks == 0)
KickoffTimer.Start(kickoff, "red")
KickoffTimer.Clear(kickoff)
check("taking the kickoff early clears the timeout counter",
    kickoff.kickoffTeam == nil and kickoff.kickoffWaitTicks == 0)

local fakeAudio = {
    calls = 0,
    PlayExternalCue = function(self, layer, soundId, startSec, endSec, options)
        self.calls += 1
        return true
    end,
}
local chants = ChantDirector.new(fakeAudio)
check("chant director defaults to no unverified chants", not chants:IsReady())
check("unconfigured chant director does not label generic crowd noise", not chants:HandleEvent("goalScored"))
check("verified chant pattern can be registered", chants:RegisterPattern("home-chant", {
    events = { goalScored = true, sustainedPressure = true },
    cooldown = 0,
    clips = { { soundId = 123456789, startSec = 2, endSec = 8, volume = 0.2 } },
}))
check("chant director becomes ready when clips are registered", chants:IsReady())
check("registered chant uses the shared playback-region channel",
    chants:HandleEvent("goalScored") and fakeAudio.calls == 1)
chants:RemovePattern("home-chant")
check("removing last chant pattern disables playback", not chants:IsReady())

print(string.format("PASS %d stadium audio checks", passed))
