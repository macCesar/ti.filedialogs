# ti.filedialogs

Open native file and folder dialogs from Titanium on Android, iPhone, iPad and Mac Catalyst. The picker opens the original files. You can list a folder, update a selected file with `writeFile()` or export a local file with `saveFile()`. On Mac, you can also choose a destination and write to it yourself.

**Before upgrading from a build that copied files to the cache**, remove any cleanup code that deletes the selected files. Deleting an original can remove the user's document.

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

Download the [1.0.0 release](https://github.com/macCesar/ti.filedialogs/releases/tag/v1.0.0) or build the packages from source. The Apple package builds with Titanium SDK 13.2.0.GA and runs in a 14.0.1.GA host as well. The Android build uses 14.0.1.GA. Use Xcode on macOS for the Apple package and a configured Titanium Android toolchain for Android.

Run the command for each platform you need from the repository root.

```sh
node scripts/build.cjs
(cd android && ti build -p android --build-only --sdk 14.0.1.GA)
```

Copy the relevant ZIPs into your Titanium app's root next to `tiapp.xml`. Titanium extracts them into the app's `modules/` directory on the next build.

- `ios/dist/ti.filedialogs-iphone-1.0.0.zip` includes iOS and iPadOS 15 or later, the simulator and Mac Catalyst.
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

The module uses [Apple's document picker](https://developer.apple.com/documentation/uikit/uidocumentpickerviewcontroller) and [security-scoped URLs](https://developer.apple.com/documentation/uikit/providing-access-to-directories). The module keeps access to the most recent successful file selection while you use it. Finish reading or editing those files before choosing others. Folder access lasts for each coordinated listing. Users can revoke access in Settings. Ask them to select the item again if access expires.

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

In a Classic Titanium app, put `example/app.js` in `Resources/`, `example/icons/` in `Resources/icons/` and `example/i18n/` in the project root as `i18n/`. Keep any translations your app already uses. Run the app with an open window and choose a method. The demo shows the JavaScript and remembers each response until the app closes. On Mac, the save example writes to the chosen path. On mobile, it creates a temporary file first and exports it. Use the two Copy buttons to copy the code or the result.

## Migrating from ti.macos.panels

For a Mac Catalyst app using the six Panels methods, install the Apple package and replace the old module entry in `tiapp.xml` with the one above. Remove any version pin for Panels. Keep your existing Mac entitlements. In JavaScript, only the module ID changes.

```js
const panels = require('ti.filedialogs')

const result = panels.pickFile({ allowedExtensions: '.txt' })
if (result.success) Ti.API.info(result.path)
```

On Mac, synchronous calls and callbacks both work. Opening returns the original paths. With no `sourcePath`, `saveFile()` returns a destination and leaves the write to your app.

When you add mobile support, use callbacks. Pass `result.path` unchanged to `Ti.Filesystem.getFile()` to read the original. Android returns a `content://` URI in that field. To replace the contents, use [`writeFile`](documentation/index.md#edit-an-original-file) with `result.uri`. Use the folder URI with `listFolder` and pass a local `sourcePath` to export a file. See [the platform differences and examples](documentation/index.md).

## Checks

Run `node --test tests/example.test.cjs` to compare the demo with each copied snippet. After building the Apple module, run `bash tests/native.sh` on macOS. It checks in-place edits, filtering, folder listings and exports. It also tests the compiled Catalyst library on the main and worker threads, edits an original file and checks that choosing a save destination leaves it untouched. For bridge checks, put `tests/contract.js` in the host's `Resources/` and call `require('contract').run(count => Ti.API.info(count))` from the window's open event. All 34 invalid requests should finish without displaying a picker.

To check the original Mac API, put `tests/panel-contract.js` in the Catalyst host’s `Resources/` folder. Call `require('panel-contract').run(require('ti.filedialogs'), result => Ti.API.info(JSON.stringify(result)))` after opening a window. Expect 468 assertions and no failures.

To test editing, put `tests/original.js` in the host's `Resources/` directory and call `require('original').run(message => Ti.API.info(message))` after the window opens. Save the generated TXT under its suggested name, then select that same file twice. The test checks the name and unique contents before writing. It reopens the file to verify that the shorter text replaced the original completely. Remove the test TXT when done.

For interactive checks, choose one image, select two documents, cancel a selection, browse a folder containing both a file and a subfolder, then save a sample and inspect its contents. Test with a local provider before repeating with cloud storage.

## License

[MIT](LICENSE)
