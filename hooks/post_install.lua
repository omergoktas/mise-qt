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
    local builds = qt.builds(options)
    local host = qt.host_folder(options, builds)
    for _, folder in ipairs(builds) do
        local lacks = qt.lacks(root, version, record, folder, modules)
        local rehost = qt.needs_host(record, folder, host)
        if not lacks or #lacks > 0 or rehost then
            -- The build's modules: those it has and those asked for, so an
            -- install for one task never drops another task's module.
            local wanted = qt.union(record.builds[folder], modules)
            for _, module in ipairs(wanted) do
                if module == "all" then
                    wanted = { "all" }
                    break
                end
            end
            local target = qt.target(folder)
            local bin = file.join_path(qt.build_dir(root, version, folder), "bin")
            local arguments = { "install-qt", folder, target, version, "--outputdir", root }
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
                table.insert(arguments, host)
            end
            if lacks and #lacks == 0 then
                log.info("setting Qt " .. version .. "'s " .. folder .. " build up for " .. host)
            else
                log.info(
                    (lacks and ("adding " .. table.concat(lacks, ", ") .. " to") or "installing")
                        .. " Qt " .. version .. "'s " .. folder .. " build"
                )
            end
            if not file.exists(bin) and file.exists(file.join_path(root, ".aqtinstall")) then
                -- aqt skips every archive whose record's sample files outlive bin, so it forgets the build first.
                pcall(aqt.run, aqt.program(root), { "uninstall-qt", folder, target, version, "--outputdir", root })
            end
            aqt.run(aqt.program(root), arguments)
            if not file.exists(bin) then
                error("aqt finished, but " .. qt.build_dir(root, version, folder) .. " has no bin folder", 0)
            end
            -- Recorded after each build, so a later failure keeps what
            -- finished.
            record.builds[folder] = wanted
            if not qt.is_desktop(folder) then
                record.hosts[folder] = host
            end
            record.aqtinstall = aqt.version
            qt.write_record(root, record)
        end
    end

    local docs = qt.docs(options)
    if docs and qt.lacks_docs(root, version, record, docs, modules) then
        -- What the install has and what is asked for, as with the modules.
        local had = type(record.docs) == "table" and record.docs or {}
        local host = qt.listing_host()
        local arguments = { "install-doc", host, version, "--outputdir", root }
        if RUNTIME.cacheDirPath then
            table.insert(arguments, "--keep")
            table.insert(arguments, "--archive-dest")
            table.insert(arguments, file.join_path(RUNTIME.cacheDirPath, "archives", version))
        end
        -- Not every add-on module has documentation of its own, and aqt stops
        -- at one that has none, so it is asked which have when specific module
        -- names are needed.
        local documented = nil
        local function load_documented()
            if not documented then
                documented = {}
                for name in aqt.run(aqt.program(root), { "list-doc", host, version, "--modules" }):gmatch("%S+") do
                    documented[name] = true
                end
            end
            return documented
        end
        local archives, wanted, done = nil, nil, had.named
        if docs == "all" then
            archives, wanted = "all", { "all" }
        elseif docs == true then
            archives, wanted = "all", qt.union(had.modules, modules)
        else
            done = qt.union(had.named, docs)
            local add_ons = load_documented()
            local base = {}
            for name in aqt.run(aqt.program(root), { "list-doc", host, version }):gmatch("%S+") do
                base[name] = true
            end
            local installs = {}
            for _, module in ipairs(modules) do
                installs[module] = true
            end
            local listed, named, unknown, uninstalled = { "qt5" }, {}, {}, {}
            for _, name in ipairs(docs) do
                if base[name] then
                    table.insert(listed, name)
                elseif add_ons[name] and (#builds == 0 or installs[name] or installs.all) then
                    table.insert(named, name)
                elseif add_ons[name] then
                    table.insert(uninstalled, name)
                else
                    table.insert(unknown, name)
                end
            end
            if #unknown > 0 then
                error(
                    "Qt " .. version .. " has no documentation for " .. table.concat(unknown, ", ")
                        .. "; `aqt list-doc " .. host .. " " .. version .. "` lists Qt's own modules,"
                        .. " and with `--modules` the add-ons",
                    0
                )
            end
            if #uninstalled > 0 then
                error("docs names " .. table.concat(uninstalled, ", ") .. ", which modules does not install", 0)
            end
            archives = had.archives == "all" and "all" or qt.union(had.archives, listed)
            wanted = qt.union(had.modules, named)
        end
        if archives ~= "all" then
            -- install-doc installs every archive of Qt's own documentation
            -- unless told which, so qt5, qdoc's shared settings, always is.
            table.insert(arguments, "--archives")
            for _, archive in ipairs(archives) do
                table.insert(arguments, archive)
            end
        end
        local with_docs = {}
        local all_modules = false
        for _, module in ipairs(wanted) do
            if module == "all" then
                all_modules = true
                break
            end
        end
        if all_modules then
            wanted = { "all" }
            with_docs = { "all" }
        elseif #wanted > 0 then
            local add_ons = load_documented()
            for _, module in ipairs(wanted) do
                if add_ons[module] then
                    table.insert(with_docs, module)
                end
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
        record.docs = { archives = archives, modules = wanted, named = done }
        record.aqtinstall = aqt.version
        qt.write_record(root, record)
    end
end
