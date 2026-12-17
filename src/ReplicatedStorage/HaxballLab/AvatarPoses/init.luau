-- The gestures of the profile's 3D player, as data: joint angles over time. Pure Luau (no Roblox types), so it
-- is unit-tested; AvatarStage turns a pose into part positions.
--
-- Angles are degrees {x, y, z} on the R15 joints. Shoulder/hip +x raises the limb forward; the right shoulder
-- opens outward with +z and the left one with -z; elbows bend with +x, knees with -x; neck +x looks up and
-- waist -x bows. `lift` (jump), `yaw` (turn) and `ball` {x, y, z} move the whole player or the ball: distances
-- are fractions of the player's height, +x is the player's right and -z is in front of them.
local AvatarPoses = {}

AvatarPoses.Joints = { "Waist", "Neck", "RightShoulder", "RightElbow", "RightWrist", "LeftShoulder", "LeftElbow",
	"LeftWrist", "RightHip", "RightKnee", "RightAnkle", "LeftHip", "LeftKnee", "LeftAnkle" }

-- Where the ball waits: by the right foot, a step ahead.
AvatarPoses.BallRest = { 0.2, 0.085, -0.17 }

local DOWN = { RightShoulder = { 0, 0, 7 }, LeftShoulder = { 0, 0, -7 }, RightElbow = { 8, 0, 0 }, LeftElbow = { 8, 0, 0 } }

local function with(...)
	local result = {}
	for _, part in ipairs({ DOWN, ... }) do
		for key, value in pairs(part) do
			result[key] = value
		end
	end
	return result
end

local function ball(x, y, z)
	return { ball = { x, y, z } }
end

local rest = ball(AvatarPoses.BallRest[1], AvatarPoses.BallRest[2], AvatarPoses.BallRest[3])
local kneeRight = { RightHip = { 82, 0, 0 }, RightKnee = { -88, 0, 0 }, RightShoulder = { -10, 0, 28 },
	LeftShoulder = { 15, 0, -40 }, Neck = { -22, 0, 0 }, Waist = { -6, 0, 0 } }
local kneeLeft = { LeftHip = { 82, 0, 0 }, LeftKnee = { -88, 0, 0 }, LeftShoulder = { -10, 0, -28 },
	RightShoulder = { 15, 0, 40 }, Neck = { -22, 0, 0 }, Waist = { -6, 0, 0 } }
local crouch = { RightHip = { 50, 0, 0 }, LeftHip = { 50, 0, 0 }, RightKnee = { -90, 0, 0 }, LeftKnee = { -90, 0, 0 },
	RightAnkle = { 38, 0, 0 }, LeftAnkle = { 38, 0, 0 }, Waist = { -18, 0, 0 } }

-- { name, keys = { { time, pose }, ... } }. Every gesture starts and ends standing.
AvatarPoses.Gestures = {
	{ name = "DOMINADAS", keys = {
		{ 0, with(rest) },
		{ 0.35, with({ RightHip = { 30, 0, 0 }, RightKnee = { -30, 0, 0 }, Neck = { -28, 0, 0 } }, ball(0.1, 0.09, -0.2)) },
		{ 0.6, with({ RightHip = { 52, 0, 0 }, RightKnee = { -20, 0, 0 }, Neck = { -20, 0, 0 } }, ball(0.09, 0.45, -0.3)) },
		{ 0.95, with(kneeRight, ball(0.09, 0.54, -0.2)) },
		{ 1.3, with(ball(0, 0.9, -0.2), { Neck = { 16, 0, 0 } }) },
		{ 1.65, with(kneeLeft, ball(-0.09, 0.54, -0.2)) },
		{ 2.05, with(ball(0, 1.02, -0.18), { Neck = { 22, 0, 0 } }, crouch) },
		{ 2.5, with(crouch, ball(0.05, 0.62, -0.22)) },
		{ 2.9, with({ RightHip = { 42, 0, 0 }, RightKnee = { -48, 0, 0 }, Neck = { -20, 0, 0 } }, ball(0.1, 0.19, -0.24)) },
		{ 3.3, with({ RightHip = { 26, 0, 0 }, RightKnee = { -30, 0, 0 }, RightShoulder = { 0, 0, 24 },
			LeftShoulder = { 0, 0, -24 }, Neck = { 8, 0, 0 } }, ball(0.09, 0.085, -0.19)) },
		{ 3.9, with({ RightHip = { 26, 0, 0 }, RightKnee = { -30, 0, 0 }, RightShoulder = { 30, -30, 14 },
			RightElbow = { 105, 0, 0 }, LeftShoulder = { 30, 30, -14 }, LeftElbow = { 112, 0, 0 }, Neck = { 10, 0, 0 } },
			ball(0.09, 0.085, -0.19)) },
		{ 4.6, with(rest) },
	} },
	{ name = "GIRO EN EL AIRE", keys = {
		{ 0, with(rest) },
		{ 0.35, with(crouch, { RightShoulder = { -45, 0, 15 }, LeftShoulder = { -45, 0, -15 } }, rest) },
		{ 0.65, with({ lift = 0.24, yaw = 180, RightShoulder = { 165, 0, 14 }, LeftShoulder = { 20, 0, -20 },
			LeftElbow = { 95, 0, 0 }, RightKnee = { -55, 0, 0 }, LeftKnee = { -30, 0, 0 } }, rest) },
		{ 0.98, with({ yaw = 360, RightShoulder = { 150, 0, 20 }, RightElbow = { 20, 0, 0 } }, crouch, rest) },
		{ 1.35, with({ yaw = 360, RightShoulder = { 70, 0, 30 }, RightElbow = { 40, 0, 0 }, Neck = { 8, 0, 0 } }, rest) },
		{ 1.65, with({ yaw = 360, RightShoulder = { 20, 0, 24 }, RightElbow = { 125, 0, 0 }, Waist = { -12, 14, 0 },
			RightHip = { 0, 0, 8 }, LeftHip = { 0, 0, -8 }, Neck = { 12, 0, 0 } }, rest) },
		{ 2.3, with({ yaw = 360, RightShoulder = { 20, 0, 24 }, RightElbow = { 120, 0, 0 }, Waist = { -8, 10, 0 },
			RightHip = { 0, 0, 8 }, LeftHip = { 0, 0, -8 }, Neck = { 12, 0, 0 } }, rest) },
		{ 2.9, with({ yaw = 360 }, rest) },
	} },
	{ name = "PLANEO", keys = {
		{ 0, with(rest) },
		{ 0.4, with({ RightShoulder = { 0, 0, 92 }, LeftShoulder = { 0, 0, -92 }, Waist = { -14, 0, 14 },
			RightHip = { -22, 0, 0 }, RightKnee = { -45, 0, 0 } }, rest) },
		{ 1.0, with({ yaw = 130, RightShoulder = { 0, 0, 80 }, LeftShoulder = { 0, 0, -102 }, Waist = { -14, 0, -18 },
			LeftHip = { -22, 0, 0 }, LeftKnee = { -45, 0, 0 } }, rest) },
		{ 1.6, with({ yaw = 260, RightShoulder = { 0, 0, 102 }, LeftShoulder = { 0, 0, -80 }, Waist = { -14, 0, 18 },
			RightHip = { -22, 0, 0 }, RightKnee = { -45, 0, 0 } }, rest) },
		{ 2.15, with({ yaw = 360, RightShoulder = { 88, 0, 4 }, LeftShoulder = { 0, 0, -26 }, LeftElbow = { 60, 0, 0 },
			Neck = { 6, 0, 0 } }, rest) },
		{ 2.8, with({ yaw = 360, RightShoulder = { 88, 0, 4 }, LeftShoulder = { 0, 0, -26 }, LeftElbow = { 60, 0, 0 },
			Neck = { 6, 0, 0 } }, rest) },
		{ 3.4, with({ yaw = 360 }, rest) },
	} },
	{ name = "DEDICATORIA", keys = {
		{ 0, with(rest) },
		{ 0.4, with({ RightShoulder = { 30, 0, -6 }, RightElbow = { 118, 0, 0 }, Neck = { -14, 0, 0 } }, rest) },
		{ 0.6, with({ RightShoulder = { 46, 0, 6 }, RightElbow = { 92, 0, 0 }, Neck = { -14, 0, 0 } }, rest) },
		{ 0.8, with({ RightShoulder = { 30, 0, -6 }, RightElbow = { 118, 0, 0 }, Neck = { -10, 0, 0 } }, rest) },
		{ 1.35, with({ RightShoulder = { 168, 0, 10 }, RightElbow = { 4, 0, 0 }, LeftShoulder = { 0, 0, -30 },
			Neck = { 26, 0, 0 }, Waist = { 8, 0, 0 } }, rest) },
		{ 2.2, with({ RightShoulder = { 168, 0, 10 }, RightElbow = { 4, 0, 0 }, LeftShoulder = { 0, 0, -30 },
			Neck = { 26, 0, 0 }, Waist = { 8, 0, 0 } }, rest) },
		{ 2.65, with({ RightShoulder = { 88, 0, 2 }, LeftShoulder = { 0, 0, -18 }, Neck = { 4, 0, 0 },
			Waist = { 0, 10, 0 } }, rest) },
		{ 3.2, with({ RightShoulder = { 88, 0, 2 }, LeftShoulder = { 0, 0, -18 }, Neck = { 4, 0, 0 },
			Waist = { 0, 10, 0 } }, rest) },
		{ 3.7, with(rest) },
	} },
	{ name = "REVERENCIA", keys = {
		{ 0, with(rest) },
		{ 0.5, with({ RightShoulder = { 0, 0, 100 }, LeftShoulder = { 0, 0, -100 }, Neck = { 12, 0, 0 } }, rest) },
		{ 1.15, with({ RightShoulder = { 55, -40, -8 }, RightElbow = { 100, 0, 0 }, LeftShoulder = { -30, 0, -70 },
			Waist = { -46, 0, 0 }, Neck = { -18, 0, 0 }, RightHip = { -16, 0, 0 }, RightKnee = { -28, 0, 0 },
			LeftHip = { 12, 0, 0 }, LeftKnee = { -14, 0, 0 } }, rest) },
		{ 1.95, with({ RightShoulder = { 55, -40, -8 }, RightElbow = { 100, 0, 0 }, LeftShoulder = { -30, 0, -70 },
			Waist = { -46, 0, 0 }, Neck = { 20, 0, 0 }, RightHip = { -16, 0, 0 }, RightKnee = { -28, 0, 0 },
			LeftHip = { 12, 0, 0 }, LeftKnee = { -14, 0, 0 } }, rest) },
		{ 2.6, with({ RightShoulder = { 25, 0, 40 }, RightElbow = { 110, 0, 0 }, LeftShoulder = { 0, 0, -22 },
			LeftElbow = { 40, 0, 0 }, Neck = { 6, 0, -10 } }, rest) },
		{ 3.3, with(rest) },
	} },
}

function AvatarPoses.duration(index)
	local keys = AvatarPoses.Gestures[index].keys
	return keys[#keys][1]
end

local ZERO = { 0, 0, 0 }

local function mix(a, b, t)
	return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
end

local function blend(a, b, t)
	local pose = { joints = {} }
	for _, joint in ipairs(AvatarPoses.Joints) do
		pose.joints[joint] = mix(a[joint] or ZERO, b[joint] or ZERO, t)
	end
	pose.lift = (a.lift or 0) + ((b.lift or 0) - (a.lift or 0)) * t
	pose.yaw = (a.yaw or 0) + ((b.yaw or 0) - (a.yaw or 0)) * t
	pose.ball = mix(a.ball or AvatarPoses.BallRest, b.ball or AvatarPoses.BallRest, t)
	return pose
end

-- The pose of gesture `index` at `time` seconds (held on the last key afterwards).
function AvatarPoses.gesture(index, time)
	local keys = AvatarPoses.Gestures[index].keys
	for key = 2, #keys do
		local a, b = keys[key - 1], keys[key]
		if time < b[1] then
			local t = math.clamp((time - a[1]) / (b[1] - a[1]), 0, 1)
			return blend(a[2], b[2], t * t * (3 - 2 * t))
		end
	end
	local last = keys[#keys][2]
	return blend(last, last, 0)
end

-- Standing: breathing and a slow look around.
function AvatarPoses.idle(time)
	local breath, look = math.sin(time * 2.1), math.sin(time * 0.55)
	return blend(with({ Waist = { breath * 1.6, look * 4, 0 }, Neck = { -breath, look * 14, 0 },
		RightShoulder = { breath * 2, 0, 7 + breath * 1.5 }, LeftShoulder = { breath * 2, 0, -7 - breath * 1.5 } }, rest),
		with(rest), 0)
end

-- A random gesture other than `previous`. `roll` is in [0, 1).
function AvatarPoses.pick(previous, roll)
	local total = #AvatarPoses.Gestures
	if not previous then
		return math.min(total, 1 + math.floor(roll * total))
	end
	local index = math.min(total - 1, 1 + math.floor(roll * (total - 1)))
	return index >= previous and index + 1 or index
end

return AvatarPoses
