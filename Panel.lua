local ADDON, ns = ...
local L = ns.L

---------------------------------------------------------------- look
-- Everything is drawn from 1px flat rectangles (WHITE8X8 backdrops) and native icons.
-- No stretched Blizzard button / editbox templates, so nothing blurs at small sizes.
local W, PAD, HEADER_H = 300, 10, 30
local INNER = W - PAD * 2
local ROW_H, ROW_GAP, MAX_ROWS = 30, 2, 10
local CTL_H = 60
local WHITE = "Interface\\Buttons\\WHITE8X8"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local GREY = "|cff9aa3b8"
local GOLD = { 1, 0.82, 0, 1 }

local FLAT = {
	bgFile = WHITE, edgeFile = WHITE, tile = false, edgeSize = 1,
	insets = { left = 1, right = 1, top = 1, bottom = 1 },
}

local function paintFlat(f, bg, edge)
	f:SetBackdropColor(bg[1], bg[2], bg[3], bg[4])
	f:SetBackdropBorderColor(edge[1], edge[2], edge[3], edge[4])
end

local STYLES = {
	normal = {
		up    = { bg = { 0.15, 0.16, 0.20, 1 }, edge = { 0.34, 0.35, 0.42, 1 }, text = { 0.92, 0.93, 0.97 } },
		hover = { bg = { 0.21, 0.22, 0.28, 1 }, edge = { 1, 0.82, 0, 1 },       text = { 1, 1, 1 } },
		down  = { bg = { 0.09, 0.10, 0.13, 1 }, edge = { 0.80, 0.65, 0, 1 },    text = { 1, 0.82, 0 } },
		off   = { bg = { 0.10, 0.10, 0.12, 1 }, edge = { 0.20, 0.20, 0.24, 1 }, text = { 0.42, 0.43, 0.48 } },
	},
	primary = {
		up    = { bg = { 0.40, 0.29, 0.03, 1 }, edge = { 0.85, 0.68, 0.12, 1 }, text = { 1, 0.95, 0.75 } },
		hover = { bg = { 0.55, 0.40, 0.05, 1 }, edge = { 1, 0.88, 0.30, 1 },    text = { 1, 1, 1 } },
		down  = { bg = { 0.28, 0.20, 0.02, 1 }, edge = { 1, 0.82, 0, 1 },       text = { 1, 0.82, 0 } },
		off   = { bg = { 0.12, 0.115, 0.10, 1 }, edge = { 0.24, 0.22, 0.17, 1 }, text = { 0.45, 0.44, 0.40 } },
	},
}

local function icon(tex) return tex or QUESTION end

local function show(region, on)
	if on then region:Show() else region:Hide() end
end

-- flat button: hover / pressed / disabled are plain colour swaps, text nudges 1px when pressed
local function button(parent, w, h, label, style)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	b:SetBackdrop(FLAT)
	b.style = STYLES[style or "normal"]
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	b.text:SetText(label or "")
	function b:SetLabel(t) self.text:SetText(t) end
	function b:Paint()
		local s
		if not self:IsEnabled() then s = self.style.off
		elseif self.isDown then s = self.style.down
		elseif self.isHover then s = self.style.hover
		else s = self.style.up end
		paintFlat(self, s.bg, s.edge)
		self.text:SetTextColor(s.text[1], s.text[2], s.text[3])
		self.text:ClearAllPoints()
		if self.isDown then self.text:SetPoint("CENTER", 1, -1) else self.text:SetPoint("CENTER", 0, 0) end
	end
	b:SetScript("OnEnter", function(self)
		self.isHover = true
		self:Paint()
		if self.tip then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(type(self.tip) == "function" and self.tip() or self.tip)
			GameTooltip:Show()
		end
	end)
	b:SetScript("OnLeave", function(self)
		self.isHover, self.isDown = false, false
		self:Paint()
		GameTooltip:Hide()
	end)
	b:SetScript("OnMouseDown", function(self) self.isDown = true self:Paint() end)
	b:SetScript("OnMouseUp", function(self) self.isDown = false self:Paint() end)
	b:SetScript("OnEnable", function(self) self:Paint() end)
	b:SetScript("OnDisable", function(self) self:Paint() end)
	b:Paint()
	return b
end

-- native icon with a crisp 1px black frame
local function iconBox(parent, size)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(size, size)
	f.edge = f:CreateTexture(nil, "BACKGROUND")
	f.edge:SetAllPoints()
	f.edge:SetTexture(WHITE)
	f.edge:SetVertexColor(0, 0, 0, 1)
	f.tex = f:CreateTexture(nil, "ARTWORK")
	f.tex:SetPoint("TOPLEFT", 1, -1)
	f.tex:SetPoint("BOTTOMRIGHT", -1, 1)
	f.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	return f
end

local P, rows, chips = nil, {}, {}
local state = { filter = nil, selected = nil, amount = 1 }

local function stepSize() return IsShiftKeyDown() and 10 or 1 end

---------------------------------------------------------------- data helpers
-- offers shown right now: the chosen "receive" currency only
local function visibleOffers()
	local out = {}
	for _, o in ipairs(ns.offers or {}) do
		if not state.filter or o.result.name == state.filter then out[#out + 1] = o end
	end
	return out
end

local function results()
	local seen, list = {}, {}
	for _, o in ipairs(ns.offers or {}) do
		if not seen[o.result] then seen[o.result] = true list[#list + 1] = o.result end
	end
	return list
end

local function selectedOffer()
	for _, o in ipairs(ns.offers or {}) do
		if o.index == state.selected then return o end
	end
end

---------------------------------------------------------------- refresh
local Refresh

local function setAmount(n)
	local o = selectedOffer()
	local max = o and ns.MaxBuys(o) * o.per or 0
	n = math.floor(tonumber(n) or 0)
	if n > max then n = max end
	if n < 1 then n = (max > 0) and 1 or 0 end
	state.amount = n
	P.input:SetText(tostring(n))
end

local function costText(o, buys)
	local parts = {}
	for _, c in ipairs(o.costs) do
		parts[#parts + 1] = string.format("|T%s:14:14:0:0|t %d %s", icon(c.cur.icon), c.amount * buys, c.cur.name)
	end
	return table.concat(parts, "  ")
end

-- the summary box grows with its text; the panel follows
local function fit()
	if not P or not P.sumY or ns.db.collapsed then return end
	local h = math.ceil(P.info:GetStringHeight()) + 16
	P.sum:SetHeight(h)
	P:SetHeight(P.sumY + h + PAD)
end

local function updateInfo()
	local o = selectedOffer()
	if not o then
		P.info:SetText(GREY .. L.hint .. "|r")
		P.buy:SetLabel(L.buy)
		P.buy:Disable()
		fit()
		return
	end
	local max = ns.MaxBuys(o) * o.per
	if max < 1 then
		P.info:SetText("|cffff6060" .. L.cant .. "|r\n" .. GREY .. L.need .. ":|r " .. costText(o, 1))
		P.buy:SetLabel(L.buy)
		P.buy:Disable()
		fit()
		return
	end
	local n = math.max(1, math.min(state.amount, max))
	local buys = math.ceil(n / o.per)
	local lines = {
		GREY .. L.you_pay .. ":|r " .. costText(o, buys),
		string.format("%s%s:|r |T%s:14:14:0:0|t %d %s", GREY, L.you_get, icon(o.result.icon), n, o.result.name),
	}
	local left = {}
	for _, c in ipairs(o.costs) do
		left[#left + 1] = string.format("|T%s:12:12:0:0|t %d", icon(c.cur.icon), (c.cur.count or 0) - c.amount * buys)
	end
	lines[#lines + 1] = GREY .. L.left .. ":|r " .. table.concat(left, " ")
	P.info:SetText(table.concat(lines, "\n"))
	if ns.IsBuying() then
		P.buy:SetLabel(L.buying)
		P.buy:Disable()
	else
		P.buy:SetLabel(string.format("%s (%d)", L.buy, n))
		P.buy:Enable()
	end
	fit()
end

local function paintChip(chip, on)
	if on then
		paintFlat(chip, { 1, 0.82, 0, 0.20 }, GOLD)
	else
		paintFlat(chip, { 1, 1, 1, 0.05 }, { 0.30, 0.30, 0.36, 1 })
	end
end

local function paintRow(r, on)
	if on then
		paintFlat(r, { 1, 0.82, 0, 0.13 }, { 1, 0.82, 0, 0.9 })
		r.bar:Show()
	else
		paintFlat(r, { 1, 1, 1, 0.05 }, { 1, 1, 1, 0.07 })
		r.bar:Hide()
	end
end

function Refresh()
	if not P then return end
	if not ns.db or not ns.db.enabled or not MerchantFrame or not MerchantFrame:IsShown() then
		P:Hide()
		return
	end
	if not ns.IsBuying() then ns.ScanMerchant() end
	local offers = ns.offers or {}
	if #offers == 0 then
		P:Hide()
		return
	end
	P:Show()
	show(P.body, not ns.db.collapsed)
	P.coll:SetLabel(ns.db.collapsed and "+" or "-")

	-- balances of every currency this vendor touches
	local used, order = {}, {}
	for _, o in ipairs(offers) do
		for _, c in ipairs(o.costs) do
			if not used[c.cur] then used[c.cur] = true order[#order + 1] = c.cur end
		end
		if not used[o.result] then used[o.result] = true order[#order + 1] = o.result end
	end
	local bal = {}
	for _, c in ipairs(order) do bal[#bal + 1] = string.format("|T%s:16:16:0:0|t %d", icon(c.icon), c.count or 0) end
	P.balance:SetText(GREY .. L.balance .. ":|r  " .. table.concat(bal, "   "))

	-- filter chips (only when the vendor sells several emblems, e.g. the universal one)
	local res = results()
	if state.filter then
		local ok
		for _, r in ipairs(res) do if r.name == state.filter then ok = true end end
		if not ok then state.filter = nil end
	end
	if not state.filter and res[1] then state.filter = res[1].name end
	local multi = #res > 1
	for i, chip in ipairs(chips) do
		local r = res[i]
		if r and multi then
			chip.res = r
			chip.tex:SetTexture(icon(r.icon))
			paintChip(chip, r.name == state.filter)
			chip:Show()
		else
			chip:Hide()
		end
	end
	show(P.recvLabel, multi)

	-- selection
	local vis = visibleOffers()
	if state.selected then
		local found
		for _, o in ipairs(vis) do if o.index == state.selected then found = true end end
		if not found then state.selected = nil end
	end
	if not state.selected and vis[1] then
		-- prefer an offer the player can pay for
		state.selected = vis[1].index
		for _, o in ipairs(vis) do
			if ns.MaxBuys(o) > 0 then state.selected = o.index break end
		end
	end

	-- vertical layout, top to bottom
	local y = HEADER_H + 8
	P.balance:ClearAllPoints()
	P.balance:SetPoint("TOPLEFT", P, "TOPLEFT", PAD + 2, -y)
	y = y + math.ceil(P.balance:GetStringHeight()) + 10
	if multi then
		P.recvLabel:ClearAllPoints()
		P.recvLabel:SetPoint("LEFT", P, "TOPLEFT", PAD + 2, -(y + 14))
		y = y + 28 + 8
	end
	local listH = math.max(#vis, 1) * (ROW_H + ROW_GAP) - ROW_GAP
	P.list:ClearAllPoints()
	P.list:SetPoint("TOPLEFT", P, "TOPLEFT", PAD, -y)
	P.list:SetHeight(listH)
	y = y + listH + 10
	P.ctl:ClearAllPoints()
	P.ctl:SetPoint("TOPLEFT", P, "TOPLEFT", PAD, -y)
	y = y + CTL_H + 10
	P.sum:ClearAllPoints()
	P.sum:SetPoint("TOPLEFT", P, "TOPLEFT", PAD, -y)
	P.sumY = y

	for i = 1, MAX_ROWS do
		local r, o = rows[i], vis[i]
		if o then
			r.offer = o
			local max = ns.MaxBuys(o) * o.per
			for k = 1, 2 do
				local c = o.costs[k]
				if c then
					r.cost[k].icon.tex:SetTexture(icon(c.cur.icon))
					r.cost[k].fs:SetText(c.amount)
					r.cost[k]:Show()
				else
					r.cost[k]:Hide()
				end
			end
			r.res.icon.tex:SetTexture(icon(o.result.icon))
			r.res.fs:SetText((o.per > 1 and ("x" .. o.per .. " ") or "") .. o.result.name)
			r.max:SetText(max > 0 and ("|cff40ff40" .. max .. "|r") or "|cff808080" .. 0 .. "|r")
			r:SetAlpha(max > 0 and 1 or 0.55)
			paintRow(r, o.index == state.selected)
			r:Show()
		else
			r:Hide()
		end
	end

	setAmount(state.amount)
	updateInfo()
	if ns.db.collapsed then P:SetHeight(HEADER_H) end
end
ns.OnChanged = Refresh

---------------------------------------------------------------- build
local function build()
	P = CreateFrame("Frame", "EmblemExchangerPanel", MerchantFrame)
	P:SetWidth(W)
	P:SetHeight(200)
	P:SetPoint("TOPLEFT", MerchantFrame, "TOPRIGHT", -2, -14)
	P:SetFrameStrata("MEDIUM")
	P:SetBackdrop(FLAT)
	paintFlat(P, { 0.055, 0.06, 0.075, 0.98 }, { 0.55, 0.46, 0.22, 1 })
	P:EnableMouse(true)

	-- header
	local head = P:CreateTexture(nil, "BACKGROUND")
	head:SetTexture(WHITE)
	head:SetVertexColor(1, 1, 1, 0.05)
	head:SetPoint("TOPLEFT", 1, -1)
	head:SetPoint("TOPRIGHT", -1, -1)
	head:SetHeight(HEADER_H - 2)
	local line = P:CreateTexture(nil, "BORDER")
	line:SetTexture(WHITE)
	line:SetVertexColor(0.55, 0.46, 0.22, 0.8)
	line:SetPoint("TOPLEFT", 1, -(HEADER_H - 1))
	line:SetPoint("TOPRIGHT", -1, -(HEADER_H - 1))
	line:SetHeight(1)

	local title = P:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("LEFT", P, "TOPLEFT", PAD + 2, -(HEADER_H / 2))
	title:SetText(L.title)

	local coll = button(P, 20, 20, "-")
	coll:SetPoint("RIGHT", P, "TOPRIGHT", -6, -(HEADER_H / 2))
	coll.tip = function() return ns.db.collapsed and L.expand or L.collapse end
	coll:SetScript("OnClick", function()
		ns.db.collapsed = not ns.db.collapsed
		Refresh()
	end)
	P.coll = coll

	P.body = CreateFrame("Frame", nil, P)
	P.body:SetAllPoints()

	-- balance
	P.balance = P.body:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	P.balance:SetWidth(INNER - 4)
	P.balance:SetJustifyH("LEFT")
	P.balance:SetSpacing(3)

	-- "receive" chips
	P.recvLabel = P.body:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	P.recvLabel:SetText(L.receive .. ":")
	for i = 1, 6 do
		local c = CreateFrame("Button", nil, P.body)
		c:SetSize(28, 28)
		c:SetBackdrop(FLAT)
		if i == 1 then
			c:SetPoint("LEFT", P.recvLabel, "RIGHT", 8, 0)
		else
			c:SetPoint("LEFT", chips[i - 1], "RIGHT", 4, 0)
		end
		c.tex = c:CreateTexture(nil, "ARTWORK")
		c.tex:SetPoint("TOPLEFT", 3, -3)
		c.tex:SetPoint("BOTTOMRIGHT", -3, 3)
		c.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		c.hl = c:CreateTexture(nil, "HIGHLIGHT")
		c.hl:SetTexture(WHITE)
		c.hl:SetVertexColor(1, 1, 1, 0.14)
		c.hl:SetPoint("TOPLEFT", 1, -1)
		c.hl:SetPoint("BOTTOMRIGHT", -1, 1)
		c:SetScript("OnClick", function(self)
			state.filter = self.res and self.res.name
			state.selected = nil
			state.amount = 1
			Refresh()
		end)
		c:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(self.res and self.res.name or "")
			GameTooltip:Show()
		end)
		c:SetScript("OnLeave", function() GameTooltip:Hide() end)
		chips[i] = c
	end

	-- offers
	P.list = CreateFrame("Frame", nil, P.body)
	P.list:SetSize(INNER, ROW_H)
	for i = 1, MAX_ROWS do
		local r = CreateFrame("Button", nil, P.list)
		r:SetSize(INNER, ROW_H)
		r:SetPoint("TOPLEFT", 0, -(i - 1) * (ROW_H + ROW_GAP))
		r:SetBackdrop(FLAT)
		r.bar = r:CreateTexture(nil, "ARTWORK")
		r.bar:SetTexture(WHITE)
		r.bar:SetVertexColor(1, 0.82, 0, 1)
		r.bar:SetPoint("TOPLEFT", 1, -1)
		r.bar:SetPoint("BOTTOMLEFT", 1, 1)
		r.bar:SetWidth(3)
		r.hl = r:CreateTexture(nil, "HIGHLIGHT")
		r.hl:SetTexture(WHITE)
		r.hl:SetVertexColor(1, 1, 1, 0.09)
		r.hl:SetPoint("TOPLEFT", 1, -1)
		r.hl:SetPoint("BOTTOMRIGHT", -1, 1)

		r.cost = {}
		for k = 1, 2 do
			local c = CreateFrame("Frame", nil, r)
			c:SetSize(52, 22)
			c:SetPoint("LEFT", 9 + (k - 1) * 54, 0)
			c.icon = iconBox(c, 22)
			c.icon:SetPoint("LEFT", 0, 0)
			c.fs = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			c.fs:SetPoint("LEFT", c.icon, "RIGHT", 4, 0)
			r.cost[k] = c
		end

		r.arrow = r:CreateTexture(nil, "ARTWORK")
		r.arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
		r.arrow:SetSize(14, 14)
		r.arrow:SetPoint("LEFT", 119, 0)
		r.arrow:SetVertexColor(1, 0.82, 0, 1)

		r.res = CreateFrame("Frame", nil, r)
		r.res:SetSize(130, 22)
		r.res:SetPoint("LEFT", 140, 0)
		r.res.icon = iconBox(r.res, 22)
		r.res.icon:SetPoint("LEFT", 0, 0)
		r.res.fs = r.res:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		r.res.fs:SetPoint("LEFT", r.res.icon, "RIGHT", 4, 0)
		r.res.fs:SetWidth(76)
		r.res.fs:SetHeight(12)
		r.res.fs:SetJustifyH("LEFT")

		r.max = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		r.max:SetPoint("RIGHT", -8, 0)
		r.max:SetJustifyH("RIGHT")

		r:SetScript("OnClick", function(self)
			state.selected = self.offer.index
			state.amount = 1
			Refresh()
		end)
		r:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetMerchantItem(self.offer.index)
			GameTooltip:Show()
		end)
		r:SetScript("OnLeave", function() GameTooltip:Hide() end)
		rows[i] = r
	end

	-- amount controls: [ Amount:   [-] [ 12 ] [+]  [Max] ] and the big exchange button under it
	P.ctl = CreateFrame("Frame", nil, P.body)
	P.ctl:SetSize(INNER, CTL_H)
	P.ctl:EnableMouseWheel(true)

	local lbl = P.ctl:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	lbl:SetPoint("LEFT", P.ctl, "TOPLEFT", 2, -12)
	lbl:SetText(L.amount .. ":")

	local function bump(dir)
		setAmount((state.amount or 0) + dir * stepSize())
		updateInfo()
	end

	local maxBtn = button(P.ctl, 52, 24, L.max)
	maxBtn:SetPoint("TOPRIGHT", 0, 0)
	maxBtn:SetScript("OnClick", function()
		local o = selectedOffer()
		if o then setAmount(ns.MaxBuys(o) * o.per) updateInfo() end
	end)

	local plus = button(P.ctl, 24, 24, "+")
	plus:SetPoint("RIGHT", maxBtn, "LEFT", -6, 0)
	plus.tip = L.step_tip
	plus:SetScript("OnClick", function() bump(1) end)

	P.input = CreateFrame("EditBox", nil, P.ctl)
	P.input:SetSize(56, 24)
	P.input:SetPoint("RIGHT", plus, "LEFT", -4, 0)
	P.input:SetBackdrop(FLAT)
	paintFlat(P.input, { 0.03, 0.03, 0.04, 1 }, { 0.34, 0.35, 0.42, 1 })
	P.input:SetFontObject("GameFontHighlight")
	P.input:SetTextInsets(4, 4, 0, 0)
	P.input:SetJustifyH("CENTER")
	P.input:SetAutoFocus(false)
	P.input:SetNumeric(true)
	P.input:SetMaxLetters(5)
	P.input:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	P.input:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	P.input:SetScript("OnEditFocusGained", function(self)
		paintFlat(self, { 0.03, 0.03, 0.04, 1 }, GOLD)
		self:HighlightText()
	end)
	P.input:SetScript("OnEditFocusLost", function(self)
		paintFlat(self, { 0.03, 0.03, 0.04, 1 }, { 0.34, 0.35, 0.42, 1 })
		self:HighlightText(0, 0)
		setAmount(self:GetText())
		updateInfo()
	end)
	P.input:SetScript("OnTextChanged", function(self, user)
		if user then
			state.amount = tonumber(self:GetText()) or 0
			updateInfo()
		end
	end)
	P.input:EnableMouseWheel(true)
	P.input:SetScript("OnMouseWheel", function(_, d) bump(d > 0 and 1 or -1) end)
	P.ctl:SetScript("OnMouseWheel", function(_, d) bump(d > 0 and 1 or -1) end)

	local minus = button(P.ctl, 24, 24, "-")
	minus:SetPoint("RIGHT", P.input, "LEFT", -4, 0)
	minus.tip = L.step_tip
	minus:SetScript("OnClick", function() bump(-1) end)

	P.buy = button(P.ctl, INNER, 28, L.buy, "primary")
	P.buy:SetPoint("TOPLEFT", 0, -32)
	P.buy:SetPoint("TOPRIGHT", 0, -32)
	P.buy:SetScript("OnClick", function()
		local o = selectedOffer()
		if o and state.amount > 0 then
			ns.Buy(o, state.amount)
			updateInfo()
		end
	end)

	-- summary box
	P.sum = CreateFrame("Frame", nil, P.body)
	P.sum:SetSize(INNER, 60)
	P.sum:SetBackdrop(FLAT)
	paintFlat(P.sum, { 1, 1, 1, 0.04 }, { 1, 1, 1, 0.08 })
	P.info = P.sum:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	P.info:SetPoint("TOPLEFT", 8, -8)
	P.info:SetWidth(INNER - 16)
	P.info:SetJustifyH("LEFT")
	P.info:SetSpacing(3)

	P:Hide()
end

---------------------------------------------------------------- events
local dirty, tick = false, CreateFrame("Frame")
tick:SetScript("OnUpdate", function(self, dt)
	if not dirty then return end
	self.t = (self.t or 0) + dt
	if self.t < 0.1 then return end
	self.t, dirty = 0, false
	Refresh()
end)
local function mark() dirty = true end

ns.On("PLAYER_LOGIN", function()
	if MerchantFrame then
		build()
		MerchantFrame:HookScript("OnShow", mark)
		MerchantFrame:HookScript("OnHide", function() if P then P:Hide() end end)
	end
end)
ns.On("MERCHANT_SHOW", mark)
ns.On("MERCHANT_UPDATE", mark)
ns.On("BAG_UPDATE", mark)
ns.On("CURRENCY_DISPLAY_UPDATE", function()
	if not ns.scanning and GetTime() > (ns.ignoreUntil or 0) then mark() end
end)
