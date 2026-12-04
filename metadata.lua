-- mise-qt, https://github.com/omergoktas/mise-qt
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- A mise backend plugin that installs Qt's prebuilt builds, each as a tool
-- of its own named by the build's folder, such as qt:macos or
-- qt:android_arm64_v8a, with aqtinstall.
PLUGIN = {
    name = "qt",
    version = "1.0.0",
    description = "Install Qt's prebuilt builds, each as a tool of its own, with aqtinstall",
    homepage = "https://github.com/omergoktas/mise-qt",
    license = "MIT",
}
