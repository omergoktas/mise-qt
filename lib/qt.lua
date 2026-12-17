-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- What a Qt build's folder name says about it, the tool's options, and the
-- record of what an install holds, which the hooks share.

local file = require("file")
local json = require("json")

local M = {}

-- The file in the install folder that records its builds and their modules.
local RECORD = ".mise-qt.json"

-- The target a Qt build is for, which aqtinstall takes beside the folder:
-- android, ios or wasm, read from the folder's name, or else desktop.
function M.target(folder)
    for _, target in ipairs({ "android", "ios", "wasm" }) do
        if folder:sub(1, #target) == target then
            return target
        end
    end
    return "desktop"
end

-- Whether a build runs on the machine itself, rather than on a phone or in a
-- browser, so that its programs belong on PATH.
function M.is_desktop(folder)
    return M.target(folder) == "desktop"
end

-- The name Qt's servers keep this machine's desktop versions under, for
-- listing them: mac, linux, linux_arm64, windows or windows_arm64.
function M.listing_host()
    local own = ({ darwin = "mac", linux = "linux", windows = "windows" })[RUNTIME.osType]
    if not own then
        error("unsupported host OS: " .. tostring(RUNTIME.osType), 0)
    end
    if own ~= "mac" and RUNTIME.archType == "arm64" then
        own = own .. "_arm64"
    end
    return own
end

-- A list option, given as a list or as one string of names separated by
-- spaces or commas, each name once, in the order given.
local function names(value, option)
    local result, seen = {}, {}
    local function add(name)
        -- mise hands a TOML boolean to a plugin as the string "true" or "false".
        if type(name) ~= "string" or name == "true" or name == "false" then
            local kind = type(name) == "string" and "boolean" or type(name)
            error('the qt "' .. option .. '" option takes a list of names or one string of them, not a ' .. kind, 0)
        end
        if name ~= "" and not seen[name] then
            seen[name] = true
            table.insert(result, name)
        end
    end
    if type(value) == "table" then
        for _, name in ipairs(value) do
            add(name)
        end
    elseif type(value) == "string" then
        for name in value:gmatch("[^%s,]+") do
            add(name)
        end
    elseif value ~= nil then
        add(value)
    end
    return result
end

-- The builds the options ask for, desktop builds first, since a mobile or
-- WebAssembly build runs its tools through one. Stops when neither builds
-- nor docs is given.
function M.builds(options)
    local requested = names(options and options.builds, "builds")
    if #requested == 0 and not M.docs(options) then
        error('the qt tool needs the "builds" or "docs" option, such as builds = ["macos"]', 0)
    end
    local ordered = {}
    for _, desktop_first in ipairs({ true, false }) do
        for _, folder in ipairs(requested) do
            if M.is_desktop(folder) == desktop_first then
                table.insert(ordered, folder)
            end
        end
    end
    return ordered
end

-- The desktop build that an Android, iOS or WebAssembly build runs its
-- tools from: the host_folder option (which must be a desktop build in
-- builds), or the first desktop build in builds. Stops when a cross-compiled
-- build is requested without a desktop build in builds.
function M.host_folder(options, builds)
    local list = builds or M.builds(options)
    local desktop = {}
    for _, folder in ipairs(list) do
        if M.is_desktop(folder) then
            desktop[folder] = true
        end
    end
    local value = options and options.host_folder
    if value ~= nil and value ~= "" then
        if type(value) ~= "string" or value == "true" or value == "false" or not M.is_desktop(value) then
            error('the qt "host_folder" option takes a desktop build folder name, such as "macos" or "gcc_64"', 0)
        end
        if not desktop[value] then
            error('host_folder "' .. value .. '" must also be listed in "builds"', 0)
        end
        return value
    end
    for _, folder in ipairs(list) do
        if M.is_desktop(folder) then
            return folder
        end
    end
    for _, folder in ipairs(list) do
        if not M.is_desktop(folder) then
            error(folder .. ' needs a desktop build beside it; include one in "builds"', 0)
        end
    end
    return nil
end

-- The add-on modules the options ask for.
function M.modules(options)
    return names(options and options.modules, "modules")
end

-- The documentation the options ask for: nil for none, true for all of
-- Qt's own and that of each module in modules, "all" for all of Qt's own
-- and every documented add-on module, or the names of the modules to
-- document, Qt's own such as qtcore and add-ons alike. An option in a
-- backend's brackets, such as [docs=true] or [docs=all], is a string.
function M.docs(options)
    local value = options and options.docs
    if value == true or value == "true" then
        return true
    elseif value == nil or value == false or value == "false" then
        return nil
    end
    local archives = names(value, "docs")
    if #archives == 0 then
        return nil
    elseif #archives == 1 and archives[1] == "all" then
        return "all"
    end
    return archives
end

-- The folder of one build: <install>/<version>/<folder>.
function M.build_dir(root, version, folder)
    return file.join_path(root, version, folder)
end

-- The folder of a version's documentation, where Qt's own installer puts
-- it: <install>/Docs/Qt-<version>.
function M.docs_dir(root, version)
    return file.join_path(root, "Docs", "Qt-" .. version)
end

-- The names of both lists, each once, those of the first list first. A list
-- that is missing counts as empty.
function M.union(first, second)
    local result, seen = {}, {}
    for _, list in ipairs({ type(first) == "table" and first or {}, type(second) == "table" and second or {} }) do
        for _, name in ipairs(list) do
            if not seen[name] then
                seen[name] = true
                table.insert(result, name)
            end
        end
    end
    return result
end

-- The record of an install: { builds = { [folder] = { module, ... } } },
-- with docs beside it once documentation is installed, and hosts naming the
-- desktop build each Android, iOS or WebAssembly build was set up for. A
-- record that cannot be read counts as empty, so the next install writes it
-- anew; aqt passes over every archive a build already has.
function M.read_record(root)
    local path = file.join_path(root, RECORD)
    local ok, record = pcall(function()
        return file.exists(path) and json.decode(file.read(path)) or nil
    end)
    if not ok or type(record) ~= "table" then
        record = {}
    end
    if type(record.builds) ~= "table" then
        record.builds = {}
    end
    if type(record.hosts) ~= "table" then
        record.hosts = {}
    end
    return record
end

-- Writes the record of an install through a file of its own, so that a run
-- cut off midway, or a check that reads it meanwhile, never sees half of it.
function M.write_record(root, record)
    local path = file.join_path(root, RECORD)
    local partial = file.join_path(root, ".tmp-" .. require("aqt").unique())
    local handle, err = io.open(partial, "wb")
    if not handle then
        error("cannot write the install's record: " .. tostring(err), 0)
    end
    handle:write(json.encode(record))
    handle:close()
    if not os.rename(partial, path) then
        -- Windows refuses to rename onto a file that exists.
        os.remove(path)
        local moved, why = os.rename(partial, path)
        if not moved then
            os.remove(partial)
            error("cannot write the install's record: " .. tostring(why), 0)
        end
    end
end

-- The modules a build lacks of those asked for, or nil when the build
-- itself is missing.
function M.lacks(root, version, record, folder, modules)
    local has = record.builds[folder]
    if not has or not file.exists(file.join_path(M.build_dir(root, version, folder), "bin")) then
        return nil
    end
    local present, missing = {}, {}
    for _, module in ipairs(has) do
        present[module] = true
    end
    for _, module in ipairs(modules) do
        if not (present[module] or present.all) then
            table.insert(missing, module)
        end
    end
    return missing
end

-- Whether an Android, iOS or WebAssembly build was set up for another
-- desktop build than the one it now runs its tools from. A record from
-- before hosts were kept names none, and counts as set up for this one.
function M.needs_host(record, folder, host)
    return not M.is_desktop(folder) and record.hosts[folder] ~= nil and record.hosts[folder] ~= host
end

-- Whether the install lacks any of the documentation asked for: the archives
-- of Qt's own, or that of a module. The record holds what an install took,
-- { archives = "all" or { name, ... }, modules = { module, ... }, named = { name, ... } },
-- the modules that have no documentation of their own among them, and in
-- named every name of a docs list it installed.
function M.lacks_docs(root, version, record, docs, modules)
    local has = record.docs
    if type(has) ~= "table" or not file.exists(M.docs_dir(root, version)) then
        return true
    end
    local covered = {}
    for _, module in ipairs(type(has.modules) == "table" and has.modules or {}) do
        covered[module] = true
    end
    if has.archives == "all" and covered.all then
        return false
    end
    if docs == "all" then
        return true
    end
    if docs == true then
        if has.archives ~= "all" then
            return true
        end
        for _, module in ipairs(modules) do
            if not (covered[module] or covered.all) then
                return true
            end
        end
        return false
    end
    local named = {}
    for _, name in ipairs(type(has.named) == "table" and has.named or {}) do
        named[name] = true
    end
    for _, name in ipairs(docs) do
        if not named[name] then
            return true
        end
    end
    return false
end

return M
