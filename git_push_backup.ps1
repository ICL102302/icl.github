# GitHub에서 받기 → 올리기 → 백업 (git pushbackup 또는 git_push_backup.bat 으로 실행)
# 드라이브를 찾는 방법은 icl_common.ps1 에 있습니다.
. "$PSScriptRoot\icl_common.ps1"
$failed = $false

function Log($text) { Add-Content -Path $logFile -Value $text }

# 로그 기록 시작 (예전 기록은 지우지 않고 아래에 덧붙입니다)
Log ""
Log "$(Get-Date) - Sync started"

# Git 저장소로 이동
Set-Location -Path $repoPath
$ErrorActionPreference = 'Continue'

# 1. 관리자 페이지(admin.html)에서 저장한 내용을 먼저 받아오기
git pull --ff-only origin main 2>&1 | ForEach-Object { Log "$_" }
if ($LASTEXITCODE -ne 0) {
    Write-Host "GitHub의 최신 내용을 받지 못했습니다. backup_log.txt 를 확인하세요." -ForegroundColor Yellow
    $failed = $true
}

# 2. 이 PC에서 직접 고치고 커밋한 내용이 있으면 올리기 (예전과 같음)
git push origin main 2>&1 | ForEach-Object { Log "$_" }
if ($LASTEXITCODE -ne 0) {
    Write-Host "GitHub에 올리지 못했습니다. backup_log.txt 를 확인하세요." -ForegroundColor Yellow
    $failed = $true
}

# 3. 홈페이지 백업 (ROBOCOPY, 결과는 로그에 덧붙임)
$root = Find-BackupRoot
$missing = Get-MissingSiteFile
if (-not $root) {
    $message = "백업할 icl.website 폴더를 찾지 못했습니다. 백업 드라이브를 확인하세요."
    Log $message; Write-Host $message -ForegroundColor Yellow
    $failed = $true
} elseif ($missing) {
    $message = "백업을 멈췄습니다: $repoPath 에 $missing 이(가) 없습니다. 백업본은 그대로 두었습니다."
    Log $message; Write-Host $message -ForegroundColor Yellow
    $failed = $true
} else {
    $backupPath = Join-Path $root "icl.website"
    Robocopy $repoPath $backupPath /MIR /XD .git /R:2 /W:5 /NP /NFL /NDL "/LOG+:$logFile" | Out-Null
    if ($LASTEXITCODE -lt 8) {
        # 자동 백업(auto_backup.ps1)이 같은 내용을 다시 백업하지 않도록 기록
        $head = "$(git rev-parse HEAD 2>$null)".Trim()
        if ($head) { Set-Content -Path $marker -Value $head }
        Log "$(Get-Date) - Backup Completed ($backupPath)"
    } else {
        Log "홈페이지 백업 실패 (robocopy 오류 코드 $LASTEXITCODE)"
        Write-Host "$backupPath 백업에 실패했습니다. 백업 드라이브를 확인하세요." -ForegroundColor Yellow
        $failed = $true
    }
}

# 4. 관리 자료(icl.admin) 백업
if ($root) {
    $result = Backup-Admin $root
    if ($result -eq 'copied') { Log "관리 자료 백업 완료 ($(Join-Path $root 'icl.admin'))" }
    elseif ($result -ne 'same') {
        Log "관리 자료 백업 실패: $result"
        Write-Host "관리 자료 백업에 실패했습니다: $result" -ForegroundColor Yellow
        $failed = $true
    }
}

# 5. 시약 앱 자료(icl.chemical) 백업
if ($root -and (Test-Path -LiteralPath "$PSScriptRoot\icl_chemical.ps1")) {
    Write-Host "시약 앱 자료를 백업하고 있습니다..."
    try { . "$PSScriptRoot\icl_chemical.ps1"; $chem = Backup-Chemical $root } catch { $chem = @{ ok = $false; text = "$_" } }
    Log $chem.text
    if ($chem.ok) { Write-Host $chem.text }
    else { Write-Host "시약 백업을 확인하세요: $($chem.text)" -ForegroundColor Yellow; $failed = $true }
}

# 콘솔에 완료 메시지 출력
if ($failed) {
    Write-Host "마치지 못한 작업이 있습니다. 위 메시지를 확인하세요. (details: backup_log.txt)" -ForegroundColor Yellow
    exit 1
}
Write-Host "Pull, push and backup have completed. (details: backup_log.txt)"
exit 0
