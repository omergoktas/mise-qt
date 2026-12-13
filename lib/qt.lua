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

-- This machine's default desktop Qt build folder.
function M.default_host_folder()
    local arm = RUNTIME.archType == "arm64"
    if RUNTIME.osType == "darwin" then
        return "macos"
    elseif RUNTIME.osType == "linux" then
        return arm and "gcc_arm64" or "gcc_64"
    end
    return arm and "msvc2022_arm64" or "msvc2022_64"
end

-- A list option, given as a list or as one string of names separated by
-- spaces or commas, each name once, in the order given.
local function names(value, expand_host)
    local result, seen = {}, {}
    local function add(name)
        name = tostring(name)
        if expand_host and name == "host" then
            name = M.default_host_folder()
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
    end
    return result
end

-- The builds the options ask for, desktop builds first, since a mobile or
-- WebAssembly build runs its tools through one. Defaults to the host desktop
-- build when builds is omitted; "host" expands to this machine's default
-- desktop folder.
function M.builds(options)
    if not options or options.builds == nil then
        return { M.default_host_folder() }
    end
    local requested = names(options.builds, true)
    if #requested == 0 then
        error(
            'builds cannot be empty; omit it for the host desktop build, or name builds such as ["host", "android_arm64_v8a"]',
            0
        )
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
-- tools from: the host_folder option, a desktop build in builds (preferring
-- this machine's default), or else this machine's default desktop build.
function M.host_folder(options)
    if options and type(options.host_folder) == "string" and options.host_folder ~= "" then
        return options.host_folder == "host" and M.default_host_folder() or options.host_folder
    end
    local default_host = M.default_host_folder()
    local fallback = nil
    for _, folder in ipairs(M.builds(options)) do
        if M.is_desktop(folder) then
            if folder == default_host then
                return folder
            elseif not fallback then
                fallback = folder
            end
        end
    end
    return fallback or default_host
end

-- The add-on modules the options ask for.
function M.modules(options)
    return names(options and options.modules, false)
end

-- The documentation the options ask for: nil for none, "all" for all of
-- Qt's own, or the names of its archives, as `aqt list-doc <host> <version>`
-- prints them. An option in a backend's brackets, such as [docs=true], is a string.
function M.docs(options)
    local value = options and options.docs
    if value == true or value == "true" then
        return "all"
    elseif value == nil or value == false or value == "false" then
        return nil
    end
    local archives = names(value, false)
    return #archives > 0 and archives or nil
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
-- with docs beside it once documentation is installed.
function M.read_record(root)
    local path = file.join_path(root, RECORD)
    if file.exists(path) then
        local record = json.decode(file.read(path))
        if type(record) ~= "table" then
            record = {}
        end
        if type(record.builds) ~= "table" then
            record.builds = {}
        end
        return record
    end
    return { builds = {} }
end

-- Writes the record of an install.
function M.write_record(root, record)
    local handle, err = io.open(file.join_path(root, RECORD), "wb")
    if not handle then
        error("cannot write the install's record: " .. tostring(err), 0)
    end
    handle:write(json.encode(record))
    handle:close()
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
        if not present[module] then
            table.insert(missing, module)
        end
    end
    return missing
end

-- Whether the install lacks any of the documentation asked for: the archives
-- of Qt's own, or that of a module. The record holds what an install took,
-- { archives = "all" or { name, ... }, modules = { module, ... } }, the
-- modules that have no documentation of their own among them.
function M.lacks_docs(root, version, record, docs, modules)
    local has = record.docs
    if type(has) ~= "table" or not file.exists(M.docs_dir(root, version)) then
        return true
    end
    if has.archives ~= "all" then
        if docs == "all" then
            return true
        end
        local present = {}
        for _, name in ipairs(type(has.archives) == "table" and has.archives or {}) do
            present[name] = true
        end
        for _, name in ipairs(docs) do
            if not present[name] then
                return true
            end
        end
    end
    local covered = {}
    for _, module in ipairs(type(has.modules) == "table" and has.modules or {}) do
        covered[module] = true
    end
    for _, module in ipairs(modules) do
        if not covered[module] then
            return true
        end
    end
    return false
end

return M
