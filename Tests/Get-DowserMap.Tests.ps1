#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}

# probe symlink support up front so -Skip can see it at discovery time
# $global: because a $script: variable set at file scope is invisible inside BeforeAll
# the probe makes a throwaway symlink and deletes it straight away
$global:DowserTestCanSymlink = $false
$_pt = Join-Path ([System.IO.Path]::GetTempPath()) 'DowserProbeT'
$_pl = Join-Path ([System.IO.Path]::GetTempPath()) 'DowserProbeL'
try {
    $null = New-Item -ItemType Directory -Path $_pt -Force -ErrorAction Stop
    $null = New-Item -ItemType SymbolicLink -Path $_pl -Target $_pt -ErrorAction Stop
    $global:DowserTestCanSymlink = (Test-Path -LiteralPath $_pl)
}
catch {
    $global:DowserTestCanSymlink = $false 
}
finally {
    Remove-Item $_pl -Force -ErrorAction SilentlyContinue
    Remove-Item $_pt -Force -Recurse -ErrorAction SilentlyContinue
}

Describe 'Get-DowserMap symlink rendering' {
    BeforeAll {
        $modulePath = Split-Path $PSScriptRoot -Parent
        Remove-Module Dowser -Force -ErrorAction SilentlyContinue
        Import-Module (Join-Path $modulePath 'Dowser.psd1') -Force -ErrorAction Stop

        # target sits outside the mapped root, so following the link is the only way inner.txt can show up
        $tmpTarget = Join-Path ([System.IO.Path]::GetTempPath()) 'DowserSymTarget'
        $tmpRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'DowserSymRoot'
        $null = New-Item -ItemType Directory -Path $tmpTarget -Force
        $null = New-Item -ItemType Directory -Path $tmpRoot -Force

        # plant a file inside the target so traversal is detectable
        [System.IO.File]::WriteAllText((Join-Path $tmpTarget 'inner.txt'), 'y')

        # symlink inside mapped root pointing to target outside mapped root
        if ($global:DowserTestCanSymlink) {
            $null = New-Item -ItemType SymbolicLink -Path (Join-Path $tmpRoot 'the-link') -Target $tmpTarget -ErrorAction SilentlyContinue
        }

        # sibling so the-link isn't the last child (it sorts before z-*)
        [System.IO.File]::WriteAllText((Join-Path $tmpRoot 'z-sibling.txt'), 'x')

        $script:tmpRoot = $tmpRoot
        $script:tmpTarget = $tmpTarget
    }

    AfterAll {
        foreach ($p in @($script:tmpRoot, $script:tmpTarget)) {
            if ($p -and (Test-Path -LiteralPath $p)) {
                Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
        Remove-Variable DowserTestCanSymlink -Scope Global -ErrorAction SilentlyContinue
    }

    Context 'Default (no -FollowReparse)' {
        BeforeAll {
            if ($global:DowserTestCanSymlink) {
                $script:out = Get-DowserMap -Path $script:tmpRoot -ShowFullPathTree:$false -NoDefaultExcludes
            }
        }

        It 'Emits arrow line containing link name' -Skip:(-not $global:DowserTestCanSymlink) {
            $script:out | Where-Object { $_ -match [char]0x2192 -and $_ -match 'the-link' } | Should -Not -BeNullOrEmpty
        }

        It 'Emits target line with resolved path' -Skip:(-not $global:DowserTestCanSymlink) {
            $targetLine = $script:out | Where-Object { $_ -match [char]0x21B3 }
            $targetLine | Should -Not -BeNullOrEmpty
            $targetLine | Should -Match ([regex]::Escape((Split-Path $script:tmpTarget -Leaf)))
        }

        It 'Does not descend into the link (inner.txt must not appear)' -Skip:(-not $global:DowserTestCanSymlink) {
            $script:out | Where-Object { $_ -match 'inner\.txt' } | Should -BeNullOrEmpty
        }

        It 'Target line carries continuation bar for non-last-child symlink' -Skip:(-not $global:DowserTestCanSymlink) {
            # the-link sorts before z-sibling.txt, so it isn't the last child
            $script:out | Where-Object { $_ -match [char]0x21B3 } | Should -Match ([char]0x2502)
        }
    }

    Context '-FollowReparse still descends' {
        It 'Finds inner.txt when -FollowReparse is set' -Skip:(-not $global:DowserTestCanSymlink) {
            $out = Get-DowserMap -Path $script:tmpRoot -ShowFullPathTree:$false -NoDefaultExcludes -MaxDepth 5 -FollowReparse
            $out | Where-Object { $_ -match 'inner\.txt' } | Should -Not -BeNullOrEmpty
        }
    }

    Context 'ShowFullPathTree default mode, no -FollowReparse' {
        BeforeAll {
            if ($global:DowserTestCanSymlink) {
                # ShowFullPathTree:$true is the function default; exercises the trunk render path
                $script:sftOut = Get-DowserMap -Path $script:tmpRoot -ShowFullPathTree:$true -NoDefaultExcludes
            }
        }

        It 'Emits arrow line containing link name (ShowFullPathTree path)' -Skip:(-not $global:DowserTestCanSymlink) {
            $script:sftOut | Where-Object { $_ -match [char]0x2192 -and $_ -match 'the-link' } | Should -Not -BeNullOrEmpty
        }

        It 'Emits target line with resolved path (ShowFullPathTree path)' -Skip:(-not $global:DowserTestCanSymlink) {
            $script:sftOut | Where-Object { $_ -match [char]0x21B3 } | Should -Not -BeNullOrEmpty
        }

        It 'Does not descend into link (ShowFullPathTree path)' -Skip:(-not $global:DowserTestCanSymlink) {
            $script:sftOut | Where-Object { $_ -match 'inner\.txt' } | Should -BeNullOrEmpty
        }

        It 'Descends into link when -FollowReparse set (ShowFullPathTree path)' -Skip:(-not $global:DowserTestCanSymlink) {
            $out = Get-DowserMap -Path $script:tmpRoot -ShowFullPathTree:$true -NoDefaultExcludes -MaxDepth 5 -FollowReparse
            $out | Where-Object { $_ -match 'inner\.txt' } | Should -Not -BeNullOrEmpty
        }
    }

    Context '-AsHtml emits HTML entities' {
        BeforeAll {
            if ($global:DowserTestCanSymlink) {
                $script:htmlOut = Get-DowserMap -Path $script:tmpRoot -ShowFullPathTree:$false -NoDefaultExcludes -AsHtml
            }
        }

        It 'Emits &#x2192; entity on link name line' -Skip:(-not $global:DowserTestCanSymlink) {
            $script:htmlOut | Where-Object { $_ -match '&#x2192;' -and $_ -match 'the-link' } | Should -Not -BeNullOrEmpty
        }

        It 'Emits &#x21B3; entity on target line' -Skip:(-not $global:DowserTestCanSymlink) {
            $script:htmlOut | Where-Object { $_ -match '&#x21B3;' } | Should -Not -BeNullOrEmpty
        }
    }
}

Describe 'Get-DowserMap summary auto-enable and size rollup' {
    BeforeAll {
        $modulePath = Split-Path $PSScriptRoot -Parent
        Remove-Module Dowser -Force -ErrorAction SilentlyContinue
        Import-Module (Join-Path $modulePath 'Dowser.psd1') -Force -ErrorAction Stop

        $tmpRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'DowserSummaryRoot'
        Remove-Item -LiteralPath $tmpRoot -Recurse -Force -ErrorAction SilentlyContinue
        $dirA = Join-Path $tmpRoot 'A'
        $dirANested = Join-Path $dirA 'Nested'
        $dirB = Join-Path $tmpRoot 'B'
        $null = New-Item -ItemType Directory -Path $dirA -Force
        $null = New-Item -ItemType Directory -Path $dirANested -Force
        $null = New-Item -ItemType Directory -Path $dirB -Force

        # known byte counts, and the shape matters: a loose file at the scan root, a
        # top-level folder with its own file plus a nested subfolder (so its cached size
        # includes the nested bytes), and a second plain top-level folder. that mix is
        # what exposes a total that skips loose root files and a Top-N that double-counts
        # nested folders
        [System.IO.File]::WriteAllBytes((Join-Path $tmpRoot 'rootloose.txt'), (New-Object byte[] 300))
        [System.IO.File]::WriteAllBytes((Join-Path $dirA 'a1.txt'), (New-Object byte[] 100))
        [System.IO.File]::WriteAllBytes((Join-Path $dirANested 'n1.txt'), (New-Object byte[] 400))
        [System.IO.File]::WriteAllBytes((Join-Path $dirB 'b1.txt'), (New-Object byte[] 50))

        $script:tmpRoot = $tmpRoot

        # report files go here and never inside $tmpRoot: a .md written into the scanned
        # tree turns into a new loose root file and skews the next test's totals
        $outDir = Join-Path ([System.IO.Path]::GetTempPath()) 'DowserSummaryOutputs'
        Remove-Item -LiteralPath $outDir -Recurse -Force -ErrorAction SilentlyContinue
        $null = New-Item -ItemType Directory -Path $outDir -Force
        $script:outDir = $outDir
    }

    AfterAll {
        if ($script:tmpRoot -and (Test-Path -LiteralPath $script:tmpRoot)) {
            Remove-Item -LiteralPath $script:tmpRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
        if ($script:outDir -and (Test-Path -LiteralPath $script:outDir)) {
            Remove-Item -LiteralPath $script:outDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    Context 'Auto-enable rules' {
        It 'Emits no summary when neither markdown output nor -EmitSummary is requested' {
            $out = Get-DowserMap -Path $script:tmpRoot -FoldersOnly -MaxDepth 1
            $out | Where-Object { $_ -eq 'Summary:' } | Should -BeNullOrEmpty
        }

        It 'Auto-enables the summary for -AsMarkdown even with no -OutputFile' {
            $out = Get-DowserMap -Path $script:tmpRoot -FoldersOnly -MaxDepth 1 -AsMarkdown
            $out | Where-Object { $_ -eq 'Summary:' } | Should -Not -BeNullOrEmpty
        }

        It 'Auto-enables the summary for an -OutputFile ending .md' {
            $mdPath = Join-Path $script:outDir 'auto.md'
            $null = Get-DowserMap -Path $script:tmpRoot -FoldersOnly -MaxDepth 1 -AsMarkdown -OutputFile $mdPath
            (Get-Content -LiteralPath $mdPath -Raw) | Should -Match '#### Summary'
        }

        It 'Explicit -EmitSummary:$false wins over markdown auto-enable' {
            $out = Get-DowserMap -Path $script:tmpRoot -FoldersOnly -MaxDepth 1 -AsMarkdown -EmitSummary:$false
            $out | Where-Object { $_ -eq 'Summary:' } | Should -BeNullOrEmpty
        }

        It 'Explicit -EmitSummary still works without markdown output' {
            $out = Get-DowserMap -Path $script:tmpRoot -FoldersOnly -MaxDepth 1 -EmitSummary
            $out | Where-Object { $_ -eq 'Summary:' } | Should -Not -BeNullOrEmpty
        }
    }

    Context 'Scan parameters and size rollup' {
        BeforeAll {
            $script:out = Get-DowserMap -Path $script:tmpRoot -FoldersOnly -Show Size -MaxDepth 1 -EmitSummary -NoDefaultExcludes
        }

        It 'Declares MaxDepth, DefaultExcludes, and FoldersOnly' {
            $script:out | Where-Object { $_ -match '^\s*Scan: MaxDepth=1, DefaultExcludes=False, FoldersOnly=True$' } | Should -Not -BeNullOrEmpty
        }

        It 'Reports total size including nested-folder bytes and the loose root file' {
            # A (100) + A/Nested (400) + B (50) + rootloose.txt (300) = 850
            $script:out | Where-Object { $_ -match '^\s*Total size: 850\.0B$' } | Should -Not -BeNullOrEmpty
        }

        It 'Ranks only top-level folders, never double-listing a nested folder inside its parent' {
            # A's cached size (500) includes A/Nested (400) plus its own a1.txt (100).
            # "Nested" is allowed as a bare tree line; what must not appear is a ranked
            # "A/Nested" row, which is the form only the largest-folders section produces
            $script:out | Where-Object { $_ -match '500\.0B\s+A$' } | Should -Not -BeNullOrEmpty
            $script:out | Where-Object { $_ -match '50\.0B\s+B$' } | Should -Not -BeNullOrEmpty
            $script:out | Where-Object { $_ -match 'A[\\/]Nested' } | Should -BeNullOrEmpty
        }

        It 'Omits the size rollup when -Show has no Size' {
            $noSizeOut = Get-DowserMap -Path $script:tmpRoot -FoldersOnly -MaxDepth 1 -EmitSummary
            $noSizeOut | Where-Object { $_ -match 'Total size:' } | Should -BeNullOrEmpty
        }
    }

    Context 'Default-excluded top-level folders are named, not silently dropped' {
        BeforeAll {
            # 'logs' is a built-in default-excluded folder name. it gets more bytes than the
            # folder that is counted, so a total that quietly left it out would be loudly
            # wrong instead of just slightly off
            $excludeRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'DowserSummaryExcludeRoot'
            Remove-Item -LiteralPath $excludeRoot -Recurse -Force -ErrorAction SilentlyContinue
            $logsDir = Join-Path $excludeRoot 'logs'
            $normalDir = Join-Path $excludeRoot 'NormalFolder'
            $null = New-Item -ItemType Directory -Path $logsDir -Force
            $null = New-Item -ItemType Directory -Path $normalDir -Force
            [System.IO.File]::WriteAllBytes((Join-Path $logsDir 'big.log'), (New-Object byte[] 9000))
            [System.IO.File]::WriteAllBytes((Join-Path $normalDir 'small.txt'), (New-Object byte[] 100))

            $script:excludeRoot = $excludeRoot
            $script:excludeOut = Get-DowserMap -Path $excludeRoot -FoldersOnly -Show Size -MaxDepth 1 -EmitSummary
        }

        AfterAll {
            if ($script:excludeRoot -and (Test-Path -LiteralPath $script:excludeRoot)) {
                Remove-Item -LiteralPath $script:excludeRoot -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'Total size reflects only the non-excluded folder, not the excluded one' {
            $script:excludeOut | Where-Object { $_ -match '^\s*Total size: 100\.0B$' } | Should -Not -BeNullOrEmpty
        }

        It 'Names the excluded top-level folder next to the total so the gap is not silent' {
            $script:excludeOut | Where-Object { $_ -match 'Total size excludes filtered top-level folders:.*logs' } | Should -Not -BeNullOrEmpty
        }

        It 'Also names it in -ShowFullPathTree:$false mode (the other twin filter branch)' {
            # the two render branches filter top-level folders separately, so a fix in one can miss the other
            $nonTrunkOut = Get-DowserMap -Path $script:excludeRoot -ShowFullPathTree:$false -FoldersOnly -Show Size -MaxDepth 1 -EmitSummary
            $nonTrunkOut | Where-Object { $_ -match '^\s*Total size: 100\.0B$' } | Should -Not -BeNullOrEmpty
            $nonTrunkOut | Where-Object { $_ -match 'Total size excludes filtered top-level folders:.*logs' } | Should -Not -BeNullOrEmpty
        }
    }

    Context 'Path-pattern-excluded top-level folders are also named' {
        BeforeAll {
            # a top-level folder excluded via -ExcludePathPatterns (not a default-excluded
            # name) used to drop out of the total silently: only Test-ExcludeFolder
            # rejections were tracked, Test-ExcludeByPath ones weren't
            $pathExcludeRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'DowserSummaryPathExcludeRoot'
            Remove-Item -LiteralPath $pathExcludeRoot -Recurse -Force -ErrorAction SilentlyContinue
            $normalDir2 = Join-Path $pathExcludeRoot 'NormalFolder2'
            $secretDir = Join-Path $pathExcludeRoot 'secretstuff'
            $null = New-Item -ItemType Directory -Path $normalDir2 -Force
            $null = New-Item -ItemType Directory -Path $secretDir -Force
            [System.IO.File]::WriteAllBytes((Join-Path $normalDir2 'n2.txt'), (New-Object byte[] 20))
            [System.IO.File]::WriteAllBytes((Join-Path $secretDir 's1.txt'), (New-Object byte[] 5000))

            $script:pathExcludeRoot = $pathExcludeRoot
            $script:pathExcludeOut = Get-DowserMap -Path $pathExcludeRoot -FoldersOnly -Show Size -MaxDepth 1 -EmitSummary -ExcludePathPatterns '*secretstuff*'
        }

        AfterAll {
            if ($script:pathExcludeRoot -and (Test-Path -LiteralPath $script:pathExcludeRoot)) {
                Remove-Item -LiteralPath $script:pathExcludeRoot -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'Total size reflects only the non-excluded folder, not the path-excluded one' {
            $script:pathExcludeOut | Where-Object { $_ -match '^\s*Total size: 20\.0B$' } | Should -Not -BeNullOrEmpty
        }

        It 'Names the -ExcludePathPatterns-excluded folder next to the total' {
            $script:pathExcludeOut | Where-Object { $_ -match 'Total size excludes filtered top-level folders:.*secretstuff' } | Should -Not -BeNullOrEmpty
        }

        It 'Also names it in -ShowFullPathTree:$false mode (the other twin filter branch)' {
            $nonTrunkOut = Get-DowserMap -Path $script:pathExcludeRoot -ShowFullPathTree:$false -FoldersOnly -Show Size -MaxDepth 1 -EmitSummary -ExcludePathPatterns '*secretstuff*'
            $nonTrunkOut | Where-Object { $_ -match '^\s*Total size: 20\.0B$' } | Should -Not -BeNullOrEmpty
            $nonTrunkOut | Where-Object { $_ -match 'Total size excludes filtered top-level folders:.*secretstuff' } | Should -Not -BeNullOrEmpty
        }
    }

    Context 'Excluded root-level files are named, not silently dropped (mirrors the folder case)' {
        BeforeAll {
            # a root-level file rejected by the size-total loop used to vanish without a
            # word, unlike an excluded top-level folder, which gets named via
            # ExcludedTopLevelNames. 'settings.local.json' is a built-in default-excluded
            # file name, given more bytes than the counted file so a total that silently
            # included or dropped it is obviously wrong. not '.env', even though it is on
            # the same list: dot-prefixed names are invisible to Get-ChildItem -File
            # without -Force on linux, so it would never reach the exclude rule under test
            $fileExcludeRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'DowserSummaryFileExcludeRoot'
            Remove-Item -LiteralPath $fileExcludeRoot -Recurse -Force -ErrorAction SilentlyContinue
            $null = New-Item -ItemType Directory -Path $fileExcludeRoot -Force
            [System.IO.File]::WriteAllBytes((Join-Path $fileExcludeRoot 'settings.local.json'), (New-Object byte[] 9000))
            [System.IO.File]::WriteAllBytes((Join-Path $fileExcludeRoot 'normal.txt'), (New-Object byte[] 100))

            $script:fileExcludeRoot = $fileExcludeRoot
            $script:fileExcludeOut = Get-DowserMap -Path $fileExcludeRoot -FoldersOnly -Show Size -MaxDepth 1 -EmitSummary
        }

        AfterAll {
            if ($script:fileExcludeRoot -and (Test-Path -LiteralPath $script:fileExcludeRoot)) {
                Remove-Item -LiteralPath $script:fileExcludeRoot -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'Total size reflects only the non-excluded file, not the default-excluded one' {
            $script:fileExcludeOut | Where-Object { $_ -match '^\s*Total size: 100\.0B$' } | Should -Not -BeNullOrEmpty
        }

        It 'Names the excluded root-level file next to the total, on its own line from the folder line' {
            $script:fileExcludeOut | Where-Object { $_ -match 'Total size excludes filtered top-level files:.*settings\.local\.json' } | Should -Not -BeNullOrEmpty
        }

        It 'A root-level file excluded by -ExcludePathPatterns is also named' {
            $pathRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'DowserSummaryFilePathExcludeRoot'
            Remove-Item -LiteralPath $pathRoot -Recurse -Force -ErrorAction SilentlyContinue
            $null = New-Item -ItemType Directory -Path $pathRoot -Force
            [System.IO.File]::WriteAllBytes((Join-Path $pathRoot 'secret.dat'), (New-Object byte[] 5000))
            [System.IO.File]::WriteAllBytes((Join-Path $pathRoot 'normal.txt'), (New-Object byte[] 20))
            try {
                $out = Get-DowserMap -Path $pathRoot -FoldersOnly -Show Size -MaxDepth 1 -EmitSummary -ExcludePathPatterns '*secret.dat*'
                $out | Where-Object { $_ -match '^\s*Total size: 20\.0B$' } | Should -Not -BeNullOrEmpty
                $out | Where-Object { $_ -match 'Total size excludes filtered top-level files:.*secret\.dat' } | Should -Not -BeNullOrEmpty
            }
            finally {
                Remove-Item -LiteralPath $pathRoot -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'An -IncludeExtensions allowlist mismatch on a root-level file is NOT named (Decision D-1 parity)' {
            # same boundary as the -IncludeFolders case: narrowing scope with an allowlist
            # is declared up front, so the summary doesn't flag it like an exclude rule
            $allowlistRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'DowserSummaryFileAllowlistRoot'
            Remove-Item -LiteralPath $allowlistRoot -Recurse -Force -ErrorAction SilentlyContinue
            $null = New-Item -ItemType Directory -Path $allowlistRoot -Force
            [System.IO.File]::WriteAllBytes((Join-Path $allowlistRoot 'keep.txt'), (New-Object byte[] 20))
            [System.IO.File]::WriteAllBytes((Join-Path $allowlistRoot 'ignore.log'), (New-Object byte[] 9000))
            try {
                $out = Get-DowserMap -Path $allowlistRoot -FoldersOnly -Show Size -MaxDepth 1 -EmitSummary -NoDefaultExcludes -IncludeExtensions '.txt'
                $out | Where-Object { $_ -match '^\s*Total size: 20\.0B$' } | Should -Not -BeNullOrEmpty
                $out | Where-Object { $_ -match 'Total size excludes filtered top-level files:' } | Should -BeNullOrEmpty
            }
            finally {
                Remove-Item -LiteralPath $allowlistRoot -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'Emits no new line when no root-level file is excluded (backward compatible default)' {
            $plainRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'DowserSummaryFilePlainRoot'
            Remove-Item -LiteralPath $plainRoot -Recurse -Force -ErrorAction SilentlyContinue
            $null = New-Item -ItemType Directory -Path $plainRoot -Force
            [System.IO.File]::WriteAllBytes((Join-Path $plainRoot 'ok.txt'), (New-Object byte[] 10))
            try {
                $out = Get-DowserMap -Path $plainRoot -FoldersOnly -Show Size -MaxDepth 1 -EmitSummary
                $out | Where-Object { $_ -match 'Total size excludes filtered top-level files:' } | Should -BeNullOrEmpty
            }
            finally {
                Remove-Item -LiteralPath $plainRoot -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }

    Context 'Single-surviving-line output is never fused into one string' {
        It 'Keeps the tree line and the summary as separate array elements when exactly one item survives' {
            # Where-Object unwraps a single surviving result to a bare string, so
            # "$filteredLines + $summaryLines" turned into string concatenation and fused the
            # tree line and every summary line into one string. only reachable with
            # -ShowFullPathTree:$false, which nothing else in this file exercises
            $singleRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'DowserSummarySingleRoot'
            Remove-Item -LiteralPath $singleRoot -Recurse -Force -ErrorAction SilentlyContinue
            $onlyDir = Join-Path $singleRoot 'OnlyFolder'
            $null = New-Item -ItemType Directory -Path $onlyDir -Force
            try {
                $out = Get-DowserMap -Path $singleRoot -ShowFullPathTree:$false -FoldersOnly -EmitSummary
                $out | Where-Object { $_ -eq 'Summary:' } | Should -Not -BeNullOrEmpty
                $out | Where-Object { $_ -match 'OnlyFolder' } | Should -Not -BeNullOrEmpty
            }
            finally {
                Remove-Item -LiteralPath $singleRoot -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }

    Context 'Decision D-1: -IncludeFolders allowlist mismatches are not named' {
        It 'Does not treat an -IncludeFolders allowlist as an exclusion worth naming' {
            # -IncludeFolders is an opt-in allowlist, so everything outside it is declared
            # absence, not a surprise the summary needs to flag the way a default-exclude or
            # -ExcludeFolders carve-out is
            $allowlistOut = Get-DowserMap -Path $script:tmpRoot -FoldersOnly -Show Size -MaxDepth 1 -EmitSummary -IncludeFolders 'A'
            $allowlistOut | Where-Object { $_ -match 'Total size excludes filtered top-level folders:' } | Should -BeNullOrEmpty
        }
    }

    Context 'Markdown summary placement' {
        It 'Places Summary before the fenced tree block and renders the size table' {
            $mdPath = Join-Path $script:outDir 'placement.md'
            $null = Get-DowserMap -Path $script:tmpRoot -FoldersOnly -Show Size -MaxDepth 1 -AsMarkdown -MarkdownFile $mdPath
            $content = Get-Content -LiteralPath $mdPath

            $summaryIndex = [array]::IndexOf($content, '#### Summary')
            $fenceIndex = [array]::IndexOf($content, '```text')
            $summaryIndex | Should -BeGreaterThan -1
            $fenceIndex | Should -BeGreaterThan $summaryIndex

            $raw = $content -join "`n"
            $raw | Should -Match '\| Size \| Folder \|'
            $raw | Should -Match '\| 500\.0B \| `A` \|'
            $raw | Should -Match '\| 50\.0B \| `B` \|'
        }
    }
}

Describe 'Get-DowserMap archive-mode summary, output-file, and markdown-file support' {
    BeforeAll {
        $modulePath = Split-Path $PSScriptRoot -Parent
        Remove-Module Dowser -Force -ErrorAction SilentlyContinue
        Import-Module (Join-Path $modulePath 'Dowser.psd1') -Force -ErrorAction Stop

        # the archive branch returns its tree lines directly, so it has its own output path
        # (Complete-DowserArchiveMapOutput); without it -EmitSummary, -OutputFile and
        # -MarkdownFile would be silent no-ops for .zip/.7z/.rar/.tar/.gz input.
        # Complete-DirectoryMapOutput is defined much further down the file and isn't
        # callable yet when the archive check runs, since PowerShell doesn't hoist functions
        $arcWork = Join-Path ([System.IO.Path]::GetTempPath()) 'DowserArchiveSummaryWork'
        Remove-Item -LiteralPath $arcWork -Recurse -Force -ErrorAction SilentlyContinue
        $srcDir = Join-Path $arcWork 'src'
        $folderA = Join-Path $srcDir 'folderA'
        $folderB = Join-Path $srcDir 'folderB'
        $null = New-Item -ItemType Directory -Path $folderA -Force
        $null = New-Item -ItemType Directory -Path $folderB -Force
        [System.IO.File]::WriteAllBytes((Join-Path $folderA 'big.bin'), (New-Object byte[] 500))
        [System.IO.File]::WriteAllBytes((Join-Path $folderB 'small.bin'), (New-Object byte[] 100))
        [System.IO.File]::WriteAllBytes((Join-Path $srcDir 'rootloose.bin'), (New-Object byte[] 50))

        $zipPath = Join-Path $arcWork 'archive.zip'
        Compress-Archive -Path (Join-Path $srcDir '*') -DestinationPath $zipPath

        $corruptZipPath = Join-Path $arcWork 'corrupt.zip'
        'not a real zip' | Out-File -LiteralPath $corruptZipPath -Encoding ascii

        $script:zipPath = $zipPath
        $script:corruptZipPath = $corruptZipPath
        $script:arcOutDir = Join-Path $arcWork 'outputs'
        $null = New-Item -ItemType Directory -Path $script:arcOutDir -Force
    }

    AfterAll {
        $arcWork = Split-Path $script:zipPath -Parent
        if ($arcWork -and (Test-Path -LiteralPath $arcWork)) {
            Remove-Item -LiteralPath $arcWork -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    Context '-EmitSummary against an archive is no longer a no-op' {
        It 'Emits a Summary block with correct Folders/Files counts' {
            $out = Get-DowserMap -Path $script:zipPath -EmitSummary
            $out | Where-Object { $_ -eq 'Summary:' } | Should -Not -BeNullOrEmpty
            $out | Where-Object { $_ -match '^\s*Folders: 2$' } | Should -Not -BeNullOrEmpty
            $out | Where-Object { $_ -match '^\s*Files: 3$' } | Should -Not -BeNullOrEmpty
        }

        It 'Reports total size and per-top-level-folder size with -Show Size' {
            $out = Get-DowserMap -Path $script:zipPath -EmitSummary -Show Size
            # folderA (500) + folderB (100) + rootloose.bin (50) = 650
            $out | Where-Object { $_ -match '^\s*Total size: 650\.0B$' } | Should -Not -BeNullOrEmpty
            $out | Where-Object { $_ -match '500\.0B\s+folderA$' } | Should -Not -BeNullOrEmpty
            $out | Where-Object { $_ -match '100\.0B\s+folderB$' } | Should -Not -BeNullOrEmpty
        }

        It 'Emits no summary when -EmitSummary is not requested (backward compatible default)' {
            $out = Get-DowserMap -Path $script:zipPath
            $out | Where-Object { $_ -eq 'Summary:' } | Should -BeNullOrEmpty
        }
    }

    Context '-OutputFile against an archive is no longer a no-op' {
        It 'Actually writes the rendered tree plus summary to disk' {
            $outFile = Join-Path $script:arcOutDir 'archive-map.txt'
            Remove-Item -LiteralPath $outFile -ErrorAction SilentlyContinue
            $null = Get-DowserMap -Path $script:zipPath -EmitSummary -OutputFile $outFile
            Test-Path -LiteralPath $outFile | Should -Be $true
            $content = Get-Content -LiteralPath $outFile -Raw
            $content | Should -Match 'Summary:'
            $content | Should -Match 'folderA'
        }
    }

    Context '-MarkdownFile against an archive is no longer a no-op' {
        It 'Writes a markdown file with title, summary section, and fenced tree' {
            $mdFile = Join-Path $script:arcOutDir 'archive-map.md'
            Remove-Item -LiteralPath $mdFile -ErrorAction SilentlyContinue
            $null = Get-DowserMap -Path $script:zipPath -EmitSummary -MarkdownFile $mdFile
            Test-Path -LiteralPath $mdFile | Should -Be $true
            $content = Get-Content -LiteralPath $mdFile
            $content | Should -Contain '# Directory Map'
            $content | Should -Contain '#### Summary'
            $content | Should -Contain '```text'
            ($content -join "`n") | Should -Match 'folderA'
        }
    }

    Context 'Archive read failure still surfaces its error line through the new return shape' {
        It 'Returns the ARCHIVE UNREADABLE line instead of losing it to a shape mismatch' {
            # the error path of Get-DowserArchiveTreeLines has to return the same
            # [PSCustomObject] shape as the success path. a bare string array makes .Lines
            # resolve to $null in Complete-DowserArchiveMapOutput and the error just vanishes
            $out = Get-DowserMap -Path $script:corruptZipPath
            $out | Where-Object { $_ -match 'ARCHIVE UNREADABLE' } | Should -Not -BeNullOrEmpty
        }
    }

    Context 'Excluded root-level files inside an archive are also named (parity with the filesystem path)' {
        BeforeAll {
            # the archive's top-level total-size loop needs the same exclude rule as the
            # filesystem side (Test-ArcFileExcludedByRule here, Test-FileExcludedByRule
            # there), or an excluded root-level entry drops out of TotalBytes with no signal
            $arcFileExcludeWork = Join-Path ([System.IO.Path]::GetTempPath()) 'DowserArchiveFileExcludeWork'
            Remove-Item -LiteralPath $arcFileExcludeWork -Recurse -Force -ErrorAction SilentlyContinue
            $srcDir2 = Join-Path $arcFileExcludeWork 'src'
            $null = New-Item -ItemType Directory -Path $srcDir2 -Force
            [System.IO.File]::WriteAllBytes((Join-Path $srcDir2 'settings.local.json'), (New-Object byte[] 9000))
            [System.IO.File]::WriteAllBytes((Join-Path $srcDir2 'normal.txt'), (New-Object byte[] 100))
            $script:arcFileExcludeZip = Join-Path $arcFileExcludeWork 'archive.zip'
            Compress-Archive -Path (Join-Path $srcDir2 '*') -DestinationPath $script:arcFileExcludeZip
        }

        AfterAll {
            $w = Split-Path $script:arcFileExcludeZip -Parent
            if ($w -and (Test-Path -LiteralPath $w)) {
                Remove-Item -LiteralPath $w -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'Total size reflects only the non-excluded archive entry' {
            $out = Get-DowserMap -Path $script:arcFileExcludeZip -EmitSummary -Show Size
            $out | Where-Object { $_ -match '^\s*Total size: 100\.0B$' } | Should -Not -BeNullOrEmpty
        }

        It 'Names the excluded root-level archive entry, on the file-specific summary line' {
            $out = Get-DowserMap -Path $script:arcFileExcludeZip -EmitSummary -Show Size
            $out | Where-Object { $_ -match 'Total size excludes filtered top-level files:.*settings\.local\.json' } | Should -Not -BeNullOrEmpty
        }
    }

    Context '-LinuxPaths markdown Root header matches the filesystem path''s own behavior' {
        It 'Applies the same WSL-path conversion rule as Complete-DirectoryMapOutput for an already-Unix-style path' {
            # the archive markdown Root header has to honor -LinuxPaths the way the
            # filesystem path does (ConvertTo-WslPath). a unix path is a no-op for that
            # function, which only rewrites drive-letter and UNC paths, so this checks that
            # both modes agree on the Root line instead of expecting a /mnt/-style string
            # that would depend on the platform
            $work = Join-Path ([System.IO.Path]::GetTempPath()) 'DowserLinuxPathsParityWork'
            Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            $null = New-Item -ItemType Directory -Path $work -Force
            'x' | Out-File (Join-Path $work 'file.txt')
            $zipSrc = Join-Path $work 'zipsrc'
            $null = New-Item -ItemType Directory -Path $zipSrc -Force
            'x' | Out-File (Join-Path $zipSrc 'file.txt')
            $zipPath = Join-Path $work 'archive.zip'
            Compress-Archive -Path (Join-Path $zipSrc '*') -DestinationPath $zipPath

            try {
                $mdFs = Join-Path $work 'fs.md'
                $null = Get-DowserMap -Path $work -LinuxPaths -MarkdownFile $mdFs -MaxDepth 1
                $fsRootLine = Get-Content -LiteralPath $mdFs | Where-Object { $_ -match '\*\*Root:\*\*' }

                $mdArc = Join-Path $work 'arc.md'
                $null = Get-DowserMap -Path $zipPath -LinuxPaths -MarkdownFile $mdArc
                $arcRootLine = Get-Content -LiteralPath $mdArc | Where-Object { $_ -match '\*\*Root:\*\*' }

                # a drive-letter path comes back as /mnt/<drive>/..., a unix path comes back unchanged
                $expectedRoots = foreach ($p in @($work, $zipPath)) {
                    if ($p -match '^(?<drive>[a-zA-Z]):\\(?<rest>.*)$') {
                        '/mnt/{0}/{1}' -f $Matches.drive.ToLowerInvariant(), ($Matches.rest -replace '\\', '/')
                    }
                    else {
                        $p
                    }
                }
                $fsRootLine | Should -Be ('**Root:** `{0}`' -f $expectedRoots[0])
                $arcRootLine | Should -Be ('**Root:** `{0}`' -f $expectedRoots[1])
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Get-DowserMap -IncludeFolders scoping, -MaxDepth, and parameter binding' {
    BeforeAll {
        $modulePath = Split-Path $PSScriptRoot -Parent
        Remove-Module Dowser -Force -ErrorAction SilentlyContinue
        Import-Module (Join-Path $modulePath 'Dowser.psd1') -Force -ErrorAction Stop

        # layout that exposed the bug: -IncludeFolders py, ts used to stop at py/ and ts/
        # because the filter was re-applied at every depth, so 'pyconfig' was tested
        # against 'py' and dropped
        $root = Join-Path ([System.IO.Path]::GetTempPath()) 'DowserIncludeScopeRoot'
        Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
        foreach ($rel in @('py/pyconfig/docs', 'py/pyconfig/tests', 'py/pydates/docs', 'ts/tsconfig/tests', 'js/jsdates/docs')) {
            $null = New-Item -ItemType Directory -Path (Join-Path $root $rel) -Force
        }
        [System.IO.File]::WriteAllText((Join-Path $root 'LICENSE'), 'x')
        [System.IO.File]::WriteAllText((Join-Path $root 'py/INDEX.md'), 'x')
        [System.IO.File]::WriteAllText((Join-Path $root 'py/pyconfig/config.py'), 'x')

        $script:canLink = $false
        try {
            $null = New-Item -ItemType SymbolicLink -Path (Join-Path $root 'py/pyconfig/DOCTRINE.md') -Target (Join-Path $root 'LICENSE') -ErrorAction Stop
            $script:canLink = $true
        }
        catch {
            $script:canLink = $false
        }
        $script:incRoot = $root
    }

    AfterAll {
        if ($script:incRoot -and (Test-Path -LiteralPath $script:incRoot)) {
            Remove-Item -LiteralPath $script:incRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    Context 'Folder matches stay scoped at every depth' {
        It 'Shows matching folders without unrelated descendants or files in both render modes' {
            foreach ($trunk in @($true, $false)) {
                $out = Get-DowserMap $script:incRoot -IncludeFolders py, ts -Ascii -ShowFullPathTree:$trunk
                @($out | Where-Object { $_ -match ' (py|ts)[\\/]$' }).Count | Should -Be 2
                $out | Where-Object { $_ -match 'pyconfig|pydates|tsconfig|INDEX\.md|config\.py|LICENSE|DOCTRINE' } | Should -BeNullOrEmpty
            }
        }

        It 'Renders ancestor routes to wildcard matches' {
            $out = Get-DowserMap $script:incRoot -IncludeFolders '*config' -Ascii
            @($out | Where-Object { $_ -match ' (pyconfig|tsconfig)[\\/]$' }).Count | Should -Be 2
            $out | Where-Object { $_ -match ' py[\\/]$' } | Should -Not -BeNullOrEmpty
            $out | Where-Object { $_ -match 'docs|tests|pydates|config\.py' } | Should -BeNullOrEmpty
        }

        It 'Applies MaxDepth to matching folders below ancestor routes' {
            $shallow = Get-DowserMap $script:incRoot -IncludeFolders '*config' -Ascii -MaxDepth 0
            $deep = Get-DowserMap $script:incRoot -IncludeFolders '*config' -Ascii -MaxDepth 1
            $shallow | Where-Object { $_ -match ' (pyconfig|tsconfig)[\\/]$' } | Should -BeNullOrEmpty
            @($deep | Where-Object { $_ -match ' (pyconfig|tsconfig)[\\/]$' }).Count | Should -Be 2
        }

        It 'Shows matching files inside selected folders when a file filter is supplied' {
            foreach ($trunk in @($true, $false)) {
                $out = Get-DowserMap $script:incRoot -IncludeFolders py -IncludeFilePatterns '*.py' -Ascii -ShowFullPathTree:$trunk
                $out | Where-Object { $_ -match 'config\.py$' } | Should -Not -BeNullOrEmpty
                $out | Where-Object { $_ -match 'INDEX\.md|LICENSE|DOCTRINE' } | Should -BeNullOrEmpty
            }
        }

        It 'Accepts an extension filter as an explicit file search' {
            $out = Get-DowserMap $script:incRoot -IncludeFolders 'py/pyconfig' -IncludeExtensions '.py' -Ascii
            $out | Where-Object { $_ -match 'config\.py$' } | Should -Not -BeNullOrEmpty
            $out | Where-Object { $_ -match 'INDEX\.md|LICENSE|DOCTRINE' } | Should -BeNullOrEmpty
        }
    }

    Context 'Path entries are relative to -Path' {
        It 'py/pyconfig selects exactly that folder and the route to it' {
            $out = Get-DowserMap -Path $script:incRoot -IncludeFolders 'py/pyconfig' -FoldersOnly -MaxDepth 3
            $out | Where-Object { $_ -match 'pyconfig[\\/]' } | Should -Not -BeNullOrEmpty
            $out | Where-Object { $_ -match 'tests[\\/]' } | Should -BeNullOrEmpty
            $out | Where-Object { $_ -match 'pydates' } | Should -BeNullOrEmpty
            $out | Where-Object { $_ -match 'tsconfig' } | Should -BeNullOrEmpty
        }

        It '-ExcludePathPatterns relative paths resolve against the scan root below depth 0' {
            $out = Get-DowserMap -Path $script:incRoot -FoldersOnly -MaxDepth 3 -ExcludePathPatterns 'py/pyconfig'
            $out | Where-Object { $_ -match 'pyconfig' } | Should -BeNullOrEmpty
            $out | Where-Object { $_ -match 'pydates[\\/]' } | Should -Not -BeNullOrEmpty
        }
    }

    Context '-FoldersOnly and file symlinks' {
        It 'Does not list file symlinks below the root under -FoldersOnly' {
            if (-not $script:canLink) {
                Set-ItResult -Skipped -Because 'symlink creation not available'
                return
            }
            $out = Get-DowserMap -Path $script:incRoot -FoldersOnly -MaxDepth 3
            $out | Where-Object { $_ -match 'DOCTRINE\.md' } | Should -BeNullOrEmpty
            $out | Where-Object { $_ -match 'pyconfig[\\/]' } | Should -Not -BeNullOrEmpty
        }

        It '-ExcludePathPatterns hides file and folder symlinks in both render branches (Huginn review 1454)' {
            if (-not $script:canLink) {
                Set-ItResult -Skipped -Because 'symlink creation not available'
                return
            }
            $linkDir = Join-Path $script:incRoot 'ts/linkeddir'
            if (-not (Test-Path -LiteralPath $linkDir)) {
                $null = New-Item -ItemType SymbolicLink -Path $linkDir -Target (Join-Path $script:incRoot 'js') -ErrorAction Stop
            }
            foreach ($trunk in @($true, $false)) {
                $out = Get-DowserMap -Path $script:incRoot -ShowFullPathTree:$trunk -MaxDepth 3 -ExcludePathPatterns '*DOCTRINE*', '*linkeddir*'
                $out | Where-Object { $_ -match 'DOCTRINE\.md' } | Should -BeNullOrEmpty -Because "ShowFullPathTree=$trunk"
                $out | Where-Object { $_ -match 'linkeddir' } | Should -BeNullOrEmpty -Because "ShowFullPathTree=$trunk"
            }
            $control = Get-DowserMap -Path $script:incRoot -ShowFullPathTree:$false -MaxDepth 3
            $control | Where-Object { $_ -match 'linkeddir' } | Should -Not -BeNullOrEmpty
        }

        It 'Still lists file symlinks when -FoldersOnly is off' {
            if (-not $script:canLink) {
                Set-ItResult -Skipped -Because 'symlink creation not available'
                return
            }
            $out = Get-DowserMap -Path $script:incRoot -MaxDepth 3
            $out | Where-Object { $_ -match 'DOCTRINE\.md' } | Should -Not -BeNullOrEmpty
        }
    }

    Context 'Size and count accounting stays inside the -IncludeFolders scope (Muninn review 1452)' {
        BeforeAll {
            $sizeRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'DowserIncludeSizeRoot'
            Remove-Item -LiteralPath $sizeRoot -Recurse -Force -ErrorAction SilentlyContinue
            foreach ($rel in @('selected', 'outer/inner', 'outer/other', 'logs/target')) {
                $null = New-Item -ItemType Directory -Path (Join-Path $sizeRoot $rel) -Force
            }
            [System.IO.File]::WriteAllBytes((Join-Path $sizeRoot 'loose.txt'), (New-Object byte[] 20))
            [System.IO.File]::WriteAllBytes((Join-Path $sizeRoot 'selected/scoped.txt'), (New-Object byte[] 10))
            [System.IO.File]::WriteAllBytes((Join-Path $sizeRoot 'outer/outerloose.txt'), (New-Object byte[] 300))
            [System.IO.File]::WriteAllBytes((Join-Path $sizeRoot 'outer/inner/in.txt'), (New-Object byte[] 40))
            [System.IO.File]::WriteAllBytes((Join-Path $sizeRoot 'outer/other/o.txt'), (New-Object byte[] 500))
            [System.IO.File]::WriteAllBytes((Join-Path $sizeRoot 'logs/target/inside.txt'), (New-Object byte[] 7))
            $script:sizeRoot = $sizeRoot
        }

        AfterAll {
            if ($script:sizeRoot -and (Test-Path -LiteralPath $script:sizeRoot)) {
                Remove-Item -LiteralPath $script:sizeRoot -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'Total size does not count loose root files hidden by -IncludeFolders' {
            $out = Get-DowserMap -Path $script:sizeRoot -IncludeFolders selected -Show Size -EmitSummary -FoldersOnly
            $out | Where-Object { $_ -match '^\s*Total size: 10\.0B$' } | Should -Not -BeNullOrEmpty
        }

        It 'A route folder annotates and totals only its in-scope descendants' {
            # outer/ is only the route to outer/inner: its own 300B file and outer/other (500B)
            # are out of scope, so just inner's 40B counts, on the outer/ line and in the total
            $out = Get-DowserMap -Path $script:sizeRoot -IncludeFolders 'outer/inner' -Show Size, Count -EmitSummary -FoldersOnly
            $out | Where-Object { $_ -match 'outer[\\/] \[40\.0B\] \[1 files\]' } | Should -Not -BeNullOrEmpty
            $out | Where-Object { $_ -match '^\s*Total size: 40\.0B$' } | Should -Not -BeNullOrEmpty
        }

        It 'A path include below default-excluded ancestors reaches the target' {
            # both 'logs' and 'target' are default-excluded folder names
            $out = Get-DowserMap -Path $script:sizeRoot -IncludeFolders 'logs/target' -MaxDepth 3
            $out | Where-Object { $_ -match 'target[\\/]' } | Should -Not -BeNullOrEmpty
            $out | Where-Object { $_ -match 'inside\.txt' } | Should -BeNullOrEmpty
        }

        It 'Default excludes still apply inside an included folder' {
            $null = New-Item -ItemType Directory -Path (Join-Path $script:sizeRoot 'selected/node_modules') -Force
            [System.IO.File]::WriteAllBytes((Join-Path $script:sizeRoot 'selected/node_modules/dep.js'), (New-Object byte[] 999))
            $out = Get-DowserMap -Path $script:sizeRoot -IncludeFolders selected -Show Size -EmitSummary -MaxDepth 3
            $out | Where-Object { $_ -match 'node_modules' } | Should -BeNullOrEmpty
            $out | Where-Object { $_ -match '^\s*Total size: 10\.0B$' } | Should -Not -BeNullOrEmpty
        }
    }

    Context 'Hidden folder searches' {
        BeforeAll {
            $script:dotRoot = Join-Path $TestDrive 'DotFolders'
            foreach ($relative in @('.archive/plain/.nested', '.archive/unrelated', 'route/.cache/other', 'ordinary')) {
                $null = New-Item -ItemType Directory -Path (Join-Path $script:dotRoot $relative) -Force
            }
            [System.IO.File]::WriteAllText((Join-Path $script:dotRoot '.archive/hidden-scope.txt'), 'x')
            [System.IO.File]::WriteAllText((Join-Path $script:dotRoot 'ordinary/loose.txt'), 'x')
        }

        It 'Shows dot matches and their routes without expanding every matched subtree' {
            foreach ($trunk in @($true, $false)) {
                foreach ($parallel in @($true, $false)) {
                    $out = Get-DowserMap $script:dotRoot -IncludeFolders '.*' -IncludeHidden -Ascii -ShowFullPathTree:$trunk -UseRunspaces:$parallel |
                        ForEach-Object { $_ -replace '\x1B\[[0-9;]*m', '' }
                    @($out | Where-Object { $_ -match ' \.(archive|nested|cache)[\\/]$' }).Count | Should -Be 3
                    $out | Where-Object { $_ -match ' plain[\\/]| route[\\/]' } | Should -Not -BeNullOrEmpty
                    $out | Where-Object { $_ -match 'unrelated| other[\\/]|ordinary|\.txt' } | Should -BeNullOrEmpty
                }
            }
        }

        It 'Reports no rendered files in the folder-search summary' {
            $out = Get-DowserMap $script:dotRoot -IncludeFolders '.*' -IncludeHidden -Ascii -EmitSummary
            $out | Should -Contain '  Files: 0'
        }
    }

    Context 'Repeated default-excluded folder names' {
        BeforeAll {
            $script:logsRoot = Join-Path $TestDrive 'RepeatedLogs'
            foreach ($relative in @('logs', 'hooks/awlwrite/logs', 'hooks/global/logs', 'unrelated')) {
                $null = New-Item -ItemType Directory -Path (Join-Path $script:logsRoot $relative) -Force
            }
        }

        It 'Finds every logs folder through route folders in both render modes' {
            foreach ($trunk in @($true, $false)) {
                foreach ($parallel in @($true, $false)) {
                    $out = Get-DowserMap $script:logsRoot -IncludeFolders logs -Ascii -ShowFullPathTree:$trunk -UseRunspaces:$parallel
                    @($out | Where-Object { $_ -match ' logs[\\/]$' }).Count | Should -Be 3
                    $out | Where-Object { $_ -match ' hooks[\\/]$' } | Should -Not -BeNullOrEmpty
                    $out | Where-Object { $_ -match 'unrelated' } | Should -BeNullOrEmpty
                }
            }
        }

        It 'Keeps explicit path exclusions effective during discovery' {
            $out = Get-DowserMap $script:logsRoot -IncludeFolders logs -Ascii -ExcludePathPatterns 'hooks/awlwrite/logs'
            @($out | Where-Object { $_ -match ' logs[\\/]$' }).Count | Should -Be 2
            $out | Where-Object { $_ -match ' awlwrite[\\/]$' } | Should -BeNullOrEmpty
        }

        It 'Keeps MaxDepth relative to the scan root' {
            $out = Get-DowserMap $script:logsRoot -IncludeFolders logs -Ascii -MaxDepth 1
            @($out | Where-Object { $_ -match ' logs[\\/]$' }).Count | Should -Be 1
        }
    }

    Context 'Folder exclusions prune routes to matches' {
        BeforeAll {
            $script:filterRoot = Join-Path $TestDrive 'FolderFilters'
            foreach ($relative in @('config/data', 'src/data', 'deps/node_modules/echarts/lib/data',
                    'deps/node_modules/@tanstack/query-data', 'logs/target')) {
                $null = New-Item -ItemType Directory -Path (Join-Path $script:filterRoot $relative) -Force
            }
        }

        It 'Prunes built-in and explicit exclusions in both scanners and render modes' {
            foreach ($trunk in @($true, $false)) {
                foreach ($parallel in @($true, $false)) {
                    $options = @{ Path = $script:filterRoot; Ascii = $true; ShowFullPathTree = $trunk; UseRunspaces = $parallel }
                    $out = Get-DowserMap @options -IncludeFolders config, data
                    @($out | Where-Object { $_ -match ' data[\\/]$' }).Count | Should -Be 2
                    $out | Where-Object { $_ -match 'node_modules|echarts|deps' } | Should -BeNullOrEmpty

                    $out = Get-DowserMap @options -IncludeFolders config, data, src -ExcludeFolders 's?c' -Search
                    @($out | Where-Object { $_ -match ' data[\\/]$' }).Count | Should -Be 1
                    $out | Where-Object { $_ -match 'src|node_modules|echarts|tanstack|deps' } | Should -BeNullOrEmpty
                }
            }
        }

        It 'Keeps explicit include paths and the opt-out for built-in exclusions' {
            foreach ($parallel in @($true, $false)) {
                $out = Get-DowserMap $script:filterRoot -IncludeFolders 'logs/target' -UseRunspaces:$parallel -Ascii
                $out | Where-Object { $_ -match ' target[\\/]$' } | Should -Not -BeNullOrEmpty

                $out = Get-DowserMap $script:filterRoot -IncludeFolders 'logs/target' -ExcludeFolders logs -UseRunspaces:$parallel -Ascii
                $out | Where-Object { $_ -match ' logs[\\/]| target[\\/]' } | Should -BeNullOrEmpty

                $out = Get-DowserMap $script:filterRoot -IncludeFolders data -NoDefaultExcludes -UseRunspaces:$parallel -Ascii
                $out | Where-Object { $_ -match ' node_modules[\\/]$' } | Should -Not -BeNullOrEmpty
            }
        }
    }

    Context '-Ascii glyphs' {
        It 'Uses a single backslash for the last-child connector' {
            $out = Get-DowserMap -Path $script:incRoot -FoldersOnly -MaxDepth 0 -Ascii
            $out | Where-Object { $_ -match '\\\\-' } | Should -BeNullOrEmpty
            $out | Where-Object { $_ -match '^\s*\\- \+ ' } | Should -Not -BeNullOrEmpty
        }
    }

    Context 'Parameter binding' {
        It 'Rejects stray positional arguments instead of silently binding them to filters' {
            # 'max 1' without a dash used to bind to -IncludeFilePatterns/-IncludeExtensions
            # and return an empty tree with no error.
            { Get-DowserMap $script:incRoot -FoldersOnly max 1 } | Should -Throw -ErrorId 'PositionalParameterNotFound,Get-DowserMap'
        }

        It 'Still accepts -Path positionally' {
            $out = Get-DowserMap $script:incRoot -FoldersOnly -MaxDepth 0
            $out | Where-Object { $_ -match ' py[\\/]$' } | Should -Not -BeNullOrEmpty
        }
    }
}

Describe 'Get-DowserMap file filter with dotfiles and links' {
    BeforeAll {
        $modulePath = Split-Path $PSScriptRoot -Parent
        Remove-Module Dowser -Force -ErrorAction SilentlyContinue
        Import-Module (Join-Path $modulePath 'Dowser.psd1') -Force -ErrorAction Stop

        $script:dotRoot = Join-Path $TestDrive 'dotroot'
        $script:dotTarget = Join-Path $TestDrive 'dottarget'
        foreach ($d in @((Join-Path $script:dotRoot 'a/inner'), (Join-Path $script:dotRoot 'b'), (Join-Path $script:dotRoot '.secret'), $script:dotTarget)) {
            $null = New-Item -ItemType Directory -Path $d -Force
        }
        [System.IO.File]::WriteAllText((Join-Path $script:dotRoot 'a/inner/.mcp.json'), '{}')
        [System.IO.File]::WriteAllText((Join-Path $script:dotRoot 'a/.other'), 'x')
        [System.IO.File]::WriteAllText((Join-Path $script:dotRoot 'a/plain.json'), '{}')
        [System.IO.File]::WriteAllText((Join-Path $script:dotRoot 'b/readme.md'), 'x')
        [System.IO.File]::WriteAllText((Join-Path $script:dotRoot '.secret/.mcp.json'), '{}')
        [System.IO.File]::WriteAllText((Join-Path $script:dotTarget '.mcp.json'), '{}')
        if ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) {
            # a leading dot hides nothing on windows, the attribute does
            foreach ($rel in @('a/inner/.mcp.json', 'a/.other', '.secret/.mcp.json', '.secret')) {
                $dotItem = Get-Item -LiteralPath (Join-Path $script:dotRoot $rel) -Force
                $dotItem.Attributes = $dotItem.Attributes -bor [System.IO.FileAttributes]::Hidden
            }
        }
        $script:dotCanLink = $false
        try {
            $null = New-Item -ItemType SymbolicLink -Path (Join-Path $script:dotRoot 'b/linked') -Target $script:dotTarget -ErrorAction Stop
            $script:dotCanLink = $true
        }
        catch {
            $script:dotCanLink = $false
        }
    }

    It 'Finds a dotfile when the pattern is typed with its dot (pool=<pool>)' -ForEach @(@{ pool = $true }, @{ pool = $false }) {
        $out = Get-DowserMap $script:dotRoot -IncludeFilePatterns '.mcp.json' -Ascii -UseRunspaces:$pool
        @($out | Where-Object { $_ -match ' \.mcp\.json$' }).Count | Should -Be 1
        $out | Where-Object { $_ -match ' inner[\\/]$' } | Should -Not -BeNullOrEmpty
    }

    It 'Keeps other dotfiles and hidden folders out of a dotfile search' {
        $out = Get-DowserMap $script:dotRoot -IncludeFilePatterns '.mcp.json' -Ascii
        $out | Where-Object { $_ -match '\.other' } | Should -BeNullOrEmpty
        $out | Where-Object { $_ -match '\.secret' } | Should -BeNullOrEmpty
    }

    It 'Leaves folder links out when a file filter is active' {
        if (-not $script:dotCanLink) {
            Set-ItResult -Skipped -Because 'symbolic links cannot be created here'
            return
        }
        $out = Get-DowserMap $script:dotRoot -IncludeFilePatterns 'plain.json' -Ascii
        $out | Where-Object { $_ -match 'linked' } | Should -BeNullOrEmpty
        $out | Where-Object { $_ -match ' b[\\/]$' } | Should -BeNullOrEmpty
        $out | Where-Object { $_ -match 'plain\.json' } | Should -Not -BeNullOrEmpty
    }

    It 'Still shows folder links when no file filter is active' {
        if (-not $script:dotCanLink) {
            Set-ItResult -Skipped -Because 'symbolic links cannot be created here'
            return
        }
        $out = Get-DowserMap $script:dotRoot -Ascii
        $out | Where-Object { $_ -match 'linked' } | Should -Not -BeNullOrEmpty
    }
}

BeforeDiscovery {
    # chmod 000 denies a normal user on linux and macos, root reads through it
    $mapCanDenyRead = ($IsWindows -eq $false) -and ((& id -u) -ne '0')
}

Describe 'Get-DowserMap with a filter and an unreadable folder' -Skip:(-not $mapCanDenyRead) {
    BeforeAll {
        $modulePath = Split-Path $PSScriptRoot -Parent
        Remove-Module Dowser -Force -ErrorAction SilentlyContinue
        Import-Module (Join-Path $modulePath 'Dowser.psd1') -Force -ErrorAction Stop

        $script:lockRoot = Join-Path $TestDrive 'lockmap'
        $null = New-Item -ItemType Directory -Path (Join-Path $script:lockRoot 'open') -Force
        Set-Content -LiteralPath (Join-Path $script:lockRoot 'open/a.txt') -Value 'a'
        $script:lockedDir = Join-Path $script:lockRoot 'locked'
        $null = New-Item -ItemType Directory -Path (Join-Path $script:lockedDir 'inner') -Force
        Set-Content -LiteralPath (Join-Path $script:lockedDir 'inner/b.txt') -Value 'b'
        # a parent whose only content is unreadable must stay in the tree too
        $script:nestedLocked = Join-Path $script:lockRoot 'outer/vault'
        $null = New-Item -ItemType Directory -Path $script:nestedLocked -Force
        Set-Content -LiteralPath (Join-Path $script:nestedLocked 'c.txt') -Value 'c'
        & chmod 000 $script:lockedDir
        & chmod 000 $script:nestedLocked
    }

    AfterAll {
        & chmod 755 $script:lockedDir
        & chmod 755 $script:nestedLocked
    }

    It 'keeps a parent whose only content is unreadable on the parallel index path' {
        $out = Get-DowserMap -Path $script:lockRoot -IncludeExtensions '.txt' -Ascii
        ($out -join "`n") | Should -Match 'outer'
        ($out -join "`n") | Should -Match 'vault'
    }

    It 'keeps a parent whose only content is unreadable on the serial path' {
        $out = Get-DowserMap -Path $script:lockRoot -IncludeExtensions '.txt' -UseRunspaces:$false -Ascii
        ($out -join "`n") | Should -Match 'outer'
        ($out -join "`n") | Should -Match 'vault'
    }

    It 'keeps the unreadable folder in the tree on the serial path' {
        $out = Get-DowserMap -Path $script:lockRoot -IncludeExtensions '.txt' -UseRunspaces:$false -Ascii
        ($out -join "`n") | Should -Match 'locked'
        ($out -join "`n") | Should -Match 'a\.txt'
    }

    It 'keeps the unreadable folder in the tree on the parallel index path' {
        $out = Get-DowserMap -Path $script:lockRoot -IncludeExtensions '.txt' -Ascii
        ($out -join "`n") | Should -Match 'locked'
        ($out -join "`n") | Should -Match 'a\.txt'
    }
}
