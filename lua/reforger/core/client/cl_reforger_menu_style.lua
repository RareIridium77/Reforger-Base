--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Look of the Reforger menu: dark maroon panels with one dusty red accent, like the icon of Damage Reworked
    - Used by the window (cl_reforger_menu_window.lua) and the quick menu (cl_reforger_menu_quick.lua)
    - Restyle(panel) dresses what pages build themselves with usual Derma panels
]]

local Menu = Reforger.Menu

local Style = {}
Menu.Style = Style

local C = {
    back = Color(26, 14, 16),
    side = Color(20, 10, 12),
    card = Color(39, 21, 24),
    field = Color(18, 8, 9),
    hover = Color(58, 32, 36),
    line = Color(87, 50, 56),
    text = Color(244, 238, 238),
    dim = Color(184, 154, 157),
    accent = Color(184, 90, 95),
    accentLight = Color(212, 122, 127),
    accentSoft = Color(184, 90, 95, 75),
    dark = Color(20, 8, 10),
    skyTop = Color(42, 26, 27),
    skyBottom = Color(165, 87, 91),
    ground = Color(11, 5, 6),
    none = Color(0, 0, 0, 0),
}
Style.Colors = C

local SWITCH_WIDTH, SWITCH_HEIGHT = 34, 18
local SWITCH_SPEED = 14
local DARK_SUM = 300 -- labels darker than this were made for a light background, dark red notes too

-- "Roboto Cn" is Roboto Condensed, it comes with the game.
surface.CreateFont("Reforger.Menu.Banner", { font = "Roboto Cn", size = 36, weight = 700, extended = true })
surface.CreateFont("Reforger.Menu.Title", { font = "Roboto Cn", size = 23, weight = 700, extended = true })
surface.CreateFont("Reforger.Menu.Header", { font = "Roboto Cn", size = 19, weight = 700, extended = true })
surface.CreateFont("Reforger.Menu.Text", { font = "Roboto", size = 15, weight = 500, extended = true })
surface.CreateFont("Reforger.Menu.Bold", { font = "Roboto", size = 15, weight = 800, extended = true })
surface.CreateFont("Reforger.Menu.Small", { font = "Roboto", size = 13, weight = 500, extended = true })

function Style.Label(label, color, font)
    label:SetTextColor(color or C.text)
    label:SetFont(font or "Reforger.Menu.Text")
end

function Style.Button(button, isAccent)
    button:SetFont("Reforger.Menu.Text")
    button:SetTextColor(isAccent and C.dark or C.text)

    button.Paint = function(self, width, height)
        local color = isAccent and C.accent or C.hover

        if not self:IsEnabled() then
            color = C.field
        elseif self:IsHovered() then
            color = isAccent and C.accentLight or C.line
        end

        draw.RoundedBox(4, 0, 0, width, height, color)
    end
end

local function PaintEntry(self, width, height)
    draw.RoundedBox(4, 0, 0, width, height, C.field)
    if self:HasFocus() then
        surface.SetDrawColor(C.accent)
        surface.DrawOutlinedRect(0, 0, width, height)
    end

    local placeholder = self.GetPlaceholderText and self:GetPlaceholderText()
    if self:GetText() == "" and placeholder and placeholder ~= "" and not self:HasFocus() then
        draw.SimpleText(placeholder, "Reforger.Menu.Text", 6, height / 2, C.dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end

    self:DrawTextEntryText(C.text, C.accent, C.text)
end

function Style.Entry(entry)
    entry:SetFont("Reforger.Menu.Text")
    entry.Paint = PaintEntry
end

-- Slider with the number field of DNumSlider, the field is on the right.
function Style.Slider(slider)
    slider:SetDark(false)

    local area, bar = slider.TextArea, slider.Slider
    area:SetFont("Reforger.Menu.Text")
    area.Paint = function(self) self:DrawTextEntryText(C.text, C.accent, C.text) end

    bar.Paint = function(self, width, height)
        local left, right = 8, width - 8
        local x = left + (right - left) * math.Clamp(self:GetSlideX(), 0, 1)

        draw.RoundedBox(2, left, height / 2 - 2, right - left, 4, C.line)
        draw.RoundedBox(2, left, height / 2 - 2, x - left, 4, C.accent)
    end

    bar.Knob.Paint = function(self, width, height)
        local size = math.min(width, height) - 2
        draw.RoundedBox(size / 2, (width - size) / 2, (height - size) / 2, size, size, self:IsHovered() and C.accentLight or C.text)
    end
end

function Style.ComboBox(box)
    box:SetFont("Reforger.Menu.Text")
    box:SetTextColor(C.text)
    box.Paint = function(self, width, height)
        draw.RoundedBox(4, 0, 0, width, height, self:IsHovered() and C.hover or C.field)
    end
end

-- A switch for 1/0 settings, onToggle(isOn) is called after a click.
function Style.Switch(parent, onToggle)
    local switch = vgui.Create("DButton", parent)
    switch:SetText("")
    switch:SetSize(SWITCH_WIDTH + 4, SWITCH_HEIGHT + 4)
    switch.isOn, switch.slide = false, 0

    function switch:SetOn(isOn) self.isOn = isOn end

    switch.DoClick = function(self)
        if not self:IsEnabled() then return end

        self.isOn = not self.isOn
        onToggle(self.isOn)
    end

    switch.Paint = function(self, _, height)
        self.slide = Lerp(math.min(FrameTime() * SWITCH_SPEED, 1), self.slide, self.isOn and 1 or 0)

        local y = (height - SWITCH_HEIGHT) / 2
        local knob = SWITCH_HEIGHT - 4
        local back = self.isOn and C.accent or C.line
        if not self:IsEnabled() then back = C.hover end

        draw.RoundedBox(SWITCH_HEIGHT / 2, 0, y, SWITCH_WIDTH, SWITCH_HEIGHT, back)
        draw.RoundedBox(knob / 2, 2 + (SWITCH_WIDTH - knob - 4) * self.slide, y + 2, knob, knob, C.text)
    end

    return switch
end

-- A card with a title, it is a DForm so pages can add their own panels to it.
function Style.Card(form)
    form.Paint = function(_, width, height) draw.RoundedBox(6, 0, 0, width, height, C.card) end

    local header = form.Header
    header:SetTall(30)
    header:SetFont("Reforger.Menu.Header")
    header:SetTextColor(C.text)
    header:SetTextInset(14, 0)
    header.Paint = function(_, _, height)
        surface.SetDrawColor(C.accent)
        surface.DrawRect(0, 8, 3, height - 16)
    end
end

function Style.ScrollBar(scroll)
    local bar = scroll:GetVBar()
    bar:SetWide(8)
    bar:SetHideButtons(true)
    bar.Paint = function() end
    bar.btnGrip.Paint = function(self, width, height)
        draw.RoundedBox(4, 1, 0, width - 2, height, self:IsHovered() and C.dim or C.line)
    end
end

local function IsDark(color)
    return not color or color.r + color.g + color.b < DARK_SUM
end

-- Dresses usual Derma panels that a page made for a light background.
function Style.Restyle(panel)
    for _, child in ipairs(panel:GetChildren()) do
        local class = child.ClassName

        if child.reforgerStyled then
            -- made by the menu itself
        elseif class == "DNumSlider" then
            Style.Slider(child)
            Style.Label(child.Label)
        elseif class == "DComboBox" then
            Style.ComboBox(child)
        elseif class == "DButton" then
            Style.Button(child)
        elseif class == "DTextEntry" then
            Style.Entry(child)
        elseif class == "DLabel" and IsDark(child:GetTextColor()) then
            Style.Label(child)
        end

        if class ~= "DNumSlider" and class ~= "DComboBox" then Style.Restyle(child) end
    end
end
