-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Removes a mobile build's link to its desktop build before mise deletes the
-- install folder, so the deletion can never reach the desktop build. The
-- record of the install names the link, since the tool's options may be gone
-- by the time it is removed.
function PLUGIN:BackendUninstall(ctx)
    local qt = require("qt")
    local record = qt.read_record(ctx.install_path)
    if record and record.host_folder then
        qt.unlink_host_build(ctx.install_path, ctx.version, record.host_folder)
    end
end
