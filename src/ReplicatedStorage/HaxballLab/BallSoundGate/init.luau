-- Which ball interactions a listener should hear. Pure logic shared by the server (live match)
-- and the menu showcase, so both sound the same.
-- A player resting against or pushing the ball touches it on almost every physics tick; only a
-- new hit, a firm hit, or the next step of a travelling dribble is audible.
local Gate = {
    CooldownTicks = 8, -- minimum spacing between two touch sounds, or two kick sounds
    ContactGapTicks = 6, -- a contact after this long without one is a new hit
    -- Closing speed (units per tick) of a real bounce. Pushing or squeezing the ball stays below
    -- this even though it collides again on every tick.
    FirmApproach = 0.8,
    DribbleSpeed = 1.0, -- ball speed at which continuous contact counts as dribbling
    DribbleTicks = 20, -- continuous dribbling taps at most about three times per second
}
Gate.__index = Gate

function Gate.new()
    return setmetatable({ contacts = {}, lastSoundTick = -math.huge, lastKickTick = -math.huge }, Gate)
end

-- A confirmed kick. Only another kick can silence it: a kick usually follows a dribble touch
-- and must never be swallowed by it.
function Gate:Kick(tick)
    if tick - self.lastKickTick < Gate.CooldownTicks then
        return false
    end
    self.lastKickTick, self.lastSoundTick = tick, tick
    return true
end

-- Call for every player-ball contact, in tick order. `approach` is the closing speed just before
-- the collision (units per tick).
function Gate:Touch(playerId, tick, approach, ballSpeed)
    local previous = self.contacts[playerId]
    self.contacts[playerId] = tick
    local elapsed = tick - self.lastSoundTick
    if elapsed < Gate.CooldownTicks then
        return false
    end
    local audible = previous == nil
        or tick - previous > Gate.ContactGapTicks
        or approach >= Gate.FirmApproach
        or (ballSpeed >= Gate.DribbleSpeed and elapsed >= Gate.DribbleTicks)
    if audible then
        self.lastSoundTick = tick
    end
    return audible
end

return Gate
