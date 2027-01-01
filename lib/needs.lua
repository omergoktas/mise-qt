-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

local checksum = require("checksum")
local cmd = require("cmd")
local file = require("file")
local json = require("json")

local M = {}

local TOOL = RUNTIME.pluginDirPath:match("([^/\\]+)[/\\]*$")

-- mise takes a locked tool's options from the lock file, which has not all of
-- them. Without the file, it would look for versions on the servers.
local UNLOCKED = { MISE_LOCKED = "0", MISE_LOCKFILE = "0", MISE_OFFLINE = "1" }

local function ask(folder, arguments, variables)
    local shell = { "mise", "-C", folder }
    for index = 1, #arguments - 1 do
        table.insert(shell, arguments[index])
    end
    local ok, answer = pcall(cmd.exec, arguments[#arguments], { shell = shell, env = variables })
    if not ok then
        local why = tostring(answer):gsub("%s*stack traceback:.*$", "")
        error("cannot ask mise, which has to be on PATH, about " .. folder .. ": " .. why, 0)
    end
    return answer
end

function M.names(value)
    local result, seen = {}, {}
    for _, text in ipairs(type(value) == "table" and value or { value }) do
        for name in tostring(text):gmatch("[^%s,]+") do
            if not seen[name] then
                seen[name] = true
                table.insert(result, name)
            end
        end
    end
    return result
end

-- mise hands a boolean over as text, and lists it as a boolean.
local function plain(options, keys)
    local entry = {}
    for _, key in ipairs(keys) do
        local names = options[key] == true and { "true" } or M.names(options[key])
        if #names > 0 and names[1] ~= "false" then
            entry[key] = table.concat(names, " ")
        end
    end
    return entry
end

local function filled(options, outer)
    local result = {}
    for _, source in ipairs({ outer, options }) do
        for key, value in pairs(source) do
            result[key] = value
        end
    end
    return result
end

local function covers(entry, other)
    for key, value in pairs(other) do
        if entry[key] ~= value then
            return false
        end
    end
    return true
end

local function equal(one, other)
    return covers(one, other) and covers(other, one)
end

local function records_of(install)
    return file.join_path(install, ".needs")
end

local function path_of(install, root)
    local hash = 0
    for index = 1, #root do
        hash = (hash * 65599 + root:byte(index)) % 4294967296
    end
    return file.join_path(records_of(install), string.format("%08x.json", hash))
end

local function read(path)
    local ok, record = pcall(function()
        return json.decode(file.read(path))
    end)
    local is_whole = ok and type(record) == "table" and type(record.config_root) == "string"
    for _, key in ipairs({ "files", "tasks", "given" }) do
        is_whole = is_whole and type(record[key]) == "table"
    end
    return is_whole and record or nil
end

function M.write(path, value)
    local partial = path .. "." .. (tostring({}):match("(%x+)$") or "") .. ".new"
    local handle = assert(io.open(partial, "wb"))
    handle:write(json.encode(value))
    handle:close()
    file.move(partial, path)
end

local function digest(path)
    return file.exists(path) and checksum.digest(path) or "gone"
end

local function is_unchanged(record)
    for path, was in pairs(record.files) do
        if digest(path) ~= was then
            return false
        end
    end
    return true
end

local function look(root, keys)
    local seen = { files = {}, named = {}, bare = {} }
    for _, config in ipairs(json.decode(ask(root, { "config", "ls", "--json" }))) do
        seen.files[config.path] = digest(config.path)
    end
    local tool = json.decode(ask(root, { "tool", "--json", TOOL }, UNLOCKED))
    local outer = tool.tool_options
    if outer.config_root == root then
        for _, listed in ipairs(json.decode(ask(root, { "ls", "--json", "--current", TOOL }))) do
            -- Of several versions, mise tells the options of the first alone.
            if listed.requested_version == tool.requested_versions[1] then
                table.insert(seen.named, { place = listed.install_path, entry = plain(outer, keys), is_outer = true })
            end
        end
    end
    local places = {}
    for _, task in ipairs(json.decode(ask(root, { "tasks", "ls", "--json", "--hidden" }))) do
        local value = type(task.tools) == "table" and task.tools[TOOL] or nil
        for _, options in ipairs(type(value) == "table" and value[1] and value or { value }) do
            if type(options) ~= "table" or type(options.config_root) ~= "string" then
                table.insert(seen.bare, task.name)
            elseif options.config_root == root then
                local version = tostring(options.version)
                if places[version] == nil then
                    local ok, place = pcall(ask, root, { "where", TOOL .. "@" .. version })
                    places[version] = ok and place:match("^%s*(.-)%s*$")
                end
                table.insert(seen.named, { place = places[version], entry = plain(filled(options, outer), keys) })
                if type(task.source) == "string" then
                    seen.files[task.source] = digest(task.source)
                end
            end
        end
    end
    return seen
end

-- A task without a config_root gets that of the outer entry from mise.
local function refuse(bare)
    if #bare > 0 then
        local tasks = table.concat(bare, ", ")
        error("no config_root on the " .. TOOL .. " entry of the task " .. tasks .. '; add config_root = "{{config_root}}"', 0)
    end
end

local function named_by(record)
    local result = { record.tools }
    for _, entries in ipairs({ record.tasks, record.given }) do
        for _, entry in ipairs(entries) do
            table.insert(result, entry)
        end
    end
    return result
end

local function find(record, asked)
    for _, entry in ipairs(named_by(record)) do
        if equal(entry, asked) then
            return entry
        end
    end
end

-- given holds what mise asked for and lists nowhere, such as an entry on the
-- command line. It counts until a config file of the project changes.
local function renew(install, root, record, keys)
    local seen = look(root, keys)
    refuse(seen.bare)
    local now = { config_root = root, files = seen.files, tasks = {}, given = {} }
    for _, named in ipairs(seen.named) do
        if named.place == install and named.is_outer then
            now.tools = named.entry
        elseif named.place == install then
            table.insert(now.tasks, named.entry)
        end
    end
    for _, entry in ipairs(record and equal(record.files, now.files) and record.given or {}) do
        if not find(now, entry) then
            table.insert(now.given, entry)
        end
    end
    return now
end

local function is_within(folder, root)
    folder, root = folder:gsub("\\", "/"), root:gsub("\\", "/")
    return folder == root or folder:sub(1, #root + 1) == root .. "/"
end

-- While a task runs, mise asks about the outer entry a second time, filled up
-- with the task's options. The outer entry itself counts then.
function M.entries(install, options, keys, lacks)
    local root = options.config_root
    if type(root) ~= "string" or not file.exists(root) then
        error("the " .. TOOL .. ' tool needs config_root = "{{config_root}}"', 0)
    end
    local here = os.getenv("PWD") or ""
    local asked, own = plain(options, keys), path_of(install, root)
    local before = read(own)
    local record = before
    local is_current = record and is_unchanged(record)
    local mine = is_current and find(record, asked)
    if not mine then
        local function is_filled_up()
            return record.tools and covers(asked, record.tools)
        end
        if not is_current or not is_filled_up() or lacks(asked) then
            record = renew(install, root, record, keys)
            mine = find(record, asked)
            if not mine and (not is_filled_up() or lacks(asked)) then
                local ok, seen = pcall(look, here, keys)
                refuse(ok and seen.bare or {})
            end
            if not mine and not is_filled_up() then
                mine = asked
                -- A command that began before the config changed still asks
                -- for what it named then, which is not to count any more.
                if not (before and find({ tools = before.tools, tasks = before.tasks, given = {} }, asked)) then
                    table.insert(record.given, asked)
                end
            end
            file.mkdir(records_of(install))
            M.write(own, record)
        end
        mine = mine or record.tools
    end

    local everyone = named_by(record)
    table.insert(everyone, mine)
    for _, path in ipairs(file.list(records_of(install))) do
        local other = path:match("%.json$") and path ~= own and read(path)
        if other and not file.exists(other.config_root) then
            os.remove(path)
            other = nil
        elseif other and not is_unchanged(other) then
            local ok, now = pcall(renew, install, other.config_root, other, keys)
            if ok and #named_by(now) == 0 then
                os.remove(path)
                other = nil
            elseif ok then
                M.write(path, now)
                other = now
            elseif is_within(here, other.config_root) then
                error(now, 0)
            end
        end
        for _, entry in ipairs(other and named_by(other) or {}) do
            table.insert(everyone, entry)
        end
    end
    return mine, everyone
end

return M
