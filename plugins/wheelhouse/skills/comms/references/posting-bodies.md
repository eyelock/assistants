# Post bodies from a file, never an unquoted heredoc

A pull request description, review or comment is full of backticks, and an unquoted heredoc
(`<<EOF`) makes the shell run each backtick span as a command. Write the body to a file instead,
with the Write tool or a quoted heredoc (`<<'EOF'`), and post the file:

```bash
cat > /path/to/scratch/body.md <<'EOF'
**Name** · ynw worker seat

Ready to merge: `make check` passes at COMMIT_SHA.
EOF
sed -i.bak "s/COMMIT_SHA/$(git rev-parse --short HEAD)/" /path/to/scratch/body.md
gh pr comment 12 --body-file /path/to/scratch/body.md
```

- Start the body with your byline (`**<Name>** · <role>`), on its own first line: the guard refuses a
  posted body without it.
- Name the body file by a literal path, never a variable or `$(mktemp)`: the guard checks the byline of
  the heredoc this same command writes to that path (else of the file as it stands) and refuses a path
  named by a variable or a substitution, which it cannot read. Write the heredoc with the spaced form
  `cat > PATH <<'EOF'`: `cat >PATH`, `tee PATH` and `>>` are read as the file stood before the call.
- `gh pr comment` and `gh pr review` take `--body-file`; `gh api` takes `--input` (build the JSON with
  `jq`, not by pasting the body into a string). Open a pull request only with `open-pr.sh`, which
  signs the body: `gh pr create` is refused.
- Put a value known only later, such as a commit SHA, in afterwards with `sed` or `jq`, never by
  switching the heredoc to an unquoted one.
