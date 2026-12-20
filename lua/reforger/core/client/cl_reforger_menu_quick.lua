--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Quick menu of Reforger: a panel on the right side of the screen while C (the context menu) is held
    - Pages fill it with def.quick of Menu.AddPage, a list of:
        { convar = "crew.enabled" }                    server setting after "reforger.", admins see it, superadmins change it
        { client = "cl_reforger.x" }                   own setting of the player, everyone sees it
        { text = "Kick all bots", command = "dev.x", arguments = { "1" } or a function that returns them }   admins only
    - "All settings" opens the window
    - cl_reforger.menu.quick 0 turns it off
]]

local Menu = Reforger.Menu
local Tools = Menu.Tools

local WIDTH, MARGIN, PADDING = 270, 20, 10
local ROW, BUTTON, TITLE, GAP = 28, 26, 30, 4
local TOP_PART = 0.12 -- of the screen height, where the panel starts

Menu.QuickWidgets = Menu.QuickWidgets or {} -- [name] = list of functions that show the value again

local enabledCvar = Reforger.CreateConvar("menu.quick", "1", "Quick menu of Reforger while C is held. 1/0", 0, 1)
local panel

local function GetItems(page)
    local items = {}

    for _, item in ipairs(page.quick) do
        if item.convar then
            local name = "reforger." .. item.convar
            if Tools.IsAdmin() and Menu.Values[name] then table.insert(items, { name = name, info = Menu.Values[name] }) end
        elseif item.client then
            local convar = GetConVar(item.client)

            if convar then
                local info = { name = item.client, value = convar:GetString(), default = convar:GetDefault(), help = convar:GetHelpText() or "",
                    min = convar:GetMin(), max = convar:GetMax() }
                table.insert(items, { name = item.client, info = info, isClient = true })
            end
        elseif item.command and Tools.IsAdmin() then
            table.insert(items, { button = item })
        end
    end

    return items
end

local function RunItem(item)
    local arguments = item.arguments or {}
    if isfunction(arguments) then arguments = { arguments() } end

    RunConsoleCommand(item.command, unpack(arguments))
end

local function Change(item, value)
    if item.isClient then
        item.info.value = value
        RunConsoleCommand(item.name, value)
        return
    end

    Menu.Change(item.name, value)
end

local function CanChange(item)
    return item.isClient or Tools.IsSuper()
end

-- Returns the height it took.
local function AddSetting(parent, item)
    local C = Menu.Style.Colors
    local info = item.info
    local kind = Tools.WidgetKind(info)
    local isWide = kind ~= "check" and CanChange(item) -- numbers get a line of their own under the label

    local row = vgui.Create("DPanel", parent)
    row:Dock(TOP)
    row:SetTall(isWide and ROW * 2 or ROW)
    row:SetPaintBackground(false)

    local label = vgui.Create("DLabel", row)
    Menu.Style.Label(label)
    label:SetText(Menu.GetLabel(info))
    label:SetMouseInputEnabled(true)
    label:SetTooltip(info.help .. "\n" .. item.name .. Tools.LimitText(info) .. "\nDefault: " .. Tools.ShortValue(info.default))

    local isQuiet, control, show = false

    if CanChange(item) then
        control, show = Menu.Controls[kind](row, info, function(value)
            if not isQuiet then Change(item, value) end
        end)
    else
        control = vgui.Create("DLabel", row)
        Menu.Style.Label(control, C.dim)
        control:SetContentAlignment(6)
        show = function() control:SetText(Tools.ShortValue(info.value)) end
    end

    row.PerformLayout = function(_, width)
        if isWide then
            label:SetPos(0, 0)
            label:SetSize(width, ROW)
            control:SetPos(0, ROW)
            control:SetSize(width, ROW)
            return
        end

        local controlWidth = kind == "check" and 40 or width * 0.4
        label:SetPos(0, 0)
        label:SetSize(width - controlWidth - 4, ROW)
        control:SetPos(width - controlWidth, 0)
        control:SetSize(controlWidth, ROW)
    end

    local function Update()
        if not IsValid(row) then return end

        isQuiet = true
        show()
        isQuiet = false
    end

    Menu.QuickWidgets[item.name] = Menu.QuickWidgets[item.name] or {}
    table.insert(Menu.QuickWidgets[item.name], Update)
    Update()

    return row:GetTall()
end

local function AddButton(parent, text, onClick, isAccent)
    local button = vgui.Create("DButton", parent)
    button:SetText(text)
    button.DoClick = onClick
    Menu.Style.Button(button, isAccent)

    return button
end

local function AddTitle(parent)
    local C = Menu.Style.Colors

    local title = vgui.Create("DPanel", parent)
    title:Dock(TOP)
    title:SetTall(TITLE)
    title.Paint = function(_, _, height)
        draw.SimpleText("REFORGER", "Reforger.Menu.Title", 0, height / 2, C.accent, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end

    local all = AddButton(title, "All settings", function() Menu.OpenWindow() end, true)
    all:Dock(RIGHT)
    all:DockMargin(0, 2, 0, 2)
    all:SetWide(100)

    return TITLE
end

local function AddPageTitle(parent, text)
    local C = Menu.Style.Colors

    local label = vgui.Create("DLabel", parent)
    label:Dock(TOP)
    label:DockMargin(0, GAP * 2, 0, 0)
    label:SetTall(20)
    label:SetText(string.upper(text))
    Menu.Style.Label(label, C.dim, "Reforger.Menu.Small")

    return 20 + GAP * 2
end

local function Build()
    if IsValid(panel) then panel:Remove() end
    Menu.QuickWidgets = {}

    if not enabledCvar:GetBool() or not IsValid(g_ContextMenu) then return end

    local blocks = {}

    for _, page in ipairs(Menu.SortedPages()) do
        local items = page.quick and GetItems(page) or {}
        if #items > 0 then table.insert(blocks, { page = page, items = items }) end
    end

    local isLoading = Tools.IsAdmin() and Menu.State ~= "ready"
    if #blocks == 0 and not Tools.IsAdmin() then return end

    local C = Menu.Style.Colors

    panel = vgui.Create("DPanel", g_ContextMenu)
    panel:SetWide(WIDTH)
    panel:DockPadding(PADDING, PADDING, PADDING, PADDING)
    panel.Paint = function(_, width, height)
        draw.RoundedBox(6, 0, 0, width, height, C.back)
        surface.SetDrawColor(C.accent)
        surface.DrawRect(6, 0, width - 12, 2)
    end

    local height = PADDING * 2 + AddTitle(panel)

    for _, block in ipairs(blocks) do
        height = height + AddPageTitle(panel, block.page.title)

        for _, item in ipairs(block.items) do
            if item.button then
                local button = AddButton(panel, item.button.text or item.button.command, function() RunItem(item.button) end)
                button:Dock(TOP)
                button:DockMargin(0, GAP, 0, 0)
                button:SetTall(BUTTON)
                height = height + BUTTON + GAP
            else
                height = height + AddSetting(panel, item)
            end
        end
    end

    if isLoading then height = height + AddPageTitle(panel, Menu.State == "timeout" and "No answer from the server" or "Loading...") end

    panel:SetTall(height)
    panel:SetPos(ScrW() - WIDTH - MARGIN, math.max(MARGIN, math.min(ScrH() * TOP_PART, ScrH() - height - MARGIN)))
end

-- Values came from the server: the open quick menu is built again.
function Menu.RefreshQuick()
    if not IsValid(panel) or not IsValid(g_ContextMenu) or not g_ContextMenu:IsVisible() then return end
    Build()
end

hook.Add("OnContextMenuOpen", "Reforger.Menu.Quick", function()
    if Menu.State ~= "ready" then Menu.Request() end

    local isFine, message = pcall(Build)
    if not isFine then ErrorNoHalt("[Reforger] Quick menu: " .. tostring(message) .. "\n") end
end)

hook.Add("OnContextMenuClose", "Reforger.Menu.Quick", function()
    if IsValid(panel) then panel:Remove() end
    Menu.QuickWidgets = {}
end)
