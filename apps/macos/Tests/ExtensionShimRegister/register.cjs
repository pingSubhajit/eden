const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const assert = require('node:assert/strict');
const source = fs.readFileSync(path.join(__dirname, '../../Sources/Eden/ExtensionShims.swift'), 'utf8');
// The script as Swift builds it: its interpolations of other constants
// (the storage guard and the guard file's name and mark) filled in.
const literal = (name) => source.split(`nonisolated static let ${name} = #"""\n`)[1].split('\n    """#')[0];
const string = (name) => source.match(new RegExp(`nonisolated static let ${name} = "([^"]*)"`))[1];
const script = literal('script')
  .replace('\\#(storageGuard)', () => literal('storageGuard'))
  .replace('\\#(sessionKeeper)', () => literal('sessionKeeper'))
  .replace(/\\#\((guardFile|guardMark)\)/g, (_, name) => string(name));
const harness = fs.readFileSync(path.join(__dirname, '../ExtensionWorkerRecovery/shim-harness.js'), 'utf8');
const fixture = vm.runInNewContext(harness + '\nrecoveryFixture', { console });
const state = fixture(false);
const seen = [];
state.root.chrome.scripting = {
  registerContentScripts(scripts) { seen.push(['register', scripts]); return Promise.resolve(); },
  updateContentScripts(scripts) { seen.push(['update', scripts]); return Promise.resolve(); },
};
vm.runInNewContext(script, state.root);
const scripting = state.root.chrome.scripting;
scripting.registerContentScripts([
  { id: 'isolated', js: ['page.js'] },
  { id: 'main', js: ['page.js'], world: 'MAIN' },
  { id: 'again', js: ['eden-shim-content.js', 'page.js'] },
  { id: 'older', js: ['eden-shim.js', 'page.js'] },
]);
scripting.updateContentScripts([{ id: 'plain', js: ['page.js'] }]);
const js = (name) => seen.find((entry) => entry[0] === name)[1].map((script) => script.js);
assert.equal(JSON.stringify(js('register')), JSON.stringify([
  ['eden-shim-content.js', 'page.js'],
  ['eden-passkeys.js', 'page.js'],
  ['eden-shim-content.js', 'page.js'],
  ['eden-shim-content.js', 'page.js'],
]));
assert.equal(JSON.stringify(js('update')), JSON.stringify([['eden-passkeys.js', 'eden-shim-content.js', 'page.js']]));
console.log('PASS runtime content scripts get the content shim, and the page world gets only the passkey patch');
