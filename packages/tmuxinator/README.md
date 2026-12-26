# tmuxinator

[tmuxinator](https://github.com/tmuxinator/tmuxinator): a tmux session (its windows, panes, the
directory and command of each) from a YAML project file, `tmuxinator start <project>`. mise installs
it from its gem backend (`.config/mise/conf.d/tmuxinator.toml`, `"gem:tmuxinator"`) on the ruby
`anfs/ruby` brings; `ppm upgrade` moves it with the other mise tools. A framework package
(anfs-k0ski): tmuxinator and no projects of its own.

## Where projects go

tmuxinator is third-party, so its files stay where it reads them: `~/.config/tmuxinator`
(`$XDG_CONFIG_HOME/tmuxinator`; `TMUXINATOR_CONFIG` overrides it). A content package ships its
projects under its organisation's name, `home/.config/tmuxinator/<organisation>/<project>.yml`,
started as `tmuxinator start <organisation>/<project>`:

```yaml
# ~/.config/tmuxinator/acme/spaces.yml
name: acme-spaces
root: ~/spaces/acme
windows:
  - web:
      root: ~/spaces/acme/web
      panes: [claude]
```

A project file is ERB: `<%= ENV["HOME"] %>`, and `<%= @settings["key"] %>` from
`tmuxinator start <project> key=value`. `tmuxinator debug <project>` prints the script it would
run and starts nothing.

## Tests

    bats packages/tmuxinator/tests

The project cases need tmuxinator installed and skip without it; they reach no tmux server (a fake
`tmux` answers `-V`).
