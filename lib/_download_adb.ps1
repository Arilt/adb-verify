# _download_adb.ps1 - Download and install Android platform-tools (Windows).
# Called by _ensure_adb.bat when adb is not found anywhere.
# The Windows platform-tools package is architecture-neutral: it runs on
# x86_64 Windows and on ARM64 Windows via x64 emulation.

param(
    [Parameter(Mandatory = $true)]
    [string]$OutDir,

    [string]$ZipUrl = "https://dl.google.com/android/repository/platform-tools-latest-windows.zip"
)

$ErrorActionPreference = "Stop"

function Fail([string]$Message) {
    Write-Host ""
    Write-Host "[ERROR] $Message"
    Write-Host "[ERROR] Manual download: $ZipUrl"
    Write-Host "[ERROR] Extract the 'platform-tools' folder into: $OutDir"
    Write-Host "[ERROR] Alternatively set ADB_BIN to the full path of adb.exe and retry."
    exit 1
}

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    $tmp = Join-Path $env:TEMP ("adb-verify-pt-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    $zip = Join-Path $tmp "platform-tools.zip"

    Write-Host "[*] Downloading platform-tools (this may take a while) ..."
    Write-Host "[*] URL: $ZipUrl"
    try {
        Invoke-WebRequest -Uri $ZipUrl -OutFile $zip -UseBasicParsing -TimeoutSec 300
    } catch {
        Fail ("download failed: " + $_.Exception.Message)
    }
    if (-not (Test-Path $zip)) { Fail "downloaded file not found." }
    if ((Get-Item $zip).Length -lt 100000) { Fail "downloaded file is too small (likely an error page)." }

    Write-Host "[*] Extracting archive ..."
    try {
        Expand-Archive -Path $zip -DestinationPath $tmp -Force
    } catch {
        Fail ("extract failed: " + $_.Exception.Message)
    }

    $src = Join-Path $tmp "platform-tools"
    $exe = Join-Path $src "adb.exe"
    if (-not (Test-Path $exe)) { Fail "adb.exe not found inside the archive." }

    $parent = Split-Path -Parent $OutDir
    if (-not (Test-Path $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    if (Test-Path $OutDir) {
        Remove-Item -Recurse -Force $OutDir -ErrorAction SilentlyContinue
    }
    Copy-Item -Recurse -Force $src $OutDir

    $installed = Join-Path $OutDir "adb.exe"
    if (-not (Test-Path $installed)) { Fail "install failed: adb.exe missing after copy." }

    Write-Host "[OK] adb installed at: $installed"
    & $installed version | Select-Object -First 2
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
    exit 0
} catch {
    Fail ("unexpected error: " + $_.Exception.Message)
}
