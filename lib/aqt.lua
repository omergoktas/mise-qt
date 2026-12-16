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

M.version = "4.6.0"

-- Each release file by mise's system and architecture names, with its
-- SHA-256, which GitHub reports for the release's assets.
local releases = {
    ["linux-amd64"] = {
        name = "aqt-linux-amd64",
        sha256 = "e537a661003777ddb91198508db409650c5e3026a9095bfe1ecba3c03c725737",
    },
    ["linux-arm64"] = {
        name = "aqt-linux-arm64",
        sha256 = "d7adb3745ff6b71677eb5d409beb821cbed76cceec59448f5c8f90c934c10ffb",
    },
    ["darwin-amd64"] = {
        name = "aqt-macos-amd64",
        sha256 = "f36f893611bb8dccccec8e37e6cfa4b3e2a8495fdce21671316e8eec122ee11d",
    },
    ["darwin-arm64"] = {
        name = "aqt-macos-arm64",
        sha256 = "05ac0b33d5e80a618cea72db94ac67a737526a481f287b9ef50747a709f28ded",
    },
    ["windows-amd64"] = {
        name = "aqt-windows-amd64.exe",
        sha256 = "547932d1ec9962a0ea3d87c760cf84ddcad6fb59037fdd28ba9c52e66169c357",
    },
    ["windows-arm64"] = {
        name = "aqt-windows-arm64.exe",
        sha256 = "4aa7c8fd62439414431c003ea09b68a5e486d80ea61c3da04088355a319b0d2b",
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

-- math.random may start alike in every process, so a fresh table's address,
-- which differs between processes, keeps two names apart.
function M.unique()
    local address = tostring({}):match("(%x+)$") or ""
    return tostring(os.time()) .. "-" .. address .. "-" .. tostring(math.random(100000, 999999))
end
local unique = M.unique

-- The other versions' folders, and downloads a killed run left: one is still
-- written to while it runs, so one nobody wrote to for an hour is abandoned.
local function remove_others(parent, keep)
    for _, entry in ipairs(file.exists(parent) and file.list(parent) or {}) do
        if entry:match("([^/\\]+)$") ~= keep then
            pcall(file.remove, entry, { recursive = true })
        end
    end
    local folder = file.join_path(parent, keep)
    for _, entry in ipairs(file.list(folder)) do
        local stat = entry:match("([^/\\]+)$"):sub(1, 5) == ".tmp-" and file.stat(entry)
        if stat and stat.modified and os.time() - stat.modified > 3600 then
            os.remove(entry)
        end
    end
end

-- Returns the path of the aqt program, downloading and checking it first
-- when it is missing or damaged. It lives in the plugin's cache folder, which
-- every Qt build shares, or else in the given folder. A download goes to a
-- name of its own first, since mise may install several builds at once, and
-- the older versions' programs go once this one is in place.
function M.program(fallback_folder)
    local release = releases[RUNTIME.osType .. "-" .. RUNTIME.archType]
    if not release then
        error("aqtinstall has no build for " .. RUNTIME.osType .. " on " .. RUNTIME.archType, 0)
    end
    local parent = file.join_path(RUNTIME.cacheDirPath or fallback_folder, "aqt")
    local folder = file.join_path(parent, M.version)
    file.mkdir(folder)
    local program = file.join_path(folder, RUNTIME.osType == "windows" and "aqt.exe" or "aqt")
    local function valid()
        return file.exists(program) and pcall(checksum.verify, program, "sha256:" .. release.sha256)
    end
    if valid() then
        return program
    end
    local url = "https://github.com/omergoktas/aqtinstall/releases/download/v" .. M.version .. "/" .. release.name
    local partial = file.join_path(folder, ".tmp-" .. unique())
    log.info("downloading aqtinstall " .. M.version)
    local ok, err = pcall(function()
        http.download_file({ url = url }, partial)
        checksum.verify(partial, "sha256:" .. release.sha256)
        if RUNTIME.osType ~= "windows" then
            exec("chmod", { "755", partial })
        end
    end)
    if not ok then
        os.remove(partial)
        error(err, 0)
    end
    -- Windows refuses to rename onto a program another install may be running.
    if not os.rename(partial, program) then
        if not valid() then
            os.remove(program)
            local moved, why = os.rename(partial, program)
            if not moved then
                os.remove(partial)
                error("cannot put aqtinstall at " .. program .. ": " .. tostring(why), 0)
            end
        end
        os.remove(partial)
    end
    remove_others(parent, M.version)
    return program
end

-- Runs aqt with the arguments given and returns what it printed. Raises with
-- aqt's own messages when it fails.
function M.run(program, arguments)
    return exec(program, arguments)
end

return M
