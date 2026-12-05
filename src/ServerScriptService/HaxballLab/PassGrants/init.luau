-- Cosmetics bought with Robux (game passes). The server alone decides: a cosmetic is saved for good
-- only when Roblox says the pass is Owned. The purchase signal is just a reason to ask (it can be
-- fired without a purchase), and a free trial (Active without Owned) grants nothing permanent.
--
-- options:
--   catalog                      ShopCatalog (Cosmetics, passFor, cosmeticForPass)
--   check(player, passId)        -> { Owned, Active }; may throw
--   wallet.ready(player)         the stored wallet is loaded
--   wallet.owns(player, id)
--   wallet.grant(player, id, passId, wear)
--   reply(player, kind, id, ok, reason)
local PassGrants = {}
PassGrants.__index = PassGrants

PassGrants.JOIN_DELAYS = { 0, 2, 5 } -- seconds before each try
PassGrants.PURCHASE_DELAYS = { 0, 2, 5, 10, 20 }
PassGrants.RESTORE_COOLDOWN = 30
PassGrants.GIVE_UP_AFTER = 3

function PassGrants.new(options)
	return setmetatable({
		catalog = options.catalog,
		check = options.check,
		wallet = options.wallet,
		reply = options.reply,
		sweeping = {},
		buying = {},
		restoredAt = {},
	}, PassGrants)
end

local function present(player)
	return player.Parent ~= nil
end

function PassGrants:_waitForWallet(player)
	while present(player) and not self.wallet.ready(player) do
		task.wait(0.2)
	end
	return present(player)
end

-- true: owned; false: Roblox says it is not; nil: it could not be asked.
function PassGrants:_owned(player, passId, delays, waitForPurchase)
	local answer = nil
	for _, delay in ipairs(delays) do
		if delay > 0 then
			task.wait(delay)
		end
		if not present(player) then
			return nil
		end
		local ok, ownership = pcall(self.check, player, passId)
		if ok and type(ownership) == "table" then
			if ownership.Owned == true then
				return true
			end
			answer = false
			if not waitForPurchase then
				break
			end
		end
	end
	return answer
end

-- Gives every cosmetic whose pass the player already owns (bought earlier, on the website, or just
-- before a disconnection). Returns how many were given and how many could not be checked.
function PassGrants:_sweep(player)
	local granted, unchecked = 0, 0
	if self.sweeping[player] or not self:_waitForWallet(player) then
		return granted, unchecked
	end
	self.sweeping[player] = true
	local silent = 0 -- unanswered in a row: after a few, Roblox is taken to be unreachable
	for _, item in ipairs(self.catalog.Cosmetics) do
		if silent >= PassGrants.GIVE_UP_AFTER then
			break
		end
		local pass = self.catalog.passFor(item.id)
		if pass and present(player) and not self.wallet.owns(player, item.id) then
			local owned = self:_owned(player, pass.id, PassGrants.JOIN_DELAYS, false)
			silent = owned == nil and silent + 1 or 0
			if owned and present(player) and not self.wallet.owns(player, item.id) then
				self.wallet.grant(player, item.id, pass.id, false)
				granted += 1
			elseif owned == nil then
				unchecked += 1
			end
		end
	end
	self.sweeping[player] = nil
	return granted, unchecked
end

function PassGrants:PlayerAdded(player)
	task.spawn(function()
		self:_sweep(player)
	end)
end

function PassGrants:PlayerRemoving(player)
	self.sweeping[player] = nil
	self.buying[player] = nil
	self.restoredAt[player] = nil
end

-- "Check my purchases" from the shop.
function PassGrants:Restore(player)
	local now = os.clock()
	if self.sweeping[player] or (self.restoredAt[player] and now - self.restoredAt[player] < PassGrants.RESTORE_COOLDOWN) then
		self.reply(player, "restore", "", false, "too-fast")
		return
	end
	self.restoredAt[player] = now
	task.spawn(function()
		local granted, unchecked = self:_sweep(player)
		if present(player) then
			if granted == 0 and unchecked > 0 then
				self.reply(player, "restore", "", false, "unverified")
			else
				self.reply(player, "restore", "", true, tostring(granted))
			end
		end
	end)
end

function PassGrants:PurchaseFinished(player, passId, purchased)
	local id = self.catalog.cosmeticForPass(passId)
	if not purchased or not id then
		return
	end
	local buying = self.buying[player] or {}
	self.buying[player] = buying
	if buying[id] then
		return
	end
	buying[id] = true
	task.spawn(function()
		if self:_waitForWallet(player) and not self.wallet.owns(player, id) then
			local owned = self:_owned(player, passId, PassGrants.PURCHASE_DELAYS, true)
			if present(player) then
				if owned then
					if not self.wallet.owns(player, id) then
						self.wallet.grant(player, id, passId, true)
					end
					self.reply(player, "pass", id, true, "ok")
				else
					self.reply(player, "pass", id, false, "unverified")
				end
			end
		end
		buying[id] = nil
	end)
end

return PassGrants
