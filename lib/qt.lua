-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- What a Qt build's folder name says about it, its options, and the record
-- of what an install holds, which the hooks share.

local file = require("file")
local json = require("json")

local M = {}

-- The file in a tool's install folder that records the install.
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

-- The name Qt's servers keep a build's versions under, for listing them:
-- Android and WebAssembly builds under all_os, iOS under mac, and a desktop
-- build under the system and architecture its folder names, such as
-- windows_arm64 for msvc2022_arm64. A folder that names neither takes this
-- machine's.
function M.listing_host(folder)
    local target = M.target(folder)
    if target == "android" or target == "wasm" then
        return "all_os"
    elseif target == "ios" or folder == "macos" or folder:match("^clang_") then
        return "mac"
    end
    local arm = folder:match("arm64") ~= nil
    if folder:match("^msvc") or folder:match("mingw") then
        return arm and "windows_arm64" or "windows"
    elseif folder:match("^gcc") or folder:match("^linux") then
        return arm and "linux_arm64" or "linux"
    end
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

-- The add-on modules an install asks for, sorted, each once: the modules
-- option, a list or a string of names separated by spaces or commas.
function M.modules(options)
    local value = options and options.modules
    local names, seen = {}, {}
    local function add(name)
        if name ~= "" and not seen[name] then
            seen[name] = true
            table.insert(names, name)
        end
    end
    if type(value) == "table" then
        for _, name in ipairs(value) do
            add(tostring(name))
        end
    elseif type(value) == "string" then
        for name in value:gmatch("[^%s,]+") do
            add(name)
        end
    end
    table.sort(names)
    return names
end

-- The folder of an installed build, laid out as Qt's own installer lays it
-- out: <install>/<version>/<folder>.
function M.build_dir(install_path, version, folder)
    return file.join_path(install_path, version, folder)
end

-- The name of the variable that hands on a build's folder, such as
-- QT_ANDROID_ARM64_V8A_DIR for android_arm64_v8a.
function M.variable(folder)
    return "QT_" .. folder:upper():gsub("[^%w]", "_") .. "_DIR"
end

-- The name of the small program each install puts on PATH, which prints the
-- build's folder, such as qt-macos-dir. A lazy tool names it in lazy_bins,
-- which mise needs for a tool whose build has no programs for this machine.
function M.program_name(folder)
    return "qt-" .. folder .. "-dir"
end

-- Writes that program into the install folder's bin: a shell script, or a
-- batch file on Windows.
function M.write_program(install_path, folder, build)
    local bin = file.join_path(install_path, "bin")
    file.mkdir(bin)
    local windows = RUNTIME.osType == "windows"
    local path = file.join_path(bin, M.program_name(folder) .. (windows and ".cmd" or ""))
    local handle, err = io.open(path, "w")
    if not handle then
        error("cannot write " .. path .. ": " .. tostring(err), 0)
    end
    if windows then
        handle:write("@echo " .. build .. "\n")
    else
        handle:write("#!/bin/sh\nprintf '%s\\n' '" .. build:gsub("'", "'\\''") .. "'\n")
    end
    handle:close()
    if not windows then
        require("cmd").exec("chmod 755 '" .. path:gsub("'", "'\\''") .. "'")
    end
end

-- The folder of an installed desktop build of a version, or nil: through
-- its qt-<folder>-dir program, when a tool's depends puts it on PATH, or else
-- through `mise where`.
function M.find_host_build(host_folder, version)
    local cmd = require("cmd")
    local candidates = {}
    local ok, out = pcall(cmd.exec, M.program_name(host_folder))
    if ok then
        table.insert(candidates, (out:gsub("%s+$", "")))
    end
    ok, out = pcall(cmd.exec, "mise where qt:" .. host_folder .. "@" .. version)
    if ok then
        table.insert(candidates, file.join_path((out:gsub("%s+$", "")), version, host_folder))
    end
    for _, candidate in ipairs(candidates) do
        if candidate ~= "" and file.exists(file.join_path(candidate, "bin")) then
            return candidate
        end
    end
    return nil
end

-- Links the desktop build into a mobile build's install folder, as
-- <install>/<version>/<host folder>, where aqtinstall's qmake and qtpaths
-- scripts and target_qt.conf look for it, as in Qt's own installer layout: a
-- symbolic link, or on Windows a directory junction, which needs no
-- administrator rights.
function M.link_host_build(install_path, version, host_folder, host_build)
    local link = file.join_path(install_path, version, host_folder)
    if RUNTIME.osType == "windows" then
        require("cmd").exec('mklink /J "' .. link .. '" "' .. host_build:gsub("/", "\\") .. '"')
    else
        file.symlink(host_build, link)
    end
end

-- Removes that link, never what it leads to: rmdir on Windows removes a
-- junction alone, and file.remove never follows a symbolic link.
function M.unlink_host_build(install_path, version, host_folder)
    local link = file.join_path(install_path, version, host_folder)
    if RUNTIME.osType == "windows" then
        pcall(require("cmd").exec, 'rmdir "' .. link .. '"')
    else
        pcall(file.remove, link)
    end
end

-- Writes the record of an install.
function M.write_record(install_path, record)
    local handle, err = io.open(file.join_path(install_path, RECORD), "w")
    if not handle then
        error("cannot write the install's record: " .. tostring(err), 0)
    end
    handle:write(json.encode(record))
    handle:close()
end

-- The record of an install, or nil.
function M.read_record(install_path)
    local path = file.join_path(install_path, RECORD)
    if file.exists(path) then
        return json.decode(file.read(path))
    end
    return nil
end

return M
