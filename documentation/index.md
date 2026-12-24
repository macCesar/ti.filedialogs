# ti.filedialogs

Wait for a Titanium window to open before showing a dialog. Use `method(options, callback)` on all platforms and wait for the callback before starting another request. On Mac Catalyst, the six original `ti.macos.panels` methods also work synchronously. `listFolder`, `writeFile` and exports with `sourcePath` always need a callback.

## Installation and permissions

Register both platform packages with one entry in tiapp.xml.

    <modules>
      <module version="1.0.0">ti.filedialogs</module>
    </modules>

On iPhone and iPad, the Files picker grants access to the user's selection. No extra permission key is needed. The picker can open images without Photos permission. No file sharing, document browser or iCloud container setting is necessary.

On Android, the Storage Access Framework grants access to selected content. No broad storage or media permissions are required.

Only for sandboxed Mac Catalyst builds, merge this entitlement into the existing ios section to import and export files. Omit it from iPhone and iPad builds.

    <ios>
      <entitlements>
        <dict>
          <key>com.apple.security.files.user-selected.read-write</key>
          <true/>
        </dict>
      </entitlements>
    </ios>

## Mac Catalyst compatibility

After installing the package, replace the Panels entry in `tiapp.xml` and change `require('ti.macos.panels')` to `require('ti.filedialogs')`. The original six methods accept optional options and an optional callback. Omit the callback to get the result directly. With a callback the method returns `null` or `undefined` and delivers one result, including on validation errors.

    const panels = require('ti.filedialogs')
    const folder = panels.pickFolder({ title: 'Project folder' })
    if (folder.success) Ti.API.info(folder.path)

    panels.saveFile({ defaultName: 'notes.txt', defaultExtension: 'txt' }, result => {
      if (!result.success) return
      if (!Ti.Filesystem.getFile(result.path).write('Hello')) Ti.API.error('Write failed')
    })

With no `sourcePath`, `saveFile` only selects a destination. Your app controls when to create or overwrite the file. Opening a file gives you its original path. Writing to that path changes the original.

### Panel options on Mac

- `title` and `prompt` set the panel title and confirmation button text. `directoryURL` takes an existing directory path without a `file://` prefix.
- `showHiddenFiles` and `canCreateDirectories` control the panel. `resolvesAliases` defaults to true for open panels.
- `allowedContentTypes` takes a UTType identifier or an array, such as `['public.image']`. Recognized types take priority. When none resolve, the panel tries `allowedExtensions` for opening or `defaultExtension` for saving.
- `defaultName` suggests a filename. `defaultExtension` takes one extension with or without a leading dot.
- Boolean options accept `true`, `false`, `0` and `1`. A null value leaves the option unset.

## Choose files

- `pickFile({}, callback)` selects one file.
- `pickFiles({}, callback)` allows multiple files by default. Pass `allowMultiple: false` to limit it to one.
- `openDocument({}, callback)` and `openDocuments({}, callback)` use the same pickers and return document selection types. The plural form always allows multiple selection. Neither method launches a viewer.

All four accept `allowedExtensions` as a string or an array. Both `'.txt'` and `['txt', 'pdf']` work. Omit filters to allow all files. An empty list without a usable alternative is invalid. Mobile file providers may group several extensions under one type. When filtering by extension, the module checks filenames again after selection and ignores case.

On iPhone and iPad, the picker supports Apple content types and accepts a starting directory as a hint. Android maps `public.image`, `public.text`, `public.plain-text`, `public.jpeg`, `public.png`, `public.json`, `public.data` and `com.adobe.pdf` to MIME types. Provide fallback extensions for other identifiers. Mobile pickers control the buttons, title, hidden files, alias handling and folder creation.

    const dialogs = require('ti.filedialogs')
    dialogs.openDocument({ allowedExtensions: ['txt'] }, result => {
      if (result.cancelled) return
      if (!result.success) return Ti.API.error(result.code)
      const file = Ti.Filesystem.getFile(result.path)
      Ti.API.info(file.name)
    })

All four methods open the original. On Apple platforms, `path` is a filesystem path. On Android, it is a `content://` URI. Pass it unchanged to `Ti.Filesystem.getFile()` to read the document. A cloud provider may need to download it first. The module never falls back to a private cache copy.

**Upgrading from a build that returned cache copies?** Remove any code that deletes or moves selected files as cleanup. Those operations can now affect the original. If your app needs a separate working copy, create it explicitly in the app's data directory and clean up only that copy.

## Edit an original file

Call `writeFile({ uri, data }, callback)` when the user saves an edit. It replaces the file contents without opening another picker. Pass the exact `uri` from the latest successful file or document selection, or one of its `uris` for multiple files. Use a UTF-8 string or a Titanium Blob. An empty string clears the file. The module loads the replacement data into memory before writing.

    function saveEdits(selection, editedText) {
      const dialogs = require('ti.filedialogs')
      dialogs.writeFile({ uri: selection.uri, data: editedText }, saved => {
        if (!saved.success) return Ti.API.error(saved.code)
        Ti.API.info(saved.uri)
      })
    }

Finish editing before selecting other files. Cancelling a picker, browsing a folder or exporting a file leaves the current selection in place. Access may expire when the app closes or the provider revokes permission. If the provider only allows reading, keep the edits and offer to export them to another destination.

On iOS and iPadOS, the module keeps the security-scoped URLs for the current selection and coordinates writes with the file provider. On Android, `writeFile` requests truncation when replacing the contents. Writing directly with `Ti.Filesystem.getFile(path).write()` can leave old bytes at the end of a shorter document on some providers.

## Browse a folder

On Mac, `pickFolder` returns the selected directory path in `path`. On mobile, use `uri`. This example works on all four platforms.

    const dialogs = require('ti.filedialogs')
    dialogs.pickFolder({}, folder => {
      if (!folder.success) return
      dialogs.listFolder({ uri: folder.uri }, result => {
        if (!result.success) return Ti.API.error(result.code)
        result.entries.forEach(entry => Ti.API.info(entry.name))
      })
    })

Only the most recently selected folder in this session is available to `listFolder`. Pass the URI unchanged. Each entry describes an immediate child with `name` and `isDirectory`. This call does not recurse, copy the folder or grant permanent access. Select the folder again after restarting the app or losing access.

## Export a file

On mobile, `saveFile` needs an existing source file. On Mac, passing `sourcePath` explicitly selects the same export behavior.

    const dialogs = require('ti.filedialogs')
    const file = Ti.Filesystem.getFile(Ti.Filesystem.tempDirectory, 'sample.txt')
    if (file.write('Hello')) {
      dialogs.saveFile({ sourcePath: file.nativePath }, result => {
        if (result.success) Ti.API.info(result.uri)
      })
    }

Pass an absolute local path or a file URL to a readable file. Keep it available until the callback runs. The picker suggests its name. On Mac and Android you can override the suggestion with `defaultName`. On iPhone and iPad, name the source file before exporting. Success means the export completed. Do not write to the result a second time. The destination provider controls renaming and conflict handling. Android may append a number to avoid overwriting an existing file.

## Results

- `success`, `cancelled` and its alias `canceled` are booleans. `code` and `message` are null on success. Check `code` when a request fails.
- `panel` is `open` or `save`. For one path, `fileName` gives the display name and `extension` gives its suffix if present. Missing values are null.
- `selectionType` is `folder`, `file`, `files`, `document`, `documents`, `save`, `write` or `list`.
- `paths` contains original paths on Apple platforms and original content URIs on Android. `path` is set for exactly one path. Mobile folder picks, listings, in-place writes and exports with `sourcePath` return a URI and no path.
- `uris` contains provider identifiers, including Android content URIs. `uri` holds the sole identifier when there is exactly one. Treat URIs as opaque. They do not guarantee future access.
- `entries` contains the folder listing for `listFolder`. Unused arrays are empty.

## Errors

- `ERR_USER_CANCELLED` means the user dismissed the picker. Both cancellation flags are true.
- `ERR_BUSY` means another request is still active.
- `ERR_INVALID_OPTIONS` means the options, extension list, folder reference or write request was invalid. Only files in the latest successful selection can be updated.
- `ERR_INVALID_SOURCE` means the export source is missing, unreadable or not an absolute file path.
- `ERR_UNAVAILABLE` means the system could not present a picker.
- `ERR_PANEL_UNAVAILABLE` means the Mac panel or requested filter was unavailable.
- `ERR_INVALID_START_DIRECTORY` means the Mac starting path did not resolve to an existing directory.
- `ERR_NO_SELECTION` means the provider returned no selection. Both cancellation flags are true, as in Panels.
- `ERR_FILE_TYPE` means a filename failed the extension filter.
- `ERR_IO` means opening, exporting, listing or writing failed. Check access and free space before retrying.
