# Claude setup + sync, one command for every PC, first time and every time after:
#   irm https://raw.githubusercontent.com/filipvariciuc1/claude-bootstrap/main/setup.ps1 | iex
# First time: installs Git + GitHub CLI, signs in to GitHub, clones the private claude-config repo, pulls only.
# After that: full sync (sends this PC's changes up, brings everyone else's down).
& {
  function Refresh-Path { $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User') }
  if (-not (Get-Command git -ErrorAction SilentlyContinue)) { winget install -e --id Git.Git --accept-source-agreements --accept-package-agreements; Refresh-Path }
  if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { winget install -e --id GitHub.cli --accept-source-agreements --accept-package-agreements; Refresh-Path }
  # cmd /c: Windows PowerShell 5.1 can turn a native tool's stderr into an error
  cmd /c "gh auth status >nul 2>&1"
  if ($LASTEXITCODE -ne 0) {
    Write-Host 'Sign in to GitHub: copy the code below, open the link, paste it.'
    gh auth login --hostname github.com --git-protocol https --web
    if ($LASTEXITCODE -ne 0) { Write-Host 'GitHub sign-in did not finish. Run the command again.'; return }
  }
  gh auth setup-git
  $dest = if ($env:CLAUDE_CONFIG_REPO) { $env:CLAUDE_CONFIG_REPO } else { 'C:\dev\claude-config' }
  if (Test-Path "$dest\.git") {
    # get the newest sync.ps1 first (only if clean; sync.ps1 itself commits and pulls)
    if (-not (git -C $dest status --porcelain)) { git -C $dest pull --rebase -q origin main }
    powershell -NoProfile -ExecutionPolicy Bypass -File "$dest\sync.ps1"
  } else {
    New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
    gh repo clone filipvariciuc1/claude-config $dest
    if ($LASTEXITCODE -ne 0) { Write-Host 'Could not download claude-config. Run the command again.'; return }
    powershell -NoProfile -ExecutionPolicy Bypass -File "$dest\sync.ps1" -Bootstrap
  }
  if ($LASTEXITCODE -ne 0) { Write-Host 'Sync hit a problem (see above).'; return }
  Write-Host 'READY: Claude memory, CLAUDE.md, skills, rules, hooks and mods are in place. Restart Claude to load them.'
}
