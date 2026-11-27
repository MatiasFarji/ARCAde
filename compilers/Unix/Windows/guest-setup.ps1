param(
    [ValidateSet('native', 'x64', 'arm64', 'universal')]
    [string]$Architecture = 'native'
)

$ErrorActionPreference = 'Stop'
$source = Join-Path $env:TEMP ('arcade-setup-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $source | Out-Null
try {
    & tar.exe -xf (Join-Path $PSScriptRoot 'setup.tar') -C $source
    if ($LASTEXITCODE -ne 0) {
        throw 'No se pudo extraer el setup en Windows.'
    }

    $setup = Join-Path $source 'compilers\Windows\Windows\setup.ps1'
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    $options = @{
        FilePath = Join-Path $PSHOME 'powershell.exe'
        ArgumentList = "-NoProfile -ExecutionPolicy Bypass -File `"$setup`""
        Wait = $true
        PassThru = $true
    }
    if (!$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        $options.Verb = 'RunAs'
    } else {
        $options.NoNewWindow = $true
    }
    $native = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
    $targets = switch ($Architecture) {
        'native' { $native }
        'universal' { 'arm64'; 'x64' }
        default { $Architecture }
    }
    if ($targets -contains 'arm64' -and $native -ne 'arm64') {
        throw 'Para preparar ARM64 o universal usá una VM de Windows ARM64.'
    }
    foreach ($target in $targets) {
        $directory = if ($target -eq $native) { 'flutter' } else { "flutter-$target" }
        $flutter = Join-Path $env:LOCALAPPDATA "ARCAdeDev\$directory"
        $options.ArgumentList = "-NoProfile -ExecutionPolicy Bypass -File `"$setup`" -TargetArchitecture $target -FlutterDirectory `"$flutter`""
        $process = Start-Process @options
        if ($process.ExitCode -ne 0) {
            throw "El setup de Windows $target terminó con código $($process.ExitCode)."
        }
        if (!(Test-Path -LiteralPath (Join-Path $flutter 'bin\cache\dart-sdk\bin\dart.exe') -PathType Leaf)) {
            throw "Flutter $target no quedó instalado para el usuario de compilación."
        }
    }
    New-Item -ItemType File -Path (Join-Path $PSScriptRoot 'setup-complete') | Out-Null
} catch {
    Set-Content -LiteralPath (Join-Path $PSScriptRoot 'setup-error') -Encoding UTF8 -Value $_.Exception.Message
    throw
} finally {
    Remove-Item -LiteralPath $source -Recurse -Force
}
