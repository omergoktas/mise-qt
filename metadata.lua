-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- A mise tool plugin that installs Qt's prebuilt builds with aqtinstall: one
-- qt tool per Qt version, whose builds, add-on modules and documentation its
-- options name, laid out as Qt's own installer lays them out.
PLUGIN = {
    name = "qt",
    version = "4.1.1",
    description = "Install Qt's prebuilt builds, modules and documentation with aqtinstall, in Qt's own layout",
    homepage = "https://github.com/omergoktas/mise-qt",
    license = "MIT",
    -- PreInstall returns no URL: PostInstall installs with aqtinstall, which
    -- checks every archive against Qt's own checksums, so `mise install
    -- --locked` needs no URL in mise.lock.
    downloads = false,
}
