#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}

Describe 'Format-DowserSize' {
    BeforeAll {
        . (Join-Path (Split-Path $PSScriptRoot -Parent) 'Private/Format-DowserSize.ps1')
    }

    It 'formats <DataValue> bytes as <Expected>' -ForEach @(
        @{ DataValue = 1024; Expected = '1.0KB' }
        @{ DataValue = 1500000; Expected = '1.4MB' }
        @{ DataValue = 1610612736; Expected = '1.5GB' }
        @{ DataValue = 512; Expected = '512.0B' }
    ) {
        # the format is culture dependent, so compare against the current culture's decimal mark
        $mark = [System.Globalization.CultureInfo]::CurrentCulture.NumberFormat.NumberDecimalSeparator
        Format-DowserSize -DataValue $DataValue | Should -BeExactly ($Expected -replace '\.', $mark)
    }

    It 'formats zero as 0B' {
        Format-DowserSize -DataValue 0 | Should -BeExactly '0B'
    }

    It 'formats a missing value as Offline' {
        Format-DowserSize -DataValue $null | Should -BeExactly 'Offline'
    }
}
