-- Banco de formas de interpolacion: comparan ERROR DE POSICION contra la verdad en movimiento real
-- (giros, golpes, rebotes), no a velocidad constante. No es una suite: imprime numeros.
--   luau tests/luau/interp-methods-bench.luau
local EPSILON = 1e-6
local function hermiteAxis(p0, p1, v0, v1, alpha, duration)
    local delta = p1 - p0
    local tangent0 = v0 * duration
    local tangent1 = v1 * duration

    if math.abs(delta) > EPSILON then
        -- A tangent pointing against the segment would make the disc visibly reverse
        -- before the authoritative collision has actually happened.
        if tangent0 * delta < 0 then tangent0 = 0 end
        if tangent1 * delta < 0 then tangent1 = 0 end

        -- Fritsch-Carlson limiter: retain the velocity curve without overshooting
        -- the interval endpoints when the body is moving monotonically.
        local a = tangent0 / delta
        local b = tangent1 / delta
        local magnitude = a * a + b * b
        if magnitude > 9 then
            local limiter = 3 / math.sqrt(magnitude)
            tangent0 = limiter * a * delta
            tangent1 = limiter * b * delta
        end
    elseif v0 * v1 >= 0 then
        -- Equal endpoints with same-direction tangents are normally a stationary
        -- contact. Do not invent a loop between identical authoritative positions.
        tangent0, tangent1 = 0, 0
    end

    local t2 = alpha * alpha
    local t3 = t2 * alpha
    local h00 = 2 * t3 - 3 * t2 + 1
    local h10 = t3 - 2 * t2 + alpha
    local h01 = -2 * t3 + 3 * t2
    local h11 = t3 - t2
    local value = h00 * p0 + h10 * tangent0 + h01 * p1 + h11 * tangent1

    -- If a collision changes direction between samples, allow a small velocity-based
    -- excursion, but never a large spline loop that can cross half the field.
    local excursion = math.max(math.abs(v0), math.abs(v1)) * duration * 0.25
    local low = math.min(p0, p1) - excursion
    local high = math.max(p0, p1) + excursion
    return math.clamp(value, low, high)
end

local TURN_MIN_SPEED = 0.75
-- A velocity that reverses between two states means a bounce or a kick happened in between. A spline would round
-- the corner off (the ball is drawn short of the wall, or curves back early); the real path is two straight legs:
-- out at v0 to the turning point, back at v1. The turn tick follows from both endpoints, with no wall position
-- needed. Returns nil whenever the figures do not describe a clean turn, and the caller keeps the spline.
local function turnAxisNew(p0, p1, v0, v1, alpha, duration)
    local s0, s1 = math.abs(v0), math.abs(v1)
    if s0 < TURN_MIN_SPEED or s1 < TURN_MIN_SPEED or v0 * v1 >= 0 then
        return nil
    end
    local sign = v0 > 0 and 1 or -1
    local turnAt = ((p1 - p0) * sign + s1 * duration) / (s0 + s1)
    if turnAt ~= turnAt or turnAt < 0 or turnAt > duration then
        return nil
    end
    local t = alpha * duration
    if t <= turnAt then
        return p0 + sign * s0 * t
    end
    return p1 + sign * s1 * (duration - t)
end

local function hermiteAxisNew(p0, p1, v0, v1, alpha, duration)
    local delta = p1 - p0
    local tangent0 = v0 * duration
    local tangent1 = v1 * duration

    if math.abs(delta) > EPSILON then
        -- A tangent pointing against the segment would make the disc visibly reverse
        -- before the authoritative collision has actually happened.
        if tangent0 * delta < 0 then tangent0 = 0 end
        if tangent1 * delta < 0 then tangent1 = 0 end

        -- Fritsch-Carlson limiter: retain the velocity curve without overshooting
        -- the interval endpoints when the body is moving monotonically.
        local a = tangent0 / delta
        local b = tangent1 / delta
        local magnitude = a * a + b * b
        if magnitude > 9 then
            local limiter = 3 / math.sqrt(magnitude)
            tangent0 = limiter * a * delta
            tangent1 = limiter * b * delta
        end
    elseif v0 * v1 >= 0 then
        -- Equal endpoints with same-direction tangents are normally a stationary
        -- contact. Do not invent a loop between identical authoritative positions.
        tangent0, tangent1 = 0, 0
    end

    local t2 = alpha * alpha
    local t3 = t2 * alpha
    local h00 = 2 * t3 - 3 * t2 + 1
    local h10 = t3 - 2 * t2 + alpha
    local h01 = -2 * t3 + 3 * t2
    local h11 = t3 - t2
    local value = h00 * p0 + h10 * tangent0 + h01 * p1 + h11 * tangent1

    -- If a collision changes direction between samples, allow a small velocity-based
    -- excursion, but never a large spline loop that can cross half the field.
    local excursion = math.max(math.abs(v0), math.abs(v1)) * duration * 0.25
    local low = math.min(p0, p1) - excursion
    local high = math.max(p0, p1) + excursion
    local turned = turnAxisNew(p0, p1, v0, v1, alpha, duration)
    if turned then
        -- Same bound as the spline: a clean turn may overshoot the endpoints by the excursion, no more.
        return math.clamp(turned, low, high)
    end
    return math.clamp(value, low, high)
end

local function rng(seed)
    local state = seed
    return function()
        state = (state * 48271) % 2147483647
        return state / 2147483647
    end
end

-- Verdad: la fisica del juego a mano (aceleracion, rozamiento por tick, rebote, golpes de balon).
local function simulate(kind, ticks, random)
    local damping = kind == "ball" and 0.99 or 0.96
    local x, y, vx, vy = 0, 0, 0, 0
    local dx, dy, hold = 0, 0, 0
    local out = {}
    for t = 0, ticks do
        out[t] = { x = x, y = y, vx = vx, vy = vy }
        if kind == "player" then
            if hold <= 0 then
                local angle = math.floor(random() * 9) * math.pi / 4
                local moving = random() < 0.85
                dx, dy = moving and math.cos(angle) or 0, moving and math.sin(angle) or 0
                hold = 8 + math.floor(random() * 30)
            end
            hold -= 1
            vx += dx * 0.1
            vy += dy * 0.1
        elseif random() < 0.02 then
            -- golpe: la velocidad cambia de golpe
            local angle = random() * math.pi * 2
            local power = 4 + random() * 6
            vx, vy = math.cos(angle) * power, math.sin(angle) * power
        end
        x += vx
        y += vy
        if kind == "ball" then
            if math.abs(x) > 370 then x = math.sign(x) * 370 vx = -vx end
            if math.abs(y) > 170 then y = math.sign(y) * 170 vy = -vy end
        end
        vx *= damping
        vy *= damping
    end
    return out, damping
end

local methods = {}
function methods.linear(a, b, alpha)
    return a.x + (b.x - a.x) * alpha, a.y + (b.y - a.y) * alpha
end
function methods.hermite(a, b, alpha, duration)
    return hermiteAxis(a.x, b.x, a.vx, b.vx, alpha, duration), hermiteAxis(a.y, b.y, a.vy, b.vy, alpha, duration)
end
-- Misma curva pero los extremos dan la pendiente real por tick: el rozamiento hace que la velocidad
-- guardada no sea la que movio el disco; se usa la media del tramo para decidir si hay giro.
function methods.hermiteNew(a, b, alpha, duration)
    return hermiteAxisNew(a.x, b.x, a.vx, b.vx, alpha, duration), hermiteAxisNew(a.y, b.y, a.vy, b.vy, alpha, duration)
end
function methods.dragShape(a, b, alpha, duration, damping)
    -- Trayectoria de vuelo libre con rozamiento: x(t) = p0 + (p1 - p0) * (1 - d^t) / (1 - d^T).
    local k = (1 - damping ^ (alpha * duration)) / (1 - damping ^ duration)
    return a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k
end
-- Hermite cuyo tangente se recorta si el segmento no es coherente con vuelo libre (golpe o rebote en medio):
-- entonces se vuelve a la recta, que no puede inventar un arco.
function methods.hermiteOrLine(a, b, alpha, duration, damping)
    local hx, hy = methods.hermite(a, b, alpha, duration)
    local expectedX = a.vx * (1 - damping ^ duration) / (1 - damping)
    local expectedY = a.vy * (1 - damping ^ duration) / (1 - damping)
    local off = math.sqrt((b.x - a.x - expectedX) ^ 2 + (b.y - a.y - expectedY) ^ 2)
    if off > 1.5 * duration then
        return methods.linear(a, b, alpha)
    end
    return hx, hy
end

-- Eje con velocidad de signo contrario en los extremos: hubo un rebote o un golpe en medio. Sin conocer la
-- pared, el disco va con v0 hasta el punto de giro y vuelve con v1: dos tramos rectos que encajan con p0 y p1.
local function turnAxis(p0, p1, v0, v1, alpha, duration)
    local s0, s1 = math.abs(v0), math.abs(v1)
    local sign = v0 > 0 and 1 or -1
    local turnAt = ((p1 - p0) * sign + s1 * duration) / (s0 + s1) -- ticks hasta el giro
    if turnAt ~= turnAt or turnAt < 0 or turnAt > duration then
        return nil
    end
    local t = alpha * duration
    if t <= turnAt then
        return p0 + sign * s0 * t
    end
    return p1 + sign * s1 * (duration - t)
end
function methods.turnAware(a, b, alpha, duration, damping)
    local hx, hy = methods.hermite(a, b, alpha, duration)
    local x, y = hx, hy
    if a.vx * b.vx < 0 then
        x = turnAxis(a.x, b.x, a.vx, b.vx, alpha, duration) or hx
    end
    if a.vy * b.vy < 0 then
        y = turnAxis(a.y, b.y, a.vy, b.vy, alpha, duration) or hy
    end
    return x, y
end

local order = { "linear", "hermite", "hermiteNew", "turnAware" }
for _, kind in ipairs({ "player", "ball" }) do
    for _, profile in ipairs({ "30 Hz fijo", "30 Hz con huecos" }) do
        local random = rng(11)
        local truth, damping = simulate(kind, 60 * 120, random)
        local sums, maxima, count = {}, {}, 0
        for _, m in ipairs(order) do sums[m], maxima[m] = 0, 0 end
        local t = 0
        while t < 60 * 120 - 8 do
            local gap = 2
            if profile == "30 Hz con huecos" and random() < 0.25 then
                gap = 3 + math.floor(random() * 2)
            end
            local a, b = truth[t], truth[t + gap]
            for step = 1, gap * 4 - 1 do
                local alpha = step / (gap * 4)
                local tx = truth[t].x + (truth[t + gap].x - truth[t].x) * 0 -- placeholder
                local tick = t + alpha * gap
                local lower = math.floor(tick)
                local frac = tick - lower
                local p0, p1 = truth[lower], truth[lower + 1]
                local ex, ey = p0.x + (p1.x - p0.x) * frac, p0.y + (p1.y - p0.y) * frac
                count += 1
                for _, m in ipairs(order) do
                    local px, py = methods[m](a, b, alpha, gap, damping)
                    local err = math.sqrt((px - ex) ^ 2 + (py - ey) ^ 2)
                    sums[m] += err * err
                    if err > maxima[m] then maxima[m] = err end
                end
            end
            t += gap
        end
        print(string.format("%s, %s", kind, profile))
        for _, m in ipairs(order) do
            print(string.format("   %-14s error medio %.3f  maximo %.2f unidades", m, math.sqrt(sums[m] / count), maxima[m]))
        end
    end
end
