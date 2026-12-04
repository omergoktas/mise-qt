-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Lists the Qt versions that Qt's servers keep for this machine's desktop,
-- newest first, as `aqt list-qt` prints them, oldest first.
function PLUGIN:Available(ctx)
    local aqt = require("aqt")
    local qt = require("qt")
    local temp = os.getenv("TEMP") or os.getenv("TMPDIR") or "/tmp"
    local out = aqt.run(aqt.program(temp), { "list-qt", qt.listing_host(), "desktop" })
    local versions = {}
    for version in out:gmatch("%d+%.%d+%.%d+") do
        table.insert(versions, 1, { version = version })
    end
    if #versions == 0 then
        error("Qt's servers list no Qt version for " .. qt.listing_host(), 0)
    end
    return versions
end
