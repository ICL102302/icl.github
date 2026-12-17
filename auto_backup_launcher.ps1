# USB를 찾아 자동 백업(auto_backup.ps1)을 실행합니다.
# install_auto_backup.bat 이 이 파일을 컴퓨터(%LOCALAPPDATA%\ICL-Backup)에 복사하고, 작업 스케줄러가 매일 실행합니다.
$log = "$PSScriptRoot\launcher_log.txt"

function Get-DriveRoots {
    [System.IO.DriveInfo]::GetDrives() |
        Where-Object { ($_.DriveType -eq 'Fixed' -or $_.DriveType -eq 'Removable') -and $_.IsReady } |
        ForEach-Object { $_.RootDirectory.FullName }
}

$repo = Get-DriveRoots | ForEach-Object { Join-Path $_ "icl.github" } |
    Where-Object { (Test-Path -LiteralPath "$_\.git") -and (Test-Path -LiteralPath "$_\auto_backup.ps1") -and (Test-Path -LiteralPath "$_\icl_common.ps1") } |
    Select-Object -First 1
$now = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
if (-not $repo) {
    Add-Content -Path $log -Encoding UTF8 -Value "$now 홈페이지 USB(icl.github)를 찾지 못해 백업하지 못했습니다."
    exit 1
}
& "$repo\auto_backup.ps1"
$code = $LASTEXITCODE
$text = if ($code -eq 0) { "정상" } else { "확인 필요, USB의 backup_log.txt 를 보세요" }
Add-Content -Path $log -Encoding UTF8 -Value "$now $repo 자동 백업 실행 ($text)"
exit $code
