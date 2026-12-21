function Get-RunspacePoolSession {
    <#
    .SYNOPSIS
        Returns the module's one shared runspace pool, building it when needed.
    .DESCRIPTION
        The pool is created once through RunspaceFactory from an InitialSessionState that
        carries the module's chunk worker and every registered function as
        SessionStateFunctionEntry definitions. A later call reuses the open pool. The pool is
        rebuilt only when the function set differs from the one the pool was built with.
    .PARAMETER Sync
        The synchronized hashtable that carries the run state.
    .OUTPUTS
        A helper result with Success, Pool, Rebuilt and Message.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Sync
    )

    $result = [pscustomobject]@{ Success = $false; Pool = $null; Rebuilt = $false; Message = '' }
    $definitions = @{}
    $collected = $true

    try {
        foreach ($name in $script:InternalWorkerFunctions) {
            $definitions[$name] = (Get-Command -Name $name -CommandType Function -ErrorAction Stop).ScriptBlock.ToString()
        }
        foreach ($name in $script:RegisteredFunctions.Keys) {
            $definitions[$name] = $script:RegisteredFunctions[$name]
        }
    }
    catch {
        $collected = $false
        $result.Message = "Collecting worker function definitions failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)"
        Write-Log -Message $result.Message -Severity Error
        Add-RunspacePoolError -Sync $Sync -TaskId -1 -Operation 'CollectFunctions' -Target 'InitialSessionState' -ErrorRecord $_ -Reported
    }

    $changed = $false
    if ($collected) {
        if ($script:PoolFunctions.Count -ne $definitions.Count) {
            $changed = $true
        }
        else {
            foreach ($name in $definitions.Keys) {
                if (-not $script:PoolFunctions.ContainsKey($name) -or $script:PoolFunctions[$name] -ne $definitions[$name]) {
                    $changed = $true
                }
            }
        }
    }

    $reusable = $collected -and $null -ne $script:Pool -and $script:Pool.RunspacePoolStateInfo.State -eq 'Opened' -and -not $changed
    if ($reusable) {
        $result.Success = $true
        $result.Pool = $script:Pool
        $result.Message = 'Reused the open shared pool'
        Write-Log -Message $result.Message -Severity Verbose
    }

    $closeFailed = $false
    if ($collected -and -not $reusable -and $null -ne $script:Pool) {
        $closed = Close-RunspacePoolSession
        if (-not $closed.Success) {
            $closeFailed = $true
            $result.Message = $closed.Message
            Add-RunspacePoolError -Sync $Sync -TaskId -1 -Operation 'ClosePool' -Target 'RunspacePool' -Message $closed.Message -Reported
        }
    }

    if ($collected -and -not $reusable -and -not $closeFailed) {
        $maximum = [Math]::Max(1, [Environment]::ProcessorCount)
        Write-Log -Message "Opening the shared runspace pool: $($definitions.Count) functions, up to $maximum runspaces" -Severity Verbose
        try {
            $state = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
            foreach ($name in $definitions.Keys) {
                $entry = [System.Management.Automation.Runspaces.SessionStateFunctionEntry]::new($name, $definitions[$name])
                $state.Commands.Add($entry)
            }
            $pool = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspacePool(1, $maximum, $state, $Host)
            $pool.ThreadOptions = [System.Management.Automation.Runspaces.PSThreadOptions]::ReuseThread
            $pool.Open()
            $script:Pool = $pool
            $script:PoolFunctions = $definitions
            $result.Success = ($pool.RunspacePoolStateInfo.State -eq 'Opened')
            $result.Pool = $pool
            $result.Rebuilt = $true
            if ($result.Success) {
                $result.Message = "Opened the shared pool with $($definitions.Count) functions and up to $maximum runspaces"
                Write-Log -Message $result.Message -Severity Success
                Add-RunspacePoolStep -Sync $Sync -Step 'PoolOpen' -State 'Complete' -Detail "functions=$($definitions.Count) maximum=$maximum"
            }
            else {
                $result.Message = "The shared pool did not reach the Opened state: $($pool.RunspacePoolStateInfo.State)"
                Write-Log -Message $result.Message -Severity Error
                Add-RunspacePoolError -Sync $Sync -TaskId -1 -Operation 'OpenPool' -Target 'RunspacePool' -Message $result.Message -Reported
            }
        }
        catch {
            $result.Message = "Opening the shared pool failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)"
            Write-Log -Message $result.Message -Severity Error
            Add-RunspacePoolError -Sync $Sync -TaskId -1 -Operation 'OpenPool' -Target 'RunspacePool' -ErrorRecord $_ -Reported
        }
    }

    $result
}
