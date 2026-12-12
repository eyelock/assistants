# Authoritative: a label created in the UI and not listed here is removed on apply.
locals {
  labels = {
    "audit: 2026-11"              = { color = "5319e7", description = "Finding of the 2026-11-21 engineering audit" }
    "bug"                         = { color = "d73a4a", description = "Something isn't working" }
    "design: rules-as-mechanisms" = { color = "0e8a16", description = "Slice of the 2026-11-21 rules-as-mechanisms design" }
    "documentation"               = { color = "0075ca", description = "Improvements or additions to documentation" }
    "duplicate"                   = { color = "cfd3d7", description = "This issue or pull request already exists" }
    "enhancement"                 = { color = "a2eeef", description = "New feature or request" }
    "good first issue"            = { color = "7057ff", description = "Good for newcomers" }
    "help wanted"                 = { color = "008672", description = "Extra attention is needed" }
    "invalid"                     = { color = "e4e669", description = "This doesn't seem right" }
    "merge: merge commit"         = { color = "0366d6", description = "Merge with a merge commit (stacked PR)" }
    "merge: squash"               = { color = "2ea44f", description = "Squash merge" }
    "priority: P1"                = { color = "b60205", description = "Fix in the next patch release" }
    "priority: P2"                = { color = "d93f0b", description = "Fix in the next minor release" }
    "priority: P3"                = { color = "fbca04", description = "Worth doing; next minor or later" }
    "priority: P4"                = { color = "c2e0c6", description = "Low; when convenient" }
    "question"                    = { color = "d876e3", description = "Further information is requested" }
    "security"                    = { color = "ee0701", description = "Security or privacy" }
    "wontfix"                     = { color = "ffffff", description = "This will not be worked on" }
  }
}

resource "github_issue_labels" "assistants" {
  repository = github_repository.assistants.name

  dynamic "label" {
    for_each = local.labels
    content {
      name        = label.key
      color       = label.value.color
      description = label.value.description
    }
  }
}
