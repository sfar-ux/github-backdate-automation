# GitHub Backdate & Contribution Automation

A PowerShell automation tool that reads your GitHub contribution calendar, finds dates with `0` contributions, creates a repository on your GitHub account, pushes natural-looking backdated commits for missing dates, and sets up a GitHub Actions workflow to keep future updates running automatically.

---

## What It Does

- **Fetches your real GitHub calendar** via the GitHub GraphQL API (`contributionsCollection`) so it only targets days you missed (unless `-ResetHistory` is used).
- **Natural human-like pattern** instead of solid, uniform green blocks:
  - **Realistic streaks & breaks:** Active streaks of `6–12` days followed by `2–3` skipped days.
  - **Organic skips:** `40%` chance to skip weekends and `10%` chance to skip random weekdays (~30–35% empty days overall).
  - **Varied intensity (all green shades):**
    - `40%` chance of `1–2` commits (light)
    - `35%` chance of `3–5` commits (medium)
    - `18%` chance of `6–9` commits (high)
    - `7%` chance of `10–14` commits (peak day)
  - **Randomized timestamps:** Commits are spread across waking hours (`09:00–23:59`) in chronological order.
- **Automatic repo creation & push:** Creates the target repository on your GitHub account via `gh` CLI if it doesn't exist yet and pushes to `main`.
- **Ongoing daily automation:** Adds `.github/workflows/daily-update.yml` (runs daily at `12:00 UTC`), which randomly skips ~15% of days and creates `1–4` commits on active days.

---

## How It Works

```text
1. Verify gh CLI login & Git email
        │
        ▼
2. Query GitHub GraphQL API for your contribution calendar (FromDate → ToDate)
        │
        ▼
3. Filter days with 0 contributions (or all days if -ResetHistory is set)
        │
        ▼
4. Apply natural streak/break/weekend randomizer & generate backdated commits
        │
        ▼
5. Create GitHub repo (if missing) & push commits + daily GitHub Actions workflow
```

---

## Prerequisites

- **Windows PowerShell** (5.1 or PowerShell 7+)
- **Git** (`git --version`)
- **GitHub CLI** (`gh --version`) — [Install from cli.github.com](https://cli.github.com/)
- A **verified email** on your GitHub account configured in Git

---

## Step-by-Step Setup (For Any GitHub Account)

### 1. Configure Your Git Identity
Make sure `user.email` matches a **verified email** on your GitHub account (otherwise GitHub will not link the commits to your profile graph):

```powershell
git config --global user.name "YOUR_GITHUB_USERNAME"
git config --global user.email "YOUR_VERIFIED_GITHUB_EMAIL"
```

### 2. Log In with GitHub CLI
Run the interactive browser login and configure Git credentials:

```powershell
gh auth login -h github.com -p https -w
gh auth setup-git
```

Verify you are logged in:

```powershell
gh auth status
```

### 3. Run the Automation Script
Open PowerShell in this project folder and run:

```powershell
.\sync_backdates.ps1 -RepoName "activity-log" -Visibility "private"
```

> **Note:** If PowerShell blocks script execution, run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` once and retry.

### 4. Enable Private Contributions (If Using a Private Repo)
1. Go to your GitHub profile (`https://github.com/YOUR_USERNAME`).
2. Click **Contribution settings** (top-right of your contribution graph).
3. Check **Private contributions**.

GitHub usually takes **1–5 minutes** to index the new repository and display the green squares.

---

## Script Parameters

| Parameter | Default | Description |
|---|---|---|
| `-RepoName` | `"activity-log"` | Name of the GitHub repository to create or update. |
| `-Visibility` | `"private"` | Repository visibility: `"private"` or `"public"`. |
| `-FromDate` | 1 year ago (`yyyy-MM-dd`) | Start date for fetching your contribution calendar. |
| `-ToDate` | Today (`yyyy-MM-dd`) | End date for fetching your contribution calendar. |
| `-IncludeDailyWorkflow` | `$true` | Adds `.github/workflows/daily-update.yml` for ongoing daily updates. |
| `-ResetHistory` | `$false` | Rebuilds the local Git history from scratch across the full date range and force-pushes. |

### Common Examples

**Fill a specific date range in a public repo:**
```powershell
.\sync_backdates.ps1 -RepoName "dev-log" -Visibility "public" -FromDate "2026-01-01" -ToDate "2026-12-01"
```

**Regenerate a fresh random pattern:**
```powershell
.\sync_backdates.ps1 -RepoName "activity-log" -Visibility "private" -ResetHistory
```

> **Important Tip on `-ResetHistory`:** GitHub's contribution graph caches commits even after a `git push --force`. If you regenerate history and still see old squares on your profile, delete the repo on GitHub (or grant `gh auth refresh -h github.com -s delete_repo` and run `gh repo delete YOUR_USERNAME/activity-log --yes`), then re-run `.\sync_backdates.ps1` so GitHub indexes only the new history.
