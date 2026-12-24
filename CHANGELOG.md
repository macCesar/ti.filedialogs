# Changelog

## 1.0.0 (2026-12-24)

**Initial release**

Native file and folder dialogs for Titanium apps on Android, iOS, iPadOS and macOS via Mac Catalyst.

- Open one or more original files, filter by type and list the contents of a selected folder.
- Use `writeFile()` to update a selected original when the provider allows it, or `saveFile()` to export a file.
- Run the examples in English or Spanish.

Mac Catalyst supports all six [ti.macos.panels](https://github.com/macCesar/ti.macos.panels) methods with synchronous calls or callbacks. Mobile apps use callbacks.

**If you downloaded the earlier 1.0.0 ZIPs**, download them again. Mobile selections now refer to the original files. Remove any code that deletes selected files as cache cleanup.

### Minimum Titanium SDK

- iOS, iPadOS and Mac Catalyst — `13.2.0.GA`
- Android — `14.0.1.GA`

[Documentation](https://github.com/macCesar/ti.filedialogs/blob/main/documentation/index.md) · [Example app](https://github.com/macCesar/ti.filedialogs/tree/main/example)
