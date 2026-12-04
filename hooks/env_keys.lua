-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Hands on the version's folder, which holds its builds, as QT_VERSION_DIR,
-- with forward slashes on every system, so a build is
-- $QT_VERSION_DIR/<folder>, and puts the bin folder of each desktop build the
-- options ask for on PATH; an Android, iOS or WebAssembly build's programs
-- are not for this machine.
function PLUGIN:EnvKeys(ctx)
    local file = require("file")
    local qt = require("qt")
    local version_dir = file.join_path(ctx.path, ctx.version)
    local keys = { { key = "QT_VERSION_DIR", value = (version_dir:gsub("\\", "/")) } }
    local ok, builds = pcall(qt.builds, ctx.options or {})
    for _, folder in ipairs(ok and builds or {}) do
        if qt.is_desktop(folder) then
            table.insert(keys, { key = "PATH", value = file.join_path(qt.build_dir(ctx.path, ctx.version, folder), "bin") })
        end
    end
    return keys
end
