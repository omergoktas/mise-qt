-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Installs the builds and modules the options ask for that the install
-- lacks, desktop builds first, each with aqtinstall into <install>/<version>,
-- where Qt's own installer puts them. mise runs this hook for a new install,
-- and again on an existing one whenever MiseInstallSatisfied finds something
-- missing, so builds and modules accumulate as tasks ask for them. aqtinstall
-- skips every archive a build already has and checks each new one against
-- Qt's Updates.xml; the archives stay in the plugin's cache folder, so a
-- reinstall downloads nothing it has.
function PLUGIN:PostInstall(ctx)
    local aqt = require("aqt")
    local file = require("file")
    local log = require("log")
    local qt = require("qt")
    local root, version = ctx.rootPath, ctx.runtimeVersion
    local options = ctx.options or {}
    local modules = qt.modules(options)
    local record = qt.read_record(root)
    for _, folder in ipairs(qt.builds(options)) do
        local lacks = qt.lacks(root, version, record, folder, modules)
        if not lacks or #lacks > 0 then
            -- The build's modules: those it has and those asked for, so an
            -- install for one task never drops another task's module.
            local wanted, seen = {}, {}
            for _, list in ipairs({ record.builds[folder] or {}, modules }) do
                for _, module in ipairs(list) do
                    if not seen[module] then
                        seen[module] = true
                        table.insert(wanted, module)
                    end
                end
            end
            local arguments = { "install-qt", folder, qt.target(folder), version, "--outputdir", root }
            if RUNTIME.cacheDirPath then
                -- Qt names an archive without its version, so each version
                -- keeps its archives in a folder of its own.
                table.insert(arguments, "--keep")
                table.insert(arguments, "--archive-dest")
                table.insert(arguments, file.join_path(RUNTIME.cacheDirPath, "archives", version))
            end
            if #wanted > 0 then
                table.insert(arguments, "--modules")
                for _, module in ipairs(wanted) do
                    table.insert(arguments, module)
                end
            end
            if not qt.is_desktop(folder) then
                -- An Android, iOS or WebAssembly build runs its qmake and
                -- qtpaths through the desktop build beside it, whose folder
                -- aqt writes into its scripts.
                table.insert(arguments, "--host-folder")
                table.insert(arguments, qt.host_folder(options))
            end
            log.info(
                (lacks and ("adding " .. table.concat(lacks, ", ") .. " to") or "installing")
                    .. " Qt " .. version .. "'s " .. folder .. " build"
            )
            aqt.run(aqt.program(root), arguments)
            if not file.exists(file.join_path(qt.build_dir(root, version, folder), "bin")) then
                error("aqt finished, but " .. qt.build_dir(root, version, folder) .. " has no bin folder", 0)
            end
            -- Recorded after each build, so a later failure keeps what
            -- finished.
            record.builds[folder] = wanted
            record.aqtinstall = aqt.version
            qt.write_record(root, record)
        end
    end
end
