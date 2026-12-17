# Git and GitHub

**Git** is a **distributed version control system** that tracks changes to code, enables collaboration, and is the backbone of every modern CI/CD and GitOps workflow. **GitHub** is a hosting platform built around Git that adds **pull requests**, code review, **issues**, **Actions** (CI/CD), and **releases**. Alternatives include GitLab, Bitbucket, and Azure Repos.

---

## Core Concepts

### The Three Areas
```
Working Directory  ──git add──▶  Staging Area (Index)  ──git commit──▶  Local Repository  ──git push──▶  Remote
       ▲                                                                       │
       └──────────────────────── git checkout / git restore ───────────────────┘
```

| Term | Meaning |
|---|---|
| **Repository** | Project folder tracked by Git (history lives in `.git/`) |
| **Commit** | Snapshot of the project, identified by a SHA hash |
| **Branch** | Movable pointer to a commit |
| **HEAD** | Pointer to the currently checked-out commit/branch |
| **Remote** | A copy of the repo hosted elsewhere (usually `origin`) |
| **Merge** | Combine histories of two branches |
| **Tag** | Fixed, named pointer to a commit (e.g., `v1.2.0`) |

> 💡 Git is **distributed** — every clone has the full history, so you can commit, branch, and view logs offline.

---

## Initial Setup

```bash
git config --global user.name "Your Name"
git config --global user.email "you@example.com"
git config --global init.defaultBranch main
git config --global pull.rebase true        # optional: rebase on pull
git config --list

# SSH key for GitHub
ssh-keygen -t ed25519 -C "you@example.com"
ssh -T git@github.com
```

---

## Common Commands

### Starting
```bash
git init                         # new repo in current dir
git clone git@github.com:org/repo.git
```

### Daily Workflow
```bash
git status                       # what's changed
git diff                         # unstaged changes
git diff --staged                # staged changes
git add file.txt                 # stage a file
git add -p                       # stage hunks interactively
git commit -m "Add login endpoint"
git log --oneline --graph --all  # visual history
git show <sha>                   # inspect a commit
```

### Branches
```bash
git branch                       # list local branches
git switch -c feature/login      # create + switch (modern)
git switch main                  # switch branch
git branch -d feature/login      # delete merged branch
git branch -D feature/login      # force delete
```

### Remotes
```bash
git remote -v                    # list remotes
git fetch origin                 # download without merging
git pull                         # fetch + merge (or rebase)
git push -u origin feature/login # push and set upstream
git push origin --delete feature/login
```

| `git fetch` | `git pull` |
|---|---|
| Downloads remote changes only | Downloads **and** integrates into current branch |
| Safe — never touches your work | May cause merge conflicts |

---

## Branching Strategies

| Strategy | How It Works | Best For |
|---|---|---|
| **Trunk-based** | Everyone commits to `main` via very short-lived branches (< 1–2 days); feature flags hide unfinished work | High-performing CI/CD teams (DORA recommended) |
| **GitHub Flow** | Branch off `main` → PR → review → merge → deploy | Web apps, continuous delivery |
| **GitFlow** | `main` + `develop` + `feature/*`, `release/*`, `hotfix/*` branches | Versioned software with scheduled releases |
| **Release branches** | Cut `release/x.y` from main; cherry-pick fixes | Products supporting multiple versions |

```
GitHub Flow:
main ──●────────●──────────●───▶
        \      /  \       /
feature  ●──●─●    ●──●──●
```

> ⚠️ Long-lived feature branches cause painful merge conflicts ("merge hell"). Merge small changes often.

---

## Merge vs Rebase

### Merge
```bash
git switch main
git merge feature/login
```
- Creates a **merge commit** joining both histories
- Preserves exact history; **non-destructive**
- Fast-forward merge happens if `main` hasn't diverged (no merge commit)

### Rebase
```bash
git switch feature/login
git rebase main
```
- **Replays** your commits on top of the target branch
- Produces a **linear history**
- **Rewrites commit SHAs**

```
Before:          main: A─B─C
                 feature:  └─D─E

Merge:           A─B─C─────M
                     └─D─E─┘

Rebase:          A─B─C─D'─E'
```

| | Merge | Rebase |
|---|---|---|
| History | True, branching | Clean, linear |
| Rewrites commits | No | Yes |
| Safe on shared branches | Yes | **No** |
| Conflict resolution | Once | Possibly per commit |

> ⚠️ **Golden rule of rebasing:** never rebase commits that others have already pulled (public/shared branches). Rebase your **local** work only.

### Squash Merge
Combines all PR commits into **one commit** on `main` — popular on GitHub for clean history.

### Resolving Conflicts
```bash
git merge feature/x          # CONFLICT reported
# edit files, remove <<<<<<< ======= >>>>>>> markers
git add resolved-file.txt
git merge --continue         # or: git rebase --continue
git merge --abort            # give up and return to previous state
```

---

## Pull Requests (PRs)

A **pull request** proposes merging a branch into another, with review and automated checks.

### Good PR Practices
- Keep PRs **small and focused** (< ~400 lines changed)
- Clear title and description: what, why, how to test
- Link issues (`Closes #42` auto-closes on merge)
- Require **CI checks** to pass before merging
- Use **CODEOWNERS** to auto-request reviewers

### Branch Protection / Rulesets
- Require PR reviews (e.g., 1–2 approvals)
- Require status checks (tests, lint, security scans)
- Block force pushes and deletions on `main`
- Require signed commits / linear history (optional)

```bash
# GitHub CLI
gh pr create --title "Add login" --body "Closes #42"
gh pr list
gh pr checkout 123
gh pr merge 123 --squash --delete-branch
```

---

## .gitignore

Tells Git which files **not** to track.

```gitignore
# Dependencies
node_modules/
venv/

# Build output
dist/
*.pyc

# Secrets & local config
.env
*.pem
terraform.tfvars

# Terraform
.terraform/
*.tfstate
*.tfstate.backup

# OS / editor
.DS_Store
.idea/
.vscode/
```

> ⚠️ `.gitignore` doesn't affect files **already tracked**. Untrack with `git rm --cached file`. If a secret was committed, **rotate it immediately** — it remains in history (and GitHub forks/caches) even after deletion.

> 💡 Enable **GitHub secret scanning and push protection** to block secrets before they land in the repo.

---

## Tags & Releases

```bash
git tag -a v1.2.0 -m "Release 1.2.0"   # annotated tag (recommended)
git tag                                # list tags
git push origin v1.2.0                 # push a tag
git push origin --tags                 # push all tags
git tag -d v1.2.0                      # delete local tag
```

### Semantic Versioning (SemVer)
```
MAJOR.MINOR.PATCH   e.g. 2.4.1
  │     │     └── backward-compatible bug fixes
  │     └──────── backward-compatible new features
  └────────────── breaking changes
```

**GitHub Releases** attach release notes and binaries to a tag; can be auto-generated from PR titles and triggered from CI.

---

## Undoing Mistakes

| Situation | Command |
|---|---|
| Discard unstaged changes to a file | `git restore file.txt` |
| Unstage a file | `git restore --staged file.txt` |
| Fix last commit message / add forgotten file | `git commit --amend` |
| Undo last commit, keep changes staged | `git reset --soft HEAD~1` |
| Undo last commit, keep changes unstaged | `git reset HEAD~1` (mixed) |
| Undo last commit and **delete** changes | `git reset --hard HEAD~1` |
| Undo a pushed commit safely | `git revert <sha>` |
| Temporarily shelve work | `git stash` / `git stash pop` |
| Recover "lost" commits | `git reflog` then `git reset --hard <sha>` |
| Apply one commit from another branch | `git cherry-pick <sha>` |

> 💡 **`revert` vs `reset`:** `revert` creates a **new commit** that undoes changes — safe for shared branches. `reset` moves the branch pointer and rewrites history — use only on local commits.

> ⚠️ After rewriting history you must force-push; use `git push --force-with-lease` instead of `--force` so you don't overwrite teammates' work.

---

## Key Exam/Interview Points

- Git is **distributed**; every clone has full history
- Three areas: **working directory → staging area → repository**
- `git fetch` downloads only; `git pull` = fetch + merge/rebase
- **Merge** preserves history with a merge commit; **rebase** rewrites for linear history
- **Never rebase shared/public branches**
- **`git revert`** is safe for pushed commits; **`git reset`** rewrites history
- `git reflog` can recover commits after a bad reset
- **Trunk-based development** is linked to high DORA performance; **GitFlow** suits scheduled releases
- `.gitignore` doesn't untrack already committed files; leaked secrets must be **rotated**
- Use **annotated tags** and **SemVer** (MAJOR.MINOR.PATCH) for releases
- Protect `main` with required reviews and status checks
- Prefer `--force-with-lease` over `--force`

---

*Last updated: December 2026*
