-- FILENAME: @litlib4/Litlib/Core/CLI/Engine.lean

import Lean
import Litlib.Core

open Lean

namespace Litlib.Core.CLI

structure ProofInfo where
  declName : Name
  hasSorry : Bool
  deriving Inhabited

structure EquationInfo where
  declName : Name
  data : LitlibEqData
  proofs : Array ProofInfo
  deriving Inhabited

structure PaperInfo where
  paperId : Name
  data : LitlibData
  equations : Array EquationInfo
  deriving Inhabited

structure TheoremDep where
  eqName : Name
  paperId : String
  paperTitle : String
  eqNum : String
  isProved : Bool
  deriving Inhabited

structure StandaloneTheoremInfo where
  declName : Name
  desc : String
  hasSorry : Bool
  deps : Array TheoremDep
  isDef : Bool := false
  deriving Inhabited

structure GlobalData where
  papers : Array PaperInfo
  theorems : Array StandaloneTheoremInfo
  deriving Inhabited

structure CliContext where
  action : String := "dashboard"
  targetTheorems : Bool := false
  targetReferences : Bool := false
  theoremGlobs : List String := []
  referenceGlobs : List String := []
  litlibTheoremsOnly : Bool := false
  latexDir : Option String := none
  explicitFilters : Bool := false
  dependenciesOut : Option String := none
  dependenciesFormat : String := "dot"
  globMode : String := "any"
  filterTokens : List String := []
  leafOnly : Bool := false
  linters : List String := []
  fromFiles : List String := []
  rawFolderCandidates : List (String × String) := []
  selectionGroups : List (List String) := []
  outPath : Option String := none
  hydrated : Bool := false

def sanitizePathToModule (val : String) : String :=
  let cleanVal := val.replace "'" "" |>.replace "\"" ""
  let cleanVal := cleanVal.replace "\\" "/"
  let cleanVal := if cleanVal.endsWith ".lean" then (cleanVal.dropEnd 5).toString else cleanVal
  cleanVal.replace "/" "."

private def dedupStrings (xs : List String) : List String := Id.run do
  let mut acc : List String := []
  for x in xs do
    if !acc.contains x then
      acc := acc ++ [x]
  return acc

/--
Parses declaration designators from `selected-theorems.txt` or `.leanrefs` content.
Supports `#` line/inline comments, `%` comments, blank/CRLF lines,
`\leanindexentry{...}`, `\detokenize{...}`, and deduplication.
-/
def parseSelectionContent (content : String) : List String := Id.run do
  let mut refs : List String := []
  for rawLine in content.splitOn "\n" do
    let line := rawLine.replace "\r" ""
    let extracted :=
      if (line.splitOn "\\leanindexentry{").length > 1 then
        let parts := line.splitOn "\\leanindexentry{"
        (parts[1]!.splitOn "}")[0]!
      else if (line.splitOn "\\detokenize{").length > 1 then
        let parts := line.splitOn "\\detokenize{"
        (parts[1]!.splitOn "}")[0]!
      else
        line
    let withoutHash := (extracted.splitOn "#").head!
    let trimmed := withoutHash.trimAscii.toString
    if !trimmed.isEmpty && !trimmed.startsWith "\\" && !trimmed.startsWith "%" then
      for piece in trimmed.splitOn "," do
        let tok := sanitizePathToModule piece.trimAscii.toString
        if !tok.isEmpty && !refs.contains tok then
          refs := refs ++ [tok]
  return refs

def parseSelectionFile (path : System.FilePath) : IO (List String) := do
  if ← path.pathExists then
    try
      let content ← IO.FS.readFile path
      return parseSelectionContent content
    catch _ =>
      return []
  else
    return []

def resolveSelectionFileSpec (spec : String) : IO (Except String (List String)) := do
  let clean := spec.trimAscii.toString.replace "'" "" |>.replace "\"" ""
  let rawPathStr := if clean.startsWith "@" then (clean.drop 1).toString else clean
  if rawPathStr.isEmpty then
    return .error "Empty selection path."

  let p1 := System.FilePath.mk rawPathStr
  let p2 := System.FilePath.mk ".." / rawPathStr
  let resolvedOpt ← do
    if ← p1.pathExists then pure (some p1)
    else if ← p2.pathExists then pure (some p2)
    else pure none

  let some basePath := resolvedOpt
    | return .error s!"Selection path '{spec}' was not found."

  if ← basePath.isDir then
    let selFile := basePath / "selected-theorems.txt"
    if ← selFile.pathExists then
      return .ok (← parseSelectionFile selFile)
    let mut dirRefs : List String := []
    let mut foundLeanRefs := false
    try
      for entry in ← basePath.readDir do
        if entry.path.extension == some "leanrefs" then
          foundLeanRefs := true
          let r ← parseSelectionFile entry.path
          dirRefs := dedupStrings (dirRefs ++ r)
    catch _ => pure ()
    if foundLeanRefs then
      return .ok dirRefs
    return .error s!"Selection directory '{spec}' does not contain 'selected-theorems.txt'."
  else
    return .ok (← parseSelectionFile basePath)

def applyDefaultContextFallbacks (ctxIn : CliContext) : CliContext := Id.run do
  let mut ctx := ctxIn
  if !ctx.fromFiles.isEmpty || !ctx.selectionGroups.isEmpty then
    return ctx

  if ctx.action == "code-summary" && !ctx.targetTheorems && !ctx.targetReferences then
    if ctx.latexDir.isSome || ctx.litlibTheoremsOnly then
      ctx := {
        ctx with
        litlibTheoremsOnly := true
        targetTheorems := true
        theoremGlobs := ["all"]
        targetReferences := true
        referenceGlobs := ["all"]
      }
    else
      ctx := {
        ctx with
        targetTheorems := true
        theoremGlobs := ["all"]
        targetReferences := true
        referenceGlobs := ["all"]
      }

  if !ctx.targetTheorems && !ctx.targetReferences then
    if ctx.action == "bibtex" then
      ctx := { ctx with targetReferences := true, referenceGlobs := ["all"] }
    else if ctx.action == "dashboard" || ctx.action == "dependencies" ||
            ctx.action == "outline" || ctx.action == "lint" then
      ctx := {
        ctx with
        targetTheorems := true
        theoremGlobs := ["all"]
        targetReferences := true
        referenceGlobs := ["all"]
      }
      if ctx.action == "outline" && ctx.filterTokens.isEmpty then
        ctx := { ctx with filterTokens := ["all"] }

  return ctx

def hydrateCliContextWithErrors (ctx : CliContext) : IO (Except String CliContext) := do
  if ctx.hydrated then
    return .ok ctx

  let hadUserExplicitFilters := ctx.explicitFilters
  let mut c := { ctx with hydrated := true }
  let mut loadedGroups : List (List String) := []

  -- 1. Upgrade inline folder/file candidates if they resolve to an existing file or a
  --    directory containing `selected-theorems.txt` (without hijacking normal Lean module dirs)
  for (sanTok, rawTok) in c.rawFolderCandidates do
    let cleanRaw := rawTok.trimAscii.toString.replace "'" "" |>.replace "\"" ""
    let candPath := System.FilePath.mk cleanRaw
    if ← candPath.pathExists then
      let isDir := ← candPath.isDir
      let selInDir := candPath / "selected-theorems.txt"
      if !isDir then
        let entries ← parseSelectionFile candPath
        loadedGroups := loadedGroups ++ [entries]
        c := {
          c with
          filterTokens := c.filterTokens.filter (· != sanTok)
          theoremGlobs := c.theoremGlobs.filter (· != sanTok)
          referenceGlobs := c.referenceGlobs.filter (· != sanTok)
        }
      else if ← selInDir.pathExists then
        let entries ← parseSelectionFile selInDir
        loadedGroups := loadedGroups ++ [entries]
        c := {
          c with
          filterTokens := c.filterTokens.filter (· != sanTok)
          theoremGlobs := c.theoremGlobs.filter (· != sanTok)
          referenceGlobs := c.referenceGlobs.filter (· != sanTok)
        }

  -- 2. Resolve explicit `--from-file` and inline `.txt` / `.leanrefs` / `@...` specs
  for spec in c.fromFiles do
    match ← resolveSelectionFileSpec spec with
    | .error err => return .error err
    | .ok entries => loadedGroups := loadedGroups ++ [entries]

  if !loadedGroups.isEmpty then
    let flatEntries := dedupStrings loadedGroups.flatten
    let cleanThms := if c.theoremGlobs == ["all"] && !c.filterTokens.contains "all" then [] else c.theoremGlobs
    let cleanRefs := if c.referenceGlobs == ["all"] && !c.filterTokens.contains "all" then [] else c.referenceGlobs
    c := {
      c with
      selectionGroups := c.selectionGroups ++ loadedGroups
      targetTheorems := true
      theoremGlobs := dedupStrings (cleanThms ++ flatEntries)
      targetReferences := true
      referenceGlobs := dedupStrings (cleanRefs ++ flatEntries)
      litlibTheoremsOnly := false
      explicitFilters := true
    }

  -- 3. Auto-discover `selected-theorems.txt` and `*.leanrefs` inside `--latex=DIR`
  if let some dirStr := c.latexDir then
    let dir := System.FilePath.mk dirStr
    if ← dir.isDir then
      let mut dirRefs : List String := []
      if !hadUserExplicitFilters && loadedGroups.isEmpty then
        let selPath := dir / "selected-theorems.txt"
        if ← selPath.pathExists then
          dirRefs := dedupStrings (dirRefs ++ (← parseSelectionFile selPath))
      try
        for entry in ← dir.readDir do
          if entry.path.extension == some "leanrefs" then
            let refs ← parseSelectionFile entry.path
            dirRefs := dedupStrings (dirRefs ++ refs)
      catch _ => pure ()

      if !dirRefs.isEmpty then
        let baseThms := c.theoremGlobs.filter (· != "all")
        let baseRefs := c.referenceGlobs.filter (· != "all")
        c := {
          c with
          targetTheorems := true
          theoremGlobs := dedupStrings (baseThms ++ dirRefs)
          targetReferences := true
          referenceGlobs := dedupStrings (baseRefs ++ dirRefs)
          litlibTheoremsOnly := false
          explicitFilters := true
        }

  c := applyDefaultContextFallbacks c
  return .ok c

def hydrateCliContext (ctx : CliContext) : IO CliContext := do
  match ← hydrateCliContextWithErrors ctx with
  | .ok c => return c
  | .error _ => return { ctx with hydrated := true }

def writeOutputFile (pathStr : String) (content : String) : IO Unit := do
  let filePath := System.FilePath.mk pathStr
  if let some parent := filePath.parent then
    if parent.toString != "" && parent.toString != "." then
      IO.FS.createDirAll parent
  IO.FS.writeFile filePath content

def myDropRight (s : String) (n : Nat) : String :=
  let chars := s.toList
  if chars.length <= n then "" else String.ofList (chars.take (chars.length - n))

def myDropLeft (s : String) (n : Nat) : String :=
  String.ofList (s.toList.drop n)

def globMatch (pat target : String) : Bool :=
  let p := pat.trimAscii.toString.replace ".*" "*"
  if p == "" then false
  else if p == "*" || p == "all" then true
  else if p.startsWith "^" && p.endsWith "$" then
    target == (myDropRight (myDropLeft p 1) 1).replace "*" ""
  else if p.startsWith "^" then
    target.startsWith ((myDropLeft p 1).replace "*" "")
  else if p.endsWith "$" then
    target.endsWith ((myDropRight p 1).replace "*" "")
  else Id.run do
    let parts := p.splitOn "*" |>.filter (· ≠ "")
    let mut curr := target
    let mut ok := true
    for part in parts do
      let splitted := curr.splitOn part
      if splitted.length <= 1 then
        ok := false
        break
      else
        curr := String.intercalate part (splitted.drop 1)
    return ok

def matchesAnyGlob (globs : List String) (target : String) : Bool :=
  if globs.isEmpty then false else globs.any (fun pat => globMatch pat target)

def hasSorryInExpr (e : Expr) : Bool :=
  e.foldConsts false fun n b => b || n == ``sorryAx

def constantBodyValue? (info : ConstantInfo) : Option Expr :=
  match info with
  | .defnInfo d => some d.value
  | .thmInfo t => some t.value
  | _ => none

def checkHasSorry (info : ConstantInfo) : Bool :=
  match constantBodyValue? info with
  | some v => hasSorryInExpr v
  | none =>
    match info with
    | ConstantInfo.axiomInfo _ => true
    | ConstantInfo.opaqueInfo _ => true
    | _ => false

private def isExternalLibraryModule (modStr : String) : Bool :=
  modStr == "Init" || modStr.startsWith "Init." ||
  modStr == "Std" || modStr.startsWith "Std." ||
  modStr == "Lean" || modStr.startsWith "Lean." ||
  modStr == "Mathlib" || modStr.startsWith "Mathlib." ||
  modStr == "Batteries" || modStr.startsWith "Batteries." ||
  modStr == "Aesop" || modStr.startsWith "Aesop." ||
  modStr == "Qq" || modStr.startsWith "Qq." ||
  modStr == "ProofWidgets" || modStr.startsWith "ProofWidgets." ||
  modStr == "ImportGraph" || modStr.startsWith "ImportGraph." ||
  modStr == "Lake" || modStr.startsWith "Lake." ||
  modStr == "Cli" || modStr.startsWith "Cli."

def extractAllTheorems (env : Environment) (rawCtx : CliContext) : CoreM GlobalData := do
  let ctx ← (hydrateCliContext rawCtx : IO CliContext)
  let mut finalPaperMap : NameMap PaperInfo := {}
  let mut eqMap : NameMap EquationInfo := {}

  -- 1. Discover Papers
  for (declName, _) in env.constants.toList do
    if let some paperData := litlibPaperExt.find? env declName then
      let pId := Name.mkSimple paperData.id
      finalPaperMap := finalPaperMap.insert pId { paperId := pId, data := paperData, equations := #[] }

  -- 2. Discover Equations
  for (declName, _) in env.constants.toList do
    if let some eqData := litlibEqExt.find? env declName then
      eqMap := eqMap.insert declName { declName := declName, data := eqData, proofs := #[] }

  -- 3. Discover Proofs for the Equations
  for (declName, info) in env.constants.toList do
    let targetName := info.type.getAppFn.constName?
    if let some tn := targetName then
      let isAuto :=
        declName.isInternal ||
        (match declName with
        | .str _ s => s == "mk" || s == "rec" || s == "casesOn" || s == "recOn" || s == "noConfusion" || s == "noConfusionType" || s == "injEq"
        | _ => false)
      if !isAuto && declName != tn then
        if let some eInfo := eqMap.find? tn then
          let hSorry := checkHasSorry info
          let newEInfo := { eInfo with proofs := eInfo.proofs.push { declName := declName, hasSorry := hSorry } }
          eqMap := eqMap.insert tn newEInfo

  -- 4. Discover Standalone Theorems, Definitions, and their Equation Dependencies
  let mut standaloneTheorems : Array StandaloneTheoremInfo := #[]
  for (declName, info) in env.constants.toList do
    if let some desc := litlibTrackExt.find? env declName then
      let isDef := match info with | .thmInfo _ => false | _ => true
      let hSorry := checkHasSorry info

      let mut usedConsts : NameSet := {}
      usedConsts := info.type.foldConsts usedConsts (fun c acc => acc.insert c)
      if let some v := constantBodyValue? info then
        usedConsts := v.foldConsts usedConsts (fun c acc => acc.insert c)

      let mut deps : Array TheoremDep := #[]
      for c in usedConsts.toList do
        if let some eInfo := eqMap.find? c then
          let isProved := !eInfo.proofs.isEmpty && eInfo.proofs.any (fun p => !p.hasSorry)
          let pIdName := Name.mkSimple eInfo.data.paperId
          let pTitle := if let some pInfo := finalPaperMap.find? pIdName then pInfo.data.title else "Unknown Paper"

          if !(deps.any fun d => d.eqName == c) then
            deps := deps.push {
              eqName := c
              paperId := eInfo.data.paperId
              paperTitle := pTitle
              eqNum := eInfo.data.eqNum
              isProved := isProved
            }

      standaloneTheorems := standaloneTheorems.push {
        declName := declName,
        desc := desc,
        hasSorry := hSorry,
        deps := deps,
        isDef := isDef
      }

  -- 5. Nest Equations under Papers
  for (_, eqInfo) in eqMap.toList do
    let pId := Name.mkSimple eqInfo.data.paperId
    if let some pInfo := finalPaperMap.find? pId then
      let newPInfo := { pInfo with equations := pInfo.equations.push eqInfo }
      finalPaperMap := finalPaperMap.insert pId newPInfo

  let mut finalPapers := #[]
  for (_, p) in finalPaperMap.toList do
    finalPapers := finalPapers.push p

  finalPapers := finalPapers.qsort fun a b =>
    if a.data.year != b.data.year then a.data.year < b.data.year
    else a.data.title < b.data.title

  -- 6. Apply User Filters
  let mut filteredTheorems := #[]
  if ctx.targetTheorems then
    for thm in standaloneTheorems do
      let modNameStr := match env.getModuleIdxFor? thm.declName with
        | some idx => env.header.moduleNames[idx.toNat]!.toString
        | none => ""
      if matchesAnyGlob ctx.theoremGlobs thm.declName.toString || matchesAnyGlob ctx.theoremGlobs modNameStr then
        filteredTheorems := filteredTheorems.push thm

  let mut filteredPapers := #[]
  if ctx.targetReferences then
    let mut reachableEqs : NameSet := {}
    if !matchesAnyGlob ctx.referenceGlobs "all" then
      let allFilterGlobs := ctx.theoremGlobs ++ ctx.referenceGlobs
      let mut visited : NameSet := {}
      let mut queue : Array Name := #[]

      for (declName, _) in env.constants.toList do
        if !declName.isInternal then
          let modNameStr := match env.getModuleIdxFor? declName with
            | some idx => env.header.moduleNames[idx.toNat]!.toString
            | none => ""
          if !isExternalLibraryModule modNameStr then
            if matchesAnyGlob allFilterGlobs declName.toString ||
               (!modNameStr.isEmpty && matchesAnyGlob allFilterGlobs modNameStr) then
              visited := visited.insert declName
              queue := queue.push declName

      let mut qIdx := 0
      while qIdx < queue.size do
        let curr := queue[qIdx]!
        qIdx := qIdx + 1
        if eqMap.contains curr then
          reachableEqs := reachableEqs.insert curr
        if let some info := env.find? curr then
          let mut consts : NameSet := {}
          consts := info.type.foldConsts consts (fun c acc => acc.insert c)
          if let some v := constantBodyValue? info then
            let mut valConsts : NameSet := {}
            valConsts := v.foldConsts valConsts (fun c acc => acc.insert c)
            for vc in valConsts.toList do
              if vc != curr && vc.isInternal && vc.getPrefix == curr then
                if let some auxInfo := env.find? vc then
                  consts := auxInfo.type.foldConsts consts (fun ac acc => acc.insert ac)
                  if let some auxVal := constantBodyValue? auxInfo then
                    consts := auxVal.foldConsts consts (fun ac acc => acc.insert ac)
              else
                consts := consts.insert vc
          if let .inductInfo ind := info then
            for ctor in ind.ctors do
              if let some ctorInfo := env.find? ctor then
                consts := ctorInfo.type.foldConsts consts (fun c acc => acc.insert c)

          for c in consts.toList do
            if eqMap.contains c then
              reachableEqs := reachableEqs.insert c
            if eqMap.contains c.getPrefix then
              reachableEqs := reachableEqs.insert c.getPrefix
            if !visited.contains c then
              let cModStr := match env.getModuleIdxFor? c with
                | some idx => env.header.moduleNames[idx.toNat]!.toString
                | none => ""
              if !isExternalLibraryModule cModStr then
                visited := visited.insert c
                queue := queue.push c

    for p in finalPapers do
      let paperMatches := matchesAnyGlob ctx.referenceGlobs p.paperId.toString
      let mut keptEqs := #[]
      for eq in p.equations do
        let modNameStr := match env.getModuleIdxFor? eq.declName with
          | some idx => env.header.moduleNames[idx.toNat]!.toString
          | none => ""
        if paperMatches ||
           matchesAnyGlob ctx.referenceGlobs eq.declName.toString ||
           matchesAnyGlob ctx.referenceGlobs modNameStr ||
           reachableEqs.contains eq.declName then
          keptEqs := keptEqs.push eq
      if paperMatches || !keptEqs.isEmpty then
        filteredPapers := filteredPapers.push { p with equations := if paperMatches then p.equations else keptEqs }

  return { papers := filteredPapers, theorems := filteredTheorems }

end Litlib.Core.CLI
