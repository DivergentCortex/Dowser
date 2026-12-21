# psrunspaces SyncHash contract

`$SyncHash` is created once when the module is imported, as
`[hashtable]::Synchronized`, and exported with
`Export-ModuleMember -Variable SyncHash` and `VariablesToExport = @('SyncHash')`.
Every collection is a concurrent type, never grown with `+=`. Keys are
`<Function>_<Purpose>`. A run resets only its own function's keys and leaves
the state in place when it ends.

| Key | Type | Written by | Value |
| :--- | :--- | :--- | :--- |
| `LogQueue` | `ConcurrentQueue[object]` | workers, main thread drains | `@{ Severity; Message }`. Severity is one of Info, Information, Warning, Error, Verbose, Debug, Success; any other value is relayed as Info. Created at import and never replaced. |
| `InvokeRunspacePool_Input` | `ConcurrentDictionary[int,object]` | worker | Item index to `{ Index; TaskId; Type; Excerpt }`. The excerpt is the first 120 characters of the item's text. |
| `InvokeRunspacePool_Steps` | `ConcurrentQueue[object]` | worker, main thread | `{ Time; TaskId; Step; State; Detail }` for PoolOpen, Dispatch, ChunkStart, ItemComplete, ChunkEnd, ChunkReceived. TaskId is empty for run-wide steps. |
| `InvokeRunspacePool_Results` | `ConcurrentDictionary[int,object]` | worker | Item index to `object[]` of everything the worker emitted for that item. |
| `InvokeRunspacePool_Errors` | `ConcurrentBag[object]` | worker, main thread | `{ TaskId; ItemIndex; Operation; Target; ExceptionType; Message; Exception; Reported }`. TaskId is -1 for a run-wide failure. Operation is `Worker:<name>`, `WorkerStream`, `EndInvoke`, `DrainStreamsError`, `Dispose`, `PrepareChunk`, `BeginInvoke`, `OpenPool`, `ClosePool`, `CollectFunctions`, `RelayWorkerLog`, `Drain`, `ResolveWorker` or `Prerequisite`. `Reported` is true when the failure was already written to Write-Log where it happened. |
| `InvokeRunspacePool_Progress` | `ConcurrentQueue[int]` | worker | One item index per processed item, whether it succeeded or failed. |
| `InvokeRunspacePool_WorkerStatus` | `ConcurrentDictionary[int,string]` | worker, main thread | Chunk number to Running, Complete or Failed. A chunk is Failed when any item threw or the worker wrote to its error stream. |

A run succeeded when `InvokeRunspacePool_Errors` is empty, every chunk is
Complete and the `InvokeRunspacePool_Progress` count equals the item count. The
final Write-Log line is Success in that case and Warning otherwise.

A consumer registers its own keys under its own function prefix in the same
table, for example `Get-KeeperActiveProcessPath_Results`, and resets them when
its function starts.
