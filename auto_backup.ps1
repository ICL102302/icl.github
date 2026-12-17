# 홈페이지 자동 백업
#  - 관리자 페이지(admin.html)에서 GitHub에 저장한 내용을 USB의 icl.github 로 받아오고
#  - 마지막 백업 이후 바뀐 것이 있으면 icl.website 에 백업합니다 (git_push_backup 과 같은 방식).
#  - 관리 자료(icl.admin)도 바뀐 파일만 백업합니다.
#  - 시약 앱 자료를 깃허브에서 받아 icl.chemical 에 백업합니다 (icl_chemical.ps1).
#  - 작업 스케줄러가 하루에 한 번(매일 12:00, 그 시간에 PC가 꺼져 있었으면 켜진 뒤 바로) 조용히 실행합니다.
#    (auto_backup_launcher.ps1 이 USB를 찾아 이 파일을 실행합니다)
#  - 드라이브를 찾는 방법은 icl_common.ps1 에 있습니다.

. "$PSScriptRoot\icl_common.ps1"
$noticeFile = "$repoPath\.git\icl_last_notice"    # 같은 경고를 매일 반복해서 쓰지 않기 위한 기록

function Log($text) { Add-Content -Path $logFile -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') [자동] $text" }
function ReadFile($p) { if (Test-Path $p) { (Get-Content $p -Raw).Trim() } else { "" } }
function NoticeOnce($key, $text) {
    if ((ReadFile $noticeFile) -ne $key) { Log $text; Set-Content -Path $noticeFile -Value $key }
}

Set-Location -Path $repoPath
$ErrorActionPreference = 'Continue'
$failed = $false

$check = "$(git rev-parse HEAD 2>&1)".Trim()
$gitOk = ($LASTEXITCODE -eq 0)
if (-not $gitOk) {
    NoticeOnce "git-error-$repoPath" "git이 $repoPath 폴더를 쓰지 못해 홈페이지 백업을 하지 못했습니다. install_auto_backup.bat 을 한 번 실행하세요: $check"
    $failed = $true
}

# 1. GitHub 에 새 내용이 있는지 확인
if ($gitOk) { git fetch --quiet origin main 2>$null }
if ($gitOk -and $LASTEXITCODE -eq 0) {
    $head   = "$(git rev-parse HEAD)".Trim()
    $remote = "$(git rev-parse origin/main)".Trim()
    if ($head -ne $remote) {
        $base = "$(git merge-base HEAD origin/main)".Trim()
        if ($base -eq $head) {
            # 관리자 페이지에서 저장한 새 내용 → 받아오기
            # 고친 파일이 GitHub의 새 내용과 똑같으면(새 백업 프로그램을 USB에 먼저 넣어 둔 경우) 고친 것으로 치지 않음
            git diff --name-only HEAD 2>$null | ForEach-Object {
                git diff --quiet origin/main -- "$_" 2>$null
                if ($LASTEXITCODE -eq 0) { git checkout --quiet HEAD -- "$_" 2>$null }
            }
            $dirty = @(git status --porcelain --untracked-files=no)
            if ($dirty.Count -gt 0) {
                NoticeOnce "dirty-$remote" ("GitHub에 새 내용이 있지만 이 PC에서 고치고 있는 파일이 있어 받아오지 않았습니다. " +
                    "고친 파일을 커밋한 뒤 git pushbackup 을 실행하세요: " + (($dirty | ForEach-Object { "$_".Trim() }) -join ', '))
            } else {
                $out = git pull --ff-only --quiet origin main 2>&1
                if ($LASTEXITCODE -eq 0) { Log "관리자 페이지에서 저장한 내용을 받았습니다 ($($head.Substring(0,7)) → $($remote.Substring(0,7)))" }
                else { NoticeOnce "pullfail-$remote" "GitHub 내용을 받지 못했습니다: $out" }
            }
        } elseif ($base -ne $remote) {
            NoticeOnce "diverged-$remote" "이 PC와 GitHub에 서로 다른 변경이 있습니다. git pushbackup 을 실행해 합쳐주세요."
        }
        # base == remote 이면 이 PC에만 있는 커밋(아직 안 올림) → git pushbackup 이 올림
    }
}

# 2. 마지막 백업 이후 바뀐 것이 있으면 백업
$root = Find-BackupRoot
if (-not $root) {
    NoticeOnce "no-backup-drive" "백업할 icl.website 폴더를 찾지 못했습니다. 백업 드라이브를 확인하세요."
    exit 1
}
$backupPath = Join-Path $root "icl.website"
$head = if ($gitOk) { "$(git rev-parse HEAD)".Trim() } else { "" }
if ($head -and $head -ne (ReadFile $marker)) {
    $missing = Get-MissingSiteFile
    if ($missing) {
        Log "백업을 멈췄습니다: $repoPath 에 $missing 이(가) 없습니다. 백업본은 그대로 두었습니다."
        $failed = $true
    } else {
        Robocopy $repoPath $backupPath /MIR /XD .git /R:2 /W:5 /NP /NFL /NDL /NJH "/LOG+:$logFile" | Out-Null
        if ($LASTEXITCODE -lt 8) {
            Set-Content -Path $marker -Value $head
            Log "$backupPath 백업 완료 (커밋 $($head.Substring(0,7)): $("$(git log -1 --format=%s)".Trim()))"
        } else {
            Log "백업 실패 (robocopy 오류 코드 $LASTEXITCODE). 백업 드라이브를 확인하세요."
            $failed = $true
        }
    }
}

# 3. 관리 자료(icl.admin) 백업
$result = Backup-Admin $root
if ($result -eq 'copied') { Log "관리 자료 백업 완료 ($(Join-Path $root 'icl.admin'))" }
elseif ($result -ne 'same') { Log "관리 자료 백업 실패: $result"; $failed = $true }

# 4. 시약 앱 자료(icl.chemical) 백업. 실패해도 위의 홈페이지 백업에는 영향이 없음
if (Test-Path -LiteralPath "$PSScriptRoot\icl_chemical.ps1") {
    try { . "$PSScriptRoot\icl_chemical.ps1"; $chem = Backup-Chemical $root } catch { $chem = @{ ok = $false; text = "$_" } }
    Log $(if ($chem.ok) { $chem.text } else { "시약 백업 확인 필요: $($chem.text)" })
    if (-not $chem.ok) { $failed = $true }
}

if ($failed) { exit 1 } else { exit 0 }
