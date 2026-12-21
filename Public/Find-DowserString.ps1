#Requires -Version 5.1

function Find-DowserString {
    <#
    .SYNOPSIS
        Searches for one or more text patterns across files in a directory.

    .NOTES
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
        -  Author:        Curtis Leggett                                  -
        =  Copyright:     2026 Divergent Cortex                           =
        -  Organization:  Divergent Cortex                                -
        =  Version:       See docs/CHANGELOG.md                           =
        =-=-                       =-=-=-=-=-=-=-=                     -=-=
        -  it is not water they seek, but the truth beneath the trees     -
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=

        Threading via Invoke-RunspacePool (DivergentCortex.Invoke-Runspaces, vendored in Modules/)
        Aho-Corasick compiled inline (C# Add-Type), shared across runspaces via AppDomain

    .DESCRIPTION
        Multi-threaded string search using the shared runspace pool for parallel file gathering
        and parallel search. Aho-Corasick is used automatically for multi-pattern literal searches
        (SearchMode auto or aho). Single patterns or regex fall back to per-line scan.

        File gathering and string searching are both parallelized via directory partitioning
        and chunked file processing.

    .PARAMETER Path
        Directory to search. Defaults to current directory. Accepts pipeline input.

    .PARAMETER Patterns
        One or more text patterns to search for. Required.

    .PARAMETER Extensions
        File glob patterns to include. Default is all files.

    .PARAMETER MaxThreads
        Max worker runspaces. Defaults to CPU count minus 1.

    .PARAMETER MaxFileSizeMB
        Skip files over this size. Default 10 MB.

    .PARAMETER UseRegex
        Treat Patterns as regex. Default is literal string matching.

    .PARAMETER CaseSensitive
        Case-sensitive matching. Default is case-insensitive.

    .PARAMETER Recurse
        Recurse subdirectories. Default $true.

    .PARAMETER ExcludeFolders
        Folder names to skip. Default: .git, node_modules, bin, obj.

    .PARAMETER ExcludeExtensions
        File extensions to skip (e.g. '.log', '.dll').

    .PARAMETER ContextLines
        Lines of context around each match. Default 0. Requires IncludeLineContent.

    .PARAMETER SearchMode
        auto   - picks aho for multi-pattern literal, manual for single
        aho    - force Aho-Corasick
        manual - literal IndexOf loop
        select - not implemented (kept for compat)

    .PARAMETER OutputMode
        counts  - one PSCustomObject per matching file with FilePath, MatchCount, and
                  LineNumbers as an integer array, plus file size and timestamps (default).
        files   - just file paths.
        matches - one object per matching line with file size and timestamps;
                  IncludeLineContent adds the line text.
        grouped - formatted directory and file summary for interactive display.
        singlefile - formatted summary for a single-file search.

    .PARAMETER IncludeLineContent
        Include the matching line text in results. Implicitly sets OutputMode to matches.

    .EXAMPLE
        Find-DowserString -Path . -Patterns 'TODO','FIXME' -Extensions '*.ps1' -Verbose

        Searches every .ps1 file under the current directory for TODO or FIXME.

    .EXAMPLE
        Find-DowserString -Path . -Patterns 'palimpsest' |
            Where-Object MatchCount -gt 10 |
            Sort-Object MatchCount -Descending

        Filters and sorts the per-file records returned by default.

    .EXAMPLE
        Find-DowserString -Path D:\repos -Patterns 'Write-Host' -Extensions '*.ps1' -OutputMode files

        Lists just the file paths under D:\repos that contain Write-Host.

    .INPUTS
        System.String
        A directory path can be piped to this function.

    .OUTPUTS
        System.Object
        Counts and matches return records with SizeBytes, SizeFormatted, CreationTime,
        CreationAge, LastWriteTime, and ModifiedAge. Other modes return their documented
        path strings or formatted text.
    #>
    [CmdletBinding()]
    [OutputType([psobject])]
    param(
        [Parameter(Position = 0, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
        [Alias('FullName')]
        [string]$Path = $PWD,

        [Parameter(Position = 1, Mandatory = $true)]
        [string[]]$Patterns,

        [string[]]$Extensions = @('*.*'),

        [int]$MaxThreads = ([Math]::Max(1, [Environment]::ProcessorCount - 1)),

        [int]$MaxFileSizeMB = 10,

        [switch]$UseRegex,

        [switch]$CaseSensitive,

        [switch]$Recurse,

        [Alias('ExcludeDirs')]
        [string[]]$ExcludeFolders = @('.git', 'node_modules', 'bin', 'obj'),

        [string[]]$ExcludeExtensions,

        [int]$ContextLines = 0,

        [ValidateSet('auto', 'aho', 'manual', 'select')]
        [string]$SearchMode = 'auto',

        [ValidateSet('grouped', 'counts', 'files', 'matches', 'singlefile')]
        [string]$OutputMode = 'counts',

        [switch]$IncludeLineContent
    )

    begin {
        $startTime = Get-Date

        if (-not $PSBoundParameters.ContainsKey('Recurse')) {
            $Recurse = $true 
        }
        if ($IncludeLineContent -and -not $PSBoundParameters.ContainsKey('OutputMode')) {
            $OutputMode = 'matches' 
        }

        $MaxFileSizeBytes = $MaxFileSizeMB * 1MB
        $ComputedMaxThreads = [Math]::Max(1, $MaxThreads)

        $UseAho = $false
        if ($SearchMode -eq 'aho') {
            $UseAho = $true
        }
        elseif ($SearchMode -eq 'auto') {
            # aho only makes sense for multiple literal patterns
            $UseAho = (-not $UseRegex) -and (@($Patterns).Count -gt 1)
        }

        # add-type loads into the shared appdomain so workers see it too
        # string still passed as a safety net for workers that race the main compile
        $ahoCode = @(
            'using System;'
            'using System.Collections.Generic;'
            ''
            'namespace FastSearch {'
            '    public class AhoCorasick {'
            '        private class Node {'
            '            public Dictionary<char, Node> next = new Dictionary<char, Node>();'
            '            public Node fail;'
            '            public List<int> output = new List<int>();'
            '        }'
            '        private Node root = new Node();'
            '        private string[] patterns;'
            '        public AhoCorasick(string[] patterns) {'
            '            this.patterns = patterns;'
            '            for (int i = 0; i < patterns.Length; i++) {'
            '                Node curr = root;'
            '                foreach (char c in patterns[i]) {'
            '                    if (!curr.next.ContainsKey(c)) { curr.next[c] = new Node(); }'
            '                    curr = curr.next[c];'
            '                }'
            '                curr.output.Add(i);'
            '            }'
            '            Queue<Node> queue = new Queue<Node>();'
            '            foreach (Node child in root.next.Values) { child.fail = root; queue.Enqueue(child); }'
            '            while (queue.Count > 0) {'
            '                Node r = queue.Dequeue();'
            '                foreach (var kv in r.next) {'
            '                    char c = kv.Key; Node u = kv.Value; queue.Enqueue(u);'
            '                    Node v = r.fail;'
            '                    while (v != null && !v.next.ContainsKey(c)) { v = v.fail; }'
            '                    u.fail = (v == null) ? root : v.next[c];'
            '                    if (u.fail != u) { foreach (int idx in u.fail.output) { u.output.Add(idx); } }'
            '                }'
            '            }'
            '        }'
            '        public List<Tuple<int,int>> Search(string text) {'
            '            var results = new List<Tuple<int,int>>();'
            '            Node curr = root;'
            '            for (int i = 0; i < text.Length; i++) {'
            '                while (curr != root && !curr.next.ContainsKey(text[i])) { curr = curr.fail; }'
            '                if (curr.next.ContainsKey(text[i])) { curr = curr.next[text[i]]; }'
            '                foreach (int idx in curr.output) {'
            '                    results.Add(Tuple.Create(i - patterns[idx].Length + 1, idx));'
            '                }'
            '            }'
            '            return results;'
            '        }'
            '    }'
            '}'
        ) -join [Environment]::NewLine

        if ($UseAho) {
            try {
                $null = [FastSearch.AhoCorasick] 
            }
            catch {
                Add-Type -TypeDefinition $ahoCode -ErrorAction Stop 
            }
        }

        Write-Log "Starting Find-DowserString"
        Write-Log "Find-DowserString: '$Path' patterns=[$($Patterns -join ', ')] mode=$SearchMode useAho=$UseAho outputMode=$OutputMode threads=$ComputedMaxThreads"

        # lives in function scope so end{} can still see it
        $allResults = [System.Collections.ArrayList]::new()
    }

    process {

        # .net statics choke on tilde and ps drive paths
        try {
            $Path = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath
        }
        catch {
            Write-Log "Find-DowserString failed resolving path '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
            return
        }

        # workers don't inherit drive mappings, so mapped paths resolve to unc
        $isFilePath = $false
        try {
            if ([System.IO.File]::Exists($Path)) {
                $isFilePath = $true 
            }
        }
        catch { 
        }

        if ($isFilePath) {
            try {
                $resolvedFile = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath
            }
            catch {
                $resolvedFile = $Path
            }
            Write-Log "Single file mode: '$resolvedFile'"
            $allFiles = @($resolvedFile)

        }
        else {

            # prune excluded folders at the branch so we never descend their subtrees

            $excludeSet = New-Object 'System.Collections.Generic.HashSet[string]'([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($name in $ExcludeFolders) {
                [void]$excludeSet.Add($name) 
            }

            $scanTargets = [System.Collections.ArrayList]::new()
            [void]$scanTargets.Add($Path)

            Write-Log "Find-DowserString Phase 1/4: Enumerating directories under '$Path'"
            Write-Progress -Activity 'Find-DowserString' -Status 'Phase 1/4: Enumerating directories...' -PercentComplete 0
            $phase1Start = Get-Date

            if ($Recurse) {
                $stack = [System.Collections.Generic.Stack[string]]::new()
                $stack.Push($Path)
                $lastTick = [Environment]::TickCount

                while ($stack.Count -gt 0) {
                    $current = $stack.Pop()
                    try {
                        foreach ($child in [System.IO.Directory]::EnumerateDirectories($current, '*', [System.IO.SearchOption]::TopDirectoryOnly)) {
                            $leaf = [System.IO.Path]::GetFileName($child)
                            if ($excludeSet.Contains($leaf)) {
                                continue 
                            }
                            [void]$scanTargets.Add($child)
                            $stack.Push($child)

                            # throttle progress updates to ~5/sec so the I/O cost stays negligible
                            $now = [Environment]::TickCount
                            if (($now - $lastTick) -ge 200) {
                                Write-Progress -Activity 'Find-DowserString' `
                                    -Status ("Phase 1/4: Enumerating directories ({0:N0} found, current: {1})" -f $scanTargets.Count, $leaf) `
                                    -PercentComplete -1
                                $lastTick = $now
                            }
                        }
                    }
                    catch {
                        # access denied, reparse points and vanished dirs just get skipped
                        Write-Log "Find-DowserString skipped inaccessible directory '$current': $($_.Exception.Message)" -Severity Verbose
                    }
                }
            }

            $phase1Duration = (Get-Date) - $phase1Start
            Write-Log ("Find-DowserString Phase 1/4: Found {0:N0} directories in {1:N1}s" -f $scanTargets.Count, $phase1Duration.TotalSeconds)

            Write-Log ("Find-DowserString Phase 2/4: Gathering files in {0:N0} directories" -f $scanTargets.Count)
            $phase2Start = Get-Date

            $gatherArgument = @{
                Extensions        = @($Extensions)
                MaxFileSizeBytes  = [long]$MaxFileSizeBytes
                ExcludeExtensions = @($ExcludeExtensions | Where-Object { $_ })
            }
            $gatherResults = $scanTargets.ToArray() | Invoke-RunspacePool `
                -WorkerName 'Find-DowserStringGatherWorker' `
                -Argument $gatherArgument `
                -ThreadCount $ComputedMaxThreads `
                -ProgressActivity 'Find-DowserString Phase 2/4: Scanning directories for files' `
                -SyncHash $script:SyncHash

            # Select-Object -Unique is O(n^2) and stalls for tens of minutes on a
            # quarter-million paths, so use Select-DowserUniquePath (single-pass HashSet)
            $allFiles = @(Select-DowserUniquePath -Path $gatherResults)
            $phase2Duration = (Get-Date) - $phase2Start
            Write-Log ("Find-DowserString Phase 2/4: Matched {0:N0} files in {1:N1}s" -f $allFiles.Count, $phase2Duration.TotalSeconds)

        }  # end else (directory mode)

        if ($allFiles.Count -eq 0) {
            Write-Log "Find-DowserString: no files matched extension/size filters in '$Path'" -Severity Warning
            return
        }

        Write-Log ("Find-DowserString Phase 3/4: Searching {0:N0} files for {1} pattern(s)" -f $allFiles.Count, @($Patterns).Count)
        $phase3Start = Get-Date

        # aho for multi-pattern literal, regex or manual otherwise; the match rules live in Find-DowserStringSearchWorker
        $searchArgument = @{
            Patterns           = @($Patterns)
            UseRegex           = [bool]$UseRegex
            CaseSensitive      = [bool]$CaseSensitive
            UseAho             = [bool]$UseAho
            AhoCode            = [string]$ahoCode
            IncludeLineContent = [bool]$IncludeLineContent
        }
        $searchResults = $allFiles | Invoke-RunspacePool `
            -WorkerName 'Find-DowserStringSearchWorker' `
            -Argument $searchArgument `
            -ThreadCount $ComputedMaxThreads `
            -ProgressActivity 'Find-DowserString Phase 3/4: Searching files' `
            -SyncHash $script:SyncHash

        # read-error rows report a skipped file, they are not matches
        $readErrorCount = 0
        if ($searchResults) {
            foreach ($r in $searchResults) {
                if ($null -eq $r) {
                    continue
                }
                if ($r.Pattern -eq '[READ-ERROR]') {
                    $readErrorCount++
                    Write-Log "Find-DowserString could not read '$($r.FilePath)', file not searched: $($r.Error)" -Severity Warning
                    continue
                }
                [void]$allResults.Add($r)
            }
        }

        $phase3Duration = (Get-Date) - $phase3Start
        Write-Log ("Find-DowserString Phase 3/4: Done. {0:N0} match rows from {1:N0} files in {2:N1}s, {3:N0} unreadable" -f $allResults.Count, $allFiles.Count, $phase3Duration.TotalSeconds, $readErrorCount)
    }

    end {
        $results = @($allResults)

        # grouping and sorting a large match set is real work, not free
        $phase4Start = Get-Date
        Write-Log ("Find-DowserString Phase 4/4: Formatting {0:N0} match rows as '{1}'" -f $results.Count, $OutputMode)
        Write-Progress -Activity 'Find-DowserString' -Status ("Phase 4/4: Formatting {0:N0} match rows..." -f $results.Count) -PercentComplete 0

        if ($results.Count -gt 0) {
            $fileMetadata = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::Ordinal)
            if ($OutputMode -in @('counts', 'matches')) {
                $matchedPaths = @(Select-DowserUniquePath -Path $results.FilePath)
                $metadataNow = Get-Date
                Write-Log ("Find-DowserString loading metadata for {0:N0} matching files" -f $matchedPaths.Count) -Severity Verbose

                foreach ($filePath in $matchedPaths) {
                    try {
                        $file = Get-Item -LiteralPath $filePath -ErrorAction Stop
                        $fileMetadata[$filePath] = @{
                            SizeBytes     = [long]$file.Length
                            SizeFormatted = Format-DowserSize -DataValue $file.Length
                            CreationTime  = [datetime]$file.CreationTime
                            CreationAge   = Format-DowserAge -Timestamp $file.CreationTime -Now $metadataNow
                            LastWriteTime = [datetime]$file.LastWriteTime
                            ModifiedAge  = Format-DowserAge -Timestamp $file.LastWriteTime -Now $metadataNow
                        }
                    }
                    catch {
                        Write-Log "Find-DowserString could not read metadata for '$filePath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                        $fileMetadata[$filePath] = @{
                            SizeBytes     = $null
                            SizeFormatted = $null
                            CreationTime  = $null
                            CreationAge   = $null
                            LastWriteTime = $null
                            ModifiedAge  = $null
                        }
                    }
                }
                Write-Log ("Find-DowserString loaded metadata for {0:N0} matching files" -f $matchedPaths.Count) -Severity Verbose
            }

            switch ($OutputMode) {
                'singlefile' {
                    # window the context around each hit so long minified lines don't drown it
                    $totalMatches = [int]($results | Measure-Object -Property Count -Sum).Sum
                    $uniqueLines = @($results | Select-Object -ExpandProperty LineNumber -Unique).Count
                    $sorted = $results | Sort-Object LineNumber
                    $sampleCap = 25
                    $sample = $sorted | Select-Object -First $sampleCap
                    $remaining = [Math]::Max(0, @($sorted).Count - $sampleCap)
                    $patList = (@($results | Select-Object -ExpandProperty Pattern -Unique) -join ', ')
                    $filePath = @($results)[0].FilePath
                    $window = 40

                    Write-Output $filePath
                    Write-Output ("  Pattern(s) : {0}" -f $patList)
                    Write-Output ("  Matches    : {0:N0} across {1:N0} line(s)" -f $totalMatches, $uniqueLines)
                    Write-Output ''

                    foreach ($m in $sample) {
                        $line = if ($m.PSObject.Properties['Line']) {
                            $m.Line 
                        }
                        else {
                            '' 
                        }
                        $pat = $m.Pattern
                        if ($null -eq $line) {
                            $line = '' 
                        }

                        $idx = -1
                        if ($pat -and $line) {
                            $idx = $line.IndexOf($pat, [System.StringComparison]::OrdinalIgnoreCase)
                        }

                        if ($idx -lt 0) {
                            # no literal hit on regex or mapped-aho lines, head-truncate instead
                            $snippet = ($line -replace '\s+', ' ').Trim()
                            if ($snippet.Length -gt ($window * 2 + 20)) {
                                $snippet = $snippet.Substring(0, $window * 2 + 17) + '...'
                            }
                        }
                        else {
                            $start = [Math]::Max(0, $idx - $window)
                            $end = [Math]::Min($line.Length, $idx + $pat.Length + $window)
                            $snippet = $line.Substring($start, $end - $start)
                            $snippet = ($snippet -replace '\s+', ' ').Trim()
                            if ($start -gt 0) {
                                $snippet = '...' + $snippet 
                            }
                            if ($end -lt $line.Length) {
                                $snippet = $snippet + '...' 
                            }
                        }

                        Write-Output ('  {0,6}: {1}' -f $m.LineNumber, $snippet)
                    }

                    if ($remaining -gt 0) {
                        Write-Output ''
                        Write-Output ("  (+ {0:N0} more match row(s) - re-run with -OutputMode matches for full list)" -f $remaining)
                    }
                }
                'grouped' {
                    Write-Progress -Activity 'Find-DowserString' -Status 'Phase 4/4: Grouping match rows by file...' -PercentComplete 0
                    $fileGroups = @($results | Group-Object FilePath)
                    $groupTotal = $fileGroups.Count
                    $groupDone = 0
                    $lastTick = [Environment]::TickCount

                    $perFile = foreach ($fg in $fileGroups) {
                        $total = 0
                        foreach ($row in $fg.Group) {
                            $total += $row.Count 
                        }
                        # Sort-Object -Unique is O(n log n); Select-Object -Unique is O(n^2)
                        $lineNums = @($fg.Group.LineNumber | Sort-Object -Unique)

                        # throttle to ~5/sec, same as the phase 1 enumeration loop
                        $groupDone++
                        $now = [Environment]::TickCount
                        if (($now - $lastTick) -ge 200) {
                            Write-Progress -Activity 'Find-DowserString' `
                                -Status ("Phase 4/4: Formatting ({0:N0} / {1:N0} files)" -f $groupDone, $groupTotal) `
                                -PercentComplete ([Math]::Min(100, [int](($groupDone / $groupTotal) * 100)))
                            $lastTick = $now
                        }

                        [pscustomobject]@{
                            FilePath    = $fg.Name
                            Directory   = [System.IO.Path]::GetDirectoryName($fg.Name)
                            FileName    = [System.IO.Path]::GetFileName($fg.Name)
                            MatchCount  = $total
                            LineNumbers = $lineNums
                        }
                    }

                    Write-Progress -Activity 'Find-DowserString' -Status ("Phase 4/4: Sorting {0:N0} files..." -f $groupTotal) -PercentComplete 100
                    $perFile = @($perFile | Sort-Object Directory, FileName)

                    $byDir = $perFile | Group-Object Directory
                    $first = $true
                    foreach ($g in $byDir) {
                        if (-not $first) {
                            Write-Output '' 
                        }
                        $first = $false

                        $fileCount = @($g.Group).Count
                        $dirMatches = [int]($g.Group | Measure-Object -Property MatchCount -Sum).Sum
                        $fileWord = if ($fileCount -eq 1) {
                            'file'  
                        }
                        else {
                            'files'   
                        }
                        $matchWord = if ($dirMatches -eq 1) {
                            'match' 
                        }
                        else {
                            'matches' 
                        }
                        Write-Output ("{0}  ({1} {2}, {3} {4})" -f $g.Name, $fileCount, $fileWord, $dirMatches, $matchWord)

                        $maxLen = ($g.Group | ForEach-Object { $_.FileName.Length } | Measure-Object -Maximum).Maximum
                        $padTo = [Math]::Min(80, [Math]::Max(30, $maxLen))
                        $fmt = "    {0,-$padTo}  [{1,4}]  {2}"

                        foreach ($row in $g.Group) {
                            $count = @($row.LineNumbers).Count
                            if ($count -le 8) {
                                $word = if ($count -eq 1) {
                                    'line' 
                                }
                                else {
                                    'lines' 
                                }
                                $linesText = "$word " + ($row.LineNumbers -join ', ')
                            }
                            else {
                                $head = ($row.LineNumbers | Select-Object -First 8) -join ', '
                                $linesText = "lines $head, (+{0} more)" -f ($count - 8)
                            }
                            Write-Output ($fmt -f $row.FileName, $row.MatchCount, $linesText)
                        }
                    }

                    $totalFiles = @($perFile).Count
                    $totalMatches = [int]($perFile | Measure-Object -Property MatchCount -Sum).Sum
                    $totalDirs = @($byDir).Count
                    Write-Log "Find-DowserString: $totalMatches matches across $totalFiles files in $totalDirs directories"
                }
                'counts' {
                    $grouped = $results | Group-Object FilePath | ForEach-Object {
                        $total = [int]($_.Group | Measure-Object -Property Count -Sum).Sum
                        $lineNums = $_.Group.LineNumber | Sort-Object -Unique
                        [pscustomobject]@{
                            FilePath      = $_.Name
                            MatchCount    = $total
                            LineNumbers   = [int[]]@($lineNums)
                            SizeBytes     = $fileMetadata[$_.Name].SizeBytes
                            SizeFormatted = $fileMetadata[$_.Name].SizeFormatted
                            CreationTime  = $fileMetadata[$_.Name].CreationTime
                            CreationAge   = $fileMetadata[$_.Name].CreationAge
                            LastWriteTime = $fileMetadata[$_.Name].LastWriteTime
                            ModifiedAge   = $fileMetadata[$_.Name].ModifiedAge
                        }
                    }
                    $grouped | Sort-Object FilePath | Write-Output
                    Write-Log "Find-DowserString: $($results.Count) matches across $(@($grouped).Count) files"
                }
                'files' {
                    $uniqueFiles = @(Select-DowserUniquePath -Path $results.FilePath | Sort-Object)
                    $uniqueFiles | Write-Output
                    Write-Log "Find-DowserString: $($uniqueFiles.Count) files with matches"
                }
                'matches' {
                    $results |
                        Sort-Object FilePath, LineNumber |
                        ForEach-Object {
                            $_ | Add-Member -NotePropertyMembers $fileMetadata[$_.FilePath] -PassThru
                        } |
                        Write-Output
                    Write-Log "Find-DowserString: $($results.Count) matches"
                }
            }
        }

        Write-Progress -Activity 'Find-DowserString' -Completed
        Write-Log ("Find-DowserString Phase 4/4: Formatted output in {0:N1}s" -f ((Get-Date) - $phase4Start).TotalSeconds)

        $duration = New-TimeSpan -Start $startTime -End (Get-Date)
        Write-Log "Find-DowserString completed in $([Math]::Round($duration.TotalSeconds, 2))s"
        Write-Log "Ending Find-DowserString"
    }
}
