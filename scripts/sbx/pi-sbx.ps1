#!/usr/bin/env pwsh
# Host-side helper for the pi-env Docker Sandboxes kit (Windows / PowerShell 7.3+).
# Mirrors scripts/sbx/pi-sbx.sh. Tested by static review only on non-Windows hosts.

if ($PSVersionTable.PSVersion -lt [Version]'7.3') {
  [Console]::Error.WriteLine('pi-sbx: PowerShell 7.3+ (pwsh) is required')
  exit 1
}
if (Get-Variable -Name PSNativeCommandArgumentPassing -ErrorAction SilentlyContinue) {
  $PSNativeCommandArgumentPassing = 'Standard'
}

$ErrorActionPreference = 'Continue'
$allArgs = @($args)
$Command = ''
$Rest = @()
if ($allArgs.Count -gt 0) {
  $Command = [string]$allArgs[0]
  if ($allArgs.Count -gt 1) {
    $Rest = @($allArgs[1..($allArgs.Count - 1)])
  }
}
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = (Resolve-Path (Join-Path (Join-Path $ScriptDir '..') '..')).Path
$script:KitDir = Join-Path (Join-Path $RepoRoot 'sbx') 'pi-env'
$script:SbxBin = if ($env:SBX_BIN) { $env:SBX_BIN } else { 'sbx' }
$script:HcBin = if ($env:HC_BIN) { $env:HC_BIN } else { 'hc' }
$script:DryRun = $false
$script:Yes = $false

function Fail([string]$Message) {
  [Console]::Error.WriteLine("pi-sbx: $Message")
  exit 1
}

function Note([string]$Message) {
  Write-Output "# $Message"
}

function ConvertTo-DisplayArg([string]$Arg) {
  if ($Arg -match '[\s"'']') {
    return "'" + ($Arg -replace "'", "''") + "'"
  }
  return $Arg
}

function Write-CmdLine([string[]]$CmdArgs) {
  $parts = $CmdArgs | ForEach-Object { ConvertTo-DisplayArg $_ }
  Write-Output ("+ " + ($parts -join ' '))
}

function ConvertTo-ProcessArg([string]$Arg) {
  if ($Arg -eq '') { return '""' }
  if ($Arg -notmatch '[\s"]') { return $Arg }
  $escaped = $Arg -replace '(\\*)"', '$1$1\"'
  $escaped = $escaped -replace '(\\+)$', '$1$1'
  return '"' + $escaped + '"'
}

function Invoke-Sbx([string[]]$CmdArgs) {
  Write-CmdLine (@($script:SbxBin) + $CmdArgs)
  if ($script:DryRun) { return }
  & $script:SbxBin @CmdArgs
  if ($LASTEXITCODE -ne 0) {
    throw "sbx command failed with exit code $LASTEXITCODE"
  }
}

function Invoke-Raw([string]$Exe, [string[]]$CmdArgs) {
  Write-CmdLine (@($Exe) + $CmdArgs)
  if ($script:DryRun) { return }
  & $Exe @CmdArgs
  if ($LASTEXITCODE -ne 0) {
    throw "$Exe failed with exit code $LASTEXITCODE"
  }
}

function Invoke-SbxCapture([string[]]$CmdArgs) {
  $out = & $script:SbxBin @CmdArgs 2>$null | Out-String
  return [pscustomobject]@{ Output = $out; ExitCode = $LASTEXITCODE }
}

function Confirm-OrDie([string]$Prompt) {
  if ($script:Yes) { return }
  if ([Console]::IsInputRedirected) {
    Fail 'confirmation required; re-run with -Yes'
  }
  $answer = Read-Host "$Prompt [y/N]"
  if ($answer -notmatch '^(y|yes)$') {
    Fail 'cancelled'
  }
}

function Split-Option([string]$Arg) {
  if ($Arg -match '^--?([^=]+)=(.*)$') {
    $name = ($Matches[1] -replace '[-_]', '').ToLowerInvariant()
    if ($name -eq 'h') { $name = 'help' }
    return [pscustomobject]@{ Name = $name; Value = $Matches[2]; HasValue = $true; IsOption = $true }
  }
  if ($Arg -match '^--?[A-Za-z]') {
    $name = ($Arg.TrimStart('-') -replace '[-_]', '').ToLowerInvariant()
    if ($name -eq 'h') { $name = 'help' }
    return [pscustomobject]@{ Name = $name; Value = $null; HasValue = $false; IsOption = $true }
  }
  return [pscustomobject]@{ Name = $null; Value = $Arg; HasValue = $true; IsOption = $false }
}

function Next-Value([string]$Arg, [int]$Index, [string[]]$Items) {
  $next = $Index + 1
  if ($next -ge $Items.Count) { Fail "missing value for $Arg" }
  return $Items[$next]
}

function ConvertTo-ShSingleQuoted([string]$Value) {
  return "'" + ($Value -replace "'", "'\''") + "'"
}

function Invoke-SbxWithStdin([string[]]$CmdArgs, [string]$InputText) {
  Write-CmdLine (@($script:SbxBin) + $CmdArgs)
  if ($script:DryRun) { return }
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $script:SbxBin
  $psi.Arguments = (($CmdArgs | ForEach-Object { ConvertTo-ProcessArg $_ }) -join ' ')
  $psi.UseShellExecute = $false
  $psi.RedirectStandardInput = $true
  $process = [System.Diagnostics.Process]::Start($psi)
  $exitCode = 0
  try {
    $process.StandardInput.Write($InputText)
    $process.StandardInput.Close()
    $process.WaitForExit()
    $exitCode = $process.ExitCode
  } finally {
    $process.Dispose()
  }
  if ($exitCode -ne 0) {
    throw "sbx command failed with exit code $exitCode"
  }
}

function Get-SecretValue([string]$FromEnv) {
  if ($FromEnv) {
    $value = [Environment]::GetEnvironmentVariable($FromEnv)
    if ([string]::IsNullOrEmpty($value)) { Fail "environment variable $FromEnv is empty or not set" }
    return $value
  }
  if ([Console]::IsInputRedirected) {
    $value = [Console]::In.ReadLine()
    if ($null -eq $value -or $value -eq '') { Fail 'empty secret on stdin; not stored' }
    return $value.TrimEnd([char]13)
  }
  $secure = Read-Host 'API key' -AsSecureString
  $credential = [System.Net.NetworkCredential]::new('', $secure)
  $value = $credential.Password
  if ([string]::IsNullOrEmpty($value)) { Fail 'empty secret; not stored' }
  return $value
}

function Cmd-Prepare {
  $install = $false
  $skipSkills = $false
  $gatewayHost = ''
  $apiKeyEnv = 'PI_GATEWAY_API_KEY'
  for ($i = 0; $i -lt $Rest.Count; $i++) {
    $opt = Split-Option $Rest[$i]
    if (-not $opt.IsOption) { Fail "prepare: unexpected argument: $($Rest[$i])" }
    switch ($opt.Name) {
      'install' { $install = $true }
      'skipskills' { $skipSkills = $true }
      'gatewayhost' {
        if ($opt.HasValue) { $gatewayHost = $opt.Value } else { $gatewayHost = Next-Value $Rest[$i] $i $Rest; $i++ }
      }
      'apikeyenv' {
        if ($opt.HasValue) { $apiKeyEnv = $opt.Value } else { $apiKeyEnv = Next-Value $Rest[$i] $i $Rest; $i++ }
      }
      'dryrun' { $script:DryRun = $true }
      'yes' { $script:Yes = $true }
      'help' { Show-Usage; exit 0 }
      default { Fail "prepare: unknown argument: $($Rest[$i])" }
    }
  }

  $sbxFound = $null -ne (Get-Command $script:SbxBin -ErrorAction SilentlyContinue)
  if (-not $sbxFound) {
    if ($env:OS -eq 'Windows_NT') {
      if ($install) {
        Invoke-Raw 'winget.exe' @('install', '-h', 'Docker.sbx')
      } else {
        Fail 'sbx is not installed. Install it in PowerShell with: winget install -h Docker.sbx'
      }
    } elseif ($IsMacOS) {
      if ($install) {
        Invoke-Raw 'brew' @('trust', 'docker/tap')
        Invoke-Raw 'brew' @('install', 'docker/tap/sbx')
      } else {
        Fail 'sbx is not installed. Install it with: brew trust docker/tap && brew install docker/tap/sbx'
      }
    } else {
      if ($install) {
        Invoke-Raw 'sh' @('-c', 'curl -fsSL https://get.docker.com | SBX=1 sh')
      } else {
        Fail 'sbx is not installed. Install it with: curl -fsSL https://get.docker.com | SBX=1 sh'
      }
    }
  }

  if ($script:DryRun) {
    Write-CmdLine @($script:SbxBin, 'ls', '--json')
    Write-CmdLine @($script:SbxBin, 'setup', 'ssh')
    if (-not $skipSkills) {
      Write-CmdLine @($script:SbxBin, 'skills', 'add', 'cloudflare/security-audit-skill', '--force')
    }
    if ($gatewayHost) {
      Write-CmdLine @($script:SbxBin, 'secret', 'ls', '--host', $gatewayHost, '--env-name', $apiKeyEnv)
      Note "if the secret is missing, set it with: pi-sbx.ps1 set-secret -GatewayHost $gatewayHost -ApiKeyEnv $apiKeyEnv"
    }
    Note 'setup ssh updates the SSH config (undo: sbx setup ssh remove)'
    return
  }

  Confirm-OrDie 'Run host setup (sbx setup ssh, shared skills)?'

  $login = Invoke-SbxCapture @('ls', '--json')
  if ($login.ExitCode -ne 0) { Fail 'sbx is not ready or not signed in; run: sbx login' }

  Invoke-Sbx @('setup', 'ssh')

  if (-not $skipSkills) {
    try {
      Invoke-Sbx @('skills', 'add', 'cloudflare/security-audit-skill', '--force')
    } catch {
      [Console]::Error.WriteLine("pi-sbx: warning: sbx skills add failed; continuing")
    }
  }

  if ($gatewayHost) {
    $sec = Invoke-SbxCapture @('secret', 'ls', '--host', $gatewayHost, '--env-name', $apiKeyEnv)
    if ($sec.ExitCode -ne 0 -or $sec.Output -match 'No (custom )?secrets' -or [string]::IsNullOrWhiteSpace($sec.Output)) {
      if ([Console]::IsInputRedirected) {
        [Console]::Error.WriteLine("pi-sbx: no secret for $gatewayHost ($apiKeyEnv). Run:")
        [Console]::Error.WriteLine("  pi-sbx.ps1 set-secret -GatewayHost $gatewayHost -ApiKeyEnv $apiKeyEnv")
      } else {
        $secret = Get-SecretValue ''
        Invoke-SbxWithStdin @('secret', 'set-custom', '--host', $gatewayHost, '--env', $apiKeyEnv, '--value-stdin') $secret
        Write-Output "pi-sbx: stored secret for $gatewayHost ($apiKeyEnv)"
      }
    }
  }
}

function Cmd-SetSecret {
  $gatewayHost = ''
  $apiKeyEnv = 'PI_GATEWAY_API_KEY'
  $sandbox = ''
  $fromEnv = ''
  for ($i = 0; $i -lt $Rest.Count; $i++) {
    $opt = Split-Option $Rest[$i]
    if (-not $opt.IsOption) { Fail "set-secret: unexpected argument: $($Rest[$i])" }
    switch ($opt.Name) {
      'gatewayhost' {
        if ($opt.HasValue) { $gatewayHost = $opt.Value } else { $gatewayHost = Next-Value $Rest[$i] $i $Rest; $i++ }
      }
      'apikeyenv' {
        if ($opt.HasValue) { $apiKeyEnv = $opt.Value } else { $apiKeyEnv = Next-Value $Rest[$i] $i $Rest; $i++ }
      }
      'sandbox' {
        if ($opt.HasValue) { $sandbox = $opt.Value } else { $sandbox = Next-Value $Rest[$i] $i $Rest; $i++ }
      }
      'fromenv' {
        if ($opt.HasValue) { $fromEnv = $opt.Value } else { $fromEnv = Next-Value $Rest[$i] $i $Rest; $i++ }
      }
      'dryrun' { $script:DryRun = $true }
      'help' { Show-Usage; exit 0 }
      default { Fail "set-secret: unknown argument: $($Rest[$i])" }
    }
  }
  if (-not $gatewayHost) { Fail 'set-secret: -GatewayHost is required' }
  if (-not $apiKeyEnv) { Fail 'set-secret: -ApiKeyEnv must not be empty' }

  $cmdArgs = @('secret', 'set-custom', '--host', $gatewayHost, '--env', $apiKeyEnv, '--value-stdin')
  if ($sandbox) { $cmdArgs += @('--sandbox', $sandbox) }

  if ($script:DryRun) {
    Write-CmdLine (@($script:SbxBin) + $cmdArgs)
    Note 'stores the key in the host secret store; the sandbox only receives a placeholder'
    Note "undo: sbx secret ls --host $gatewayHost --env-name $apiKeyEnv, then sbx secret rm --placeholder <PLACEHOLDER>"
    return
  }

  $secret = Get-SecretValue $fromEnv
  Invoke-SbxWithStdin $cmdArgs $secret
  Write-Output "pi-sbx: stored secret for $gatewayHost ($apiKeyEnv)"
}

function Cmd-Create {
  $name = ''
  $workspace = ''
  $gatewayHost = ''
  $gatewayUrl = ''
  $modelId = ''
  $gatewayPort = '443'
  $api = 'openai-completions'
  $apiKeyEnv = 'PI_GATEWAY_API_KEY'
  $providerId = 'gateway'
  $extra = [ordered]@{}

  for ($i = 0; $i -lt $Rest.Count; $i++) {
    $opt = Split-Option $Rest[$i]
    if (-not $opt.IsOption) { Fail "create: unexpected argument: $($Rest[$i])" }
    switch ($opt.Name) {
      'name' { if ($opt.HasValue) { $name = $opt.Value } else { $name = Next-Value $Rest[$i] $i $Rest; $i++ } }
      'workspace' { if ($opt.HasValue) { $workspace = $opt.Value } else { $workspace = Next-Value $Rest[$i] $i $Rest; $i++ } }
      'gatewayhost' { if ($opt.HasValue) { $gatewayHost = $opt.Value } else { $gatewayHost = Next-Value $Rest[$i] $i $Rest; $i++ } }
      'gatewayurl' { if ($opt.HasValue) { $gatewayUrl = $opt.Value } else { $gatewayUrl = Next-Value $Rest[$i] $i $Rest; $i++ } }
      'modelid' { if ($opt.HasValue) { $modelId = $opt.Value } else { $modelId = Next-Value $Rest[$i] $i $Rest; $i++ } }
      'gatewayport' { if ($opt.HasValue) { $gatewayPort = $opt.Value } else { $gatewayPort = Next-Value $Rest[$i] $i $Rest; $i++ } }
      'api' { if ($opt.HasValue) { $api = $opt.Value } else { $api = Next-Value $Rest[$i] $i $Rest; $i++ } }
      'apikeyenv' { if ($opt.HasValue) { $apiKeyEnv = $opt.Value } else { $apiKeyEnv = Next-Value $Rest[$i] $i $Rest; $i++ } }
      'providerid' { if ($opt.HasValue) { $providerId = $opt.Value } else { $providerId = Next-Value $Rest[$i] $i $Rest; $i++ } }
      'kitarg' {
        if ($opt.HasValue) { $kv = $opt.Value } else { $kv = Next-Value $Rest[$i] $i $Rest; $i++ }
        if ($kv -notmatch '=') { Fail "create: -KitArg must be KEY=VALUE: $kv" }
        $parts = $kv -split '=', 2
        $key = $parts[0] -replace '^pi-env\.', ''
        $val = $parts[1]
        switch ($key) {
          'gatewayHost' { $gatewayHost = $val }
          'gatewayPort' { $gatewayPort = $val }
          'gatewayBaseUrl' { $gatewayUrl = $val }
          'api' { $api = $val }
          'providerId' { $providerId = $val }
          'modelId' { $modelId = $val }
          'apiKeyEnv' { $apiKeyEnv = $val }
          default { $extra[$key] = $val }
        }
      }
      'dryrun' { $script:DryRun = $true }
      'yes' { $script:Yes = $true }
      'help' { Show-Usage; exit 0 }
      default { Fail "create: unknown argument: $($Rest[$i])" }
    }
  }

  if (-not $name) { Fail 'create: -Name is required' }
  if (-not $workspace) { Fail 'create: -Workspace is required' }
  if (-not $gatewayHost) { Fail 'create: -GatewayHost is required' }
  if (-not $gatewayUrl) { Fail 'create: -GatewayUrl is required' }
  if (-not $modelId) { Fail 'create: -ModelId is required' }
  if (-not (Test-Path -LiteralPath $workspace -PathType Container)) { Fail "create: workspace directory does not exist: $workspace" }
  if (-not (Test-Path -LiteralPath $script:KitDir -PathType Container)) { Fail "create: kit directory does not exist: $($script:KitDir)" }
  $workspaceAbs = (Resolve-Path -LiteralPath $workspace).Path

  $cmdArgs = @(
    'run', '-d', '--name', $name, '--kit', $script:KitDir,
    '--kit-arg', "pi-env.gatewayHost=$gatewayHost",
    '--kit-arg', "pi-env.gatewayPort=$gatewayPort",
    '--kit-arg', "pi-env.gatewayBaseUrl=$gatewayUrl",
    '--kit-arg', "pi-env.api=$api",
    '--kit-arg', "pi-env.providerId=$providerId",
    '--kit-arg', "pi-env.modelId=$modelId",
    '--kit-arg', "pi-env.apiKeyEnv=$apiKeyEnv"
  )
  foreach ($key in $extra.Keys) {
    $cmdArgs += @('--kit-arg', "pi-env.$key=$($extra[$key])")
  }
  $cmdArgs += @('sbx/pi:latest', $workspaceAbs)

  if ($script:DryRun) {
    Write-CmdLine @($script:SbxBin, 'secret', 'ls', '--host', $gatewayHost, '--env-name', $apiKeyEnv)
    Write-CmdLine (@($script:SbxBin) + $cmdArgs)
    Note "creates sandbox '$name', builds/uses the pi-env kit cache, mounts $workspaceAbs read-write"
    Note 'creates or reattaches the persistent volume /home/agent/.pi/agent'
    Note "undo: pi-sbx.ps1 rm -Name $name -Yes (volume is retained; remove it with sbx volume rm)"
    return
  }

  $sec = Invoke-SbxCapture @('secret', 'ls', '--host', $gatewayHost, '--env-name', $apiKeyEnv)
  if ($sec.ExitCode -ne 0 -or $sec.Output -match 'No (custom )?secrets' -or [string]::IsNullOrWhiteSpace($sec.Output)) {
    Fail "no secret found for host $gatewayHost env $apiKeyEnv; run: pi-sbx.ps1 set-secret -GatewayHost $gatewayHost -ApiKeyEnv $apiKeyEnv"
  }

  Confirm-OrDie "Create sandbox '$name' from sbx/pi:latest with kit $($script:KitDir)?"
  Invoke-Sbx $cmdArgs
  Write-Output "pi-sbx: sandbox $name created."
  Write-Output "pi-sbx: Orca SSH target: $($name).sbx (user _default_user_; run 'sbx setup ssh' once on the host)"
}

function Get-DoctorRemoteScript([string]$Provider, [string]$Model, [string]$ApiKeyEnv, [string]$Models, [string]$PackageProfile, [string]$DefaultModel = '') {
  if (-not $DefaultModel) { $DefaultModel = $Model }
  $template = @'
set -f
PROVIDER=__PROVIDER__
MODEL=__MODEL__
API_KEY_ENV=__API_KEY_ENV__
MODELS=__MODELS__
PACKAGE_PROFILE=__PACKAGE_PROFILE__
DEFAULT_MODEL=__DEFAULT_MODEL__
pass() { printf 'CHECK|%s|PASS|%s\n' "$1" "$2"; }
fail() { printf 'CHECK|%s|FAIL|%s\n' "$1" "$2"; }
warn() { printf 'CHECK|%s|WARN|%s\n' "$1" "$2"; }
run_out() { "$@" 2>&1 || true; }
check_nonempty() {
  name=$1; shift
  if val=$("$@" 2>&1) && [ -n "$val" ]; then pass "$name" "$(printf '%s' "$val" | head -n 1)"; else fail "$name" "command failed: $*"; fi
}
check_contains() {
  name=$1; needle=$2; shift 2
  val=$(run_out "$@")
  if printf '%s' "$val" | grep -qF -- "$needle"; then pass "$name" "$needle"; else fail "$name" "missing: $needle"; fi
}
check_file_contains() {
  name=$1; file=$2; needle=$3
  if [ -f "$file" ] && grep -qF -- "$needle" "$file" 2>/dev/null; then pass "$name" "$needle"; else fail "$name" "missing $needle in $file"; fi
}
check_nonempty pi pi --version
nodev=$(run_out node --version)
if [ "$nodev" = "v26.15.1" ]; then
  pass node "$nodev"
elif [ "$nodev" = "v24.24.0" ] && [ "$(run_out node26 --version)" = "v26.15.1" ]; then
  pass node "$nodev (fallback; node26=v26.15.1)"
else
  fail node "expected v26.15.1, got $nodev"
fi
check_nonempty npm npm --version
check_contains fnm 1.39.0 fnm --version
check_nonempty g++ g++ --version
pyv=$(run_out python3 --version)
case "$pyv" in
  *3.13*) pass python3 "$pyv" ;;
  *) warn python3 "expected system 3.13, got $pyv" ;;
esac
check_nonempty python3-config python3-config --prefix
check_contains uv 0.14.0 uv --version
check_contains ruff 0.17.8 ruff --version
check_contains "uv python" 3.15.3 uv python find 3.15.3
check_contains herdr-core 0.1.23 herdr-core --version
check_contains hc 0.1.23 hc --version
check_contains rustc 1.100.1 rustc --version
check_nonempty cargo cargo --version
check_nonempty rust-analyzer rust-analyzer --version
check_nonempty clippy cargo clippy --version
check_nonempty rustfmt rustfmt --version
check_nonempty ocr ocr --version
check_nonempty typescript-language-server typescript-language-server --version
check_nonempty pyright pyright --version
if [ "$PACKAGE_PROFILE" != "minimal" ]; then
  check_nonempty git git --version
  check_nonempty gh gh --version
  check_nonempty jq jq --version
  check_nonempty rg rg --version
  check_contains bun 1.5.0 bun --version
  pilist=$(run_out pi list)
  for token in pi-subagents superpowers pstack-claude pi-plan-mode rpiv-todo pi-web-access pi-lens pi-memory pi-statusline; do
    if printf '%s' "$pilist" | grep -qF -- "$token"; then pass "package:$token" present; else fail "package:$token" missing; fi
  done
  check_file_contains pstack-settings /home/agent/.pi/agent/settings.json 'git:github.com/michael-denyer/pstack-claude@v1.0.4'
  check_file_contains pstack-skill /home/agent/.pi/agent/git/github.com/michael-denyer/pstack-claude/plugins/pstack/skills/poteto-mode/SKILL.md 'name: poteto-mode'
  matt_missing=""
  for skill in ask-matt matt-code-review codebase-design diagnosing-bugs domain-modeling grill-with-docs implement implement-spec improve-codebase-architecture pr prototype research retro setup-matt-pocock-skills matt-tdd to-spec to-tickets triage wayfinder wizard grill-me grilling handoff matt-teach to-questionnaire wait-what writing-for-agents; do
    if [ ! -f "/home/agent/.pi/agent/skills/$skill/SKILL.md" ]; then matt_missing="$matt_missing $skill"; fi
  done
  if [ -z "$matt_missing" ]; then pass mattpocock-skills "27 present"; else fail mattpocock-skills "missing:$matt_missing"; fi
  commander_cache=$(run_out sh -lc 'ls "$HOME"/.cache/pstack/poteto-mode-tools/*/ready-*/node_modules/commander/package.json 2>/dev/null | head -n 1')
  if [ -n "$commander_cache" ]; then pass commander-cache "$commander_cache"; else fail commander-cache "missing commander cache"; fi
  check_file_contains pstack-models /home/agent/.pi/agent/pstack-models.md "pi models: opus=$PROVIDER/$DEFAULT_MODEL"
fi
check_contains "mcp-gateway" mcp-gateway pi mcp list
modellist=$(run_out pi --list-models)
for m in $MODELS; do
  if printf '%s\n' "$modellist" | awk -v p="$PROVIDER" -v m="$m" '$1==p && $2==m {f=1} END{exit f?0:1}'; then pass "model:$m" present; else fail "model:$m" missing; fi
done
SETTINGS=/home/agent/.pi/agent/settings.json
check_file_contains defaultProjectTrust "$SETTINGS" '"defaultProjectTrust": "always"'
check_file_contains defaultProvider "$SETTINGS" "\"defaultProvider\": \"$PROVIDER\""
check_file_contains defaultModel "$SETTINGS" "\"defaultModel\": \"$MODEL\""
check_file_contains modelOverrides "$SETTINGS" '"modelOverrides"'
check_file_contains reserveTokens "$SETTINGS" '"reserveTokens"'
check_file_contains AGENTS.md /home/agent/.pi/agent/AGENTS.md 'Python 依赖与虚拟环境管理'
check_file_contains AGENTS.md-uv /home/agent/.pi/agent/AGENTS.md 'uv sync'
if [ "$PACKAGE_PROFILE" != "minimal" ]; then
  if [ -f /home/agent/.pi/agent/extensions/pi-statusline/config.json ]; then
    pass statusline-config present
  else
    fail statusline-config missing
  fi
fi
envout=$(run_out bash -lc 'printf "%s %s" "$PIP_REQUIRE_VIRTUALENV" "$UV_PYTHON"')
if [ "$envout" = "true 3.15.3" ]; then pass persistent-env "$envout"; else fail persistent-env "expected 'true 3.15.3', got '$envout'"; fi
check_file_contains models.json /home/agent/.pi/agent/models.json "\"$PROVIDER\""
check_file_contains apiKey /home/agent/.pi/agent/models.json "\$$API_KEY_ENV"
'@
  $remoteScript = $template.Replace('__PROVIDER__', (ConvertTo-ShSingleQuoted $Provider))
  $remoteScript = $remoteScript.Replace('__MODEL__', (ConvertTo-ShSingleQuoted $Model))
  $remoteScript = $remoteScript.Replace('__API_KEY_ENV__', (ConvertTo-ShSingleQuoted $ApiKeyEnv))
  $remoteScript = $remoteScript.Replace('__MODELS__', (ConvertTo-ShSingleQuoted $Models))
  $remoteScript = $remoteScript.Replace('__PACKAGE_PROFILE__', (ConvertTo-ShSingleQuoted $PackageProfile))
  $remoteScript = $remoteScript.Replace('__DEFAULT_MODEL__', (ConvertTo-ShSingleQuoted $DefaultModel))
  return $remoteScript
}

function Cmd-Doctor {
  $name = ''
  for ($i = 0; $i -lt $Rest.Count; $i++) {
    $opt = Split-Option $Rest[$i]
    if (-not $opt.IsOption) { Fail "doctor: unexpected argument: $($Rest[$i])" }
    switch ($opt.Name) {
      'name' { if ($opt.HasValue) { $name = $opt.Value } else { $name = Next-Value $Rest[$i] $i $Rest; $i++ } }
      'dryrun' { $script:DryRun = $true }
      'help' { Show-Usage; exit 0 }
      default { Fail "doctor: unknown argument: $($Rest[$i])" }
    }
  }
  if (-not $name) { Fail 'doctor: -Name is required' }

  if ($script:DryRun) {
    Write-CmdLine @($script:SbxBin, 'ls', '--json')
    Write-CmdLine @($script:SbxBin, 'inspect', $name)
    Write-CmdLine @($script:SbxBin, 'exec', $name, '--', 'cat', '/home/agent/.pi/agent/.pi-env.json')
    Write-CmdLine @($script:SbxBin, 'exec', $name, '--', 'sh', '-lc', '<doctor checks>')
    Write-CmdLine @($script:SbxBin, 'policy', 'check', 'network', '--sandbox', $name, '<gatewayHost>:<gatewayPort>')
    Write-CmdLine @($script:SbxBin, 'secret', 'ls', '--host', '<gatewayHost>', '--env-name', '<apiKeyEnv>')
    Write-CmdLine @($script:SbxBin, 'volume', 'ls', '--sandbox', $name)
    return
  }

  $failures = 0
  $envResult = Invoke-SbxCapture @('exec', $name, '--', 'cat', '/home/agent/.pi/agent/.pi-env.json')
  if ($envResult.ExitCode -ne 0) {
    [Console]::Error.WriteLine('FAIL: read /home/agent/.pi/agent/.pi-env.json')
    exit 1
  }
  try {
    $info = $envResult.Output | ConvertFrom-Json
  } catch {
    [Console]::Error.WriteLine('FAIL: .pi-env.json is not valid JSON')
    exit 1
  }
  $provider = [string]$info.providerId
  $model = [string]$info.modelId
  $defaultModel = [string]$info.defaultModelId
  $gatewayHost = [string]$info.gatewayHost
  $gatewayPort = [string]$info.gatewayPort
  $apiKeyEnv = [string]$info.apiKeyEnv
  $packageProfile = [string]$info.packageProfile
  if (-not $gatewayPort) { $gatewayPort = '443' }
  if (-not $packageProfile) { $packageProfile = 'baseline' }
  if (-not $defaultModel) { $defaultModel = $model }
  if (-not $provider -or -not $model -or -not $gatewayHost -or -not $apiKeyEnv) {
    [Console]::Error.WriteLine('FAIL: .pi-env.json is missing providerId/modelId/gatewayHost/apiKeyEnv')
    exit 1
  }
  $models = @()
  if ($info.models) {
    $models = @($info.models | ForEach-Object { [string]$_ })
  }
  if ($models.Count -eq 0) { $models = @($model) }

  $lsResult = Invoke-SbxCapture @('ls', '--json')
  if ($lsResult.ExitCode -eq 0 -and $lsResult.Output -match [regex]::Escape("`"$name`"")) {
    Write-Output "PASS: sandbox-exists ($name)"
  } else {
    Write-Output "FAIL: sandbox-exists ($name)"
    $failures++
  }

  $inspectResult = Invoke-SbxCapture @('inspect', $name)
  if ($inspectResult.ExitCode -eq 0) {
    Write-Output "PASS: inspect ($name)"
  } else {
    Write-Output "FAIL: inspect ($name)"
    $failures++
  }

  $remote = Get-DoctorRemoteScript $provider $model $apiKeyEnv ($models -join ' ') $packageProfile $defaultModel
  $remoteResult = Invoke-SbxCapture @('exec', $name, '--', 'sh', '-lc', $remote)
  if ($remoteResult.ExitCode -ne 0) {
    Write-Output "FAIL: exec doctor checks (exit $($remoteResult.ExitCode))"
    $failures++
  } else {
    $checks = 0
    foreach ($line in ($remoteResult.Output -split "`r?`n")) {
      if ($line -notmatch '^CHECK\|') { continue }
      $parts = $line -split '\|', 4
      $checks++
      $cname = $parts[1]
      $status = $parts[2]
      $detail = if ($parts.Count -ge 4) { $parts[3] } else { '' }
      switch ($status) {
        'PASS' { Write-Output "PASS: $cname ($detail)" }
        'WARN' { Write-Output "WARN: $cname ($detail)" }
        default { Write-Output "FAIL: $cname ($detail)"; $failures++ }
      }
    }
    if ($checks -eq 0) {
      Write-Output 'FAIL: exec doctor checks (no CHECK lines)'
      $failures++
    }
  }

  $policy = Invoke-SbxCapture @('policy', 'check', 'network', '--json', '--sandbox', $name, "$($gatewayHost):$gatewayPort")
  if ($policy.ExitCode -eq 0 -and $policy.Output -match '"allowed"\s*:\s*true') {
    Write-Output "PASS: policy-gateway ($($gatewayHost):$gatewayPort)"
  } else {
    Write-Output "FAIL: policy-gateway ($($gatewayHost):$gatewayPort)"
    $failures++
  }

  $secret = Invoke-SbxCapture @('secret', 'ls', '--host', $gatewayHost, '--env-name', $apiKeyEnv)
  if ($secret.ExitCode -eq 0 -and $secret.Output -notmatch 'No (custom )?secrets' -and -not [string]::IsNullOrWhiteSpace($secret.Output)) {
    Write-Output "PASS: secret ($gatewayHost / $apiKeyEnv)"
  } else {
    Write-Output "FAIL: secret ($gatewayHost / $apiKeyEnv)"
    $failures++
  }

  $volume = Invoke-SbxCapture @('volume', 'ls', '--sandbox', $name)
  if ($volume.Output -match [regex]::Escape('/home/agent/.pi/agent')) {
    Write-Output 'PASS: volume (/home/agent/.pi/agent)'
  } else {
    Write-Output 'FAIL: volume (/home/agent/.pi/agent)'
    $failures++
  }

  if ($failures -ne 0) {
    [Console]::Error.WriteLine("pi-sbx: doctor found $failures failure(s)")
    exit 1
  }
  Write-Output 'pi-sbx: doctor checks passed'
}

function Cmd-AllowHost {
  $name = ''
  $hostValue = ''
  for ($i = 0; $i -lt $Rest.Count; $i++) {
    $opt = Split-Option $Rest[$i]
    if (-not $opt.IsOption) {
      if ($hostValue) { Fail "allow-host: unexpected argument: $($Rest[$i])" }
      $hostValue = $opt.Value
      continue
    }
    switch ($opt.Name) {
      'name' { if ($opt.HasValue) { $name = $opt.Value } else { $name = Next-Value $Rest[$i] $i $Rest; $i++ } }
      'dryrun' { $script:DryRun = $true }
      'yes' { $script:Yes = $true }
      'help' { Show-Usage; exit 0 }
      default { Fail "allow-host: unknown option: $($Rest[$i])" }
    }
  }
  if (-not $name) { Fail 'allow-host: -Name is required' }
  if (-not $hostValue) { Fail 'allow-host: HOST is required' }
  if ($hostValue -eq '*' -or $hostValue.Contains('**')) { Fail 'allow-host: refusing wildcard host; specify a hostname' }

  $cmdArgs = @('policy', 'allow', 'network', '--sandbox', $name, $hostValue)
  if ($script:DryRun) {
    Write-CmdLine (@($script:SbxBin) + $cmdArgs)
    Note "adds a sandbox-scoped network allow rule for $hostValue"
    Note "undo: sbx policy ls --wide $name; sbx policy rm network --id <RULE_ID> --sandbox $name"
    return
  }
  Confirm-OrDie "Allow sandbox '$name' to reach $hostValue?"
  Invoke-Sbx $cmdArgs
}

function Cmd-Rm {
  $name = ''
  for ($i = 0; $i -lt $Rest.Count; $i++) {
    $opt = Split-Option $Rest[$i]
    if (-not $opt.IsOption) { Fail "rm: unexpected argument: $($Rest[$i])" }
    switch ($opt.Name) {
      'name' { if ($opt.HasValue) { $name = $opt.Value } else { $name = Next-Value $Rest[$i] $i $Rest; $i++ } }
      'dryrun' { $script:DryRun = $true }
      'yes' { $script:Yes = $true }
      'help' { Show-Usage; exit 0 }
      default { Fail "rm: unknown argument: $($Rest[$i])" }
    }
  }
  if (-not $name) { Fail 'rm: -Name is required' }

  $cmdArgs = @('rm', '--force', $name)
  if ($script:DryRun) {
    Write-CmdLine (@($script:SbxBin) + $cmdArgs)
    Note "removes sandbox '$name'; the /home/agent/.pi/agent volume is retained"
    Note "list retained volumes: sbx volume ls --sandbox $name"
    return
  }
  Confirm-OrDie "Remove sandbox '$name'?"
  Invoke-Sbx $cmdArgs
  Write-Output "pi-sbx: sandbox $name removed; the /home/agent/.pi/agent volume is retained."
  Write-Output "pi-sbx: list it with: sbx volume ls --sandbox $name"
}

function Cmd-Cleanup {
  $name = ''
  $machine = ''
  $removeVolume = $false
  $removeSsh = $false
  for ($i = 0; $i -lt $Rest.Count; $i++) {
    $opt = Split-Option $Rest[$i]
    if (-not $opt.IsOption) { Fail "cleanup: unexpected argument: $($Rest[$i])" }
    switch ($opt.Name) {
      'name' { if ($opt.HasValue) { $name = $opt.Value } else { $name = Next-Value $Rest[$i] $i $Rest; $i++ } }
      'machine' { if ($opt.HasValue) { $machine = $opt.Value } else { $machine = Next-Value $Rest[$i] $i $Rest; $i++ } }
      'volume' { $removeVolume = $true }
      'sshconfig' { $removeSsh = $true }
      'dryrun' { $script:DryRun = $true }
      'yes' { $script:Yes = $true }
      'help' { Show-Usage; exit 0 }
      default { Fail "cleanup: unknown argument: $($Rest[$i])" }
    }
  }
  if (-not $name) { Fail 'cleanup: -Name is required' }
  if (-not $machine) { $machine = $name }

  if ($script:DryRun) {
    Write-CmdLine @($script:SbxBin, 'rm', '--force', $name)
    Write-CmdLine @($script:HcBin, 'machine', 'rm', $machine)
    Note "removes sandbox '$name' (non-volume files, including sandbox herdr-core) and the Herdr machine registration '$machine'"
    Note 'the /home/agent/.pi/agent volume is retained unless -Volume is given; a missing Herdr machine is skipped with a hint'
    if ($removeVolume) {
      Write-CmdLine @($script:SbxBin, 'volume', 'ls', '-q', '--sandbox', $name)
      Write-CmdLine @($script:SbxBin, 'volume', 'rm', '--force', '<volume>')
      Note 'PERMANENTLY deletes the retained /home/agent/.pi/agent volume (sessions, configuration, Pi packages); cannot be undone'
    }
    if ($removeSsh) {
      Write-CmdLine @($script:SbxBin, 'setup', 'ssh', 'remove')
      Note 'removes the ~/.ssh/config managed *.sbx block (undo: sbx setup ssh)'
    }
    Note 'still manual (GUI): close the Herdr App validation space(s); remove the Orca SSH target and worktree'
    return
  }

  $prompt = "Remove sandbox '$name' and Herdr machine '$machine'?"
  if ($removeVolume) {
    $prompt = "Remove sandbox '$name', Herdr machine '$machine', and PERMANENTLY DELETE the /home/agent/.pi/agent volume?"
  }
  if ($removeSsh) { $prompt = "$prompt Also remove the sbx SSH config block?" }
  Confirm-OrDie $prompt

  $failures = 0
  Invoke-Sbx @('rm', '--force', $name)

  if ($null -eq (Get-Command $script:HcBin -ErrorAction SilentlyContinue)) {
    Note "hc not found; skipping Herdr machine removal (run manually: hc machine rm $machine)"
  } else {
    $lsOut = (& $script:HcBin machine ls --json 2>$null | Out-String)
    $lsExit = $LASTEXITCODE
    if ($lsExit -ne 0) {
      [Console]::Error.WriteLine("pi-sbx: warning: hc machine ls failed; skipping Herdr machine removal (run manually: hc machine rm $machine)")
      $failures++
    } else {
      $flat = $lsOut -replace '\s+', ''
      if ($flat.Contains("`"name`":`"$machine`"")) {
        try {
          Invoke-Raw $script:HcBin @('machine', 'rm', $machine)
        } catch {
          [Console]::Error.WriteLine("pi-sbx: warning: hc machine rm $machine failed; remove it manually")
          $failures++
        }
      } else {
        Note "Herdr machine '$machine' is not registered; skipping hc machine rm"
      }
    }
  }

  if ($removeVolume) {
    Write-CmdLine @($script:SbxBin, 'volume', 'ls', '-q', '--sandbox', $name)
    $volOut = (& $script:SbxBin volume ls -q --sandbox $name 2>$null | Out-String)
    $volExit = $LASTEXITCODE
    if ($volExit -ne 0) {
      [Console]::Error.WriteLine('pi-sbx: warning: sbx volume ls failed; volume removal skipped')
      $failures++
    } else {
      $vols = @($volOut -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
      if ($vols.Count -eq 0) {
        Note "no retained volumes found for sandbox '$name'; skipping volume removal"
      } else {
        foreach ($vol in $vols) {
          try {
            Invoke-Sbx @('volume', 'rm', '--force', $vol)
          } catch {
            [Console]::Error.WriteLine("pi-sbx: warning: sbx volume rm $vol failed")
            $failures++
          }
        }
      }
    }
  }

  if ($removeSsh) {
    try {
      Invoke-Sbx @('setup', 'ssh', 'remove')
    } catch {
      [Console]::Error.WriteLine('pi-sbx: warning: sbx setup ssh remove failed')
      $failures++
    }
  }

  Write-Output "pi-sbx: cleanup finished for $name."
  if (-not $removeVolume) {
    Write-Output "pi-sbx: retained volume /home/agent/.pi/agent was kept; remove with: pi-sbx.ps1 cleanup -Name $name -Volume -Yes"
  }
  Write-Output 'pi-sbx: still manual (GUI): close the Herdr App validation space(s); remove the Orca SSH target and worktree.'
  if ($failures -ne 0) {
    [Console]::Error.WriteLine("pi-sbx: cleanup finished with $failures warning(s)")
    exit 1
  }
}

function Show-Usage {
  @'
Usage: pi-sbx.ps1 <command> [options]

Commands:
  prepare [-Install] [-SkipSkills] [-GatewayHost HOST] [-ApiKeyEnv ENV] [-DryRun] [-Yes]
  set-secret -GatewayHost HOST [-ApiKeyEnv ENV] [-Sandbox NAME] [-FromEnv VAR] [-DryRun]
  create -Name NAME -Workspace PATH -GatewayHost HOST -GatewayUrl URL -ModelId ID
         [-GatewayPort 443] [-Api openai-completions] [-ApiKeyEnv PI_GATEWAY_API_KEY]
         [-ProviderId gateway] [-KitArg KEY=VALUE]... [-DryRun] [-Yes]
  doctor -Name NAME [-DryRun]
  allow-host -Name NAME HOST [-DryRun] [-Yes]
  rm -Name NAME [-DryRun] [-Yes]
  cleanup -Name NAME [-Machine MACHINE] [-Volume] [-SshConfig] [-DryRun] [-Yes]  (default machine: NAME)

Both --flag value and -Flag value forms are accepted.
Environment:
  SBX_BIN   path to the sbx executable (default: sbx)
  HC_BIN    path to the hc (herdr-core) executable (default: hc)
'@ | Write-Output
}

if (-not $Command) {
  Show-Usage
  exit 1
}

try {
  switch ($Command.ToLowerInvariant()) {
    'prepare' { Cmd-Prepare }
    'set-secret' { Cmd-SetSecret }
    'create' { Cmd-Create }
    'doctor' { Cmd-Doctor }
    'allow-host' { Cmd-AllowHost }
    'rm' { Cmd-Rm }
    'cleanup' { Cmd-Cleanup }
    '-h' { Show-Usage }
    '--help' { Show-Usage }
    'help' { Show-Usage }
    default { Fail "unknown command: $Command" }
  }
} catch {
  [Console]::Error.WriteLine("pi-sbx: $($_.Exception.Message)")
  exit 1
}
