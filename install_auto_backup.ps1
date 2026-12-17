# 자동 백업 설치 (새 컴퓨터로 바꾸거나 백업 프로그램을 고쳤을 때 한 번 실행) / 제거: install_auto_backup.ps1 -Remove
#  1) 새 백업 파일들을 커밋하고
#  2) 하루에 한 번 auto_backup 이 실행되도록 작업 스케줄러에 등록하고
#  3) git pushbackup 명령이 git_push_backup.ps1 을 쓰는지 확인한 뒤
#  4) git pushbackup 과 같은 방식으로 올리고 백업합니다.
param([switch]$Remove)

. "$PSScriptRoot\icl_common.ps1"
$launchDir = Join-Path $env:LOCALAPPDATA "ICL-Backup"    # USB를 찾아주는 작은 프로그램을 두는 곳
$taskName = "ICL Homepage Auto Backup"
$ErrorActionPreference = 'Continue'
function Step($msg) { Write-Host ""; Write-Host "== $msg" -ForegroundColor Cyan }

if ($Remove) {
    schtasks /Delete /TN $taskName /F
    Write-Host "자동 백업을 껐습니다. (git pushbackup 은 그대로 쓸 수 있습니다)" -ForegroundColor Green
    exit 0
}

Set-Location -Path $repoPath
$root = Find-BackupRoot
if (-not $root) {
    Write-Host "백업할 icl.website 폴더를 찾지 못했습니다. 내장 드라이브에 icl.website 라는 빈 폴더를 만든 뒤 다시 실행하세요. (아무것도 바뀌지 않았습니다)" -ForegroundColor Red
    exit 1
}
Write-Host "홈페이지 폴더: $repoPath"
Write-Host "백업할 곳: $(Join-Path $root 'icl.website'), $(Join-Path $root 'icl.admin')"

# USB 글자가 바뀌면 git이 처음 보는 폴더로 여겨 거부할 수 있음 → 직접 확인받고 등록
$check = "$(git rev-parse HEAD 2>&1)"
if ($LASTEXITCODE -ne 0) {
    Write-Host ""
    Write-Host "git이 이 폴더를 쓰지 못합니다:" -ForegroundColor Yellow
    Write-Host $check
    if ($check -notmatch 'dubious ownership') { exit 1 }
    $here = $repoPath.Replace('\', '/')
    $ans = Read-Host "$here 폴더를 믿을 수 있는 폴더로 git에 등록할까요? 이 폴더 하나만 등록합니다. (Y/N)"
    if ($ans -notmatch '^[Yy]') { Write-Host "등록하지 않아 설치를 멈췄습니다. (아무것도 바뀌지 않았습니다)"; exit 1 }
    git config --global --add safe.directory $here
}

Step "1/4 새 파일 커밋하기"
git pull --ff-only origin main
git add -- icl_common.ps1 icl_chemical.ps1 auto_backup.ps1 auto_backup_launcher.ps1 auto_backup.vbs install_auto_backup.ps1 install_auto_backup.bat uninstall_auto_backup.bat git_push_backup.ps1 git_push_backup.bat
git diff --cached --quiet
if ($LASTEXITCODE -ne 0) {
    git commit -m "$(Get-Date -Format 'yyMMdd') backup finds drives by folder name, icl.admin backup added"
} else { Write-Host "커밋할 것이 없습니다 (이미 커밋되어 있음)." }

Step "2/4 작업 스케줄러에 등록 (매일 12:00, 창 없이 실행)"
# USB 글자가 바뀌어도 실행되도록, USB를 찾아주는 파일 2개를 이 컴퓨터에 복사해 둠
New-Item -ItemType Directory -Path $launchDir -Force | Out-Null
Copy-Item -Path "$repoPath\auto_backup_launcher.ps1", "$repoPath\auto_backup.vbs" -Destination $launchDir -Force
try {
    $action  = New-ScheduledTaskAction -Execute "wscript.exe" -Argument "`"$launchDir\auto_backup.vbs`""
    $trigger = New-ScheduledTaskTrigger -Daily -At "12:00"
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Force -ErrorAction Stop | Out-Null
    Write-Host "등록했습니다."
} catch { Write-Host "등록하지 못했습니다: $_" -ForegroundColor Red; exit 1 }
try {   # 노트북 배터리일 때도 실행, 꺼져 있다 켜지면 놓친 실행을 바로 함
    $t = Get-ScheduledTask -TaskName $taskName -ErrorAction Stop
    $t.Settings.DisallowStartIfOnBatteries = $false
    $t.Settings.StopIfGoingOnBatteries = $false
    $t.Settings.StartWhenAvailable = $true
    Set-ScheduledTask -InputObject $t | Out-Null
} catch { }

Step "3/4 git pushbackup 명령 확인"
$alias = "$(git config --global --get alias.pushbackup)".Trim()
Write-Host "지금 설정: $(if ($alias) { $alias } else { '(없음)' })"
$want = "!powershell.exe -NoProfile -ExecutionPolicy Bypass -File git_push_backup.ps1"    # git이 홈페이지 폴더에서 실행하므로 드라이브 글자가 필요 없음
if ($alias -ne $want) {
    $ans = Read-Host "git pushbackup 이 드라이브 글자와 상관없이 git_push_backup.ps1 을 실행하도록 바꿀까요? (Y/N)"
    if ($ans -match '^[Yy]') {
        git config --global alias.pushbackup $want
        Write-Host "바꿨습니다."
    }
} else { Write-Host "그대로 쓰면 됩니다." }

Step "4/4 git pushbackup 과 같이 올리고 백업"
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$repoPath\git_push_backup.ps1"
$result = $LASTEXITCODE

Write-Host ""
if ($result -ne 0) {
    Write-Host "자동 백업은 등록했지만, 이번 올리기나 백업 중 마치지 못한 것이 있습니다. 위 메시지를 확인하세요." -ForegroundColor Red
    exit 1
}
Write-Host "완료했습니다. 관리자 페이지에서 저장한 내용은 매일 한 번(12:00, 그때 PC가 꺼져 있었으면 켜진 뒤) 백업됩니다." -ForegroundColor Green
Write-Host "바로 백업하려면 git_push_backup.bat 을 더블클릭하거나 git pushbackup 을 실행하세요."
Write-Host "기록은 $logFile 에 남습니다. 끄려면 uninstall_auto_backup.bat 을 실행하세요."
Write-Host "USB가 없어서 건너뛴 날은 $launchDir\launcher_log.txt 에 남습니다."
