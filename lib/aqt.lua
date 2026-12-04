-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- aqtinstall, the program that does the installing: the release of
-- omergoktas/aqtinstall this plugin was written for, a standalone program
-- for each system that needs no Python. The plugin downloads it itself, by
-- the version and checksums below, so a project names only its Qt builds.

local checksum = require("checksum")
local cmd = require("cmd")
local file = require("file")
local http = require("http")
local log = require("log")

local M = {}

M.version = "4.4.3"

-- Each release file by mise's system and architecture names, with its
-- SHA-256, which GitHub reports for the release's assets.
local releases = {
    ["linux-amd64"] = {
        name = "aqt-linux-amd64",
        sha256 = "33bf8d88a2921f74412ca361476652acf30035df9105f0446d13a2e0eadc18af",
    },
    ["linux-arm64"] = {
        name = "aqt-linux-arm64",
        sha256 = "6d0036aeadc7e5dd038fc2eb87c1c9c07e968f109d2162870fc99e9c95571f1d",
    },
    ["darwin-amd64"] = {
        name = "aqt-macos-amd64",
        sha256 = "970b4111c2c381d58f84fd26fe0d75b881689cae7bb4cb01bc228c76456f7f61",
    },
    ["darwin-arm64"] = {
        name = "aqt-macos-arm64",
        sha256 = "26f9fcd01dd76080e6b4655a9086d16ac43f462c742d4670a0a529553f03473a",
    },
    ["windows-amd64"] = {
        name = "aqt-windows-amd64.exe",
        sha256 = "17b2f632efe69c1d6ed97c42f7e853d22a0576669e77d42c7443099f9f114067",
    },
    ["windows-arm64"] = {
        name = "aqt-windows-arm64.exe",
        sha256 = "f4c675dea37d010c48db3db0a9a07c84ac2029e1e1e1a3d7a433bcc0d30ee12e",
    },
}

-- Quotes a value as one argument for the shell that cmd.exec starts: sh on
-- Linux and macOS, cmd on Windows, where no argument this plugin passes holds
-- a double quote.
function M.quote(value)
    if RUNTIME.osType == "windows" then
        return '"' .. value .. '"'
    end
    return "'" .. (value:gsub("'", "'\\''")) .. "'"
end

-- Returns the path of the aqt program, downloading and checking it first
-- when it is missing or damaged. It lives in the plugin's cache folder, which
-- every Qt build shares, or else in the given folder. A download goes to a
-- name of its own first, since mise may install several builds at once.
function M.program(fallback_folder)
    local release = releases[RUNTIME.osType .. "-" .. RUNTIME.archType]
    if not release then
        error("aqtinstall has no build for " .. RUNTIME.osType .. " on " .. RUNTIME.archType, 0)
    end
    local folder = file.join_path(RUNTIME.cacheDirPath or fallback_folder, "aqt", M.version)
    local program = file.join_path(folder, RUNTIME.osType == "windows" and "aqt.exe" or "aqt")
    if file.exists(program) and pcall(checksum.verify, program, "sha256:" .. release.sha256) then
        return program
    end
    local url = "https://github.com/omergoktas/aqtinstall/releases/download/v" .. M.version .. "/" .. release.name
    local partial = program .. "." .. tostring(os.time()) .. tostring(math.random(100000, 999999))
    log.info("downloading aqtinstall " .. M.version)
    http.download_file({ url = url }, partial)
    checksum.verify(partial, "sha256:" .. release.sha256)
    if RUNTIME.osType ~= "windows" then
        cmd.exec("chmod 755 " .. M.quote(partial))
    end
    if file.exists(program) then
        file.remove(program)
    end
    file.move(partial, program)
    return program
end

-- Runs aqt with the arguments given, each quoted here, and returns what it
-- printed. Raises with aqt's own messages when it fails.
function M.run(program, arguments)
    local words = { M.quote(program) }
    for _, argument in ipairs(arguments) do
        table.insert(words, M.quote(argument))
    end
    return cmd.exec(table.concat(words, " "))
end

return M
