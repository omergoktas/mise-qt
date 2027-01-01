-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

local checksum = require("checksum")
local cmd = require("cmd")
local file = require("file")
local http = require("http")
local log = require("log")

local M = {}

M.version = "5.0.1"

local releases = {
    ["linux-amd64"] = {
        name = "aqt-linux-amd64",
        sha256 = "7bf7514aa1c7767af3f076769e78e9467e1838e9d9c986963337eed8ed70eaf7",
    },
    ["linux-arm64"] = {
        name = "aqt-linux-arm64",
        sha256 = "56a138e136fa51f998a996c42494eb16fcd0d4cf4d6dbfa0771e68f24b455168",
    },
    ["darwin-amd64"] = {
        name = "aqt-macos-amd64",
        sha256 = "8f7692b397d3c9d6660f2e7605cb09ec6d453adfcadaddb701a4fba7eb5cb04f",
    },
    ["darwin-arm64"] = {
        name = "aqt-macos-arm64",
        sha256 = "b9929ad82021894764a21bd9ce29648965939dd3f854832bf628bdcb52f7e4cc",
    },
    ["windows-amd64"] = {
        name = "aqt-windows-amd64.exe",
        sha256 = "5a4c75fa5c4898bd5ad971efb62cb46341ad8156f1a4e6cf19b751f999eed946",
    },
    ["windows-arm64"] = {
        name = "aqt-windows-arm64.exe",
        sha256 = "a95ce0957d959cc2293adba5dc02b2faf404d1a72de03108376ccd2dd6dff52b",
    },
}

local function start(program, arguments)
    local shell = { program }
    for index = 1, #arguments - 1 do
        table.insert(shell, arguments[index])
    end
    return cmd.exec(arguments[#arguments], { shell = shell })
end

local function fetch(release, folder, program)
    -- math.random may start alike in every process; a table's address differs.
    local address = tostring({}):match("(%x+)$") or ""
    local partial = file.join_path(folder, os.time() .. "-" .. address .. "-" .. math.random(100000, 999999))
    log.info("downloading aqtinstall " .. M.version)
    local ok, why = pcall(function()
        local url = "https://github.com/omergoktas/aqtinstall/releases/download/v" .. M.version .. "/" .. release.name
        http.download_file({ url = url }, partial)
        checksum.verify(partial, "sha256:" .. release.sha256)
        if RUNTIME.osType ~= "windows" then
            start("chmod", { "755", partial })
        end
        -- Not file.move, which replaces a file: on Windows, another install's
        -- clean-up could then hit the program just as it gets its name.
        assert(os.rename(partial, program))
    end)
    os.remove(partial)
    if not ok and not file.exists(program) then
        error("cannot get aqtinstall " .. M.version .. ": " .. tostring(why), 0)
    end
end

local function program()
    local release = releases[RUNTIME.osType .. "-" .. RUNTIME.archType]
    if not release then
        error("aqtinstall has no build for " .. RUNTIME.osType .. " on " .. RUNTIME.archType, 0)
    end
    local folder = file.join_path(RUNTIME.pluginDirPath, "aqt")
    local name = "aqt-" .. M.version .. (RUNTIME.osType == "windows" and ".exe" or "")
    local path = file.join_path(folder, name)
    if not file.exists(path) then
        file.mkdir(folder)
        fetch(release, folder, path)
        for _, entry in ipairs(file.list(folder)) do
            if entry:match("([^/\\]+)$") ~= name then
                os.remove(entry)
            end
        end
    end
    return path
end

function M.run(arguments)
    local ok, out = pcall(start, program(), arguments)
    if ok then
        return out
    end
    local message = tostring(out):gsub("%s*stack traceback:.*$", "")
    message = message:match("ERROR%s*:%s*(.*)$") or message
    -- What follows is advice on aqtinstall's own command line.
    for _, advice in ipairs({ "%s*\n=+Suggested follow%-up.*$", "%s*\nusage: aqt.*$" }) do
        message = message:gsub(advice, "")
    end
    error(message, 0)
end

return M
