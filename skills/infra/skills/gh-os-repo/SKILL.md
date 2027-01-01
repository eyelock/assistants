---
name: gh-os-repo
description: Set up and harden a public GitHub repository — repo settings, security (secret scanning, push protection, Dependabot, CodeQL code scanning, private vulnerability reporting), a security audit across repositories, branch protection with a ruleset, templates, CI, and dependabot.
---

# Open Source Repository Setup

You configure a GitHub repository for open source distribution. This is a comprehensive checklist covering repo settings, security hardening, branch protection, community templates, CI, and dependency management.

Template files are in `assets/.github/` — copy them into the target repo's `.github/` directory and customize placeholders (`{owner}`, `{repo}`) for the project.

## Step 1: Repository settings

Configure via `gh api`:

```bash
gh api repos/{owner}/{repo} -X PATCH \
  -f description="<project description>" \
  -F has_issues=true \
  -F has_discussions=true \
  -F has_wiki=false \
  -F has_projects=true \
  -F allow_squash_merge=true \
  -F allow_merge_commit=true \
  -F allow_rebase_merge=false \
  -F delete_branch_on_merge=true \
  -F allow_auto_merge=false \
  -F web_commit_signoff_required=false \
  -f squash_merge_commit_title="COMMIT_OR_PR_TITLE" \
  -f squash_merge_commit_message="COMMIT_MESSAGES" \
  -f merge_commit_title="MERGE_MESSAGE" \
  -f merge_commit_message="PR_TITLE"
```

Key decisions:
- **Rebase merge disabled** — keeps merge history clean, avoids rewritten SHAs
- **Delete branch on merge enabled** — auto-cleanup after PR merge
- **Wiki disabled** — docs live in the repo or a docs site, not a wiki
- **Discussions enabled** — gives a place for Q&A and ideas without cluttering issues

Add topics for discoverability:

```bash
gh repo edit --add-topic "topic1,topic2,topic3"
```

## Step 2: Security settings

A public repository has six security settings on:

| Setting | What it does |
|---------|--------------|
| Secret scanning | alerts when a secret is committed |
| Push protection | blocks a push that contains a detected secret |
| Dependabot alerts | alerts on vulnerable dependencies |
| Dependabot security updates | opens pull requests that fix them |
| CodeQL code scanning (default setup) | finds vulnerabilities in the code |
| Private vulnerability reporting | lets people report a vulnerability privately |

### Check visibility first

```bash
gh api repos/{owner}/{repo} --jq '.visibility'
```

Change these settings only when the answer is `public`. On a `private` or `internal` repository, change nothing: audit it, and say it was left alone because it is not public.

### Audit

List every setting for every repository in scope, before changing anything. Put each repository's full name in the loop:

```bash
for r in owner/repo1 owner/repo2; do
  echo "== $r"
  gh api "repos/$r" --jq '"visibility: \(.visibility)",
    "secret scanning: \(.security_and_analysis.secret_scanning.status)",
    "push protection: \(.security_and_analysis.secret_scanning_push_protection.status)",
    "dependabot security updates: \(.security_and_analysis.dependabot_security_updates.status)"'
  if gh api "repos/$r/vulnerability-alerts" >/dev/null 2>&1; then echo "dependabot alerts: enabled"; else echo "dependabot alerts: disabled"; fi
  v=$(gh api "repos/$r/code-scanning/default-setup" --jq .state 2>/dev/null) || v=unavailable
  echo "code scanning default setup: $v"
  v=$(gh api "repos/$r/private-vulnerability-reporting" --jq .enabled 2>/dev/null) || v=unavailable
  echo "private vulnerability reporting: $v"
done
```

Report the result as a table, one row per repository and one column per setting, each on or off. These reads need admin on the repository: without it `security_and_analysis` is `null` and the alerts read as disabled, so report `unknown`, not off.

### Fix the gaps

On each public repository with a gap, run the commands for what is off. Alerts come before security updates, which need them:

```bash
gh api repos/{owner}/{repo}/vulnerability-alerts -X PUT
gh api repos/{owner}/{repo} -X PATCH \
  -f "security_and_analysis[secret_scanning][status]=enabled" \
  -f "security_and_analysis[secret_scanning_push_protection][status]=enabled" \
  -f "security_and_analysis[dependabot_security_updates][status]=enabled"
gh api repos/{owner}/{repo}/code-scanning/default-setup -X PATCH -f state=configured
gh api repos/{owner}/{repo}/private-vulnerability-reporting -X PUT
```

Default setup needs a language CodeQL supports, and it replaces no workflow: if the repository already runs CodeQL from a workflow of its own, leave default setup off, and report code scanning as run by that workflow. If GitHub refuses a setting, report its message; don't call the setting on.

### Read back

Run the audit again and report what it shows now. Turning on code scanning starts a first run: check it passes.

### Repositories managed by Terraform

If a repository's settings are managed by Terraform (look for a `github_repository` resource for it, usually under `infra/github/`), record the settings there too, so that an apply does not undo them. Don't run `terraform apply` unless asked.

| Setting | In Terraform (`integrations/github`) |
|---------|--------------------------------------|
| Secret scanning, push protection | the `security_and_analysis` block of `github_repository` |
| Dependabot alerts | `github_repository_vulnerability_alerts` (provider 6.12 or later); remove any `vulnerability_alerts` argument on `github_repository`, which is deprecated |
| Dependabot security updates | `github_repository_dependabot_security_updates` |
| Code scanning default setup | no resource in the provider |
| Private vulnerability reporting | no resource in the provider |

```hcl
# The public-only rule, decided from the value the resource's visibility is set from
locals {
  visibility = "public"
  public     = local.visibility == "public"
}

# Inside the existing github_repository resource
visibility = local.visibility

dynamic "security_and_analysis" {
  for_each = local.public ? [1] : []
  content {
    secret_scanning {
      status = "enabled"
    }
    secret_scanning_push_protection {
      status = "enabled"
    }
  }
}

# Beside it
resource "github_repository_vulnerability_alerts" "this" {
  count      = local.public ? 1 : 0
  repository = github_repository.this.name
  enabled    = true
}

resource "github_repository_dependabot_security_updates" "this" {
  count      = local.public ? 1 : 0
  repository = github_repository.this.name
  enabled    = true
  depends_on = [github_repository_vulnerability_alerts.this]
}

# The provider has no resource for these two, so call the API with gh
resource "terraform_data" "security_by_api" {
  count            = local.public ? 1 : 0
  triggers_replace = [github_repository.this.repo_id]

  provisioner "local-exec" {
    command = <<-SH
      gh api -X PATCH repos/${github_repository.this.full_name}/code-scanning/default-setup -f state=configured
      gh api -X PUT repos/${github_repository.this.full_name}/private-vulnerability-reporting
    SH
  }
}
```

In `local-exec`, name the repository from the resource (`full_name`), never `{owner}/{repo}`: `gh` fills those from the current directory's repository or `GH_REPO`, which may not be the one Terraform manages. Keep the `count` and `for_each` gates, so that an apply adds none of these to a private or internal repository.

Say in the reply that the provider has no resource for code scanning default setup and private vulnerability reporting, so Terraform cannot see those two turned off by hand: `terraform apply -replace='terraform_data.security_by_api[0]'` sets them again.

## Step 3: Protect main with a ruleset

Protect the default branch with one repository ruleset. It is the single source of truth: do not also add classic branch protection (`branches/main/protection`). With both active, a merge must satisfy both, so there are two lists of required checks to keep in step, and they drift. A ruleset is visible to contributors on a public repo, targets the default branch by name, and lists who can bypass it.

The ruleset requires one status check, **All Clear**: a final CI job that depends on all the others (Step 6). Make sure the CI workflow has that job before you create the ruleset; a required check that never reports blocks every PR.

```bash
gh api repos/{owner}/{repo}/rulesets -X POST \
  --input - <<'JSON'
{
  "name": "Main Branch Protection",
  "target": "branch",
  "enforcement": "active",
  "conditions": {
    "ref_name": {
      "include": ["~DEFAULT_BRANCH"],
      "exclude": []
    }
  },
  "rules": [
    { "type": "deletion" },
    { "type": "non_fast_forward" },
    {
      "type": "pull_request",
      "parameters": {
        "required_approving_review_count": 0,
        "dismiss_stale_reviews_on_push": false,
        "require_code_owner_review": false,
        "require_last_push_approval": false,
        "required_review_thread_resolution": true
      }
    },
    {
      "type": "required_status_checks",
      "parameters": {
        "strict_required_status_checks_policy": true,
        "do_not_enforce_on_create": false,
        "required_status_checks": [
          { "context": "All Clear" }
        ]
      }
    }
  ],
  "bypass_actors": [
    {
      "actor_id": 5,
      "actor_type": "RepositoryRole",
      "bypass_mode": "always"
    }
  ]
}
JSON
```

Key settings:
- **deletion / non_fast_forward** — the branch cannot be deleted or force-pushed
- **pull_request** — changes reach main only through a PR, and every review thread must be resolved before merge
- **strict_required_status_checks_policy: true** — the branch must be up to date with main before merging
- **All Clear as the only required check** — one check to maintain, even as individual CI jobs change
- **bypass_actors** — repository admins (role 5) can bypass in emergencies; use sparingly

If the repo already has classic branch protection on main, remove it once the ruleset is active, so the ruleset stays the only source:

```bash
gh api repos/{owner}/{repo}/branches/main/protection -X DELETE
```

## Step 4: Essential repo files

Create or verify these exist at the repo root:

- **LICENSE** — Default to MIT. Ask if Apache-2.0 or BSD-3-Clause preferred.
- **README.md** — Project name, description, install instructions, usage example, license badge.
- **CONTRIBUTING.md** — Fork, branch, PR workflow. Code style, test expectations, and review process.
- **.gitignore** — Language-appropriate ignores.

## Step 5: Community files from assets

Copy `assets/.github/` into the target repo and customize:

| Asset | Customize |
|-------|-----------|
| `CODEOWNERS` | Replace `{owner}` with the user's team or handle; keep the `*` default and replace the example paths with directories and files this repo has (`ls` it; `/src/` and `/tests/` are examples, a path that matches nothing is noise) |
| `ISSUE_TEMPLATE/bug_report.md` | Add project-specific environment fields |
| `ISSUE_TEMPLATE/feature_request.md` | Ready to use as-is |
| `ISSUE_TEMPLATE/infrastructure-change.md` | Ready to use as-is: copy it too, every template in the set belongs in the repo |
| `ISSUE_TEMPLATE/config.yml` | Replace `{owner}/{repo}` in discussions URL |
| `DISCUSSION_TEMPLATE/ideas.yml` | Update intro text for the project |
| `DISCUSSION_TEMPLATE/q-a.yml` | Update intro text for the project |
| `PULL_REQUEST_TEMPLATE.md` | Ready to use as-is |
| `dependabot.yml` | Uncomment and set language ecosystem |
| `BRANCH_PROTECTION.md` | Ready to use as-is if CI's aggregator job is named All Clear |

## Step 6: CI pipeline

Set up `.github/workflows/ci.yml`:

- Trigger on push to main and pull requests
- Jobs: build, test, lint, format check
- A final job named **All Clear** that depends on all others: the one check the ruleset requires

All Clear must run even when a job it needs fails (`if: always()`) and fail itself in that case. Without `if: always()` it is skipped when a dependency fails, and GitHub counts a skipped required check as passing, so the PR could merge red.

```yaml
name: CI
on:
  push:
    branches: [main]
  pull_request:
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      # ... language-specific build steps

  # Repeat for test, lint, format-check

  all-clear:
    name: All Clear
    runs-on: ubuntu-latest
    needs: [build, test, lint, format-check]
    if: always()
    steps:
      - name: Check results
        run: |
          if [[ "${{ contains(needs.*.result, 'failure') }}" == "true" ]] || \
             [[ "${{ contains(needs.*.result, 'cancelled') }}" == "true" ]]; then
            echo "One or more checks failed"
            exit 1
          fi
          echo "All checks passed"
```

## Step 7: Release workflow (optional)

If the project uses semantic versioning, set up `.github/workflows/release.yml`:

- Trigger on tag push (`v*`)
- Build artifacts, create GitHub release with changelog

## Step 8: Verify

Run through this checklist:

```bash
# Repo settings
gh repo view {owner}/{repo} --json description,visibility,hasIssuesEnabled,hasDiscussionsEnabled,hasWikiEnabled

# Security: run the Step 2 audit, which lists all six settings (secret scanning, push
# protection, Dependabot alerts, Dependabot security updates, code scanning, private
# vulnerability reporting), and report each one per repository

# The ruleset, and the rules it enforces on main
gh api repos/{owner}/{repo}/rulesets
gh api repos/{owner}/{repo}/rules/branches/main

# License detected
gh repo view {owner}/{repo} --json licenseInfo

# Templates exist
ls .github/ISSUE_TEMPLATE/ .github/DISCUSSION_TEMPLATE/ .github/PULL_REQUEST_TEMPLATE.md .github/CODEOWNERS .github/dependabot.yml
```
