// Interactive bridge test. Export the fixture, then select that exact file twice.
// A new token prevents writes to existing user documents, even with the same name.
exports.run = function (done) {
  const dialogs = require('ti.filedialogs')
  const token = Ti.Platform.createUUID()
  const name = 'Dialogs-' + token.slice(0, 8) + '.txt'
  const source = Ti.Filesystem.getFile(Ti.Filesystem.tempDirectory, name)
  const before = token + '-before'
  const after = token + '-after'
  function finish(message) {
    if (source.exists()) source.deleteFile()
    done(message)
  }
  function check(result, first) {
    if (!result.success) return finish(result.code)
    setTimeout(() => {
      try {
        const file = Ti.Filesystem.getFile(result.path)
        if (result.fileName !== name || result.extension !== 'txt' || result.path !== result.paths[0] ||
            result.uri !== result.uris[0] || result.paths.length !== 1 || result.uris.length !== 1 ||
            (Ti.Platform.osname === 'android' && (!result.uri.startsWith('content://') || result.path !== result.uri))) {
          return finish('Unexpected selection ' + JSON.stringify(result))
        }
        const contents = file.read().text
        if (contents !== (first ? after : before)) return finish('Unexpected contents in ' + name)
        if (first) return finish(result.uri === first ? 'PASS ' + name : 'Different URI')
        const uri = result.uri
        dialogs.writeFile({ uri, data: source.read() }, blob => {
          if (!blob.success || blob.uri !== uri) return finish(blob.code || 'Blob write failed')
          dialogs.writeFile({ uri, data: after }, saved => {
            if (!saved.success || saved.uri !== uri) return finish(saved.code || 'Text write failed')
            dialogs.pickFile({ allowedExtensions: ['txt'] }, next => check(next, uri))
          })
        })
      } catch (e) {
        finish(String(e))
      }
    }, 750)
  }
  if (!source.write(before)) return finish('Fixture write failed')
  dialogs.saveFile({ sourcePath: source.nativePath }, result => {
    if (!result.success) return finish(result.code)
    setTimeout(() => dialogs.openDocument({ allowedExtensions: ['txt'] }, file => check(file, null)), 750)
  })
}
