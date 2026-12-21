
#Requires -Version 5.1

function Find-DowserFileWorker {
    <#
    .SYNOPSIS
        Pool worker: finds the files that match one scan target for Find-DowserFile.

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
        Runs inside the shared runspace pool, once per scan target, and returns the full
        paths of the matching files. The search root is walked without recursion because each
        of its subfolders is its own target. A walk with an exclude list or a stop signal
        goes folder by folder so an excluded folder is never entered and a match elsewhere
        stops the walk; every other walk uses Get-ChildItem. Never calls Write-Log and never
        throws on an unreadable folder.

    .PARAMETER Item
        The folder to scan.

    .PARAMETER SyncHash
        The synchronized hashtable the pool passes to every worker.

    .PARAMETER Pattern
        Wildcard patterns for file names.

    .PARAMETER NameTest
        True when several patterns are tested in-process instead of one -Filter.

    .PARAMETER Recurse
        Walk below the target.

    .PARAMETER MinBytes
        Smallest size to accept, or $null.

    .PARAMETER MaxBytes
        Largest size to accept, or $null.

    .PARAMETER After
        Earliest last-write time to accept.

    .PARAMETER Before
        Latest last-write time to accept.

    .PARAMETER ExcludePattern
        Wildcards tested against each name and full path.

    .PARAMETER RootPath
        The search root, which is never walked recursively.

    .PARAMETER StopOnFirst
        Stop the walk once any worker has found a match.

    .PARAMETER StopSignal
        Synchronized hashtable whose Stop key every worker reads and the finder sets.

    .OUTPUTS
        System.String. Full paths of the matching files.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Item,

        [Parameter(Mandatory = $true)]
        [hashtable]$SyncHash,

        [string[]]$Pattern = @('*'),
        [bool]$NameTest = $false,
        [bool]$Recurse = $true,
        [object]$MinBytes,
        [object]$MaxBytes,
        [object]$After,
        [object]$Before,
        [string[]]$ExcludePattern = @(),
        [string]$RootPath = '',
        [bool]$StopOnFirst = $false,
        [object]$StopSignal
    )

    function Test-DowserFileExcluded($entry, $patternsToTest) {
        foreach ($excludeWildcard in $patternsToTest) {
            if ($entry.Name -like $excludeWildcard -or $entry.FullName -like $excludeWildcard) {
                return $true
            }
        }
        return $false
    }

    function Test-DowserFileReparsePoint($entry) {
        try {
            return ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0
        }
        catch {
            return $false
        }
    }

    $found = [System.Collections.ArrayList]::new()
    if ($StopOnFirst -and $StopSignal.Stop) {
        return
    }

    # the search root is walked flat: each of its subfolders already has its own target
    $targetRecurse = $Recurse -and ($Item -ne $RootPath)

    if (@($ExcludePattern).Count -gt 0 -or $StopOnFirst) {
        # a folder walk is needed for exclusion (an excluded folder is never pushed) and for
        # stopping early (Get-ChildItem -Recurse buffers most of its listing first).
        # reparse-point folders are never pushed, so a link cannot return a file twice
        # and a cycle cannot grow the stack
        $stack = New-Object 'System.Collections.Generic.Stack[string]'
        $stack.Push($Item)
        # labeled so one break leaves both the while and the foreach
        :walkLoop while ($stack.Count -gt 0) {
            if ($StopOnFirst -and $StopSignal.Stop) {
                break walkLoop
            }
            $currentDir = $stack.Pop()
            $children = Get-ChildItem -LiteralPath $currentDir -Force -ErrorAction SilentlyContinue
            foreach ($child in $children) {
                # per child too, so a match elsewhere is noticed inside a huge folder
                if ($StopOnFirst -and $StopSignal.Stop) {
                    break walkLoop
                }
                if ($child.PSIsContainer) {
                    if ($targetRecurse -and -not (Test-DowserFileReparsePoint $child) -and -not (Test-DowserFileExcluded $child $ExcludePattern)) {
                        $stack.Push($child.FullName)
                    }
                    continue
                }
                if (Test-DowserFileExcluded $child $ExcludePattern) {
                    continue
                }
                $ok = $false
                foreach ($wildcard in $Pattern) {
                    if ($child.Name -like $wildcard) {
                        $ok = $true
                        break
                    }
                }
                if ($ok -and $MinBytes -and $child.Length -lt $MinBytes) {
                    $ok = $false
                }
                if ($ok -and $MaxBytes -and $child.Length -gt $MaxBytes) {
                    $ok = $false
                }
                if ($ok -and $After -and $child.LastWriteTime -lt $After) {
                    $ok = $false
                }
                if ($ok -and $Before -and $child.LastWriteTime -gt $Before) {
                    $ok = $false
                }
                if ($ok) {
                    [void]$found.Add($child.FullName)
                    if ($StopOnFirst) {
                        $StopSignal.Stop = $true
                        break walkLoop
                    }
                }
            }
        }
        return $found.ToArray()
    }

    $params = @{
        Path        = $Item
        File        = $true
        ErrorAction = 'SilentlyContinue'
        Force       = $true
    }
    if ($targetRecurse) {
        $params['Recurse'] = $true
    }
    if (-not $NameTest -and $Pattern[0] -ne '*') {
        $params['Filter'] = $Pattern[0]
    }

    foreach ($file in (Get-ChildItem @params)) {
        $ok = $true
        if ($NameTest) {
            $ok = $false
            foreach ($wildcard in $Pattern) {
                if ($file.Name -like $wildcard) {
                    $ok = $true
                    break
                }
            }
        }
        if ($ok -and $MinBytes -and $file.Length -lt $MinBytes) {
            $ok = $false
        }
        if ($ok -and $MaxBytes -and $file.Length -gt $MaxBytes) {
            $ok = $false
        }
        if ($ok -and $After -and $file.LastWriteTime -lt $After) {
            $ok = $false
        }
        if ($ok -and $Before -and $file.LastWriteTime -gt $Before) {
            $ok = $false
        }
        if ($ok) {
            [void]$found.Add($file.FullName)
        }
    }
    return $found.ToArray()
}
