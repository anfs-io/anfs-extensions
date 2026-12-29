# ruby.sh — gem-local's completion and helpers (anfs/ruby), in either shell.

# The environment (RUBY_LOCAL_GEMS_HOME, its bin on PATH, RUBYLIB) is 00-env/ruby.sh's.

anfs_complete gem-local

# `gem-local cd [-b] [gem] [subpath]` is core's: anfs_complete above
# gives gem-local its function from its declared cd (where its path says)

# bu - bundle
alias bua="bundle add"

# bucd <gem> [subpath]: a bundled gem's directory, or one in it
bucd() { gem-local cd --bundled "$@"; }

alias buf="bundle fund"

bug() {
  bundle gem --git --mit --test=minitest --no-ci --linter=rubocop --coc --no-changelog "$1"
  rm -rf "$1/.git"
}

alias bui="bundle install"

# ru - rubocop
# Auto fix the current dir (default) or the path passed in
rua() {
  rubocop -A "${1:-.}"
}

alias rmlsp='find . -type d -name .ruby-lsp -prune -exec rm -rf {} +'
