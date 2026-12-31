# Contribution guide

There are many ways to contribute to this project.
Thanks to everyone who has contributed!
If you have any questions, please contact me at [contact@linwood.dev](mailto:contact@linwood.dev).

There is a matrix server for this project [here](https://linwood.dev/matrix) and a discord server [here](https://discord.linwood.dev).

Please follow the [Code of Conduct](https://setonix.world/community/code-of-conduct/).

## Give feedback

The best way to give feedback is to open an issue on GitHub.
Please report any bug you find [here](https://github.com/LinwoodDev/Setonix/issues/new?assignees=CodeDoctorDE&labels=bug%2Ctriage&template=bug_report.yml&title=%5BBug%5D%3A+).

If you have a feature that you would like to see added, please open an issue [here](https://github.com/LinwoodDev/Setonix/issues/new?assignees=CodeDoctorDE&labels=enhancement%2Ctriage&template=feature_request.yml&title=%5BFeature+request%5D%3A+).

## Test nightly builds

Nightly builds are not production ready and need to be tested.
Please report any bugs in the github issues section.

Read more about it [here](https://setonix.world/community/nightly/).

## Write documentation

Documentation is important for users to understand the program and its features.
The documentation is written in markdown, a simple markup language. It can be found in the `docs` folder.

To start, please install [pnpm](https://pnpm.io/installation).

Get started by running:

```bash
cd docs
pnpm install
pnpm start
```

Feature guides live in `docs/src/content/docs/docs/v1/`. Register new pages in the sidebar in `docs/astro.config.mjs`, link related guides, and run `pnpm build` from `docs` before submitting changes. See `docs/README.md` for the documentation workflow.

Fork the project and create a pull request to add your documentation to the `develop` branch.

## Translate

Crowdin is a service that allows you to translate the documentation and the app.
Ask in the [Setonix community](https://setonix.world/community/) about current translation work.
If you have a new language to add, please contact me.

## Project layout and development

The repository contains five Dart packages: `app` (Flutter client), `api`
(shared models and protocol), `plugin` (Dart/Rust bridge), `server` (game
server), and `tools` (generation and release scripts). `docs` and `servers`
are separate Astro projects, each with its own pnpm manifest and lockfile.

Use the Flutter version in `app/pubspec.yaml`, the Rust toolchain pinned at
the repository root, and each website's pinned `packageManager` version.
On Linux, install the Flutter desktop build dependencies, `libsecret-1-dev`
and `libjsoncpp-dev`. Native window support also needs `pkg-config`,
`libgtk-3-dev`, `libx11-dev` and `libxi-dev` for builds and Flutter tests.
On Windows, install the Visual Studio build tools with ATL and follow the
symlink instructions below.

From the repository root, generate the core pack and start the client.

```bash
dart pub get -C tools
dart run tools/generate.dart
cd app
flutter pub get
flutter run
```

CI checks formatting, strict analysis, generated files, Flutter tests in
`app`, Dart tests in `api` and `server`, and the Rust plugin. When changing
models, run `dart run build_runner build` in each affected package and
format its generated files before committing.

Fork the project and create a pull request to add your code to the `develop` branch.

## Snap packaging

The [Snap workflow](.github/workflows/snap.yml) builds x86_64 and ARM64
packages independently of the other release jobs. Run it manually to test
both architectures without publishing. Download the packages from the
workflow artifacts.

The workflow copies [the manifest](app/snapcraft.yaml) into `snap/` at the
repository root so Snapcraft can access the shared packages and tools.
It uses production branding on `main`, `stable` and stable version tags.
Other refs use nightly branding.

## Build and release checks

The existing build workflow uses shared helpers from dart_pkgs/packages/generate_leap.
From the repository root, prepare inputs once, then build without network access
or compare two clean builds:

```bash
dart pub get -C tools --enforce-lockfile
dart tools/build_offline.dart prepare --platform windows --flavor production --unsigned
dart tools/build_offline.dart build --platform windows
dart tools/build_offline.dart verify --platform windows
```

The same commands support android, linux, macos, ios, web and server on their
required hosts. Reports are written under .offline-build/<platform>/reproducibility.
Comparisons cover raw artifacts and portable archives; signing and store installers
need separate validation. Android APK comparison with F-Droid also requires a
published release built from the same inputs. The packaging recipe belongs in
the fdroiddata GitLab merge request, linked to [the existing request](https://gitlab.com/fdroid/rfp/-/issues/2915).

## Windows development


This repository contains symbolic links, including the Rust toolchain file used by the Setonix plugin. On Windows, Git may check out symbolic links as plain text files when symbolic link support is disabled. This can cause the Flutter Windows build to fail because `plugin/rust/rust-toolchain.toml` is read as link text instead of as a real symbolic link.

Before cloning the repository on Windows, enable symbolic link support in Git:

```powershell
git config --global core.symlinks true
```

Then clone the repository again:

```powershell
git clone <repository-url>
```

If the repository was already cloned, enable symbolic links locally and restore the symlink:

```powershell
git config core.symlinks true
git restore --source=HEAD --staged --worktree plugin/rust/rust-toolchain.toml
```

If the file is still restored as plain text, remove it and check it out again:

```powershell
Remove-Item plugin\rust\rust-toolchain.toml
git checkout -f HEAD -- plugin/rust/rust-toolchain.toml
```

You can verify that Git created a real symbolic link with:

```powershell
Get-Item plugin\rust\rust-toolchain.toml | Format-List LinkType,Target,FullName
```

The `LinkType` should be `SymbolicLink`.

If Windows does not allow creating symbolic links, enable Developer Mode in Windows settings or run the terminal as Administrator.
