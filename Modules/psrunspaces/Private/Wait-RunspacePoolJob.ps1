
function Wait-RunspacePoolJob {
    <#
    .SYNOPSIS
        Drains a running pool on the main thread: log relay and Write-Progress with an ETA.
    .DESCRIPTION
        Polls until every job handle completes. Each pass relays queued worker log records and
        renders Write-Progress from the processed count. The ETA is the elapsed time per
        processed item times the items remaining, shown as soon as one item has been processed.
        Progress ends with -Completed. The log relay owns its own failures and reports them in
        its result; Write-Progress has its own boundary, and one failure stops further progress
        calls for the run while the drain continues.
    .PARAMETER Sync
        The synchronized hashtable that carries the run state.
    .PARAMETER Job
        The jobs returned by Start-RunspacePoolJob.
    .PARAMETER Total
        The number of items in the run.
    .PARAMETER Activity
        The Write-Progress activity.
    .OUTPUTS
        A helper result with Success and ElapsedMs.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Sync,

        [Parameter(Mandatory = $true)]
        [object[]]$Job,

        [Parameter(Mandatory = $true)]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$Total,

        [Parameter(Mandatory = $true)]
        [string]$Activity
    )

    $pollMilliseconds = 100
    $success = $true
    $progressWorks = $true
    $timer = [System.Diagnostics.Stopwatch]::StartNew()

    do {
        $relay = Write-RunspacePoolWorkerLog -Sync $Sync
        if (-not $relay.Success) { $success = $false }
        $processed = $Sync['InvokeRunspacePool_Progress'].Count
        $elapsed = $timer.Elapsed.TotalSeconds
        $progress = @{
            Activity        = $Activity
            Status          = "$processed of $Total processed"
            PercentComplete = [int][Math]::Min(100, [Math]::Floor(100 * $processed / $Total))
        }
        if ($processed -gt 0) {
            $progress['SecondsRemaining'] = [int][Math]::Ceiling(($elapsed / $processed) * [Math]::Max(0, $Total - $processed))
        }
        if ($progressWorks) {
            try {
                Write-Progress @progress -ErrorAction Stop
            }
            catch {
                $progressWorks = $false
                $success = $false
                Write-Log -Message "Write-Progress failed for activity ${Activity}, so progress display stops for this run: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                Add-RunspacePoolError -Sync $Sync -TaskId -1 -Operation 'Drain' -Target $Activity -ErrorRecord $_ -Reported
            }
        }
        $pending = @($Job | Where-Object { -not $_.Handle.IsCompleted })
        if ($pending.Count -gt 0) {
            Start-Sleep -Milliseconds $pollMilliseconds
        }
    } while ($pending.Count -gt 0)

    $relay = Write-RunspacePoolWorkerLog -Sync $Sync
    if (-not $relay.Success) { $success = $false }

    if ($progressWorks) {
        try {
            Write-Progress -Activity $Activity -Completed -ErrorAction Stop
        }
        catch {
            $success = $false
            Write-Log -Message "Write-Progress could not complete activity ${Activity}: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            Add-RunspacePoolError -Sync $Sync -TaskId -1 -Operation 'Drain' -Target $Activity -ErrorRecord $_ -Reported
        }
    }
    $timer.Stop()

    [pscustomobject]@{
        Success   = $success
        ElapsedMs = [int]$timer.ElapsedMilliseconds
    }
}
