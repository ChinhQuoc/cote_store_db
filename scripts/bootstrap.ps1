param([Parameter(Mandatory)][ValidateSet('dev','qa')][string]$Environment)
. "$PSScriptRoot/common.ps1"
Start-DbAction $Environment.ToLowerInvariant() 'bootstrap'
