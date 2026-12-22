# Claude setup + sync, one command for every PC, first time and every time after:
#   irm https://raw.githubusercontent.com/filipvariciuc1/claude-bootstrap/main/setup.ps1 | iex
# First time: installs Git + GitHub CLI + Node.js, links C:\Users\Filip to this account's folder if needed, signs in to GitHub, clones the private claude-config repo, pulls only.
# After that: full sync (sends this PC's changes up, brings everyone else's down).
# Every time: adds whatever is missing of Python, vault, routine-picker, astryx, REA and the routine viewer scripts. Safe to re-run.
# Vault secrets are locked to one Windows login, so they never travel: a new PC starts with an empty vault.
& {
  function Refresh-Path { $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User') + ';' + $env:Path }
  Refresh-Path   # this window may be older than what an earlier run installed
  # copies only if the target is missing, or older and different
  function Copy-Newer($from, $to) {
    if (-not (Test-Path $from)) { return }
    if (Test-Path $to) {
      if ((Get-Item $from).LastWriteTimeUtc -le (Get-Item $to).LastWriteTimeUtc) { return }
      if ((Get-FileHash $from).Hash -eq (Get-FileHash $to).Hash) { return }
    }
    New-Item -ItemType Directory -Force (Split-Path $to) | Out-Null
    Copy-Item $from $to -Force
  }
  $routineScripts = 'routine-watch.py','routine-dash.py'
  if (-not (Get-Command git -ErrorAction SilentlyContinue)) { winget install -e --id Git.Git --accept-source-agreements --accept-package-agreements; Refresh-Path }
  if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { winget install -e --id GitHub.cli --accept-source-agreements --accept-package-agreements; Refresh-Path }
  # The synced hooks run on Node and point at C:\Users\Filip. Without both, they block every shell command in Claude,
  # so a first-time setup stops here instead of switching them on; a PC that is already set up only gets the warning.
  $dest = if ($env:CLAUDE_CONFIG_REPO) { $env:CLAUDE_CONFIG_REPO } else { 'C:\dev\claude-config' }
  $firstTime = -not (Test-Path "$dest\.git")
  $problems = @()
  if (-not (Get-Command node -ErrorAction SilentlyContinue)) { winget install -e --id OpenJS.NodeJS.LTS --accept-source-agreements --accept-package-agreements; Refresh-Path }
  if (-not (Get-Command node -ErrorAction SilentlyContinue)) { $problems += 'Node.js did not install.' }
  $hookHome = 'C:\Users\Filip'
  if ($env:USERPROFILE -ne $hookHome) {
    if (-not (Test-Path $hookHome)) {
      Write-Host "Linking $hookHome to $env:USERPROFILE (Windows asks for admin approval)."
      try { Start-Process cmd -Verb RunAs -Wait -WindowStyle Hidden -ArgumentList "/c mklink /J `"$hookHome`" `"$env:USERPROFILE`"" -ErrorAction Stop } catch {}
    }
    $link = Get-Item $hookHome -Force -ErrorAction SilentlyContinue
    if (-not $link) { $problems += "The link $hookHome was not created (admin approval is needed)." }
    elseif (@($link.Target) -notcontains $env:USERPROFILE) { $problems += "$hookHome already exists and is not a link to $env:USERPROFILE." }
  }
  if ($problems) {
    $problems | ForEach-Object { Write-Host "PROBLEM: $_ Claude's hooks will not work without this." }
    if ($firstTime) { Write-Host 'Stopped before setting up Claude. Fix the above, then run the command again.'; return }
  }
  # cmd /c: Windows PowerShell 5.1 can turn a native tool's stderr into an error
  cmd /c "gh auth status >nul 2>&1"
  if ($LASTEXITCODE -ne 0) {
    Write-Host 'Sign in to GitHub: copy the code below, open the link, paste it.'
    gh auth login --hostname github.com --git-protocol https --web
    if ($LASTEXITCODE -ne 0) { Write-Host 'GitHub sign-in did not finish. Run the command again.'; return }
  }
  gh auth setup-git
  if (Test-Path "$dest\.git") {
    # get only the newest sync.ps1 first. Never a full pull here: sync.ps1 mirrors this PC over the repo folder before
    # it merges, so anything already pulled would be put back to this PC's old copy and pushed.
    if (-not (git -C $dest status --porcelain)) { git -C $dest fetch -q origin main; git -C $dest checkout -q origin/main -- sync.ps1 }
    # sync.ps1 commits, which fails on a PC where git has no name and email yet (set for this one repo only)
    if (-not (git -C $dest config user.email)) {
      $login = gh api user --jq .login; $id = gh api user --jq .id
      git -C $dest config user.name $login; git -C $dest config user.email "$id+$login@users.noreply.github.com"
    }
    # the routine viewer scripts live in .claude\tools, which sync.ps1 does not cover: this PC's newer copy goes up with the sync
    foreach ($n in $routineScripts) { Copy-Newer "$env:USERPROFILE\.claude\tools\$n" "$dest\claude-tools\$n" }
    powershell -NoProfile -ExecutionPolicy Bypass -File "$dest\sync.ps1"
  } else {
    New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
    gh repo clone filipvariciuc1/claude-config $dest
    if ($LASTEXITCODE -ne 0) { Write-Host 'Could not download claude-config. Run the command again.'; return }
    powershell -NoProfile -ExecutionPolicy Bypass -File "$dest\sync.ps1" -Bootstrap
  }
  if ($LASTEXITCODE -ne 0) { Write-Host 'Sync hit a problem (see above).'; return }

  # Tools the skills and mods use. Each step runs only if the tool is missing, and a failure never stops the rest.
  $missing = @()
  foreach ($n in $routineScripts) {
    Copy-Newer "$dest\claude-tools\$n" "$env:USERPROFILE\.claude\tools\$n"
    if (-not (Test-Path "$env:USERPROFILE\.claude\tools\$n")) { $missing += "$n (run this command once on the PC that has it, then again here)" }
  }
  # Windows has a fake python.exe that only opens the Store, and Claude's shell finds it before the real one. Turn it off
  # (same as Settings > App execution aliases). A Python really installed from the Store answers --version, so it stays.
  foreach ($n in 'python.exe','python3.exe') {
    $alias = Get-Item "$env:LOCALAPPDATA\Microsoft\WindowsApps\$n" -Force -ErrorAction SilentlyContinue
    if (-not $alias -or $alias.Length -ne 0) { continue }
    cmd /c "`"$($alias.FullName)`" --version >nul 2>&1"
    if ($LASTEXITCODE -ne 0) { Remove-Item $alias.FullName -Force -ErrorAction SilentlyContinue }
  }
  cmd /c "python --version >nul 2>&1"
  if ($LASTEXITCODE -ne 0) {
    winget install -e --id Python.Python.3.13 --accept-source-agreements --accept-package-agreements; Refresh-Path
    cmd /c "python --version >nul 2>&1"
    if ($LASTEXITCODE -ne 0) { $missing += 'Python' }
  }
  # vault and routine-picker come from the private tools repo; a tool folder that is already here is left alone
  $toolsDir = 'C:\dev\tools'
  $want = @('vault','routine-picker' | Where-Object { -not (Test-Path "$toolsDir\$_") })
  if ($want) {
    $tmp = Join-Path ([IO.Path]::GetTempPath()) "claude-tools-$PID"
    gh repo clone filipvariciuc1/tools $tmp -- --depth 1 -q
    foreach ($t in $want) {
      if (Test-Path "$tmp\$t") { New-Item -ItemType Directory -Force $toolsDir | Out-Null; Copy-Item "$tmp\$t" "$toolsDir\$t" -Recurse } else { $missing += $t }
    }
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
  }
  # lets Git Bash find it as plain "vault" (~/bin is on its PATH)
  $shim = "$env:USERPROFILE\bin\vault"
  if ((Test-Path "$toolsDir\vault\vault.py") -and -not (Test-Path $shim)) {
    New-Item -ItemType Directory -Force (Split-Path $shim) | Out-Null
    [IO.File]::WriteAllText($shim, "#!/bin/sh`nexec python `"$($toolsDir.Replace('\','/'))/vault/vault.py`" `"`$@`"`n")
  }
  # npm.cmd / rea.cmd, not npm / rea: the .ps1 versions are blocked by the default script policy
  if (-not (Get-Command astryx -ErrorAction SilentlyContinue)) {
    npm.cmd install -g --ignore-scripts '@astryxdesign/cli'
    if ($LASTEXITCODE -ne 0) { $missing += 'astryx' }
  }
  # REA: version pinned by skill reverse-engineer-anything. --no-skill keeps the synced skill from being replaced.
  $cj = "$env:USERPROFILE\.claude.json"
  if (-not ((Test-Path $cj) -and (Select-String -Path $cj -Pattern 'rea\.mjs|rea-agents@' -Quiet))) {
    npm.cmd install -g --ignore-scripts 'rea-agents@6.3.0'
    if ($LASTEXITCODE -eq 0) { rea.cmd setup --client claude_code --no-skill --yes | Out-Null }
    if ($LASTEXITCODE -ne 0) { $missing += 'REA' }
  }
  $missing | ForEach-Object { Write-Host "STILL MISSING: $_" }
  Write-Host 'READY: Claude memory, CLAUDE.md, skills, rules, hooks and mods are in place. Restart Claude to load them.'
}
