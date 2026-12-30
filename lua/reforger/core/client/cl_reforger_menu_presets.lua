--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Presets of the Reforger menu, client side
    - Ready ones come from addons: Reforger.Menu.AddPreset(page id, { title, help, values = { ["stupidbots.aim.error"] = 4 } })
      The other settings that ready presets of the page use go back to their defaults, the rest is not touched
    - Own ones are all changed settings of a page, saved in data/reforger/presets/<page>.json on the computer of the player,
      so they can be used on other servers too. The other settings of the page go back to their defaults
    - Values are sent to the server like any other change in the menu, see cl_reforger_menu.lua
]]

local Menu = Reforger.Menu

Menu.Presets = Menu.Presets or {} -- [page id] = list of { title, help, values }

local FOLDER = "reforger/presets"
local VERSION = 1
local PREFIX = "reforger."
local DEFAULT = "Default"
local MAX_TITLE = 40
local CHECK_INTERVAL = 0.5 -- seconds

local saved = {} -- [page id] = list of { title, values, isOwn }

local function GetPath(id)
    return FOLDER .. "/" .. string.gsub(string.lower(id), "[^%w_]", "_") .. ".json"
end

local function IsSame(first, second)
    local a, b = tonumber(first), tonumber(second)
    if a and b then return math.abs(a - b) < 1e-6 end

    return first == second
end

-- Presets are found by the English title, only the shown text is translated. Own ones are named by the player.
local function GetPhraseKey(page, preset)
    return "convar.preset." .. page.id .. "." .. string.gsub(string.lower(preset.title), "[^%w]+", "_")
end

local function TitleOf(page, preset)
    if preset.title == DEFAULT then return language.GetPhrase("reforger_base.preset_default") end
    return preset.isOwn and preset.title or Menu.Phrase(GetPhraseKey(page, preset), preset.title)
end

local function HelpOf(page, preset)
    if preset.title == DEFAULT then return language.GetPhrase("reforger_base.preset_default_help") end
    return preset.isOwn and preset.help or Menu.Phrase(GetPhraseKey(page, preset) .. ".help", preset.help)
end

local function FindPreset(list, title)
    for index, preset in ipairs(list) do
        if string.lower(preset.title) == string.lower(title) then return preset, index end
    end
end

function Menu.AddPreset(id, def)
    if not isstring(id) or not istable(def) or not isstring(def.title) or not istable(def.values) then return end

    local preset = { title = def.title, help = def.help or "", values = {} }
    for name, value in pairs(def.values) do preset.values[PREFIX .. name] = tostring(value) end

    Menu.Presets[id] = Menu.Presets[id] or {}

    local _, index = FindPreset(Menu.Presets[id], def.title) -- the file was loaded again
    Menu.Presets[id][index or #Menu.Presets[id] + 1] = preset
end

-- Own presets -----------------------------------------------------------------

local function Load(id)
    local data = util.JSONToTable(file.Read(GetPath(id), "DATA") or "")
    local list = {}

    for _, item in ipairs(istable(data) and data.version == VERSION and istable(data.presets) and data.presets or {}) do
        if istable(item) and isstring(item.title) and istable(item.values) then
            local values = {}
            for name, value in pairs(item.values) do
                if isstring(name) and isstring(value) then values[name] = value end
            end

            table.insert(list, { title = item.title, help = "", values = values, isOwn = true })
        end
    end

    return list
end

local function GetSaved(id)
    if not saved[id] then saved[id] = Load(id) end
    return saved[id]
end

local function Write(id)
    local data = { version = VERSION, presets = {} }
    for _, preset in ipairs(GetSaved(id)) do table.insert(data.presets, { title = preset.title, values = preset.values }) end

    file.CreateDir(FOLDER)
    file.Write(GetPath(id), util.TableToJSON(data, true))
end

-- Returns false when the name can not be used.
function Menu.SavePreset(page, title)
    title = string.sub(string.Trim(title), 1, MAX_TITLE)
    if title == "" or title == DEFAULT or FindPreset(Menu.Presets[page.id] or {}, title) then return false end

    local values = {}
    for _, name in ipairs(Menu.PageNames(page)) do
        local info = Menu.Values[name]
        if not IsSame(info.value, info.default) then values[name] = info.value end
    end

    local list = GetSaved(page.id)
    local _, index = FindPreset(list, title)
    list[index or #list + 1] = { title = title, help = "", values = values, isOwn = true }

    Write(page.id)
    return true
end

function Menu.DeletePreset(page, title)
    local list = GetSaved(page.id)
    local _, index = FindPreset(list, title)
    if not index then return end

    table.remove(list, index)
    Write(page.id)
end

-- Both kinds ------------------------------------------------------------------

function Menu.GetPresets(page)
    local list = { { title = DEFAULT, help = "", values = {}, isOwn = true } }

    table.Add(list, Menu.Presets[page.id] or {})
    table.Add(list, GetSaved(page.id))

    return list
end

-- Returns { [name] = value } of everything the preset decides.
local function GetWanted(page, preset)
    local wanted = {}

    if preset.isOwn then
        for _, name in ipairs(Menu.PageNames(page)) do wanted[name] = Menu.Values[name].default end
    else
        for _, other in ipairs(Menu.Presets[page.id]) do
            for name in pairs(other.values) do
                local info = Menu.Values[name]
                if info then wanted[name] = info.default end
            end
        end
    end

    -- A setting of another version of the addon is skipped.
    for name, value in pairs(preset.values) do
        if wanted[name] ~= nil then wanted[name] = value end
    end

    return wanted
end

-- Returns how many settings were changed.
function Menu.ApplyPreset(page, preset)
    local count = 0

    for name, value in pairs(GetWanted(page, preset)) do
        if not IsSame(Menu.Values[name].value, value) then
            Menu.Change(name, value)
            Menu.Apply(name, true)
            count = count + 1
        end
    end

    return count
end

-- The preset whose values are all set now, own ones are more exact and win.
function Menu.GetActivePreset(page)
    local list = Menu.GetPresets(page)

    for pass = 1, 2 do
        for _, preset in ipairs(list) do
            if (preset.isOwn == true) == (pass == 1) then
                local isActive = true

                for name, value in pairs(GetWanted(page, preset)) do
                    if not IsSame(Menu.Values[name].value, value) then
                        isActive = false
                        break
                    end
                end

                if isActive then return preset end
            end
        end
    end
end

-- Widgets ---------------------------------------------------------------------

local function AddButton(form, text, onClick)
    local button = vgui.Create("DButton", form)
    button:SetText(text)
    button.DoClick = onClick
    form:AddItem(button)

    return button
end

local function AskName(page)
    Derma_StringRequest("#reforger_base.save_settings", "#reforger_base.name_of_the_preset_the_same_name_replace", page.chosenPreset or "", function(title)
        if not Menu.SavePreset(page, title) then
            Derma_Message("#reforger_base.this_name_is_empty_or_belongs_to_a_ready", "#reforger_base.save_settings", "OK")
            return
        end

        page.chosenPreset = string.sub(string.Trim(title), 1, MAX_TITLE)
        Menu.RefreshWindow()
    end)
end

local function AskDelete(page, preset)
    Derma_Query(string.format(language.GetPhrase("reforger_base.delete_the_preset_s_the_settings_stay_as"), preset.title), "#reforger_base.delete_preset",
        "#reforger_base.delete", function()
            Menu.DeletePreset(page, preset.title)
            page.chosenPreset = nil
            Menu.RefreshWindow()
        end,
        "#reforger_base.cancel", function() end)
end

function Menu.BuildPresets(page, panel)
    local form = vgui.Create("DForm", panel)
    form:SetLabel("#reforger_base.presets")
    form:Dock(TOP)
    form:DockMargin(12, 10, 12, 0)

    local list = Menu.GetPresets(page)
    local active = Menu.GetActivePreset(page)
    local chosen = page.chosenPreset and FindPreset(list, page.chosenPreset) or active or list[1]

    local status = form:Help("")
    local nextCheck = 0

    status.Think = function()
        if SysTime() < nextCheck then return end
        nextCheck = SysTime() + CHECK_INTERVAL

        local now = Menu.GetActivePreset(page)
        local text = string.format(language.GetPhrase("reforger_base.preset_now"), now and TitleOf(page, now) or language.GetPhrase("reforger_base.preset_not_saved"))
        if status:GetText() ~= text then status:SetText(text) end
    end

    local box = vgui.Create("DComboBox", form)
    box:SetSortItems(false)
    form:AddItem(box)

    local help = form:ControlHelp(HelpOf(page, chosen))
    local deleteButton

    for _, preset in ipairs(list) do
        local isSaved = preset.isOwn and preset.title ~= DEFAULT
        box:AddChoice(isSaved and string.format(language.GetPhrase("reforger_base.own"), preset.title) or TitleOf(page, preset), preset, preset == chosen)
    end

    local function Choose(preset)
        chosen, page.chosenPreset = preset, preset.title
        help:SetText(HelpOf(page, preset))
        deleteButton:SetEnabled(preset.isOwn == true and preset.title ~= DEFAULT)
    end

    box.OnSelect = function(_, _, _, preset) Choose(preset) end

    AddButton(form, "#reforger_base.apply", function()
        Menu.ApplyPreset(page, chosen)
        nextCheck = 0
    end)

    AddButton(form, "#reforger_base.save_current_settings_as", function() AskName(page) end)
    deleteButton = AddButton(form, "#reforger_base.delete_own_preset", function() AskDelete(page, chosen) end)
    deleteButton:SetEnabled(chosen.isOwn == true and chosen.title ~= DEFAULT)

    if Menu.Style then
        Menu.Style.Card(form)
        Menu.Style.Restyle(form)
    end
end
