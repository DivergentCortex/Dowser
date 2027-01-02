# Dowser Index

Single source of truth for what exists in the module. **Read this before adding anything.** If a similar capability already exists, extend it: do not add a parallel implementation.

## Format

### Verb-DowserNoun

- Purpose:
- Inputs:
- Outputs:
- Related:
- Source: the file in the repository that implements it

---

## Platform Support

Dowser runs on PowerShell 5.1 (Windows) and pwsh 7+ (Windows/Linux/macOS).

### Fully Cross-Platform

These functions work identically (or with a platform-equivalent path) on all supported platforms:

- `Find-DowserDuplicate`, `Find-DowserFile`, `Find-DowserModified`, `Find-DowserOrphan`, `Find-DowserDependency`, `Find-DowserScript`, `Find-DowserString`, `Find-DowserRecentLog`
- `Start-DowserTransfer`, `Remove-DowserTransferSource`
- `Invoke-DowserFastSearch`, `Invoke-DowserNumericSort`, `Measure-DowserDirectory`, `Measure-DowserDiskUsage`
- `Get-DowserMap`, `Get-DowserTopology`, `Get-DowserInfo`, `Get-DowserReport`, `Compare-DowserReport`, `Compare-DowserDirectory`
- `ConvertTo-DowserBase64`
- `Get-DowserOwnership` - returns Owner/Group/UnixMode plus a PlatformNote on non-Windows (the Shell.Application extended metadata is the Windows-only enrichment)
- `New-DowserHiddenFolder` - NTFS Hidden+System on Windows, leading-dot rename on Linux/macOS
- `Enable-DowserAliases` - registers the opt-in aliases for the current session

### JSON commands

`Get-DowserJsonKey`, `Export-DowserJsonCsv`, `Test-DowserJson`, `Repair-DowserJson` and `Export-DowserJsonAssessment` run on Windows, Linux and macOS under pwsh 7, which ships Newtonsoft.Json. Windows PowerShell 5.1 does not ship Newtonsoft.Json; these commands call `Add-Type -AssemblyName Newtonsoft.Json`, log an error and return when the assembly cannot be loaded.

### Reduced on Non-Windows

These functions run but drop the Windows-only enrichments:

- `Get-DowserProperty` - Shell.Application extended properties and Authenticode signature unavailable; core metadata, hashes, and PE walk still run
- `Expand-DowserExe` - requires `7z` on PATH (install via package manager)
- `Test-DowserExtractable` - CAB/expand.exe detection unavailable
- `Test-DowserIntegrity` - CAB and Alternate Data Stream checks unavailable

### Windows-Only

These functions emit a warning and return `$null` on non-Windows:

- `ConvertTo-DowserIco` - requires System.Drawing (GDI+)
- `ConvertTo-DowserExe` - produces Windows PE binaries
- `Get-DowserTemplate` - requires Shell.Application COM

### Linux/macOS Dependencies

- `7z` (p7zip-full package) for archive extraction functions

---

## Exported cmdlets

### ConvertTo-DowserBase64

- Purpose: Converts images to Base64 strings and vice-versa using pure PowerShell.
- Inputs: `Path` (required, pipeline, ImagePath/FullName aliases), `OutputFile`, `Decode`, `IncludeHeader`, `CopyToClipboard`
- Outputs: With no `-OutputFile` and no `-CopyToClipboard`, emits the Base64 string to the pipeline. `-OutputFile` writes the string to disk; `-CopyToClipboard` copies it. Decode mode writes the image to `-OutputFile` (required for decode).
- Note: `-CopyToClipboard` is guarded for headless sessions: if Set-Clipboard is unavailable or fails (common on Linux with no display), it warns and, when no -OutputFile was given, falls back to emitting the Base64 to the pipeline.
- Source: `Public/ConvertTo-DowserBase64.ps1`
- Aliases: `ConvertTo-Base64` (opt-in via `Enable-DowserAliases`)

### ConvertTo-DowserExe

- Purpose: Generates a C# executable wrapper for a PowerShell script.
- Inputs: `ScriptPath` (required, the `.ps1` script to wrap)
- Outputs: Writes `<ScriptName>.exe` to the current working directory under Windows PowerShell 5.1 on Windows. Warns and returns `$null` on PowerShell 6+ (Add-Type -OutputType was removed) or when the platform is not Windows.
- Source: `Public/ConvertTo-DowserExe.ps1`
- Aliases: `ConvertTo-Exe` (opt-in via `Enable-DowserAliases`)

### ConvertTo-DowserIco

- Purpose: Creates `.ico` files from images using multi-size PNG-compressed layouts.
- Inputs: `InputFilePath` (required, source image), `OutputFile` (default: source file name with a `.ico` extension beside the source), `IcoSizes` (aliases IconSize, Size, Sizes; default 256; valid sizes 16, 32, 48, 64, 128, 256, 512), `MaxSize` (accepted for compatibility; not acted on; default 0)
- Outputs: Returns `$true` on success and `$false` on failure (missing input, load error, write error); warns and returns `$null` on non-Windows. Writes the `.ico` file and logs the written path.
- Source: `Public/ConvertTo-DowserIco.ps1`
- Aliases: `ConvertTo-Ico` (opt-in via `Enable-DowserAliases`)

### New-DowserHiddenFolder

- Purpose: Create a folder (or take an existing one) and hide it. Windows: sets NTFS Hidden+System attributes. Linux/macOS: renames the folder with a leading dot, the platform-native way to hide it.
- Inputs: `Path` (required, pipeline, FullName alias), `Force` (suppress already-exists warning), `AttributesOnly` (apply hiding to an existing folder, no creation). Supports -WhatIf/-Confirm.
- Outputs: PSCustomObject with Path and Attributes (the real on-disk attributes, re-read after any change). On Linux/macOS also carries a PlatformNote explaining the leading-dot convention. Under -AttributesOnly on Linux/macOS, the folder cannot be renamed, so it warns that the folder is NOT hidden rather than silently doing nothing.
- Source: `Public/New-DowserHiddenFolder.ps1`
- Aliases: `New-HiddenFolder` (opt-in via `Enable-DowserAliases`)

### Get-DowserTemplate

- Purpose: Gets Windows Explorer folder template configurations via Shell COM object.
- Inputs: `Path` (pipeline, FullName and folderPath aliases, default `$PWD`)
- Outputs: PSCustomObject with Path, ViewMode, and Columns (array of Index/Name pairs). Warns and returns nothing on non-Windows.
- Source: `Public/Get-DowserTemplate.ps1`
- Aliases: `Get-Template` (opt-in via `Enable-DowserAliases`)

### Find-DowserDuplicate

- Purpose: Finds duplicate-file candidates by name or shared chunks, and proves byte-identical files with full SHA content hashes. Shows progress during enumeration and every hash stage.
- Inputs: `Path`, `Exclude`, `MinSize`, `Mode` (`Name`, `PartialName`, `NameSize`, `Content`, `Chunk`, or `All`), `HashAlgorithm`, `ChunkSize`, `ChunkOverlap`, `ChunkSequenceLength` (1-32, default 3), `ReportPath` (CSV), `ExportHtml`, `ReviewBeforeDelete`, `AutoRemove`. `-AutoRemove` and `-ReviewBeforeDelete` delete duplicate files, keeping the first file in each set.
- Outputs: Compact summary objects plus full duplicate sets in `$global:dupObjects`. `ExportHtml` writes an expandable exact-content report ranked by potential reclaimable space and creates its parent directory when needed.
- Note: Only `Content` proves complete byte-for-byte equality. `Chunk` identifies shared blocks and is not a safe deletion decision by itself.
- Source: `Public/Find-DowserDuplicate.ps1`
- Aliases: `Find-Duplicate` (opt-in via `Enable-DowserAliases`)

### Find-DowserFile

- Purpose: High-performance multi-threaded file searcher based on name, attributes, size, and modified dates.
- Inputs: `Path` (pipeline), `Pattern` (default `*`; bare strings auto-wrap to `*string*`), `ExcludePattern` (wildcard, tested against both name and full path; matching folders are pruned from the walk, not just filtered from output; auto-wraps the same way `Pattern` does), `Recurse` (default true), `MinSize`, `MaxSize`, `ModifiedAfter`, `ModifiedBefore`, `StopOnFirstMatch`, `UseRunspaces` (default true), `ThreadCount` (default processor count)
- Outputs: PSCustomObject per matching file: FullName, Name, Directory, Size, LastWriteTime, CreationTime.
- Note: With `-UseRunspaces` (default), the scan targets run on the shared runspace pool (`Invoke-RunspacePool` from `DivergentCortex.Invoke-Runspaces`, vendored in `Modules/psrunspaces`) through `Private/Find-DowserFileWorker.ps1`; `-ThreadCount` is a chunk-count target for that pool, whose concurrency is capped at the processor count. `-UseRunspaces:$false` takes the serial walk in the same file. `ExcludePattern` prunes traversal via a manual directory-stack walk rather than `Get-ChildItem -Recurse`, since `-Exclude` on `Get-ChildItem` only hides a matched item from output and does not stop recursion into it. An excluded folder's contents are never enumerated at all, so excluding a large toolchain or dependency tree also cuts search time, not just result noise. This walk only activates when `-ExcludePattern` is supplied; omitting it keeps the original `Get-ChildItem -Recurse` fast path unchanged.
- Source: `Public/Find-DowserFile.ps1`
- Aliases: `Find-File` (opt-in via `Enable-DowserAliases`)

### Find-DowserModified

- Purpose: Quick search for files modified on a specific exact date.
- Inputs: `Path` (pipeline, default `$PWD`), `Date` (day-level match against LastWriteTime, default today), `Recurse` (default true)
- Outputs: PSCustomObject with FullName, LastWriteTime, Size.
- Source: `Public/Find-DowserModified.ps1`
- Aliases: `Find-Modified` (opt-in via `Enable-DowserAliases`)

### Find-DowserOrphan

- Purpose: Scans for non-referenced text files in a project directory using tokenized lookup.
- Inputs: `SearchPath` (default `$PWD`), `ExcludePaths` (default `.git`, `.vscode`, `.vs`, `bin`, `obj`, `node_modules`), `TextExtensions` (default common code and config extensions)
- Outputs: System.IO.FileInfo for each file with no external reference.
- Source: `Public/Find-DowserOrphan.ps1`
- Aliases: `Find-Orphan` (opt-in via `Enable-DowserAliases`)

### Find-DowserDependency

- Purpose: Scans PowerShell scripts for function calls and dot-sourcing dependencies.
- Inputs: `SearchPath` (default `$PWD`), `AdditionalPaths`, `FunctionNames`, `ExcludePaths` (default platform system and package directories when omitted), `IncludeContent`, `ExportResults`
- Outputs: PSCustomObject with SourceFile, LineNumber, Pattern, MatchedLine, LastModified, FileSize, and Context when `-IncludeContent` is set. `-ExportResults` writes a timestamped CSV in the current directory.
- Source: `Public/Find-DowserDependency.ps1`
- Aliases: `Find-Dependency` (opt-in via `Enable-DowserAliases`)

### Find-DowserScript

- Purpose: Searches directory trees for specific script types.
- Inputs: `Path` (pipeline, default `$PWD`), `Extensions` (default `.vbs`, `.py`, `.ps1`, `.psm1`, `.psd1`, `.sh`, `.bat`, `.cmd`), `ModifiedWithin` (days), `Recurse` (default true)
- Outputs: PSCustomObject with Name, FullName, Extension, LastWriteTime, Size.
- Source: `Public/Find-DowserScript.ps1`
- Aliases: `Find-ScriptFile` (opt-in via `Enable-DowserAliases`)

### Find-DowserRecentLog

- Purpose: Returns the most recent log file from a directory.
- Inputs: `FileName` (required, name or wildcard), `Path` (pipeline, default `$PWD`), `All` (return every copy ranked newest first), `Recurse` (default true)
- Outputs: PSCustomObject with FullName, LastWriteTime, Length.
- Source: `Public/Find-DowserRecentLog.ps1`
- Aliases: `Find-RecentLog` (opt-in via `Enable-DowserAliases`)

### Find-DowserString

- Purpose: Multi-pattern text search across a directory tree using compiled Aho-Corasick matching for multi-pattern literal search. Directory enumeration is streaming (phase 1); file gathering (phase 2) and searching (phase 3) run on the shared runspace pool (`Invoke-RunspacePool` from `DivergentCortex.Invoke-Runspaces`, vendored in `Modules/psrunspaces`) through `Find-DowserStringGatherWorker` and `Find-DowserStringSearchWorker`; formatting (phase 4) is serial. Multiple output modes.
- Inputs: `Path` (pipeline, FullName alias, default `$PWD`), `Patterns` (required, one or more literal or regex patterns), `Extensions` (default `*.*`), `MaxThreads` (default processor count minus 1, minimum 1; passed to the shared pool as its chunk-count target, so the pool itself stays capped at the processor count), `MaxFileSizeMB` (default 10), `UseRegex`, `CaseSensitive`, `Recurse` (default true), `ExcludeFolders` (alias `ExcludeDirs`; default `.git`, `node_modules`, `bin`, `obj`), `ExcludeExtensions`, `ContextLines` (default 0; requires `-IncludeLineContent`), `SearchMode` (`auto`, `aho`, `manual`, `select`; `select` is accepted for compatibility and not implemented), `OutputMode` (`grouped`, `counts`, `files`, `matches`, `singlefile`; default `counts`), `IncludeLineContent` (implies `OutputMode matches`)
- Outputs: Default `counts` mode returns one PSCustomObject per matching file: FilePath, MatchCount, integer LineNumbers array, SizeBytes, SizeFormatted, CreationTime, CreationAge, LastWriteTime, ModifiedAge. `-OutputMode matches` returns one object per matching line with the same file metadata; `-IncludeLineContent` adds its text. `-OutputMode files` returns file paths. `grouped` and `singlefile` are formatted text modes. A file that cannot be read is logged as a Warning and reported separately, not returned as a match.
- Related: `Invoke-DowserFastSearch` (single-pattern parallel search, simpler output)
- Source: `Public/Find-DowserString.ps1`
- Aliases: `Find-String` (opt-in via `Enable-DowserAliases`)

### Get-DowserOwnership

- Purpose: Gets file ownership and metadata for files in a directory (extension-filtered). On Windows, enriches with Shell.Application extended properties; on Linux/macOS, returns real Unix ownership.
- Inputs: `Directory` (default `$PWD`), `Extension` (wildcard, default `*`)
- Outputs: PSCustomObject per file. On Windows: Shell extended properties, version info, attributes. On Linux/macOS: Owner, Group, UnixMode, Attributes, IsReadOnly/IsHidden/IsSystem, plus a PlatformNote stating Shell.Application metadata is Windows-only and was skipped.
- Related: `Get-DowserProperty` (deeper single-file analysis)
- Source: `Public/Get-DowserOwnership.ps1`
- Aliases: `Get-Ownership` (opt-in via `Enable-DowserAliases`)

### Get-DowserProperty

- Purpose: Comprehensive file inspector: VersionInfo, Shell COM extended props (0-500), hashes, Authenticode, .NET assembly, PE header.
- Inputs: `FilePath` (pipeline-friendly, FullName alias), `IncludeEmptyProperties`, `IncludeSignature`, `IncludeDirectories`
- Outputs: PSCustomObject with all available file metadata.
- Related: `Get-DowserOwnership` (directory-wide scan)
- Source: `Public/Get-DowserProperty.ps1`
- Aliases: `Get-Property` (opt-in via `Enable-DowserAliases`)

### Get-DowserTopology

- Purpose: Renders a visual tree view for any PSProvider path (FileSystem, Registry, Cert:, etc.). Supports ANSI colorization on FileSystem.
- Inputs: `Path` / `LiteralPath` (pipeline), `Depth`, `IndentSize`, `ShowItem`, `ShowProperty`, `InColor` (dynamic, FileSystem only; alias `ansi`)
- Outputs: Formatted tree strings to pipeline.
- Related: `Get-DowserMap` (richer file-system-only tree with size/count annotations)
- Source: `Public/Get-DowserTopology.ps1`
- Aliases: `Get-Tree`, `pstree`, `shtree` (opt-in via `Enable-DowserAliases`)

### Get-DowserReport

- Note: reads every file's contents for line/word/char counts, so it is slow on large trees. `Depth` defaults to 0 (files directly inside `Path` only); on a folder of folders it now warns to pass `-Depth -1`. For recency questions use `Measure-DowserDirectory` instead.
- Purpose: File metrics report (size, lines, words, chars, timestamps, attrs, optional owner) with parallel RunspacePool processing. File gathering and file analysis each build their own runspace jobs; the shared runspace pool module is not used.
- Inputs: `Path`, `Pattern`, `Extensions`, `Depth`, `IncludeOwner`, `MinSize`, `MaxSize`, `UseRunspaces`, `ThreadCount`, `ExportCsv`, `ExportHtml`, `SortBy`, `Descending`
- Outputs: PSCustomObject per file; grouped table view for multi-depth scans; optional CSV/HTML export.
- Related: `Compare-DowserReport` (companion diff cmdlet bundled in same file)
- Source: `Public/Get-DowserReport.ps1`
- Aliases: `Get-Report` (opt-in via `Enable-DowserAliases`)

### Compare-DowserReport

- Purpose: Diffs two Get-DowserReport snapshots: shows NEW, CHANGED, REMOVED, UNCHANGED files with size/line/word/char deltas.
- Inputs: `Before` (PSCustomObject[]), `After` (PSCustomObject[]), `ShowUnchanged`
- Outputs: PSCustomObject per file with Status and delta fields.
- Related: `Get-DowserReport`
- Source: `Public/Get-DowserReport.ps1` (defined in the same file as Get-DowserReport)
- Aliases: `Compare-Report` (opt-in via `Enable-DowserAliases`)
- Note: Exported public function. It shares a file with Get-DowserReport so it has no Public/ basename; the loader names it explicitly in Export-ModuleMember and the manifest's FunctionsToExport lists it. Available immediately after Import-Module.

### Compare-DowserDirectory

- Purpose: Content diff of two folders (or two files) by SHA256. Pairs files by relative path and reports Same, Changed (Reason Size or Content), MissingFromDifference, ExtraInDifference, or Unreadable. Git-agnostic: typical use is a git checkout vs an installed copy or cache (for example `~/projects/cortex-plugins/<plugin>` vs `~/.claude/plugins/cache/divergentcortex/<plugin>/unknown`). Read-only.
- Inputs: `ReferencePath` (position 0), `DifferencePath` (position 1), `ExcludePattern` (wildcards against name and relative path; matching folders are pruned), `NoDefaultExcludes`, `IncludeSame`, `Summary`. Positional binding is limited to the two paths.
- Outputs: PSCustomObject per differing file (Status, RelativePath, Reason, ReferenceSize, DifferenceSize, ReferenceLastWrite, DifferenceLastWrite); identical files only with `-IncludeSame`. `-Summary` returns one object with the five counts and `InSync`.
- Note: `.git`, `node_modules`, `__pycache__`, `.venv`, and `venv` are pruned on both sides by default (never enumerated). Symlinked directories are not followed. Sizes are compared first; files are hashed only when sizes match. Relative-path matching is case-sensitive on Linux/macOS and case-insensitive on Windows. A folder paired with a file is an error.
- Related: `Compare-DowserReport` (diffs two Get-DowserReport snapshots, not folders), `Find-DowserDuplicate` (duplicates within one tree), `Measure-DowserDirectory` (per-folder recency)
- Source: `Public/Compare-DowserDirectory.ps1`
- Aliases: `Compare-Directory` (opt-in via `Enable-DowserAliases`)

### Get-DowserInfo

- Purpose: Reports Dowser module identity: manifest version, latest changelog entry version and date, public function count, and module root path.
- Inputs: None (reads Dowser.psd1 and docs/CHANGELOG.md relative to module root)
- Outputs: PSCustomObject with Module, ModuleVersion, LatestChangelogVersion, LatestChangelogDate, LatestChangelogTitle, ModuleRoot, PublicFunctions, ChangelogPath.
- Related: None
- Source: `Public/Get-DowserInfo.ps1`
- Aliases: `Get-Info` (opt-in via `Enable-DowserAliases`)

### Get-DowserJsonKey

- Purpose: Streams JSON and JSONL tokens to report key paths and per-file occurrence counts. With `-Compare`, groups files by complete key layout and shows the dominant layout with representative variants. Directory scans use their own MTA runspace pool through `Private/Invoke-DowserJsonKeyScan.ps1`; the shared runspace pool module is not used.
- Inputs: `Path` (JSON or JSONL file, or directory; pipeline, FullName alias), `Recurse` (default true), `Compare`, `ShowKeyComparison`, `IncludeFiles` (opt-in path lists), `Validation` (emit per-key file-coverage classification), `ProfileLimit` (1-100, default 10), `ThreadCount` (maximum readers; default is the lower of 8 or processor count).
- Outputs: Default rows contain FilePath, Format, Documents, KeyPath, and OccurrenceCount. Compare emits DirectorySummary and SchemaProfile rows including sample files and capped key-difference previews. `ShowKeyComparison` adds individual key-path rows. `IncludeFiles` adds full path lists for drill-down. `Validation` adds KeyValidation rows (Classification: AlwaysPresent, Common, Occasional, Rare; FileCount; MissingFileCount; CoveragePercent). Results from the most recent comparison stay available in `$global:DowserJsonLastComparison` and `$global:DowserJsonLastValidation`; unparseable files are recorded in `$global:DowserJsonLastParseFailures`.
- Related: `Export-DowserJsonCsv` for spreadsheet output; `Export-DowserJsonAssessment` writes this function's comparison and validation output straight to CSV.
- Source: `Public/Get-DowserJsonKey.ps1`
- Alias: `Get-JsonKey` after `Enable-DowserAliases`.

### Export-DowserJsonCsv

- Purpose: Writes JSON or JSONL scalar values as a long-form, Excel-compatible CSV without loading the full document.
- Inputs: `Path` (JSON or JSONL file; pipeline, FullName alias), `OutputPath` (required), `Force`. Supports -WhatIf/-Confirm.
- Outputs: PSCustomObject with SourcePath, OutputPath, Documents, and ValuesWritten. CSV rows contain SourceFile, DocumentNumber, KeyPath, and Value.
- Related: `Get-DowserJsonKey` for key-only inspection and comparison.
- Source: `Public/Export-DowserJsonCsv.ps1`
- Alias: `Export-JsonCsv` after `Enable-DowserAliases`.

### Test-DowserJson

- Purpose: Diagnoses JSON and JSONL files before repair or schema assessment. Classifies each file as ValidJson, ValidJsonl, OuterArrayJson, JsonSequence, JsonWithComments, RecordBannerJson, TaggedTranscriptText, JsonSyntaxError, NonJsonText, or Unreadable. Does not change files.
- Inputs: `Path` (file or directory; pipeline, FullName alias), `Recurse` (default true).
- Outputs: One row per file with FilePath, Classification, Repairable, RepairAction, Documents, ErrorLine, ErrorPosition, and ErrorMessage.
- Related: `Repair-DowserJson` performs the repairs; `Get-DowserJsonKey` assesses parseable file schemas.
- Source: `Public/Test-DowserJson.ps1`
- Alias: `Test-JsonFile` after `Enable-DowserAliases`.

### Repair-DowserJson

- Purpose: Diagnoses JSON first, then writes a repaired JSONL copy for the classifications it can repair deterministically: root JSON arrays (wrapper removed), multiline JSON document sequences (one compact document per line), JSON with comments (comments removed), RECORD banner exports, tagged transcript blocks (converted to role-aware records), and JSON syntax errors or non-JSON text (complete original text preserved in a provenance-bearing fragment record). After the repaired copy verifies as parseable, the malformed source moves into `JSON-Triage` beside its source. Files that are not repairable are skipped.
- Inputs: `Path` (file or directory; pipeline, FullName alias), `Recurse` (default true), `OutputDirectory` (optional common directory for repaired copies; default `JSON-Repaired` beside each source), `Force` (replace an existing repaired copy), `ThreadCount` (1-100; default: the lower of 8 or the processor count). Supports -WhatIf/-Confirm.
- Outputs: One row per file with FilePath, Classification, Repairable, RepairAction, Documents, ErrorLine, ErrorPosition, ErrorMessage, Result, OutputPath, TriagePath and SourceMoved. Result is Skipped, WhatIf, Repaired, TriagedExistingRepair, Failed, RepairSucceededTriageFailed, or ExistingRepairTriageFailed; Repaired copies are written as `<name>.repaired.jsonl`. When a parseable repaired copy already exists and `-Force` is not given, the source is moved to triage without rewriting the copy.
- Related: `Test-DowserJson` for assessment without writes; `Get-DowserJsonKey` for schema inspection afterward.
- Source: `Public/Repair-DowserJson.ps1`
- Alias: `Repair-Json` after `Enable-DowserAliases`.

### Export-DowserJsonAssessment

- Purpose: Runs a directory-level JSON assessment (via `Get-DowserJsonKey -Compare`) once and writes three CSV reports: directory summary, representative schema profiles, and per-key-path validation coverage.
- Inputs: `Path` (required, directory or JSON file), `OutputDirectory` (required, created on demand), `ProfileLimit` (1-100, default 10), `ThreadCount` (default: the lower of 8 or processor count), `Force` (replace existing report files). Supports -WhatIf/-Confirm.
- Outputs: PSCustomObject with OutputDirectory, SummaryPath, SchemaProfilesPath, KeyValidationPath, and ValidationRows. Writes `directory-summary.csv`, `schema-profiles.csv`, and `key-validation.csv` under `-OutputDirectory`. Refuses to overwrite an existing report file without `-Force`.
- Note: Metadata export only: it writes assessment reports, not source documents or values.
- Related: `Get-DowserJsonKey` (the scan this function wraps and exports), `Export-DowserJsonCsv` (per-value CSV export instead of schema assessment).
- Source: `Public/Export-DowserJsonAssessment.ps1`
- Alias: `Export-JsonAssessment` after `Enable-DowserAliases`.

### Get-DowserMap

- Purpose: Visual tree renderer for directory structures. Renders folder/file hierarchy using Unicode box-drawing characters. `-Show Size, Modified, Count` adds size and last-modified age to every file and folder (a folder's age is its newest file) and a file count to every folder, including the mapped root's trunk line. Values come from the shared helpers Measure-DowserFileSet, Format-DowserSize and Format-DowserAge. Supports HTML, Markdown, and full-path trunk display modes. Symlinks are shown in place without traversal by default (two-line block: a name line marked U+2192 and a target line marked U+21B3); use -FollowReparse to descend into them.
- Inputs: `Path` (pipeline, FullName alias), `MaxDepth` (default 3), `ShowFullPathTree` / `S`, `LinuxPaths` / `L`, `Ascii`, `AsHtml`, `AsMarkdown`, `IncludeHidden`, `FollowReparse`, `Show` (Size, Modified, Count; tab-completed), `FoldersOnly`, `IncludeFilePatterns`, `IncludeExtensions`, `ExcludeExtensions`, `ExcludeFolders`, `ExcludeFiles`, `IncludeFolders`, `Search`, `ExcludePathPatterns`, `NoDefaultExcludes`, `OutputFile`, `MarkdownFile`, `EmitSummary`, `UseRunspaces`, `MaxThreads`, `SevenZipPath`
- Binding: only `Path` binds by position (`PositionalBinding = $false`); a stray bare word such as `max 1` is rejected with a binding error instead of silently becoming a file filter.
- Depth: `MaxDepth` follows the `Get-ChildItem -Depth` convention. 0 lists only the root's immediate contents; each increment adds one level.
- `-IncludeFolders` takes names, wildcards, or paths relative to `-Path`, such as `py/pyconfig`. The tree shows matching folders and their ancestors. `-Search` treats include names as substring matches (for example `research` matches `.research`, `research-notes` and `ai_research`). With `-IncludeFilePatterns` or `-IncludeExtensions`, the map also searches the matched subtrees for files. `-ExcludeFolders` and `-ExcludePathPatterns` prune whole branches, even when the branch contains an include match. Relative exclusion paths resolve against the scan root at every depth. A directly included folder or the route to an included path such as `logs/target` can override built-in folder exclusions. Use `-NoDefaultExcludes` to search inside all built-in excluded folders. Size and count annotations and the summary use in-scope content. An ancestor folder counts only its matched descendants.
- FoldersOnly: hides files and file symlinks at every depth; folder symlinks still render as link blocks.
- Outputs: String array of tree lines (pipeline). Optional file output via -OutputFile / -MarkdownFile.
- Archive mode: when `-Path` resolves to a leaf file ending `.zip`, `.7z`, `.rar`, `.tar`, or `.gz`, Get-DowserMap renders the archive's internal contents as a tree instead of walking the filesystem, through the private nested `Get-DowserArchiveTreeLines` and `Complete-DowserArchiveMapOutput` functions. `.zip` is read with `System.IO.Compression.ZipFile`; the other formats shell out to 7-Zip (`-SevenZipPath`, defaulting to the standard Windows install path or bare `7z` on Linux/macOS) and parse `7z l -slt` output. Archive mode honors `-Show Size` and `-Show Count`, `-IncludeExtensions`, `-ExcludeExtensions`, `-ExcludeFolders`, `-ExcludeFiles`, `-IncludeFilePatterns`, `-NoDefaultExcludes`, `-FoldersOnly`, `-MaxDepth`, `-ShowFullPathTree`, `-LinuxPaths`, `-Ascii`, `-AsHtml`, `-SevenZipPath`, plus the summary and file outputs `-EmitSummary`, `-AsMarkdown`, `-OutputFile` and `-MarkdownFile`; `-Show Modified` is not rendered for archive entries. `-ExcludePathPatterns`, `-IncludeFolders`, `-Search`, `-IncludeHidden`, `-FollowReparse`, `-UseRunspaces` and `-MaxThreads` do not apply in archive mode. Design history: the archive-map entries in `CHANGELOG.md` (2026-09-09 and 2026-09-15) record the design, the stale-premise archival and restoration, and the summary and file-output fix; the original design spec and plan are not in the tree.
- Summary: `EmitSummary` auto-enables when the output is Markdown (-AsMarkdown, -MarkdownFile, or an -OutputFile ending .md) unless the caller explicitly passes -EmitSummary (including :$false, which always wins). Reports the scan parameters (MaxDepth, whether default excludes were bypassed, FoldersOnly), folder/file/skip/symlink counts, and, when `-Show Size` is active, total size (every top-level folder plus any files sitting loose at the scan root) plus a top-10 largest-top-level-folders table drawn from the same folder-size cache the tree walk already builds, plus one bounded, non-recursive listing of the root's own files. A folder's cached size already includes everything under it, so the table ranks top-level folders only; ranking nested folders alongside their parents would double-list the same bytes under two labels. A top-level folder rejected by exclusion (default excludes, -ExcludeFolders, or -ExcludePathPatterns) never contributes to the total or the table; the summary names any such folders so a small total is never mistaken for a complete one. A folder left out only because it does not match an active -IncludeFolders allowlist is not named this way: that is declared scope-narrowing, not a surprise. In Markdown mode the summary is placed before the tree, under a `#### Summary` heading.
- Tree glyphs: `■` folder, `·` file, `→` (U+2192) symlink name, `↳` (U+21B3) symlink target, `×` access denied. Box-drawing: `├─` branch, `└─` last, `│` continuation. HTML mode emits `&#xNNNN;` entities; -Ascii mode uses `+`/`-`/`>`/`~`.
- Related: `Get-DowserTopology` (any PSProvider path, ANSI color, no size/count annotations)
- Source: `Public/Get-DowserMap.ps1`
- Aliases: `Get-Map` (opt-in via `Enable-DowserAliases`)

### Measure-DowserDirectory

- Purpose: Per-folder freshness and size report for each immediate subdirectory under a root path: how many files changed today, within the last N days, and before that, how long ago the newest file was written, plus size and largest/newest/oldest file. The go-to answer for "what changed recently in this directory".
- Inputs: `Path` (position 0, pipeline, FullName alias; defaults to `.`; a file path is skipped with a warning), `RecentDays` (1-36500, default 7; `ModifiedToday` always means since local midnight), `Now` (reference instant, default the current time)
- Outputs: PSCustomObject per subdirectory, plus a `.` row for loose files at the root when any exist: Folder, Directory, FileCount (recursive files), ItemCount (immediate children, folders included; the value FileCount reported before 2026.09.24), ModifiedToday, ModifiedWithinDays, OlderThanDays, RecentDays, NewestFileAge, NewestFileName, NewestFileDate, OldestFileName, OldestFileDate, DataSize, SizeBytes, LargestFile, LargestFileName. Default table view: Folder, FileCount, ModifiedToday, ModifiedWithinDays, OlderThanDays, NewestFileAge, NewestFileName, DataSize.
- Note: `ModifiedWithinDays + OlderThanDays = FileCount`; `ModifiedToday` is a subset of `ModifiedWithinDays`, so do not sum all three. Hidden and dot-prefixed folders (`.git`, `.claude`) get rows like any other. Symlinked directories inside a folder are not followed: PowerShell 6+ uses the native recursive scan (which does not follow them), and Windows PowerShell 5.1, whose -Recurse does follow them, uses the same pruning walker as `Compare-DowserDirectory`, so a link loop cannot hang the scan. Single pass per folder; unreadable subfolders are skipped and logged rather than dropping the row. For a file-level list of what changed, use `Find-DowserFile -ModifiedAfter (Get-Date).AddDays(-N)`.
- Related: `Measure-DowserDiskUsage` (recursive rollup, ranking, treemap), `Get-DowserReport` (per-file metrics)
- Source: `Public/Measure-DowserDirectory.ps1`
- Aliases: `Measure-Directory` (opt-in via `Enable-DowserAliases`)

### Measure-DowserDiskUsage

- Purpose: WinDirStat-style recursive disk-usage report: biggest directories (rollup), biggest files, and by-extension breakdown, ranked descending. Optional -ExportHtml produces a self-contained treemap HTML report.
- Inputs: `Path` (pipeline, FullName alias; defaults to `.`), `TopN` (default 15), `MinSize` (file-ranking filter), `ExportHtml` (path), `ExcludePath` (directory names to skip)
- Outputs: PSCustomObject per section (Section = Summary | BiggestDirectories | BiggestFiles | ByExtension) with RelPath, SizeBytes, Size, PctOfTotal, Bar, RootPath fields.
- Related: `Measure-DowserDirectory` (recursive per-folder freshness and size, no ranking or HTML)
- Source: `Public/Measure-DowserDiskUsage.ps1`
- Aliases: `Measure-DiskUsage` (opt-in via `Enable-DowserAliases`)

### Invoke-DowserFastSearch

- Purpose: Parallel single-pattern text search across files using a RunspacePool. Returns per-file match objects with line numbers.
- Inputs: `Path` (pipeline), `SearchString` (alias: `Pattern`), `Threads` (default 10), `Include`, `Exclude`, `CaseSensitive`
- Outputs: PSCustomObject per matching file: FileName, FileType, LineNumbers, FullPath.
- Related: `Find-DowserString` (multi-pattern, Aho-Corasick, multiple output modes)
- Source: `Public/Invoke-DowserFastSearch.ps1`
- Aliases: `dfast`, `Invoke-FastSearch` (opt-in via `Enable-DowserAliases`)

### Invoke-DowserNumericSort

- Purpose: Natural numeric sort for strings or objects with embedded numbers (Item-2 before Item-10).
- Inputs: `InputObject` (pipeline), `Property`, `Descending`, `CaseSensitive`, `Unique`, `Top`
- Outputs: Sorted objects (same type as input).
- Note: Sort keys come from `Private/Get-DowserSortKey.ps1`.
- Related: `Find-DowserFile`, `Find-DowserDuplicate`
- Source: `Public/Invoke-DowserNumericSort.ps1`
- Aliases: `Invoke-NumericSort` (opt-in via `Enable-DowserAliases`)

### Test-DowserExtractable

- Purpose: Tests whether an EXE can be simply extracted (SFX/installer) or requires decompilation (ps2exe, .NET, native).
- Inputs: `Path` (pipeline, FullName alias), `Recurse`, `Filter`, `SevenZipPath`, `SkipSevenZip`
- Outputs: PSCustomObject per EXE: Path, Extractable (bool), Classification, InstallerType, ArchiveType, Confidence, FileCount, Details.
- Related: `Expand-DowserExe` (extracts files from extractable EXEs), `Get-DowserProperty` (deep file inspection)
- Source: `Public/Test-DowserExtractable.ps1` (classification logic documented in exe-static-classification-reference.md)
- Aliases: `Test-Extractable` (opt-in via `Enable-DowserAliases`)

### Test-DowserIntegrity

- Purpose: Layered corruption + hygiene detection for source trees. Dispatches by file category to the strongest available validator (7z t for archives with ZipFile/expand.exe/MSI-magic fallbacks; PE structural walk for EXE/DLL/SYS; read-accessibility probe for generic files), then runs an always-on hygiene scan for SCCM-distribution killers: hidden/system attributes, Zone.Identifier ADS (Mark-of-the-Web), other alternate data streams, and residue names (Thumbs.db, desktop.ini, .DS*Store, .*_, ~$_, _.tmp, _.bak, _.orig, _.swp, _.lock, _.partial, _.crdownload, _.part). Optional SHA256 hashing and baseline-CSV drift detection.
- Inputs: `Path` (pipeline, FullName alias), `Recurse`, `Filter`, `SevenZipPath`, `SkipSevenZip`, `ComputeHash`, `BaselineCsv`, `Detailed`, `IncludeClean`
- Outputs: Default emits one summary object with TotalFiles, per-Status counts (OK, Corrupt, Error, Warning, Suspicious, Residue, Unverified), ProblemCount, TopProblems[10], DetailsGlobal pointer. Full per-file array always stashed in `$global:DowserIntegrityDetails`. Use `-Detailed` to stream per-file objects (Path, RelativePath, Name, Extension, SizeBytes, Size, Category, Status, Method, Confidence, SHA256, BaselineMatch, Details, Issues[]) instead of the summary. Per-file stream defaults to problems only (Corrupt/Error/Warning/Suspicious/Residue); `-IncludeClean` adds OK and Unverified.
- Related: `Test-DowserExtractable` (EXE classification, not corruption), `Get-DowserReport` (metrics, not validation), `Expand-DowserExe` (extract once integrity confirmed)
- Source: `Public/Test-DowserIntegrity.ps1`
- Aliases: `Test-Integrity` (opt-in via `Enable-DowserAliases`)

### Expand-DowserExe

- Purpose: Extracts files from extractable EXE archives using 7-Zip. Runs Test-DowserExtractable first, then 7z x. ShouldProcess support (-WhatIf, -Confirm).
- Inputs: `Path` (pipeline, FullName alias), `Destination`, `SevenZipPath` (defaults to bare `7z` on non-Windows, the 7-Zip install path on Windows), `Force`, `PassThru`
- Outputs: Nothing by default (writes a one-line Write-Verbose summary). With `-PassThru`, emits one PSCustomObject per EXE: Path, Destination, Success (bool), ExitCode, Classification, FileCount, ArchiveType, Details. Auto-creates a destination folder named `<ExeName>_extracted` when -Destination is not given.
- Note: BEHAVIOR: `-PassThru` is opt-in. Earlier builds always emitted the result object; it is now suppressed unless `-PassThru` is supplied.
- Related: `Test-DowserExtractable` (classification without extraction), `Test-DowserIntegrity` (corruption detection)
- Source: `Public/Expand-DowserExe.ps1`
- Aliases: `Expand-Exe` (opt-in via `Enable-DowserAliases`)

### Start-DowserTransfer

- Purpose: Copies one or more files or directories to a destination with a pre-flight free-space and headroom check, then verifies every copied file by hash before reporting it migrated. Only copies and verifies; never deletes source files.
- Inputs: `Source` (required, pipeline, FullName alias, `string[]`: file or directory paths; directory sources copy recursively, preserving structure under a folder named after the source directory), `Destination` (required directory, created on demand), `HeadroomPercent` (default 10: required free space as a percentage of total bytes to copy, on top of the total itself), `ManifestPath` (optional; defaults to a timestamped JSON file under -Destination; not written on a -WhatIf dry run), `ThreadCount` (1-64; default: the lower of 8 or the processor count; passed to the shared pool as its chunk-count target, so concurrency is capped at the processor count). Supports -WhatIf/-Confirm (ConfirmImpact Medium).
- Outputs: PSCustomObject with Success, DryRun, FileCount, TotalBytes, BytesCopied, FailureCount, ManifestPath, Destination. Under `-WhatIf`, reports the real file count and byte total it would move and copies nothing.
- Note: Safety order per file, run in parallel on the shared runspace pool (`Invoke-RunspacePool` from the vendored `Modules/psrunspaces`, driven by `Private/Invoke-DowserTransferPool.ps1` and `Private/Invoke-DowserTransferWorker.ps1`): hash the source once (SHA256) -> copy -> hash the destination -> compare -> mark verified only on a match. A hash mismatch is a hard per-file failure; that file is never reported as migrated. A real run writes a JSON verification manifest (Items array with per-file SourcePath/DestinationPath/Success/SourceHash/DestHash), the required input to Remove-DowserTransferSource for a later, separate deletion pass. The write is wrapped in its own try/catch, so ManifestPath comes back $null if the write itself fails (disk full, permissions). `FailureCount` adds source failures to copy failures.
- Related: `Remove-DowserTransferSource` (manifest-gated deletion of verified source files)
- Source: `Public/Start-DowserTransfer.ps1`
- Aliases: `Start-Transfer` (opt-in via `Enable-DowserAliases`)

### Remove-DowserTransferSource

- Purpose: Deletes source files recorded as hash-verified in a Start-DowserTransfer manifest. Never runs as a side effect of Start-DowserTransfer.
- Inputs: `ManifestPath` (required: no implicit "last run" lookup). Supports -WhatIf/-Confirm (ConfirmImpact High).
- Outputs: PSCustomObject with Success, ManifestPath, TotalEntries, DeletedCount, SkippedCount, ReVerifyFailedCount, DeleteFailedCount.
- Note: Manifest entries not marked Success are skipped outright. For every remaining entry, re-hashes the destination file (SHA256) and compares it against the DestHash recorded in the manifest before deleting, a defense against a stale or tampered manifest. Any entry whose destination hash no longer matches is logged and skipped, never deleted.
- Related: `Start-DowserTransfer` (produces the manifest this function consumes)
- Source: `Public/Remove-DowserTransferSource.ps1`
- Aliases: `Remove-TransferSource` (opt-in via `Enable-DowserAliases`)

### Enable-DowserAliases

- Purpose: Registers the brandless aliases in `$DowserAliasMap` (for example `Find-File`, `Get-Map`, `dfast`, `pstree`) as global aliases in the current session. Opt-in: importing Dowser registers no aliases. A name already taken by a cmdlet or native application is always skipped; another alias or function with a different target is skipped unless `-Force` is given. An alias that already points at the same Dowser command is left alone.
- Inputs: `Force` (overwrite an existing alias or function name; builtins are still skipped)
- Outputs: None. Each registration, skip and failure is written to the verbose or warning log.
- Related: none
- Source: `Aliases/Aliases.ps1`

## Private helpers

Not exported. `Dowser.psm1` dot-sources them from `Private/` before the public functions so the public commands can call them. None of these files is a public entry point.

- `ConvertTo-DowserBytes.ps1`: Converts human-readable size strings (e.g., "1.5GB") to byte counts.
- `Export-DowserDuplicateHtml.ps1`: Renders the expandable duplicate-set HTML report for Find-DowserDuplicate's -ExportHtml.
- `Find-DowserFileWorker.ps1`: Pool worker for Find-DowserFile: scans one target folder, honouring the exclude list and the stop-on-first-match signal.
- `Find-DowserStringGatherWorker.ps1`: Pool worker for Find-DowserString phase 2: lists the matching files directly inside one folder.
- `Find-DowserStringSearchWorker.ps1`: Pool worker for Find-DowserString phase 3: searches one file for the patterns and returns one row per matching line, or a read-error row.
- `Format-DowserAge.ps1`: Renders elapsed time as "Nm/Nh/Nd ago" for Measure-DowserDirectory's freshness columns; $null blanks, future timestamps read "in future".
- `Format-DowserSize.ps1`: Formats byte counts into human-readable strings (e.g., "1.5 GB").
- `Get-DowserFilesystemSpace.ps1`: Free and total bytes of the filesystem holding a path (longest mount match on Linux and macOS); shared by Start-DowserTransfer.
- `Get-DowserJsonDiagnosis.ps1`: Probes a JSON/JSONL file and classifies it (valid JSON, valid JSONL, outer array, document sequence, comments, RECORD banner, tagged transcript, syntax error, non-JSON text, unreadable) for Test-DowserJson and Repair-DowserJson.
- `Get-DowserRelativeFileMap.ps1`: Maps every file under a root to its forward-slash relative path, pruning excluded folders and following no symlinked directories.
- `Get-DowserSortKey.ps1`: Generates sort keys for natural numeric ordering.
- `Get-WindowsErrorCode.ps1`: Maps an exception or HRESULT to a Windows error code; the exit-code vocabulary for transfers.
- `Invoke-DowserJsonKeyScan.ps1`: Bounded MTA runspace coordinator for JSON directory scans.
- `Invoke-DowserJsonKeyWorker.ps1`: Queue-consuming JSON scan worker.
- `Invoke-DowserJsonRepairScan.ps1`: Bounded MTA runspace coordinator that dispatches Invoke-DowserJsonRepairWorker across a repair task queue.
- `Invoke-DowserJsonRepairWorker.ps1`: Queue-consuming repair worker: writes the repaired copy, verifies it, moves the malformed source into JSON-Triage, and reports one result record.
- `Invoke-DowserMapIndexScan.ps1`: Parallel directory index for Get-DowserMap's folder filters: worker runspaces walk the tree and the main thread folds the listings bottom-up into MatchCache and IncludeFolderCache.
- `Invoke-DowserMapIndexWorker.ps1`: Lists queued directories for the Get-DowserMap index until the shared queue drains.
- `Invoke-DowserTransferPool.ps1`: Runs the transfer items through Invoke-RunspacePool with Invoke-DowserTransferWorker; reports PoolStarted false when the pool itself failed.
- `Invoke-DowserTransferWorker.ps1`: Pool worker: hash-copy-hash-verify for one transfer item, logs through $SyncHash.LogQueue.
- `Measure-DowserFileSet.ps1`: Single-pass size/count/largest/newest/oldest/age-bucket math for a file set, used by Measure-DowserDirectory in place of three Sort-Object passes.
- `Read-DowserJsonKeyFile.ps1`: Token-streaming JSON and JSONL reader.
- `Register-DowserPoolWorker.ps1`: Registers the four pool worker functions with the shared pool at module load; returns Success, Registered and Reason without throwing.
- `Select-DowserUniquePath.ps1`: Deduplicates a path list in O(n), preserving first-seen order.
- `Write-DowserJsonRepair.ps1`: Writes a diagnosis-approved repaired JSONL copy for Repair-DowserJson (comments, arrays, document sequences, RECORD banners, tagged transcripts, fragment records).
