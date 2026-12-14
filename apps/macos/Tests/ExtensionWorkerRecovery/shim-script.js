// The extension shim's script as Swift builds it, for the Node checks that
// run it in a VM: ExtensionShims.script with its interpolations of other
// constants (the storage guard, the session keeper, and the guard file's
// name and mark) filled in from the same file. An interpolation this doesn't
// know stops the check with its name, rather than reaching the VM as Swift
// syntax and failing as a SyntaxError somewhere in the script.
const fs = require('node:fs');
const path = require('node:path');

const shimsFile = path.join(__dirname, '../../Sources/Eden/ExtensionShims.swift');

function shimScript(file = shimsFile) {
  const source = fs.readFileSync(file, 'utf8');
  const literal = (name) => {
    const parts = source.split(`nonisolated static let ${name} = #"""\n`);
    if (parts.length !== 2) throw new Error(`No raw string constant ${name} in ${file}`);
    return parts[1].split('\n    """#')[0];
  };
  const string = (name) => {
    const found = source.match(new RegExp(`nonisolated static let ${name} = "([^"\\\\]*)"`));
    if (!found) throw new Error(`No string constant ${name} in ${file}`);
    return found[1];
  };
  const filled = { storageGuard: literal, sessionKeeper: literal, guardFile: string, guardMark: string };
  // Functions as replacements, so a `$` in what is filled in is taken as it is.
  return literal('script').replace(/\\#\(([^)]*)\)/g, (_, name) => {
    if (!Object.hasOwn(filled, name)) throw new Error(`The shim interpolates \\#(${name}), which shim-script.js doesn't fill in`);
    return filled[name](name);
  });
}

module.exports = { shimScript, shimsFile };
