function Close-RunspacePoolSession {
    <#
    .SYNOPSIS
        Closes and disposes the module's shared runspace pool.
    .DESCRIPTION
        Used when the pool must be rebuilt for a changed function set and from the module's
        OnRemove handler. Close and Dispose each run in their own boundary. Write-Log is
        used when it is available, because OnRemove can run after the logger is gone.
    .OUTPUTS
        A helper result with Success and Message.
    #>
    [CmdletBinding()]
    param()

    $success = $true
    $message = 'No shared pool was open'
    $canLog = [bool](Get-Command -Name Write-Log -ErrorAction SilentlyContinue)

    if ($null -ne $script:Pool) {
        $message = 'Closed and disposed the shared pool'
        if ($canLog) { Write-Log -Message 'Attempting Close on the shared runspace pool' -Severity Verbose }
        try {
            $script:Pool.Close()
        }
        catch {
            $success = $false
            $message = "Close failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)"
            if ($canLog) { Write-Log -Message "Failed to close the shared runspace pool: $message" -Severity Error }
        }
        if ($canLog) { Write-Log -Message 'Attempting Dispose on the shared runspace pool' -Severity Verbose }
        try {
            $script:Pool.Dispose()
        }
        catch {
            $success = $false
            $message = "Dispose failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)"
            if ($canLog) { Write-Log -Message "Failed to dispose the shared runspace pool: $message" -Severity Error }
        }
        $script:Pool = $null
        $script:PoolFunctions = @{}
        if ($success -and $canLog) { Write-Log -Message 'Closed and disposed the shared runspace pool' -Severity Success }
    }

    [pscustomobject]@{
        Success = $success
        Message = $message
    }
}
