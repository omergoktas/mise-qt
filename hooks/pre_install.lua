-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

function PLUGIN:PreInstall(ctx)
    return { version = ctx.version }
end
