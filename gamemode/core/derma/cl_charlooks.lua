-- The look of a new character: clothing and hair are chosen on separate pages.
-- Models with the same outfit id (see ix.class.AddOutfit in the schema) only differ in their hair.

local PANEL = {}

local TAB_COLOR = Color(0, 0, 0, 120)
local TAB_TEXT_COLOR = Color(170, 170, 170)

AccessorFunc(PANEL, "payload", "Payload")

-- shows another skin and other bodygroups without loading the model again
local function ApplyLook(icon, info)
	local entity = icon.Entity
	if (!IsValid(entity)) then return end

	entity:SetSkin(tonumber(info.skin) or 0)

	if (isstring(info.bodygroups)) then
		entity:SetBodyGroups(info.bodygroups)
	elseif (istable(info.bodygroups)) then
		for k, v in pairs(info.bodygroups) do
			local index = isstring(k) and entity:FindBodygroupByName(k) or k

			if (index > -1) then
				entity:SetBodygroup(index, v)
			end
		end
	end
end

function PANEL:Init()
	self.outfits = {}
	self.outfitOf = {} -- outfit of every model
	self.hairOf = {} -- which hair of its outfit every model is
	self.pages = {}

	self.tabs = self:Add("Panel")
	self.tabs:Dock(TOP)
	self.tabs.PerformLayout = function(panel, width, height)
		local buttons = {}

		for _, v in ipairs(panel:GetChildren()) do
			if (v:IsVisible()) then
				buttons[#buttons + 1] = v
			end
		end

		for k, v in ipairs(buttons) do
			v:SetSize(width / #buttons - 1, height)
			v:SetPos((k - 1) * width / #buttons, 0)
		end
	end

	self:AddPage("clothes", "charOutfit")
	self:AddPage("hair", "charHair")
end

function PANEL:AddPage(name, phrase)
	local scroll = self:Add("DScrollPanel")
	scroll:Dock(FILL)
	scroll:SetVisible(false)

	local button = self.tabs:Add("DButton")
	button:SetText("")
	button.Paint = function(_, width, height)
		local bActive = self.page == name
		local color = ix.config.Get("color", color_white)
		local text = L(phrase):utf8upper()
		local current, total = self:GetProgress(name)

		if (total > 1) then
			text = text .. "  " .. current .. "/" .. total
		end

		surface.SetDrawColor(TAB_COLOR)
		surface.DrawRect(0, 0, width, height)

		if (bActive) then
			surface.SetDrawColor(color.r, color.g, color.b, 200)
			surface.DrawRect(0, height - 3, width, 3)
		end

		draw.SimpleText(text, "ixMenuButtonFontSmall", width * 0.5, height * 0.5, bActive and color_white or TAB_TEXT_COLOR,
			TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	end
	button.DoClick = function()
		self:ShowPage(name)
	end

	surface.SetFont("ixMenuButtonFontSmall")
	local _, height = surface.GetTextSize("W")
	self.tabs:SetTall(height + 12)

	self.pages[name] = {scroll = scroll, button = button, icons = {}}
end

-- the number of what is chosen on a page and how many there are
function PANEL:GetProgress(name)
	local outfit = self.outfitOf[self.model]

	if (name == "hair") then
		return self.hairOf[self.model] or 0, outfit and #outfit.models or 0
	end

	return outfit and outfit.number or 0, #self.outfits
end

function PANEL:ShowPage(name)
	self.page = name

	for k, v in pairs(self.pages) do
		v.scroll:SetVisible(k == name)
	end

	-- there can be a lot of hairs, their models are only made once someone wants to see them
	if (name == "hair") then
		self:UpdateHairs()
	end

	self:ScrollToSelected()
end

function PANEL:ScrollToSelected()
	local page = self.pages[self.page]

	-- the icons don't have a position before the next layout
	timer.Simple(0.05, function()
		if (!IsValid(self) or !page or !IsValid(page.scroll)) then return end

		for _, v in ipairs(page.icons) do
			if (IsValid(v) and v:IsSelected()) then
				page.scroll:ScrollToChild(v)
				break
			end
		end
	end)
end

function PANEL:AddLabel(scroll, phrase)
	local label = scroll:Add("DLabel")
	label:Dock(TOP)
	label:DockMargin(4, 4, 4, 2)
	label:SetFont("ixMenuButtonFontSmall")
	label:SetText(L(phrase))
	label:SetTextColor(color_white)
	label:SizeToContents()
end

function PANEL:AddLayout(scroll)
	local layout = scroll:Add("DIconLayout")
	layout:Dock(TOP)
	layout:SetSpaceX(1)
	layout:SetSpaceY(1)

	return layout
end

-- distance: of the camera from the head, lower: how far below the head it looks
function PANEL:AddIcon(page, layout, info, width, height, distance, lower, isSelected, onClick)
	local icon = layout:Add("DModelPanel")
	icon:SetSize(width, height)
	icon:SetModel(info.mdl)
	icon:SetFOV(50)
	icon:SetAnimated(false)
	icon:SetAnimSpeed(0)
	icon.LayoutEntity = function() end
	icon.IsSelected = isSelected
	icon.DoClick = onClick
	icon.PaintOver = function(this, w, h)
		local bSelected = isSelected()

		if (!bSelected and !this:IsHovered()) then return end

		local color = ix.config.Get("color", color_white)

		surface.SetDrawColor(color.r, color.g, color.b, bSelected and 200 or 60)

		for i = 1, 3 do
			local i2 = i * 2
			surface.DrawOutlinedRect(i, i, w - i2, h - i2)
		end
	end

	page.icons[#page.icons + 1] = icon
	ApplyLook(icon, info)

	local bone = IsValid(icon.Entity) and icon.Entity:LookupBone("ValveBiped.Bip01_Head1")

	if (bone) then
		local position = icon.Entity:GetBonePosition(bone) - Vector(0, 0, lower)

		icon:SetLookAt(position)
		icon:SetCamPos(position + Vector(distance, 0, 0))
	end

	return icon
end

-- the model of an outfit with the hair that is chosen now, or with its first one if it has other hairs
function PANEL:GetOutfitModel(outfit)
	local current = self.outfitOf[self.model]

	if (current and #current.models == #outfit.models) then
		return outfit.models[self.hairOf[self.model]]
	end

	return outfit.models[1]
end

function PANEL:SetModels(models)
	self.models = models

	for k, v in ipairs(models) do
		local last = self.outfits[#self.outfits]

		if (!v.outfit or !last or last.id != v.outfit) then
			last = {id = v.outfit, gender = v.gender, models = {}}
			self.outfits[#self.outfits + 1] = last
		end

		last.models[#last.models + 1] = k
		self.outfitOf[k] = last
		self.hairOf[k] = #last.models
	end

	self.model = self.payload.model

	-- women and men have their own sections if the class has both
	local sections, sectionOf = {}, {}

	for _, v in ipairs(self.outfits) do
		local gender = v.gender or ""

		if (!sectionOf[gender]) then
			sectionOf[gender] = {gender = gender}
			sections[#sections + 1] = sectionOf[gender]
		end

		table.insert(sectionOf[gender], v)
	end

	local page = self.pages.clothes
	local number = 0

	for _, section in ipairs(sections) do
		if (#sections > 1 and section.gender != "") then
			self:AddLabel(page.scroll, section.gender == "female" and "charFemale" or "charMale")
		end

		local layout = self:AddLayout(page.scroll)

		for _, outfit in ipairs(section) do
			number = number + 1
			outfit.number = number

			local icon = self:AddIcon(page, layout, models[self:GetOutfitModel(outfit)], 128, 256, 48, 26, function()
				return self.outfitOf[self.model] == outfit
			end, function()
				if (self.outfitOf[self.model] != outfit) then
					self.payload:Set("model", self:GetOutfitModel(outfit))
				end
			end)
			icon.outfit = outfit
		end
	end

	self:UpdateTabs()
	self:ShowPage(self.pages.clothes.button:IsVisible() and "clothes" or "hair")
end

-- a page with only one choice isn't shown
function PANEL:UpdateTabs()
	local outfit = self.outfitOf[self.model]
	local bHair = outfit != nil and #outfit.models > 1

	self.pages.clothes.button:SetVisible(#self.outfits > 1 or !bHair)
	self.pages.hair.button:SetVisible(bHair)
	self.tabs:InvalidateLayout()

	if (!bHair and self.page == "hair") then
		self:ShowPage("clothes")
	end
end

function PANEL:UpdateHairs()
	local outfit = self.outfitOf[self.model]
	if (!outfit or self.hairOutfit == outfit) then return end

	local page, last = self.pages.hair, self.hairOutfit
	self.hairOutfit = outfit

	if (last and #last.models == #outfit.models and self.models[last.models[1]].mdl == self.models[outfit.models[1]].mdl) then
		for k, v in ipairs(page.icons) do
			ApplyLook(v, self.models[outfit.models[k]])
		end

		return
	end

	page.scroll:Clear()
	page.icons = {}

	local layout = self:AddLayout(page.scroll)

	for hair, k in ipairs(outfit.models) do
		self:AddIcon(page, layout, self.models[k], 96, 112, 24, 0, function()
			return self.hairOf[self.model] == hair
		end, function()
			self.payload:Set("model", self.hairOutfit.models[hair])
		end)
	end
end

-- the model is also chosen by other parts of the menu
function PANEL:Think()
	if (!self.models or self.payload.model == self.model) then return end

	self.model = self.payload.model
	self:UpdateTabs()

	if (self.page == "hair") then
		self:UpdateHairs()
	end

	for _, v in ipairs(self.pages.clothes.icons) do
		ApplyLook(v, self.models[self:GetOutfitModel(v.outfit)])
	end
end

function PANEL:Paint(width, height)
	derma.SkinFunc("DrawImportantBackground", 0, 0, width, height, Color(255, 255, 255, 25))
end

vgui.Register("ixCharacterLooks", PANEL, "Panel")
