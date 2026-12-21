
#Requires -Version 5.1

function Find-DowserStringGatherWorker {
    <#
    .SYNOPSIS
        Pool worker: lists the files in one folder that Find-DowserString should search.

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
        Runs inside the shared runspace pool, once per folder. Returns the full paths of the
        files directly in the folder whose name matches an extension wildcard, whose
        extension is not excluded and whose size is within the limit. Never calls Write-Log.

    .PARAMETER Item
        The folder to list.

    .PARAMETER SyncHash
        The synchronized hashtable the pool passes to every worker.

    .PARAMETER Extensions
        Wildcards tested against each file name.

    .PARAMETER MaxFileSizeBytes
        Files larger than this are skipped.

    .PARAMETER ExcludeExtensions
        Extensions to skip, with or without the leading dot.

    .OUTPUTS
        System.String. Full paths of the files to search.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Item,

        [Parameter(Mandatory = $true)]
        [hashtable]$SyncHash,

        [string[]]$Extensions = @('*'),
        [long]$MaxFileSizeBytes = [long]::MaxValue,
        [string[]]$ExcludeExtensions = @()
    )

    $excludeExtSet = New-Object 'System.Collections.Generic.HashSet[string]'([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($excluded in $ExcludeExtensions) {
        $normalized = $excluded.ToLowerInvariant()
        if ($normalized -notmatch '^\.') {
            $normalized = ".$normalized"
        }
        [void]$excludeExtSet.Add($normalized)
    }

    $found = [System.Collections.ArrayList]::new()
    foreach ($file in (Get-ChildItem -Path $Item -File -Force -ErrorAction SilentlyContinue)) {
        $matchesExt = $false
        foreach ($wildcard in $Extensions) {
            if ($file.Name -like $wildcard) {
                $matchesExt = $true
                break
            }
        }
        if (-not $matchesExt) {
            continue
        }
        if ($excludeExtSet.Count -gt 0 -and $file.Extension -and $excludeExtSet.Contains($file.Extension.ToLowerInvariant())) {
            continue
        }
        if ($file.Length -gt $MaxFileSizeBytes) {
            continue
        }
        [void]$found.Add($file.FullName)
    }
    return $found.ToArray()
}
