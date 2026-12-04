-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Lists the Qt versions that Qt's servers keep for a build, oldest first, as
-- `aqt list-qt` prints them.
function PLUGIN:BackendListVersions(ctx)
    local aqt = require("aqt")
    local qt = require("qt")
    local folder = ctx.tool
    local out = aqt.run(aqt.program(os.getenv("TEMP") or os.getenv("TMPDIR") or "/tmp"), {
        "list-qt",
        qt.listing_host(folder),
        qt.target(folder),
    })
    local versions = {}
    for version in out:gmatch("%d+%.%d+%.%d+") do
        table.insert(versions, version)
    end
    if #versions == 0 then
        error("Qt's servers list no version of the " .. folder .. " build", 0)
    end
    return { versions = versions }
end
