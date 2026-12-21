#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}

Describe 'Dowser pool workers' {
    BeforeAll {
        $modulePath = Split-Path $PSScriptRoot -Parent
        Remove-Module Dowser -Force -ErrorAction SilentlyContinue
        Import-Module (Join-Path $modulePath 'Dowser.psd1') -Force -ErrorAction Stop

        $script:root = Join-Path ([System.IO.Path]::GetTempPath()) "DowserPoolWorkers_$([System.IO.Path]::GetRandomFileName())"
        $script:sub = Join-Path $script:root 'sub'
        $script:skip = Join-Path $script:root 'skipme'
        foreach ($folder in @($script:root, $script:sub, $script:skip)) {
            $null = New-Item -ItemType Directory -Path $folder -Force
        }
        'one' | Out-File (Join-Path $script:root 'top.vbs')
        'two' | Out-File (Join-Path $script:sub 'inner.vbs')
        'txt' | Out-File (Join-Path $script:sub 'note.txt')
        'three' | Out-File (Join-Path $script:skip 'hidden.vbs')

        $script:searchFile = Join-Path $script:root 'search.txt'
        [System.IO.File]::WriteAllText($script:searchFile, "alpha line`nneedle one`nBETA needle two`n")
    }

    AfterAll {
        if ($script:root -and (Test-Path -LiteralPath $script:root)) {
            Remove-Item -LiteralPath $script:root -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    Context 'Register-DowserPoolWorker' {
        It 'registers every worker the pool callers name' {
            $outcome = InModuleScope Dowser { Register-DowserPoolWorker }
            $outcome.Success | Should -BeTrue
            $outcome.Registered.Count | Should -Be 4
            $outcome.Reason | Should -BeNullOrEmpty
        }

        It 'reports the failing worker when registration is refused' {
            $outcome = InModuleScope Dowser {
                Mock Register-RunspaceFunction { [pscustomobject]@{ Name = $Name; Status = 'Refused'; PoolRebuildPending = $false } }
                Register-DowserPoolWorker
            }
            $outcome.Success | Should -BeFalse
            $outcome.Reason | Should -Be 'RegisterFailed:Find-DowserFileWorker'
        }
    }

    Context 'Find-DowserFileWorker' {
        It 'walks the target below the search root and returns matching paths' {
            $found = @(InModuleScope Dowser -Parameters @{ Target = $script:sub } {
                    param($Target)
                    Find-DowserFileWorker -Item $Target -SyncHash $script:SyncHash -Pattern @('*.vbs') -Recurse $true -RootPath 'elsewhere'
                })
            $found.Count | Should -Be 1
            $found[0] | Should -Match 'inner\.vbs$'
        }

        It 'walks the search root without recursing' {
            $found = @(InModuleScope Dowser -Parameters @{ Target = $script:root } {
                    param($Target)
                    Find-DowserFileWorker -Item $Target -SyncHash $script:SyncHash -Pattern @('*.vbs') -Recurse $true -RootPath $Target
                })
            $found.Count | Should -Be 1
            $found[0] | Should -Match 'top\.vbs$'
        }

        It 'never enters an excluded folder' {
            $found = @(InModuleScope Dowser -Parameters @{ Target = $script:root } {
                    param($Target)
                    Find-DowserFileWorker -Item $Target -SyncHash $script:SyncHash -Pattern @('*.vbs') -Recurse $true -RootPath 'elsewhere' -ExcludePattern @('*skipme*')
                })
            $found.Count | Should -Be 2
            @($found | Where-Object { $_ -match 'hidden\.vbs$' }).Count | Should -Be 0
        }

        It 'sets the stop signal on the first match and returns nothing once it is set' {
            $signal = [hashtable]::Synchronized(@{ Stop = $false })
            $first = @(InModuleScope Dowser -Parameters @{ Target = $script:root; Signal = $signal } {
                    param($Target, $Signal)
                    Find-DowserFileWorker -Item $Target -SyncHash $script:SyncHash -Pattern @('*.vbs') -Recurse $true -RootPath 'elsewhere' -StopOnFirst $true -StopSignal $Signal
                })
            $first.Count | Should -Be 1
            $signal.Stop | Should -BeTrue
            $second = @(InModuleScope Dowser -Parameters @{ Target = $script:root; Signal = $signal } {
                    param($Target, $Signal)
                    Find-DowserFileWorker -Item $Target -SyncHash $script:SyncHash -Pattern @('*.vbs') -Recurse $true -RootPath 'elsewhere' -StopOnFirst $true -StopSignal $Signal
                })
            $second.Count | Should -Be 0
        }
    }

    Context 'Find-DowserStringGatherWorker' {
        It 'lists matching files in one folder and drops excluded extensions' {
            $found = @(InModuleScope Dowser -Parameters @{ Target = $script:sub } {
                    param($Target)
                    Find-DowserStringGatherWorker -Item $Target -SyncHash $script:SyncHash -Extensions @('*.*') -MaxFileSizeBytes 1MB -ExcludeExtensions @('txt')
                })
            $found.Count | Should -Be 1
            $found[0] | Should -Match 'inner\.vbs$'
        }

        It 'skips files over the size limit' {
            $found = @(InModuleScope Dowser -Parameters @{ Target = $script:sub } {
                    param($Target)
                    Find-DowserStringGatherWorker -Item $Target -SyncHash $script:SyncHash -Extensions @('*.*') -MaxFileSizeBytes 1
                })
            $found.Count | Should -Be 0
        }
    }

    Context 'Find-DowserStringSearchWorker' {
        It 'returns one row per matching line, first matching pattern wins' {
            $rows = @(InModuleScope Dowser -Parameters @{ Target = $script:searchFile } {
                    param($Target)
                    Find-DowserStringSearchWorker -Item $Target -SyncHash $script:SyncHash -Patterns @('needle', 'alpha')
                })
            $rows.Count | Should -Be 3
            $rows[0].LineNumber | Should -Be 1
            $rows[0].Pattern | Should -Be 'alpha'
            $rows[1].LineNumber | Should -Be 2
        }

        It 'honors case sensitivity and adds line content on request' {
            $rows = @(InModuleScope Dowser -Parameters @{ Target = $script:searchFile } {
                    param($Target)
                    Find-DowserStringSearchWorker -Item $Target -SyncHash $script:SyncHash -Patterns @('BETA') -CaseSensitive $true -IncludeLineContent $true
                })
            $rows.Count | Should -Be 1
            $rows[0].Line | Should -Be 'BETA needle two'
        }

        It 'matches regular expressions per line' {
            $rows = @(InModuleScope Dowser -Parameters @{ Target = $script:searchFile } {
                    param($Target)
                    Find-DowserStringSearchWorker -Item $Target -SyncHash $script:SyncHash -Patterns @('needle \w+') -UseRegex $true
                })
            $rows.Count | Should -Be 2
        }

        It 'returns a READ-ERROR row for a file that cannot be read' {
            $missing = Join-Path $script:root 'missing.txt'
            $rows = @(InModuleScope Dowser -Parameters @{ Target = $missing } {
                    param($Target)
                    Find-DowserStringSearchWorker -Item $Target -SyncHash $script:SyncHash -Patterns @('needle')
                })
            $rows.Count | Should -Be 1
            $rows[0].Pattern | Should -Be '[READ-ERROR]'
            $rows[0].Error | Should -Not -BeNullOrEmpty
        }
    }

    Context 'Invoke-DowserTransferPool' {
        It 'reports PoolStarted false when the shared pool cannot run' {
            $items = @([pscustomobject]@{ SourcePath = $script:searchFile; DestinationPath = (Join-Path $script:root 'copy.txt') })
            $outcome = InModuleScope Dowser -Parameters @{ Items = $items } {
                param($Items)
                Mock Invoke-RunspacePool { throw 'pool unavailable' }
                Invoke-DowserTransferPool -TransferItem $Items
            }
            $outcome.PoolStarted | Should -BeFalse
            @($outcome.Results).Count | Should -Be 0
        }

        It 'copies and verifies items through the shared pool' {
            $destination = Join-Path $script:root 'pooled.txt'
            $items = @([pscustomobject]@{ SourcePath = $script:searchFile; DestinationPath = $destination })
            $outcome = InModuleScope Dowser -Parameters @{ Items = $items } {
                param($Items)
                Invoke-DowserTransferPool -TransferItem $Items -ThreadCount 2
            }
            $outcome.PoolStarted | Should -BeTrue
            @($outcome.Results).Count | Should -Be 1
            $outcome.Results[0].Success | Should -BeTrue
            (Get-FileHash -LiteralPath $destination).Hash | Should -Be (Get-FileHash -LiteralPath $script:searchFile).Hash
        }
    }
}
