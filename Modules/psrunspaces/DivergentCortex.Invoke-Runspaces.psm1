# =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
# -  Module: DivergentCortex.Invoke-Runspaces                       -
# =                                                                 =
# -  Created on:    04/23/2024                                      -
# =  Author:        Curtis Leggett                                  =
# -  Copyright:     2026 Divergent Cortex                           -
# =  Organization:  Divergent Cortex                                =
# -  Version:       2026.12.20.2237                                 -
# =-=-                       =-=-=-=-=-=-=-=                     -=-=
# -       Order is an illusion.                                     -
# =                It began with the assumption,                    =
# -                        that everything must take its turn.      -
# =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
# PowerShell runspace pool family: one shared pool, 
# one exported SyncHash. 
# It needs Write-Log (DivergentCortex.Witness) in the session

$moduleBase = $PSScriptRoot

$SyncHash = [hashtable]::Synchronized(@{
        LogQueue = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
    })
$script:Pool = $null
$script:PoolFunctions = @{}
$script:RegisteredFunctions = @{}
$script:MaximumChunkCount = 256
$script:InternalWorkerFunctions = @('Invoke-RunspacePoolChunk', 'Add-RunspacePoolStep', 'Add-RunspacePoolError')

foreach ($folder in @('Private', 'Public')) {
    foreach ($file in Get-ChildItem -Path (Join-Path $moduleBase $folder) -Filter '*.ps1' -File) {
        . $file.FullName
    }
}

$ExecutionContext.SessionState.Module.OnRemove = {
    $null = Close-RunspacePoolSession
}

Export-ModuleMember -Function @(
    'Invoke-RunspacePool'
    'Register-RunspaceFunction'
) -Variable 'SyncHash'
