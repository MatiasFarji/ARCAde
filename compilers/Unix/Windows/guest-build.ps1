[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('x64', 'arm64', 'universal')]
    [string]$Architecture
)

$ErrorActionPreference = 'Stop'
$stage = $PSScriptRoot
$source = Join-Path $env:TEMP ('arcade-' + [Guid]::NewGuid().ToString('N'))
$targets = if ($Architecture -eq 'universal') { 'arm64', 'x64' } else { $Architecture }
$native = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
if ($targets -contains 'arm64' -and $native -ne 'arm64') {
    throw 'Para compilar ARM64 o universal usá una VM de Windows ARM64.'
}
if ($targets -contains 'x64' -and $native -eq 'arm64') {
    $dartX64 = Join-Path $env:LOCALAPPDATA 'ARCAdeDev\flutter-x64\bin\cache\dart-sdk\bin\dart.exe'
    if (!(Test-Path -LiteralPath $dartX64 -PathType Leaf)) {
        throw 'Falta Flutter x64 en esta VM. Ejecutá compilers/Unix/Windows/setup.sh x64 desde la Mac.'
    }
}

$drive = $null
New-Item -ItemType Directory -Path $source | Out-Null
try {
    & tar.exe -xf (Join-Path $stage 'source.tar') -C $source
    if ($LASTEXITCODE -ne 0) {
        throw 'No se pudo extraer el commit de ARCAde en Windows.'
    }

    # Keep MSBuild's intermediate paths below MAX_PATH.
    foreach ($letter in 'Z','Y','X','W','V','U','T','S','R','Q','P') {
        $candidate = "${letter}:"
        if (Get-PSDrive -Name $letter -ErrorAction SilentlyContinue) { continue }
        & subst.exe $candidate $source
        if ($LASTEXITCODE -eq 0) {
            $drive = $candidate
            break
        }
    }
    if (!$drive) {
        throw 'No se pudo asignar una unidad temporal para compilar con rutas cortas.'
    }

    $buildRoot = "$drive\"
    Write-Host "Ruta de compilación en Windows: $buildRoot"
    $build = Join-Path $buildRoot 'compilers\Windows\Windows\build.ps1'
    $originalPath = $env:Path
    $installers = foreach ($target in $targets) {
        $directory = if ($target -eq $native) { 'flutter' } else { "flutter-$target" }
        $flutterBin = Join-Path $env:LOCALAPPDATA "ARCAdeDev\$directory\bin"
        $flutter = Join-Path $flutterBin 'flutter.bat'
        if (Test-Path -LiteralPath $flutter -PathType Leaf) {
            $env:Path = "$flutterBin;$originalPath"
            $env:ARCADE_FLUTTER = $flutter
            $env:ARCADE_DART = Join-Path $flutterBin 'cache\dart-sdk\bin\dart.exe'
        }
        $env:FLUTTER_HOST_ARCH = $target
        & (Join-Path $PSHOME 'powershell.exe') -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $build $target | Out-Host
        if ($LASTEXITCODE -ne 0) {
            throw "El build de Windows $target terminó con código $LASTEXITCODE."
        }
        $targetInstallers = @(Get-ChildItem -LiteralPath (Join-Path $buildRoot 'dist\Windows') -File -Filter "ARCAde-*-windows-$target.exe")
        if ($targetInstallers.Count -ne 1 -or $targetInstallers[0].Length -eq 0) {
            throw "Se esperaba un instalador para Windows $target."
        }
        $targetInstallers[0]
    }
    $guestOutput = Join-Path $env:LOCALAPPDATA 'ARCAdeBuild\dist\Windows'
    New-Item -ItemType Directory -Path $guestOutput -Force | Out-Null
    foreach ($installer in $installers) {
        $guestInstaller = Join-Path $guestOutput $installer.Name
        Copy-Item -LiteralPath $installer.FullName -Destination $guestInstaller -Force
        Copy-Item -LiteralPath $guestInstaller -Destination $stage
        Write-Output "Instalador guardado en la VM: $guestInstaller"
    }
} finally {
    try {
        if ($drive) {
            # Remove MSBuild's intermediates while their paths are still short.
            Get-ChildItem -LiteralPath "$drive\" -Force |
                Remove-Item -Recurse -Force
        }
    } catch {
        Write-Warning "No se pudieron eliminar todos los archivos temporales de $source. $($_.Exception.Message)"
    } finally {
        if ($drive) {
            & subst.exe $drive /d
            if ($LASTEXITCODE -ne 0) {
                Write-Warning "No se pudo quitar la unidad temporal $drive."
            }
        }
        try {
            if ($drive) {
                if (!(Get-ChildItem -LiteralPath $source -Force | Select-Object -First 1)) {
                    Remove-Item -LiteralPath $source -Force
                }
            } else {
                Remove-Item -LiteralPath $source -Recurse -Force
            }
        } catch {
            Write-Warning "No se pudo quitar la carpeta temporal $source. $($_.Exception.Message)"
        }
    }
}
