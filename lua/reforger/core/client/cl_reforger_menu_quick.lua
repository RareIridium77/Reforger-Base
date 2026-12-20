--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Quick menu of Reforger: the icon "Reforger" in the context menu (C), like other addons have
    - The icon opens a small window with the main settings and buttons of every page
    - Pages fill it with def.quick of Menu.AddPage, a list of:
        { convar = "crew.enabled" }                    server setting after "reforger.", admins see it, superadmins change it
        { client = "cl_reforger.x" }                   own setting of the player, everyone sees it
        { text = "Kick all bots", command = "dev.x", arguments = { "1" } or a function that returns them }   admins only
    - "All settings" opens the big window
]]

local Menu = Reforger.Menu
local Tools = Menu.Tools

local WIDTH, HEADER, PADDING = 290, 30, 10
local ROW, BUTTON, GAP = 28, 26, 4
local MAX_HEIGHT = 0.8 -- of the screen height, more than that scrolls

Menu.QuickWidgets = Menu.QuickWidgets or {} -- [name] = list of functions that show the value again

local window

-- A text field in the context menu takes the keyboard for it (sandbox does that), and when the field goes away
-- with the window nobody gives it back: C stops closing the menu. So the window gives it back itself.
local function ReleaseKeyboard()
    if IsValid(g_ContextMenu) then g_ContextMenu:SetKeyboardInputEnabled(false) end
end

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

local function AddNote(parent, text)
    local C = Menu.Style.Colors

    local label = vgui.Create("DLabel", parent)
    label:Dock(TOP)
    label:DockMargin(0, GAP * 2, 0, 0)
    label:SetTall(20)
    label:SetText(text)
    Menu.Style.Label(label, C.dim, "Reforger.Menu.Small")

    return 20 + GAP * 2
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
    Menu.QuickWidgets = {}
    if not IsValid(window) then return end
    if IsValid(window.content) then window.content:Remove() end

    local blocks = {}

    for _, page in ipairs(Menu.SortedPages()) do
        local items = page.quick and GetItems(page) or {}
        if #items > 0 then table.insert(blocks, { page = page, items = items }) end
    end

    local content = vgui.Create("DScrollPanel", window)
    content:Dock(FILL)
    Menu.Style.ScrollBar(content)
    window.content = content

    local all = AddButton(content, "All settings", function()
        ReleaseKeyboard()
        Menu.OpenWindow()
    end, true)
    all:Dock(TOP)
    all:SetTall(BUTTON)

    local height = BUTTON

    for _, block in ipairs(blocks) do
        height = height + AddPageTitle(content, block.page.title)

        for _, item in ipairs(block.items) do
            if item.button then
                local button = AddButton(content, item.button.text or item.button.command, function() RunItem(item.button) end)
                button:Dock(TOP)
                button:DockMargin(0, GAP, 0, 0)
                button:SetTall(BUTTON)
                height = height + BUTTON + GAP
            else
                height = height + AddSetting(content, item)
            end
        end
    end

    if Tools.IsAdmin() and Menu.State ~= "ready" then
        height = height + AddNote(content, Menu.State == "timeout" and "No answer from the server" or "Loading...")
    elseif #blocks == 0 then
        height = height + AddNote(content, "Server settings are for admins only")
    end

    window:SetTall(math.min(HEADER + PADDING * 2 + height, ScrH() * MAX_HEIGHT))
end

local function BuildSafely()
    local isFine, message = pcall(Build)
    if not isFine then ErrorNoHalt("[Reforger] Quick menu: " .. tostring(message) .. "\n") end
end

-- Values came from the server: the open quick menu is built again.
function Menu.RefreshQuick()
    if IsValid(window) then BuildSafely() end
end

-- The context menu makes the window, here it gets the look of Reforger and the content.
local function InitWindow(_, frame)
    local C = Menu.Style.Colors

    window = frame
    frame:SetTitle("")
    frame:ShowCloseButton(false)
    frame.btnMaxim:SetVisible(false)
    frame.btnMinim:SetVisible(false)
    frame:DockPadding(PADDING, HEADER + PADDING, PADDING, PADDING)
    frame.Paint = function(_, width, height)
        draw.RoundedBox(6, 0, 0, width, height, C.back)
        draw.RoundedBoxEx(6, 0, 0, width, HEADER, C.side, true, true, false, false)
        surface.SetDrawColor(C.accent)
        surface.DrawRect(0, HEADER - 2, width, 2)
        draw.SimpleText("REFORGER", "Reforger.Menu.Title", PADDING, HEADER / 2 - 1, C.accent, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end

    local close = vgui.Create("DButton", frame)
    close:SetText("×")
    close:SetFont("Reforger.Menu.Header")
    close:SetTextColor(C.text)
    close.DoClick = function() frame:Close() end
    close.Paint = function(self, width, height)
        if self:IsHovered() then draw.RoundedBoxEx(6, 0, 0, width, height - 2, C.hover, false, true, false, false) end
    end

    frame.OnRemove = ReleaseKeyboard

    local layout = frame.PerformLayout
    frame.PerformLayout = function(self, width, height)
        layout(self, width, height)
        close:SetPos(width - HEADER - 4, 0)
        close:SetSize(HEADER + 4, HEADER)
    end

    if Menu.State ~= "ready" then Menu.Request() end
    BuildSafely()
    frame:Center()
end

list.Set("DesktopWindows", "ReforgerQuick", {
    title = "Reforger",
    icon = "icon64/tool.png",
    width = WIDTH,
    height = 200,
    onewindow = true,
    init = InitWindow,
})
