# Desde la raiz del repo, en PowerShell como administrador:
# powershell.exe -ExecutionPolicy Bypass -File .\compilers\Windows\Windows\setup.ps1

[CmdletBinding()]
param(
    [string]$FlutterDirectory = (Join-Path $env:LOCALAPPDATA 'ARCAdeDev\flutter'),
    [string]$OAuthConfig,
    [ValidateSet('arm64', 'x64')]
    [string]$TargetArchitecture
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$flutterVersion = '3.50.1'
$architecture = switch ($TargetArchitecture) {
    'arm64' { 'ARM64' }
    'x64' { 'AMD64' }
    default { $env:PROCESSOR_ARCHITECTURE }
}
switch ($architecture) {
    'ARM64' { $target = 'arm64'; $cppToolset = 'Microsoft.VisualStudio.Component.VC.Tools.ARM64'; $atl = 'Microsoft.VisualStudio.Component.VC.ATL.ARM64' }
    'AMD64' { $target = 'x64'; $cppToolset = 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64'; $atl = 'Microsoft.VisualStudio.Component.VC.ATLMFC' }
    default { throw 'Abri PowerShell nativo de Windows ARM64 o x64.' }
}

function Update-ProcessPath {
    $paths = @(
        $env:Path
        [Environment]::GetEnvironmentVariable('Path', 'Machine')
        [Environment]::GetEnvironmentVariable('Path', 'User')
    )
    $env:Path = ($paths | Where-Object { $_ }) -join ';'
}

function Invoke-Checked {
    param([string]$Program, [string[]]$Arguments)
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Program termino con codigo $LASTEXITCODE."
    }
}

function Install-WinGetPackage {
    param([string]$Package, [string[]]$Options = @())
    Invoke-Checked -Program $winget.Source -Arguments (@(
        'install', '--id', $Package, '--exact', '--source', 'winget',
        '--accept-package-agreements', '--accept-source-agreements'
    ) + $Options)
}

$developerModeKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock'
$developerModeValue = 'AllowDevelopmentWithoutDevLicense'
$developerMode = Get-ItemProperty -LiteralPath $developerModeKey -ErrorAction SilentlyContinue
if ($developerMode.$developerModeValue -ne 1) {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (!$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Para activar el Modo de desarrollador, abri PowerShell con Ejecutar como administrador y volve a ejecutar setup.ps1.'
    }
    Write-Host 'Activando el Modo de desarrollador para los enlaces simbolicos de Flutter...'
    Invoke-Checked -Program 'reg.exe' -Arguments @(
        'add', 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock',
        '/v', $developerModeValue, '/t', 'REG_DWORD', '/d', '1', '/f'
    )
}

Update-ProcessPath
$winget = Get-Command winget.exe -ErrorAction SilentlyContinue
if (!$winget) {
    Write-Host 'Instalando WinGet con el modulo oficial de Microsoft...'
    Install-Module Microsoft.WinGet.Client -Repository PSGallery -Scope CurrentUser -Force
    Import-Module Microsoft.WinGet.Client
    Repair-WinGetPackageManager -Force -Latest
    Update-ProcessPath
    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
    if (!$winget) {
        throw 'WinGet todavia no esta disponible. Cerra sesion en Windows, volve a entrar y ejecuta este script otra vez.'
    }
}

if (!(Get-Command git.exe -ErrorAction SilentlyContinue)) {
    Install-WinGetPackage -Package 'Git.Git'
    Update-ProcessPath
}
$git = (Get-Command git.exe).Source

$programFiles = ${env:ProgramFiles(x86)}
if (!$programFiles) { $programFiles = $env:ProgramFiles }
$vsInstaller = Join-Path $programFiles 'Microsoft Visual Studio\Installer'
$vswhere = Join-Path $vsInstaller 'vswhere.exe'
$workload = 'Microsoft.VisualStudio.Workload.NativeDesktop'
$toolchain = @()
if (Test-Path -LiteralPath $vswhere) {
    $toolchain = @(& $vswhere -latest -products '*' -requires $workload $cppToolset $atl -property installationPath)
}
if (!$toolchain) {
    $existing = @()
    if (Test-Path -LiteralPath $vswhere) {
        $existing = @(& $vswhere -latest -products '*' -property installationPath)
    }
    if ($existing) {
        $options = 'modify --installPath "{0}" --passive --norestart --add {1} --add {2} --add {3} --includeRecommended' -f $existing[0], $workload, $cppToolset, $atl
        $result = Start-Process -FilePath (Join-Path $vsInstaller 'setup.exe') -ArgumentList $options -Wait -PassThru
        if ($result.ExitCode -eq 3010) {
            throw 'Visual Studio requiere reiniciar Windows. Reinicia y vuelve a ejecutar este script.'
        }
        if ($result.ExitCode -ne 0) { throw "Visual Studio Installer termino con codigo $($result.ExitCode)." }
    } else {
        Install-WinGetPackage -Package 'Microsoft.VisualStudio.2022.Community' -Options @(
            '--override', "--passive --wait --norestart --add $workload --add $cppToolset --add $atl --includeRecommended"
        )
    }
    if (!(Test-Path -LiteralPath $vswhere) -or
        !(@(& $vswhere -latest -products '*' -requires $workload $cppToolset $atl -property installationPath))) {
        throw "Visual Studio todavia no informa que el toolchain C++ $target esta listo. Revisa Visual Studio Installer y reinicia si lo solicita."
    }
}

$inno = @(
    $env:ARCADE_ISCC
    (Join-Path $programFiles 'Inno Setup 6\ISCC.exe')
    (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe')
) | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) } | Select-Object -First 1
if (!$inno) {
    Install-WinGetPackage -Package 'JRSoftware.InnoSetup' -Options @('--version', '6.7.3')
}

$FlutterDirectory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($FlutterDirectory)
$flutterBin = Join-Path $FlutterDirectory 'bin'
$flutter = Join-Path $flutterBin 'flutter.bat'
if (!(Test-Path -LiteralPath $flutter -PathType Leaf)) {
    if (Test-Path -LiteralPath $FlutterDirectory) {
        throw "El destino $FlutterDirectory existe, pero no contiene Flutter. Usa -FlutterDirectory con otro destino."
    }
    New-Item -ItemType Directory -Path (Split-Path -Parent $FlutterDirectory) -Force | Out-Null
    Invoke-Checked -Program $git -Arguments @(
        'clone', '--depth', '1', '--branch', $flutterVersion,
        'https://github.com/flutter/flutter.git', $FlutterDirectory
    )
}

$env:Path = "$flutterBin;$env:Path"
if ($TargetArchitecture) { $env:FLUTTER_HOST_ARCH = $TargetArchitecture }
Invoke-Checked -Program $flutter -Arguments @('precache', '--windows')
Invoke-Checked -Program $flutter -Arguments @('doctor', '-v')

$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
if ($architecture -eq $env:PROCESSOR_ARCHITECTURE -and ($userPath -split ';') -notcontains $flutterBin) {
    $newPath = (@($flutterBin, $userPath) | Where-Object { $_ }) -join ';'
    [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')
}

$oauthDestination = Join-Path $repo 'apps\arcade\config\google-oauth-desktop.json'
if ($OAuthConfig) {
    if (Test-Path -LiteralPath $oauthDestination) {
        Write-Host 'Se conserva la configuracion OAuth que ya existe en el repo.'
    } else {
        Copy-Item -LiteralPath $OAuthConfig -Destination $oauthDestination
    }
}
if (!(Test-Path -LiteralPath $oauthDestination -PathType Leaf)) {
    Write-Warning 'Copia apps\arcade\config\google-oauth-desktop.json desde tu Mac antes de compilar.'
}

Write-Host "Abri una terminal nueva para usar el PATH actualizado. Desde la raiz del repo ejecuta:"
Write-Host "powershell.exe -ExecutionPolicy Bypass -File .\compilers\Windows\Windows\build.ps1 $target"
