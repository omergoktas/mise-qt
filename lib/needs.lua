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

-- nil where it is not set: an empty one overrides what a .miserc.toml chooses.
local ENV = os.getenv("MISE_ENV")

-- Returns both tables in one, in which options win.
local function filled(options, outer)
    local result = {}
    for _, source in ipairs({ outer, options }) do
        for key, value in pairs(source) do
            result[key] = value
        end
    end
    return result
end

-- MISE_CD would lead mise to another folder.
local function ask(folder, arguments, variables)
    local shell = { "mise" }
    for index = 1, #arguments - 1 do
        table.insert(shell, arguments[index])
    end
    local env = filled({ MISE_CD = "." }, variables or {})
    local ok, answer = pcall(cmd.exec, arguments[#arguments], { shell = shell, cwd = folder, env = env })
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

local function find(entries, asked)
    for _, entry in ipairs(entries) do
        if equal(entry, asked) then
            return entry
        end
    end
end

local function add(entries, entry)
    if not find(entries, entry) then
        table.insert(entries, entry)
    end
end

-- Writes a file beside its place and gives it its name once it is whole. A
-- table's address differs in every process, so none writes another's file.
local function place(path, text, finish, name)
    local partial = path .. "." .. (tostring({}):match("(%x+)$") or "") .. ".new"
    local ok, why = pcall(function()
        local handle = assert(io.open(partial, "wb"))
        local is_written, why_not = handle:write(text)
        local is_closed, why_open = handle:close()
        assert(is_written and is_closed, why_not or why_open)
        if finish then
            finish(partial)
        end
        name(partial, path)
    end)
    if not ok then
        os.remove(partial)
        error("cannot write " .. path .. ": " .. M.reason(why), 0)
    end
end

function M.write(path, text, finish)
    place(path, text, finish, file.move)
end

local function digest(path)
    local ok, sum = pcall(checksum.digest, path)
    return ok and sum or "gone"
end

local function is_unchanged(files)
    for path, was in pairs(files) do
        if digest(path) ~= was then
            return false
        end
    end
    return true
end

-- What the plugin has to remember lies in files that are made once and never
-- changed: on Windows, a file that is replaced is gone for a moment, and a run
-- that misses it would let go what another project names. <project>.json says
-- that there is a project, and a .wish file what was asked for besides its
-- config. What the config names is read there; a .seen file only saves the next
-- look, and nothing is lost where it is missing.
local function notes_of(install)
    return file.join_path(install, ".needs")
end

local function note_of(install, words, ending)
    local text, hash = table.concat(words, "\n"), 0
    for index = 1, #text do
        hash = (hash * 65599 + text:byte(index)) % 4294967296
    end
    return file.join_path(notes_of(install), string.format("%08x%s", hash, ending))
end

-- Where several runs make the same file at once, the first one stays: os.rename
-- replaces none on Windows, and elsewhere one with the very same content.
local function make(path, content)
    place(path, json.encode(content), nil, function(partial)
        local is_made, why = os.rename(partial, path)
        if not is_made then
            os.remove(partial)
            assert(file.exists(path), why)
        end
    end)
end

-- Returns what a file holds, or nil and whether it is there and cannot be read.
local function read(path)
    local ok, text = pcall(file.read, path)
    if not ok then
        return nil, file.exists(path)
    end
    local is_json, content = pcall(json.decode, text)
    return is_json and type(content) == "table" and content or nil, false
end

-- A project is another one for each MISE_ENV that it is run with, since its
-- config may name other things in each.
local function project_of(install, root, env)
    if type(root) ~= "string" or not file.exists(root) then
        error("the " .. TOOL .. ' tool needs config_root = "{{config_root}}"', 0)
    end
    local words = { root, tostring(env) }
    return { root = root, env = env, path = note_of(install, words, ".json"), seen = note_of(install, words, ".seen") }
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

local SYSTEMS = {
    darwin = "darwin",
    linux = "linux",
    macos = "darwin",
    unix = RUNTIME.osType == "windows" and "unix" or RUNTIME.osType,
    win = "windows",
    windows = "windows",
}
local PROCESSORS = { aarch64 = "arm64", amd64 = "amd64", arm64 = "arm64", x64 = "amd64", x86_64 = "amd64" }

-- mise lists a task's entry for another system too, such as os = ["linux/x64"].
-- What it may mean for this one counts.
local function is_elsewhere(options)
    local names = type(options.os) == "table" and options.os or { options.os }
    for _, name in ipairs(names) do
        local system, processor = tostring(name):match("^([^/]*)/?(.*)$")
        local is_here = (SYSTEMS[system] or RUNTIME.osType) == RUNTIME.osType
        if is_here and (PROCESSORS[processor] or RUNTIME.archType) == RUNTIME.archType then
            return false
        end
    end
    return #names > 0
end

-- Returns the entries of the tasks that mise sees from a folder, with "--all" in
-- a whole monorepo, and the tasks whose entry has no config_root.
local function look_at_tasks(folder, scope, variables)
    local seen = { named = {}, bare = {} }
    for _, task in ipairs(json.decode(ask(folder, { "tasks", "ls", "--json", "--hidden", scope }, variables))) do
        local value = type(task.tools) == "table" and task.tools[TOOL] or nil
        for _, options in ipairs(type(value) == "table" and value[1] and value or { value }) do
            if type(options) == "table" and is_elsewhere(options) then
                -- mise does not ask about it here.
            elseif type(options) == "table" and type(options.config_root) == "string" then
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

-- Returns a function that gives the folder a version is installed in, or nil, and
-- asks mise once for each.
local function finder(folder, variables)
    local places = {}
    return function(version)
        local name = tostring(version)
        if places[name] == nil then
            local ok, place = pcall(ask, folder, { "where", TOOL .. "@" .. name }, variables)
            places[name] = ok and place:match("^%s*(.-)%s*$")
        end
        return places[name] or nil
    end
end

-- Returns what a project's config names, and the tasks without a config_root.
-- outers and tasks are the entries under [tools] and of its tasks, versions how
-- [tools] writes the version, and files the config files with their checksums.
-- Until a first install ends, mise does not say which entries are for it, and
-- is_told is false.
local function look(install, version, project, keys)
    local root, variables = project.root, { MISE_ENV = project.env }
    if ENV and not project.env then
        error("mise cannot be asked about " .. root .. " without the MISE_ENV that is set here", 0)
    end
    local lists = { files = {}, versions = {}, outers = {}, tasks = {} }
    for _, config in ipairs(json.decode(ask(root, { "config", "ls", "--json" }, variables))) do
        lists.files[config.path] = digest(config.path)
    end
    local tool = json.decode(ask(root, { "tool", "--json", TOOL }, filled(variables, UNLOCKED)))
    local outer = tool.tool_options
    if outer.config_root == root then
        lists.versions = tool.requested_versions
        local answers = ask(root, { "install", "--dry-run", TOOL }, filled(variables, TELLING))
        for answer in answers:gmatch("needs ({[^\n]*})") do
            local told = json.decode(answer)
            if told.place == install then
                add(lists.outers, plain(told.options, keys))
            end
        end
    end
    -- mise may spell a folder here in another way than in a hook.
    local seen, place_of = look_at_tasks(root, nil, variables), finder(root, variables)
    local place = place_of(version)
    for _, task in ipairs(seen.named) do
        if task.options.config_root == root then
            if place and place_of(task.options.version) == place then
                add(lists.tasks, plain(filled(task.options, outer), keys))
            end
            if type(task.source) == "string" then
                lists.files[task.source] = digest(task.source)
            end
        end
    end
    lists.is_told = place ~= nil
    return lists, seen.bare
end

local function gives_up(lists, former)
    for _, key in ipairs({ "outers", "tasks" }) do
        for _, entry in ipairs(former[key]) do
            if not find(lists[key], entry) then
                return true
            end
        end
    end
    return false
end

-- Returns the entry that counts for what mise asks, and all that any project
-- names. Where that is partial, something is there that cannot be read now and
-- may name anything, so nothing is to go. is_after says that an install step
-- has just brought what was asked for.
function M.entries(install, version, options, keys, work_of, is_after)
    local project, asked = project_of(install, options.config_root, ENV), plain(options, keys)
    local everyone, seen_here = { is_partial = false }, nil
    local function here()
        if not seen_here then
            local ok, seen = pcall(look_at_tasks, HERE, "--all")
            seen_here = ok and seen or { named = {}, bare = {} }
            everyone.is_partial = everyone.is_partial or not ok
        end
        return seen_here
    end
    local function count(lists)
        for _, entries in ipairs({ lists.outers, lists.tasks }) do
            for _, entry in ipairs(entries) do
                table.insert(everyone, entry)
            end
        end
    end
    local function lists_of(whose, is_anew)
        local former = read(whose.seen)
        if former and not is_anew and next(former.files) and is_unchanged(former.files) then
            return former, {}, false
        end
        local ok, lists, bare = pcall(look, install, version, whose, keys)
        if ok and former and gives_up(lists, former) then
            -- A config file that is being saved is gone or half there for a moment, so
            -- what a project no longer names has to be missing twice.
            local first = lists
            ok, lists, bare = pcall(look, install, version, whose, keys)
            if ok and (gives_up(lists, first) or gives_up(first, lists)) then
                ok, lists = false, "the config of " .. whose.root .. " changed while it was read"
            end
        end
        if not ok then
            return former, lists, true
        end
        if lists.is_told and #bare == 0 then
            pcall(M.write, whose.seen, json.encode(lists))
        end
        return #bare == 0 and lists or former, bare, true
    end
    local function know(whose)
        if not read(whose.path) then
            os.remove(whose.path)
            make(whose.path, { config_root = whose.root, env = whose.env })
        end
    end

    file.mkdir(notes_of(install))
    local lists, trouble, is_new = lists_of(project)
    if type(trouble) == "string" then
        error(trouble, 0)
    end
    refuse(trouble)
    know(project)

    local function named()
        return find(lists.outers, asked) or find(lists.tasks, asked)
    end
    local mine, noted = named(), nil

    -- An entry on the command line is a wish, which counts until a config file of
    -- its project changes. One that is over was asked for by a config that gave it
    -- up during the install: mise asks for it once more then, and it counts for
    -- that command alone, until one asks by the config as it is now.
    for _, path in ipairs(file.list(notes_of(install))) do
        if path:match("%.wish$") then
            local wish, is_hidden = read(path)
            local is_own = wish and wish.config_root == project.root and wish.env == ENV
            local is_past = is_own and wish.is_over and mine
            everyone.is_partial = everyone.is_partial or is_hidden
            if wish and not is_past and file.exists(wish.config_root) and is_unchanged(wish.files) then
                noted = is_own and equal(wish.entry, asked) and wish or noted
                table.insert(everyone, not wish.is_over and wish.entry or nil)
            elseif not is_hidden then
                os.remove(path)
            end
        end
    end

    -- While a task runs, mise asks about the outer entry a second time, filled up
    -- with the task's options. An entry on the command line may ask the same, so
    -- only the tasks of the folder that mise runs in tell them apart. mise stops
    -- with "conflicting options" where two entries that write the version alike
    -- both have work to do, so the outer entry itself counts then.
    local function second()
        local entry
        refuse(here().bare)
        for _, task in ipairs(here().named) do
            for _, outer in ipairs(task.options.config_root ~= project.root and lists.outers or {}) do
                if equal(asked, filled(outer, plain(task.options, keys))) then
                    entry = entry or asked
                    for _, written in ipairs(lists.versions) do
                        entry = written == tostring(task.options.version) and outer or entry
                    end
                    know(project_of(install, task.options.config_root, ENV))
                end
            end
        end
        return entry
    end
    mine = mine or noted and not noted.is_over and asked or second()
    if not mine and not is_new then
        -- It may be from a config file that is new.
        lists, trouble = lists_of(project, true)
        refuse(type(trouble) == "table" and trouble or {})
        mine = named()
    end
    if not mine and not noted and lists.is_told then
        local wish = { config_root = project.root, env = ENV, files = lists.files, entry = asked, is_over = is_after or false }
        local words, sums = { project.root, tostring(ENV) }, {}
        for _, key in ipairs(keys) do
            table.insert(words, asked[key] or "")
        end
        for path, sum in pairs(lists.files) do
            table.insert(sums, path .. sum)
        end
        table.sort(sums)
        table.insert(words, table.concat(sums, "\n"))
        local path = note_of(install, words, ".wish")
        if not file.exists(path) then
            make(path, wish)
        end
    end
    mine = mine or asked
    table.insert(everyone, 1, mine)
    count(lists)

    for _, path in ipairs(file.list(notes_of(install))) do
        if path:match("%.json$") and path ~= project.path then
            local other, is_hidden = read(path)
            if is_hidden then
                everyone.is_partial = true
            elseif not (other and type(other.config_root) == "string" and file.exists(other.config_root)) then
                os.remove(path)
                os.remove((path:gsub("json$", "seen")))
            else
                -- One whose config cannot be read now keeps what it named.
                local theirs, lacking = lists_of(project_of(install, other.config_root, other.env))
                if type(lacking) == "table" and #lacking > 0 then
                    refuse(here().bare)
                end
                if theirs then
                    count(theirs)
                else
                    everyone.is_partial = true
                end
            end
        end
    end
    if #work_of(mine, everyone).removals > 0 then
        -- mise may ask about a task later in the same command.
        local place_of = finder(HERE)
        for _, task in ipairs(here().named) do
            if place_of(version) and place_of(task.options.version) == place_of(version) then
                table.insert(everyone, plain(task.options, keys))
            end
        end
    end
    return mine, everyone
end

return M
