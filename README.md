# mise-qt

A [mise](https://mise.jdx.dev) tool plugin that installs Qt's prebuilt builds, add-on modules and documentation with [aqtinstall](https://github.com/omergoktas/aqtinstall), laid out as Qt's own installer lays them out. Each Qt version is one install that all your projects share, and it holds exactly what they name: a build or a module that an entry adds comes, and one that no project names any more goes.

## Use

```toml
[plugins]
qt = "https://github.com/omergoktas/mise-qt/archive/<full commit SHA>.zip"

[tools.qt]
version = "6.12.1"
config_root = "{{config_root}}"
builds = ["macos", "android_arm64_v8a"]
modules = ["qtbase", "qtdeclarative", "qtimageformats"]
```

Pin the plugin by a full commit SHA, as above, so every machine runs the same plugin code; `mise.lock` records the version alone. The archive URL needs no git on the machine, which a `#<commit>` git URL does. mise keeps an installed plugin when its URL changes, so after moving the pin, run `mise plugins install --force qt <new URL>` on each machine.

The tool fits a task's own `tools` as well as `[tools]`. `[tool_alias]` names the version once, which keeps `mise prune` from taking it for unused, and a variable can hold the modules:

```toml
[tool_alias.qt.versions]
current = "6.12.1"

[vars]
qt_modules = "qtbase qtdeclarative qtimageformats"

[tasks.build-desktop]
tools.qt = { version = "current", config_root = "{{config_root}}", builds = ["macos"], modules = "{{ vars.qt_modules }}" }

[tasks.build-android]
tools.qt = { version = "current", config_root = "{{config_root}}", builds = ["macos", "android_arm64_v8a"], modules = "{{ vars.qt_modules }}" }
```

The first task to run installs its builds, and the other adds its own to the same install.

Where one task needs another that names the tool too, start it as a step, `run = [{ task = "build-desktop" }, "..."]`, and not through `depends`. With a `mise.lock`, mise (seen in 2026.12.21) loses the options of two entries in one run that write the version alike, and the plugin then finds no `config_root`, or the task runs without its builds.

## Options

A list may also be one string of names, separated by spaces or commas.

- **`config_root`** (required): always `"{{config_root}}"`, which mise replaces by the project's folder. It tells the plugin which project an entry belongs to.
- **`builds`:** the builds to install, by the folder Qt's installer puts each in:

  | System | Folders |
  | --- | --- |
  | macOS | `macos`, `ios_device`, `ios_simulator_arm64` |
  | Linux | `gcc_64`, `gcc_arm64` |
  | Windows | `msvc2022_64`, `msvc2022_arm64`, `llvm-mingw_64`, `mingw_64` |
  | Android, from any system | `android_arm64_v8a`, `android_x86_64`, `android_armv7`, `android_x86` |
  | WebAssembly | `wasm_singlethread`, `wasm_multithread` |

  An Android, iOS or WebAssembly build runs its tools from a desktop build of the same version, so name that one beside it.
- **`modules`** (required with `builds`): the parts of each build, those of Qt itself, such as `qtbase`, `qtdeclarative`, `qtsvg`, `qttools` and `qttranslations`, as much as an add-on, such as `qtimageformats`. `qtbase` has to be among them. A part goes to every build of the entry that has it, so `icu` and `qtwayland`, which only Linux's builds have, may stand beside an Android build. A Linux build needs `icu` as well: without it, not even its `qmake` starts. An extension may name its version, such as `qtpdf@6.140.0`; without one, the newest comes. `"all"` names every part, the debug information included. A name that none of the builds has stops the install, and the error lists the names there are.
- **`docs`:** the documentation of the version, with or without `builds`. `true` names all there is, that of the add-ons included. A list, such as `["qtcore", "qtquick"]`, names that of single modules, and `qdoc`'s shared settings, `qt5`, come with it. Here too an unknown name lists those there are.
- **`host_folder`:** the desktop build that an Android, iOS or WebAssembly build runs its tools from, one that `builds` names. Left out, it is the first desktop build in `builds`.

## What Comes and What Goes

Whenever mise checks the tool, at `mise install`, `mise run` and `mise exec`, the plugin compares what the install holds with what the projects name, without the network, and mise runs the install step again when the two differ:

- **What the entry at hand names comes:** a missing build, a missing part, one whose install was stopped or whose `bin` folder is gone, and an Android, iOS or WebAssembly build that was set up for another desktop build.
- **What no project names any more goes,** at the next check of any project: a part, a whole build, or documentation. A part leaves every build at once.
- **A project counts from its first check on.** The install notes for each project, and for each `MISE_ENV` it was run with, what its `[tools]` and all of its tasks name, reads that again whenever one of the project's config files has changed, and forgets the project once its folder is gone. So a branch that names other modules costs a removal and an install each time you switch, though no download: aqtinstall keeps its archives. An entry on the command line, `mise exec "qt[builds=...,modules=...]@6.12.1"`, takes its `config_root` from the `[tools]` of the project or of the global mise file, and counts until that file changes. The same goes for what only `mise -E` or a variable of your shell names, since another project's command knows neither. `MISE_ENV` is remembered, so use that in place of `-E`.
- **Where something cannot be done, the command fails with the reason,** and again at the next one, after everything else is done. An unknown name, or a task whose entry lacks `config_root`, stops it before anything changes.

`mise uninstall qt@<version>` or `mise prune` removes a version whole.

Two versions of one extension do not fit into one build. Where two projects name different ones, each check brings the version its own project names, so better name the same.

## Betas

Qt's online repository lists a beta under the number of the release it leads to. This plugin lists it under its real name, such as `6.13.0-beta1`, so that `mise outdated` and `latest` leave it out; `mise ls-remote qt --prerelease` shows it. On the disk its folder is `6.13.0`. Each beta replaces the one before it on Qt's server, and the release replaces the last, so an entry that names an old one gets an error in place of another version than it names. What is installed stays.

## Layout

Every build lies in `<install folder>/<version>/<folder>`, as Qt's own installer has it, so an Android, iOS or WebAssembly build finds its desktop build beside it. The documentation lies in `<install folder>/Docs/Qt-<version>`, and every build names it: `qmake -query QT_INSTALL_DOCS` answers that folder, and the build's own `doc` folder while there is none. The plugin's own notes are `.mise-qt.json` and `.needs` in the install folder.

## What It Hands On

An entry with `builds` sets these, and one with `docs` alone sets nothing:

- **`QT_HOME`:** the version's folder, which holds its builds, with forward slashes on every system. CMake takes `$QT_HOME/<folder>` as `CMAKE_PREFIX_PATH` or `QT_HOST_PATH`, and `$QT_HOME/<folder>/lib/cmake/Qt6/qt.toolchain.cmake` as an Android or iOS build's toolchain file. The name follows `JAVA_HOME` and `ANDROID_HOME`; `QT_DIR` would steer CMake's `find_package(QT NAMES Qt6 Qt5)`, which reads an environment `<PackageName>_DIR`.
- **`PATH`:** the `bin` folder of each desktop build the entry names. The programs of the other builds are not for this machine, so they stay off `PATH`.

## aqtinstall

On first use the plugin downloads the standalone `aqtinstall` it was written for, `5.0.1`, into its own folder, `aqt`, and checks it against the SHA-256 it carries for each system. `aqtinstall` checks every Qt archive against Qt's own checksums, patches the installed Qt as Qt's Maintenance Tool does, and keeps the archives in the plugin's cache folder by Qt version, so that nothing is downloaded twice; `mise cache clear` empties it.

## Requirements

mise 2026.12.21 or newer, on Linux, macOS or Windows, AMD64 or ARM64. It has to be on `PATH`, since the plugin asks it what your projects name.

## Testing

Link the working copy in an isolated mise environment so it cannot touch your live setup:

```sh
export MISE_DATA_DIR=$(mktemp -d) MISE_CACHE_DIR=$(mktemp -d) MISE_CONFIG_DIR=$(mktemp -d) MISE_SHIMS_DIR=$(mktemp -d)
mise plugins link qt .
mise ls-remote qt
printf '[tools]\nqt = { version = "6.12.1", config_root = "{{config_root}}", builds = ["macos"], modules = ["qtbase"] }\n' > mise.toml
mise install && mise exec -- qmake -query QT_VERSION
```

## License

MIT
