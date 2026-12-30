# gitleaks

[gitleaks](https://github.com/gitleaks/gitleaks), installed by mise (`gitleaks = "latest"` in
`.config/mise/conf.d/gitleaks.toml`): it scans a repository, every commit of its history, for
secrets (keys, tokens, passwords) before it goes public.

```sh
ppm install gitleaks
gitleaks git --redact -v .        # every commit; a finding's value is never printed (--redact)
gitleaks git --redact --report-format json --report-path - .   # the findings as JSON
```

Exit 0: nothing found; 1: a finding (its file, commit and rule). Run it over a repository's whole
history before its first push to a public remote: a secret once pushed is public, whatever a later
commit removes.
