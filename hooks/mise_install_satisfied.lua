-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

function PLUGIN:MiseInstallSatisfied(ctx)
    if require("needs").tells(ctx.path, ctx.options or {}) then
        return { satisfied = true }
    end
    local ok, due = pcall(require("kits").due, ctx.path, ctx.version, ctx.options or {})
    -- mise takes a failing check for a yes, so a failure is a reason too.
    return { satisfied = ok and due == nil, reason = due and tostring(due) or nil }
end
