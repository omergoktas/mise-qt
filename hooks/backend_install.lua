-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Installs one Qt build, with its add-on modules, into the tool's install
-- folder, laid out as Qt's own installer lays it out, <version>/<folder>.
-- aqt checks every archive against Qt's Updates.xml, and keeps it in the
-- plugin's cache folder, so a later install of the same build, such as one
-- with another module, takes it from there instead of downloading it again.
function PLUGIN:BackendInstall(ctx)
    local aqt = require("aqt")
    local file = require("file")
    local log = require("log")
    local qt = require("qt")
    local folder, version = ctx.tool, ctx.version
    local modules = qt.modules(ctx.options)
    local arguments = {
        "install-qt",
        folder,
        qt.target(folder),
        version,
        "--outputdir",
        ctx.install_path,
    }
    if RUNTIME.cacheDirPath then
        -- Qt names an archive without its version, so each version keeps
        -- its archives in a folder of its own.
        table.insert(arguments, "--keep")
        table.insert(arguments, "--archive-dest")
        table.insert(arguments, file.join_path(RUNTIME.cacheDirPath, "archives", version))
    end
    if #modules > 0 then
        table.insert(arguments, "--modules")
        for _, module in ipairs(modules) do
            table.insert(arguments, module)
        end
    end
    local host_folder = nil
    if not qt.is_desktop(folder) then
        -- An Android, iOS or WebAssembly build runs its qmake and qtpaths
        -- through a desktop build, whose folder aqt writes into its scripts.
        host_folder = qt.host_folder(ctx.options)
        table.insert(arguments, "--host-folder")
        table.insert(arguments, host_folder)
    end
    log.info("installing Qt " .. version .. "'s " .. folder .. " build" .. (#modules > 0 and (" with " .. table.concat(modules, ", ")) or ""))
    aqt.run(aqt.program(ctx.download_path), arguments)
    local build = qt.build_dir(ctx.install_path, version, folder)
    if not file.exists(file.join_path(build, "bin")) then
        error("aqt finished, but " .. build .. " has no bin folder", 0)
    end
    if host_folder then
        local host_build = qt.find_host_build(host_folder, version)
        if host_build then
            qt.link_host_build(ctx.install_path, version, host_folder, host_build)
        else
            log.warn(
                "no desktop build qt:" .. host_folder .. "@" .. version .. " is installed, so this build's qmake "
                    .. "and qtpaths cannot run; install it, then run: mise install --force qt:" .. folder .. "@" .. version
            )
        end
    end
    qt.write_program(ctx.install_path, folder, build)
    qt.write_record(ctx.install_path, {
        folder = folder,
        version = version,
        modules = modules,
        host_folder = host_folder,
        aqtinstall = aqt.version,
    })
    return {}
end
