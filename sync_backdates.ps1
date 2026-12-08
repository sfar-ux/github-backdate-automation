<#
.SYNOPSIS
    Fetches your GitHub contribution calendar, finds dates with missing contributions,
    creates a GitHub repository if needed, and pushes natural-looking backdated commits
    (with random streaks, 1-2 day breaks every 8-15 days, and varied commit counts).
#>
param(
    [string]$RepoName = "activity-log",
    [ValidateSet("private", "public")]
    [string]$Visibility = "private",
    [string]$FromDate = (Get-Date).AddYears(-1).ToString("yyyy-MM-dd"),
    [string]$ToDate = (Get-Date).ToString("yyyy-MM-dd"),
    [switch]$IncludeDailyWorkflow = $true,
    [switch]$ResetHistory = $false
)

$ErrorActionPreference = "Stop"

function Get-NaturalCommitCount {
    $roll = Get-Random -Minimum 1 -Maximum 101
    if ($roll -le 40) { return (Get-Random -Minimum 1 -Maximum 3) }   # 1-2 commits (light)
    if ($roll -le 75) { return (Get-Random -Minimum 3 -Maximum 6) }   # 3-5 commits (medium)
    if ($roll -le 93) { return (Get-Random -Minimum 6 -Maximum 10) }  # 6-9 commits (high)
    return (Get-Random -Minimum 10 -Maximum 15)                      # 10-14 commits (peak day)
}

# 1. Verify GitHub CLI authentication
Write-Host "Checking GitHub CLI authentication..." -ForegroundColor Cyan
$prevPref = $ErrorActionPreference
$ErrorActionPreference = "Continue"
gh auth status 2>&1 | Out-Null
$authOk = ($LASTEXITCODE -eq 0)
$ErrorActionPreference = $prevPref

if (-not $authOk) {
    Write-Error "You are not logged in to GitHub CLI. Run 'gh auth login' in your terminal first, then re-run this script."
    exit 1
}

# 2. Get authenticated username and git email
$username = (gh api user --jq ".login").Trim()
$gitEmail = (git config --global user.email).Trim()
if ([string]::IsNullOrWhiteSpace($gitEmail)) {
    $gitEmail = (gh api user/emails --jq '.[0].email' 2>$null)
}
if ([string]::IsNullOrWhiteSpace($gitEmail)) {
    $gitEmail = "$username@users.noreply.github.com"
}

Write-Host "Authenticated as: $username ($gitEmail)" -ForegroundColor Green

# 3. Prepare local repository
$workDir = Join-Path $PSScriptRoot "repos\$RepoName"
if ($ResetHistory -and (Test-Path (Join-Path $workDir ".git"))) {
    Write-Host "Resetting local repository history for a clean regeneration..." -ForegroundColor Yellow
    Remove-Item -Path (Join-Path $workDir ".git") -Recurse -Force
}

if (-not (Test-Path $workDir)) {
    New-Item -ItemType Directory -Path $workDir -Force | Out-Null
}

Set-Location $workDir

if (-not (Test-Path (Join-Path $workDir ".git"))) {
    git init -b main | Out-Null
    git config user.name $username
    git config user.email $gitEmail
}

# 4. Fetch contribution calendar via GitHub GraphQL API
$fromIso = "${FromDate}T00:00:00Z"
$toIso   = "${ToDate}T23:59:59Z"

$query = @'
query($login: String!, $from: DateTime!, $to: DateTime!) {
  user(login: $login) {
    contributionsCollection(from: $from, to: $to) {
      contributionCalendar {
        totalContributions
        weeks {
          contributionDays {
            date
            contributionCount
          }
        }
      }
    }
  }
}
'@

Write-Host "Fetching contribution calendar from $FromDate to $ToDate..." -ForegroundColor Cyan
$jsonRaw = gh api graphql -f query="$query" -f login="$username" -f from="$fromIso" -f to="$toIso"
if ($LASTEXITCODE -ne 0) {
    Write-Error "Failed to fetch contribution calendar from GitHub GraphQL API."
    exit 1
}

$data = $jsonRaw | ConvertFrom-Json
$weeks = $data.data.user.contributionsCollection.contributionCalendar.weeks
$candidateDays = @()

foreach ($week in $weeks) {
    foreach ($day in $week.contributionDays) {
        # When ResetHistory is set, regenerate across the full range; otherwise only fill 0-contribution days
        if ($ResetHistory -or ($day.contributionCount -eq 0)) {
            $candidateDays += $day
        }
    }
}

Write-Host "Evaluating $($candidateDays.Count) candidate day(s)..." -ForegroundColor Yellow

# Create README if missing (or commit it on fresh repo)
$readmePath = Join-Path $workDir "README.md"
"# $RepoName`n`nContribution log for $username." | Set-Content -Path $readmePath -Encoding UTF8
git add README.md
$prevPref = $ErrorActionPreference
$ErrorActionPreference = "Continue"
git commit -m "chore: initialize repository" 2>$null | Out-Null
$ErrorActionPreference = $prevPref

# Optional: add GitHub Actions workflow for natural daily future updates
if ($IncludeDailyWorkflow) {
    $workflowDir = Join-Path $workDir ".github\workflows"
    New-Item -ItemType Directory -Path $workflowDir -Force | Out-Null
    $workflowPath = Join-Path $workflowDir "daily-update.yml"
    $workflowContent = @"
name: Daily Update

on:
  schedule:
    - cron: "0 12 * * *"
  workflow_dispatch:

permissions:
  contents: write

jobs:
  commit:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Make natural daily commits
        run: |
          # Randomly skip ~15% of days so the graph looks natural
          if [ `$((RANDOM % 100)) -lt 15 ]; then
            echo "Skipping today naturally."
            exit 0
          fi
          git config user.name "$username"
          git config user.email "$gitEmail"
          COUNT=`$(( (RANDOM % 4) + 1 ))
          for i in `$(seq 1 `$COUNT); do
            git commit --allow-empty -m "chore: update `$(date -u +%Y-%m-%d) #`$i"
          done
          git push
"@
    $workflowContent | Set-Content -Path $workflowPath -Encoding UTF8
    git add ".github/workflows/daily-update.yml"
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    git commit -m "ci: add natural daily contribution workflow" 2>$null | Out-Null
    $ErrorActionPreference = $prevPref
}

# 5. Create natural-looking backdated commits (streaks of 6-12 days, 2-3 day breaks, weekend/random skips, varied intensity)
$streakRemaining = Get-Random -Minimum 6 -Maximum 13
$skipRemaining = 0
$activeDaysCount = 0
$skippedDaysCount = 0

if ($candidateDays.Count -gt 0) {
    Write-Host "Creating natural-looking backdated commits..." -ForegroundColor Cyan
    foreach ($day in $candidateDays) {
        if ($skipRemaining -gt 0) {
            $skipRemaining--
            $skippedDaysCount++
            continue
        }

        $dt = [datetime]::ParseExact($day.date, "yyyy-MM-dd", $null)
        $isWeekend = ($dt.DayOfWeek -eq [System.DayOfWeek]::Saturday -or $dt.DayOfWeek -eq [System.DayOfWeek]::Sunday)

        # Occasional random weekend skip (40% chance) or weekday skip (10% chance)
        $skipChance = if ($isWeekend) { 40 } else { 10 }
        if ((Get-Random -Minimum 1 -Maximum 101) -le $skipChance) {
            $skippedDaysCount++
            continue
        }

        $countToday = Get-NaturalCommitCount
        $activeDaysCount++

        # Generate random sorted timestamps during waking hours (09:00 - 23:59)
        $secondsList = @()
        for ($i = 0; $i -lt $countToday; $i++) {
            $secondsList += (Get-Random -Minimum (9 * 3600) -Maximum (23 * 3600 + 3500))
        }
        $secondsList = $secondsList | Sort-Object

        for ($i = 0; $i -lt $countToday; $i++) {
            $stamp = $dt.AddSeconds($secondsList[$i]).ToString("yyyy-MM-ddTHH:mm:ss")
            $env:GIT_AUTHOR_DATE = $stamp
            $env:GIT_COMMITTER_DATE = $stamp
            git commit --allow-empty -m "chore: work on $($day.date) #$($i + 1)" | Out-Null
        }

        $streakRemaining--
        if ($streakRemaining -le 0) {
            # After 6-12 active days, take a 2-3 day break
            $skipRemaining = Get-Random -Minimum 2 -Maximum 4
            $streakRemaining = Get-Random -Minimum 6 -Maximum 13
        }
    }
    Remove-Item Env:GIT_AUTHOR_DATE, Env:GIT_COMMITTER_DATE -ErrorAction SilentlyContinue
}

Write-Host "Active days filled: $activeDaysCount | Days skipped naturally: $skippedDaysCount" -ForegroundColor Yellow

# 6. Create remote GitHub repo if it doesn't exist, then push
$repoFullName = "$username/$RepoName"
$prevPref = $ErrorActionPreference
$ErrorActionPreference = "Continue"
gh repo view $repoFullName 2>$null | Out-Null
$repoExists = ($LASTEXITCODE -eq 0)
$ErrorActionPreference = $prevPref

if (-not $repoExists) {
    Write-Host "Creating GitHub repository '$repoFullName' ($Visibility) and pushing..." -ForegroundColor Cyan
    gh repo create $RepoName --$Visibility --source=. --remote=origin --push
} else {
    $hasOrigin = git remote | Where-Object { $_ -eq "origin" }
    if (-not $hasOrigin) {
        git remote add origin "https://github.com/$repoFullName.git"
    }
    Write-Host "Pushing updates to '$repoFullName'..." -ForegroundColor Cyan
    if ($ResetHistory) {
        git push --force -u origin main
    } else {
        git push -u origin main
    }
}

Write-Host "Done! Note: GitHub may take a few minutes to re-index your contribution graph." -ForegroundColor Green
if ($Visibility -eq "private") {
    Write-Host "Reminder: Enable 'Private contributions' under Contribution settings on your GitHub profile." -ForegroundColor Yellow
}
