
#Requires -Version 5.1

function Invoke-DowserTransferPool {
    <#
    .SYNOPSIS
        Runs Invoke-DowserTransferWorker over the transfer items on the shared runspace pool.

    .DESCRIPTION
        Hands the items to Invoke-RunspacePool from DivergentCortex.Invoke-Runspaces with
        Invoke-DowserTransferWorker as the registered worker. The pool module relays the
        worker log records to Write-Log, renders Write-Progress and records every failure in
        the module SyncHash. The chunk count follows -ThreadCount, so no more than that many
        files are copied at once even though the shared pool itself is wider. PoolStarted is
        false only when the pool could not run at all, which is read from the pool errors
        that carry no item (TaskId below zero).

    .PARAMETER TransferItem
        Objects with SourcePath and DestinationPath to copy and verify.

    .PARAMETER ThreadCount
        Maximum concurrent workers.

    .PARAMETER TotalBytes
        Total bytes across all items, reported in the start line.

    .OUTPUTS
        PSCustomObject with PoolStarted (bool, $false only when the runspace pool itself
        failed to run, distinct from the pool running and simply processing zero items)
        and Results (System.Object[], one structured result per item, see
        Invoke-DowserTransferWorker).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object[]]$TransferItem,

        [int]$ThreadCount = [Math]::Min(8, [Environment]::ProcessorCount),

        [long]$TotalBytes = 0
    )

    $workerCount = [Math]::Min($TransferItem.Count, [Math]::Max(1, $ThreadCount))
    Write-Log "Start-DowserTransfer starting $workerCount transfer worker(s) for $($TransferItem.Count) file(s), $TotalBytes bytes" -Severity Info

    $results = @()
    $poolRan = $true
    try {
        $results = @($TransferItem | Invoke-RunspacePool -WorkerName 'Invoke-DowserTransferWorker' -ThreadCount $workerCount -ProgressActivity 'Start-DowserTransfer' -SyncHash $script:SyncHash)
    }
    catch {
        $poolRan = $false
        Write-Log "Invoke-DowserTransferPool could not run the shared pool: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
    }

    if ($poolRan) {
        $poolErrors = @($script:SyncHash['InvokeRunspacePool_Errors'] | Where-Object { $_.TaskId -lt 0 })
        if ($poolErrors.Count -gt 0) {
            $poolRan = $false
            Write-Log "Invoke-DowserTransferPool: the shared pool did not run ($($poolErrors[0].Operation): $($poolErrors[0].Message))" -Severity Error
        }
    }

    return [pscustomobject]@{
        PoolStarted = $poolRan
        Results     = @($results)
    }
}
