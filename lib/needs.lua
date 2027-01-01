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
local TELLING = { NEEDS_TOLD_BY = TOOL, MISE_OFFLINE = "1" }

-- The reason in an error, without Lua's stack.
function M.reason(why)
    return (tostring(why):gsub("%s*stack traceback:.*$", ""))
end

-- The folder that mise itself runs in. PWD may name another one or none, and a
-- hook's commands start elsewhere.
local HERE = "."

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

local LISTS = { "files", "versions", "outers", "tasks", "given" }

-- An open record is read anew by the next check.
local function blank(root)
    local record = { config_root = root, is_open = true }
    for _, key in ipairs(LISTS) do
        record[key] = {}
    end
    return record
end

-- A record that names its project and lacks a list is as good as a blank one.
local function read(path)
    local ok, record = pcall(function()
        return json.decode(file.read(path))
    end)
    if not ok or type(record) ~= "table" or type(record.config_root) ~= "string" then
        return nil
    end
    for _, key in ipairs(LISTS) do
        if type(record[key]) ~= "table" then
            return blank(record.config_root)
        end
    end
    return record
end

-- A table's address differs in every process, so none writes another's file.
function M.write(path, text, finish)
    local partial = path .. "." .. (tostring({}):match("(%x+)$") or "") .. ".new"
    local ok, why = pcall(function()
        local handle = assert(io.open(partial, "wb"))
        local is_written, why_not = handle:write(text)
        local is_closed, why_open = handle:close()
        assert(is_written and is_closed, why_not or why_open)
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

local function is_current(record)
    for path, was in pairs(record.files) do
        if digest(path) ~= was then
            return false
        end
    end
    return not record.is_open
end

-- mise lists the options of one [tools] entry alone, but asks about each. So a
-- dry run puts all its questions to the plugin, which only tells them then.
function M.tells(install, options)
    if os.getenv("NEEDS_TOLD_BY") ~= TOOL then
        return false
    end
    io.stdout:write("needs " .. json.encode({ place = install, options = options }) .. "\n")
    return true
end

-- Returns the entries of the tasks that mise sees from a folder, with "--all" in
-- a whole monorepo, and the tasks whose entry has no config_root.
local function look_at_tasks(folder, scope)
    local seen = { named = {}, bare = {} }
    for _, task in ipairs(json.decode(ask(folder, { "tasks", "ls", "--json", "--hidden", scope }))) do
        local value = type(task.tools) == "table" and task.tools[TOOL] or nil
        for _, options in ipairs(type(value) == "table" and value[1] and value or { value }) do
            if type(options) == "table" and type(options.config_root) == "string" then
                table.insert(seen.named, { options = options, source = task.source })
            else
                table.insert(seen.bare, task.name)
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

-- Returns a function that tells whether a task's entry is for this install, and
-- asks mise once for each version.
local function sorter(install, folder)
    local places = {}
    return function(options)
        local version = tostring(options.version)
        if places[version] == nil then
            local ok, place = pcall(ask, folder, { "where", TOOL .. "@" .. version })
            places[version] = ok and place:match("^%s*(.-)%s*$")
        end
        return places[version] == install
    end
end

local function find(entries, asked)
    for _, entry in ipairs(entries) do
        if equal(entry, asked) then
            return entry
        end
    end
end

local function has(names, name)
    for _, one in ipairs(names) do
        if one == name then
            return true
        end
    end
    return false
end

local function add(entries, entry)
    if not find(entries, entry) then
        table.insert(entries, entry)
    end
end

-- Reads a project anew. outers and tasks hold what its config names, under
-- [tools] and for its tasks, and versions how [tools] writes the version. given
-- holds what mise asked for besides, for the command line or a config file that
-- is new, and counts until a known one changes.
local function renew(install, root, record, keys)
    local now = blank(root)
    now.is_open = nil
    for _, config in ipairs(json.decode(ask(root, { "config", "ls", "--json" }))) do
        now.files[config.path] = digest(config.path)
    end
    local tool = json.decode(ask(root, { "tool", "--json", TOOL }, UNLOCKED))
    local outer = tool.tool_options
    if outer.config_root == root then
        now.versions = tool.requested_versions
        for answer in ask(root, { "install", "--dry-run", TOOL }, TELLING):gmatch("needs ({[^\n]*})") do
            local told = json.decode(answer)
            if told.place == install then
                add(now.outers, plain(told.options, keys))
            end
        end
    end
    local seen, is_for_this = look_at_tasks(root), sorter(install, root)
    for _, task in ipairs(seen.named) do
        if task.options.config_root == root then
            if is_for_this(task.options) then
                add(now.tasks, plain(filled(task.options, outer), keys))
            end
            if type(task.source) == "string" then
                now.files[task.source] = digest(task.source)
            end
        end
    end
    if record and equal(record.files, now.files) then
        now.given = record.given
    end
    return now, seen.bare
end

-- Returns the records of all other projects, those whose files changed read
-- anew. One that cannot be read now keeps its former one.
local function others_of(install, own, keys, here)
    local others = {}
    for _, path in ipairs(file.list(records_of(install))) do
        local other = path:match("%.json$") and path ~= own and read(path)
        if other and not file.exists(other.config_root) then
            os.remove(path)
            other = nil
        elseif other and not is_current(other) then
            local ok, now, bare = pcall(renew, install, other.config_root, other, keys)
            if ok and #bare > 0 then
                refuse(here().bare)
            elseif ok and #now.outers + #now.tasks + #now.given == 0 then
                os.remove(path)
                other = nil
            elseif ok then
                other = now
                -- What is not written now, the next check reads anew.
                pcall(M.write, path, json.encode(other))
            end
        end
        if other then
            table.insert(others, other)
        end
    end
    return others
end

-- Returns the outer entry that a task's entry fills up to what mise asks.
local function find_filled(outers, asked, entry)
    for _, outer in ipairs(outers) do
        if equal(asked, filled(outer, entry)) then
            return outer
        end
    end
end

-- Returns the entry that counts for what mise asks, and all that any project
-- names. While a task runs, mise asks about the outer entry a second time,
-- filled up with the task's options. A task without a config_root asks the same,
-- and so may the command line, so only the tasks of the folder that mise runs in
-- tell them apart.
function M.entries(install, options, keys, work_of)
    local root = options.config_root
    if type(root) ~= "string" or not file.exists(root) then
        error("the " .. TOOL .. ' tool needs config_root = "{{config_root}}"', 0)
    end
    local seen_here
    local function here()
        if not seen_here then
            local ok, seen = pcall(look_at_tasks, HERE, "--all")
            seen_here = ok and seen or { named = {}, bare = {} }
        end
        return seen_here
    end

    local asked, own = plain(options, keys), path_of(install, root)
    local record = read(own)
    if not record or not is_current(record) then
        local now, bare = renew(install, root, record, keys)
        refuse(bare)
        record = now
        if not file.exists(records_of(install)) then
            -- Until a first install ends, mise does not say which entries are
            -- for it.
            record.is_open = true
            file.mkdir(records_of(install))
        end
        M.write(own, json.encode(record))
    end
    local others = others_of(install, own, keys, here)

    local mine = find(record.outers, asked) or find(record.tasks, asked) or find(record.given, asked)
    if not mine then
        refuse(here().bare)
        local is_second = false
        for _, task in ipairs(here().named) do
            local outer = find_filled(record.outers, asked, plain(task.options, keys))
            if outer then
                is_second = true
                -- mise stops with "conflicting options" where two entries that
                -- write the version alike both have work to do.
                if has(record.versions, tostring(task.options.version)) then
                    mine = outer
                end
                local place = path_of(install, task.options.config_root)
                if not file.exists(place) then
                    M.write(place, json.encode(blank(task.options.config_root)))
                end
            end
        end
        mine = mine or asked
        if not is_second then
            add(record.given, asked)
            M.write(own, json.encode(record))
        end
    end

    local everyone = { mine }
    for _, one in ipairs({ record, unpack(others) }) do
        for _, entries in ipairs({ one.outers, one.tasks, one.given }) do
            for _, entry in ipairs(entries) do
                table.insert(everyone, entry)
            end
        end
    end
    if #work_of(mine, everyone).removals > 0 then
        -- mise may ask about a task later in the same command.
        local is_for_this = sorter(install, HERE)
        for _, task in ipairs(here().named) do
            if is_for_this(task.options) then
                table.insert(everyone, plain(task.options, keys))
            end
        end
    end
    return mine, everyone
end

return M
