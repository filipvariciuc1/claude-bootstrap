# New-PC setup: installs Git + GitHub CLI, signs in to GitHub, pulls the private claude-config repo.
$ErrorActionPreference = 'Stop'
function Refresh-Path { $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User') }
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { winget install -e --id Git.Git --accept-source-agreements --accept-package-agreements; Refresh-Path }
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { winget install -e --id GitHub.cli --accept-source-agreements --accept-package-agreements; Refresh-Path }
gh auth status 2>$null
if ($LASTEXITCODE -ne 0) {
  Write-Host 'Sign in to GitHub: copy the code below, open the link, paste it.'
  gh auth login --hostname github.com --git-protocol https --web
}
gh auth setup-git
$dest = 'C:\dev\claude-config'
if (Test-Path "$dest\.git") { git -C $dest pull --rebase -q } else { New-Item -ItemType Directory -Force C:\dev | Out-Null; gh repo clone filipvariciuc1/claude-config $dest }
powershell -ExecutionPolicy Bypass -File "$dest\sync.ps1" -Bootstrap
Write-Host 'READY: Claude memory, CLAUDE.md, skills and rules are installed.'
