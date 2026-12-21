function Write-RunspacePoolWorkerLog {
    <#
    .SYNOPSIS
        Relays queued worker log records to Write-Log on the calling thread.
    .DESCRIPTION
        Workers never call Write-Log. They enqueue records shaped @{ Severity; Message } on
        LogQueue and this function drains the queue on the main thread. An unknown severity
        is relayed as Info so a malformed worker record cannot break the drain.
    .PARAMETER Sync
        The synchronized hashtable that holds LogQueue.
    .OUTPUTS
        A helper result with Success, Relayed and Failed.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Sync
    )

    $validSeverity = @('Info', 'Information', 'Warning', 'Error', 'Verbose', 'Debug', 'Success')
    $relayed = 0
    $failed = 0
    $record = $null
    while ($Sync['LogQueue'].TryDequeue([ref]$record)) {
        $severity = 'Info'
        if ($record.Severity -in $validSeverity) {
            $severity = [string]$record.Severity
        }
        try {
            Write-Log -Message ([string]$record.Message) -Severity $severity
            $relayed++
        }
        catch {
            $failed++
            Add-RunspacePoolError -Sync $Sync -TaskId -1 -Operation 'RelayWorkerLog' -Target 'LogQueue' -ErrorRecord $_
        }
    }

    [pscustomobject]@{
        Success = ($failed -eq 0)
        Relayed = $relayed
        Failed  = $failed
    }
}
