--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Reforger Menu, client side
    - The window with all settings is in cl_reforger_menu_window.lua, the spawn menu tab "Reforger" only opens it
    - Addons add a page with Reforger.Menu.AddPage(id, { title, order, prefixes, build })
      from lua/reforger/modules/client/<addon>/ (core is loaded before modules)
    - Presets of a page are in cl_reforger_menu_presets.lua
    - Server convars are not replicated, so values come from the server by net messages
      (see core/server/reforger_menu.lua) and changes are sent back after a short wait
    - The widgets never use SetConVar: they set the value by hand
    - A value that came from the server is never sent back
]]

Reforger = Reforger or {}
Reforger.Menu = Reforger.Menu or {}

local Menu = Reforger.Menu

Menu.Pages = Menu.Pages or {} -- [id] = page
Menu.Values = Menu.Values or {} -- [name] = { name, value, default, help, min, max, order }, all strings but min, max and order
Menu.Pending = Menu.Pending or {} -- [name] = value, changed here and not sent yet
Menu.State = Menu.State or "idle" -- idle, loading, ready, timeout
Menu.NextRequest = Menu.NextRequest or 0

local NET_REQUEST = "Reforger.Menu.Request"
local NET_DATA = "Reforger.Menu.Data"
local NET_SET = "Reforger.Menu.Set"
local NET_UPDATE = "Reforger.Menu.Update"

local PREFIX = "reforger."
local TAB = "Reforger"
local CATEGORY = "Settings"
local SEND_TIMER = "Reforger.Menu.Send"
local WAIT_TIMER = "Reforger.Menu.Wait"
local SEND_DELAY = 0.3 -- wait after the last change
local WAIT_TIME = 4 -- seconds until "no answer"
local REQUEST_DELAY = 1.1 -- the server accepts one request per second
local MAX_BATCH = 200
local MAX_VALUE = 200
local MAX_DATA = 4 * 1024 * 1024
local FOLD_FROM = 4 -- groups are folded when there are more of them

local function IsAdmin()
    local ply = LocalPlayer()
    return IsValid(ply) and (ply:IsAdmin() or ply:IsSuperAdmin())
end

local function IsSuper()
    local ply = LocalPlayer()
    return IsValid(ply) and ply:IsSuperAdmin()
end

local function Log(message)
    ErrorNoHalt("[Reforger] Menu: " .. tostring(message) .. "\n")
end

local function ShortName(name)
    return string.sub(name, #PREFIX + 1)
end

local function ShortValue(value)
    value = tostring(value)
    if #value > 24 then return string.sub(value, 1, 21) .. "..." end
    return value
end

local function FormatNumber(number)
    return string.format("%.10g", number + 0)
end

local function Differs(info)
    local value, default = tonumber(info.value), tonumber(info.default)
    if value and default then return math.abs(value - default) > 1e-9 end
    return info.value ~= info.default
end

local function Capitalize(text)
    return string.upper(string.sub(text, 1, 1)) .. string.sub(text, 2)
end

-- Text of a key of resource/localization, or the given text when there is no such key.
function Menu.Phrase(key, fallback)
    local text = language.GetPhrase(key)
    return text ~= key and text or fallback
end

-- The server sends the help in English, translations are found by the name of the convar.
-- info.help itself must stay English: "1/0" in it makes a checkbox.
function Menu.HelpOf(info)
    if info.help == "" then return "" end
    return Menu.Phrase("convar." .. info.name, info.help)
end

function Menu.GroupTitle(page, group)
    return Menu.Phrase("convar.group." .. page.id .. "." .. group, Capitalize(group))
end

local function Parts(text)
    local parts = {}
    for part in string.gmatch(text, "[^%.]+") do parts[#parts + 1] = part end
    return parts
end

-- Prefixes are whole parts of the name: "crew" is "crew" and "crew.*", never "crewman.*"
local function MatchPrefix(prefixes, short)
    local best

    for _, prefix in ipairs(prefixes) do
        if short == prefix or string.sub(short, 1, #prefix + 1) == prefix .. "." then
            if not best or #prefix > #best then best = prefix end
        end
    end

    return best
end
Menu.MatchPrefix = MatchPrefix

-- Group is the part after the prefix, a convar right under the prefix goes to the last part of the prefix
local function GroupOf(prefixes, short)
    local prefix = MatchPrefix(prefixes, short)
    if not prefix then return "other", short end

    local rest = short == prefix and "" or string.sub(short, #prefix + 2)
    local parts = Parts(rest)

    if #parts >= 2 then
        return parts[1], table.concat(parts, ".", 2)
    end

    local prefixParts = Parts(prefix)
    local group = prefixParts[#prefixParts] or "other"

    return group, rest ~= "" and rest or group
end

local function LabelOf(prefixes, short)
    local prefix = MatchPrefix(prefixes, short)
    if not prefix or short == prefix then return short end
    return string.sub(short, #prefix + 2)
end

-- Pages ---------------------------------------------------------------------

function Menu.AddPage(id, def)
    if not isstring(id) or id == "" or not istable(def) then return end

    local page = Menu.Pages[id] or {}
    local prefixes = {}

    for _, prefix in ipairs(istable(def.prefixes) and def.prefixes or {}) do
        if isstring(prefix) then
            if string.sub(prefix, 1, #PREFIX) == PREFIX then prefix = string.sub(prefix, #PREFIX + 1) end
            prefix = string.gsub(prefix, "%.+$", "")
            if prefix ~= "" then prefixes[#prefixes + 1] = prefix end
        end
    end

    page.id = id
    page.title = isstring(def.title) and def.title or id
    page.order = tonumber(def.order) or 100
    page.prefixes = prefixes
    page.build = isfunction(def.build) and def.build or nil
    page.sections = istable(def.sections) and def.sections or nil -- see cl_reforger_menu_window.lua
    page.quick = istable(def.quick) and def.quick or nil -- see cl_reforger_menu_quick.lua
    page.icon = isstring(def.icon) and def.icon or nil
    page.widgets = page.widgets or {}
    page.shown = page.shown or {}
    page.groups = page.groups or {}
    page.folded = page.folded or {}

    Menu.Pages[id] = page
end

function Menu.SortedPages()
    local list = {}
    for _, page in pairs(Menu.Pages) do list[#list + 1] = page end

    table.sort(list, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.title < b.title
    end)

    return list
end

-- Settings in the order of the code, an old server without the order gives them by name.
function Menu.SortNames(names)
    table.sort(names, function(a, b)
        local orderA, orderB = Menu.Values[a].order, Menu.Values[b].order
        if orderA ~= orderB then return orderA < orderB end
        return a < b
    end)

    return names
end

function Menu.PageNames(page)
    local names = {}

    for name in pairs(Menu.Values) do
        if MatchPrefix(page.prefixes, ShortName(name)) then names[#names + 1] = name end
    end

    return Menu.SortNames(names)
end

-- Network -------------------------------------------------------------------

function Menu.Request()
    if not IsAdmin() then return end
    if SysTime() < Menu.NextRequest then return end

    Menu.NextRequest = SysTime() + REQUEST_DELAY
    if Menu.State ~= "ready" then Menu.State = "loading" end

    net.Start(NET_REQUEST)
    net.SendToServer()

    timer.Create(WAIT_TIMER, WAIT_TIME, 1, function()
        if Menu.State ~= "loading" then return end

        Menu.State = "timeout"
        Menu.RebuildAll()
    end)
end

function Menu.Refresh()
    Menu.Request()
end

-- A change is sent when nothing was changed for a moment, all waiting changes go in one message
function Menu.Change(name, value)
    local info = Menu.Values[name]
    if not info or not isstring(value) then return end

    value = string.sub(value, 1, MAX_VALUE)

    info.value = value
    Menu.Pending[name] = value

    timer.Create(SEND_TIMER, SEND_DELAY, 1, Menu.Flush)
end

function Menu.Flush()
    local names = {}
    for name in pairs(Menu.Pending) do names[#names + 1] = name end

    if #names == 0 then return end
    table.sort(names)

    local count = math.min(#names, MAX_BATCH)

    net.Start(NET_SET)
    net.WriteUInt(count, 8)

    for index = 1, count do
        net.WriteString(names[index])
        net.WriteString(Menu.Pending[names[index]])
        Menu.Pending[names[index]] = nil
    end

    net.SendToServer()

    if next(Menu.Pending) then
        timer.Create(SEND_TIMER, SEND_DELAY, 1, Menu.Flush)
    end
end

function Menu.Get(name)
    local info = Menu.Values[name]
    return info and info.value or nil
end

function Menu.Apply(name, force)
    for _, page in pairs(Menu.Pages) do
        for _, widget in ipairs(page.widgets[name] or {}) do
            widget.Update(force)
        end
    end

    for _, update in ipairs(Menu.WindowWidgets and Menu.WindowWidgets[name] or {}) do update() end
    for _, update in ipairs(Menu.QuickWidgets and Menu.QuickWidgets[name] or {}) do update() end
end

-- Value from the server. A value that is waiting to be sent wins, the server gets it soon anyway
function Menu.ApplyValue(name, value)
    local info = Menu.Values[name]
    if not info or Menu.Pending[name] ~= nil then return end

    info.value = value
    Menu.Apply(name, false)
end

function Menu.LoadData(data)
    local json = util.Decompress(data, MAX_DATA)
    local list = json and util.JSONToTable(json)

    if not istable(list) then
        Log("bad data from the server")
        return
    end

    local values = {}

    for _, item in ipairs(list) do
        if istable(item) and isstring(item.n) and isstring(item.v) then
            values[item.n] = {
                name = item.n,
                value = item.v,
                default = tostring(item.d or ""),
                help = tostring(item.h or ""),
                min = isnumber(item.a) and item.a or nil,
                max = isnumber(item.b) and item.b or nil,
                order = isnumber(item.o) and item.o or math.huge,
            }
        end
    end

    Menu.Values = values
    Menu.State = "ready"
    timer.Remove(WAIT_TIMER)

    Menu.RebuildAll()
end

net.Receive(NET_DATA, function()
    local token = net.ReadUInt(16)
    local index = net.ReadUInt(8)
    local total = net.ReadUInt(8)
    local part = net.ReadData(net.ReadUInt(16))

    if total < 1 or index < 1 or index > total then return end

    local incoming = Menu.Incoming

    if not incoming or incoming.token ~= token then
        incoming = { token = token, total = total, parts = {}, got = 0 }
        Menu.Incoming = incoming
    end

    if incoming.total ~= total or incoming.parts[index] then return end

    incoming.parts[index] = part
    incoming.got = incoming.got + 1

    if incoming.got < incoming.total then return end

    Menu.Incoming = nil
    Menu.LoadData(table.concat(incoming.parts))
end)

net.Receive(NET_UPDATE, function()
    for _ = 1, net.ReadUInt(8) do
        local name = net.ReadString()
        Menu.ApplyValue(name, net.ReadString())
    end
end)

-- Widgets -------------------------------------------------------------------

local function AddNote(form, text)
    local label = form:Help(text)
    return label
end

local function AddButton(form, text, onClick)
    local button = vgui.Create("DButton", form)
    button:SetText(text)
    button.DoClick = onClick
    form:AddItem(button)

    return button
end

local function AddLabel(form, text, bold)
    local label = vgui.Create("DLabel", form)
    label:SetDark(true)
    if bold then label:SetFont("DermaDefaultBold") end
    label:SetText(text)
    label:SizeToContents()
    form:AddItem(label)

    return label
end

local function Decimals(info)
    local default = tonumber(info.default) or 0
    local values = { info.min, info.max, default }
    local whole = true

    for _, value in ipairs(values) do
        if value ~= math.floor(value) then whole = false end
    end

    if whole then return 0 end
    if info.max - info.min <= 2 then return 3 end

    return 2
end

local function WidgetKind(info)
    local number = tonumber(info.default) ~= nil

    if info.min == 0 and info.max == 1 and string.find(info.help, "1/0", 1, true) then return "check" end
    if number and info.min and info.max then return "slider" end
    if number then return "number" end

    return "text"
end

local function LimitText(info)
    if info.min and info.max then return " " .. string.format(language.GetPhrase("reforger_base.limit_both"), info.min, info.max) end
    if info.min then return " " .. string.format(language.GetPhrase("reforger_base.limit_min"), info.min) end
    if info.max then return " " .. string.format(language.GetPhrase("reforger_base.limit_max"), info.max) end

    return ""
end

-- For the window
Menu.Tools = {
    IsAdmin = IsAdmin, IsSuper = IsSuper, GroupOf = GroupOf, Differs = Differs, Decimals = Decimals,
    WidgetKind = WidgetKind, LimitText = LimitText, ShortValue = ShortValue, FormatNumber = FormatNumber
}

-- Adds the controls of one server convar to the form. The widget is kept in page.widgets
local function AddConvar(page, form, name, label)
    local info = Menu.Values[name]
    if not info then return false end

    page.shown[name] = true

    local super = IsSuper()
    local kind = WidgetKind(info)
    local widget = { quiet = false }
    local control, caption, resetButton
    local setControl

    function widget.Marks()
        if not IsValid(control) and not IsValid(caption) then return end

        local text = label .. (Differs(info) and " *" or "")

        if not super then
            if IsValid(caption) then caption:SetText(text .. ": " .. ShortValue(info.value)) end
            return
        end

        if kind == "check" then
            control:SetText(text)
            control:SizeToContents()
        elseif kind == "slider" then
            control:SetText(text)
        else
            caption:SetText(text)
        end

        if IsValid(resetButton) then resetButton:SetEnabled(Differs(info)) end
    end

    -- A change made in the code must not look like a change made by the player
    function widget.Update(force)
        if not force and Menu.Pending[name] ~= nil then return end

        if super and IsValid(control) then
            widget.quiet = true
            local ok, err = pcall(setControl, force)
            widget.quiet = false

            if not ok then Log(err) end
        end

        widget.Marks()
    end

    if not super then
        caption = AddLabel(form, label)
        caption:SetTooltip(name)
    elseif kind == "check" then
        control = vgui.Create("DCheckBoxLabel", form)
        control:SetDark(true)
        control:SetTooltip(name)
        form:AddItem(control)

        setControl = function()
            control:SetChecked((tonumber(info.value) or 0) ~= 0)
        end

        control.OnChange = function(_, checked)
            if widget.quiet then return end

            Menu.Change(name, checked and "1" or "0")
            widget.Marks()
        end
    elseif kind == "slider" then
        control = vgui.Create("DNumSlider", form)
        control:SetDark(true)
        control:SetTooltip(name)
        form:AddItem(control)

        widget.quiet = true
        control:SetDecimals(Decimals(info))
        control:SetMinMax(info.min, info.max)
        widget.quiet = false

        setControl = function()
            local value = tonumber(info.value) or info.min
            if math.abs(control:GetValue() - value) > 1e-9 then control:SetValue(value) end
        end

        control.OnValueChanged = function(_, value)
            if widget.quiet then return end

            value = isnumber(value) and value or control:GetValue()

            -- The slider gives 437.28 even when it shows 437
            Menu.Change(name, FormatNumber(math.Round(value, Decimals(info))))
            widget.Marks()
        end
    else
        caption = vgui.Create("DLabel", form)
        caption:SetDark(true)
        caption:SetTooltip(name)

        control = vgui.Create("DTextEntry", form)
        control:Dock(TOP) -- full width, like DForm:TextEntry
        form:AddItem(caption, control)

        setControl = function(force)
            if control:HasFocus() and not force then return end
            control:SetValue(info.value)
        end

        local function Commit()
            if widget.quiet then return end

            local value = control:GetValue()
            if value == info.value then return end

            if kind == "number" and tonumber(value) == nil then
                widget.Update(true)
                return
            end

            Menu.Change(name, value)
            widget.Marks()
        end

        -- The old functions tell the spawn menu that the keyboard is free again, they must still run
        local oldEnter, oldLose = control.OnEnter, control.OnLoseFocus

        control.OnEnter = function(self, ...)
            Commit()
            if oldEnter then return oldEnter(self, ...) end
        end

        control.OnLoseFocus = function(self, ...)
            Commit()
            if oldLose then return oldLose(self, ...) end
        end
    end

    if info.help ~= "" then
        form:ControlHelp(Menu.HelpOf(info) .. (kind == "number" and LimitText(info) or ""))
    end

    if super then
        resetButton = AddButton(form, string.format(language.GetPhrase("reforger_base.reset_to_s"), ShortValue(info.default)), function()
            Menu.Change(name, info.default)
            widget.Update(true)
        end)
    end

    page.widgets[name] = page.widgets[name] or {}
    table.insert(page.widgets[name], widget)

    widget.Update(true)

    return true
end

-- Pages: building ---------------------------------------------------------------

local function ResetPage(page)
    local count = 0

    for name in pairs(page.shown) do
        local info = Menu.Values[name]

        if info and Differs(info) then
            Menu.Change(name, info.default)
            Menu.Apply(name, true)
            count = count + 1
        end
    end

    return count
end

local function MakeHelper(page, panel)
    local helper = {}

    function helper.Button(label, command, ...)
        if not isstring(command) then return end

        local args = { ... }

        return AddButton(panel, tostring(label), function()
            RunConsoleCommand(command, unpack(args))
        end)
    end

    function helper.Convar(name)
        if not isstring(name) then return false end

        local short = ShortName(name)
        return AddConvar(page, panel, name, LabelOf(page.prefixes, short))
    end

    function helper.Section(title)
        return AddLabel(panel, tostring(title), true)
    end

    helper.Get = Menu.Get
    helper.Refresh = Menu.Refresh

    return helper
end

local function AddAutomaticList(page, panel, names)
    local groups, titles = {}, {}

    for _, name in ipairs(names) do
        if not page.shown[name] then
            local group, label = GroupOf(page.prefixes, ShortName(name))

            if not groups[group] then
                groups[group] = {}
                titles[#titles + 1] = group
            end

            table.insert(groups[group], { name = name, label = label })
        end
    end

    -- Groups and settings in the order of the code: names are sorted already.
    for _, title in ipairs(titles) do
        local items = groups[title]

        local folded = page.folded[title]
        if folded == nil then folded = #titles >= FOLD_FROM end

        local category = vgui.Create("DForm", panel)
        category:SetLabel(Menu.GroupTitle(page, title))
        panel:AddItem(category)

        for _, item in ipairs(items) do
            AddConvar(page, category, item.name, item.label)
        end

        category:SetExpanded(not folded, true)
        page.groups[title] = category
    end
end

function Menu.BuildPage(page)
    local panel = page.panel
    if not IsValid(panel) then return end

    for title, category in pairs(page.groups) do
        if IsValid(category) then page.folded[title] = not category:GetExpanded() end
    end

    page.widgets, page.shown, page.groups = {}, {}, {}

    panel:Clear()

    if not IsAdmin() then
        AddNote(panel, "#reforger_base.only_admins_can_see_these_settings")
        AddButton(panel, "#reforger_base.refresh", function() Menu.OpenPage(page.id, panel) end)
        return
    end

    if Menu.State ~= "ready" then
        if Menu.State == "timeout" then
            AddNote(panel, "#reforger_base.no_answer_from_the_server_try_again")
            AddButton(panel, "#reforger_base.refresh", Menu.Refresh)
        else
            AddNote(panel, "#reforger_base.loading")
        end

        return
    end

    local names = Menu.PageNames(page)

    if #names == 0 then
        AddNote(panel, "#reforger_base.no_settings_found_this_addon_is_not_on_t")
        AddButton(panel, "#reforger_base.refresh", Menu.Refresh)
        return
    end

    if not IsSuper() then
        AddNote(panel, "#reforger_base.you_can_see_the_values_only_superadmins")
    end

    AddButton(panel, "#reforger_base.refresh", Menu.Refresh)

    if page.build then
        local ok, err = pcall(page.build, panel, MakeHelper(page, panel))

        if not ok then
            Log("page " .. page.id .. ": " .. tostring(err))
            AddNote(panel, "#reforger_base.this_page_has_an_error_see_the_console")
        end
    end

    AddAutomaticList(page, panel, names)

    if IsSuper() then
        AddButton(panel, "#reforger_base.reset_this_page", function()
            Derma_Query("#reforger_base.set_every_setting_of_this_page_back_to_i", string.format(language.GetPhrase("reforger_base.reset"), page.title),
                "#reforger_base.reset_2", function() ResetPage(page) end,
                "#reforger_base.cancel", function() end)
        end)
    end
end

local function SafeBuild(page)
    local ok, err = pcall(Menu.BuildPage, page)
    if not ok then Log("page " .. tostring(page.id) .. ": " .. tostring(err)) end
end

function Menu.RebuildAll()
    for _, page in pairs(Menu.Pages) do
        if IsValid(page.panel) then SafeBuild(page) end
    end

    if Menu.RefreshWindow then Menu.RefreshWindow(true) end
    if Menu.RefreshQuick then Menu.RefreshQuick() end
end

-- Called when a page is opened for the first time
function Menu.OpenPage(id, panel)
    local page = Menu.Pages[id]
    if not page then return end

    page.panel = panel

    if Menu.State == "idle" or Menu.State == "timeout" then Menu.Request() end

    SafeBuild(page)
end

-- Spawn menu ----------------------------------------------------------------

hook.Add("AddToolMenuTabs", "Reforger.Menu", function()
    spawnmenu.AddToolTab(TAB, "Reforger", "icon16/wrench.png")
end)

hook.Add("AddToolMenuCategories", "Reforger.Menu", function()
    spawnmenu.AddToolCategory(TAB, CATEGORY, "Settings")
end)

hook.Add("PopulateToolMenu", "Reforger.Menu", function()
    spawnmenu.AddToolMenuOption(TAB, CATEGORY, "Reforger.Window", "Open settings", "", "", function(panel)
        panel:Help("#reforger_base.all_settings_are_in_one_window_console_r")
        AddButton(panel, "#reforger_base.open_settings", function() Menu.OpenWindow() end)

        for _, page in ipairs(Menu.SortedPages()) do
            AddButton(panel, page.title, function() Menu.OpenWindow(page.id) end)
        end
    end)
end)
