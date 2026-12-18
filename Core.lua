local ADDON, ns = ...
EmblemExchanger = ns

---------------------------------------------------------------- locale
local enUS = {
	title = "Emblem exchange", balance = "You have", receive = "Receive", pay = "Pay",
	max = "Max", buy = "Exchange", amount = "Amount", none = "Nothing to exchange here.",
	you_pay = "You pay", you_get = "You get", left = "Left", cant = "Not enough emblems.",
	done = "Exchange complete: %d x %s.", stopped = "Exchange stopped.", enabled = "Panel enabled.",
	disabled = "Panel disabled.", hint = "Click an offer, set the amount and press Exchange.",
	collapse = "Collapse", expand = "Expand", emblem = "^Emblem", limit = "Vendor stock: %d",
	need = "Needed", buying = "Exchanging...", step_tip = "Shift: step of 10, mouse wheel also works",
}
local ruRU = {
	title = "Обмен эмблем", balance = "У вас", receive = "Получить", pay = "Отдать",
	max = "Макс", buy = "Обменять", amount = "Количество", none = "Здесь нечего обменивать.",
	you_pay = "Отдадите", you_get = "Получите", left = "Останется", cant = "Недостаточно эмблем.",
	done = "Обмен завершён: %d x %s.", stopped = "Обмен остановлен.", enabled = "Панель включена.",
	disabled = "Панель выключена.", hint = "Выберите вариант обмена, укажите количество и нажмите «Обменять».",
	collapse = "Свернуть", expand = "Развернуть", emblem = "^Эмблем", limit = "У торговца осталось: %d",
	need = "Нужно", buying = "Обмен...", step_tip = "Shift: шаг 10, также работает колесо мыши",
}
local L = setmetatable(GetLocale() == "ruRU" and ruRU or enUS, { __index = function(t, k) return enUS[k] or k end })
ns.L = L

---------------------------------------------------------------- saved variables
ns.defaults = { enabled = true, collapsed = false }
local function initDB()
	EmblemExchangerDB = EmblemExchangerDB or {}
	for k, v in pairs(ns.defaults) do
		if EmblemExchangerDB[k] == nil then EmblemExchangerDB[k] = v end
	end
	ns.db = EmblemExchangerDB
end

---------------------------------------------------------------- events
local events = {}
function ns.On(ev, fn)
	events[ev] = events[ev] or {}
	table.insert(events[ev], fn)
	ns.frame:RegisterEvent(ev)
end
ns.frame = CreateFrame("Frame")
ns.frame:SetScript("OnEvent", function(_, ev, ...)
	for _, fn in ipairs(events[ev] or {}) do
		local ok, err = pcall(fn, ...)
		if not ok and DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffff4040EmblemExchanger:|r " .. tostring(err)) end
	end
end)

---------------------------------------------------------------- currencies (nothing hardcoded: every currency of the game's currency tab counts)
local cur = { list = {}, byId = {}, byIcon = {}, byName = {} }
ns.cur = cur

-- icon paths come in different spellings (case, "Interface\\Icons\\" prefix, .blp)
local function normIcon(icon)
	if type(icon) ~= "string" then return nil end
	return (icon:lower():gsub("\\", "/"):gsub("%.blp$", ""):gsub("%.tga$", ""):match("([^/]+)$"))
end
ns.normIcon = normIcon

local function idOf(link)
	if type(link) ~= "string" then return nil end
	return tonumber(link:match("item:(%d+)") or link:match("currency:(%d+)"))
end

function ns.ScanCurrencies()
	if not GetCurrencyListSize then return end
	ns.scanning = true
	local expanded = {}
	for idx = GetCurrencyListSize(), 1, -1 do
		local _, isHeader, isExpanded = GetCurrencyListInfo(idx)
		if isHeader and not isExpanded then
			ExpandCurrencyList(idx, 1)
			expanded[#expanded + 1] = idx
		end
	end
	cur.list, cur.byId, cur.byIcon, cur.byName = {}, {}, {}, {}
	for idx = 1, GetCurrencyListSize() do
		local name, isHeader, _, _, _, count, _, icon, itemID = GetCurrencyListInfo(idx)
		if not isHeader and name then
			local c = { name = name, icon = icon, count = count or 0, id = itemID }
			cur.list[#cur.list + 1] = c
			if itemID then cur.byId[itemID] = c end
			if icon then cur.byIcon[normIcon(icon)] = c end
			cur.byName[name] = c
		end
	end
	for _, idx in ipairs(expanded) do ExpandCurrencyList(idx, 0) end
	if #expanded > 0 then ns.ignoreUntil = GetTime() + 0.6 end -- our own expand/collapse fires update events
	ns.scanning = false
end

-- Emblems are plain items on some servers and currencies on others, so a "token" is anything that
-- is in the currency tab or is named like an emblem (the pattern is a locale string, not a vendor list).
local tokens
local function nameFromLink(link)
	return type(link) == "string" and link:match("%[(.-)%]") or nil
end

-- last resort when the vendor gives no item link: find the item in the bags by its icon
local function bagItemByIcon(icon)
	if not (icon and GetContainerNumSlots) then return end
	for bag = 0, 4 do
		for slot = 1, (GetContainerNumSlots(bag) or 0) do
			local link = GetContainerItemLink(bag, slot)
			if link then
				local id = idOf(link)
				local n, _, _, _, _, _, _, _, _, tex = GetItemInfo(id or link)
				if normIcon(tex) == normIcon(icon) then return id, n end
			end
		end
	end
end

local function token(link, icon, name, force)
	local id = idOf(link)
	name = name or nameFromLink(link)
	if not id and not name then id, name = bagItemByIcon(icon) end
	if id and GetItemInfo then
		local n, _, _, _, _, _, _, _, _, tex = GetItemInfo(id)
		name = n or name
		icon = icon or tex
	end
	local c = (id and cur.byId[id]) or (icon and cur.byIcon[normIcon(icon)]) or (name and cur.byName[name])
	local key = (c and c.name) or id or icon or name
	if not key then return nil end
	if tokens[key] then return tokens[key] end
	if not c and not force and not (name and name:find(L.emblem)) then return nil end
	local count
	if c then
		count = c.count
	elseif GetItemCount then
		count = GetItemCount(id or name or "") or 0
	end
	local t = { name = (c and c.name) or name or "?", icon = (c and c.icon) or icon, count = count or 0, id = id }
	tokens[key] = t
	return t
end
ns.Token = token

---------------------------------------------------------------- vendor scan
-- offers = list of { index, result = token, per = items per purchase, costs = { {cur, amount} }, stock, maxStack }
function ns.ScanMerchant()
	local offers = {}
	tokens = {}
	ns.ScanCurrencies()
	for i = 1, (GetMerchantNumItems() or 0) do
		local name, icon, price, qty, avail, _, ext = GetMerchantItemInfo(i)
		if name and ext and (price or 0) == 0 then
			local res = token(GetMerchantItemLink(i), icon, name)
			if res then
				local honor, arena, n = GetMerchantItemCostInfo(i)
				local costs, good = {}, (honor or 0) == 0 and (arena or 0) == 0
				for j = 1, (n or 0) do
					local t, v, link = GetMerchantItemCostItem(i, j)
					local c = token(link, t, nil, true)
					if c and v and v > 0 then costs[#costs + 1] = { cur = c, amount = v } else good = false break end
				end
				if good and #costs > 0 then
					offers[#offers + 1] = {
						index = i, result = res, per = (qty and qty > 0) and qty or 1, costs = costs,
						stock = (avail and avail >= 0) and avail or nil,
						maxStack = (GetMerchantItemMaxStack and GetMerchantItemMaxStack(i)) or 1,
					}
				end
			end
		end
	end
	ns.offers = offers
	return offers
end

-- /ee debug: what the vendor looks like to the addon (helps when a server does something unusual)
function ns.Debug()
	local say = function(m) DEFAULT_CHAT_FRAME:AddMessage("|cffffd100EE:|r " .. m) end
	if not (MerchantFrame and MerchantFrame:IsShown()) then say("open a vendor first") return end
	ns.ScanCurrencies()
	say("currencies: " .. #cur.list)
	for i = 1, (GetMerchantNumItems() or 0) do
		local name, icon, price, qty, avail, _, ext = GetMerchantItemInfo(i)
		local parts = {}
		local honor, arena, n = GetMerchantItemCostInfo(i)
		if (honor or 0) > 0 then parts[#parts + 1] = honor .. "x honor" end
		if (arena or 0) > 0 then parts[#parts + 1] = arena .. "x arena" end
		for j = 1, (n or 0) do
			local t, v, link = GetMerchantItemCostItem(i, j)
			parts[#parts + 1] = tostring(v) .. "x " .. tostring(nameFromLink(link) or t)
		end
		say(i .. ": " .. tostring(name) .. " price=" .. tostring(price) .. " ext=" .. tostring(ext) .. " cost=" .. table.concat(parts, ", "))
	end
	say("offers found: " .. #(ns.ScanMerchant()))
end

-- how many purchases of the offer the player can pay for right now
function ns.MaxBuys(o)
	local m
	for _, c in ipairs(o.costs) do
		local n = math.floor((c.cur.count or 0) / c.amount)
		if not m or n < m then m = n end
	end
	if o.stock and o.stock < m then m = o.stock end
	return math.max(m or 0, 0)
end

---------------------------------------------------------------- buying (queued, a little gap between purchases)
local queue
local runner = CreateFrame("Frame")
runner:Hide()

local function snapshot(o)
	local sum = 0
	for _, c in ipairs(o.costs) do sum = sum + (c.cur.count or 0) end
	return sum
end

runner:SetScript("OnUpdate", function(self, dt)
	self.t = (self.t or 0) + dt
	if self.t < 0.25 then return end
	self.t = 0
	if not queue or not MerchantFrame or not MerchantFrame:IsShown() then
		self:Hide()
		queue = nil
		return
	end
	local o = queue.offer
	-- refresh the numbers; wait until the previous purchase has actually been paid (or 2 s passed)
	local fresh = ns.ScanMerchant()
	local f
	for _, x in ipairs(fresh) do
		if x.index == o.index and x.result.name == o.result.name then f = x break end
	end
	if not f then ns.FinishBuy(true) return end
	o = f
	queue.offer = f
	if queue.waiting then
		queue.waited = (queue.waited or 0) + 0.25
		if snapshot(o) == queue.snap and queue.waited < 2 then return end
		queue.waiting, queue.waited = false, 0
	end
	local maxItems = ns.MaxBuys(o) * o.per
	if queue.left <= 0 then ns.FinishBuy() return end
	if maxItems < 1 then ns.FinishBuy(true) return end
	local items = math.min(queue.left, maxItems, o.maxStack > 0 and o.maxStack or 1)
	queue.snap = snapshot(o)
	queue.waiting = true
	BuyMerchantItem(o.index, items)
	queue.left = queue.left - items
	queue.bought = queue.bought + items
end)

function ns.FinishBuy(short)
	if not queue then return end
	local q = queue
	queue = nil
	runner:Hide()
	if q.bought > 0 then
		DEFAULT_CHAT_FRAME:AddMessage("|cffffd100EmblemExchanger:|r " .. string.format(L.done, q.bought, q.offer.result.name))
	end
	if short then DEFAULT_CHAT_FRAME:AddMessage("|cffffd100EmblemExchanger:|r " .. L.cant) end
	if ns.OnChanged then ns.OnChanged() end
end

function ns.Buy(offer, items)
	if queue or not items or items < 1 then return end
	queue = { offer = offer, left = items, bought = 0 }
	queue.left = math.min(items, ns.MaxBuys(offer) * offer.per)
	runner.t = 0.25
	runner:Show()
end

function ns.IsBuying() return queue ~= nil end

ns.On("MERCHANT_CLOSED", function()
	if queue then queue = nil runner:Hide() end
end)

---------------------------------------------------------------- init + slash
ns.On("ADDON_LOADED", function(name)
	if name ~= ADDON then return end
	initDB()
end)

SLASH_EMBLEMEXCHANGER1 = "/ee"
SLASH_EMBLEMEXCHANGER2 = "/emblems"
SlashCmdList["EMBLEMEXCHANGER"] = function(msg)
	if not ns.db then return end
	if msg and msg:lower():find("debug") then ns.Debug() return end
	ns.db.enabled = not ns.db.enabled
	DEFAULT_CHAT_FRAME:AddMessage("|cffffd100EmblemExchanger:|r " .. (ns.db.enabled and L.enabled or L.disabled))
	if ns.OnChanged then ns.OnChanged() end
end
