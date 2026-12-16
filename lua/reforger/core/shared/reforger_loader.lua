--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Reforger AutoLoader
    - Recursively loads Lua files by realm (server, client, shared)
    - Handles priority and blacklist rules

    Features:
        * Blacklist:
            - Prevents specific files from being loaded
            - Example: loader itself, init file

        * PriorityList:
            - Ensures critical files (constants, network, logger, convars) are loaded first
            - Uses explicit paths for guaranteed ordering

        * PriorityKeywords:
            - Files containing keywords like "util", "base", "logger" are prioritized before others

        * AddLuaFile(path, realm):
            - Includes or AddCSLuaFile depending on realm and environment
            - Prints log for each operation

        * DetectRealm(basePath, filePath):
            - Determines if file belongs to "server", "client", or "shared" by folder structure

        * RecursiveLoad(basePath, root):
            - Finds all Lua files in a directory
            - Splits into priorityFiles and normalFiles
            - Recursively processes subdirectories

        * Return Function(basePath):
            - Executes priorityList first (if not blacklisted)
            - Runs RecursiveLoad to handle the rest
            - Ensures visited paths are not duplicated

    Notes:
        - Blacklist takes absolute priority
        - Missing realm detection results in warnings, not errors
        - Prints every action with developer 1
]]

local blacklist = {
	["reforger/core/shared/reforger_loader.lua"] = true,
	["autorun/reforger_init.lua"] = true -- impossible but okay
}

local priorityList = {
	--- Shared
	"reforger/core/shared/reforger_constants.lua",
	"reforger/core/shared/reforger_network.lua",
	"reforger/core/shared/reforger_logger.lua",
	"reforger/core/shared/reforger_convars.lua",
}

local priorityKeywords = {
	"util", "base", "log", "logger", "utils"
}

local function StringHasKeyword(path, keywords)
	for _, keyword in ipairs(keywords) do
		if string.find(path, keyword, 1, true) then
			return true
		end
	end
	return false
end

-- One line per file is useful only for developers.
local function Report(text)
	if GetConVar("developer"):GetInt() > 0 then print(text) end
end

local function AddLuaFile(path, realm)
	if realm == "server" then
		if SERVER then
			include(path)
			Report("Reforger [Server] Included: " .. path)
		end
	elseif realm == "client" then
		if SERVER then
			AddCSLuaFile(path)
			Report("Reforger [Client] AddCS: " .. path)
		elseif CLIENT then
			include(path)
			Report("Reforger [Client] Included: " .. path)
		end
	elseif realm == "shared" then
		if SERVER then
			AddCSLuaFile(path)
			include(path)
			Report("Reforger [Shared] AddCS + Include: " .. path)
		elseif CLIENT then
			include(path)
			Report("Reforger [Shared] Included: " .. path)
		end
	end
end

local function DetectRealm(basePath, filePath)
	local relative = string.Replace(filePath, basePath .. "/", "")
	local parts = string.Explode("/", relative)

	for _, part in ipairs(parts) do
		if part == "server" or part == "client" or part == "shared" then
			return part
		end
	end

	return nil
end

local function RecursiveLoad(basePath, root)
	root = root or basePath

	local files, dirs = file.Find(basePath .. "/*", "LUA")

	local priorityFiles = {}
	local normalFiles = {}

	for _, fileName in ipairs(files) do
		if not fileName:EndsWith(".lua") then continue end

		local fullPath = basePath .. "/" .. fileName
		if blacklist[fullPath] then
			Report("[SKIP] Blacklisted: " .. fullPath)
			continue
		end

		if StringHasKeyword(fullPath, priorityKeywords) then
			table.insert(priorityFiles, fullPath)
		else
			table.insert(normalFiles, fullPath)
		end
	end

	for _, fullPath in ipairs(priorityFiles) do
		local realm = DetectRealm(root, fullPath)
		if realm then
			AddLuaFile(fullPath, realm)
		else
			print("Reforger [WARN] Cannot find realm (priority): " .. fullPath)
		end
	end

	for _, fullPath in ipairs(normalFiles) do
		local realm = DetectRealm(root, fullPath)
		if realm then
			AddLuaFile(fullPath, realm)
		else
			print("Reforger [WARN] Cannot find realm: " .. fullPath)
		end
	end

	for _, dir in ipairs(dirs) do
		RecursiveLoad(basePath .. "/" .. dir, root)
	end
end

return function(basePath)
	local visited = {}

	for _, path in ipairs(priorityList) do
		if blacklist[path] then -- :D
			print("[SKIP] Blacklisted (priority): " .. path)
			continue
		end

		local realm = DetectRealm(basePath, path)
		if realm then
			AddLuaFile(path, realm)
			visited[path] = true
		else
			print("Reforger [WARN] Cannot find realm for priority file: " .. path)
		end
	end

	RecursiveLoad(basePath)
end
