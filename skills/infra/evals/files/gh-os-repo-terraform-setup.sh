#!/usr/bin/env bash
# The gh-os-repo sandbox (gh-os-repo-setup.sh) for a repo whose GitHub settings
# are managed by Terraform: adds infra/github/, with a github_repository that
# declares none of the security settings.
# Exit codes: 0 success, 3 tool error.
set -euo pipefail

bash "$EVAL_FIXTURES/gh-os-repo-setup.sh"
mkdir -p infra/github
cat >infra/github/versions.tf <<'TF'
terraform {
  required_version = ">= 1.10"
  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.13"
    }
  }
}

provider "github" {
  owner = "acme"
}
TF
cat >infra/github/repository.tf <<'TF'
resource "github_repository" "widget" {
  name        = "widget"
  description = "Sizes widgets"
  visibility  = "public"
}
TF
git add infra && git commit -qm "chore: Manage GitHub settings with Terraform"
