# shared pool, SyncHash keys, function injection, error capture and cleanup

BeforeAll {
    $global:RunspacePoolTestLog = [System.Collections.Generic.List[object]]::new()
    function global:Write-Log {
        param([string]$Message, [string]$Severity = 'Info')
        $global:RunspacePoolTestLog.Add([pscustomobject]@{ Severity = $Severity; Message = $Message })
    }
    $script:manifest = Join-Path (Split-Path -Parent $PSScriptRoot) 'DivergentCortex.Invoke-Runspaces.psd1'
    Import-Module $script:manifest -Force
    $script:module = Get-Module DivergentCortex.Invoke-Runspaces
    $script:sync = & $script:module { $SyncHash }

    Register-RunspaceFunction -Name Measure-TestItem -ScriptBlock {
        param($Item, $SyncHash, $Multiplier = 10)
        $Item * $Multiplier
    } | Out-Null
}

AfterAll {
    Remove-Module DivergentCortex.Invoke-Runspaces -ErrorAction SilentlyContinue
    Remove-Item Function:\Write-Log -ErrorAction SilentlyContinue
    Remove-Variable RunspacePoolTestLog -Scope Global -ErrorAction SilentlyContinue
}

Describe 'manifest and exports' {
    It 'exports exactly the two public functions and the SyncHash variable' {
        $data = Test-ModuleManifest -Path $script:manifest
        @($data.ExportedFunctions.Keys | Sort-Object) | Should -Be @('Invoke-RunspacePool', 'Register-RunspaceFunction')
        @($data.ExportedVariables.Keys) | Should -Be @('SyncHash')
        (Import-PowerShellDataFile $script:manifest).VariablesToExport | Should -Be @('SyncHash')
    }

    It 'keeps private helpers out of the session' {
        Get-Command Invoke-RunspacePoolChunk -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
    }

    It 'creates one synchronized SyncHash with a LogQueue at import' {
        $script:sync.IsSynchronized | Should -BeTrue
        $script:sync['LogQueue'].GetType() | Should -Be ([System.Collections.Concurrent.ConcurrentQueue[object]])
    }
}

Describe 'parameter validation' {
    It 'rejects ThreadCount 0' {
        { Invoke-RunspacePool -InputObject 1 -WorkerName Measure-TestItem -ThreadCount 0 } | Should -Throw
    }
    It 'rejects a negative BatchSize' {
        { Invoke-RunspacePool -InputObject 1 -WorkerName Measure-TestItem -BatchSize -1 } | Should -Throw
    }
    It 'rejects an empty worker name' {
        { Invoke-RunspacePool -InputObject 1 -WorkerName '' } | Should -Throw
    }
    It 'rejects an invalid registration name' {
        { Register-RunspaceFunction -Name 'bad name' -ScriptBlock { 1 } } | Should -Throw
    }
}

Describe 'Invoke-RunspacePool results' {
    BeforeEach {
        $global:RunspacePoolTestLog.Clear()
    }

    It 'returns every worker output in input order' {
        $out = @(1..25 | Invoke-RunspacePool -WorkerName Measure-TestItem -BatchSize 5)
        $out.Count | Should -Be 25
        ($out | Measure-Object -Sum).Sum | Should -Be 3250
        $out[0] | Should -Be 10
        $out[24] | Should -Be 250
    }

    It 'accepts -InputObject the same as the pipeline' {
        $out = @(Invoke-RunspacePool -InputObject (1..5) -WorkerName Measure-TestItem)
        ($out | Measure-Object -Sum).Sum | Should -Be 150
    }

    It 'passes Argument to the worker' {
        $out = @(Invoke-RunspacePool -InputObject (1..3) -WorkerName Measure-TestItem -Argument @{ Multiplier = 2 })
        ($out | Measure-Object -Sum).Sum | Should -Be 12
    }

    It 'chunks by BatchSize' {
        $null = Invoke-RunspacePool -InputObject (1..25) -WorkerName Measure-TestItem -BatchSize 5
        $script:sync['InvokeRunspacePool_WorkerStatus'].Count | Should -Be 5
    }

    It 'chunks by ThreadCount when BatchSize is 0' {
        $null = Invoke-RunspacePool -InputObject (1..25) -WorkerName Measure-TestItem -ThreadCount 4
        $script:sync['InvokeRunspacePool_WorkerStatus'].Count | Should -Be 4
    }

    It 'emits nothing for empty input and logs completion' {
        @(Invoke-RunspacePool -InputObject @() -WorkerName Measure-TestItem).Count | Should -Be 0
        $global:RunspacePoolTestLog.Message -match 'had no items' | Should -Not -BeNullOrEmpty
    }

    It 'logs Info at start and Success with totals at the end' {
        $null = Invoke-RunspacePool -InputObject (1..10) -WorkerName Measure-TestItem
        $global:RunspacePoolTestLog[0].Severity | Should -Be 'Info'
        $last = $global:RunspacePoolTestLog[-1]
        $last.Severity | Should -Be 'Success'
        $last.Message | Should -Match '10 of 10 items'
    }
}

Describe 'function injection through the InitialSessionState' {
    It 'lets a worker call another registered function' {
        Register-RunspaceFunction -Name Get-TestOffset -ScriptBlock { param($Value) $Value + 1000 } | Out-Null
        Register-RunspaceFunction -Name Add-TestOffset -ScriptBlock { param($Item, $SyncHash) Get-TestOffset -Value $Item } | Out-Null
        $out = @(Invoke-RunspacePool -InputObject (1..3) -WorkerName Add-TestOffset)
        $out | Should -Be @(1001, 1002, 1003)
    }

    It 'reports registration status and refuses module-owned names' {
        $first = Register-RunspaceFunction -Name Get-TestStatus -ScriptBlock { 1 }
        $again = Register-RunspaceFunction -Name Get-TestStatus -ScriptBlock { 1 }
        $changed = Register-RunspaceFunction -Name Get-TestStatus -ScriptBlock { 2 }
        $first.Status | Should -Be 'Registered'
        $again.Status | Should -Be 'Unchanged'
        $changed.Status | Should -Be 'Updated'
        $refused = @(Register-RunspaceFunction -Name Invoke-RunspacePoolChunk -ScriptBlock { 1 })
        $refused.Count | Should -Be 1
        $refused[0].Name | Should -Be 'Invoke-RunspacePoolChunk'
        $refused[0].Status | Should -Be 'Refused'
        $refused[0].PoolRebuildPending | Should -BeFalse
        $script:module.Invoke({ $script:RegisteredFunctions.ContainsKey('Invoke-RunspacePoolChunk') }) | Should -BeFalse
    }
}

Describe 'shared pool lifetime' {
    It 'reuses one pool across calls and rebuilds it only when a registration changes' {
        Register-RunspaceFunction -Name Get-PoolStable -ScriptBlock { param($Item, $SyncHash) $Item } | Out-Null
        $null = Invoke-RunspacePool -InputObject 1 -WorkerName Get-PoolStable
        $poolBefore = & $script:module { $script:Pool }
        $global:RunspacePoolTestLog.Clear()
        $null = Invoke-RunspacePool -InputObject 1 -WorkerName Get-PoolStable
        $poolAfter = & $script:module { $script:Pool }
        [object]::ReferenceEquals($poolBefore, $poolAfter) | Should -BeTrue
        ($global:RunspacePoolTestLog.Message -match 'Opened the shared pool').Count | Should -Be 0

        Register-RunspaceFunction -Name Get-PoolStable -ScriptBlock { param($Item, $SyncHash) $Item + 1 } | Out-Null
        $null = Invoke-RunspacePool -InputObject 1 -WorkerName Get-PoolStable
        $poolRebuilt = & $script:module { $script:Pool }
        [object]::ReferenceEquals($poolBefore, $poolRebuilt) | Should -BeFalse
        $poolBefore.RunspacePoolStateInfo.State | Should -Be 'Closed'
    }

    It 'closes and disposes the pool in OnRemove' {
        $null = Invoke-RunspacePool -InputObject 1 -WorkerName Measure-TestItem
        $pool = & $script:module { $script:Pool }
        $pool.RunspacePoolStateInfo.State | Should -Be 'Opened'
        Remove-Module DivergentCortex.Invoke-Runspaces
        $pool.RunspacePoolStateInfo.State | Should -Be 'Closed'
        Import-Module $script:manifest -Force
        $script:module = Get-Module DivergentCortex.Invoke-Runspaces
        $script:sync = & $script:module { $SyncHash }
        [object]::ReferenceEquals((Get-Variable -Name SyncHash -ValueOnly), $script:sync) | Should -BeTrue
        Register-RunspaceFunction -Name Measure-TestItem -ScriptBlock {
            param($Item, $SyncHash, $Multiplier = 10)
            $Item * $Multiplier
        } | Out-Null
    }
}

Describe 'progress rendering' {
    BeforeAll {
        Register-RunspaceFunction -Name Test-SlowItem -ScriptBlock {
            param($Item, $SyncHash)
            Start-Sleep -Milliseconds 400
            $Item
        } | Out-Null
    }

    BeforeEach {
        $global:RunspacePoolProgressCalls = [System.Collections.Generic.List[object]]::new()
        Mock Write-Progress -ModuleName DivergentCortex.Invoke-Runspaces {
            $global:RunspacePoolProgressCalls.Add([pscustomobject]@{
                    Activity         = $Activity
                    Status           = $Status
                    PercentComplete  = $PercentComplete
                    SecondsRemaining = if ($null -ne $SecondsRemaining -and $SecondsRemaining -ge 0) { $SecondsRemaining } else { $null }
                    Completed        = [bool]$Completed
                })
        }
    }

    AfterAll {
        Remove-Variable RunspacePoolProgressCalls -Scope Global -ErrorAction SilentlyContinue
    }

    It 'renders activity, processed-of-total status, percent and an ETA, then completes' {
        $null = Invoke-RunspacePool -InputObject (1..2) -WorkerName Test-SlowItem -ThreadCount 1 -ProgressActivity 'Slow items'
        $calls = @($global:RunspacePoolProgressCalls)
        $calls.Count | Should -BeGreaterThan 1
        (@($calls | ForEach-Object { $_.Activity } | Select-Object -Unique) -join '|') | Should -Be 'Slow items'
        $first = $calls[0]
        $first.Status | Should -Be '0 of 2 processed'
        $first.PercentComplete | Should -Be 0
        $first.SecondsRemaining | Should -BeNullOrEmpty
        $withEta = @($calls | Where-Object { $null -ne $_.SecondsRemaining })
        $withEta.Count | Should -BeGreaterThan 0
        $withEta[0].Status | Should -Match '^[12] of 2 processed$'
        $withEta[0].SecondsRemaining | Should -BeGreaterOrEqual 0
        $calls[-1].Completed | Should -BeTrue
        @($calls | Where-Object Completed).Count | Should -Be 1
    }

    It 'stops progress calls after a Write-Progress failure and still returns every output' {
        Mock Write-Progress -ModuleName DivergentCortex.Invoke-Runspaces { throw 'progress host failed' }
        $out = @(Invoke-RunspacePool -InputObject (1..2) -WorkerName Test-SlowItem -ThreadCount 1)
        $out | Should -Be @(1, 2)
        @($script:sync['InvokeRunspacePool_Errors'] | Where-Object Operation -eq 'Drain').Count | Should -Be 1
        $global:RunspacePoolTestLog[-1].Severity | Should -Be 'Warning'
        Should -Invoke Write-Progress -ModuleName DivergentCortex.Invoke-Runspaces -Times 1 -Exactly
    }
}

Describe 'bounded dispatch' {
    It 'never dispatches more than the maximum chunk count for a small BatchSize' {
        $null = Invoke-RunspacePool -InputObject (1..1000) -WorkerName Measure-TestItem -BatchSize 1
        $script:sync['InvokeRunspacePool_WorkerStatus'].Count | Should -BeLessOrEqual 256
        $script:sync['InvokeRunspacePool_Progress'].Count | Should -Be 1000
    }
}

Describe 'SyncHash state' {
    BeforeEach {
        $null = Invoke-RunspacePool -InputObject (1..6) -WorkerName Measure-TestItem -BatchSize 3
    }

    It 'holds every InvokeRunspacePool key with its concurrent type' {
        $script:sync['InvokeRunspacePool_Input'].GetType() | Should -Be ([System.Collections.Concurrent.ConcurrentDictionary[int, object]])
        $script:sync['InvokeRunspacePool_Steps'].GetType() | Should -Be ([System.Collections.Concurrent.ConcurrentQueue[object]])
        $script:sync['InvokeRunspacePool_Results'].GetType() | Should -Be ([System.Collections.Concurrent.ConcurrentDictionary[int, object]])
        $script:sync['InvokeRunspacePool_Errors'].GetType() | Should -Be ([System.Collections.Concurrent.ConcurrentBag[object]])
        $script:sync['InvokeRunspacePool_Progress'].GetType() | Should -Be ([System.Collections.Concurrent.ConcurrentQueue[int]])
        $script:sync['InvokeRunspacePool_WorkerStatus'].GetType() | Should -Be ([System.Collections.Concurrent.ConcurrentDictionary[int, string]])
    }

    It 'publishes every input, result, step and chunk status' {
        $script:sync['InvokeRunspacePool_Input'].Count | Should -Be 6
        $script:sync['InvokeRunspacePool_Input'][0].Excerpt | Should -Be '1'
        $script:sync['InvokeRunspacePool_Results'].Count | Should -Be 6
        $script:sync['InvokeRunspacePool_Progress'].Count | Should -Be 6
        @($script:sync['InvokeRunspacePool_WorkerStatus'].Values | Select-Object -Unique) | Should -Be @('Complete')
        @($script:sync['InvokeRunspacePool_Steps'] | Where-Object Step -eq 'ChunkEnd').Count | Should -Be 2
    }

    It 'keeps the last run after it ends and resets only on the next run' {
        $queue = $script:sync['LogQueue']
        $null = Invoke-RunspacePool -InputObject (1..2) -WorkerName Measure-TestItem -BatchSize 2
        $script:sync['InvokeRunspacePool_Results'].Count | Should -Be 2
        $script:sync['InvokeRunspacePool_Input'].Count | Should -Be 2
        $script:sync['InvokeRunspacePool_Progress'].Count | Should -Be 2
        $script:sync['InvokeRunspacePool_WorkerStatus'].Count | Should -Be 1
        @($script:sync['InvokeRunspacePool_Steps'] | Where-Object Step -eq 'ChunkEnd').Count | Should -Be 1
        [object]::ReferenceEquals($queue, $script:sync['LogQueue']) | Should -BeTrue
    }

    It 'leaves keys owned by other functions untouched' {
        $script:sync['Other_Key'] = 'kept'
        $null = Invoke-RunspacePool -InputObject 1 -WorkerName Measure-TestItem
        $script:sync['Other_Key'] | Should -Be 'kept'
        $script:sync.Remove('Other_Key')
    }

    It 'uses a caller supplied SyncHash and wraps an unsynchronized one' {
        $own = @{}
        $out = @(Invoke-RunspacePool -InputObject (1..4) -WorkerName Measure-TestItem -SyncHash $own)
        $out.Count | Should -Be 4
        $own['InvokeRunspacePool_Results'].Count | Should -Be 4
        $own['LogQueue'].GetType() | Should -Be ([System.Collections.Concurrent.ConcurrentQueue[object]])
    }
}

Describe 'log relay' {
    It 'relays worker log records through Write-Log and normalizes an unknown severity' {
        Register-RunspaceFunction -Name Write-TestLines -ScriptBlock {
            param($Item, $SyncHash)
            $SyncHash['LogQueue'].Enqueue(@{ Severity = 'Warning'; Message = "worker warning $Item" })
            $SyncHash['LogQueue'].Enqueue(@{ Severity = 'Bogus'; Message = "worker odd $Item" })
        } | Out-Null
        $null = Invoke-RunspacePool -InputObject 1 -WorkerName Write-TestLines
        $warning = $global:RunspacePoolTestLog | Where-Object Message -eq 'worker warning 1'
        $odd = $global:RunspacePoolTestLog | Where-Object Message -eq 'worker odd 1'
        $warning.Severity | Should -Be 'Warning'
        $odd.Severity | Should -Be 'Info'
    }
}

Describe 'failure capture' {
    BeforeEach {
        $global:RunspacePoolTestLog.Clear()
    }

    BeforeAll {
        Register-RunspaceFunction -Name Test-FailingItem -ScriptBlock {
            param($Item, $SyncHash)
            if ($Item -eq 3) { throw 'item three failed' }
            $Item
        } | Out-Null
        Register-RunspaceFunction -Name Test-StreamError -ScriptBlock {
            param($Item, $SyncHash)
            Write-Error "stream failure $Item"
            $Item
        } | Out-Null
    }

    It 'retains a worker failure and still returns the other items' {
        $out = @(Invoke-RunspacePool -InputObject (1..5) -WorkerName Test-FailingItem -BatchSize 5)
        $out | Should -Be @(1, 2, 4, 5)
        $errors = @($script:sync['InvokeRunspacePool_Errors'])
        $errors.Count | Should -Be 1
        $errors[0].ItemIndex | Should -Be 2
        $errors[0].Operation | Should -Be 'Worker:Test-FailingItem'
        $errors[0].ExceptionType | Should -Not -BeNullOrEmpty
        $errors[0].Message | Should -Be 'item three failed'
        $script:sync['InvokeRunspacePool_WorkerStatus'][0] | Should -Be 'Failed'
    }

    It 'reports each failure once through Write-Log and ends with a Warning' {
        $null = Invoke-RunspacePool -InputObject (1..5) -WorkerName Test-FailingItem
        @($global:RunspacePoolTestLog | Where-Object { $_.Severity -eq 'Error' -and $_.Message -match 'item three failed' }).Count | Should -Be 1
        $global:RunspacePoolTestLog[-1].Severity | Should -Be 'Warning'
    }

    It 'drains Streams.Error into InvokeRunspacePool_Errors' {
        $null = Invoke-RunspacePool -InputObject (1..2) -WorkerName Test-StreamError -BatchSize 2
        $stream = @($script:sync['InvokeRunspacePool_Errors'] | Where-Object Operation -eq 'WorkerStream')
        $stream.Count | Should -Be 2
        $stream[0].Message | Should -Match 'stream failure'
        $script:sync['InvokeRunspacePool_WorkerStatus'][0] | Should -Be 'Failed'
        $global:RunspacePoolTestLog[-1].Severity | Should -Be 'Warning'
    }

    It 'records an unregistered worker without throwing or emitting' {
        $out = @(Invoke-RunspacePool -InputObject 1 -WorkerName Not-Registered)
        $out.Count | Should -Be 0
        @($script:sync['InvokeRunspacePool_Errors'])[0].Operation | Should -Be 'ResolveWorker'
    }

    It 'records a missing Write-Log and emits nothing' {
        $saved = (Get-Command Write-Log -CommandType Function).ScriptBlock
        Remove-Item Function:\Write-Log
        try {
            $out = @(Invoke-RunspacePool -InputObject 1 -WorkerName Measure-TestItem)
        }
        finally {
            Set-Item -Path Function:\global:Write-Log -Value $saved
        }
        $out.Count | Should -Be 0
        @($script:sync['InvokeRunspacePool_Errors'])[0].Operation | Should -Be 'Prerequisite'
    }
}
