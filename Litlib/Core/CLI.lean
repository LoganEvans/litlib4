-- FILENAME: @litlib4/Litlib/Core/CLI.lean

import Lean
import Litlib.Core.CLI.Engine
import Litlib.Core.CLI.Bibtex
import Litlib.Core.CLI.CodeSummary
import Litlib.Core.CLI.Dashboard
import Litlib.Core.CLI.Help
import Litlib.Core.CLI.Dependencies
import Litlib.Core.CLI.Outline
import Litlib.Core.CLI.Lint

open Lean

namespace Litlib.Core.CLI

def isExplicitSelectionToken (raw : String) : Bool :=
  let clean := raw.trimAscii.toString.replace "'" "" |>.replace "\"" ""
  clean.startsWith "@" || clean.endsWith ".txt" || clean.endsWith ".leanrefs"

private def splitSelectionAndGlobs (rawVal : String) :
    List String × List String × List (String × String) := Id.run do
  let mut selSpecs : List String := []
  let mut globs : List String := []
  let mut folderCands : List (String × String) := []
  for piece in rawVal.splitOn "," do
    let trimmed := piece.trimAscii.toString
    if !trimmed.isEmpty then
      if isExplicitSelectionToken trimmed then
        selSpecs := selSpecs ++ [trimmed]
      else
        let san := sanitizePathToModule trimmed
        if !san.isEmpty then
          globs := globs ++ [san]
          if !isMagicFilterToken san && !trimmed.endsWith ".lean" then
            folderCands := folderCands ++ [(san, trimmed)]
  return (selSpecs, globs, folderCands)

private def applyFilterTokens (ctx : CliContext) (rawVal : String) : CliContext := Id.run do
  let (selSpecs, tokens, folderCands) := splitSelectionAndGlobs rawVal
  let mut c := {
    ctx with
    fromFiles := ctx.fromFiles ++ selSpecs
    rawFolderCandidates := ctx.rawFolderCandidates ++ folderCands
    filterTokens := ctx.filterTokens ++ tokens
  }
  if !selSpecs.isEmpty && tokens.isEmpty then
    return { c with explicitFilters := true }

  if tokens.isEmpty || tokens == ["all"] || tokens == ["*"] then
    c := { c with targetTheorems := true, theoremGlobs := ["all"], targetReferences := true, referenceGlobs := ["all"] }
  else if tokens == ["litlib_track"] then
    if selSpecs.isEmpty then
      c := { c with litlibTheoremsOnly := true, targetTheorems := true, theoremGlobs := ["all"], targetReferences := true, referenceGlobs := ["all"] }
    else
      c := { c with explicitFilters := true }
  else if tokens == ["leaf"] || tokens == ["leaves"] then
    if selSpecs.isEmpty then
      c := { c with leafOnly := true, targetTheorems := true, theoremGlobs := ["all"], targetReferences := true, referenceGlobs := ["all"] }
    else
      c := { c with leafOnly := true, explicitFilters := true }
  else if tokens == ["theorem"] || tokens == ["theorems"] then
    c := { c with targetTheorems := true, theoremGlobs := if selSpecs.isEmpty then ["all"] else c.theoremGlobs, targetReferences := false, explicitFilters := true }
  else if tokens == ["reference"] || tokens == ["references"] then
    c := { c with targetTheorems := false, targetReferences := true, referenceGlobs := if selSpecs.isEmpty then ["all"] else c.referenceGlobs, explicitFilters := true }
  else
    let hasLeaf := tokens.any (fun t => t == "leaf" || t == "leaves")
    let nonMagic := tokens.filter (fun t => !isMagicFilterToken t)
    let effGlobs := if nonMagic.isEmpty && selSpecs.isEmpty then ["all"] else nonMagic
    c := {
      c with
      leafOnly := c.leafOnly || hasLeaf
      targetTheorems := true
      theoremGlobs := c.theoremGlobs ++ effGlobs
      targetReferences := true
      referenceGlobs := c.referenceGlobs ++ effGlobs
      explicitFilters := c.explicitFilters || !nonMagic.isEmpty || !selSpecs.isEmpty
    }
  return c

def parseArgs (args : List String) : CliContext := Id.run do
  let mut ctx : CliContext := {}
  let mut explicitAction : Option String := none

  let setPrimaryAction (cur : Option String) (act : String) : Option String :=
    match cur with
    | none => some act
    | some prev => if prev == act then some act else some "error"

  for arg in args do
    if arg == "--help" || arg == "-h" then
      explicitAction := some "help"
      ctx := { ctx with action := "help" }
    else if arg == "--dashboard" then
      explicitAction := setPrimaryAction explicitAction "dashboard"
      ctx := { ctx with action := explicitAction.getD "dashboard" }
    else if arg.startsWith "--dashboard=" then
      explicitAction := setPrimaryAction explicitAction "dashboard"
      let (selSpecs, globs, folderCands) := splitSelectionAndGlobs (arg.drop 12).toString
      ctx := {
        ctx with
        action := explicitAction.getD "dashboard"
        fromFiles := ctx.fromFiles ++ selSpecs
        rawFolderCandidates := ctx.rawFolderCandidates ++ folderCands
        targetTheorems := ctx.targetTheorems || !globs.isEmpty
        theoremGlobs := ctx.theoremGlobs ++ globs
        targetReferences := ctx.targetReferences || !globs.isEmpty
        referenceGlobs := ctx.referenceGlobs ++ globs
        filterTokens := ctx.filterTokens ++ globs
        explicitFilters := true
      }
    else if arg.startsWith "--latex=" then
      explicitAction := setPrimaryAction explicitAction "code-summary"
      let dir := (arg.drop 8).toString
      ctx := { ctx with action := explicitAction.getD "code-summary", latexDir := some dir }
    else if arg == "--latex" then
      explicitAction := setPrimaryAction explicitAction "code-summary"
      ctx := { ctx with action := explicitAction.getD "code-summary", latexDir := some "latex-artifacts" }
    else if arg.startsWith "--code-summary=" then
      explicitAction := setPrimaryAction explicitAction "code-summary"
      ctx := { ctx with action := explicitAction.getD "code-summary" }
      ctx := applyFilterTokens ctx (arg.drop 15).toString
    else if arg == "--code-summary" then
      explicitAction := setPrimaryAction explicitAction "code-summary"
      ctx := { ctx with action := explicitAction.getD "code-summary" }
    else if arg.startsWith "--outline=" then
      explicitAction := setPrimaryAction explicitAction "outline"
      ctx := { ctx with action := explicitAction.getD "outline" }
      ctx := applyFilterTokens ctx (arg.drop 10).toString
    else if arg == "--outline" then
      explicitAction := setPrimaryAction explicitAction "outline"
      ctx := { ctx with action := explicitAction.getD "outline" }
    else if arg.startsWith "--lint=" then
      explicitAction := setPrimaryAction explicitAction "lint"
      let lintNames := (arg.drop 7).toString.splitOn "," |>.map (fun s => s.trimAscii.toString) |>.filter (· != "")
      ctx := { ctx with action := explicitAction.getD "lint", linters := ctx.linters ++ lintNames }
    else if arg == "--lint" then
      explicitAction := setPrimaryAction explicitAction "lint"
      ctx := { ctx with action := explicitAction.getD "lint", linters := ["all"] }
    else if arg.startsWith "--glob-mode=" then
      let mode := (arg.drop 12).trimAscii.toString
      if mode == "any" || mode == "all" then
        ctx := { ctx with globMode := mode }
      else
        explicitAction := some "error"
        ctx := { ctx with action := "error" }
    else if arg == "--bibtex" then
      explicitAction := setPrimaryAction explicitAction "bibtex"
      ctx := { ctx with action := explicitAction.getD "bibtex" }
    else if arg.startsWith "--bibtex=" then
      explicitAction := setPrimaryAction explicitAction "bibtex"
      let (selSpecs, globs, folderCands) := splitSelectionAndGlobs (arg.drop 9).toString
      ctx := {
        ctx with
        action := explicitAction.getD "bibtex"
        fromFiles := ctx.fromFiles ++ selSpecs
        rawFolderCandidates := ctx.rawFolderCandidates ++ folderCands
        targetReferences := ctx.targetReferences || !globs.isEmpty
        referenceGlobs := ctx.referenceGlobs ++ globs
        explicitFilters := true
      }
    else if arg.startsWith "--theorem=" then
      let (selSpecs, globs, folderCands) := splitSelectionAndGlobs (arg.drop 10).toString
      ctx := {
        ctx with
        fromFiles := ctx.fromFiles ++ selSpecs
        rawFolderCandidates := ctx.rawFolderCandidates ++ folderCands
        targetTheorems := ctx.targetTheorems || !globs.isEmpty
        theoremGlobs := ctx.theoremGlobs ++ globs
        filterTokens := ctx.filterTokens ++ globs
        explicitFilters := true
      }
    else if arg == "--theorem" then
      ctx := { ctx with targetTheorems := true, theoremGlobs := ctx.theoremGlobs ++ ["all"], explicitFilters := true }
    else if arg.startsWith "--reference=" then
      let (selSpecs, globs, folderCands) := splitSelectionAndGlobs (arg.drop 12).toString
      ctx := {
        ctx with
        fromFiles := ctx.fromFiles ++ selSpecs
        rawFolderCandidates := ctx.rawFolderCandidates ++ folderCands
        targetReferences := ctx.targetReferences || !globs.isEmpty
        referenceGlobs := ctx.referenceGlobs ++ globs
        explicitFilters := true
      }
    else if arg == "--reference" then
      ctx := { ctx with targetReferences := true, referenceGlobs := ctx.referenceGlobs ++ ["all"], explicitFilters := true }
    else if arg.startsWith "--from-file=" || arg.startsWith "--theorems-file=" then
      let rawFiles := if arg.startsWith "--from-file=" then (arg.drop 12).toString else (arg.drop 16).toString
      let specs := rawFiles.splitOn "," |>.map (fun s => s.trimAscii.toString) |>.filter (· != "")
      if specs.isEmpty then
        explicitAction := some "error"
        ctx := { ctx with action := "error" }
      else
        ctx := { ctx with fromFiles := ctx.fromFiles ++ specs, explicitFilters := true }
    else if arg == "--from-file" || arg == "--theorems-file" then
      explicitAction := some "error"
      ctx := { ctx with action := "error" }
    else if arg.startsWith "--out=" then
      let outP := (arg.drop 6).trimAscii.toString
      if outP.isEmpty then
        explicitAction := some "error"
        ctx := { ctx with action := "error" }
      else
        ctx := { ctx with outPath := some outP }
    else if arg == "--out" then
      explicitAction := some "error"
      ctx := { ctx with action := "error" }
    else if arg == "--all" then
      ctx := { ctx with targetTheorems := true, theoremGlobs := ["all"], targetReferences := true, referenceGlobs := ["all"], explicitFilters := true }
    else if arg == "--dependencies" then
      explicitAction := setPrimaryAction explicitAction "dependencies"
      ctx := { ctx with action := explicitAction.getD "dependencies", dependenciesOut := some "dependencies.dot", dependenciesFormat := "dot" }
    else if arg.startsWith "--dependencies=" then
      explicitAction := setPrimaryAction explicitAction "dependencies"
      let path := (arg.drop 15).toString
      if path.endsWith ".dot" then
        ctx := { ctx with action := explicitAction.getD "dependencies", dependenciesOut := some path, dependenciesFormat := "dot" }
      else if path.endsWith ".json" then
        ctx := { ctx with action := explicitAction.getD "dependencies", dependenciesOut := some path, dependenciesFormat := "json" }
      else
        explicitAction := some "error"
        ctx := { ctx with action := "error" }

  if explicitAction == some "error" then
    return { ctx with action := "error" }

  return applyDefaultContextFallbacks ctx

def nameToFilePath : Name → System.FilePath
  | .anonymous => System.FilePath.mk "."
  | .str .anonymous s => System.FilePath.mk s
  | .str p s => nameToFilePath p / s
  | .num p _ => nameToFilePath p

partial def findOleans (dir : System.FilePath) (pref : Name) : IO (Array Name) := do
  let mut arr := #[]
  try
    for entry in ← dir.readDir do
      if ← entry.path.isDir then
        let nextPref := if pref == Name.anonymous then Name.mkSimple entry.fileName else pref ++ Name.mkSimple entry.fileName
        arr := arr ++ (← findOleans entry.path nextPref)
      else if entry.path.extension == some "olean" then
        if let some stem := entry.path.fileStem then
          let modName := if pref == Name.anonymous then Name.mkSimple stem else pref ++ Name.mkSimple stem
          let relPath := (nameToFilePath modName).withExtension "lean"
          let isPkg := dir.toString.contains ".lake/packages"
          let srcExists := (← relPath.pathExists) || (← (System.FilePath.mk "src" / relPath).pathExists) ||
                           (← (System.FilePath.mk "Tests" / relPath).pathExists) || isPkg
          if srcExists then
            arr := arr.push modName
  catch _ => pure ()
  return arr

def discoverModules (rootModule : Name) : IO (Array Name) := do
  let sp ← Lean.searchPathRef.get
  let mut allMods := #[]

  let targetRoots := if rootModule == `Litlib then #[`Litlib] else #[`Litlib, rootModule]

  for targetRoot in targetRoots do
    let rootPath := nameToFilePath targetRoot
    for p in sp do
      let rootOlean := (p / rootPath).withExtension "olean"
      if ← rootOlean.pathExists then
        if !allMods.contains targetRoot then allMods := allMods.push targetRoot

      let rootDir := p / rootPath
      if ← rootDir.isDir then
        let mods ← findOleans rootDir targetRoot
        for m in mods do
          if !allMods.contains m then allMods := allMods.push m

  if allMods.isEmpty then return #[rootModule] else return allMods

def parseLeanRefs (path : System.FilePath) : IO (List String) :=
  parseSelectionFile path

def runCli (rootModule : Name) (args : List String) : IO UInt32 := do
  let mut ctx := parseArgs args

  if ctx.action == "help" then
    return ← printHelp
  if ctx.action == "error" then
    IO.println "Error: Invalid argument passed to CLI."
    return 1

  match ← hydrateCliContextWithErrors ctx with
  | .error err =>
    IO.println s!"Error: {err}"
    return 1
  | .ok hydrated =>
    ctx := hydrated

  Lean.initSearchPath (← Lean.findSysroot)
  let mut sp ← Lean.searchPathRef.get

  let candidates := #[
    System.FilePath.mk ".lake" / "build" / "lib" / "lean",
    System.FilePath.mk ".lake" / "build" / "lib",
    System.FilePath.mk "build" / "lib" / "lean",
    System.FilePath.mk "build" / "lib",
    System.FilePath.mk ".." / "litlib4" / ".lake" / "build" / "lib" / "lean"
  ]
  for c in candidates do
    if ← c.isDir then
      if !sp.contains c then sp := c :: sp

  let packagesDir := System.FilePath.mk ".lake" / "packages"
  if ← packagesDir.isDir then
    for entry in ← packagesDir.readDir do
      let pkgLib1 := entry.path / "build" / "lib"
      let pkgLib2 := entry.path / ".lake" / "build" / "lib"
      let pkgLib3 := entry.path / ".lake" / "build" / "lib" / "lean"
      if ← pkgLib1.isDir then if !sp.contains pkgLib1 then sp := pkgLib1 :: sp
      if ← pkgLib2.isDir then if !sp.contains pkgLib2 then sp := pkgLib2 :: sp
      if ← pkgLib3.isDir then if !sp.contains pkgLib3 then sp := pkgLib3 :: sp

  Lean.searchPathRef.set sp

  let modules ← discoverModules rootModule

  if modules.isEmpty then
    IO.println s!"No compiled modules found for {rootModule}. Did you run 'lake build'?"
    return 1

  unsafe Lean.enableInitializersExecution
  let env ← Lean.importModules (modules.map (fun m => { module := m, importAll := true })) {} (loadExts := true)
  let (globalData, _) ← (extractAllTheorems env ctx).toIO { fileName := "<litlib>", fileMap := default } { env := env }

  if ctx.action == "dashboard" then
    return ← runDashboard rootModule globalData ctx
  else if ctx.action == "code-summary" then
    return ← runCodeSummary rootModule env globalData ctx
  else if ctx.action == "outline" then
    return ← runOutline rootModule env globalData ctx
  else if ctx.action == "lint" then
    return ← runLint rootModule env globalData ctx
  else if ctx.action == "bibtex" then
    return ← runBibtex globalData ctx
  else if ctx.action == "dependencies" then
    return ← runDependencies rootModule env globalData ctx
  else if ctx.action == "error" then
    IO.println "Error: Invalid argument passed to CLI."
    return 1
  else
    IO.println s!"Unknown action: {ctx.action}"
    return 1

end Litlib.Core.CLI
