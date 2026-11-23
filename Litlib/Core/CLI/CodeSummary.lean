-- FILENAME: @litlib4/Litlib/Core/CLI/CodeSummary.lean

import Lean
import Litlib.Core.CLI.Engine
import Litlib.Core.CLI.Bibtex
import Litlib.Core.CLI.Latex

open Lean Meta

namespace Litlib.Core.CLI

def modNameToFilePath : Name → System.FilePath
  | .anonymous => System.FilePath.mk "."
  | .str .anonymous s => System.FilePath.mk s
  | .str p s => modNameToFilePath p / s
  | .num p _ => modNameToFilePath p

/-- Substring check helper -/
private def stringContains (s sub : String) : Bool :=
  (s.splitOn sub).length > 1

/-- Strictly pattern matches the tail of the Name to filter auto-generated junk -/
def isAuto (n : Name) : Bool :=
  n.isInternal ||
  match n with
  | .str _ s =>
    s == "mk" || s == "rec" || s == "casesOn" || s == "recOn" ||
    s == "noConfusion" || s == "noConfusionType" || s == "injEq" || s == "congr_simp" ||
    s == "ctorElim" || s == "ctorElimType" || s == "ctorIdx" || s == "toCtorIdx" ||
    s == "enumList" || s == "ofNat" || s == "decEq" || s == "beq" ||
    s == "below" || s == "brecOn" || s == "elim" || s == "repr" || s == "reprPrec" ||
    s.startsWith "match_" || s.startsWith "proof_" || s.startsWith "eq_" ||
    s.startsWith "sizeOf" || s.startsWith "inst" || s.startsWith "_aux" ||
    s.startsWith "enumList_" || s.startsWith "ofNat_" || s.startsWith "decEq_" ||
    s.startsWith "beq_" ||
    s.endsWith "inj" || s.endsWith "ext" || s.endsWith "ext_iff" ||
    s.endsWith "_paper_meta"
  | _ => false

/-- Attempts to locate the .lean source file for a given module. -/
def findSourceFile (modName : Name) : IO (Option System.FilePath) := do
  let sp ← Lean.searchPathRef.get
  let relPath := (modNameToFilePath modName).withExtension "lean"

  if let some oleanPath ← Lean.SearchPath.findWithExt sp "olean" modName then
    let mut curr := oleanPath
    let mut depth := 0
    let mut temp := modName
    while temp != .anonymous do
      match temp with
      | .str p _ => depth := depth + 1; temp := p
      | .num p _ => depth := depth + 1; temp := p
      | .anonymous => break

    for _ in [0:depth] do
      if let some parent := curr.parent then curr := parent

    if curr.fileName == some "lean" then curr := curr.parent.getD curr
    if curr.fileName == some "lib" then curr := curr.parent.getD curr
    if curr.fileName == some "build" then curr := curr.parent.getD curr
    if curr.fileName == some ".lake" then curr := curr.parent.getD curr

    let candidates := #[
      curr / relPath,
      curr / "src" / relPath,
      curr / "lib" / relPath
    ]
    for c in candidates do
      if ← c.pathExists then return some c

  let candidates := #[
    relPath,
    System.FilePath.mk "src" / relPath,
    System.FilePath.mk "lib" / relPath
  ]
  for c in candidates do
    if ← c.pathExists then return some c

  let packagesDir := System.FilePath.mk ".lake" / "packages"
  if ← packagesDir.isDir then
    for entry in ← packagesDir.readDir do
      let pkgSrcPath := entry.path / relPath
      if ← pkgSrcPath.pathExists then return some pkgSrcPath
      let pkgSrcSrcPath := entry.path / "src" / relPath
      if ← pkgSrcSrcPath.pathExists then return some pkgSrcSrcPath

  return none

/-- Extracts the exact text of the declaration from the source file. -/
private def extractSourceCode (env : Environment) (n : Name) : CoreM (Option String) := do
  let some ranges ← Lean.findDeclarationRanges? n | return none
  let some modIdx := env.getModuleIdxFor? n | return none
  let modName := env.header.moduleNames[modIdx.toNat]!
  let some srcPath ← findSourceFile modName | return none

  let lines ← IO.FS.lines srcPath
  let startLine := ranges.range.pos.line - 1
  let endLine := ranges.range.endPos.line
  if startLine < lines.size then
    let codeLines := lines.extract startLine (min endLine lines.size)
    let mut code := String.intercalate "\n" codeLines.toList
    if let some doc ← Lean.findDocString? env n then
      if !code.trimAscii.toString.startsWith "/--" then
        code := s!"/--\n{doc.trimAscii.toString}\n-/\n" ++ code
    return some code
  return none

/-- Calculates the leading whitespace indentation count of a line -/
private def lineIndent (line : String) : Nat :=
  let chars := line.toList
  (chars.takeWhile (fun c => c == ' ')).length

/-- Strips tactical proofs (`:= by ...`) from field assignments in `def ... where` blocks using indentation -/
private def stripWhereTacticProofs (s : String) : String := Id.run do
  let lines := s.splitOn "\n"
  let mut newLines : Array String := #[]
  let mut inTacticIndent : Option Nat := none

  for line in lines do
    let trimmed := line.trimAscii.toString
    let curIndent := lineIndent line

    if let some baseIndent := inTacticIndent then
      if trimmed.isEmpty then
        continue
      if curIndent > baseIndent then
        continue
      else
        inTacticIndent := none

    if stringContains trimmed ":= by" || (stringContains trimmed ":=" && trimmed.endsWith "by") then
      let parts := line.splitOn ":="
      newLines := newLines.push (parts[0]! ++ ":= by ...")
      inTacticIndent := some curIndent
    else
      newLines := newLines.push line

  String.intercalate "\n" newLines.toList

/-- Safely strips the `:= ...` or `where ...` proof block from theorems, instances, and tactic-mode definitions. -/
private def stripProofToSignature (s : String) (isInst : Bool) (isThm : Bool) : String := Id.run do
  let chars := s.toList.toArray
  let mut level := 0
  let mut inString := false
  let mut inLineComment := false
  let mut blockCommentDepth := 0

  let mut validAssigns : Array Nat := #[]
  let mut validWheres : Array Nat := #[]

  let mut i := 0
  while i < chars.size do
    let c := chars[i]!
    let nextC := if i + 1 < chars.size then chars[i+1]! else ' '

    if inLineComment then
      if c == '\n' then inLineComment := false
      i := i + 1
      continue

    if blockCommentDepth > 0 then
      if c == '/' && nextC == '-' then
        blockCommentDepth := blockCommentDepth + 1
        i := i + 2
        continue
      else if c == '-' && nextC == '/' then
        blockCommentDepth := blockCommentDepth - 1
        i := i + 2
        continue
      i := i + 1
      continue

    if inString then
      if c == '"' && (i == 0 || chars[i-1]! != '\\') then
        inString := false
      i := i + 1
      continue

    if c == '"' then
      inString := true
      i := i + 1
      continue
    if c == '-' && nextC == '-' then
      inLineComment := true
      i := i + 2
      continue
    if c == '/' && nextC == '-' then
      blockCommentDepth := 1
      i := i + 2
      continue

    if c == '(' || c == '[' || c == '{' || c == '⦃' || c == '⟨' then level := level + 1
    else if c == ')' || c == ']' || c == '}' || c == '⦄' || c == '⟩' then level := level - 1

    if level == 0 && c == ':' && nextC == '=' then
      validAssigns := validAssigns.push i

    if level == 0 && c == 'w' && i + 4 < chars.size && chars[i+1]! == 'h' && chars[i+2]! == 'e' && chars[i+3]! == 'r' && chars[i+4]! == 'e' then
      let prevC := if i > 0 then chars[i-1]! else ' '
      let nextW := if i + 5 < chars.size then chars[i+5]! else ' '
      if prevC.isWhitespace && (nextW.isWhitespace || nextW == '\n') then
        validWheres := validWheres.push i

    i := i + 1

  if isInst then
    if validWheres.size > 0 then
      return String.ofList (chars.extract 0 validWheres[0]!).toList

  -- For theorems, find the actual proof assignment (prioritize `:= by`, or fall back to last assignment)
  for idx in validAssigns do
    let mut j := idx + 2
    while j < chars.size && chars[j]!.isWhitespace do j := j + 1
    if j + 1 < chars.size && chars[j]! == 'b' && chars[j+1]! == 'y' then
      let nextW := if j + 2 < chars.size then chars[j+2]! else ' '
      if nextW.isWhitespace || nextW == '\n' || j + 2 == chars.size then
        return String.ofList (chars.extract 0 idx).toList

  if isThm then
    if let some lastIdx := validAssigns.back? then
      return String.ofList (chars.extract 0 lastIdx).toList

  return s

/-- Safely checks if a token exists as a distinct word in a string to avoid substring matches. -/
private def containsToken (s : String) (tok : String) : Bool := Id.run do
  let chars := s.toList.toArray
  let tokLen := tok.length
  if tokLen == 0 then return false
  let mut i := 0
  while i + tokLen <= chars.size do
    let slice := String.ofList (chars.extract i (i + tokLen)).toList
    if slice == tok then
      let prevOk := if i == 0 then true else !chars[i-1]!.isAlphanum && chars[i-1]! != '_'
      let nextIdx := i + tokLen
      let nextOk := if nextIdx == chars.size then true else !chars[nextIdx]!.isAlphanum && chars[nextIdx]! != '_'
      if prevOk && nextOk then return true
    i := i + 1
  return false

/-- Determines if an identifier name is a compiler hygiene artifact -/
private def isHygieneName (n : Name) : Bool :=
  let s := n.toString
  stringContains s "_@" || stringContains s "_hyg" || stringContains s "_internal" || stringContains s "✝" || n.isInternal

/-- Parses raw code to determine missing explicit variables while filtering hygiene noise -/
private def injectMissingVariables (rawCode : String) (info : ConstantInfo) : MetaM String := do
  let shortName := info.name.getString!
  let chars := rawCode.toList.toArray

  let mut level := 0
  let mut inString := false
  let mut inLineComment := false
  let mut blockCommentDepth := 0
  let mut lastColonLevelZero : Int := -1

  let mut i := 0
  while i < chars.size do
    let c := chars[i]!
    let nextC := if i + 1 < chars.size then chars[i+1]! else ' '

    if inLineComment then
      if c == '\n' then inLineComment := false
      i := i + 1; continue
    if blockCommentDepth > 0 then
      if c == '/' && nextC == '-' then blockCommentDepth := blockCommentDepth + 1; i := i + 2; continue
      if c == '-' && nextC == '/' then blockCommentDepth := blockCommentDepth - 1; i := i + 2; continue
      i := i + 1; continue
    if inString then
      if c == '"' && (i == 0 || chars[i-1]! != '\\') then inString := false
      i := i + 1; continue
    if c == '"' then inString := true; i := i + 1; continue
    if c == '-' && nextC == '-' then inLineComment := true; i := i + 2; continue
    if c == '/' && nextC == '-' then blockCommentDepth := 1; i := i + 2; continue

    if c == '(' || c == '[' || c == '{' || c == '⦃' || c == '⟨' then level := level + 1
    else if c == ')' || c == ']' || c == '}' || c == '⦄' || c == '⟩' then level := level - 1

    if level == 0 && c == ':' && nextC != '=' then
      lastColonLevelZero := i

    i := i + 1

  let explicitBindersStr := if lastColonLevelZero > 0 then
    String.ofList (chars.extract 0 lastColonLevelZero.toNat).toList
  else rawCode

  let maxExplicitArgs : Option Nat := match constantBodyValue? info with
    | some v =>
      let rec countLambdas (e : Expr) : Nat :=
        match e with | .lam _ _ b _ => 1 + countLambdas b | _ => 0
      some (countLambdas v)
    | none => none

  let (missingBinders, _) ← Meta.forallTelescope info.type fun xs _ => do
    let mut missing : Array String := #[]
    let mut argIdx := 0
    for x in xs do
      let localDecl ← x.fvarId!.getDecl
      let varName := localDecl.userName.toString
      let isHygiene := isHygieneName localDecl.userName

      if let some maxArgs := maxExplicitArgs then
        if argIdx >= maxArgs && !localDecl.binderInfo.isInstImplicit && !localDecl.binderInfo.isImplicit then
          argIdx := argIdx + 1
          continue

      argIdx := argIdx + 1

      let typeFmt ← ppExpr localDecl.type
      let typeStr := s!"{typeFmt}"

      let headConstStr := match localDecl.type.getAppFn.constName? with
        | some cn => cn.getString!
        | none => (typeStr.splitOn " ").head!

      let alreadyInSource :=
        containsToken rawCode varName ||
        containsToken explicitBindersStr typeStr ||
        containsToken explicitBindersStr headConstStr

      if !alreadyInSource && !isHygiene then
        let bInfo := localDecl.binderInfo
        let (l, r) := if bInfo.isImplicit then ("{", "}")
                      else if bInfo.isInstImplicit then ("[", "]")
                      else ("(", ")")
        missing := missing.push s!"{l}{varName} : {typeStr}{r}"
      else if !alreadyInSource && isHygiene && localDecl.binderInfo.isInstImplicit then
        if !containsToken explicitBindersStr headConstStr then
          missing := missing.push s!"[{typeStr}]"

    return (missing, ())

  if missingBinders.isEmpty then
    return rawCode
  else
    let declKeywords := ["def ", "theorem ", "class ", "structure ", "instance ", "lemma ", "abbrev ", "noncomputable def "]
    let mut injected := rawCode
    for kw in declKeywords do
      let target := kw ++ shortName
      if (rawCode.splitOn target).length > 1 then
        let injectionStr := " " ++ String.intercalate " " missingBinders.toList
        injected := rawCode.replace target (target ++ injectionStr)
        break
    return injected

def withPPOptions {α} (x : MetaM α) : MetaM α := do
  let opts := (← getOptions)
    |>.insert `maxHeartbeats (Lean.DataValue.ofNat 5000000)
    |>.insert `maxRecDepth (Lean.DataValue.ofNat 10000)
    |>.insert `pp.maxDepth (Lean.DataValue.ofNat 1000)
    |>.insert `pp.maxSteps (Lean.DataValue.ofNat 1000000)
    |>.insert `pp.deepTerms (Lean.DataValue.ofBool true)
    |>.insert `pp.notation (Lean.DataValue.ofBool true)
    |>.insert `pp.fullNames (Lean.DataValue.ofBool false)
    |>.insert `pp.proofs (Lean.DataValue.ofBool false)
    |>.insert `pp.rawOnError (Lean.DataValue.ofBool true)
  withOptions (fun _ => opts) x

partial def collectLocalDepsRec (rootModule : Name) (q : List Name) (v : NameSet) : CoreM NameSet := do
  match q with
  | [] => return v
  | curr :: rest =>
    let env ← getEnv
    if let some info := env.find? curr then
      let mut consts : NameSet := {}

      consts := info.type.foldConsts consts (fun c acc => acc.insert c)
      if let .defnInfo d := info then
        consts := d.value.foldConsts consts (fun c acc => acc.insert c)

      if let .inductInfo i := info then
        for ctor in i.ctors do
          if let some ctorInfo := env.find? ctor then
            consts := ctorInfo.type.foldConsts consts (fun c acc => acc.insert c)

      let mut newQ := rest
      let mut newV := v
      for c in consts.toList do
        let modStr := match env.getModuleIdxFor? c with
          | some idx => env.header.moduleNames[idx.toNat]!.toString
          | none => rootModule.toString

        let isLocalMod := match env.getModuleIdxFor? c with
          | some _ => modStr.startsWith "Litlib" || modStr.startsWith rootModule.toString
          | none => true

        let projInfoOpt ← Lean.getProjectionFnInfo? c
        let ctorInfoOpt := match env.find? c with | some (.ctorInfo ci) => some ci | _ => none

        let isTracked := (litlibTrackExt.find? env c).isSome || (litlibEqExt.find? env c).isSome
        let isThm := match env.find? c with | some (.thmInfo _) => true | _ => false

        let rec getRetType (e : Expr) : Expr :=
          match e with | .forallE _ _ b _ => getRetType b | _ => e

        let isInst := match env.find? c with
          | some c_info =>
            if let some typeName := (getRetType c_info.type).getAppFn.constName? then
              Lean.isClass env typeName
            else false
          | none => false

        let allowedByLitlib := if isThm || isInst then isTracked else true

        let parentOpt : Option Name :=
          if let some projInfo := projInfoOpt then
            some projInfo.ctorName.getPrefix
          else if let some ci := ctorInfoOpt then
            some ci.induct
          else
            none

        if isLocalMod && !isAuto c && c != curr then
          if let some parent := parentOpt then
            if !newV.contains parent then
              let parentModStr := match env.getModuleIdxFor? parent with
                | some idx => env.header.moduleNames[idx.toNat]!.toString
                | none => rootModule.toString
              let parentIsLocal := match env.getModuleIdxFor? parent with
                | some _ => parentModStr.startsWith "Litlib" || parentModStr.startsWith rootModule.toString
                | none => true

              if parentIsLocal then
                newV := newV.insert parent
                newQ := parent :: newQ
          else if allowedByLitlib then
            if !newV.contains c then
              newV := newV.insert c
              newQ := c :: newQ

      collectLocalDepsRec rootModule newQ newV
    else
      collectLocalDepsRec rootModule rest v

/-- Checks whether code outside of docstrings contains a top-level `where` block -/
private def codeHasTopLevelWhere (s : String) : Bool := Id.run do
  let parts := s.splitOn "-/"
  let codeOnly := if parts.length > 1 then parts.getLast! else s
  containsToken codeOnly "where"

def ppDecl (env : Environment) (name : Name) : IO String := do
  let ctx : Core.Context := { fileName := "<litlib>", fileMap := default }
  let state : Core.State := { env := env }
  let (res, _) ← (MetaM.run' (withPPOptions do
    let isThm := match env.find? name with | some (ConstantInfo.thmInfo _) => true | _ => false
    let infoOpt := env.find? name

    if let some src ← extractSourceCode env name then
      let isInst := src.trimAscii.toString.startsWith "instance"
      let mut sig := src

      if isThm then
        sig := stripProofToSignature src isInst true
      else if !isInst && codeHasTopLevelWhere src && stringContains src ":= by" then
        sig := stripWhereTacticProofs src
      else
        sig := stripProofToSignature src isInst false

      if let some info := infoOpt then
        sig ← injectMissingVariables sig info

      return sig.trimAsciiEnd.toString
    else if let some info := infoOpt then
      match info with
      | ConstantInfo.inductInfo i =>
        if isStructure env name then
          let mut fieldsStr := ""
          match i.ctors with
          | ctor :: _ =>
            if let some (ConstantInfo.ctorInfo c) := env.find? ctor then
              fieldsStr := s!" :\n  {← ppExpr c.type}"
          | [] => pure ()
          return s!"class/structure {name}{fieldsStr}"
        else
          return s!"inductive {name} :\n  {← ppExpr i.type}"
      | ConstantInfo.thmInfo t => return s!"theorem {name} :\n  {← ppExpr t.type}"
      | ConstantInfo.defnInfo d => return s!"def {name} :=\n  {← ppExpr d.value}"
      | ConstantInfo.axiomInfo a => return s!"axiom {name} :\n  {← ppExpr a.type}"
      | ConstantInfo.opaqueInfo o => return s!"opaque {name} :=\n  {← ppExpr o.value}"
      | ConstantInfo.ctorInfo c => return s!"constructor {name} :\n  {← ppExpr c.type}"
      | _ => return s!"declaration {name} :\n  {← ppExpr info.type}"
    else
      return s!"-- {name} <not found>"
  )).toIO ctx state

  return res.replace "𝓝" "nhds"

/-- Checks if a declaration belongs to a module under `rootModule`. -/
def isLocalToRoot (rootModule : Name) (env : Environment) (declName : Name) : Bool :=
  match env.getModuleIdxFor? declName with
  | some idx =>
    let modName := env.header.moduleNames[idx.toNat]!
    modName.toString.startsWith rootModule.toString
  | none => true

/-- Collapses a projection function or constructor to its parent inductive/structure name. -/
def collapseParentDecl (env : Environment) (c : Name) : CoreM Name := do
  if let some projInfo ← Lean.getProjectionFnInfo? c then
    return projInfo.ctorName.getPrefix
  else if let some (.ctorInfo ci) := env.find? c then
    return ci.induct
  else
    return c

/-- Collects the set of local equation proof declaration names in the environment. -/
def collectEqProofDecls (env : Environment) : NameSet := Id.run do
  let mut eqDecls : NameSet := {}
  for (declName, _) in env.constants.toList do
    if (litlibEqExt.find? env declName).isSome then
      eqDecls := eqDecls.insert declName
  let mut proofDecls : NameSet := {}
  for (declName, info) in env.constants.toList do
    if let some tn := info.type.getAppFn.constName? then
      if eqDecls.contains tn && !isAuto declName && declName != tn then
        proofDecls := proofDecls.insert declName
  return proofDecls

/-- Checks whether a declaration is tracked via `@[litlib_track]` or `Litlib.equation`. -/
def isTrackedDecl (env : Environment) (eqProofDecls : NameSet) (declName : Name) : Bool :=
  (litlibTrackExt.find? env declName).isSome ||
  (litlibEqExt.find? env declName).isSome ||
  eqProofDecls.contains declName

/--
Computes the project-local dependency map (`decl -> sets of local decls it uses`)
and the in-degree reference count map (`decl -> number of distinct local decls that use it`).
-/
def computeUsesAndDeps (rootModule : Name) (env : Environment) :
    CoreM (NameMap Nat × NameMap NameSet) := do
  let mut usesMap : NameMap Nat := {}
  let mut depsMap : NameMap NameSet := {}
  let mut localNodes : Array Name := #[]

  for (declName, info) in env.constants.toList do
    if isLocalToRoot rootModule env declName && !isAuto declName then
      if (litlibPaperExt.find? env declName).isNone then
        if !(← Lean.getProjectionFnInfo? declName).isSome then
          match info with
          | .ctorInfo _ => pure ()
          | _ =>
            localNodes := localNodes.push declName
            usesMap := usesMap.insert declName 0

  for declName in localNodes do
    if let some info := env.find? declName then
      let mut rawConsts : NameSet := {}
      rawConsts := info.type.foldConsts rawConsts (fun c acc => acc.insert c)

      if let some val := constantBodyValue? info then
        let mut valConsts : NameSet := {}
        valConsts := val.foldConsts valConsts (fun c acc => acc.insert c)
        for c in valConsts.toList do
          if c != declName then
            if (isAuto c || c.isInternal) && c.getPrefix == declName then
              if let some auxInfo := env.find? c then
                rawConsts := auxInfo.type.foldConsts rawConsts (fun ac acc => acc.insert ac)
                if let some auxVal := constantBodyValue? auxInfo then
                  rawConsts := auxVal.foldConsts rawConsts (fun ac acc => acc.insert ac)
            else
              rawConsts := rawConsts.insert c

      if let .inductInfo i := info then
        for ctor in i.ctors do
          if let some ctorInfo := env.find? ctor then
            rawConsts := ctorInfo.type.foldConsts rawConsts (fun c acc => acc.insert c)

      let mut declDeps : NameSet := {}
      for c in rawConsts.toList do
        let target ← collapseParentDecl env c
        if target != declName && isLocalToRoot rootModule env target && !isAuto target then
          if (litlibPaperExt.find? env target).isNone then
            declDeps := declDeps.insert target

      depsMap := depsMap.insert declName declDeps
      for target in declDeps.toList do
        let cur := usesMap.find? target |>.getD 0
        usesMap := usesMap.insert target (cur + 1)

  return (usesMap, depsMap)

/-- Evaluates a single filter token predicate on a declaration. -/
def matchesFilterToken (env : Environment) (usesMap : NameMap Nat) (eqProofDecls : NameSet)
    (tok : String) (declName : Name) (modNameStr : String) : Bool :=
  if tok == "all" || tok == "*" || tok == "" then
    true
  else if tok == "litlib_track" then
    isTrackedDecl env eqProofDecls declName
  else if tok == "leaf" || tok == "leaves" then
    (usesMap.find? declName |>.getD 0) == 0
  else if tok == "theorem" || tok == "theorems" then
    (litlibTrackExt.find? env declName).isSome
  else if tok == "reference" || tok == "references" then
    (litlibEqExt.find? env declName).isSome || eqProofDecls.contains declName
  else
    globMatch tok declName.toString || globMatch tok modNameStr

/-- Evaluates all active filter tokens on a declaration according to `ctx.globMode` (`any` vs `all`). -/
def matchesAllFilterTokens (env : Environment) (usesMap : NameMap Nat) (eqProofDecls : NameSet)
    (ctx : CliContext) (declName : Name) (modNameStr : String) : Bool :=
  if ctx.filterTokens.isEmpty && ctx.selectionGroups.isEmpty then
    true
  else if ctx.globMode == "all" then
    let toksOk := ctx.filterTokens.all (fun tok =>
      matchesFilterToken env usesMap eqProofDecls tok declName modNameStr)
    let grpsOk := ctx.selectionGroups.all (fun grp =>
      grp.any (fun tok => matchesFilterToken env usesMap eqProofDecls tok declName modNameStr))
    toksOk && grpsOk
  else
    let toksAny := ctx.filterTokens.any (fun tok =>
      matchesFilterToken env usesMap eqProofDecls tok declName modNameStr)
    let grpsAny := ctx.selectionGroups.any (fun grp =>
      grp.any (fun tok => matchesFilterToken env usesMap eqProofDecls tok declName modNameStr))
    toksAny || grpsAny

def isMagicFilterToken (s : String) : Bool :=
  s == "all" || s == "*" || s == "" || s == "litlib_track" ||
  s == "leaf" || s == "leaves" || s == "theorem" || s == "theorems" ||
  s == "reference" || s == "references"

def gatherRoots (rootModule : Name) (globalData : GlobalData) (rawCtx : CliContext) : CoreM NameSet := do
  let ctx ← (hydrateCliContext rawCtx : IO CliContext)
  let env ← getEnv
  let mut roots : NameSet := {}

  let isLocal (declName : Name) : Bool := isLocalToRoot rootModule env declName

  let useTokenPredicates :=
    (!ctx.filterTokens.isEmpty || !ctx.selectionGroups.isEmpty) &&
    (ctx.globMode == "all" ||
     ctx.leafOnly ||
     ctx.filterTokens.any (fun t => t == "leaf" || t == "leaves") ||
     (ctx.filterTokens.contains "litlib_track" &&
      (ctx.filterTokens.length + ctx.selectionGroups.length) > 1))

  if useTokenPredicates then
    let (usesMap, _) ← computeUsesAndDeps rootModule env
    let eqProofDecls := collectEqProofDecls env
    for (declName, info) in env.constants.toList do
      if isLocal declName && !isAuto declName && (litlibPaperExt.find? env declName).isNone then
        if !(← Lean.getProjectionFnInfo? declName).isSome then
          match info with
          | .ctorInfo _ => pure ()
          | _ =>
            let modNameStr := match env.getModuleIdxFor? declName with
              | some idx => env.header.moduleNames[idx.toNat]!.toString
              | none => rootModule.toString
            if matchesAllFilterTokens env usesMap eqProofDecls ctx declName modNameStr then
              roots := roots.insert declName
    return roots

  for paper in globalData.papers do
    for eq in paper.equations do
      let modNameStr := match env.getModuleIdxFor? eq.declName with
        | some idx => env.header.moduleNames[idx.toNat]!.toString
        | none => rootModule.toString
      let allowExplicitLitlib :=
        ctx.explicitFilters && !matchesAnyGlob ctx.referenceGlobs "all" && modNameStr.startsWith "Litlib"
      if isLocal eq.declName || allowExplicitLitlib then
        if matchesAnyGlob ctx.referenceGlobs eq.declName.toString || matchesAnyGlob ctx.referenceGlobs modNameStr then
          roots := roots.insert eq.declName
          for prf in eq.proofs do
            if isLocal prf.declName || allowExplicitLitlib then
              roots := roots.insert prf.declName

  for thm in globalData.theorems do
    if isLocal thm.declName then
      let modNameStr := match env.getModuleIdxFor? thm.declName with
        | some idx => env.header.moduleNames[idx.toNat]!.toString
        | none => rootModule.toString
      if matchesAnyGlob ctx.theoremGlobs thm.declName.toString || matchesAnyGlob ctx.theoremGlobs modNameStr then
        roots := roots.insert thm.declName

  if !ctx.litlibTheoremsOnly then
    for (declName, info) in env.constants.toList do
      let ctorParent := match info with | .ctorInfo ci => some ci.induct | _ => none
      if !isAuto declName && !(← Lean.getProjectionFnInfo? declName).isSome then
        if isLocal declName then
          let modNameStr := match env.getModuleIdxFor? declName with
            | some idx => env.header.moduleNames[idx.toNat]!.toString
            | none => rootModule.toString
          let isMatch := matchesAnyGlob ctx.theoremGlobs declName.toString ||
                         matchesAnyGlob ctx.referenceGlobs declName.toString ||
                         matchesAnyGlob ctx.theoremGlobs modNameStr ||
                         matchesAnyGlob ctx.referenceGlobs modNameStr
          if isMatch then
            match ctorParent with
            | some parent => roots := roots.insert parent
            | none => roots := roots.insert declName

  return roots

def formatCodeSummaryInternal (rootModule : Name) (env : Environment) (globalData : GlobalData)
    (rawCtx : CliContext) (emitWarnings : Bool) : IO String := do
  let ctx ← hydrateCliContext rawCtx
  let isLatex := ctx.latexDir.isSome
  let outStrRef ← IO.mkRef (if isLatex then "\\printleanrefs\n\\vspace{2em}\n\\begin{minted}{lean}\n" else "")

  let appendLine (s : String) : IO Unit := do
    outStrRef.modify (fun out => out ++ s ++ "\n")

  if !isLatex then
    appendLine "\n===================================================================="
    appendLine "                        CODE SUMMARY"
    appendLine "===================================================================="

  let ctxCore : Core.Context := { fileName := "<litlib>", fileMap := default }
  let state : Core.State := { env := env }

  let (roots, _) ← (gatherRoots rootModule globalData ctx).toIO ctxCore state
  let ((usesMap, _), _) ← (computeUsesAndDeps rootModule env).toIO ctxCore state
  let eqProofDecls := collectEqProofDecls env

  if emitWarnings && ctx.explicitFilters then
    let allGlobs := (ctx.theoremGlobs ++ ctx.referenceGlobs).filter (fun g => !isMagicFilterToken g)
    let mut uniqueGlobs : List String := []
    for g in allGlobs do if !uniqueGlobs.contains g then uniqueGlobs := uniqueGlobs ++ [g]

    for glob in uniqueGlobs do
      let mut matched := false
      for n in roots.toList do
        if globMatch glob n.toString then
          matched := true
          break
        let modNameStr := match env.getModuleIdxFor? n with
          | some idx => env.header.moduleNames[idx.toNat]!.toString
          | none => rootModule.toString
        if globMatch glob modNameStr then
          matched := true
          break
      if !matched then
        IO.println s!"[WARNING] The filter or .leanrefs designator '{glob}' did not match any tracked theorems."

  if roots.isEmpty then
    if !isLatex then appendLine "\n  [No items found matching the filter.]\n"
    return ← outStrRef.get

  let (allLocalConsts, _) ← (collectLocalDepsRec rootModule roots.toList roots).toIO ctxCore state

  let mut byModule : NameMap (Array Name) := {}
  let printedDecls := allLocalConsts.toList

  let mut nameMap : Array (String × Name) := #[]
  for n in printedDecls do
    let s := n.getString!
    let mut count := 0
    for x in printedDecls do if x.getString! == s then count := count + 1
    if count == 1 then nameMap := nameMap.push (s, n)

    let f := n.toString
    if f != s then nameMap := nameMap.push (f, n)

  for n in printedDecls do
    if let some idx := env.getModuleIdxFor? n then
      let modName := env.header.moduleNames[idx.toNat]!
      let arr := match byModule.find? modName with
        | some a => a.push n
        | none => #[n]
      byModule := byModule.insert modName arr

  let mut sortedMods := #[]
  for (modName, _) in byModule.toList do
    sortedMods := sortedMods.push modName
  sortedMods := sortedMods.qsort fun a b => a.toString < b.toString

  for modName in sortedMods do
    let modPath := modName.toString.replace "." "/"
    appendLine s!"\n-- SUMMARY: {modPath}.lean"
    appendLine s!"--------------------------------------------------------------------"

    let parts := modName.toString.splitOn "."
    let ns := if parts.length > 1 then String.intercalate "." (parts.take (parts.length - 1)) else modName.toString
    if !ns.isEmpty then
      appendLine s!"namespace {ns}\n"

    let names := (byModule.find? modName).getD #[]
    let sortedNames := names.qsort fun a b => a.toString < b.toString
    for n in sortedNames do
      let uses := usesMap.find? n |>.getD 0
      let isUntrackedLeaf := uses == 0 && !isTrackedDecl env eqProofDecls n
      if !isLatex && isUntrackedLeaf then
        appendLine "-- [UNTRACKED LEAF]"
      let codeStr ← ppDecl env n
      let formattedCode := injectLabelsAndLinks codeStr n nameMap isLatex
      appendLine formattedCode
      appendLine ""

    if !ns.isEmpty then
      appendLine s!"end {ns}"

  if isLatex then
    outStrRef.modify (fun out => out ++ "\\end{minted}\n")
  else
    appendLine "====================================================================\n"

  return ← outStrRef.get

def formatCodeSummary (rootModule : Name) (env : Environment) (globalData : GlobalData)
    (ctx : CliContext) : IO String :=
  formatCodeSummaryInternal rootModule env globalData ctx false

def runCodeSummary (rootModule : Name) (env : Environment) (globalData : GlobalData) (rawCtx : CliContext) : IO UInt32 := do
  let ctx ← hydrateCliContext rawCtx
  let isLatex := ctx.latexDir.isSome
  let finalOutStr ← formatCodeSummaryInternal rootModule env globalData ctx true

  if isLatex then
    if let some dirStr := ctx.latexDir then
      let dir := System.FilePath.mk dirStr
      IO.FS.createDirAll dir
      generateLitlibSty dir
      generateLatexReadme dir
      IO.FS.writeFile (dir / "litlib-code-summary.tex") finalOutStr

      let existingKeys ← scanForExistingBibKeys dir
      let bibStr ← generateBibtexString globalData existingKeys
      IO.FS.writeFile (dir / "litlib-references.bib") bibStr

      if let some outP := ctx.outPath then
        let plainOutStr ← formatCodeSummaryInternal rootModule env globalData { ctx with latexDir := none } false
        writeOutputFile outP plainOutStr

      IO.println s!"LaTeX artifacts generated in {dir}"
  else
    if let some outP := ctx.outPath then
      writeOutputFile outP finalOutStr
    else
      IO.print finalOutStr

  return 0

end Litlib.Core.CLI
