#!/usr/bin/env pwsh
# One entry point for the current compiler on Windows (T108): resolves the self-hosted compiler,
# rebuilds it when a file under src/ is newer (the rule scripts/check-fixture.sh uses), and fills
# the ROOT, ARCH, OS and --json arguments the query commands want, so this works as written:
#
#   scripts/neper.ps1 context-file lib/e/crypto/hash.e --symbol e.crypto.hash.sha256
#   scripts/neper.ps1 uses-file lib/e/crypto/hash.e --symbol e.crypto.hash.sha256
#   scripts/neper.ps1 check-file lib/e/crypto/hash.e
#
# Any other compiler command is passed through unchanged. NEPER_COMPILER names a compiler
# already built and skips the rebuild.
$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent $PSScriptRoot
$arch = 'x64'
$os = 'windows'
$exe = '.exe'
if ($IsMacOS) {
    $os = 'macos'
    $exe = ''
    if ($env:NEPER_COMPILER) { $compiler = $env:NEPER_COMPILER } else { throw 'set NEPER_COMPILER to a compiler built on this Mac' }
    if ((uname -m) -eq 'arm64') { $arch = 'aarch64' }
} elseif ($IsLinux) {
    $os = 'linux'
    $exe = ''
}
if (-not $env:NEPER_COMPILER -and $os -ne 'macos') {
    $bootstrap = Join-Path $repo "build/$os/neper$exe"
    $compiler = Join-Path $repo "build/$os/neper-try$exe"
    $newest = $null
    if (Test-Path $compiler) {
        $stamp = (Get-Item $compiler).LastWriteTime
        $newest = Get-ChildItem -Path (Join-Path $repo 'src') -Recurse -Filter '*.e' |
            Where-Object { $_.LastWriteTime -gt $stamp } | Select-Object -First 1
    }
    if (-not (Test-Path $compiler) -or $newest) {
        Write-Host "building the self-hosted compiler ($os)..."
        if (-not (Test-Path $bootstrap)) { & (Join-Path $repo 'scripts/build-bootstrap.ps1') | Out-Null }
        & $bootstrap build (Join-Path $repo 'src/main.e') --arena 1g --output $compiler *> (Join-Path $repo 'build/neper-build.log')
        if ($LASTEXITCODE -ne 0) { throw 'the compiler did not build; see build/neper-build.log' }
    }
}

if ($args.Count -lt 1) { throw 'usage: scripts/neper.ps1 <command> [arguments]' }
$command = $args[0]
$rest = @()
if ($args.Count -gt 1) { $rest = $args[1..($args.Count - 1)] }
$queryCommands = @('context-file', 'uses-file', 'explain-file', 'check-file', 'test-impact-file', 'query-batch',
    'plan-rename-file', 'plan-add-parameter-file', 'plan-change-signature-file', 'plan-replace-expression-file')
if ($queryCommands -contains $command) {
    if ($rest.Count -lt 1) { throw "$command needs a file argument" }
    $path = $rest[0]
    $extra = @()
    if ($rest.Count -gt 1) { $extra = $rest[1..($rest.Count - 1)] }
    & $compiler $command $path $repo $arch $os '--json' @extra
} else {
    & $compiler $command @rest
}
exit $LASTEXITCODE
