function Reset-RunspacePoolState {
    <#
    .SYNOPSIS
        Starts a clean set of InvokeRunspacePool_ keys in a SyncHash for one run.
    .DESCRIPTION
        Replaces only the InvokeRunspacePool_ keys with new concurrent collections and makes
        sure the shared LogQueue exists. The keys are never cleared when a run ends, so the
        last run stays readable from the console. Keys owned by other functions are untouched.
    .PARAMETER Sync
        The synchronized hashtable that holds the run state.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Sync
    )

    $Sync['InvokeRunspacePool_Input'] = [System.Collections.Concurrent.ConcurrentDictionary[int, object]]::new()
    $Sync['InvokeRunspacePool_Steps'] = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
    $Sync['InvokeRunspacePool_Results'] = [System.Collections.Concurrent.ConcurrentDictionary[int, object]]::new()
    $Sync['InvokeRunspacePool_Errors'] = [System.Collections.Concurrent.ConcurrentBag[object]]::new()
    $Sync['InvokeRunspacePool_Progress'] = [System.Collections.Concurrent.ConcurrentQueue[int]]::new()
    $Sync['InvokeRunspacePool_WorkerStatus'] = [System.Collections.Concurrent.ConcurrentDictionary[int, string]]::new()
    if (-not $Sync.ContainsKey('LogQueue') -or $null -eq $Sync['LogQueue']) {
        $Sync['LogQueue'] = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
    }
}
