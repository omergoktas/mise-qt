# mise-qt

A [mise](https://mise.jdx.dev) tool plugin that installs Qt's prebuilt builds and add-on modules with [aqtinstall](https://github.com/omergoktas/aqtinstall): one `qt` tool per Qt version, whose `builds`, `modules` and `docs` options say what to install, laid out as Qt's own installer lays them out. A build is installed when a tool entry first asks for it, and stays: entries that ask for different builds share one install, which gains what each lacks.

## Use

```toml
[plugins]
qt = "https://github.com/omergoktas/mise-qt/archive/<full commit SHA>.zip"

[tools]
qt = { version = "6.12.1", builds = ["host", "android_arm64_v8a"], modules = ["qtimageformats", "qttasktree"] }
```

Pin the plugin by a full commit SHA, as above, so every machine runs the same plugin code; `mise.lock` records the version alone. The archive URL needs no git on the machine, which a `#<commit>` git URL does. mise keeps an installed plugin when its URL changes, so after moving the pin, run `mise plugins install --force qt <new URL>` on each machine.

The tool fits a task's own `tools` as well as `[tools]`. Use `[tool_alias]` to define the version and shared modules once so every task stays short and `mise prune` keeps tracking the version:

```toml
[tool_alias.qt]
backend = "vfox:qt[modules=qtimageformats qttasktree]"

[tool_alias.qt.versions]
current = "6.12.1"

[tasks.build-desktop]
tools.qt = "current"

[tasks.build-android]
tools.qt = { version = "current", builds = ["host", "android_arm64_v8a"] }
```

The first task to run installs its builds, and the other adds its own to the same install.

## Options

- **`builds`:** the builds to install, by the folder Qt's installer puts each in (defaults to `["host"]` when omitted):

  | System | Folders |
  | --- | --- |
  | Any desktop host | `host` (resolves to `macos`, `gcc_64`, `gcc_arm64`, `msvc2022_64`, or `msvc2022_arm64`) |
  | macOS | `macos`, `ios_device`, `ios_simulator_arm64` |
  | Linux | `gcc_64`, `gcc_arm64` |
  | Windows | `msvc2022_64`, `msvc2022_arm64`, `llvm-mingw_64`, `mingw_64` |
  | Android, from any system | `android_arm64_v8a`, `android_x86_64`, `android_armv7`, `android_x86` |
  | WebAssembly | `wasm_singlethread`, `wasm_multithread` |

  An Android, iOS or WebAssembly build runs its tools through a desktop build of the same version, so name `"host"` (or an explicit desktop build) alongside it.
- **`modules`:** the add-on modules, a list or one string of names separated by spaces or commas, such as `"qtimageformats qttasktree"`. aqtinstall lists a build's modules with `aqt list-qt <host> <target> --modules <version> <arch>`.
- **`docs`:** the documentation of the version. `true` installs all of Qt's own, about 100 MB to download: for every module of a Qt build its pages, its `.index` file, which `qdoc` reads to link into that module, and its `.qch` help file, with `qdoc`'s shared settings. With `true`, the documentation of each module in `modules` comes with it, where the module has one, and that of every module when `modules` is `"all"`. A list or one string of module names, such as `"qtcore qtquick qtimageformats"`, installs the documentation of those modules alone: Qt's own modules as `aqt list-doc <host> <version>` names them, and add-on modules as `aqt list-doc <host> <version> --modules` names them, each of which must also be in `modules`. `qdoc`'s shared settings, the `qt5` archive, come with any list. A name that fits neither stops the install. Left out, no documentation is installed.
- **`host_folder`:** the desktop build an Android, iOS or WebAssembly build runs its tools from. Defaults to a desktop build listed in `builds` (preferring this machine's default desktop build), or else this machine's default desktop build (`macos`, `gcc_64`, `gcc_arm64`, `msvc2022_64`, or `msvc2022_arm64`).

## Layout and Repair

Every build of a version lies in one install folder, as `<install folder>/<version>/<folder>`, matching Qt's own installer layout so a cross-compiled build's `qmake` and `qtpaths` find their desktop build beside them. The documentation lies beside the version's folder, in `<install folder>/Docs/Qt-<version>`, and every build of the version then names it: `qmake -query QT_INSTALL_DOCS` answers that folder, and a build's own `doc` folder while no documentation is installed. Whenever mise decides whether the tool needs installing, the plugin compares what its options ask for with what the install holds, from its `.mise-qt.json` record and the builds' folders, with no network. When a build, a module or documentation is missing, or an Android, iOS or WebAssembly build was set up for another desktop build than `host_folder` now names, mise runs the install step again on the same folder, which adds just what is missing and sets such a build up anew. A record that cannot be read counts as empty, and the next install writes it again. Nothing is ever removed in place; `mise uninstall qt@<version>` or `mise prune` removes all builds of that version at once.

## What It Hands On

- **`QT_HOME`:** the version's folder, which holds its builds, with forward slashes on every system, so a build is `$QT_HOME/<folder>`. CMake takes `$QT_HOME/<folder>` as `CMAKE_PREFIX_PATH` or `QT_HOST_PATH`, or a mobile build's toolchain file, `$QT_HOME/<folder>/lib/cmake/Qt6/qt.toolchain.cmake`. The name follows `JAVA_HOME` and `ANDROID_HOME`; `QT_DIR` would steer CMake's `find_package(QT NAMES Qt6 Qt5)`, which reads an environment `<PackageName>_DIR`.
- **`PATH`:** the `bin` folder of each desktop build the options name. An Android, iOS or WebAssembly build's programs are not for this machine, so they stay off `PATH`.

## aqtinstall

The plugin downloads the standalone `aqtinstall` release it was written for (`4.6.0`) into its cache folder on first use, checks it against the SHA-256 the plugin carries for each system, and removes older versions' programs from the cache once it is in place. A project never names `aqtinstall`. `aqtinstall` checks every Qt archive against Qt's `Updates.xml`, patches the installed Qt as Qt's Maintenance Tool does, and keeps verified archives in the same cache folder by Qt version so a reinstall downloads nothing it already has; `mise cache clear` empties it.

## Requirements

mise 2026.12.2 or newer, whose `cmd.exec` takes the `shell` option that the plugin starts its programs with, on Linux, macOS, or Windows (AMD64 and ARM64).

## Testing

Link the working copy in an isolated mise environment so it cannot touch your live setup:

```sh
export MISE_DATA_DIR=$(mktemp -d) MISE_CACHE_DIR=$(mktemp -d) MISE_CONFIG_DIR=$(mktemp -d) MISE_SHIMS_DIR=$(mktemp -d)
mise plugins link qt .
mise ls-remote qt
printf '[tools]\nqt = "6.12.1"\n' > mise.toml
mise install && mise exec -- qmake -query QT_VERSION
```

## License

MIT
