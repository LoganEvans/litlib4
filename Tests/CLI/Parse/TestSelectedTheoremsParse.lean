-- FILENAME: @litlib4/Tests/CLI/Parse/TestSelectedTheoremsParse.lean

import Lean
import Litlib.Core.CLI

open Lean Litlib.Core.CLI

-- 1. Dedicated `--from-file=` flag must activate explicit filtering and not fall back to `["all"]`
#guard (parseArgs ["--code-summary", "--from-file=papers/motion/selected-theorems.txt"]).action == "code-summary"
#guard (parseArgs ["--code-summary", "--from-file=papers/motion/selected-theorems.txt"]).explicitFilters == true
#guard (parseArgs ["--code-summary", "--from-file=papers/motion/selected-theorems.txt"]).theoremGlobs != ["all"]

-- 2. Inline `.txt` and `@`-prefixed selection paths must not be mangled into fake module globs
#guard (parseArgs ["--code-summary=papers/motion/selected-theorems.txt"]).action == "code-summary"
#guard (parseArgs ["--code-summary=papers/motion/selected-theorems.txt"]).explicitFilters == true
#guard !(parseArgs ["--code-summary=papers/motion/selected-theorems.txt"]).theoremGlobs.contains
  "papers.motion.selected-theorems.txt"

#guard (parseArgs ["--code-summary=@cgd-dev-private/papers/motion/selected-theorems.txt"]).explicitFilters == true
#guard !(parseArgs ["--code-summary=@cgd-dev-private/papers/motion/selected-theorems.txt"]).theoremGlobs.contains
  "@cgd-dev-private.papers.motion.selected-theorems.txt"

-- 3. Bare `--outline` combined with `--from-file=` must not pollute `filterTokens` with `"all"`
#guard !(parseArgs ["--outline", "--from-file=papers/motion/selected-theorems.txt"]).filterTokens.contains "all"

-- 4. Empty `--from-file` or `--out` flags must be rejected with action == "error"
#guard (parseArgs ["--from-file="]).action == "error"
#guard (parseArgs ["--from-file"]).action == "error"
#guard (parseArgs ["--out="]).action == "error"
#guard (parseArgs ["--out"]).action == "error"
#guard (parseArgs ["--code-summary", "--out=build/topic-summary.txt"]).action == "code-summary"

-- 5. File parser handles `#` comments, inline `#` comments, `%` comments, blank lines,
--    `\leanindexentry{...}`, `\detokenize{...}`, and deduplication
def main : IO UInt32 := do
  let dir := System.FilePath.mk "Tests/Artifacts/ParseSelected"
  IO.FS.createDirAll dir
  let sampleFile := dir / "selected-theorems.txt"

  let content :=
    "# FILENAME: papers/motion/selected-theorems.txt\r\n" ++
    "\r\n" ++
    "  # Indented section comment\n" ++
    "CGD.Axioms.Universe\r\n" ++
    "CGD.Axioms.PhysicalUniverse # inline comment\n" ++
    "% LaTeX style comment\n" ++
    "\\relax\n" ++
    "\\noindent\\textbf{[L1]}\\quad\\leanindexentry{CGD.Particles.SpinStatistics}\n" ++
    "\\leanrefrecord{2}\\leanindexentry{CGD.Foundations.bracket_embed}\n" ++
    "\\noindent\\textbf{[L3]}\\quad\\hyperref[lean:X]{\\texttt{\\detokenize{CGD.Spacetime.Urbantke}}}\n" ++
    "CGD.Axioms.Universe\n"

  IO.FS.writeFile sampleFile content
  let parsed ← parseLeanRefs sampleFile

  let expected := [
    "CGD.Axioms.Universe",
    "CGD.Axioms.PhysicalUniverse",
    "CGD.Particles.SpinStatistics",
    "CGD.Foundations.bracket_embed",
    "CGD.Spacetime.Urbantke"
  ]

  if parsed != expected then
    IO.println s!"[FAIL] Expected parsed entries:\n  {expected}\nGot:\n  {parsed}"
    return 1

  IO.FS.removeDirAll dir
  IO.println "Success: Selected theorems flag and file parsing tests passed."
  return 0

#eval show IO Unit from do
  let res ← main
  if res != 0 then
    throw (IO.userError "Selected theorems parse test failed.")
