-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

local aqt = require("aqt")
local file = require("file")
local http = require("http")
local needs = require("needs")

local M = {}

-- The documentation, which counts as one more kit.
M.DOCS = "docs"

-- Qt 6.13.0-beta1 is 6.13.0 to aqtinstall and in Qt's own folders.
local function number(version)
    return version:match("^%d+%.%d+%.%d+") or version
end

local function target(kit)
    return kit:match("^android") or kit:match("^ios") or kit:match("^wasm") or "desktop"
end

function M.is_desktop(kit)
    return target(kit) == "desktop"
end

local function host()
    local own = ({ darwin = "mac", linux = "linux", windows = "windows" })[RUNTIME.osType]
    if not own then
        error("unsupported host OS: " .. tostring(RUNTIME.osType), 0)
    end
    return own .. (own ~= "mac" and RUNTIME.archType == "arm64" and "_arm64" or "")
end

function M.version_dir(root, version)
    return file.join_path(root, number(version))
end

function M.folder(root, version, kit)
    return kit == M.DOCS and file.join_path(root, "Docs", "Qt-" .. number(version))
        or file.join_path(M.version_dir(root, version), kit)
end

function M.is_there(root, version, kit)
    local folder = M.folder(root, version, kit)
    return file.exists(kit == M.DOCS and folder or file.join_path(folder, "bin"))
end

-- A page of Qt's server, or nil where there is none.
local function page(path)
    local url = "https://download.qt.io/" .. path
    -- Qt's server drops a kept connection after 5 s, and mise repeats no
    -- request that fails on one.
    local answer, why = http.try_get({ url = url, headers = { Connection = "close" } })
    if not answer then
        error(why, 0)
    elseif answer.status_code ~= 200 and answer.status_code ~= 404 then
        error(url .. " answered " .. answer.status_code, 0)
    end
    return answer.status_code == 200 and answer.body or nil
end

local function folder_of(kind, version)
    return kind .. "_releases/qt/" .. version:match("^%d+%.%d+") .. "/"
end

local function is_released(version)
    return page(folder_of("official", version) .. version .. "/") ~= nil
end

local function newest_beta(version)
    local newest, newest_stage, newest_count
    local pattern = '"' .. version:gsub("%.", "%%.") .. '%-(%a+)(%d*)/"'
    for stage, digits in (page(folder_of("development", version)) or ""):gmatch(pattern) do
        local count = tonumber(digits) or 0
        if not newest or stage > newest_stage or stage == newest_stage and count > newest_count then
            newest, newest_stage, newest_count = version .. "-" .. stage .. digits, stage, count
        end
    end
    return newest
end

-- aqtinstall names a beta like the release it leads to.
function M.versions()
    local listed = needs.names(aqt.run({ "list-qt", host(), "desktop" }))
    local result, is_release = {}, false
    for index = #listed, 1, -1 do
        is_release = is_release or is_released(listed[index])
        local version = is_release and listed[index] or newest_beta(listed[index])
        if version then
            table.insert(result, version)
        end
    end
    return result
end

-- On Qt's server, a new beta replaces the one before it, and the release the
-- last beta. An old release is in neither of the two folders.
function M.refuse_replaced(version)
    local release = number(version)
    local newest = is_released(release) and release or newest_beta(release)
    if version ~= (newest or release) then
        error("Qt " .. version .. " is no longer on Qt's server" .. (newest and ", which has " .. newest or ""), 0)
    end
end

local function listing(kit, version)
    if kit == M.DOCS then
        return { "list-doc", host(), number(version) }, {}, { "--modules" }
    end
    return { "list-qt", kit, target(kit) }, { "--archives", number(version) }, { "--modules", number(version) }
end

local function with(arguments, ...)
    local result = {}
    for _, more in ipairs({ arguments, ... }) do
        for _, argument in ipairs(more) do
            table.insert(result, argument)
        end
    end
    return result
end

-- Returns the names of a kit's parts, each with the option of aqtinstall that
-- takes it: archives for Qt's own and modules for an add-on.
function M.offers(kit, version)
    local offers = {}
    local list, own, add_ons = listing(kit, version)
    for option, arguments in pairs({ archives = own, modules = add_ons }) do
        for _, name in ipairs(needs.names(aqt.run(with(list, arguments)))) do
            offers[name] = option
        end
    end
    return offers
end

function M.install(root, version, kit, archives, modules, host_folder)
    local arguments = kit == M.DOCS and { "install-doc", host() } or { "install-qt", kit, target(kit) }
    arguments = with(arguments, { number(version), "--outputdir", root, "--archives" }, archives)
    if #modules > 0 then
        arguments = with(arguments, { "--modules" }, modules)
    end
    if host_folder then
        arguments = with(arguments, { "--host-folder", host_folder })
    end
    if RUNTIME.cacheDirPath then
        arguments = with(arguments, { "--keep", "--archive-dest", file.join_path(RUNTIME.cacheDirPath, "archives", version) })
    end
    aqt.run(arguments)
end

-- Without parts, the whole kit goes.
function M.uninstall(root, version, kit, parts)
    if file.exists(M.folder(root, version, kit)) then
        local arguments = kit == M.DOCS and { "uninstall-doc" } or { "uninstall-qt", kit, target(kit) }
        aqt.run(with(arguments, { number(version), "--outputdir", root }, parts and with({ "--modules" }, parts) or {}))
    end
end

return M
