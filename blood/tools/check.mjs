// Checks the Blood port with the WebAssembly build of the Blood compiler.
//
//   node tools/check.mjs
//
// The WebAssembly compiler is the same version as the native `blood` CLI but
// exposes `check` and a REPL only, so this harness type-checks every source
// and test file in one program. It never runs the port.
import { load } from "@sigmasd/blood-wasm/direct"
import { readFileSync, readdirSync, statSync } from "node:fs"
import { join, relative } from "node:path"

const root = new URL("..", import.meta.url).pathname
const files = []

function walk(dir) {
  for (const entry of readdirSync(dir)) {
    const path = join(dir, entry)
    if (statSync(path).isDirectory()) {
      walk(path)
    } else if (path.endsWith(".blood")) {
      files.push(path)
    }
  }
}

walk(join(root, "src"))

const program = {}
for (const file of files) {
  program[relative(root, file)] = readFileSync(file, "utf8")
}

const blood = await load()
const report = blood.check(program)
process.stdout.write(report.text)
process.stdout.write(`\nfiles: ${files.length}\n`)
process.exit(report.ok ? 0 : 1)
