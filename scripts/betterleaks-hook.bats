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

  # Stands in for the latest release, which a tool name without a pin resolves to.
  link_fake_betterleaks betterleaks 0.0.0

  git init -q "$BATS_TEST_TMPDIR/project"
  cd "$BATS_TEST_TMPDIR/project"
  echo staged-line > file
  git add file
  echo unstaged-line >> file
}

# Registers version $2 of tool $1 with a betterleaks that prints that version,
# its arguments and its stdin.
link_fake_betterleaks() {
  local dir="$BATS_TEST_TMPDIR/fake/$2"

  mkdir -p "$dir/bin"
  printf '#!/bin/sh\necho %s\necho "$*"\ncat\n' "$2" > "$dir/bin/betterleaks"
  chmod +x "$dir/bin/betterleaks"
  mise link --force "$1@$2" "$dir"
}

# Pins the betterleaks of project $1 in the current directory and sets $version
# and $run_command to its pin and hook command.
use_project() {
  local pin

  pin="$(grep '^"github:betterleaks/betterleaks" = ' "$1/.mise.toml")"
  version="$(cut -d'"' -f4 <<< "$pin")"
  link_fake_betterleaks github:betterleaks/betterleaks "$version"
  # Only the pin, so that mise does not look for the project's other tools.
  printf '[tools]\n%s\n' "$pin" > .mise.toml

  run_command="$(sed -n '/^    betterleaks:$/,/^      run:/s/^      run: //p' "$1/lefthook.yml")"
}

@test "betterleaks pre-commit hook scans the staged diff with the pinned version" {
  local project version run_command

  for project in "$REPO_ROOT" "$REPO_ROOT"/generated/*; do
    use_project "$project"

    run bash -c "$run_command"
    echo "$project: pinned=$version status=$status output=$output"
    [ "$status" -eq 0 ]
    [ "${lines[0]}" = "$version" ]
    [ "${lines[1]}" = "stdin --git-diff --redact --analyze=false --validate=false" ]
    grep -qx '+staged-line' <<< "$output"
    [[ "$output" != *unstaged-line* ]]
  done
}

@test "betterleaks pre-commit hook fails when git diff fails" {
  local project version run_command

  for project in "$REPO_ROOT" "$REPO_ROOT"/generated/*; do
    use_project "$project"

    GIT_DIR="$BATS_TEST_TMPDIR/missing" run bash -c "$run_command"
    echo "$project: status=$status output=$output"
    # The fake ran and succeeded, so the failure comes from `git diff`.
    [[ "$output" == *"$version"* ]]
    [ "$status" -ne 0 ]
  done
}
