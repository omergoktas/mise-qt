-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

local file = require("file")
local json = require("json")
local log = require("log")
local needs = require("needs")
local qt = require("qt")

local M = {}

local KEYS = { "builds", "docs", "host_folder", "modules" }

local function sorted(set)
    local names = {}
    for name in pairs(set) do
        table.insert(names, name)
    end
    table.sort(names)
    return names
end

local function list(names)
    return table.concat(names, ", ")
end

-- qtpdf@6.140.0 is one version of the extension qtpdf.
local function plain(name)
    return name:match("^[^@]+")
end

local function find(set, name)
    if set[name] ~= nil then
        return name
    end
    for key in pairs(set) do
        if plain(key) == name then
            return key
        end
    end
end

local function without(set, other)
    local names = {}
    for _, name in ipairs(sorted(set)) do
        if not other[name] then
            table.insert(names, name)
        end
    end
    return names
end

-- The record holds of each kit what Qt offers for it, and its parts: true for
-- one that is whole, false from the start of its install or removal to the end.
local function record_of(root)
    return file.join_path(root, ".mise-qt.json")
end

local function read(root, version)
    local ok, kits = pcall(function()
        local kits = json.decode(file.read(record_of(root))).kits
        for name, kit in pairs(kits) do
            assert(next(kit.offers))
            local is_there = qt.is_there(root, version, name)
            for part, is_whole in pairs(kit.parts) do
                kit.parts[part] = is_there and is_whole
            end
        end
        return kits
    end)
    return ok and kits or {}
end

local function save(root, kits)
    needs.write(record_of(root), json.encode({ kits = kits }))
end

-- Returns the builds of an entry, desktop ones first, and the one that the
-- others run their tools from.
local function builds_of(entry)
    local builds, desktops = {}, {}
    for _, name in ipairs(needs.names(entry.builds)) do
        table.insert(qt.is_desktop(name) and desktops or builds, name)
    end
    local host = entry.host_folder or desktops[1]
    local is_named = false
    for index, name in ipairs(desktops) do
        table.insert(builds, index, name)
        is_named = is_named or name == host
    end
    if #builds == 0 and not entry.docs then
        error('the qt tool needs "builds" or "docs", such as builds = ["macos"]', 0)
    elseif #builds > 0 and #desktops == 0 then
        error(builds[1] .. ' needs a desktop build beside it; name one in "builds"', 0)
    elseif #builds > 0 and not is_named then
        error('the qt "host_folder" option takes a desktop build that "builds" names, not ' .. host, 0)
    elseif entry.docs == "all" then
        error('the qt "docs" option takes true for all there is, or a list of modules', 0)
    end
    local versions = {}
    for _, name in ipairs(needs.names(entry.modules)) do
        local extension = plain(name)
        if name ~= extension and versions[extension] then
            error('the qt "modules" option names two versions of ' .. extension, 0)
        end
        versions[extension] = versions[extension] or name ~= extension
    end
    return builds, host
end

local function wishes_of(entry)
    local wishes = {}
    for _, name in ipairs(needs.names(entry.builds)) do
        wishes[name] = needs.names(entry.modules)
    end
    if entry.docs == "true" then
        wishes[qt.DOCS] = { "all" }
    elseif entry.docs then
        -- qt5 holds the settings that qdoc needs beside any of them.
        wishes[qt.DOCS] = needs.names("qt5 " .. entry.docs)
    end
    return wishes
end

local function named_by(entries)
    local named = {}
    for _, entry in ipairs(entries) do
        for name, wishes in pairs(wishes_of(entry)) do
            named[name] = named[name] or {}
            for _, wish in ipairs(wishes) do
                named[name][wish] = true
            end
        end
    end
    return named
end

-- What a kit is to hold: the parts it has that some project names, and what
-- the entry wishes for. Of an extension's versions only one fits.
local function target_of(kit, named, wishes)
    local target = {}
    for part in pairs(kit.parts) do
        if named.all or named[part] or named[plain(part)] then
            target[part] = true
        end
    end
    local function take(name)
        if not find(target, name) then
            target[find(target, plain(name)) or name] = nil
            target[name] = true
        end
    end
    for _, wish in ipairs(wishes) do
        if wish == "all" then
            for offer in pairs(kit.offers) do
                take(plain(offer))
            end
        elseif find(kit.offers, wish) then
            take(wish)
        end
    end
    return target
end

-- Returns what is wrong with an entry, and the steps that bring what it names
-- and take out what no project names any more.
local function plan(kits, entry, everyone)
    local builds, host = builds_of(entry)
    local wishes, named = wishes_of(entry), named_by(everyone)
    local work = { order = {}, wrong = {}, removals = {}, installs = {} }

    local function judge(names, among, complaints)
        local offers = {}
        for _, name in ipairs(among) do
            table.insert(work.order, name)
            for offer in pairs(kits[name] and kits[name].offers or {}) do
                offers[offer] = true
            end
        end
        for _, name in ipairs(names) do
            if name ~= "all" and next(offers) and not find(offers, name) then
                table.insert(complaints, "Qt has no " .. name .. " for " .. list(among))
            end
        end
        if #complaints > 0 then
            table.insert(work.wrong, { what = list(complaints) .. "; there are " .. list(sorted(offers)) })
        end
    end
    if #builds > 0 then
        local own = named_by({ entry })[builds[1]]
        local lacks_base = not own.all and not own.qtbase
        judge(needs.names(entry.modules), builds, { lacks_base and '"modules" has to name qtbase' or nil })
    end
    if entry.docs then
        judge(entry.docs ~= "true" and needs.names(entry.docs) or {}, { qt.DOCS }, {})
    end

    for _, name in ipairs(sorted(kits)) do
        local kit = kits[name]
        local target = target_of(kit, named[name] or {}, wishes[name] or {})
        local parts = without(kit.parts, target)
        if #parts > 0 and not everyone.is_partial then
            local is_whole = next(target) == nil
            table.insert(work.removals, {
                kit = name,
                parts = parts,
                host = kit.host,
                is_whole = is_whole,
                what = "remove " .. (is_whole and name or list(parts) .. " from " .. name),
            })
        end
    end

    for _, name in ipairs(work.order) do
        local kit = kits[name]
        local target = kit and target_of(kit, named[name], wishes[name]) or {}
        local parts = without(target, kit and kit.parts or {})
        local step = { kit = name, parts = parts, target = target, host = not qt.is_desktop(name) and host or nil }
        if #parts == #sorted(target) then
            step.what = "install " .. name
        elseif #parts > 0 then
            step.what = "install " .. list(parts) .. " into " .. name
        elseif kit.host ~= step.host then
            step.what = "set " .. name .. " up for " .. host
        end
        if step.what then
            table.insert(work.installs, step)
        end
    end
    return work
end

local function told(...)
    local lines = {}
    for _, steps in ipairs({ ... }) do
        for _, step in ipairs(steps) do
            table.insert(lines, step.what)
        end
    end
    return #lines > 0 and table.concat(lines, "; ") or nil
end

local function ask(root, version, options, is_after)
    local kits = read(root, version)
    local function work_of(entry, everyone)
        return plan(kits, entry, everyone)
    end
    return kits, needs.entries(root, version, options, KEYS, work_of, is_after)
end

-- Returns all that is to be done, or nil. Asks nothing of a server.
function M.due(root, version, options)
    local work = plan(ask(root, version, options))
    return told(work.wrong, work.removals, work.installs)
end

local function carry_out(root, version, kits, step)
    local kit = kits[step.kit]
    local function mark(state)
        for _, part in ipairs(step.parts) do
            kit.parts[part] = state
        end
        save(root, kits)
    end
    log.info("Qt " .. version .. ": " .. step.what)
    mark(false)
    if step.target then
        local archives, modules = {}, {}
        for _, name in ipairs(sorted(step.target)) do
            -- Where --archives names nothing, aqtinstall takes all of Qt's
            -- own documentation, so add-ons are named there too.
            table.insert(archives, name)
            if kit.offers[find(kit.offers, name)] == "modules" then
                table.insert(modules, name)
            end
        end
        qt.install(root, version, step.kit, archives, modules, step.host)
    else
        qt.uninstall(root, version, step.kit, not step.is_whole and step.parts or nil)
    end
    kit.host = step.host
    kits[step.kit] = not step.is_whole and kit or nil
    mark(step.target and true or nil)
end

function M.update(root, version, options)
    local kits, entry, everyone = ask(root, version, options)
    local work = plan(kits, entry, everyone)
    if #work.installs + #work.wrong > 0 then
        qt.refuse_replaced(version)
        for _, name in ipairs(work.order) do
            if not kits[name] or #work.wrong > 0 then
                kits[name] = kits[name] or { parts = {} }
                kits[name].offers = qt.offers(name, version)
            end
        end
        work = plan(kits, entry, everyone)
    end
    if #work.wrong > 0 then
        error(told(work.wrong), 0)
    end

    local problems, stuck = {}, {}
    local function go_through(steps)
        for _, step in ipairs(steps) do
            local ok, why = true, nil
            if not stuck[step.kit] then
                ok, why = pcall(carry_out, root, version, kits, step)
            end
            if not ok then
                stuck[step.kit] = true
                table.insert(problems, "cannot " .. step.what .. ": " .. tostring(why))
            end
        end
    end
    go_through(work.removals)
    go_through(work.installs)
    -- mise checks once more at the end, and what another project gave up during a
    -- long install would fail this command.
    kits, entry, everyone = ask(root, version, options, true)
    go_through(plan(kits, entry, everyone).removals)
    if #problems > 0 then
        error(table.concat(problems, "\n"), 0)
    end
end

return M
