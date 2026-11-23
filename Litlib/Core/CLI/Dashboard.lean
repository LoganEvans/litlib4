-- FILENAME: @litlib4/Litlib/Core/CLI/Dashboard.lean

import Lean
import Litlib.Core.CLI.Engine

open Lean

namespace Litlib.Core.CLI

def formatDashboard (rootModule : Name) (globalData : GlobalData) (_ctx : CliContext) : String := Id.run do
  let mut lines : Array String := #[]
  let pushLine (l : String) : Array String → Array String := fun arr => arr.push l

  lines := pushLine "\n====================================================================" lines
  lines := pushLine s!"                        {rootModule.toString.toUpper} DASHBOARD" lines
  lines := pushLine "====================================================================" lines

  if globalData.papers.isEmpty && globalData.theorems.isEmpty then
    lines := pushLine "\n  [No tracked papers, theorems, or definitions found matching the filter.]\n" lines
    return String.intercalate "\n" lines.toList ++ "\n"

  if !globalData.papers.isEmpty then
    lines := pushLine "\n[LITERATURE AND EQUATIONS]" lines
    for paper in globalData.papers do
      let authDisplay := if paper.data.authors.isEmpty then "Unknown" else paper.data.authors.head!
      lines := pushLine s!"\n📖 {paper.paperId.toString} - {paper.data.title}" lines
      lines := pushLine s!"   ├─ Authors: {authDisplay} et al. ({paper.data.year})" lines
      if !paper.data.doi.isEmpty then
        lines := pushLine s!"   ├─ DOI: {paper.data.doi}" lines

      if paper.equations.isEmpty then
        lines := pushLine s!"   └─ Equations: [None tracked]" lines
      else
        lines := pushLine s!"   └─ Equations:" lines
        let sortedEqs := paper.equations.qsort fun a b => a.data.eqNum < b.data.eqNum
        let maxEqIdx := sortedEqs.size - 1
        let mut eqIdx := 0
        for eq in sortedEqs do
          let isProved := !eq.proofs.isEmpty && eq.proofs.any (fun p => !p.hasSorry)
          let icon := if isProved then "✔" else "⚠"
          let branch := if eqIdx == maxEqIdx then "└─" else "├─"
          let eqName := if eq.data.eqNum.isEmpty then "Unknown" else eq.data.eqNum

          lines := pushLine s!"      {branch} {icon} Equation {eqName} ({eq.declName})" lines
          eqIdx := eqIdx + 1

  if !globalData.theorems.isEmpty then
    let onlyDefs := globalData.theorems.filter (fun t => t.isDef)
    let onlyTheorems := globalData.theorems.filter (fun t => !t.isDef)

    if !onlyDefs.isEmpty then
      lines := pushLine "\n--------------------------------------------------------------------" lines
      lines := pushLine "[STANDALONE DEFINITIONS]" lines
      let sortedDefs := onlyDefs.qsort fun a b => a.declName.toString < b.declName.toString

      let mut complete := 0
      let mut incomplete := 0
      for defn in sortedDefs do
        if defn.hasSorry then incomplete := incomplete + 1 else complete := complete + 1
        let icon := if defn.hasSorry then "⚠" else "✔"

        lines := pushLine s!"\n {icon} {defn.desc} ({defn.declName})" lines

        if !defn.deps.isEmpty then
          let sortedDeps := defn.deps.qsort fun a b => a.paperId < b.paperId
          let maxDepIdx := sortedDeps.size - 1
          let mut depIdx := 0
          for dep in sortedDeps do
            let branch := if depIdx == maxDepIdx then "└─" else "├─"
            let eqName := if dep.eqNum.isEmpty then "Unknown" else dep.eqNum
            let depIcon := if dep.isProved then "✔" else "⚠"
            let formalizedStr := if dep.isProved then "Formalized" else "Unformalized"
            lines := pushLine s!"    {branch} Depends on: {dep.paperId} Eq {eqName} ({depIcon} {formalizedStr})" lines
            depIdx := depIdx + 1

      lines := pushLine s!"\nTotal Standalone Definitions: {onlyDefs.size}  |  Complete: {complete}  |  Incomplete: {incomplete}" lines

    if !onlyTheorems.isEmpty then
      lines := pushLine "\n--------------------------------------------------------------------" lines
      lines := pushLine "[STANDALONE THEOREMS]" lines
      let mut fullyProved := 0
      let mut incomplete := 0

      let sortedTheorems := onlyTheorems.qsort fun a b => a.declName.toString < b.declName.toString

      for thm in sortedTheorems do
        if thm.hasSorry then incomplete := incomplete + 1 else fullyProved := fullyProved + 1
        let icon := if thm.hasSorry then "⚠" else "✔"

        lines := pushLine s!"\n {icon} {thm.desc} ({thm.declName})" lines

        if !thm.deps.isEmpty then
          let sortedDeps := thm.deps.qsort fun a b => a.paperId < b.paperId
          let maxDepIdx := sortedDeps.size - 1
          let mut depIdx := 0
          for dep in sortedDeps do
            let branch := if depIdx == maxDepIdx then "└─" else "├─"
            let eqName := if dep.eqNum.isEmpty then "Unknown" else dep.eqNum
            let depIcon := if dep.isProved then "✔" else "⚠"
            let formalizedStr := if dep.isProved then "Formalized" else "Unformalized"
            lines := pushLine s!"    {branch} Depends on: {dep.paperId} Eq {eqName} ({depIcon} {formalizedStr})" lines
            depIdx := depIdx + 1

      lines := pushLine s!"\nTotal Standalone Theorems: {onlyTheorems.size}  |  Fully Proved: {fullyProved}  |  Incomplete: {incomplete}" lines

  lines := pushLine "\n====================================================================\n" lines
  return String.intercalate "\n" lines.toList ++ "\n"

def runDashboard (rootModule : Name) (globalData : GlobalData) (rawCtx : CliContext) : IO UInt32 := do
  let ctx ← hydrateCliContext rawCtx
  let out := formatDashboard rootModule globalData ctx
  if let some outP := ctx.outPath then
    writeOutputFile outP out
  else
    IO.print out
  return 0

end Litlib.Core.CLI
