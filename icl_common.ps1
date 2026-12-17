# 백업 프로그램들이 함께 쓰는 설정
#  - 드라이브 글자(D:, G: 등)를 적어두지 않습니다. 이 파일이 있는 폴더가 홈페이지 폴더입니다.
#  - 백업할 곳은 icl.website 폴더가 있는 다른 드라이브를 찾아서 씁니다.
#  - 새 컴퓨터에서는 내장 드라이브에 빈 icl.website 폴더를 만들고 install_auto_backup.bat 을 실행하면 됩니다.

$repoPath  = $PSScriptRoot                          # 예: D:\icl.github
$usbRoot   = Split-Path $repoPath -Parent           # 예: D:\
$adminPath = Join-Path $usbRoot "icl.admin"         # 엑셀, 로고 원본
$logFile   = "$repoPath\backup_log.txt"
$marker    = "$repoPath\.git\icl_last_backup"       # 마지막으로 백업한 커밋

function Get-DriveRoots {
    [System.IO.DriveInfo]::GetDrives() |
        Where-Object { ($_.DriveType -eq 'Fixed' -or $_.DriveType -eq 'Removable') -and $_.IsReady } |
        ForEach-Object { $_.RootDirectory.FullName }
}

# icl.website 폴더가 있는 드라이브를 찾음. 홈페이지 백업이거나 빈 폴더일 때만 인정합니다.
function Find-BackupRoot {
    $found = @(Get-DriveRoots | Where-Object {
        $dir = Join-Path $_ "icl.website"
        ($_.TrimEnd('\', '/') -ne $usbRoot.TrimEnd('\', '/')) -and (Test-Path -LiteralPath $dir -PathType Container) -and
        ((Test-Path -LiteralPath "$dir\index.html") -or @(Get-ChildItem -LiteralPath $dir -Force).Count -eq 0)
    })
    $e = @($found | Where-Object { $_ -like 'E:*' })    # 여러 개면 지금까지 쓰던 E: 를 먼저
    if ($e.Count -gt 0) { return $e[0] }
    if ($found.Count -gt 0) { return $found[0] }
    return ""
}

# 홈페이지 폴더가 온전한지 확인 (잘못된 폴더로 백업본을 덮어쓰지 않기 위함). 빠진 것이 있으면 그 이름을 돌려줌
function Get-MissingSiteFile {
    foreach ($n in "index.html", "data\publications.json", ".git") {
        if (-not (Test-Path -LiteralPath "$repoPath\$n")) { return $n }
    }
    return ""
}

# 관리 자료(icl.admin) 백업. GitHub에는 없는 자료라, USB에서 지운 파일도 백업본에는 남겨둡니다.
# 결과: 'copied'(새로 복사함), 'same'(바뀐 것 없음), 그 외에는 실패 이유
function Backup-Admin($root) {
    if (-not (Test-Path -LiteralPath $adminPath -PathType Container)) { return "$adminPath 폴더가 없습니다" }
    Robocopy $adminPath (Join-Path $root "icl.admin") /E /XF '~$*' /R:2 /W:5 /NP /NFL /NDL /NJH /NJS | Out-Null
    $code = $LASTEXITCODE
    if ($code -ge 8) { return "robocopy 오류 코드 $code" }
    if ($code -band 1) { return 'copied' }
    return 'same'
}
