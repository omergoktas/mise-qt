-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

function PLUGIN:Available(ctx)
    local versions = {}
    for _, version in ipairs(require("qt").versions()) do
        table.insert(versions, { version = version })
    end
    return versions
end
