---
"@eyelock-assistants/wheelhouse": minor
---

`hooks/guard.sh` gains the `pr` guard: `gh pr create` is refused (a pull request is opened only with `open-pr.sh`), and the body of `gh pr comment`, `gh pr review`, `gh issue comment` and the GitHub MCP tools `create_pull_request`, `add_issue_comment` and `create_pull_request_review` must start with the seat's byline on its own first line, whether given inline, by `--body-file` or by heredoc. A body file named by a variable or a substitution is refused (it cannot be read), every command of a line is checked on bash 3.2 and 5, and heredoc text is not read as commands. `open-pr.sh`, inline review comments and the other `gh` calls run (`outward` still refuses `gh pr merge` and `gh release create`). Log mode and overrides work as for `shared-checkout` (assistants #311).
