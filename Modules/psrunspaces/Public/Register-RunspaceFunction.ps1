function Register-RunspaceFunction {
    <#
    .SYNOPSIS
        Registers a worker function so the shared pool carries it as a SessionStateFunctionEntry.
    .DESCRIPTION
        The definition is stored by name. The next Invoke-RunspacePool builds the pool with it,
        or rebuilds the idle pool when a registration is new or changed. A worker has the
        signature param($Item, $SyncHash, ...) and receives each input item as -Item.
    .PARAMETER Name
        The function name the pool will know the worker by.
    .PARAMETER ScriptBlock
        The worker body, including its param block.
    .EXAMPLE
        Register-RunspaceFunction -Name Measure-Item -ScriptBlock { param($Item, $SyncHash) $Item * 2 }
    .OUTPUTS
        One record: Name, Status (Registered, Updated, Unchanged, Refused or Failed) and PoolRebuildPending.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z][A-Za-z0-9-]*$')]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [scriptblock]$ScriptBlock
    )

    $canLog = [bool](Get-Command -Name Write-Log -ErrorAction SilentlyContinue)
    $status = 'Registered'
    if ($canLog) {
        Write-Log -Message "Attempting registration of runspace function ${Name}" -Severity Verbose 
    }

    if ($script:InternalWorkerFunctions -contains $Name) {
        $status = 'Refused'
        if ($canLog) {
            Write-Log -Message "Refused to register ${Name}: the name belongs to the module" -Severity Error 
        }
    }
    else {
        try {
            $definition = $ScriptBlock.ToString()
            if ($script:RegisteredFunctions.ContainsKey($Name)) {
                $status = if ($script:RegisteredFunctions[$Name] -eq $definition) {
                    'Unchanged' 
                }
                else {
                    'Updated' 
                }
            }
            $script:RegisteredFunctions[$Name] = $definition
            if ($canLog) {
                Write-Log -Message "Runspace function ${Name}: $status" -Severity Verbose 
            }
        }
        catch {
            $status = 'Failed'
            if ($canLog) {
                Write-Log -Message "Registering runspace function ${Name} failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error 
            }
        }
    }

    [pscustomobject]@{
        Name               = $Name
        Status             = $status
        PoolRebuildPending = ($status -in 'Registered', 'Updated' -and $null -ne $script:Pool)
    }
}
