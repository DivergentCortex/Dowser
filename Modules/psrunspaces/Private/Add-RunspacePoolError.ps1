function Add-RunspacePoolError {
    <#
    .SYNOPSIS
        Retains one failure in InvokeRunspacePool_Errors with the record shape the standard gives.
    .DESCRIPTION
        The record carries TaskId, ItemIndex, Operation, Target, ExceptionType, Message and the
        error record itself. Pass an error record for a caught failure, or an ExceptionType and
        Message for a failure that has none.
    .PARAMETER Sync
        The synchronized hashtable that holds the run state.
    .PARAMETER TaskId
        The chunk the failure belongs to, or -1 for the whole run.
    .PARAMETER Operation
        The operation that failed.
    .PARAMETER Target
        What the operation acted on.
    .PARAMETER ItemIndex
        The input index of the item that failed, when the failure belongs to one item.
    .PARAMETER Reported
        Set when the caller already wrote the failure to Write-Log, so the run summary skips it.
    .PARAMETER ErrorRecord
        The caught error record or a stream error record.
    .PARAMETER ExceptionType
        Used when there is no error record.
    .PARAMETER Message
        Used when there is no error record.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Sync,

        [Parameter(Mandatory = $true)]
        [int]$TaskId,

        [Parameter(Mandatory = $true)]
        [string]$Operation,

        [Parameter(Mandatory = $true)]
        [string]$Target,

        [AllowNull()]
        [object]$ItemIndex = $null,

        [AllowNull()]
        [System.Management.Automation.ErrorRecord]$ErrorRecord = $null,

        [string]$ExceptionType = 'RunspacePoolFailure',

        [string]$Message = '',

        [switch]$Reported
    )

    if ($null -ne $ErrorRecord) {
        $ExceptionType = $ErrorRecord.Exception.GetType().Name
        $Message = $ErrorRecord.Exception.Message
    }
    $Sync['InvokeRunspacePool_Errors'].Add([pscustomobject]@{
            TaskId        = $TaskId
            ItemIndex     = $ItemIndex
            Operation     = $Operation
            Target        = $Target
            ExceptionType = $ExceptionType
            Message       = $Message
            Exception     = $ErrorRecord
            Reported      = [bool]$Reported
        })
}
