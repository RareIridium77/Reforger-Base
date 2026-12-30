--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Window of the Reforger menu: reforger_menu in the console, the button in the spawn menu or the quick menu on C
    - Left: addons, the chosen one shows its sections. Right: one line for every setting, the full text is in the tooltip
    - The first place of an addon has presets, what the addon builds itself (def.build of Menu.AddPage) and its sections
    - def.sections = { { title, groups = { "aim" }, prefixes = { "crew.fall" }, main = { "aim.error" } } }: a section takes
      the groups and the settings that start with its prefixes (the longest prefix wins). Main ones are shown first
      and the rest after a click. Without sections every group is a section
    - main names are after the first prefix of the page, or after "reforger."
    - Search goes over all addons
    - Look: cl_reforger_menu_style.lua
]]

local Menu = Reforger.Menu
local Tools = Menu.Tools

local WIDTH, HEIGHT = 1000, 660
local SIDE_WIDTH, HEADER, CLOSE = 230, 96, 40
local LABEL_PART, CONTROL_WIDTH = 0.5, 260
local ROW, RESET_WIDTH = 30, 24
local PAGE_ROW, SECTION_ROW = 36, 28
local MAX_FOUND = 80
local SEARCH_DELAY = 0.3 -- seconds
local COUNT_INTERVAL = 0.5 -- seconds, changed settings in the list of addons
local OTHER = "#reforger_base.other"
local ICON = "icon16/brick.png"

Menu.WindowWidgets = Menu.WindowWidgets or {} -- [name] = list of functions that show the value again

local window -- { frame, side, list, entry, pageId, section, search, isChangedOnly, isAll }

local function Colors() return Menu.Style.Colors end

local function ShortName(name)
    return string.gsub(name, "^reforger%.", "")
end

-- The help text is easier to read than the name of a convar.
local function GetLabel(info)
    local help = Menu.HelpOf(info)
    local text = string.match(help, "^(.-)%. ") or help
    text = string.gsub(text, "%s*%.?%s*1/0$", "")

    return text ~= "" and text or ShortName(info.name)
end
Menu.GetLabel = GetLabel

-- string.lower knows only English letters.
local function Lower(text)
    return utf8.force(string.lower(text)):gsub("[\208\209][\128-\191]", function(letter)
        local code = utf8.codepoint(letter)
        if code >= 0x410 and code <= 0x42F then return utf8.char(code + 32) end
        if code == 0x401 then return utf8.char(0x451) end
    end)
end

local function CountChanged(names)
    local count = 0

    for _, name in ipairs(names) do
        if Tools.Differs(Menu.Values[name]) then count = count + 1 end
    end

    return count
end

local function AddText(form, text, isBold)
    local label = vgui.Create("DLabel", form)
    Menu.Style.Label(label, isBold and Colors().text or Colors().dim, isBold and "Reforger.Menu.Bold" or "Reforger.Menu.Text")
    label:SetText(text)
    label:SizeToContents()
    label.reforgerStyled = true
    form:AddItem(label)
end

-- Controls --------------------------------------------------------------------

-- Every function returns the panel and a function that shows the value.
local Controls = {}

function Controls.check(row, info, change)
    local holder = vgui.Create("DPanel", row)
    holder:SetPaintBackground(false)

    local switch = Menu.Style.Switch(holder, function(isOn) change(isOn and "1" or "0") end)
    switch.reforgerStyled = true

    holder.PerformLayout = function(_, _, height) switch:SetPos(0, (height - switch:GetTall()) / 2) end

    return holder, function() switch:SetOn((tonumber(info.value) or 0) ~= 0) end
end

function Controls.slider(row, info, change)
    local slider = vgui.Create("DNumSlider", row)
    slider.Label:SetVisible(false)
    slider:SetDecimals(Tools.Decimals(info))
    slider:SetMinMax(info.min, info.max)
    slider.OnValueChanged = function(_, value) change(Tools.FormatNumber(math.Round(value, Tools.Decimals(info)))) end
    Menu.Style.Slider(slider)

    return slider, function() slider:SetValue(tonumber(info.value) or info.min) end
end

function Controls.text(row, info, change)
    local entry = vgui.Create("DTextEntry", row)
    Menu.Style.Entry(entry)

    local function Show() entry:SetText(info.value) end

    local function Commit()
        local value = entry:GetValue()
        if value == info.value then return end
        if tonumber(info.default) and not tonumber(value) then return Show() end

        change(value)
    end

    entry.OnEnter, entry.OnLoseFocus = Commit, Commit

    return entry, function() if not entry:HasFocus() then Show() end end
end

Controls.number = Controls.text
Menu.Controls = Controls -- the quick menu uses them too

local function AddRow(form, name)
    local info = Menu.Values[name]
    if not info then return false end

    local C = Colors()

    local row = vgui.Create("DPanel", form)
    row:SetTall(ROW)

    local label = vgui.Create("DLabel", row)
    Menu.Style.Label(label)
    label:SetMouseInputEnabled(true)
    label:SetTooltip(string.format(language.GetPhrase("reforger_base.default"), Menu.HelpOf(info), name, Tools.LimitText(info), Tools.ShortValue(info.default)))
    label.reforgerStyled = true

    local isQuiet, isChanged, control, show, reset = false, false

    local function Mark()
        isChanged = Tools.Differs(info)
        label:SetFont(isChanged and "Reforger.Menu.Bold" or "Reforger.Menu.Text")
        label:SetText(GetLabel(info))
        if reset then reset:SetVisible(isChanged) end
    end

    local function Change(value)
        if isQuiet then return end
        Menu.Change(name, value)
        Mark()
    end

    if Tools.IsSuper() then
        control, show = Controls[Tools.WidgetKind(info)](row, info, Change)

        reset = vgui.Create("DImageButton", row)
        reset:SetImage("icon16/arrow_undo.png")
        reset:SetTooltip(string.format(language.GetPhrase("reforger_base.reset_to_s"), Tools.ShortValue(info.default)))
        reset.DoClick = function()
            Menu.Change(name, info.default)
            Menu.Apply(name, true)
        end
    else
        control = vgui.Create("DLabel", row)
        Menu.Style.Label(control, C.dim)
        control.reforgerStyled = true
        show = function() control:SetText(Tools.ShortValue(info.value)) end
    end

    row.Paint = function(self, width, height)
        if self:IsHovered() or self:IsChildHovered() then draw.RoundedBox(4, 0, 0, width, height, C.hover) end
        if not isChanged then return end

        surface.SetDrawColor(C.accent)
        surface.DrawRect(0, 6, 3, height - 12)
    end

    row.PerformLayout = function(_, width, height)
        local labelWidth = math.max(width * LABEL_PART, width - CONTROL_WIDTH - RESET_WIDTH - 8)
        label:SetPos(12, 0)
        label:SetSize(labelWidth - 20, height)
        control:SetPos(labelWidth, 0)
        control:SetSize(width - labelWidth - RESET_WIDTH - 4, height)
        if reset then
            reset:SetPos(width - 20, (height - 16) / 2)
            reset:SetSize(16, 16)
        end
    end

    local function Update()
        if not IsValid(row) then return end

        isQuiet = true
        show()
        isQuiet = false
        Mark()
    end

    Menu.WindowWidgets[name] = Menu.WindowWidgets[name] or {}
    table.insert(Menu.WindowWidgets[name], Update)
    Update()

    form:AddItem(row)
    return true
end

-- Sections --------------------------------------------------------------------

local function MainName(page, name)
    local full = "reforger." .. page.prefixes[1] .. "." .. name
    if Menu.Values[full] then return full end

    full = "reforger." .. name
    return Menu.Values[full] and full or nil
end

-- The section with the longest prefix that fits the name, and that length.
local function SectionByPrefix(defs, short)
    local best, bestLength = nil, 0

    for index, def in ipairs(defs) do
        local prefix = def.prefixes and Menu.MatchPrefix(def.prefixes, short)
        if prefix and #prefix > bestLength then best, bestLength = index, #prefix end
    end

    return best
end

-- Returns a list of { title, names, main }, main is nil when everything is shown at once.
local function GetSections(page)
    local defs = page.sections or {}
    local sections, byGroup, groups, order = {}, {}, {}, {}

    for index, def in ipairs(defs) do
        sections[index] = { title = def.title, names = {}, main = {} }
        for _, group in ipairs(def.groups or {}) do byGroup[group] = index end
    end

    -- Names are in the order of the code, so are groups.
    for _, name in ipairs(Menu.PageNames(page)) do
        local short = ShortName(name)
        local group = Tools.GroupOf(page.prefixes, short)
        local index = SectionByPrefix(defs, short) or byGroup[group]

        if index then
            table.insert(sections[index].names, name)
        else
            if not groups[group] then
                groups[group] = {}
                table.insert(order, group)
            end

            table.insert(groups[group], name)
        end
    end

    for index, def in ipairs(defs) do
        for _, name in ipairs(def.main or {}) do
            local full = MainName(page, name)
            if full then table.insert(sections[index].main, full) end
        end
    end

    local list = {}

    for _, section in ipairs(sections) do
        if #section.main == 0 then section.main = nil end
        if #section.names > 0 then table.insert(list, section) end
    end

    local other = { title = OTHER, names = {} }

    for _, group in ipairs(order) do
        if page.sections then
            table.Add(other.names, groups[group])
        else
            table.insert(list, { title = Menu.GroupTitle(page, group), names = groups[group] })
        end
    end

    if #other.names > 0 then table.insert(list, other) end
    return list
end
Menu.GetSections = GetSections

local function AddCard(title)
    local form = vgui.Create("DForm", window.list)
    form:Dock(TOP)
    form:DockMargin(12, 10, 12, 0)
    form:SetLabel(title)
    Menu.Style.Card(form)

    return form
end

-- Title of the place over the cards.
local function AddHeading(title, names)
    local C = Colors()
    local count, changed = #names, CountChanged(names)
    local note = string.format(language.GetPhrase("reforger_base.settings_count"), count) .. (changed > 0 and ", " .. string.format(language.GetPhrase("reforger_base.changed_count"), changed) or "")

    local heading = vgui.Create("DPanel", window.list)
    heading:Dock(TOP)
    heading:DockMargin(12, 12, 12, 0)
    heading:SetTall(32)
    heading.Paint = function(_, _, height)
        draw.SimpleText(title, "Reforger.Menu.Title", 2, height / 2, C.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        surface.SetFont("Reforger.Menu.Title")
        draw.SimpleText(note, "Reforger.Menu.Small", surface.GetTextSize(title) + 14, height / 2 + 2, C.dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end
end

local function AddButton(form, text, onClick, isAccent)
    local button = vgui.Create("DButton", form)
    button:SetText(text)
    button:SetTall(26)
    button.DoClick = onClick
    button.reforgerStyled = true
    Menu.Style.Button(button, isAccent)
    form:AddItem(button)

    return button
end

local function IsShown(name)
    return not window.isChangedOnly or Tools.Differs(Menu.Values[name])
end

local function AddRows(form, names)
    local count = 0

    for _, name in ipairs(names) do
        if IsShown(name) then
            AddRow(form, name)
            count = count + 1
        end
    end

    if count == 0 then AddText(form, window.isChangedOnly and "#reforger_base.nothing_was_changed_here" or "#reforger_base.no_settings") end
end

local function ShowSection(page, section)
    AddHeading(page.title, section.names)

    local form = AddCard(section.title)
    local isShort = section.main and not window.isAll and not window.isChangedOnly and #section.main < #section.names

    AddRows(form, isShort and section.main or section.names)
    if not isShort then return end

    AddButton(form, string.format(language.GetPhrase("reforger_base.show_all_settings"), #section.names), function()
        window.isAll = true
        Menu.RefreshWindow()
    end)
end

local Select

-- Sections of the addon as big buttons, with the number of changed settings.
local function AddOverview(page)
    local C = Colors()
    local form = AddCard("#reforger_base.sections")

    for _, section in ipairs(GetSections(page)) do
        local changed = CountChanged(section.names)
        local note = #section.names .. (changed > 0 and "  ·  " .. string.format(language.GetPhrase("reforger_base.changed_count"), changed) or "")

        local button = vgui.Create("DButton", form)
        button:SetText("")
        button:SetTall(32)
        button.reforgerStyled = true
        button.navTitle = section.title
        button.DoClick = function() Select(page.id, section.title) end
        button.Paint = function(self, width, height)
            draw.RoundedBox(4, 0, 0, width, height, self:IsHovered() and C.line or C.hover)
            draw.SimpleText(section.title, "Reforger.Menu.Text", 12, height / 2, C.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            draw.SimpleText(note, "Reforger.Menu.Small", width - 12, height / 2, changed > 0 and C.accent or C.dim, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
        end
        form:AddItem(button)
    end
end

local function ShowStart(page)
    AddHeading(page.title, Menu.PageNames(page))

    if Tools.IsSuper() then
        Menu.BuildPresets(page, window.list)
    end

    if page.build then
        local form = AddCard(page.title)
        local helper = { Get = Menu.Get, Refresh = Menu.Refresh }

        function helper.Button(text, command, ...)
            local arguments = { ... }
            return AddButton(form, tostring(text), function() RunConsoleCommand(command, unpack(arguments)) end)
        end

        function helper.Convar(name) return AddRow(form, name) end
        function helper.Section(title) return AddText(form, tostring(title), true) end

        local isFine, message = pcall(page.build, form, helper)
        if not isFine then ErrorNoHalt("[Reforger] Menu: page " .. page.id .. ": " .. tostring(message) .. "\n") end

        Menu.Style.Restyle(form)
    end

    AddOverview(page)
end

local function ShowFound(text)
    local count = 0

    for _, page in ipairs(Menu.SortedPages()) do
        local names = {}

        for _, name in ipairs(Menu.PageNames(page)) do
            local info = Menu.Values[name]
            local isFound = string.find(Lower(name .. " " .. info.help .. " " .. Menu.HelpOf(info)), Lower(text), 1, true)

            if isFound and IsShown(name) and count < MAX_FOUND then
                table.insert(names, name)
                count = count + 1
            end
        end

        if #names > 0 then AddRows(AddCard(page.title), names) end
    end

    if count == 0 then AddText(AddCard("#reforger_base.search"), "#reforger_base.nothing_found") end
end

-- Window ----------------------------------------------------------------------

local function GetPage()
    if window.pageId and Menu.Pages[window.pageId] then return Menu.Pages[window.pageId] end
    return Menu.SortedPages()[1]
end

local function FillList()
    Menu.WindowWidgets = {}
    window.list:Clear()

    if not Tools.IsAdmin() then return AddText(AddCard("Reforger"), "#reforger_base.only_admins_can_see_these_settings") end
    if Menu.State == "timeout" then return AddText(AddCard("Reforger"), "#reforger_base.no_answer_from_the_server_press_refresh") end
    if Menu.State ~= "ready" then return AddText(AddCard("Reforger"), "#reforger_base.loading") end

    if window.search ~= "" then return ShowFound(window.search) end

    local page = GetPage()
    if not page then return end

    for _, section in ipairs(GetSections(page)) do
        if section.title == window.section then return ShowSection(page, section) end
    end

    -- Changed settings of the whole addon.
    if window.isChangedOnly then
        AddHeading(page.title, Menu.PageNames(page))
        return AddRows(AddCard(page.title), Menu.PageNames(page))
    end

    ShowStart(page)
end

-- A line in the list of addons: a page, or a section of the chosen page.
local function AddNav(title, isActive, names, onClick, icon)
    local C = Colors()
    local isPage = icon ~= nil

    local button = vgui.Create("DButton", window.side)
    button:Dock(TOP)
    button:DockMargin(6, isPage and 4 or 0, 6, 0)
    button:SetTall(isPage and PAGE_ROW or SECTION_ROW)
    button:SetText("")
    button.isNav, button.navTitle = true, title
    button.DoClick = onClick
    button.Paint = function(self, width, height)
        if RealTime() > (self.nextCount or 0) then
            self.nextCount = RealTime() + COUNT_INTERVAL
            self.changed = CountChanged(names)
        end

        if isActive then
            draw.RoundedBox(4, 0, 0, width, height, C.accentSoft)
            surface.SetDrawColor(C.accent)
            surface.DrawRect(0, 6, 3, height - 12)
        elseif self:IsHovered() then
            draw.RoundedBox(4, 0, 0, width, height, C.hover)
        end

        local x = 14
        if isPage then
            self.material = self.material or Material(icon)
            surface.SetDrawColor(255, 255, 255, 255)
            surface.SetMaterial(self.material)
            surface.DrawTexturedRect(x, height / 2 - 8, 16, 16)
            x = x + 24
        else
            x = x + 26
        end

        local color = (isActive or isPage) and C.text or C.dim
        draw.SimpleText(title, isPage and "Reforger.Menu.Bold" or "Reforger.Menu.Text", x, height / 2, color, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)

        if (self.changed or 0) > 0 then
            draw.SimpleText(self.changed, "Reforger.Menu.Small", width - 10, height / 2, C.accent, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
        end
    end

    return button
end

local function FillSide()
    window.side:Clear()
    if Menu.State ~= "ready" then return end

    local current = GetPage()

    for _, page in ipairs(Menu.SortedPages()) do
        local names = Menu.PageNames(page)

        if #names > 0 then
            local isCurrent = page == current
            AddNav(page.title, isCurrent and not window.section, names, function() Select(page.id) end, page.icon or ICON)

            if isCurrent then
                for _, section in ipairs(GetSections(page)) do
                    AddNav(section.title, window.section == section.title, section.names, function() Select(page.id, section.title) end)
                end
            end
        end
    end
end

-- isTree: the list of addons may be another one now.
function Menu.RefreshWindow(isTree)
    if not window or not IsValid(window.frame) then return end

    if isTree then FillSide() end

    local isFine, message = pcall(FillList)
    if not isFine then ErrorNoHalt("[Reforger] Menu: " .. tostring(message) .. "\n") end
end

function Select(pageId, section)
    window.pageId, window.section, window.isAll = pageId, section, false

    if window.search ~= "" then
        window.search = ""
        window.entry:SetText("")
    end

    Menu.RefreshWindow(true)
end

local function AddTop(parent)
    local C = Colors()

    local top = vgui.Create("DPanel", parent)
    top:Dock(TOP)
    top:DockMargin(12, 10, 12, 0)
    top:SetTall(28)
    top:SetPaintBackground(false)

    local refresh = vgui.Create("DButton", top)
    refresh:Dock(RIGHT)
    refresh:SetWide(80)
    refresh:SetText("#reforger_base.refresh")
    refresh.DoClick = Menu.Refresh
    Menu.Style.Button(refresh)

    local changed = vgui.Create("DButton", top)
    changed:Dock(RIGHT)
    changed:DockMargin(8, 0, 8, 0)
    changed:SetWide(110)
    changed:SetText("#reforger_base.only_changed")
    changed.isOn = false
    changed.DoClick = function(self)
        self.isOn = not self.isOn
        window.isChangedOnly = self.isOn
        self:SetTextColor(self.isOn and C.dark or C.text)
        Menu.RefreshWindow()
    end
    Menu.Style.Button(changed)
    changed.Paint = function(self, width, height)
        local color = self.isOn and C.accent or (self:IsHovered() and C.line or C.hover)
        draw.RoundedBox(4, 0, 0, width, height, color)
    end

    local entry = vgui.Create("DTextEntry", top)
    entry:Dock(FILL)
    entry:SetPlaceholderText("#reforger_base.search_in_all_addons")
    entry:SetUpdateOnType(true)
    Menu.Style.Entry(entry)
    entry.OnValueChange = function(_, text)
        timer.Create("Reforger.Menu.Search", SEARCH_DELAY, 1, function()
            if not window or not IsValid(window.frame) then return end

            window.search = string.lower(string.Trim(text))
            Menu.RefreshWindow()
        end)
    end

    return entry
end

local function AddFrame()
    local C = Colors()

    local frame = vgui.Create("DFrame")
    frame:SetTitle("")
    frame:ShowCloseButton(false)
    frame.btnMaxim:SetVisible(false)
    frame.btnMinim:SetVisible(false)
    frame:SetSize(math.min(WIDTH, ScrW() * 0.95), math.min(HEIGHT, ScrH() * 0.95))
    frame:Center()
    frame:SetSizable(true)
    frame:SetMinWidth(640)
    frame:SetMinHeight(320)
    frame:DockPadding(0, HEADER, 0, 0)
    frame.Paint = function(_, width, height)
        draw.RoundedBox(6, 0, 0, width, height, C.back)
        Menu.PaintBanner(width, HEADER, "SETTINGS")
    end

    Menu.DragByBanner(frame, HEADER)

    local close = vgui.Create("DButton", frame)
    close:SetText("×")
    close:SetFont("Reforger.Menu.Header")
    close:SetTextColor(C.text)
    close.DoClick = function() frame:Close() end
    close.Paint = function(self, width, height)
        if self:IsHovered() then draw.RoundedBoxEx(6, 0, 0, width, height, C.accent, false, true, false, false) end
    end

    local layout = frame.PerformLayout
    frame.PerformLayout = function(self, width, height)
        layout(self, width, height)
        close:SetPos(width - CLOSE, 0)
        close:SetSize(CLOSE, CLOSE)
    end

    return frame
end

function Menu.OpenWindow(pageId)
    if window and IsValid(window.frame) then window.frame:Remove() end

    local frame = AddFrame()
    frame:MakePopup()

    window = { frame = frame, pageId = pageId, search = "", isChangedOnly = false, isAll = false }

    window.side = vgui.Create("DScrollPanel", frame)
    window.side:Dock(LEFT)
    window.side:SetWide(SIDE_WIDTH)
    window.side.Paint = function(_, width, height) draw.RoundedBoxEx(6, 0, 0, width, height, Colors().side, false, false, true, false) end
    Menu.Style.ScrollBar(window.side)

    local right = vgui.Create("DPanel", frame)
    right:Dock(FILL)
    right:SetPaintBackground(false)

    window.entry = AddTop(right)

    window.list = vgui.Create("DScrollPanel", right)
    window.list:Dock(FILL)
    window.list:DockMargin(0, 0, 0, 10)
    Menu.Style.ScrollBar(window.list)

    Menu.Request()
    Menu.RefreshWindow(true)
end

concommand.Add("reforger_menu", function() Menu.OpenWindow() end, nil, "Opens the settings of Reforger")
