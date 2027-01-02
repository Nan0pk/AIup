// Runs pure Blood code in the WebAssembly compiler's REPL.
//
//   node tools/repl.mjs <file.blood> [expression ...]
//
// The WebAssembly build exposes `check` and a REPL, not a program runner, so
// this feeds the pure modules (no host services) into one session and then
// evaluates the expressions. It is how the port's logic is executed here; the
// native `blood run` runs the whole program.
import { load } from "@sigmasd/blood-wasm/direct"
import { readFileSync } from "node:fs"

const blood = await load()

// The REPL takes fragments, not files: drop the namespace line and comments.
function fragment(path) {
  return readFileSync(path, "utf8")
    .split("\n")
    .filter((line) => !line.trimStart().startsWith("namespace "))
    .filter((line) => !line.trimStart().startsWith("//"))
    .join("\n")
}

for (const path of process.argv.slice(2).filter((a) => a.endsWith(".blood"))) {
  const reply = await blood.evaluate(fragment(path))
  if (reply.kind === "error") {
    process.stderr.write(`could not load ${path}:\n${reply.text}\n`)
    process.exit(1)
  }
  process.stdout.write(`loaded ${path} (${reply.kind}: ${reply.text})\n`)
}

const expressions = process.argv.slice(2).filter((a) => !a.endsWith(".blood"))
for (const expression of expressions) {
  const reply = await blood.evaluate(expression)
  const shown = reply.kind === "quiet" ? "" : reply.text
  process.stdout.write(`${expression} => ${reply.kind} ${JSON.stringify(shown)}\n`)
}
