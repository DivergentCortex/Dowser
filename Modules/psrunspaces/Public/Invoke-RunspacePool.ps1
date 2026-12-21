function Invoke-RunspacePool {
    <#
    .SYNOPSIS
        Runs a registered worker over every input item on the module's shared runspace pool.
    .DESCRIPTION
        Input is split into chunks (BatchSize items each, or the item count divided by
        ThreadCount rounded up) and each chunk is dispatched to the shared pool with AddCommand
        and AddParameter. The worker is called once per item as
        WorkerName -Item <item> -SyncHash <sync> @Argument. The main thread relays worker log
        records to Write-Log, renders Write-Progress with an ETA, and decides success from the
        recorded errors, the chunk statuses and the processed count, not from handle completion.

        Run state lives in the SyncHash keys InvokeRunspacePool_Input, _Steps, _Results,
        _Errors, _Progress and _WorkerStatus plus LogQueue. They are reset at the start of each
        run and kept after it, so the last run stays readable. Failures never throw; they are
        retained in InvokeRunspacePool_Errors. Write-Log must be available in the session.
    .PARAMETER InputObject
        The items to process. Accepts the pipeline.
    .PARAMETER WorkerName
        A function registered with Register-RunspaceFunction.
    .PARAMETER Argument
        Extra named parameters splatted into the worker for every item.
    .PARAMETER ThreadCount
        Chunk-count target when BatchSize is 0. Defaults to the processor count.
    .PARAMETER BatchSize
        Items per chunk. 0 divides the input evenly across ThreadCount. The chunk size is raised
        when needed so a run never dispatches more than 256 chunks, which bounds the number of
        queued PowerShell instances for a small BatchSize over a large input.
    .PARAMETER ProgressActivity
        The Write-Progress activity text.
    .PARAMETER SyncHash
        The synchronized hashtable that carries the run state. Defaults to the module's
        exported SyncHash. A consumer may pass its own table.
    .EXAMPLE
        Register-RunspaceFunction -Name Measure-Item -ScriptBlock { param($Item, $SyncHash) $Item * 10 }
        1..25 | Invoke-RunspacePool -WorkerName Measure-Item
    .OUTPUTS
        The worker's output objects, one flat stream in input order.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$InputObject,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$WorkerName,

        [hashtable]$Argument = @{},

        [ValidateRange(1, 1024)]
        [int]$ThreadCount = [Math]::Max(1, [Environment]::ProcessorCount),

        [ValidateRange(0, [int]::MaxValue)]
        [int]$BatchSize = 0,

        [ValidateNotNullOrEmpty()]
        [string]$ProgressActivity = 'Runspace pool',

        [hashtable]$SyncHash = $script:SyncHash
    )

    begin {
        $items = [System.Collections.Generic.List[object]]::new()
    }

    process {
        foreach ($entry in $InputObject) {
            $items.Add($entry) 
        }
    }

    end {
        $sync = $SyncHash
        if (-not $sync.IsSynchronized) {
            $sync = [hashtable]::Synchronized($sync) 
        }
        Reset-RunspacePoolState -Sync $sync
        $timer = [System.Diagnostics.Stopwatch]::StartNew()
        $total = $items.Count
        $ready = $true

        if (-not (Get-Command -Name Write-Log -ErrorAction SilentlyContinue)) {
            $ready = $false
            Add-RunspacePoolError -Sync $sync -TaskId -1 -Operation 'Prerequisite' -Target 'Write-Log' -Message 'Write-Log is not available in this session' -Reported
        }

        if ($ready) {
            Write-Log -Message "Runspace pool run starting: worker $WorkerName, $total items" -Severity Info
            if (-not $script:RegisteredFunctions.ContainsKey($WorkerName)) {
                $ready = $false
                Write-Log -Message "Runspace pool worker $WorkerName is not registered, call Register-RunspaceFunction first" -Severity Error
                Add-RunspacePoolError -Sync $sync -TaskId -1 -Operation 'ResolveWorker' -Target $WorkerName -Message 'Worker function is not registered' -Reported
            }
        }

        if ($ready -and $total -eq 0) {
            $ready = $false
            Write-Log -Message "Runspace pool run completed: worker $WorkerName had no items" -Severity Success
        }

        $session = $null
        if ($ready) {
            $session = Get-RunspacePoolSession -Sync $sync
            $ready = $session.Success
        }

        $jobs = [System.Collections.Generic.List[object]]::new()
        $chunkCount = 0
        if ($ready) {
            $chunkSize = if ($BatchSize -gt 0) {
                $BatchSize 
            }
            else {
                [int][Math]::Ceiling($total / $ThreadCount) 
            }
            $chunkSize = [Math]::Max($chunkSize, [int][Math]::Ceiling($total / $script:MaximumChunkCount))
            $chunkCount = [int][Math]::Ceiling($total / $chunkSize)
            for ($taskId = 0; $taskId -lt $chunkCount; $taskId++) {
                $first = $taskId * $chunkSize
                $count = [Math]::Min($chunkSize, $total - $first)
                $started = Start-RunspacePoolJob -Pool $session.Pool -TaskId $taskId -Items $items.GetRange($first, $count).ToArray() -FirstIndex $first -WorkerName $WorkerName -Argument $Argument -Sync $sync
                if ($started.Success) {
                    $jobs.Add($started.Job) 
                }
            }
            Add-RunspacePoolStep -Sync $sync -Step 'Dispatch' -State 'Complete' -Detail "chunks=$chunkCount started=$($jobs.Count) chunkSize=$chunkSize"
        }

        if ($ready -and $jobs.Count -gt 0) {
            $null = Wait-RunspacePoolJob -Sync $sync -Job $jobs.ToArray() -Total $total -Activity $ProgressActivity
            foreach ($job in $jobs) {
                $null = Receive-RunspacePoolJob -Sync $sync -Job $job 
            }
        }

        if ($ready) {
            foreach ($failure in @($sync['InvokeRunspacePool_Errors'] | Where-Object { -not $_.Reported } | Sort-Object TaskId, ItemIndex)) {
                Write-Log -Message "Runspace pool failure: worker $WorkerName chunk $($failure.TaskId) item $($failure.ItemIndex) operation $($failure.Operation) target '$($failure.Target)': $($failure.ExceptionType): $($failure.Message)" -Severity Error
            }
            $processed = $sync['InvokeRunspacePool_Progress'].Count
            $completeChunks = @($sync['InvokeRunspacePool_WorkerStatus'].Values | Where-Object { $_ -eq 'Complete' }).Count
            $failureCount = $sync['InvokeRunspacePool_Errors'].Count
            $succeeded = ($failureCount -eq 0 -and $completeChunks -eq $chunkCount -and $processed -eq $total)
            $outputs = 0
            foreach ($index in @($sync['InvokeRunspacePool_Results'].Keys | Sort-Object)) {
                foreach ($output in $sync['InvokeRunspacePool_Results'][$index]) {
                    $outputs++
                    $output
                }
            }
            $summary = "worker $WorkerName, $processed of $total items, $completeChunks of $chunkCount chunks complete, $outputs outputs, $failureCount failures, $([int]$timer.ElapsedMilliseconds) ms"
            if ($succeeded) {
                Write-Log -Message "Runspace pool run completed: $summary" -Severity Success
            }
            else {
                Write-Log -Message "Runspace pool run finished with failures: $summary" -Severity Warning
            }
        }
    }
}
