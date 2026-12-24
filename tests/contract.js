// Call from a Titanium host with an open window. These cases never present a picker.
exports.run = function (done) {
  const dialogs = require('ti.filedialogs')
  const tests = []
  for (const [method, kind] of Object.entries({
    pickFolder: 'folder', pickFile: 'file', pickFiles: 'files', openDocument: 'document',
    openDocuments: 'documents', saveFile: 'save', writeFile: 'write', listFolder: 'list'
  })) {
    tests.push([method, kind, 'bad options'])
    if (['file', 'files', 'document', 'documents'].includes(kind)) {
      for (const allowedExtensions of [[], ['txt', 3], ['../txt'], [''], '.']) {
        tests.push([method, kind, { allowedExtensions }])
      }
    }
  }
  tests.push(['saveFile', 'save', { sourcePath: 42 }], ['saveFile', 'save', { sourcePath: 'relative.txt' }, 'ERR_INVALID_SOURCE'],
    ['listFolder', 'list', { uri: 'file:///unselected' }],
    ['writeFile', 'write', { uri: 'file:///unselected', data: 'test' }],
    ['writeFile', 'write', { data: 'test' }], ['writeFile', 'write', { uri: 'content://unselected', data: 42 }])
  let count = 0
  function next() {
    if (count === tests.length) return setTimeout(() => done(count), 100)
    const [method, kind, options, code = 'ERR_INVALID_OPTIONS'] = tests[count]
    const timer = setTimeout(() => { throw new Error('No callback for ' + method) }, 4000)
    let called = false
    dialogs[method](options, result => {
      clearTimeout(timer)
      if (called || result.selectionType !== kind || result.code !== code || result.success !== false ||
          result.cancelled !== false || result.canceled !== false || typeof result.message !== 'string' ||
          result.panel !== (kind === 'save' || kind === 'write' ? 'save' : 'open') || result.fileName != null || result.extension != null || result.path != null || result.uri != null ||
          result.paths.length || result.uris.length || result.entries.length) {
        throw new Error(method + ' #' + count + ' ' + JSON.stringify(result))
      }
      called = true
      count++
      next()
    })
  }
  next()
}
