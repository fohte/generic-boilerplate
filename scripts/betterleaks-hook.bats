#!/usr/bin/env bats

setup() {
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"

  # Resolve tools against fake installs only, so that the result does not depend
  # on the network, this machine's installs, or the latest upstream release.
  export MISE_DATA_DIR="$BATS_TEST_TMPDIR/data"
  export MISE_CONFIG_DIR="$BATS_TEST_TMPDIR/config"
  export MISE_CACHE_DIR="$BATS_TEST_TMPDIR/cache"
  export MISE_STATE_DIR="$BATS_TEST_TMPDIR/state"
  export MISE_OFFLINE=1
}

# Registers version $2 of tool $1 with a betterleaks that prints that version.
link_fake_betterleaks() {
  local dir="$BATS_TEST_TMPDIR/fake/$2"

  mkdir -p "$dir/bin"
  printf '#!/bin/sh\necho %s\n' "$2" > "$dir/bin/betterleaks"
  chmod +x "$dir/bin/betterleaks"
  mise link --force "$1@$2" "$dir"
}

@test "betterleaks pre-commit hook runs the version pinned in .mise.toml" {
  local project pin version run_command resolved

  # Stands in for the latest release, which a tool name without a pin resolves to.
  link_fake_betterleaks betterleaks 0.0.0
  mkdir "$BATS_TEST_TMPDIR/project"

  for project in "$REPO_ROOT" "$REPO_ROOT"/generated/*; do
    pin="$(grep '^"github:betterleaks/betterleaks" = ' "$project/.mise.toml")"
    version="$(cut -d'"' -f4 <<< "$pin")"
    link_fake_betterleaks github:betterleaks/betterleaks "$version"
    # Only the pin, so that mise does not look for the project's other tools.
    printf '[tools]\n%s\n' "$pin" > "$BATS_TEST_TMPDIR/project/.mise.toml"

    run_command="$(sed -n '/^    betterleaks:$/,/^      run:/s/^      run: //p' "$project/lefthook.yml")"
    resolved="$(cd "$BATS_TEST_TMPDIR/project" && bash -c "$run_command")"

    echo "$project: resolved=$resolved pinned=$version"
    [ "$resolved" = "$version" ]
  done
}
