#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}

# probe symlink support up front so -Skip can see it at discovery time
# $global: because a $script: variable set at file scope is invisible inside BeforeAll
# the probe makes a throwaway symlink and deletes it; where that's not allowed (windows
# without developer mode or elevation) the symlink test skips instead of pretending
$global:DowserTransferCanSymlink = $false
$_dtProbeTarget = Join-Path ([System.IO.Path]::GetTempPath()) 'DowserTransferProbeTarget'
$_dtProbeLink = Join-Path ([System.IO.Path]::GetTempPath()) 'DowserTransferProbeLink'
try {
    $null = New-Item -ItemType Directory -Path $_dtProbeTarget -Force -ErrorAction Stop
    $null = New-Item -ItemType SymbolicLink -Path $_dtProbeLink -Target $_dtProbeTarget -ErrorAction Stop
    $global:DowserTransferCanSymlink = (Test-Path -LiteralPath $_dtProbeLink)
}
catch {
    $global:DowserTransferCanSymlink = $false
}
finally {
    Remove-Item $_dtProbeLink -Force -ErrorAction SilentlyContinue
    Remove-Item $_dtProbeTarget -Force -Recurse -ErrorAction SilentlyContinue
}

Describe 'Start-DowserTransfer' {
    BeforeAll {
        $modulePath = Split-Path $PSScriptRoot -Parent
        Remove-Module Dowser -Force -ErrorAction SilentlyContinue
        Import-Module (Join-Path $modulePath 'Dowser.psd1') -Force -ErrorAction Stop

        $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "DowserTransfer_$([System.IO.Path]::GetRandomFileName())"
        $script:sourceDir = Join-Path $script:tempRoot 'Source'
        $null = New-Item -ItemType Directory -Path $script:sourceDir -Force
        $utf8 = [System.Text.UTF8Encoding]::new($false)
        [System.IO.File]::WriteAllText((Join-Path $script:sourceDir 'alpha.txt'), 'Alpha content for Dowser transfer testing', $utf8)
        [System.IO.File]::WriteAllText((Join-Path $script:sourceDir 'beta.txt'), 'Beta content differs from alpha entirely', $utf8)
    }

    AfterAll {
        if ($script:tempRoot -and (Test-Path -LiteralPath $script:tempRoot)) {
            Remove-Item -LiteralPath $script:tempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
        Remove-Variable DowserTransferCanSymlink -Scope Global -ErrorAction SilentlyContinue
    }

    It 'is exported from the module' {
        Get-Command Start-DowserTransfer -Module Dowser | Should -Not -BeNullOrEmpty
    }

    It 'performs a dry run that touches nothing on disk' {
        $destDir = Join-Path $script:tempRoot 'DryRunDest'
        $result = Start-DowserTransfer -Source $script:sourceDir -Destination $destDir -WhatIf

        $result.DryRun | Should -BeTrue
        $result.Success | Should -BeTrue
        $result.FileCount | Should -Be 2
        $result.ManifestPath | Should -BeNullOrEmpty
        Test-Path -LiteralPath $destDir | Should -BeFalse
    }

    It 'copies and verifies matching files, writing a manifest with correct hash data' {
        $destDir = Join-Path $script:tempRoot 'RealDest'
        $result = Start-DowserTransfer -Source $script:sourceDir -Destination $destDir

        $result.Success | Should -BeTrue
        $result.FailureCount | Should -Be 0
        $result.FileCount | Should -Be 2
        Test-Path -LiteralPath $result.ManifestPath | Should -BeTrue

        $manifest = Get-Content -LiteralPath $result.ManifestPath -Raw | ConvertFrom-Json
        $manifest.Items.Count | Should -Be 2

        foreach ($item in $manifest.Items) {
            $item.Success | Should -BeTrue
            Test-Path -LiteralPath $item.DestinationPath | Should -BeTrue
            (Get-FileHash -LiteralPath $item.SourcePath -Algorithm SHA256).Hash | Should -Be $item.SourceHash
            (Get-FileHash -LiteralPath $item.DestinationPath -Algorithm SHA256).Hash | Should -Be $item.DestHash
            $item.SourceHash | Should -Be $item.DestHash
        }

        [System.IO.File]::ReadAllText((Join-Path $destDir 'Source/alpha.txt')) | Should -Be 'Alpha content for Dowser transfer testing'
        [System.IO.File]::ReadAllText((Join-Path $destDir 'Source/beta.txt')) | Should -Be 'Beta content differs from alpha entirely'
    }

    It 'treats an induced destination-write race as a hard failure that is never marked verified' {
        # no mocking: a background runspace holds the destination open and keeps overwriting it
        # for the whole transfer. windows denies the copy, linux copies and gets a hash
        # mismatch, and neither may ever be marked verified
        $raceRoot = Join-Path $script:tempRoot 'Race'
        $raceSourceDir = Join-Path $raceRoot 'Source'
        $null = New-Item -ItemType Directory -Path $raceSourceDir -Force
        $raceSourceFile = Join-Path $raceSourceDir 'race.bin'
        $originalBytes = New-Object byte[] (2097152)
        (New-Object Random).NextBytes($originalBytes)
        [System.IO.File]::WriteAllBytes($raceSourceFile, $originalBytes)
        $originalHash = (Get-FileHash -LiteralPath $raceSourceFile -Algorithm SHA256).Hash

        $corruptBytes = New-Object byte[] (2097152)
        (New-Object Random).NextBytes($corruptBytes)

        $destDir = Join-Path $raceRoot 'Dest'
        $destFile = Join-Path $destDir 'Source/race.bin'

        $null = New-Item -ItemType Directory -Path (Split-Path $destFile -Parent) -Force
        $stopFlag = [ref]$false
        $corrupter = [powershell]::Create()
        $null = $corrupter.AddScript({
            param($TargetPath, $CorruptBytes, $StopFlag)
            $target = [System.IO.File]::Open($TargetPath, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::Write, [System.IO.FileShare]::ReadWrite)
            try {
                while (-not $StopFlag.Value) {
                    $target.Position = 0
                    $target.Write($CorruptBytes, 0, $CorruptBytes.Length)
                    $target.Flush()
                }
            }
            finally {
                $target.Dispose()
            }
        }).AddArgument($destFile).AddArgument($corruptBytes).AddArgument($stopFlag)
        $handle = $corrupter.BeginInvoke()

        # the shared pool is already warm, so the transfer must not start before the corrupter is writing
        $corrupterDeadline = [datetime]::UtcNow.AddSeconds(10)
        while (-not (Test-Path -LiteralPath $destFile) -and [datetime]::UtcNow -lt $corrupterDeadline) {
            Start-Sleep -Milliseconds 5
        }
        Test-Path -LiteralPath $destFile | Should -BeTrue

        try {
            $result = Start-DowserTransfer -Source $raceSourceDir -Destination $destDir -ThreadCount 1
        }
        finally {
            $stopFlag.Value = $true
            try { $corrupter.EndInvoke($handle) | Out-Null } catch { }
            $corrupter.Dispose()
        }

        $result.Success | Should -BeFalse
        $result.FailureCount | Should -Be 1

        $manifest = Get-Content -LiteralPath $result.ManifestPath -Raw | ConvertFrom-Json
        $manifest.Items.Count | Should -Be 1
        $manifest.Items[0].Success | Should -BeFalse
        $manifest.Items[0].Error | Should -Not -BeNullOrEmpty

        (Get-FileHash -LiteralPath $raceSourceFile -Algorithm SHA256).Hash | Should -Be $originalHash
    }

    It 'fails loudly on insufficient destination free space before touching the destination' {
        # this covers the generic not-enough-room failure only. the non-windows mount
        # matching (DriveInfo.GetDrives() prefix match against the filesystem behind
        # -Destination, instead of GetPathRoot's "/") would need a second real mount point
        # next to the temp dir, and this sandbox hasn't got one
        $spaceRoot = Join-Path $script:tempRoot 'Space'
        $spaceSourceDir = Join-Path $spaceRoot 'Source'
        $null = New-Item -ItemType Directory -Path $spaceSourceDir -Force
        $hugeFile = Join-Path $spaceSourceDir 'huge.bin'
        [System.IO.File]::Create($hugeFile).Dispose()
        if ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) {
            # ntfs reserves the full length unless the file is marked sparse first
            $null = & fsutil.exe sparse setflag $hugeFile
            $LASTEXITCODE | Should -Be 0
        }
        $stream = [System.IO.File]::Open($hugeFile, [System.IO.FileMode]::Open)
        try {
            $stream.SetLength(10TB)
        }
        finally {
            $stream.Dispose()
        }

        $destDir = Join-Path $spaceRoot 'Dest'
        $result = Start-DowserTransfer -Source $spaceSourceDir -Destination $destDir

        $result.Success | Should -BeFalse
        $result.ManifestPath | Should -BeNullOrEmpty
        Test-Path -LiteralPath $destDir | Should -BeFalse
    }

    It 'returns Success=$false when the transfer pool fails to start, instead of a false-positive empty success' {
        $destDir = Join-Path $script:tempRoot 'PoolFailDest'
        InModuleScope Dowser -Parameters @{ SourceDir = $script:sourceDir; DestDir = $destDir } {
            Mock Invoke-DowserTransferPool { [pscustomobject]@{ PoolStarted = $false; Results = @() } }

            $result = Start-DowserTransfer -Source $SourceDir -Destination $DestDir

            $result.Success | Should -BeFalse
            $result.FileCount | Should -Be 2
            $result.ManifestPath | Should -BeNullOrEmpty
        }
    }

    It 'never deletes source files after a successful real run' {
        $destDir = Join-Path $script:tempRoot 'NeverDeleteDest'
        $null = Start-DowserTransfer -Source $script:sourceDir -Destination $destDir

        Test-Path -LiteralPath (Join-Path $script:sourceDir 'alpha.txt') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:sourceDir 'beta.txt') | Should -BeTrue
    }

    It 'accepts a single bare file as -Source, exercising the non-container code path' {
        $bareFile = Join-Path $script:tempRoot 'BareFile.txt'
        [System.IO.File]::WriteAllText($bareFile, 'standalone file content', [System.Text.UTF8Encoding]::new($false))
        $destDir = Join-Path $script:tempRoot 'BareFileDest'

        $result = Start-DowserTransfer -Source $bareFile -Destination $destDir

        $result.Success | Should -BeTrue
        $result.FileCount | Should -Be 1
        $copiedPath = Join-Path $destDir 'BareFile.txt'
        Test-Path -LiteralPath $copiedPath | Should -BeTrue
        [System.IO.File]::ReadAllText($copiedPath) | Should -Be 'standalone file content'
    }

    It 'accepts multiple items piped into -Source, matching the piped .EXAMPLE usage' {
        $pipeDir = Join-Path $script:tempRoot 'PipeSource'
        $null = New-Item -ItemType Directory -Path $pipeDir -Force
        [System.IO.File]::WriteAllText((Join-Path $pipeDir 'one.txt'), 'pipe one', [System.Text.UTF8Encoding]::new($false))
        [System.IO.File]::WriteAllText((Join-Path $pipeDir 'two.txt'), 'pipe two', [System.Text.UTF8Encoding]::new($false))
        $destDir = Join-Path $script:tempRoot 'PipeDest'

        $result = Get-ChildItem -LiteralPath $pipeDir -File | Start-DowserTransfer -Destination $destDir

        $result.Success | Should -BeTrue
        $result.FileCount | Should -Be 2
        [System.IO.File]::ReadAllText((Join-Path $destDir 'one.txt')) | Should -Be 'pipe one'
        [System.IO.File]::ReadAllText((Join-Path $destDir 'two.txt')) | Should -Be 'pipe two'
    }

    It 'fails loudly pre-flight and copies nothing when two sources collide on the same destination path' {
        $collideDirA = Join-Path $script:tempRoot 'CollideA/Shared'
        $collideDirB = Join-Path $script:tempRoot 'CollideB/Shared'
        $null = New-Item -ItemType Directory -Path $collideDirA -Force
        $null = New-Item -ItemType Directory -Path $collideDirB -Force
        [System.IO.File]::WriteAllText((Join-Path $collideDirA 'same.txt'), 'from A', [System.Text.UTF8Encoding]::new($false))
        [System.IO.File]::WriteAllText((Join-Path $collideDirB 'same.txt'), 'from B', [System.Text.UTF8Encoding]::new($false))
        $destDir = Join-Path $script:tempRoot 'CollideDest'

        $result = Start-DowserTransfer -Source $collideDirA, $collideDirB -Destination $destDir

        $result.Success | Should -BeFalse
        $result.ManifestPath | Should -BeNullOrEmpty
        $result.BytesCopied | Should -Be 0
        Test-Path -LiteralPath $destDir | Should -BeFalse
    }

    It 'skips a symlink inside a source directory during recursive enumeration instead of following it' -Skip:(-not $global:DowserTransferCanSymlink) {
        $symlinkRoot = Join-Path $script:tempRoot 'SymlinkSource'
        $symlinkTarget = Join-Path $script:tempRoot 'SymlinkTarget'
        $null = New-Item -ItemType Directory -Path $symlinkRoot -Force
        $null = New-Item -ItemType Directory -Path $symlinkTarget -Force
        [System.IO.File]::WriteAllText((Join-Path $symlinkTarget 'linked.txt'), 'should never be copied', [System.Text.UTF8Encoding]::new($false))
        [System.IO.File]::WriteAllText((Join-Path $symlinkRoot 'real.txt'), 'should be copied', [System.Text.UTF8Encoding]::new($false))
        $null = New-Item -ItemType SymbolicLink -Path (Join-Path $symlinkRoot 'the-link') -Target $symlinkTarget -ErrorAction Stop

        $destDir = Join-Path $script:tempRoot 'SymlinkDest'
        $result = Start-DowserTransfer -Source $symlinkRoot -Destination $destDir

        $result.Success | Should -BeTrue
        $result.FileCount | Should -Be 1
        Test-Path -LiteralPath (Join-Path $destDir 'SymlinkSource/real.txt') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $destDir 'SymlinkSource/the-link') | Should -BeFalse
    }
}

BeforeDiscovery {
    # chmod 000 denies a normal user on linux and macos, root reads through it
    $transferCanDenyRead = ($IsWindows -eq $false) -and ((& id -u) -ne '0')
}

Describe 'Start-DowserTransfer with a source folder it cannot list' -Skip:(-not $transferCanDenyRead) {
    BeforeAll {
        $modulePath = Split-Path $PSScriptRoot -Parent
        Remove-Module Dowser -Force -ErrorAction SilentlyContinue
        Import-Module (Join-Path $modulePath 'Dowser.psd1') -Force -ErrorAction Stop

        $script:partialSource = Join-Path $TestDrive 'PartialSource'
        $null = New-Item -ItemType Directory -Path $script:partialSource -Force
        Set-Content -LiteralPath (Join-Path $script:partialSource 'readable.txt') -Value 'copied'
        $script:lockedSub = Join-Path $script:partialSource 'locked'
        $null = New-Item -ItemType Directory -Path $script:lockedSub -Force
        Set-Content -LiteralPath (Join-Path $script:lockedSub 'hidden.txt') -Value 'never listed'
        & chmod 000 $script:lockedSub
        $script:partialResult = Start-DowserTransfer -Source $script:partialSource -Destination (Join-Path $TestDrive 'PartialDest')
    }

    AfterAll {
        & chmod 755 $script:lockedSub
    }

    It 'does not report success when part of the source was never read' {
        $script:partialResult.Success | Should -BeFalse
    }

    It 'counts the unlisted folder as a failure' {
        $script:partialResult.FailureCount | Should -BeGreaterThan 0
    }
}
