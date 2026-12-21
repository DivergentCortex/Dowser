function Start-RunspacePoolJob {
    <#
    .SYNOPSIS
        Dispatches one chunk to the shared pool with AddCommand and AddParameter.
    .DESCRIPTION
        Values reach the pool runspace as explicit parameters of the registered chunk worker.
        SessionStateProxy is not used because pool members are shared and stateless.
    .PARAMETER Pool
        The shared runspace pool.
    .PARAMETER TaskId
        The chunk number.
    .PARAMETER Items
        The items of the chunk.
    .PARAMETER FirstIndex
        The index in the full input of the first item.
    .PARAMETER WorkerName
        The registered worker function to call for each item.
    .PARAMETER Argument
        Extra named parameters splatted into the worker.
    .PARAMETER Sync
        The synchronized hashtable that carries the run state.
    .OUTPUTS
        A helper result with Success, Job and Message. Job carries TaskId, PowerShell, Handle and Count.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.Runspaces.RunspacePool]$Pool,

        [Parameter(Mandatory = $true)]
        [int]$TaskId,

        [Parameter(Mandatory = $true)]
        [object[]]$Items,

        [Parameter(Mandatory = $true)]
        [int]$FirstIndex,

        [Parameter(Mandatory = $true)]
        [string]$WorkerName,

        [hashtable]$Argument = @{},

        [Parameter(Mandatory = $true)]
        [hashtable]$Sync
    )

    $result = [pscustomobject]@{ Success = $false; Job = $null; Message = '' }
    $shell = $null
    $handle = $null

    try {
        $shell = [System.Management.Automation.PowerShell]::Create()
        $shell.RunspacePool = $Pool
        $null = $shell.AddCommand('Invoke-RunspacePoolChunk').
            AddParameter('TaskId', $TaskId).
            AddParameter('Items', $Items).
            AddParameter('FirstIndex', $FirstIndex).
            AddParameter('WorkerName', $WorkerName).
            AddParameter('Argument', $Argument).
            AddParameter('SyncHash', $Sync)
    }
    catch {
        $result.Message = "Preparing chunk $TaskId failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)"
        Write-Log -Message $result.Message -Severity Error
        Add-RunspacePoolError -Sync $Sync -TaskId $TaskId -Operation 'PrepareChunk' -Target $WorkerName -ErrorRecord $_ -Reported
    }

    if ($null -ne $shell -and [string]::IsNullOrEmpty($result.Message)) {
        Write-Log -Message "Attempting BeginInvoke on chunk $TaskId for worker $WorkerName" -Severity Verbose
        try {
            $handle = $shell.BeginInvoke()
            $result.Job = [pscustomobject]@{ TaskId = $TaskId; PowerShell = $shell; Handle = $handle; Count = $Items.Count }
            $result.Success = $true
            Write-Log -Message "Dispatched chunk $TaskId with $($Items.Count) items to worker $WorkerName" -Severity Verbose
        }
        catch {
            $result.Message = "Dispatching chunk $TaskId failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)"
            Write-Log -Message $result.Message -Severity Error
            Add-RunspacePoolError -Sync $Sync -TaskId $TaskId -Operation 'BeginInvoke' -Target $WorkerName -ErrorRecord $_ -Reported
        }
    }

    if (-not $result.Success) {
        $Sync['InvokeRunspacePool_WorkerStatus'][$TaskId] = 'Failed'
        if ($null -ne $shell) {
            try {
                $shell.Dispose()
            }
            catch {
                Write-Log -Message "Disposing the unstarted chunk $TaskId failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            }
        }
    }

    $result
}
