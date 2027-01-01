-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

function PLUGIN:EnvKeys(ctx)
    local file = require("file")
    local needs = require("needs")
    local qt = require("qt")
    local builds = needs.names((ctx.options or {}).builds)
    if #builds == 0 then
        return {}
    end
    local home = qt.version_dir(ctx.path, ctx.version):gsub("\\", "/")
    local keys = { { key = "QT_HOME", value = home } }
    for _, build in ipairs(builds) do
        if qt.is_desktop(build) then
            table.insert(keys, { key = "PATH", value = file.join_path(qt.folder(ctx.path, ctx.version, build), "bin") })
        end
    end
    return keys
end
