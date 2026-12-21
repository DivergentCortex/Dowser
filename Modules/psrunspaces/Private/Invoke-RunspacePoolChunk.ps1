function Invoke-RunspacePoolChunk {
    <#
    .SYNOPSIS
        Runs one chunk of items inside a pool runspace.
    .DESCRIPTION
        Registered on the pool's InitialSessionState and dispatched with AddCommand. For each
        item it calls the registered worker as: WorkerName -Item <item> -SyncHash <sync> @Argument.
        Every input, step, result, failure and progress mark is published to the SyncHash. The
        function never calls Write-Log; it enqueues records on LogQueue for the main thread.
        It must stay self-contained because it runs in a separate runspace.
    .PARAMETER TaskId
        The chunk number, used as the key in InvokeRunspacePool_WorkerStatus.
    .PARAMETER Items
        The items of this chunk.
    .PARAMETER FirstIndex
        The index in the full input of the first item of this chunk.
    .PARAMETER WorkerName
        The registered worker function to call for each item.
    .PARAMETER Argument
        Extra named parameters splatted into the worker.
    .PARAMETER SyncHash
        The synchronized hashtable that carries the run state.
    .OUTPUTS
        None. Results are published to InvokeRunspacePool_Results.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [int]$TaskId,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Items,

        [Parameter(Mandatory = $true)]
        [int]$FirstIndex,

        [Parameter(Mandatory = $true)]
        [string]$WorkerName,

        [hashtable]$Argument = @{},

        [Parameter(Mandatory = $true)]
        [hashtable]$SyncHash
    )

    $excerptLength = 120
    $failed = 0
    $SyncHash['InvokeRunspacePool_WorkerStatus'][$TaskId] = 'Running'
    Add-RunspacePoolStep -Sync $SyncHash -Step 'ChunkStart' -State 'Running' -TaskId $TaskId -Detail "items=$($Items.Count) first=$FirstIndex worker=$WorkerName"
    $SyncHash['LogQueue'].Enqueue(@{ Severity = 'Verbose'; Message = "Runspace pool chunk $TaskId started: $($Items.Count) items for worker $WorkerName" })

    for ($offset = 0; $offset -lt $Items.Count; $offset++) {
        $index = $FirstIndex + $offset
        $item = $Items[$offset]
        $text = [string]$item
        if ($text.Length -gt $excerptLength) {
            $text = $text.Substring(0, $excerptLength)
        }
        $SyncHash['InvokeRunspacePool_Input'][$index] = [pscustomobject]@{
            Index   = $index
            TaskId  = $TaskId
            Type    = if ($null -eq $item) { 'null' } else { $item.GetType().Name }
            Excerpt = $text
        }
        try {
            $output = @(& $WorkerName -Item $item -SyncHash $SyncHash @Argument)
            $SyncHash['InvokeRunspacePool_Results'][$index] = $output
            Add-RunspacePoolStep -Sync $SyncHash -Step 'ItemComplete' -State 'Complete' -TaskId $TaskId -Detail "index=$index outputs=$($output.Count)"
        }
        catch {
            $failed++
            Add-RunspacePoolError -Sync $SyncHash -TaskId $TaskId -ItemIndex $index -Operation "Worker:$WorkerName" -Target $text -ErrorRecord $_
            Add-RunspacePoolStep -Sync $SyncHash -Step 'ItemComplete' -State 'Failed' -TaskId $TaskId -Detail "index=$index"
        }
        $SyncHash['InvokeRunspacePool_Progress'].Enqueue($index)
    }

    $state = if ($failed -eq 0) { 'Complete' } else { 'Failed' }
    $SyncHash['InvokeRunspacePool_WorkerStatus'][$TaskId] = $state
    Add-RunspacePoolStep -Sync $SyncHash -Step 'ChunkEnd' -State $state -TaskId $TaskId -Detail "items=$($Items.Count) failed=$failed"
}
