--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Window of the Reforger menu: reforger_menu in the console, or the button in the spawn menu
    - Left: addons and their sections. Right: one line for every setting, the full text is in the tooltip
    - The first place of an addon has presets and what the addon builds itself (def.build of Menu.AddPage)
    - def.sections = { { title, groups = { "aim" }, main = { "aim.error" } } }: groups of settings in a section, main ones are shown first
      and the rest after a click. Without sections every group is a section
    - Search goes over all addons
]]

local Menu = Reforger.Menu
local Tools = Menu.Tools

local WIDTH, HEIGHT = 960, 640
local TREE_WIDTH, LABEL_PART, CONTROL_WIDTH = 220, 0.5, 250
local ROW, RESET_WIDTH = 24, 24
local MAX_FOUND = 80
local SEARCH_DELAY = 0.3 -- seconds
local BACKGROUND = Color(242, 242, 242)
local OTHER = "Other"

Menu.WindowWidgets = Menu.WindowWidgets or {} -- [name] = list of functions that show the value again

local window -- { frame, tree, list, pageId, section, search, isChangedOnly, isAll }

local function ShortName(name)
    return string.gsub(name, "^reforger%.", "")
end

-- The help text is easier to read than the name of a convar.
local function GetLabel(info)
    local text = string.match(info.help, "^(.-)%. ") or info.help
    text = string.gsub(text, "%s*%.?%s*1/0$", "")

    return text ~= "" and text or ShortName(info.name)
end

local function AddText(form, text, isBold)
    local label = vgui.Create("DLabel", form)
    label:SetDark(true)
    if isBold then label:SetFont("DermaDefaultBold") end
    label:SetText(text)
    label:SizeToContents()
    form:AddItem(label)
end

-- Controls --------------------------------------------------------------------

-- Every function returns the panel and a function that shows the value.
local Controls = {}

function Controls.check(row, info, change)
    local holder = vgui.Create("DPanel", row)
    holder:SetPaintBackground(false)

    local box = vgui.Create("DCheckBox", holder)
    box:SetPos(0, (ROW - 15) / 2)
    box.OnChange = function(_, isChecked) change(isChecked and "1" or "0") end

    return holder, function() box:SetChecked((tonumber(info.value) or 0) ~= 0) end
end

function Controls.slider(row, info, change)
    local slider = vgui.Create("DNumSlider", row)
    slider.Label:SetVisible(false)
    slider:SetDark(true)
    slider:SetDecimals(Tools.Decimals(info))
    slider:SetMinMax(info.min, info.max)
    slider.OnValueChanged = function(_, value) change(Tools.FormatNumber(math.Round(value, Tools.Decimals(info)))) end

    return slider, function() slider:SetValue(tonumber(info.value) or info.min) end
end

function Controls.text(row, info, change)
    local entry = vgui.Create("DTextEntry", row)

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

local function AddRow(form, name)
    local info = Menu.Values[name]
    if not info then return false end

    local row = vgui.Create("DPanel", form)
    row:SetTall(ROW)
    row:SetPaintBackground(false)

    local label = vgui.Create("DLabel", row)
    label:SetDark(true)
    label:SetMouseInputEnabled(true)
    label:SetTooltip(info.help .. "\n" .. name .. Tools.LimitText(info) .. "\nDefault: " .. Tools.ShortValue(info.default))

    local isQuiet, control, show, reset = false

    local function Mark()
        local isChanged = Tools.Differs(info)
        label:SetFont(isChanged and "DermaDefaultBold" or "DermaDefault")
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
        reset:SetTooltip("Reset to " .. Tools.ShortValue(info.default))
        reset.DoClick = function()
            Menu.Change(name, info.default)
            Menu.Apply(name, true)
        end
    else
        control = vgui.Create("DLabel", row)
        control:SetDark(true)
        show = function() control:SetText(Tools.ShortValue(info.value)) end
    end

    row.PerformLayout = function(_, width, height)
        local labelWidth = math.max(width * LABEL_PART, width - CONTROL_WIDTH - RESET_WIDTH - 8)
        label:SetPos(0, 0)
        label:SetSize(labelWidth - 8, height)
        control:SetPos(labelWidth, 0)
        control:SetSize(width - labelWidth - RESET_WIDTH - 4, height)
        if reset then
            reset:SetPos(width - 18, (height - 16) / 2)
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

-- Returns a list of { title, names, main }, main is nil when everything is shown at once.
local function GetSections(page)
    local groups, sections, owner = {}, {}, {}

    for _, name in ipairs(Menu.PageNames(page)) do
        local group = Tools.GroupOf(page.prefixes, ShortName(name))
        groups[group] = groups[group] or {}
        table.insert(groups[group], name)
    end

    for _, def in ipairs(page.sections or {}) do
        local section = { title = def.title, names = {}, main = {} }

        for _, group in ipairs(def.groups) do
            owner[group] = true
            table.Add(section.names, groups[group] or {})
        end

        for _, name in ipairs(def.main or {}) do
            name = "reforger." .. page.prefixes[1] .. "." .. name
            if Menu.Values[name] then table.insert(section.main, name) end
        end

        if #section.main == 0 then section.main = nil end
        if #section.names > 0 then table.insert(sections, section) end
    end

    local other = { title = OTHER, names = {} }

    for group, names in SortedPairs(groups) do
        if not owner[group] and page.sections then
            table.Add(other.names, names)
        elseif not owner[group] then
            table.insert(sections, { title = string.upper(string.sub(group, 1, 1)) .. string.sub(group, 2), names = names })
        end
    end

    if #other.names > 0 then table.insert(sections, other) end
    return sections
end

local function AddForm(title)
    local form = vgui.Create("DForm", window.list)
    form:Dock(TOP)
    form:DockMargin(6, 6, 6, 0)
    form:SetLabel(title)

    return form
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

    if count == 0 then AddText(form, window.isChangedOnly and "Nothing was changed here." or "No settings.") end
end

local function ShowSection(page, section)
    local form = AddForm(page.title .. ": " .. section.title)
    local isShort = section.main and not window.isAll and not window.isChangedOnly and #section.main < #section.names

    AddRows(form, isShort and section.main or section.names)
    if not isShort then return end

    local more = vgui.Create("DButton", form)
    more:SetText("Show all settings (" .. #section.names .. ")")
    more.DoClick = function()
        window.isAll = true
        Menu.RefreshWindow()
    end
    form:AddItem(more)
end

local function ShowStart(page)
    if Tools.IsSuper() then Menu.BuildPresets(page, window.list) end
    if not page.build then return end

    local form = AddForm(page.title)
    local helper = { Get = Menu.Get, Refresh = Menu.Refresh }

    function helper.Button(text, command, ...)
        local arguments = { ... }
        local button = vgui.Create("DButton", form)
        button:SetText(tostring(text))
        button.DoClick = function() RunConsoleCommand(command, unpack(arguments)) end
        form:AddItem(button)

        return button
    end

    function helper.Convar(name) return AddRow(form, name) end
    function helper.Section(title) return AddText(form, tostring(title), true) end

    local isFine, message = pcall(page.build, form, helper)
    if not isFine then ErrorNoHalt("[Reforger] Menu: page " .. page.id .. ": " .. tostring(message) .. "\n") end
end

local function ShowFound(text)
    local count = 0

    for _, page in ipairs(Menu.SortedPages()) do
        local names = {}

        for _, name in ipairs(Menu.PageNames(page)) do
            local isFound = string.find(string.lower(name .. " " .. Menu.Values[name].help), text, 1, true)

            if isFound and IsShown(name) and count < MAX_FOUND then
                table.insert(names, name)
                count = count + 1
            end
        end

        if #names > 0 then AddRows(AddForm(page.title), names) end
    end

    if count == 0 then AddText(AddForm("Search"), "Nothing found.") end
end

-- Window ----------------------------------------------------------------------

local function GetPage()
    if window.pageId and Menu.Pages[window.pageId] then return Menu.Pages[window.pageId] end
    return Menu.SortedPages()[1]
end

local function FillList()
    Menu.WindowWidgets = {}
    window.list:Clear()

    if not Tools.IsAdmin() then return AddText(AddForm("Reforger"), "Only admins can see these settings.") end
    if Menu.State == "timeout" then return AddText(AddForm("Reforger"), "No answer from the server. Press Refresh.") end
    if Menu.State ~= "ready" then return AddText(AddForm("Reforger"), "Loading...") end

    if window.search ~= "" then return ShowFound(window.search) end

    local page = GetPage()
    if not page then return end

    for _, section in ipairs(GetSections(page)) do
        if section.title == window.section then return ShowSection(page, section) end
    end

    -- Changed settings of the whole addon.
    if window.isChangedOnly then return AddRows(AddForm(page.title), Menu.PageNames(page)) end

    ShowStart(page)
end

local function Select(pageId, section)
    window.pageId, window.section, window.isAll = pageId, section, false

    if window.search ~= "" then
        window.search = ""
        window.entry:SetText("")
    end

    FillList()
end

local function FillTree()
    window.tree:Clear()
    if Menu.State ~= "ready" then return end

    for _, page in ipairs(Menu.SortedPages()) do
        if #Menu.PageNames(page) > 0 then
            local node = window.tree:AddNode(page.title, "icon16/brick.png")
            node.DoClick = function() Select(page.id) end

            for _, section in ipairs(GetSections(page)) do
                local child = node:AddNode(section.title, "icon16/wrench.png")
                child.DoClick = function() Select(page.id, section.title) end
            end

            node:SetExpanded(GetPage() == page, true)
        end
    end
end

-- isTree: the list of addons may be another one now.
function Menu.RefreshWindow(isTree)
    if not window or not IsValid(window.frame) then return end

    if isTree then FillTree() end

    local isFine, message = pcall(FillList)
    if not isFine then ErrorNoHalt("[Reforger] Menu: " .. tostring(message) .. "\n") end
end

local function AddTop(frame)
    local top = vgui.Create("DPanel", frame)
    top:Dock(TOP)
    top:DockMargin(0, 0, 0, 4)
    top:SetTall(24)
    top:SetPaintBackground(false)

    local refresh = vgui.Create("DButton", top)
    refresh:Dock(RIGHT)
    refresh:SetWide(80)
    refresh:SetText("Refresh")
    refresh.DoClick = Menu.Refresh

    local changed = vgui.Create("DCheckBoxLabel", top)
    changed:Dock(RIGHT)
    changed:DockMargin(8, 4, 8, 0)
    changed:SetWide(120)
    changed:SetText("Only changed")
    changed.OnChange = function(_, isChecked)
        window.isChangedOnly = isChecked
        Menu.RefreshWindow()
    end

    local entry = vgui.Create("DTextEntry", top)
    entry:Dock(FILL)
    entry:SetPlaceholderText("Search in all addons")
    entry:SetUpdateOnType(true)
    entry.OnValueChange = function(_, text)
        timer.Create("Reforger.Menu.Search", SEARCH_DELAY, 1, function()
            if not window or not IsValid(window.frame) then return end

            window.search = string.lower(string.Trim(text))
            Menu.RefreshWindow()
        end)
    end

    return entry
end

function Menu.OpenWindow(pageId)
    if window and IsValid(window.frame) then window.frame:Remove() end

    local frame = vgui.Create("DFrame")
    frame:SetTitle("Reforger")
    frame:SetSize(math.min(WIDTH, ScrW() * 0.95), math.min(HEIGHT, ScrH() * 0.95))
    frame:Center()
    frame:SetSizable(true)
    frame:SetMinWidth(600)
    frame:SetMinHeight(300)
    frame:MakePopup()

    window = { frame = frame, pageId = pageId, search = "", isChangedOnly = false, isAll = false }
    window.entry = AddTop(frame)

    window.tree = vgui.Create("DTree", frame)
    window.tree:Dock(LEFT)
    window.tree:SetWide(TREE_WIDTH)

    window.list = vgui.Create("DScrollPanel", frame)
    window.list:Dock(FILL)
    window.list:DockMargin(4, 0, 0, 0)
    window.list.Paint = function(_, width, height) draw.RoundedBox(4, 0, 0, width, height, BACKGROUND) end

    Menu.Request()
    Menu.RefreshWindow(true)
end

concommand.Add("reforger_menu", function() Menu.OpenWindow() end, nil, "Opens the settings of Reforger")
