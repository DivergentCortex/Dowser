function Receive-RunspacePoolJob {
    <#
    .SYNOPSIS
        Completes one pool job: EndInvoke, Streams.Error drain and Dispose.
    .DESCRIPTION
        Each step runs in its own boundary so one failure cannot skip the others. A completed
        handle is not success: EndInvoke failures and every record on the instance's error
        stream are retained in InvokeRunspacePool_Errors for the run summary.
    .PARAMETER Sync
        The synchronized hashtable that carries the run state.
    .PARAMETER Job
        One job returned by Start-RunspacePoolJob.
    .OUTPUTS
        A helper result with Success, TaskId and StreamErrors.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Sync,

        [Parameter(Mandatory = $true)]
        [object]$Job
    )

    $taskId = [int]$Job.TaskId
    $success = $true
    $streamErrors = 0

    Write-Log -Message "Attempting EndInvoke on chunk $taskId" -Severity Verbose
    try {
        $null = $Job.PowerShell.EndInvoke($Job.Handle)
    }
    catch {
        $success = $false
        $Sync['InvokeRunspacePool_WorkerStatus'][$taskId] = 'Failed'
        Add-RunspacePoolError -Sync $Sync -TaskId $taskId -Operation 'EndInvoke' -Target "chunk $taskId" -ErrorRecord $_
    }

    Write-Log -Message "Attempting Streams.Error drain on chunk $taskId" -Severity Verbose
    try {
        foreach ($streamError in @($Job.PowerShell.Streams.Error)) {
            $streamErrors++
            Add-RunspacePoolError -Sync $Sync -TaskId $taskId -Operation 'WorkerStream' -Target "chunk $taskId" -ErrorRecord $streamError
        }
    }
    catch {
        $success = $false
        Add-RunspacePoolError -Sync $Sync -TaskId $taskId -Operation 'DrainStreamsError' -Target "chunk $taskId" -ErrorRecord $_
    }

    Write-Log -Message "Attempting Dispose on chunk $taskId" -Severity Verbose
    try {
        $Job.PowerShell.Dispose()
    }
    catch {
        $success = $false
        Add-RunspacePoolError -Sync $Sync -TaskId $taskId -Operation 'Dispose' -Target "chunk $taskId" -ErrorRecord $_
    }

    if ($streamErrors -gt 0) { $success = $false }
    if (-not $success) { $Sync['InvokeRunspacePool_WorkerStatus'][$taskId] = 'Failed' }
    Add-RunspacePoolStep -Sync $Sync -Step 'ChunkReceived' -State $(if ($success) { 'Complete' } else { 'Failed' }) -TaskId $taskId -Detail "streamErrors=$streamErrors"

    [pscustomobject]@{
        Success      = $success
        TaskId       = $taskId
        StreamErrors = $streamErrors
    }
}
