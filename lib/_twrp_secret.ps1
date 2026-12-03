<#
_twrp_secret.ps1 - Password reader helper called by _twrp_common.bat.
Usage:
  powershell -File _twrp_secret.ps1 -Path <twrp_secret.json> -Out <tmpfile>
  powershell -File _twrp_secret.ps1 -Prompt -Out <tmpfile>

-Path   : read the "password" field from a json file
-Prompt : read hidden console input char by char ([Console]::ReadKey,
          immune to stdin redirection)
-Out    : write the password to this file (UTF-8 no BOM) so the bat can
          read it back with `set /p`
Exit 0 on success (password written), exit 1 when no password was read
(bat then falls back to plain `set /p`).

NOTE: keep this file ASCII-only for Windows PowerShell 5.1 compatibility.
#>
param(
    [string]$Path = "",
    [switch]$Prompt,
    [string]$Out = ""
)

$ErrorActionPreference = "Stop"
$value = ""

if ($Path -and (Test-Path -LiteralPath $Path)) {
    try {
        $j = Get-Content -Raw -Encoding UTF8 -LiteralPath $Path | ConvertFrom-Json
        if ($j.PSObject.Properties.Name -contains "password") {
            $value = [string]$j.password
        }
    } catch {
        $value = ""
    }
} elseif ($Prompt) {
    try {
        Write-Host "[*] Enter TWRP decrypt password (hidden, press Enter):"
        $sb = New-Object System.Text.StringBuilder
        while ($true) {
            $k = [Console]::ReadKey($true)
            if ($k.Key -eq [ConsoleKey]::Enter) { break }
            if ($k.Key -eq [ConsoleKey]::Backspace) {
                if ($sb.Length -gt 0) { [void]$sb.Length-- }
                continue
            }
            if ($k.KeyChar -ne [char]0) { [void]$sb.Append($k.KeyChar) }
        }
        Write-Host ""
        $value = $sb.ToString()
    } catch {
        $value = ""
    }
}

if ([string]::IsNullOrEmpty($value)) { exit 1 }

if ($Out) {
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Out, $value, $enc)
} else {
    Write-Output $value
}
exit 0
