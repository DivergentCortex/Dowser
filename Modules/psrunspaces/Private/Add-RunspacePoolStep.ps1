function Add-RunspacePoolStep {
    <#
    .SYNOPSIS
        Records one main-thread step of a run in InvokeRunspacePool_Steps.
    .PARAMETER Sync
        The synchronized hashtable that holds the run state.
    .PARAMETER Step
        The operation the record describes.
    .PARAMETER State
        Running, Complete or Failed.
    .PARAMETER TaskId
        The chunk the step belongs to, or nothing for a step of the whole run.
    .PARAMETER Detail
        A short bounded note.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Sync,

        [Parameter(Mandatory = $true)]
        [string]$Step,

        [Parameter(Mandatory = $true)]
        [string]$State,

        [AllowNull()]
        [object]$TaskId = $null,

        [string]$Detail = ''
    )

    $Sync['InvokeRunspacePool_Steps'].Enqueue([pscustomobject]@{
            Time   = Get-Date
            TaskId = $TaskId
            Step   = $Step
            State  = $State
            Detail = $Detail
        })
}
