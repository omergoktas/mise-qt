-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Reports whether the install holds every build and module and the
-- documentation the options ask for, from the install's record and its
-- folders, with no network.
-- When it does not, mise runs PostInstall again on the same install, which
-- adds just what is missing.
function PLUGIN:MiseInstallSatisfied(ctx)
    local qt = require("qt")
    local ok, result = pcall(function()
        local options = ctx.options or {}
        local modules = qt.modules(options)
        local record = qt.read_record(ctx.path)
        local builds = qt.builds(options)
        local host = qt.host_folder(options, builds)
        for _, folder in ipairs(builds) do
            local lacks = qt.lacks(ctx.path, ctx.version, record, folder, modules)
            if not lacks then
                return { satisfied = false, reason = "missing the " .. folder .. " build" }
            elseif #lacks > 0 then
                return { satisfied = false, reason = folder .. " lacks " .. table.concat(lacks, ", ") }
            elseif qt.needs_host(record, folder, host) then
                return { satisfied = false, reason = folder .. " was set up for " .. record.hosts[folder] .. ", not " .. host }
            end
        end
        local docs = qt.docs(options)
        if docs and qt.lacks_docs(ctx.path, ctx.version, record, docs, modules) then
            return { satisfied = false, reason = "missing documentation" }
        end
        return { satisfied = true }
    end)
    if not ok then
        -- mise treats a throwing MiseInstallSatisfied hook as satisfied, so
        -- hand invalid options to PostInstall to fail the install cleanly.
        return { satisfied = false, reason = tostring(result) }
    end
    return result
end
