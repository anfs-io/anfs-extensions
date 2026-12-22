#!/usr/bin/env bash
# firstmate — the repo is checked out at meta.firstmate.ref (package.yml); bump ref and reinstall to upgrade

FIRSTMATE_HOME="${XDG_DATA_HOME:-$HOME/.local/share}/anfs/tools/firstmate"

# Read meta.firstmate.<key> from this package's package.yml
_fm_meta() { yq -r ".meta.firstmate.$1" "$pkg_dir/package.yml"; }

_fm_repo() {
  local repo ref dir="$FIRSTMATE_HOME/repo"
  repo=$(_fm_meta repo) ref=$(_fm_meta ref)
  if [[ ! -d "$dir/.git" ]]; then
    git clone --quiet "$repo" "$dir" || { ppm_fail "firstmate: cannot clone $repo"; return; }
  fi
  if ! git -C "$dir" cat-file -e "$ref^{commit}" 2>/dev/null; then
    git -C "$dir" fetch --quiet origin || { ppm_fail "firstmate: cannot fetch $repo"; return; }
  fi
  git -C "$dir" checkout --quiet --detach "$ref" || ppm_fail "firstmate: cannot check out $ref"
}

# chrome-devtools-axi's browser: Chrome for Testing at meta.firstmate.chrome, fetched by
# @puppeteer/browsers at meta.firstmate.browsers, never the installed Google Chrome (each of its
# killed headless launches leaves a ~2 GB code_sign_clone on macOS, anfs-g00vb). browser.env names
# the executable; firstmate.toml's [env] reads it. Other versions are pruned.
_fm_browser() {
  local ver installer dir="$FIRSTMATE_HOME/browsers" exe d
  ver=$(_fm_meta chrome) installer=$(_fm_meta browsers)
  mkdir -p "$dir"
  exe=$(npx -y "@puppeteer/browsers@$installer" install "chrome@$ver" --path "$dir" --format '{{path}}' </dev/null | tail -n 1)
  [[ -n "$exe" && -x "$exe" ]] || { ppm_fail "firstmate: cannot install Chrome for Testing $ver into $dir"; return; }
  printf 'CHROME_DEVTOOLS_AXI_EXECUTABLE_PATH="%s"\n' "$exe" > "$FIRSTMATE_HOME/browser.env"
  for d in "$dir"/chrome/*; do
    [[ -d "$d" && "$d" != *"-$ver" ]] && rm -rf "$d"
  done
  user_message "chrome-devtools-axi launches Chrome for Testing $ver ($exe), not the installed Google Chrome"
}

post_install() {
  _fm_repo
  _fm_browser
}

pre_remove() {
  command -v firstmate &>/dev/null && firstmate down || true
  command -v chrome-devtools-axi &>/dev/null && chrome-devtools-axi stop </dev/null >/dev/null 2>&1 || true
}

post_remove() {
  rm -rf "$FIRSTMATE_HOME"
}
