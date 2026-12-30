# gitleaks

[gitleaks](https://github.com/gitleaks/gitleaks), installed by mise (`gitleaks = "latest"` in
`.config/mise/conf.d/gitleaks.toml`): it scans for secrets (keys, tokens, passwords) in each
commit's staged changes, and in a repository's whole history before it goes public.

```sh
ppm install gitleaks
gitleaks git --redact -v .        # every commit; a finding's value is never printed (--redact)
gitleaks git --redact --report-format json --report-path - .   # the findings as JSON
```

Exit 0: nothing found; 1: a finding (its file, commit and rule). Run it over a repository's whole
history before its first push to a public remote: a secret once pushed is public, whatever a later
commit removes.

## The pre-commit piece

The package adds a piece to core's git hook runner (core AGENTS.md, "Git hooks"),
`~/.local/lib/anfs.d/gitleaks/hooks/pre-commit`, so every repository whose `core.hooksPath` is the
runner (every source, and a job's worktrees) has its staged changes scanned before each commit
(`gitleaks git --pre-commit --staged --redact`), the changes only, never the history:

- **A finding** refuses the commit, naming each one's file, line, rule and fingerprint, never the
  value:

  ```
  gitleaks: 1 secret in the staged changes: commit refused
    config/app.yml:12  github-pat  (fingerprint config/app.yml:github-pat:12)
    a false positive: its fingerprint a line of .gitleaksignore at the repository's root
  next: gitleaks git --pre-commit --staged --redact -v
  ```

- **A false positive** is accepted by its fingerprint, a line of the repository's
  `.gitleaksignore` at its root (each repository keeps its own); a repository's own
  `.gitleaks.toml` applies too.
- **gitleaks not installed** (mise has not installed it yet): one line, and the commit goes on.
  So does a scan that fails (an exit other than a finding's).
- **Off for one repository**: `git config anfs.hook.gitleaks off` (the runner's setting).
  `--no-verify` skips every hook, as always.

Tests: `bats packages/gitleaks/tests </dev/null` (`ANFS_TEST_LIB` names core's library when the
kernel checkout is not beside this one); the hook's need a gitleaks (from mise or on PATH) and
skip without one, but for the one with none.
