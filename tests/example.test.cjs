const { test } = require('node:test')
const assert = require('node:assert/strict')
const { readFileSync, existsSync } = require('node:fs')
const vm = require('node:vm')
const path = require('node:path')

function demo(osname) {
  const handlers = new Map()
  const copies = []
  const calls = []
  const writes = []
  let text
  function create(props) {
    return {
      ...props, add() {}, open() {}, scrollTo() {},
      addEventListener(event, fn) {
        if (event !== 'click') return
        if (props.accessibilityLabel === 'dialogs_copy') copies.push(fn)
        else handlers.set(props.accessibilityLabel, fn)
      }
    }
  }
  const UI = {
    createView: create, createWindow: create, createButton: create, createScrollView: create,
    createLabel: create, createAttributedString: create, addEventListener() {},
    createImageView(props) {
      if (osname === 'android') assert.ok(existsSync(path.join(__dirname, '../example', props.image)), props.image)
      return create(props)
    },
    Clipboard: { setText(value) { text = value } }
  }
  if (osname !== 'android') UI.iOS = { systemImage: name => name }
  const dialogs = new Proxy({}, {
    get: (_, name) => (options, callback) => {
      calls.push([name, JSON.stringify(options)])
      callback({ success: true, path: '/selected/sample.txt', uri: 'content://sample', selectionType: name })
    }
  })
  const env = {
    require: id => { assert.equal(id, 'ti.filedialogs'); return dialogs },
    L: key => key,
    Ti: { UI, Platform: { osname, name: osname === 'mac' ? 'Mac OS X' : osname }, API: { info() {} }, Filesystem: {
      getFile: (path, name) => ({ nativePath: '/tmp/' + name, write: () => writes.push(path) })
    } },
    setTimeout() {}, clearTimeout() {}
  }
  vm.runInNewContext(readFileSync(require.resolve('../example/app.js'), 'utf8'), env)
  return { calls, env, writes, click: name => handlers.get(name)(), copy(i) { copies[i](); return text } }
}

for (const os of ['mac', 'ipad', 'android']) {
  test(os + ' demo runs the same operations as its copied code and retains each result', () => {
    const app = demo(os)
    for (const method of ['pickFolder', 'pickFile', 'pickFiles', 'openDocument', 'openDocuments', 'saveFile']) {
      app.click(method)
      app.click('dialogs_run')
      const actual = app.calls.splice(0)
      assert.equal(actual[0][0], method)
      vm.runInNewContext(app.copy(0), { ...app.env })
      assert.deepEqual(app.calls.splice(0), actual)
      assert.equal(JSON.parse(app.copy(1)).selectionType, actual.at(-1)[0])
    }
    app.click('pickFolder')
    assert.equal(JSON.parse(app.copy(1)).selectionType, os === 'mac' ? 'pickFolder' : 'listFolder')
    if (os === 'mac') assert.deepEqual(app.writes, ['/selected/sample.txt', '/selected/sample.txt'])
  })
}
