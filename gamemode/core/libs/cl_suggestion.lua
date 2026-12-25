
--[[--
Suggestions for command arguments that show up in the chatbox while typing.

Arguments of the type `player`, `character` and `bool` have suggestions by default. Anything else can be specified with the
`suggestions` field of the command structure, see `ix.command.suggestionTypes` for the types that are available:
	ix.command.Add("CharGiveCar", {
		arguments = {
			ix.type.character,
			ix.type.string,
			ix.type.string
		},
		suggestions = {
			-- the first argument already has suggestions because of its type
			[2] = "item",
			[3] = function(command, client, arguments)
				return {
					{text = "Red", description = "The fast one."},
					{text = "Dark blue", value = "blue"}
				}
			end
		},
		OnRun = function(self, client, target, item, color)
		end
	})
`text` is what's displayed, `value` is what gets typed into the chatbox (same as `text` if it isn't specified).
]]
-- @module ix.command

ix.command = ix.command or {}
ix.command.suggestionTypes = ix.command.suggestionTypes or {}

local types = ix.command.suggestionTypes

local typeDefaults = {
	[ix.type.player] = "player",
	[ix.type.character] = "character",
	[ix.type.bool] = "bool"
}

-- L() errors on names that have a % in them
local function Translate(name)
	return L2(name) or ix.lang.stored.english[name] or name
end

-- lowering is slow with utf-8, and this goes through every item name on each key press
local lowered = {}

local function Lower(text)
	local result = lowered[text]

	if (!result) then
		result = text:utf8lower()
		lowered[text] = result
	end

	return result
end

local function CanSeeName(command, client, target)
	if (target == client or command.adminOnly or command.superAdminOnly or client:IsAdmin()) then
		return true
	end

	-- returns a replacement name if we don't recognize them
	return !ix.config.Get("chatSuggestionRecognition", true) or hook.Run("GetCharacterName", target) == nil
end

local function GetPlayers(command, client, bNeedsCharacter)
	local result = {}

	for _, v in player.Iterator() do
		if ((bNeedsCharacter and !v:GetCharacter()) or !CanSeeName(command, client, v)) then
			continue
		end

		local name = v:Name()
		local value = name

		-- names can be part of someone else's name, in that case the command would pick the wrong player
		if ((name:find("\"", 1, true) or ix.util.FindPlayer(name) != v) and !v:IsBot()) then
			value = v:SteamID()
		end

		result[#result + 1] = {
			text = name,
			value = value,
			description = client:IsAdmin() and v:SteamName() != name and v:SteamName() or nil
		}
	end

	return result
end

-- factions and classes are looked up by the first one that has a matching ID or name
local function GetNamed(list, filter)
	local result = {}

	for _, v in ipairs(list) do
		if (filter and !filter(v)) then
			continue
		end

		local name = Translate(v.name)
		local value = name

		for _, v2 in ipairs(list) do
			if (ix.util.StringMatches(v2.uniqueID, name) or ix.util.StringMatches(Translate(v2.name), name)) then
				value = v2 == v and name or v.uniqueID
				break
			end
		end

		result[#result + 1] = {text = name, value = value, description = v.uniqueID}
	end

	return result
end

function types.player(command, client)
	return GetPlayers(command, client, false)
end

function types.character(command, client)
	return GetPlayers(command, client, true)
end

function types.bool()
	return {{text = "true"}, {text = "false"}}
end

function types.faction()
	return GetNamed(ix.faction.indices)
end

-- can be called with a filter from other suggestion functions to only list some of the classes
function types.class(command, client, arguments, filter)
	return GetNamed(ix.class.list, filter)
end

function types.item()
	local result = {}

	for k, v in pairs(ix.item.list) do
		result[#result + 1] = {text = Translate(v.name), value = k, description = k}
	end

	return result
end

function types.attribute()
	local result = {}

	for k, v in pairs(ix.attributes.list) do
		result[#result + 1] = {text = Translate(v.name), value = k, description = k}
	end

	return result
end

function types.flag()
	local result = {}

	for k, v in pairs(ix.flag.list) do
		result[#result + 1] = {text = k, description = v.description}
	end

	return result
end

-- Finds the argument that's being typed at the end of the text. This splits the same way as ix.command.ExtractArgs, but keeps
-- track of where the argument starts. Returns the index, the position it starts at, what's been typed of it, and the arguments
-- before it.
local function GetCurrentArgument(text, position, textIndex)
	local arguments = {}

	while (true) do
		local index = #arguments + 1
		local start = text:find("[^ ]", position)

		if (!start) then
			return index, #text + 1, "", arguments
		end

		-- text arguments take everything that's left
		if (index == textIndex) then
			return index, start, (text:sub(start):gsub("\"", "")), arguments
		end

		local bQuoted = text:sub(start, start) == "\""
		local finish = text:find(bQuoted and "\"" or " ", start + 1, true)

		if (!finish or (bQuoted and finish == #text)) then
			return index, start, (text:sub(start):gsub("\"", "")), arguments
		end

		arguments[index] = bQuoted and text:sub(start + 1, finish - 1) or text:sub(start, finish - 1)
		position = finish + 1
	end
end

-- how well the suggestion fits, lower is better and nil doesn't fit at all
local function GetRank(entry, query)
	if (query == "") then
		return 1
	end

	local text, value = Lower(entry.text), Lower(entry.value)
	local position = text:find(query, 1, true)

	if (position == 1) then
		return 1
	elseif (text:find(" " .. query, 1, true)) then
		return 2
	elseif (position or value:find(query, 1, true)) then
		return 3
	elseif (entry.description and Lower(entry.description):find(query, 1, true)) then
		return 4
	end
end

--- Returns suggestions for the command argument that is being typed at the end of the given text.
-- @realm client
-- @string text Text in the chatbox, including the slash and command name
-- @number[opt=20] limit Maximum amount of suggestions
-- @treturn table Array of suggestions, best fitting first. Each has a `text`, an optional `description`, and a `result` which
-- is the full chatbox text with the suggestion filled in
function ix.command.GetSuggestions(text, limit)
	local _, position, name = text:find("^/([_%w]+) ")
	local command = name and ix.command.list[name:lower()]

	if (!command) then
		return {}
	end

	local client = LocalPlayer()

	if (command.OnCheckAccess and !command:OnCheckAccess(client)) then
		return {}
	end

	local argumentTypes = command.arguments or {}
	local textIndex = argumentTypes[#argumentTypes] and bit.band(argumentTypes[#argumentTypes], ix.type.text) > 0 and
		#argumentTypes
	local index, start, query, arguments = GetCurrentArgument(text, position + 1, textIndex)

	local argumentType = argumentTypes[index] and bit.band(argumentTypes[index], bit.bnot(ix.type.optional))
	local source = command.suggestions and command.suggestions[index] or
		(argumentType and typeDefaults[argumentType])

	if (isstring(source)) then
		source = types[source]
	end

	if (!source) then
		return {}
	end

	local result = {}
	query = Lower(query)

	for k, v in ipairs(source(command, client, arguments) or {}) do
		v.value = v.value or v.text
		v.rank = GetRank(v, query)
		v.index = k

		if (v.rank) then
			result[#result + 1] = v
		end
	end

	table.sort(result, function(a, b)
		if (a.rank != b.rank) then
			return a.rank < b.rank
		end

		local aText, bText = Lower(a.text), Lower(b.text)

		if (aText != bText) then
			return aText < bText
		end

		return a.index < b.index
	end)

	for i = #result, (limit or 20) + 1, -1 do
		result[i] = nil
	end

	local prefix = text:sub(1, start - 1)

	for _, v in ipairs(result) do
		local value = v.value:gsub("\"", "")

		if (index != textIndex and value:find(" ", 1, true)) then
			value = "\"" .. value .. "\""
		end

		v.result = prefix .. value
	end

	return result
end
