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
    if own ~= "mac" and RUNTIME.archType == "arm64" then
        own = own .. "_arm64"
    end
    return own
end

-- The desktop build that an Android, iOS or WebAssembly build runs its
-- tools from: the host_folder option, or else this machine's usual one.
function M.host_folder(options)
    if options and type(options.host_folder) == "string" and options.host_folder ~= "" then
        return options.host_folder
    end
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
local function names(value)
    local result, seen = {}, {}
    local function add(name)
        name = tostring(name)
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

-- The builds the options ask for, desktop builds first, since a mobile
-- build runs its tools through one. Stops when the option is missing.
function M.builds(options)
    local requested = names(options and options.builds)
    if #requested == 0 then
        error('the qt tool needs the builds option, such as builds = ["macos"]', 0)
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

-- The add-on modules the options ask for.
function M.modules(options)
    return names(options and options.modules)
end

-- The folder of one build: <install>/<version>/<folder>.
function M.build_dir(root, version, folder)
    return file.join_path(root, version, folder)
end

-- The record of an install: { builds = { [folder] = { module, ... } } }.
function M.read_record(root)
    local path = file.join_path(root, RECORD)
    if file.exists(path) then
        local record = json.decode(file.read(path))
        record.builds = record.builds or {}
        return record
    end
    return { builds = {} }
end

-- Writes the record of an install.
function M.write_record(root, record)
    local handle, err = io.open(file.join_path(root, RECORD), "w")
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

return M
