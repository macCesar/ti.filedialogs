# ti.filedialogs

Use the same asynchronous methods on Android, iOS, iPadOS and macOS via Mac Catalyst. Wait for a window to open. Pass an options object and a callback to every method. Only one request can run at a time.

## Installation and permissions

Register both platform packages with one entry in tiapp.xml.

    <modules>
      <module version="1.0.0">ti.filedialogs</module>
    </modules>

On iPhone and iPad, the Files picker grants access to the user's selection. No extra permission key is needed. The picker can import images without Photos permission. No file sharing, document browser or iCloud container setting is necessary.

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

## Import files

- `pickFile({}, callback)` imports one file.
- `pickFiles({}, callback)` lets the user import one or more files.
- `openDocument({}, callback)` and `openDocuments({}, callback)` perform the same imports with document selection types. They do not launch a viewer.

All four accept an optional `allowedExtensions` array. Use nonempty extensions without dots, such as `['pdf', 'txt']`, or omit the option for all files. Filters ignore case. Providers may group several extensions under the same type. The module checks the selected filenames again before returning copies.

    const dialogs = require('ti.filedialogs')
    dialogs.openDocument({ allowedExtensions: ['txt'] }, result => {
      if (result.cancelled) return
      if (!result.success) return Ti.API.error(result.code)
      const file = Ti.Filesystem.getFile(result.path)
      Ti.API.info(file.name)
    })

Each import creates a private cache copy, even on Mac. Editing a copy leaves the original intact. Move files that must survive cache cleanup into your app's data directory. Delete unneeded copies. Large or remote files need enough free space and may take time to download.

## Browse a folder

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

    const dialogs = require('ti.filedialogs')
    const file = Ti.Filesystem.getFile(Ti.Filesystem.tempDirectory, 'sample.txt')
    if (file.write('Hello')) {
      dialogs.saveFile({ sourcePath: file.nativePath }, result => {
        if (result.success) Ti.API.info(result.uri)
      })
    }

Pass an absolute local path or a file URL to a readable file. Keep it available until the callback runs. The picker suggests its name. Success means the export completed. Do not write to the result a second time. The destination provider controls renaming and conflict handling. Android may append a number to avoid overwriting an existing file.

## Results

- `success` and `cancelled` are booleans. `code` is null on success.
- `selectionType` is `folder`, `file`, `files`, `document`, `documents`, `save` or `list`.
- `paths` contains local copies for file imports. `path` holds the only copy's path when there is exactly one. Otherwise it is null.
- `uris` contains provider identifiers, including Android content URIs. `uri` holds the sole identifier when there is exactly one. Treat URIs as opaque. They do not guarantee future access.
- `entries` contains the folder listing for `listFolder`. Unused arrays are empty.

## Errors

- `ERR_USER_CANCELLED` means the user dismissed the picker. This is the only case with `cancelled` set to true.
- `ERR_BUSY` means another request is still active.
- `ERR_INVALID_OPTIONS` means the options, extension list or folder reference was invalid.
- `ERR_INVALID_SOURCE` means the export source is missing, unreadable or not an absolute file path.
- `ERR_UNAVAILABLE` means the system could not present a picker.
- `ERR_NO_SELECTION` means the provider returned no selection.
- `ERR_FILE_TYPE` means a filename failed the extension filter.
- `ERR_IO` means reading, copying, listing or writing failed. Check access and free space before retrying.
