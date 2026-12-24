# ti.filedialogs

Open native file and folder dialogs from Titanium on Android, iPhone, iPad and Mac Catalyst. Import a copy into your app, list the contents of a selected folder or export a local file.

```js
const dialogs = require('ti.filedialogs')

dialogs.pickFiles({ allowedExtensions: ['txt', 'json'] }, result => {
  if (result.cancelled) return
  if (!result.success) return Ti.API.error(result.code)
  for (const path of result.paths) {
    Ti.API.info(Ti.Filesystem.getFile(path).name)
  }
})
```

[API and examples](documentation/index.md) · [Demo](example/app.js) · [Permissions](#permissions-by-platform)

## Build and install

This is a development build. The manifests use version 1.0.0. Build the packages from source with Titanium SDK 14.0.1.GA. Use Xcode on macOS for the Apple package and a configured Titanium Android toolchain for Android.

Run the command for each platform you need from the repository root.

```sh
node scripts/build.cjs
(cd android && ti build -p android --build-only --sdk 14.0.1.GA)
```

Copy the relevant ZIPs into your Titanium app's root next to `tiapp.xml`. Titanium extracts them into the app's `modules/` directory on the next build.

- `ios/dist/ti.filedialogs-iphone-1.0.0.zip` includes iOS and iPadOS 16 or later, the simulator and Mac Catalyst.
- `android/dist/ti.filedialogs-android-1.0.0.zip` includes the Android module and its Maven artifacts.

Add the module to the existing `<modules>` element in `tiapp.xml`. One entry works for both packages.

```xml
<modules>
  <module version="1.0.0">ti.filedialogs</module>
</modules>
```

## Permissions by platform

### iOS and iPadOS

The module entry above is sufficient for Files. No extra privacy string, storage entitlement or runtime permission request is required to present the picker. Choosing a JPG in Files does not access the Photos library. Opening iCloud Drive through Files does not require an app-owned iCloud container.

Keep `UIFileSharingEnabled`, `LSSupportsOpeningDocumentsInPlace` and `UISupportsDocumentBrowser` out of your configuration unless another feature needs them. Enabling file sharing and opening in place together can expose your app's Documents directory to other apps. They do not grant access to the user's other folders.

The module uses [Apple's document picker](https://developer.apple.com/documentation/uikit/uidocumentpickerviewcontroller) and [security-scoped URLs](https://developer.apple.com/documentation/uikit/providing-access-to-directories). It opens access for the duration of each coordinated read. Users can revoke folder access in Settings. If access is lost, ask the user to select the folder again.

### macOS via Mac Catalyst

For a sandboxed Catalyst app that imports and exports files, merge the following into the Mac build's `tiapp.xml`. Use a Mac-specific build configuration so this entitlement stays out of iPhone and iPad signing profiles.

```xml
<ios>
  <entitlements>
    <dict>
      <key>com.apple.security.files.user-selected.read-write</key>
      <true/>
    </dict>
  </entitlements>
</ios>
```

For a read-only app, use `com.apple.security.files.user-selected.read-only` instead. See [Apple's user-selected file entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.files.user-selected.read-write).

### Android

No storage permission or extra Android manifest entry is needed. The [Storage Access Framework](https://developer.android.com/training/data-storage/shared/documents-files) grants access to the user's selection through a content URI. Android 11 and later restrict selection of some folders, including the root of Downloads, Android/data and Android/obb. Use a subfolder of Downloads for testing.

## Try the demo

In a Classic Titanium app, put `example/app.js` in `Resources/`, `example/icons/` in `Resources/icons/` and `example/i18n/` in the project root as `i18n/`. Keep any translations your app already uses. Run the app with an open window and choose a method. The demo shows the JavaScript and remembers each response until the app closes. Use the two Copy buttons to copy the code or the result.

## Migrating from ti.macos.panels

Replace the module entry and require call, then update call sites. All six methods require an options object and a callback. There is no synchronous mode. Pass extensions without dots. The native picker controls the initial location, prompts and appearance. Use `pickFile` for one file and `pickFiles` for several.

Imported paths point to cache copies. A folder selection returns a URI for `listFolder`. To save, write the file locally first and pass `sourcePath`. The new dialog exports that file itself. See [the migration examples](documentation/index.md).

## Checks

Run `node --test tests/example.test.cjs` to compare the demo with each copied snippet. Run `bash tests/native.sh` on macOS to exercise file imports, filtering, directory enumeration and exports against temporary files. For bridge checks, put `tests/contract.js` in the host's `Resources/` and call `require('contract').run(count => Ti.API.info(count))` from the window's open event. All 30 invalid requests should finish without displaying a picker.

For interactive checks, import one image, select two documents, cancel a selection, browse a folder containing both a file and a subfolder, then export a sample and inspect its contents. Test with a local provider before repeating with cloud storage.

## License

[MIT](LICENSE)
