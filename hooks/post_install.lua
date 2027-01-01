-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

function PLUGIN:PostInstall(ctx)
    require("kits").update(ctx.rootPath, ctx.runtimeVersion, ctx.options or {})
end
