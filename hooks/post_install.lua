-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Installs the builds and modules the options ask for that the install
-- lacks, desktop builds first, each with aqtinstall into <install>/<version>,
-- where Qt's own installer puts them, and then the documentation asked for,
-- into <install>/Docs/Qt-<version>. mise runs this hook for a new install,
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

    local docs = qt.docs(options)
    if docs and qt.lacks_docs(root, version, record, docs, modules) then
        -- What the install has and what is asked for, as with the modules.
        local had = type(record.docs) == "table" and record.docs or {}
        local archives = (docs == "all" or had.archives == "all") and "all" or qt.union(had.archives, docs)
        local wanted = qt.union(had.modules, modules)
        local host = qt.listing_host()
        local arguments = { "install-doc", host, version, "--outputdir", root }
        if RUNTIME.cacheDirPath then
            table.insert(arguments, "--keep")
            table.insert(arguments, "--archive-dest")
            table.insert(arguments, file.join_path(RUNTIME.cacheDirPath, "archives", version))
        end
        if archives ~= "all" then
            -- Check archive names up front so an unknown one stops before anything runs.
            local known, unknown = {}, {}
            for name in aqt.run(aqt.program(root), { "list-doc", host, version }):gmatch("%S+") do
                known[name] = true
            end
            for _, archive in ipairs(archives) do
                if not known[archive] then
                    table.insert(unknown, archive)
                end
            end
            if #unknown > 0 then
                error(
                    "Qt " .. version .. "'s documentation has no archive named " .. table.concat(unknown, ", ")
                        .. "; `aqt list-doc " .. host .. " " .. version .. "` lists them",
                    0
                )
            end
            table.insert(arguments, "--archives")
            for _, archive in ipairs(archives) do
                table.insert(arguments, archive)
            end
        end
        -- Not every module has documentation of its own, and aqt stops at
        -- one that has none, so it is asked which have.
        local documented, with_docs = {}, {}
        for name in aqt.run(aqt.program(root), { "list-doc", host, version, "--modules" }):gmatch("%S+") do
            documented[name] = true
        end
        for _, module in ipairs(wanted) do
            if module == "all" then
                with_docs = { "all" }
                break
            elseif documented[module] then
                table.insert(with_docs, module)
            end
        end
        if #with_docs > 0 then
            table.insert(arguments, "--modules")
            for _, module in ipairs(with_docs) do
                table.insert(arguments, module)
            end
        end
        log.info("installing Qt " .. version .. "'s documentation")
        aqt.run(aqt.program(root), arguments)
        if not file.exists(qt.docs_dir(root, version)) then
            error("aqt finished, but " .. qt.docs_dir(root, version) .. " is missing", 0)
        end
        record.docs = { archives = archives, modules = wanted }
        record.aqtinstall = aqt.version
        qt.write_record(root, record)
    end
end
