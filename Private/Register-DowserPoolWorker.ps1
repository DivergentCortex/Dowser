
#Requires -Version 5.1

function Register-DowserPoolWorker {
    <#
    .SYNOPSIS
        Registers the functions that run inside the shared runspace pool.

    .NOTES
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
        -  Author:        Curtis Leggett                                  -
        =  Copyright:     2026 Divergent Cortex                           =
        -  Organization:  Divergent Cortex                                -
        =  Version:       See docs/CHANGELOG.md                           =
        =-=-                       =-=-=-=-=-=-=-=                     -=-=
        -  it is not water they seek, but the truth beneath the trees     -
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=

    .DESCRIPTION
        The pool runs in separate runspaces that see only registered functions. Four workers
        are registered: Find-DowserFileWorker, Find-DowserStringGatherWorker,
        Find-DowserStringSearchWorker and Invoke-DowserTransferWorker. None of them call
        Write-Log; they return what they found and the caller reports it. Registration is
        idempotent: an unchanged definition leaves the open pool as it is.

    .EXAMPLE
        Register-DowserPoolWorker

        Returns Success, the registration status of each worker and a Reason on failure.

    .OUTPUTS
        PSCustomObject with Success, Registered and Reason.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $functions = [ordered]@{
        'Find-DowserFileWorker'         = ${function:Find-DowserFileWorker}
        'Find-DowserStringGatherWorker' = ${function:Find-DowserStringGatherWorker}
        'Find-DowserStringSearchWorker' = ${function:Find-DowserStringSearchWorker}
        'Invoke-DowserTransferWorker'   = ${function:Invoke-DowserTransferWorker}
    }

    $registered = [System.Collections.Generic.List[string]]::new()
    $failed = $null
    foreach ($name in $functions.Keys) {
        $record = $null
        try {
            $record = Register-RunspaceFunction -Name $name -ScriptBlock $functions[$name] -ErrorAction Stop
        }
        catch {
            Write-Log "RunspaceFunctionRegister failed for '$name': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
            $failed = $name
            break
        }
        if ($null -eq $record -or $record.Status -in 'Refused', 'Failed') {
            $status = if ($null -eq $record) { 'no record' } else { $record.Status }
            Write-Log "RunspaceFunctionRegister for '$name' did not register ($status), so the pool does not carry it" -Severity Error
            $failed = $name
            break
        }
        $registered.Add("$name=$($record.Status)")
    }

    if ($null -ne $failed) {
        return [pscustomobject]@{ Success = $false; Registered = @($registered); Reason = "RegisterFailed:$failed" }
    }
    return [pscustomobject]@{ Success = $true; Registered = @($registered); Reason = $null }
}
