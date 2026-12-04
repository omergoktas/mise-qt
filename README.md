# mise-qt

A [mise](https://mise.jdx.dev) backend plugin that installs Qt's prebuilt builds, each as a tool of its own named by the build's folder, such as `qt:macos`, `qt:msvc2022_arm64` or `qt:android_arm64_v8a`. mise then installs, locks, lists, prunes and removes each build alone, and a project names only the builds it uses. The installing is done by [aqtinstall](https://github.com/omergoktas/aqtinstall), a fork that takes a build by its folder, resumes a cut-off install and checks every archive against Qt's `Updates.xml`.

## Use

```toml
[plugins]
qt = "https://github.com/omergoktas/mise-qt#<full commit SHA>"

[tools]
"qt:macos" = { version = "6.12.1", modules = "qtimageformats qttasktree" }
"qt:android_arm64_v8a" = { version = "6.12.1", modules = ["qtimageformats", "qttasktree"] }
```

Pin the plugin by a full commit SHA, as above, so every machine runs the same plugin code; `mise.lock` records each build's version alone.

## Builds

A tool's name is the folder Qt's own installer puts the build in:

| System | Folders |
| --- | --- |
| macOS | `macos`, `ios_device`, `ios_simulator_arm64` |
| Linux | `gcc_64`, `gcc_arm64` |
| Windows | `msvc2022_64`, `msvc2022_arm64`, `llvm-mingw_64`, `mingw_64` |
| Android, from any system | `android_arm64_v8a`, `android_x86_64`, `android_armv7`, `android_x86` |
| WebAssembly | `wasm_singlethread`, `wasm_multithread` |

`mise ls-remote qt:<folder>` lists the versions Qt's servers keep for it.

## Options

- **`modules`:** the add-on modules, a list or one string of names separated by spaces or commas, such as `"qtimageformats qttasktree"`. aqtinstall lists a build's modules with `aqt list-qt <host> <target> --modules <version> <arch>`.
- **`host_folder`:** the desktop build an Android, iOS or WebAssembly build runs its tools from. The default is this machine's usual one: `macos`, `gcc_64` or `gcc_arm64`, `msvc2022_64` or `msvc2022_arm64`.

A Qt build finds its modules only inside its own folder, so modules are an option of the build, never tools of their own. mise installs a version again only when told to, so after adding a module, run `mise install --force qt:<folder>@<version>`. The plugin warns when an install lacks a module its options name. The reinstall takes the archives it has already downloaded from its cache, so it fetches only the new module.

## What It Hands On

- **`QT_<FOLDER>_DIR`:** the build's folder, with forward slashes on every system, such as `QT_MACOS_DIR` or `QT_ANDROID_ARM64_V8A_DIR`. CMake takes it as `CMAKE_PREFIX_PATH`, as `QT_HOST_PATH` or, for a mobile build, through its toolchain file, `$QT_<FOLDER>_DIR/lib/cmake/Qt6/qt.toolchain.cmake`.
- **`PATH`:** the install's own `bin` folder, with `qt-<folder>-dir`, which prints the build's folder, and a desktop build's `bin` folder. An Android, iOS or WebAssembly build's programs are not for this machine, so they stay off `PATH`.

To install a build only when a kit needs it, make it lazy, waiting on its `qt-<folder>-dir`, since mise wants a program to wait on and a mobile build has none for this machine:

```toml
"qt:android_arm64_v8a" = { version = "6.12.1", lazy = true, lazy_bins = ["qt-android_arm64_v8a-dir"] }
```

Each build lies in its tool's own install folder, as `<install folder>/<version>/<folder>`. An Android, iOS or WebAssembly build runs its `qmake` and `qtpaths` through the desktop build of the same version, which its scripts look for beside it, as in Qt's own installer layout. So its install links the desktop build in there, as `<install folder>/<version>/<host_folder>`: a symbolic link, or on Windows a directory junction, which needs no administrator rights. Install the desktop build first, or install the mobile build again with `--force` afterwards; the install warns when it finds none. It finds the desktop build through its `qt-<folder>-dir` program or `mise where`. Removing the mobile build removes the link first, never the desktop build. Build a mobile build with CMake and `QT_HOST_PATH` set to the desktop build's `QT_<FOLDER>_DIR`.

## aqtinstall

The plugin downloads the aqtinstall release it was written for, 4.4.3, into its cache folder on first use, and checks it against the SHA-256 the plugin carries for each system. A project never names aqtinstall. The archives aqtinstall downloads stay in the same cache folder, by Qt version, so a reinstall downloads nothing it already has; `mise cache clear` empties it.

## Requirements

mise 2026.12.2 or newer, the version it was tested with, on Linux, macOS or Windows, each on AMD64 or ARM64.

## Testing

Link the working copy in a mise of its own, so it cannot replace a plugin you use:

```sh
export MISE_DATA_DIR=$(mktemp -d) MISE_CACHE_DIR=$(mktemp -d) MISE_CONFIG_DIR=$(mktemp -d)
mise plugins link qt .
mise ls-remote qt:macos
mise install qt:macos@6.12.1 && mise exec qt:macos@6.12.1 -- qmake -query QT_VERSION
```

## License

MIT
