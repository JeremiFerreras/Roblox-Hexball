-- Banco de fluidez: un disco a velocidad constante pasa por un servidor y una red imperfectos y se
-- mide lo que SnapshotBuffer dibuja en cada fotograma. No es una suite (no falla): imprime números.
--   luau tests/luau/smoothness-bench.luau
local SnapshotBuffer = require("../../src/ReplicatedStorage/HaxballLab/SnapshotBuffer")

local Bench = {}
local SPEED = 3 -- unidades por tick
local TICK = 1 / 60

-- Generador propio para que cada corrida sea idéntica.
local function rng(seed)
    local state = seed
    return function()
        state = (state * 48271) % 2147483647
        return state / 2147483647
    end
end

-- cfg: delay, jitter (ms), loss (0..1), burstMs, fps, step = {at, delay}, stall = {every, ms}
function Bench.run(cfg, seed)
    local random = rng(seed or 7)
    local duration = 30
    local packets = {}
    local publishedAt = {}
    local now, tick, accumulator = 0, 0, 0
    local nextStall = cfg.stall and cfg.stall.every or math.huge
    while now < duration do
        local dt = TICK + (random() - 0.5) * 0.002
        if now >= nextStall then
            dt = cfg.stall.ms / 1000
            nextStall += cfg.stall.every
        end
        now += dt
        accumulator += math.min(dt, 0.25)
        local iterations = 0
        while accumulator >= TICK and iterations < 8 do
            accumulator -= TICK
            tick += 1
            iterations += 1
        end
        if iterations >= 8 and accumulator >= TICK then
            accumulator = 0
        end
        if iterations > 0 then
            publishedAt[tick] = now
        end
        if iterations > 0 and random() >= (cfg.loss or 0) then
            local base = cfg.delay or 40
            if cfg.step and now >= cfg.step.at then
                base = cfg.step.delay
            end
            local arrival = now + (base + random() * (cfg.jitter or 0)) / 1000
            if cfg.burstMs then
                local window = cfg.burstMs / 1000
                arrival = math.ceil(arrival / window) * window
            end
            table.insert(packets, { at = arrival, tick = tick })
        end
    end
    table.sort(packets, function(a, b)
        if a.at == b.at then
            return a.tick < b.tick
        end
        return a.at < b.at
    end)

    local buffer = SnapshotBuffer.new()
    local frame = 1 / (cfg.fps or 60)
    local clientRandom = rng((seed or 7) + 1000)
    local index, time, lastTime, lastX = 1, 0, nil, nil
    local frames, frozen, jumps, errorSum, lagSum = 0, 0, 0, 0, 0
    while time < duration - 0.5 do
        time += frame * (1 + (clientRandom() - 0.5) * 0.1)
        while packets[index] and packets[index].at <= time do
            local p = packets[index]
            buffer:push({
                matchId = 1,
                round = 1,
                tick = p.tick,
                matchPhase = "playing",
                coreMode = true,
                ball = { x = p.tick * SPEED, y = 0, vx = SPEED, vy = 0 },
                players = {},
            }, time)
            index += 1
        end
        local poses = buffer:sample(time)
        if poses then
            local x = poses.ball.x
            if lastX and time > 3 then
                -- 1 = el disco avanzó justo lo que correspondía a este fotograma.
                local ratio = (x - lastX) / (SPEED * 60 * (time - lastTime))
                frames += 1
                if ratio < 0.5 then
                    frozen += 1
                elseif ratio > 1.5 then
                    jumps += 1
                end
                errorSum += (ratio - 1) ^ 2
                -- Edad de lo dibujado: ahora menos el momento en que el servidor produjo ese instante.
                local drawn = x / SPEED
                local before, after = math.floor(drawn), math.ceil(drawn)
                while before > 0 and not publishedAt[before] do before -= 1 end
                while after < tick and not publishedAt[after] do after += 1 end
                local from = publishedAt[before] or 0
                local to = publishedAt[after] or from
                local alpha = after > before and (drawn - before) / (after - before) or 0
                lagSum += (time - (from + (to - from) * alpha)) * 1000
            end
            lastX, lastTime = x, time
        end
    end
    return {
        frozenPct = frozen / frames * 100,
        jumpPct = jumps / frames * 100,
        roughness = math.sqrt(errorSum / frames),
        lagMs = lagSum / frames,
    }
end

Bench.cases = {
    { "red limpia", { delay = 40 } },
    { "jitter 20 ms", { delay = 40, jitter = 20 } },
    { "jitter 60 ms + 3% perdida", { delay = 80, jitter = 60, loss = 0.03 } },
    { "rafagas de 33 ms", { delay = 40, jitter = 5, burstMs = 33.3 } },
    { "ping sube 40 -> 120 ms", { delay = 40, jitter = 8, step = { at = 8, delay = 120 } } },
    { "ping baja 120 -> 40 ms", { delay = 120, jitter = 8, step = { at = 8, delay = 40 } } },
    { "tiron de servidor 300 ms", { delay = 40, jitter = 8, stall = { every = 7, ms = 300 } } },
    { "monitor 144 Hz, jitter 20", { delay = 40, jitter = 20, fps = 144 } },
    { "movil 30 FPS, jitter 20", { delay = 40, jitter = 20, fps = 30 } },
}

print(string.format("%-28s %9s %8s %10s %8s", "caso", "congel.%", "salto%", "aspereza", "lag ms"))
for _, case in ipairs(Bench.cases) do
    local r = Bench.run(case[2])
    print(string.format("%-28s %9.2f %8.2f %10.3f %8.1f", case[1], r.frozenPct, r.jumpPct, r.roughness, r.lagMs))
end
