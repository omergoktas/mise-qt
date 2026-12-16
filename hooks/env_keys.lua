-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- When builds are requested, hands on the version's folder as QT_HOME, with
-- forward slashes on every system, so a build is $QT_HOME/<folder>, and puts
-- the bin folder of each desktop build the options ask for on PATH; an
-- Android, iOS or WebAssembly build's programs are not for this machine.
-- Docs-only entries without builds export nothing. The name follows JAVA_HOME
-- and ANDROID_HOME. It is not QT_DIR, which CMake's
-- find_package(QT NAMES Qt6 Qt5) would read as a search path, nor
-- QT_ROOT_DIR, which install-qt-action sets to one build's folder.
function PLUGIN:EnvKeys(ctx)
    local file = require("file")
    local qt = require("qt")
    local ok, builds = pcall(qt.builds, ctx.options or {})
    if not ok or #builds == 0 then
        return {}
    end
    local version_dir = file.join_path(ctx.path, ctx.version)
    local keys = { { key = "QT_HOME", value = (version_dir:gsub("\\", "/")) } }
    for _, folder in ipairs(builds) do
        if qt.is_desktop(folder) then
            table.insert(keys, { key = "PATH", value = file.join_path(qt.build_dir(ctx.path, ctx.version, folder), "bin") })
        end
    end
    return keys
end
