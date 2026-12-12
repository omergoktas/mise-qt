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

M.version = "5.0.0"

-- Each release file by mise's system and architecture names, with its
-- SHA-256, which GitHub reports for the release's assets.
local releases = {
    ["linux-amd64"] = {
        name = "aqt-linux-amd64",
        sha256 = "294e0a1eaf1b3c97dfd0040557db043847ec6557c1116427062bf8bab0e063ff",
    },
    ["linux-arm64"] = {
        name = "aqt-linux-arm64",
        sha256 = "3d874116c2d2210d3754e21784eed1e27cd81a6a98b77b7aeff613a9dacfa312",
    },
    ["darwin-amd64"] = {
        name = "aqt-macos-amd64",
        sha256 = "835f1b1afa90ebf8dfe8efa8ebe3d97b4837ccb9d166f888bf7a558c2fdf36fe",
    },
    ["darwin-arm64"] = {
        name = "aqt-macos-arm64",
        sha256 = "cc985f2d6911e793e37c1ddf8c1a9663fc7c9e378ebc9bf207f2380096ceec64",
    },
    ["windows-amd64"] = {
        name = "aqt-windows-amd64.exe",
        sha256 = "0f0dd9eb226d0642f8f93c5eef9c65b135504835040421f46d26f1b5b5c8673e",
    },
    ["windows-arm64"] = {
        name = "aqt-windows-arm64.exe",
        sha256 = "e8f6cafcd7be1686ac8287dbaf25eef5f5d0a6386faff988f2e7dc1d55051c95",
    },
}

-- Runs a program with the arguments given, each passed exactly as it is, and
-- returns what it printed. Raises with the program's own messages when it
-- fails. Needs at least one argument.
local function exec(program, arguments)
    local shell = { program }
    for index = 1, #arguments - 1 do
        table.insert(shell, arguments[index])
    end
    return cmd.exec(arguments[#arguments], { shell = shell })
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
    file.mkdir(folder)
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
        exec("chmod", { "755", partial })
    end
    if file.exists(program) then
        file.remove(program)
    end
    file.move(partial, program)
    return program
end

-- Runs aqt with the arguments given and returns what it printed. Raises with
-- aqt's own messages when it fails.
function M.run(program, arguments)
    return exec(program, arguments)
end

return M
