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

-- The reason in an error, without Lua's stack.
function M.reason(why)
    return (tostring(why):gsub("%s*stack traceback:.*$", ""))
end

local function ask(folder, arguments, variables)
    local shell = { "mise" }
    for index = 1, #arguments - 1 do
        table.insert(shell, arguments[index])
    end
    local ok, answer = pcall(cmd.exec, arguments[#arguments], { shell = shell, cwd = folder, env = variables })
    if not ok then
        error("cannot ask mise, which has to be on PATH, about " .. folder .. ": " .. M.reason(answer), 0)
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

-- A table's address differs in every process, so none writes another's file.
function M.write(path, text, finish)
    local partial = path .. "." .. (tostring({}):match("(%x+)$") or "") .. ".new"
    local ok, why = pcall(function()
        local handle = assert(io.open(partial, "wb"))
        assert(handle:write(text))
        assert(handle:close())
        if finish then
            finish(partial)
        end
        file.move(partial, path)
    end)
    if not ok then
        os.remove(partial)
        error("cannot write " .. path .. ": " .. M.reason(why), 0)
    end
end

local function digest(path)
    local ok, sum = pcall(checksum.digest, path)
    return ok and sum or "gone"
end

local function is_unchanged(record)
    for path, was in pairs(record.files) do
        if digest(path) ~= was then
            return false
        end
    end
    return next(record.files) ~= nil
end

local function look(root, keys)
    local seen = { files = {}, named = {}, tasks = {}, bare = {} }
    for _, config in ipairs(json.decode(ask(root, { "config", "ls", "--json" }))) do
        seen.files[config.path] = digest(config.path)
    end
    local tool = json.decode(ask(root, { "tool", "--json", TOOL }, UNLOCKED))
    local outer = tool.tool_options
    if outer.config_root == root then
        for _, listed in ipairs(json.decode(ask(root, { "ls", "--json", "--current", TOOL }))) do
            -- Of several versions, mise tells the options of the first alone.
            seen.is_partial = #tool.requested_versions > 1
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
            else
                table.insert(seen.tasks, plain(options, keys))
            end
            if type(options) == "table" and options.config_root == root then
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

-- What there is in the folder that mise itself runs in: that is ".", while PWD
-- may name another one or none, and a hook's commands start elsewhere.
local function look_here(keys)
    local ok, seen = pcall(look, ".", keys)
    return ok and seen or { tasks = {}, bare = {} }
end

-- While a task runs, mise asks about the outer entry a second time, filled up
-- with the task's options.
local function is_filled_up(asked, outer, tasks)
    for _, entry in ipairs(tasks) do
        if equal(asked, filled(outer, entry)) then
            return true
        end
    end
    return false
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
-- command line. It counts until a config file of the project changes. Where mise
-- does not tell all entries then, all that the project named so far counts on,
-- until its own next check.
local function renew(install, root, record, seen, is_own)
    local now = { config_root = root, files = seen.files, tasks = {}, given = {} }
    for _, named in ipairs(seen.named) do
        if named.place == install and named.is_outer then
            now.tools = named.entry
        elseif named.place == install then
            table.insert(now.tasks, named.entry)
        end
    end
    local is_same = record and not record.is_stale and (not next(record.files) or equal(record.files, now.files))
    now.is_stale = not is_same and not is_own and seen.is_partial or nil
    for _, entry in ipairs(now.is_stale and named_by(record) or is_same and record.given or {}) do
        if not find(now, entry) then
            table.insert(now.given, entry)
        end
    end
    return now
end

-- Returns the entry that mise asks about, and all that any project names. Of an
-- outer entry that a task fills up, the outer entry itself counts.
function M.entries(install, options, keys, lacks)
    local root = options.config_root
    if type(root) ~= "string" or not file.exists(root) then
        error("the " .. TOOL .. ' tool needs config_root = "{{config_root}}"', 0)
    end
    local asked, own = plain(options, keys), path_of(install, root)
    local before = read(own)
    local record = before
    local is_current = record and not record.is_stale and is_unchanged(record)
    local mine = is_current and find(record, asked)
    if not mine then
        local function may_be_outer()
            return record.tools and covers(asked, record.tools) and not lacks(asked)
        end
        if not is_current or not may_be_outer() then
            local seen = look(root, keys)
            refuse(seen.bare)
            record = renew(install, root, record, seen, true)
            mine = find(record, asked)
            if not mine and not may_be_outer() then
                local here = look_here(keys)
                refuse(here.bare)
                if not record.tools or not is_filled_up(asked, record.tools, here.tasks) then
                    mine = asked
                    -- A command that began before the config changed still asks
                    -- for what it named then, which is not to count any more.
                    if not (before and find({ tools = before.tools, tasks = before.tasks, given = {} }, asked)) then
                        table.insert(record.given, asked)
                    end
                end
            end
            if not file.exists(records_of(install)) then
                -- Until a first install ends, mise does not say which tasks are
                -- for it. A record without files is read anew by the next check.
                record.files = {}
                file.mkdir(records_of(install))
            end
            M.write(own, json.encode(record))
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
            local ok, seen = pcall(look, other.config_root, keys)
            if ok and #seen.bare > 0 then
                refuse(look_here(keys).bare)
            elseif ok then
                other = renew(install, other.config_root, other, seen)
                if #named_by(other) == 0 then
                    os.remove(path)
                else
                    M.write(path, json.encode(other))
                end
            end
        end
        for _, entry in ipairs(other and named_by(other) or {}) do
            table.insert(everyone, entry)
        end
    end
    return mine, everyone
end

return M
