-- FILENAME: @litlib4/Tests/CLI/Summary/TestSelectedTheoremsTopic.lean

import Lean
import Litlib.Core.CLI
import Litlib.Core.CLI.Outline
import Litlib.Core.CLI.Dependencies

open Lean Litlib.Core.CLI

def stringContains (s sub : String) : Bool :=
  (s.splitOn sub).length > 1

def main : IO UInt32 := do
  Lean.initSearchPath (← Lean.findSysroot)
  let mut sp ← Lean.searchPathRef.get
  let buildLib := System.FilePath.mk ".lake" / "build" / "lib" / "lean"
  if !(sp.contains buildLib) then
    Lean.searchPathRef.set (buildLib :: sp)

  let env ← importModules #[
    { module := `Tests.Fixtures.DependencyGraph.BaseDefs },
    { module := `Tests.Fixtures.DependencyGraph.MidDefs },
    { module := `Tests.Fixtures.DependencyGraph.TopTheorems },
    { module := `Tests.Fixtures.LeafAndLintFixture }
  ] {}

  let ctxCore : Core.Context := { fileName := "<litlib>", fileMap := default }
  let state : Core.State := { env := env }

  let topicDir := System.FilePath.mk "Tests/Artifacts/SelectedTopic"
  IO.FS.createDirAll topicDir
  let topicFile := topicDir / "selected-theorems.txt"
  IO.FS.writeFile topicFile (
    "# Topic 1: Metric consumer and signature separation\n" ++
    "Tests.Fixtures.DependencyGraph.TopTheorems.topLitlibConsumer\n" ++
    "Tests.Fixtures.DependencyGraph.TopTheorems.topSignatureProofSeparation # inline note\n"
  )

  -- 1. Inline file path in `--code-summary=...`
  let ctxInlineFile := parseArgs [s!"--code-summary={topicFile}"]
  let (dataInlineFile, _) ← (extractAllTheorems env ctxInlineFile).toIO ctxCore state
  let summaryInlineFile ← formatCodeSummary `Tests env dataInlineFile ctxInlineFile

  if !stringContains summaryInlineFile "topLitlibConsumer" ||
     !stringContains summaryInlineFile "topSignatureProofSeparation" then
    IO.println s!"[FAIL] --code-summary=<file> missed selected theorems:\n{summaryInlineFile}"
    return 1
  if !stringContains summaryInlineFile "Eq1_1_MetricTensor" ||
     !stringContains summaryInlineFile "MidConfig" ||
     !stringContains summaryInlineFile "BaseConfig" then
    IO.println s!"[FAIL] --code-summary=<file> missed signature dependency cone:\n{summaryInlineFile}"
    return 1
  if stringContains summaryInlineFile "topIncompleteSorry" ||
     stringContains summaryInlineFile "topTheoremC" ||
     stringContains summaryInlineFile "BaseCell" ||
     stringContains summaryInlineFile "theorem midTheoremA" then
    IO.println s!"[FAIL] --code-summary=<file> leaked unselected declarations:\n{summaryInlineFile}"
    return 1

  -- 2. Inline paper folder path (`--code-summary=<dir>`) and `@`-prefixed path
  let ctxInlineDir := parseArgs [s!"--code-summary={topicDir}"]
  let (dataInlineDir, _) ← (extractAllTheorems env ctxInlineDir).toIO ctxCore state
  let summaryInlineDir ← formatCodeSummary `Tests env dataInlineDir ctxInlineDir
  if summaryInlineDir != summaryInlineFile then
    IO.println s!"[FAIL] --code-summary=<dir> output differed from --code-summary=<file>:\n{summaryInlineDir}"
    return 1

  let ctxAtPath := parseArgs [s!"--code-summary=@{topicFile}"]
  let (dataAtPath, _) ← (extractAllTheorems env ctxAtPath).toIO ctxCore state
  let summaryAtPath ← formatCodeSummary `Tests env dataAtPath ctxAtPath
  if summaryAtPath != summaryInlineFile then
    IO.println s!"[FAIL] --code-summary=@<file> output differed from --code-summary=<file>:\n{summaryAtPath}"
    return 1

  -- 3. Dedicated `--from-file=` combined with `--out=` writes summary directly to disk
  let outSummaryPath := topicDir / "ai-context-summary.txt"
  if ← outSummaryPath.pathExists then IO.FS.removeFile outSummaryPath
  let ctxFromFileOut := parseArgs [
    "--code-summary",
    s!"--from-file={topicFile}",
    s!"--out={outSummaryPath}"
  ]
  let (dataFromFileOut, _) ← (extractAllTheorems env ctxFromFileOut).toIO ctxCore state
  let rcOut ← runCodeSummary `Tests env dataFromFileOut ctxFromFileOut
  if rcOut != 0 || !(← outSummaryPath.pathExists) then
    IO.println "[FAIL] --code-summary --from-file=... --out=... did not create output file."
    return 1
  let writtenSummary ← IO.FS.readFile outSummaryPath
  if !stringContains writtenSummary "topLitlibConsumer" ||
     stringContains writtenSummary "topIncompleteSorry" then
    IO.println s!"[FAIL] Written --out summary had unexpected contents:\n{writtenSummary}"
    return 1

  -- 4. `--outline` with `selected-theorems.txt` AND `--glob-mode=all` intersection with `leaf`
  let ctxOutline := parseArgs ["--outline", s!"--from-file={topicFile}"]
  let (dataOutline, _) ← (extractAllTheorems env ctxOutline).toIO ctxCore state
  let outlineStr ← formatOutline `Tests env dataOutline ctxOutline
  if !stringContains outlineStr "topLitlibConsumer" ||
     !stringContains outlineStr "topSignatureProofSeparation" ||
     stringContains outlineStr "topIncompleteSorry" ||
     stringContains outlineStr "untrackedDeadLeaf" then
    IO.println s!"[FAIL] --outline --from-file=... failed to isolate selected theorems:\n{outlineStr}"
    return 1

  let leafTopicDir := System.FilePath.mk "Tests/Artifacts/SelectedTopicLeaf"
  IO.FS.createDirAll leafTopicDir
  let leafTopicFile := leafTopicDir / "selected-theorems.txt"
  IO.FS.writeFile leafTopicFile (
    "Tests.Fixtures.trackedCulminationLeaf\n" ++
    "Tests.Fixtures.trackedNonLeafHelper\n"
  )
  let ctxOutlineInter := parseArgs [s!"--outline={leafTopicFile},leaf", "--glob-mode=all"]
  let (dataOutlineInter, _) ← (extractAllTheorems env ctxOutlineInter).toIO ctxCore state
  let outlineInterStr ← formatOutline `Tests env dataOutlineInter ctxOutlineInter
  if !stringContains outlineInterStr "] trackedCulminationLeaf " ||
     stringContains outlineInterStr "] trackedNonLeafHelper " ||
     stringContains outlineInterStr "] untrackedDeadLeaf " then
    IO.println s!"[FAIL] --outline=<file>,leaf --glob-mode=all failed group intersection:\n{outlineInterStr}"
    return 1

  -- 5. `--dashboard` and `--bibtex` discover literature dependencies of selected theorems
  --    without leaking unrelated papers
  let ctxDash := parseArgs [s!"--dashboard={topicFile}"]
  let (dataDash, _) ← (extractAllTheorems env ctxDash).toIO ctxCore state
  if dataDash.theorems.size != 2 then
    IO.println s!"[FAIL] Expected 2 theorems in dashboard data, got {dataDash.theorems.size}"
    return 1
  if !dataDash.papers.any (fun p => p.paperId.toString == "mockDep2024") then
    IO.println "[FAIL] Dashboard data missed paper 'mockDep2024' used by topLitlibConsumer."
    return 1

  let ctxBib := parseArgs [s!"--bibtex={topicFile}"]
  let (dataBib, _) ← (extractAllTheorems env ctxBib).toIO ctxCore state
  let bibStr ← generateBibtexString dataBib #[]
  if !stringContains bibStr "@article{mockDep2024" then
    IO.println s!"[FAIL] --bibtex=<file> missed mockDep2024 entry:\n{bibStr}"
    return 1

  let pureThmDir := System.FilePath.mk "Tests/Artifacts/SelectedTopicPure"
  IO.FS.createDirAll pureThmDir
  let pureThmFile := pureThmDir / "selected-theorems.txt"
  IO.FS.writeFile pureThmFile "Tests.Fixtures.DependencyGraph.TopTheorems.topTheoremC\n"

  let ctxBibPure := parseArgs [s!"--bibtex={pureThmFile}"]
  let (dataBibPure, _) ← (extractAllTheorems env ctxBibPure).toIO ctxCore state
  let bibPureStr ← generateBibtexString dataBibPure #[]
  if stringContains bibPureStr "mockDep2024" then
    IO.println s!"[FAIL] --bibtex=<pure_file> leaked unrelated paper mockDep2024:\n{bibPureStr}"
    return 1

  -- 6. `--dependencies` with `--from-file=` builds complete cone of selected theorems only
  let ctxDeps := parseArgs ["--dependencies", s!"--from-file={pureThmFile}"]
  let (graph, _) ← (buildDependencyGraph `Tests env ctxDeps).toIO ctxCore state
  let nodeIds := graph.nodes.map (·.id.toString)
  if !nodeIds.contains "Tests.Fixtures.DependencyGraph.TopTheorems.topTheoremC" ||
     !nodeIds.contains "Tests.Fixtures.DependencyGraph.MidDefs.midTheoremA" ||
     !nodeIds.contains "Tests.Fixtures.DependencyGraph.BaseDefs.baseTheoremZ" then
    IO.println s!"[FAIL] --dependencies --from-file=... missed dependency cone nodes: {nodeIds}"
    return 1
  if nodeIds.contains "Tests.Fixtures.DependencyGraph.TopTheorems.topIncompleteSorry" ||
     nodeIds.contains "Tests.Fixtures.DependencyGraph.TopTheorems.topLitlibConsumer" then
    IO.println s!"[FAIL] --dependencies --from-file=... leaked unselected nodes: {nodeIds}"
    return 1

  -- 7. `--latex=DIR` natively discovers `DIR/selected-theorems.txt` and populates BibTeX
  let latexTopicDir := System.FilePath.mk "Tests/Artifacts/SelectedTopicLatex"
  IO.FS.createDirAll latexTopicDir
  IO.FS.writeFile (latexTopicDir / "selected-theorems.txt")
    "Tests.Fixtures.DependencyGraph.TopTheorems.topLitlibConsumer\n"
  let ctxLatex := parseArgs [s!"--latex={latexTopicDir}"]
  let (dataLatex, _) ← (extractAllTheorems env ctxLatex).toIO ctxCore state
  let rcLatex ← runCodeSummary `Tests env dataLatex ctxLatex
  if rcLatex != 0 then
    IO.println "[FAIL] runCodeSummary failed on --latex=SelectedTopicLatex"
    return 1
  let texOut ← IO.FS.readFile (latexTopicDir / "litlib-code-summary.tex")
  let bibOut ← IO.FS.readFile (latexTopicDir / "litlib-references.bib")
  if !stringContains texOut "topLitlibConsumer" || stringContains texOut "topIncompleteSorry" then
    IO.println s!"[FAIL] --latex=DIR did not filter by DIR/selected-theorems.txt:\n{texOut}"
    return 1
  if !stringContains bibOut "@article{mockDep2024" then
    IO.println s!"[FAIL] --latex=DIR failed to include mockDep2024 in litlib-references.bib:\n{bibOut}"
    return 1

  -- 8. Missing selection file reports an explicit error via hydrateCliContextWithErrors
  let ctxMissing := parseArgs ["--code-summary", "--from-file=Tests/Artifacts/nonexistent-topic.txt"]
  match ← hydrateCliContextWithErrors ctxMissing with
  | .ok _ =>
    IO.println "[FAIL] Expected error for nonexistent --from-file path, but succeeded."
    return 1
  | .error _ =>
    pure ()

  -- 9. `--out=` also writes output files for `--outline`, `--dashboard`, `--bibtex`, `--dependencies`
  let outOutlinePath := topicDir / "topic-outline.txt"
  let outDashPath := topicDir / "topic-dashboard.txt"
  let outBibPath := topicDir / "topic-refs.bib"
  let outDepsPath := topicDir / "topic-deps.json"
  for p in [outOutlinePath, outDashPath, outBibPath, outDepsPath] do
    if ← p.pathExists then IO.FS.removeFile p

  let _ ← runOutline `Tests env dataOutline { ctxOutline with outPath := some outOutlinePath.toString }
  let _ ← runDashboard `Tests dataDash { ctxDash with outPath := some outDashPath.toString }
  let _ ← runBibtex dataBib { ctxBib with outPath := some outBibPath.toString }
  let _ ← runDependencies `Tests env dataOutline { ctxDeps with outPath := some outDepsPath.toString }

  for p in [outOutlinePath, outDashPath, outBibPath, outDepsPath] do
    if !(← p.pathExists) then
      IO.println s!"[FAIL] --out failed to create expected output file: {p}"
      return 1

  let depsJson ← IO.FS.readFile outDepsPath
  if !stringContains depsJson "\"Tests.Fixtures.DependencyGraph.TopTheorems.topTheoremC\"" ||
     stringContains depsJson "topIncompleteSorry" then
    IO.println s!"[FAIL] --dependencies --out=topic-deps.json had unexpected JSON:\n{depsJson}"
    return 1

  for d in [topicDir, leafTopicDir, pureThmDir, latexTopicDir] do
    if ← d.pathExists then IO.FS.removeDirAll d

  IO.println "Success: All selected-theorems topic CLI tests passed."
  return 0

#eval show IO Unit from do
  let res ← main
  if res != 0 then
    throw (IO.userError "Selected theorems topic tests failed.")
