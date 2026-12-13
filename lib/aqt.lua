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

M.version = "4.5.0"

-- Each release file by mise's system and architecture names, with its
-- SHA-256, which GitHub reports for the release's assets.
local releases = {
    ["linux-amd64"] = {
        name = "aqt-linux-amd64",
        sha256 = "389197245708d4e33aa9b9bee89d99fdf8b9ab0dedf1f4788409a091ceb19d0e",
    },
    ["linux-arm64"] = {
        name = "aqt-linux-arm64",
        sha256 = "cae8544676c57bfecf87115d15ec4a131045c7c04e7fab2e9abcde230e3315c5",
    },
    ["darwin-amd64"] = {
        name = "aqt-macos-amd64",
        sha256 = "8cb48fce5783ff059fc936055d6a6c047a76411330af6e3f773ec85d50365a1a",
    },
    ["darwin-arm64"] = {
        name = "aqt-macos-arm64",
        sha256 = "6c1b01a63dd169ca8699470f648e9e81400f9207b490d1d9c374cbc714981169",
    },
    ["windows-amd64"] = {
        name = "aqt-windows-amd64.exe",
        sha256 = "4894aba9d383c69c1aa3a912e70e87fb509ad63b53baab1add8842d670afc462",
    },
    ["windows-arm64"] = {
        name = "aqt-windows-arm64.exe",
        sha256 = "09526984f726d6ecce1297e456f62b913d7cdfee458b25fb4bd6e7475618b86a",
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
