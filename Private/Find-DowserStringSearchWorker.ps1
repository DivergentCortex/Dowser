
#Requires -Version 5.1

function Find-DowserStringSearchWorker {
    <#
    .SYNOPSIS
        Pool worker: searches one file for the Find-DowserString patterns.

    .NOTES
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
        -  Author:        Curtis Leggett                                  -
        =  Copyright:     2026 Divergent Cortex                           =
        -  Organization:  Divergent Cortex                                -
        =  Version:       See docs/CHANGELOG.md                           =
        =-=-                       =-=-=-=-=-=-=-=                     -=-=
        -  it is not water they seek, but the truth beneath the trees     -
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=

    .DESCRIPTION
        Runs inside the shared runspace pool, once per file. Reads the file and returns one
        row per matching line with FilePath, LineNumber, Pattern and Count, plus Line when
        requested. Several literal patterns use the FastSearch.AhoCorasick matcher; regex and
        single patterns are matched line by line, and the first matching pattern on a line
        wins on both paths. A file that cannot be read returns one row whose Pattern is
        [READ-ERROR], so the caller can report it. Never calls Write-Log.

    .PARAMETER Item
        The full path of the file to search.

    .PARAMETER SyncHash
        The synchronized hashtable the pool passes to every worker.

    .PARAMETER Patterns
        The patterns to look for.

    .PARAMETER UseRegex
        Treat each pattern as a regular expression.

    .PARAMETER CaseSensitive
        Match case exactly.

    .PARAMETER UseAho
        Use the Aho-Corasick matcher for several literal patterns.

    .PARAMETER AhoCode
        The C# source of FastSearch.AhoCorasick, compiled here when a runspace has not seen it.

    .PARAMETER IncludeLineContent
        Add the matching line to each row.

    .OUTPUTS
        PSCustomObject. One row per matching line, or one [READ-ERROR] row.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Item,

        [Parameter(Mandatory = $true)]
        [hashtable]$SyncHash,

        [string[]]$Patterns = @(),
        [bool]$UseRegex = $false,
        [bool]$CaseSensitive = $false,
        [bool]$UseAho = $false,
        [string]$AhoCode = '',
        [bool]$IncludeLineContent = $false
    )

    # a runspace that raced the main-thread compile compiles the type itself
    if ($UseAho -and $AhoCode) {
        try {
            $null = [FastSearch.AhoCorasick]
        }
        catch {
            Add-Type -TypeDefinition $AhoCode -ErrorAction SilentlyContinue
        }
    }

    $results = [System.Collections.ArrayList]::new()
    try {
        $content = Get-Content -Path $Item -Raw -ErrorAction Stop
        if (-not $content) {
            return
        }
        $lines = $content -split '\r?\n'

        if ($UseAho) {
            $searchPats = if ($CaseSensitive) {
                [string[]]$Patterns
            }
            else {
                [string[]]($Patterns | ForEach-Object { $_.ToLowerInvariant() })
            }
            $ac = [FastSearch.AhoCorasick]::new($searchPats)

            for ($i = 0; $i -lt $lines.Count; $i++) {
                $line = $lines[$i]
                $searchLine = if ($CaseSensitive) {
                    $line
                }
                else {
                    $line.ToLowerInvariant()
                }
                $hits = $ac.Search($searchLine)
                if ($hits.Count -gt 0) {
                    $row = [pscustomobject]@{
                        FilePath   = $Item
                        LineNumber = $i + 1
                        Pattern    = $Patterns[$hits[0].Item2]
                        Count      = $hits.Count
                    }
                    if ($IncludeLineContent) {
                        $row | Add-Member -NotePropertyName Line -NotePropertyValue $line
                    }
                    [void]$results.Add($row)
                }
            }
        }
        else {
            for ($i = 0; $i -lt $lines.Count; $i++) {
                $line = $lines[$i]

                foreach ($pattern in $Patterns) {
                    $matchCount = 0

                    if ($UseRegex) {
                        $regexOptions = if ($CaseSensitive) {
                            [System.Text.RegularExpressions.RegexOptions]::None
                        }
                        else {
                            [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
                        }
                        $matchCount = ([regex]::Matches($line, $pattern, $regexOptions)).Count
                    }
                    else {
                        $comparison = if ($CaseSensitive) {
                            [System.StringComparison]::Ordinal
                        }
                        else {
                            [System.StringComparison]::OrdinalIgnoreCase
                        }
                        $start = 0
                        while ($true) {
                            $index = $line.IndexOf($pattern, $start, $comparison)
                            if ($index -ge 0) {
                                $matchCount++
                                $start = $index + $pattern.Length
                            }
                            else {
                                break
                            }
                        }
                    }

                    if ($matchCount -gt 0) {
                        $row = [pscustomobject]@{
                            FilePath   = $Item
                            LineNumber = $i + 1
                            Pattern    = $pattern
                            Count      = $matchCount
                        }
                        if ($IncludeLineContent) {
                            $row | Add-Member -NotePropertyName Line -NotePropertyValue $line
                        }
                        [void]$results.Add($row)
                        # the first matching pattern on a line wins, same as the aho path
                        break
                    }
                }
            }
        }
    }
    catch {
        # a row tells the caller the file was skipped; [void] keeps the insert index out of the output
        [void]$results.Add([pscustomobject]@{
                FilePath   = $Item
                LineNumber = 0
                Pattern    = '[READ-ERROR]'
                Count      = 0
                Error      = $_.Exception.Message
            })
    }
    return $results.ToArray()
}
