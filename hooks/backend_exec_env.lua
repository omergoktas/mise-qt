-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Hands on an installed build's folder as QT_<FOLDER>_DIR, such as
-- QT_MACOS_DIR, with forward slashes on every system, puts the install's own
-- bin, which holds qt-<folder>-dir, on PATH, and a desktop build's bin folder
-- after it; an Android, iOS or WebAssembly build's programs are not for this
-- machine. Warns when the install lacks a module the tool's options now ask
-- for, since mise reinstalls a tool only when told to.
function PLUGIN:BackendExecEnv(ctx)
    local file = require("file")
    local log = require("log")
    local qt = require("qt")
    local folder = ctx.tool
    local build = qt.build_dir(ctx.install_path, ctx.version, folder)
    local env_vars = {
        { key = qt.variable(folder), value = (build:gsub("\\", "/")) },
        { key = "PATH", value = file.join_path(ctx.install_path, "bin") },
    }
    if qt.is_desktop(folder) then
        table.insert(env_vars, { key = "PATH", value = file.join_path(build, "bin") })
    end
    local record = qt.read_record(ctx.install_path)
    if record then
        local has = {}
        for _, module in ipairs(record.modules or {}) do
            has[module] = true
        end
        local lacks = {}
        for _, module in ipairs(qt.modules(ctx.options)) do
            if not has[module] then
                table.insert(lacks, module)
            end
        end
        if #lacks > 0 then
            log.warn(
                "qt:" .. folder .. "@" .. ctx.version .. " lacks " .. table.concat(lacks, ", ")
                    .. "; install it again with: mise install --force qt:" .. folder .. "@" .. ctx.version
            )
        end
    end
    return { env_vars = env_vars }
end
