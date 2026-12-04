# _download_scrcpy.ps1 - Download and install the latest Windows scrcpy (64-bit).
# Called by cast.bat when scrcpy.exe is missing.
# Installs into a standalone folder (default: <project root>\scrcpy),
# separated from platform-tools so adb auto-download never overwrites it.

param(
    [Parameter(Mandatory = $true)]
    [string]$OutDir,

    [string]$ZipUrl = ""
)

$ErrorActionPreference = "Stop"
$ApiLatest = "https://api.github.com/repos/Genymobile/scrcpy/releases/latest"

function Fail([string]$Message) {
    Write-Host ""
    Write-Host "[ERROR] $Message"
    Write-Host "[ERROR] Manual download: https://github.com/Genymobile/scrcpy/releases/latest"
    Write-Host "[ERROR] Extract the 'scrcpy-win64-vX.Y.Z.zip' contents into: $OutDir"
    exit 1
}

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $headers = @{ "User-Agent" = "adb-verify" }

    if ([string]::IsNullOrWhiteSpace($ZipUrl)) {
        Write-Host "[*] Querying latest scrcpy release ..."
        try {
            $rel = Invoke-RestMethod -Uri $ApiLatest -UseBasicParsing -TimeoutSec 60 -Headers $headers
            $asset = $rel.assets | Where-Object { $_.name -like "scrcpy-win64-*.zip" } | Select-Object -First 1
            if ($null -eq $asset) { throw "win64 asset not found in latest release" }
            $ZipUrl = $asset.browser_download_url
            Write-Host "[*] Latest version: $($rel.tag_name)"
        } catch {
            Fail ("could not resolve latest release: " + $_.Exception.Message)
        }
    }

    $tmp = Join-Path $env:TEMP ("adb-verify-scrcpy-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    $zip = Join-Path $tmp "scrcpy.zip"

    Write-Host "[*] Downloading scrcpy (this may take a while) ..."
    Write-Host "[*] URL: $ZipUrl"
    try {
        Invoke-WebRequest -Uri $ZipUrl -OutFile $zip -UseBasicParsing -TimeoutSec 300 -Headers $headers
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

    $exe = Get-ChildItem -Path $tmp -Recurse -Filter "scrcpy.exe" | Select-Object -First 1
    if ($null -eq $exe) { Fail "scrcpy.exe not found inside the archive." }
    $src = $exe.Directory.FullName

    if (-not (Test-Path $OutDir)) {
        New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
    }
    Copy-Item -Path (Join-Path $src "*") -Destination $OutDir -Recurse -Force

    $installed = Join-Path $OutDir "scrcpy.exe"
    if (-not (Test-Path $installed)) { Fail "install failed: scrcpy.exe missing after copy." }

    Write-Host "[OK] scrcpy installed at: $installed"
    & $installed --version | Select-Object -First 1
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
    exit 0
} catch {
    Fail ("unexpected error: " + $_.Exception.Message)
}
