-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Hands mise no download: PostInstall installs the builds with aqtinstall.
-- mise also calls this hook for other platforms while it locks, so it looks
-- at nothing.
function PLUGIN:PreInstall(ctx)
    return { version = ctx.version }
end
