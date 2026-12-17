# 시약 앱 백업 (auto_backup.ps1 과 git_push_backup.ps1 이 홈페이지 백업 뒤에 부릅니다)
#  - 깃허브가 매일 새벽에 받아 둔 시약 자료를 USB의 icl.chemical 로 가져오고, 내장 드라이브의 icl.chemical 에 복사합니다.
#      data     시약 자료 (시약목록.xlsx, 병 사진, 되살리기용 자료)
#      program  시약 앱 프로그램 (MSDS 포함)
#      history  날짜별 시약 자료. 내장 드라이브에만 있음 (최근 30일치와 달마다 하나)
#  - 깃허브 주소와 로그인은 홈페이지 것을 그대로 씁니다. 저장소 이름이 바뀌면 아래 $chemRepo 를 고치세요.

$chemRepo = "icl-chemical-manager"
$chemPath = Join-Path $usbRoot "icl.chemical"       # 예: D:\icl.chemical

# 이 폴더의 git 명령. 로그인 창을 띄우지 않고, USB 폴더를 이 명령에서만 믿을 수 있는 폴더로 봄
function Chem-Git($folder) {
    $old = $env:GIT_TERMINAL_PROMPT, $env:GCM_INTERACTIVE
    $env:GIT_TERMINAL_PROMPT = '0'; $env:GCM_INTERACTIVE = 'never'
    try {
        $out = & git -c "safe.directory=$($folder.Replace('\', '/'))" -c core.autocrlf=false -c core.longpaths=true @args 2>&1
        return ("$($out -join ' ')" -replace '//[^/@\s]+@', '//').Trim()      # 주소에 든 로그인 정보는 기록하지 않음
    } finally { $env:GIT_TERMINAL_PROMPT, $env:GCM_INTERACTIVE = $old }
}

# 깃허브의 가지 하나를 폴더로 받아옴. 잘되면 빈 글자, 아니면 이유
function Get-ChemBranch($url, $branch, $folder) {
    $dir = $folder.Replace('\', '/')
    if (Test-Path -LiteralPath "$folder\.git") {
        $out = Chem-Git $folder -C $dir fetch --quiet origin $branch
        if ($LASTEXITCODE -ne 0) { return "깃허브에서 받지 못했습니다: $out" }
        $out = Chem-Git $folder -C $dir reset --hard --quiet FETCH_HEAD
        if ($LASTEXITCODE -ne 0) { return "$folder 를 새 내용으로 바꾸지 못했습니다(엑셀 파일이 열려 있으면 닫으세요): $out" }
    } else {
        if (Test-Path -LiteralPath $folder) { return "$folder 폴더가 이미 있는데 백업 폴더가 아닙니다. 이름을 바꾸거나 옮겨 주세요" }
        $out = Chem-Git $folder clone --quiet --single-branch --branch $branch $url $dir
        if ($LASTEXITCODE -ne 0) { return "깃허브에서 처음 받지 못했습니다: $out" }
    }
    return ""
}

# 받은 자료가 온전한지 확인. 온전하면 요약, 아니면 이유(글자)
function Read-ChemSummary($folder) {
    try { $s = Get-Content -LiteralPath "$folder\summary.json" -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json } catch { return "summary.json 을 읽지 못했습니다" }
    foreach ($f in 'data', 'files') {
        $hash = (Get-FileHash -LiteralPath "$folder\$f.json" -Algorithm SHA256 -ErrorAction SilentlyContinue).Hash
        if ("$hash".ToLower() -ne $s."${f}_sha256") { return "$f.json 이 깨졌습니다" }
    }
    if ($s.bottles -lt 1) { return "시약이 한 건도 없습니다" }
    return $s
}

# 날짜별 보관: 최근 30일치와 달마다 첫 번째 것만 남김
function Save-ChemHistory($folder, $history, $day) {
    $to = Join-Path $history $day
    if (-not (Test-Path -LiteralPath $to)) {
        New-Item -ItemType Directory -Path "$to.tmp" -Force | Out-Null
        foreach ($n in 'data.json', 'files.json', 'summary.json', '시약목록.xlsx') { Copy-Item -LiteralPath "$folder\$n" -Destination "$to.tmp" -Force -ErrorAction Stop }
        Rename-Item -LiteralPath "$to.tmp" -NewName $day -ErrorAction Stop
    }
    $days = @(Get-ChildItem -LiteralPath $history -Directory | Where-Object { $_.Name -match '^\d{4}-\d\d-\d\d$' } | Sort-Object Name)
    $keep = @($days | Select-Object -Last 30 | ForEach-Object { $_.Name }) + @($days | Group-Object { $_.Name.Substring(0, 7) } | ForEach-Object { $_.Group[0].Name })
    $days | Where-Object { $keep -notcontains $_.Name } | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force }
}

# 시약 백업 전체. 돌려주는 값: @{ ok = 성공했는지; text = 기록할 말 }
function Backup-Chemical($root) {
    $url = "$(& git -c "safe.directory=$($repoPath.Replace('\', '/'))" -C $repoPath remote get-url origin 2>$null)".Trim()
    if ($url -notmatch '[/:]icl\.github(\.git)?/?$') { return @{ ok = $false; text = "홈페이지 저장소 주소를 알 수 없습니다" } }
    $url = $url -replace 'icl\.github(\.git)?/?$', "$chemRepo.git"
    New-Item -ItemType Directory -Path $chemPath -Force | Out-Null

    $bad = Get-ChemBranch $url 'backup' "$chemPath\data"
    if ($bad) { return @{ ok = $false; text = $bad } }
    $s = Read-ChemSummary "$chemPath\data"
    if ($s -is [string]) { return @{ ok = $false; text = "받은 시약 자료가 이상해 복사하지 않았습니다: $s" } }
    $note = Get-ChemBranch $url 'main' "$chemPath\program"                   # 프로그램을 못 받아도 시약 자료는 이어서 백업
    if ($note) { $note = " / 프로그램 폴더: $note" }

    $to = Join-Path $root "icl.chemical"
    New-Item -ItemType Directory -Path "$to\history" -Force | Out-Null
    foreach ($n in 'data', 'program') {
        if (-not (Test-Path -LiteralPath "$chemPath\$n\.git")) { continue }
        Robocopy "$chemPath\$n" "$to\$n" /MIR /XD .git /R:2 /W:5 /NP /NFL /NDL /NJH /NJS | Out-Null
        if ($LASTEXITCODE -ge 8) { return @{ ok = $false; text = "$to\$n 복사 실패 (robocopy 오류 코드 $LASTEXITCODE)" } }
    }
    $copy = Read-ChemSummary "$to\data"
    if ($copy -is [string]) { return @{ ok = $false; text = "$to 에 복사한 자료가 이상합니다: $copy" } }
    try { Save-ChemHistory "$to\data" "$to\history" $s.saved_at.Substring(0, 10) } catch { return @{ ok = $false; text = "날짜별 보관 실패: $_" } }

    $text = "시약 백업 완료 ($chemPath, $to): $($s.saved_at) 자료, 시약 $($s.bottles)건, 사진 $($s.photos)장$note"
    if (([datetime]::ParseExact($s.saved_at, 'yyyy-MM-dd HH:mm', $null)) -lt (Get-Date).AddDays(-3)) {
        return @{ ok = $false; text = "$text / 그런데 3일 넘게 새 자료가 없습니다. 깃허브 Actions의 '시약 자료 백업'을 확인하세요" }
    }
    return @{ ok = (-not $note); text = $text }
}
