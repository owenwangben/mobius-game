# Launches the game with a real LLM provider for THIS process only.
# The key is typed into a hidden prompt, lives only in this process's environment,
# and is never written to disk, the project, or an APK.
#
#   powershell -ExecutionPolicy Bypass -File .\run_with_llm.ps1
#   powershell -ExecutionPolicy Bypass -File .\run_with_llm.ps1 -Smoke    # run the live smoke test instead
#   powershell -ExecutionPolicy Bypass -File .\run_with_llm.ps1 -Format groq -Smoke
#   powershell -ExecutionPolicy Bypass -File .\run_with_llm.ps1 -Format groq -ListModels

param(
    [ValidateSet('anthropic', 'openai', 'groq')] [string]$Format = 'anthropic',
    [string]$Model = '',
    [string]$Url = '',
    [ValidateSet('', 'low', 'medium', 'high')] [string]$Reasoning = '',
    [switch]$JsonMode,
    [switch]$ListModels,
    [switch]$Smoke
)

$godot = Join-Path $PSScriptRoot 'tools\godot\Godot_v4.7.2-stable_win64_console.exe'

$secure = Read-Host -AsSecureString 'API key (leave empty for a local server that needs none)'
$bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
try { $key = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }

if ($Format -eq 'groq') {
    # Groq speaks the OpenAI wire format.
    $Format = 'openai'
    if (-not $Url) { $Url = 'https://api.groq.com/openai/v1/chat/completions' }
    # llama-3.x is not enabled for the owner's key; gpt-oss-120b is (see -ListModels).
    if (-not $Model) { $Model = 'openai/gpt-oss-120b' }
}

if ($ListModels) {
    # Ask the server which model ids this key may use (OpenAI-style /models), then exit.
    if (-not $Url) { $Url = 'https://api.openai.com/v1/chat/completions' }
    $modelsUrl = $Url -replace '/chat/completions$', '/models'
    try {
        $resp = Invoke-RestMethod -Uri $modelsUrl -Headers @{ Authorization = "Bearer $key" } -TimeoutSec 20
        $resp.data | ForEach-Object { $_.id } | Sort-Object
    }
    catch {
        Write-Host "Could not list models: $($_.Exception.Message)"
    }
    $key = $null
    return
}

$env:TLS_LLM_FORMAT = $Format
if ($JsonMode) { $env:TLS_LLM_JSON = '1' }
if ($Reasoning) { $env:TLS_LLM_REASONING = $Reasoning }
$env:TLS_LLM_KEY = $key
if ($Model) { $env:TLS_LLM_MODEL = $Model }
if ($Url) { $env:TLS_LLM_URL = $Url }

try {
    if ($Smoke) {
        & $godot --headless --path $PSScriptRoot -s res://tests/llm_live_smoke.gd
    }
    else {
        & $godot --path $PSScriptRoot
    }
}
finally {
    Remove-Item Env:TLS_LLM_KEY, Env:TLS_LLM_FORMAT, Env:TLS_LLM_MODEL, Env:TLS_LLM_URL, Env:TLS_LLM_JSON, Env:TLS_LLM_REASONING -ErrorAction SilentlyContinue
    $key = $null
}
