// Runs *_tests.blood files in the WebAssembly compiler's REPL.
//
//   node tools/run_tests.mjs [module.blood ...] <tests.blood ...>
//
// The WebAssembly build cannot run programs, but it can evaluate pure
// expressions. Each `test "name" { ... }` block in the test file is rewritten
// to a `fn blood_test_N() -> bool` (assertions become `if !(cond) { return
// false }`) and each rewritten function is then called; `true` means every
// assertion in the block held.
import { load } from "@sigmasd/blood-wasm/direct"
import { readFileSync } from "node:fs"

const DEFAULT_MODULES = [
  "src/registry.blood",
  "src/plan.blood",
  "src/cli.blood",
  "src/report.blood",
  "src/version.blood",
  "src/host.blood",
  "src/detect.blood",
  "src/hermes.blood",
  "src/inventory.blood",
  "src/run_core.blood",
  "src/run_misc.blood",
  "src/run_hermes.blood",
  "src/run_git_repo.blood",
]
const DEFAULT_SUITES = [
  "src/version_tests.blood",
  "src/run_core_tests.blood",
  "src/report_tests.blood",
]
const paths = process.argv.slice(2)
const modules = paths.filter((p) => !p.endsWith("_tests.blood"))
const suites = paths.filter((p) => p.endsWith("_tests.blood"))
if (modules.length === 0 && suites.length === 0) {
  modules.push(...DEFAULT_MODULES)
  suites.push(...DEFAULT_SUITES)
}
if (suites.length === 0) {
  process.stderr.write("usage: node tools/run_tests.mjs [module.blood ...] <tests.blood ...>\n")
  process.exit(2)
}

const strip = (path) =>
  readFileSync(path, "utf8")
    .split("\n")
    .filter((line) => !line.trimStart().startsWith("namespace "))
    .filter((line) => !line.trimStart().startsWith("//"))
    .join("\n")

const blood = await load()

for (const path of modules) {
  const reply = await blood.evaluate(strip(path))
  if (reply.kind === "error") {
    process.stderr.write(`could not load ${path}:\n${reply.text}\n`)
    process.exit(1)
  }
}

let rewritten = ""
const names = []
for (const path of suites) {
  const source = strip(path)
  const pattern = /test "([^"]+)" \{([\s\S]*?)\n\}/g
  let match
  while ((match = pattern.exec(source)) !== null) {
    const [, name, body] = match
    const fn = `blood_test_${names.length}`
    const bodyOut = body
      .split("\n")
      .map((line) => {
        const m = /^(\s*)assert\s+(.+)$/.exec(line)
        return m ? `${m[1]}if !(${m[2]}) { return false }` : line
      })
      .join("\n")
    rewritten += `fn ${fn}() -> bool {${bodyOut}\ntrue\n}\n\n`
    names.push({ fn, name, path })
  }
}

if (rewritten.length > 0) {
  const reply = await blood.evaluate(rewritten)
  if (reply.kind === "error") {
    process.stderr.write(`could not define tests:\n${reply.text}\n`)
    process.exit(1)
  }
}

let passed = 0
let failed = 0
for (const { fn, name, path } of names) {
  const reply = await blood.evaluate(`${fn}()`)
  const ok = reply.kind === "value" && reply.text === "true"
  if (ok) {
    passed += 1
    process.stdout.write(`ok   ${name}\n`)
  } else {
    failed += 1
    process.stdout.write(`FAIL ${name}  (${reply.kind} ${reply.text ?? ""})\n`)
  }
}
process.stdout.write(`\n${passed} passed, ${failed} failed\n`)
process.exit(failed === 0 ? 0 : 1)
