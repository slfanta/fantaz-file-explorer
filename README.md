# Fantaz File Explorer

Fantaz File Explorer is a Windows x64 file manager built on [Double Commander](https://github.com/doublecmd/doublecmd). Use two file panes side by side, or work in a single pane with bookmarks and a preview alongside it.

- **Bookmarks** can point to folders, files, drives, and shell devices. Press **F2** to rename a focused bookmark without renaming its target.
- **Preview** shows text, images, and media as you move through a folder. The media collection view lets you browse thumbnails.
- **Windows integration** offers native folder menus and optional folder-opening and startup settings. You can try the portable build without changing file associations.

## Contribute

[Report a bug](https://github.com/slfanta/fantaz-file-explorer/issues/new?template=bug_report.yml) · [Suggest a feature](https://github.com/slfanta/fantaz-file-explorer/issues/new?template=feature_request.yml) · [Browse issues](https://github.com/slfanta/fantaz-file-explorer/issues)

We welcome code, documentation, translations, and help reproducing bugs. For example, try dragging a file into Bookmarks, then check that the bookmark selects the right file when opened. Include your Windows version and the build you tested when reporting a problem.

See [Contributing](CONTRIBUTING.md) for the Windows build, tests, and pull request steps. Target **`work/windows-x64`** in this repository for Fantaz changes.

## Build and explore

The Windows build uses Lazarus, Free Pascal, and a small C++ helper for shell integration. The executable retains the name `doublecmd.exe` for compatibility.

- [Build a portable copy](CONTRIBUTING.md#build-a-portable-copy)
- [Find the code for a feature](CODEBASE_GUIDE.md)
- [Read the development and packaging notes](PROJECT_SETUP.md)

## Upstream and license

Fantaz File Explorer builds on the work of the Double Commander developers and contributors. The application is licensed under the [GNU General Public License, version 2 or later](LICENSE.md). Third-party components retain their own notices and terms.

For the original Double Commander project, see its [downloads](https://sourceforge.net/p/doublecmd/wiki/Download), [development guide](https://github.com/doublecmd/doublecmd/wiki/Development), and [forum](https://doublecmd.h1n.ru).
