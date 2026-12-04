-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Reports whether the install holds every build and module the options ask
-- for, from the install's record and the builds' folders, with no network.
-- When it does not, mise runs PostInstall again on the same install, which
-- adds just what is missing.
function PLUGIN:MiseInstallSatisfied(ctx)
    local qt = require("qt")
    local options = ctx.options or {}
    local modules = qt.modules(options)
    local record = qt.read_record(ctx.path)
    for _, folder in ipairs(qt.builds(options)) do
        local lacks = qt.lacks(ctx.path, ctx.version, record, folder, modules)
        if not lacks then
            return { satisfied = false, reason = "missing the " .. folder .. " build" }
        elseif #lacks > 0 then
            return { satisfied = false, reason = folder .. " lacks " .. table.concat(lacks, ", ") }
        end
    end
    return { satisfied = true }
end
