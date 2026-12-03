#!/usr/bin/env bats

setup_file() {
  SCRIPT_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
  TEST_ROOT=$(mktemp -d)
  TEST_ROOT="$(cd "$TEST_ROOT" && pwd -P)"
  TEMPLATE_REPO="$TEST_ROOT/template"

  git clone --quiet --shared "$REPO_ROOT" "$TEMPLATE_REPO"
  git -C "$TEMPLATE_REPO" config user.name "Bats"
  git -C "$TEMPLATE_REPO" config user.email "bats@example.invalid"
  cp "$REPO_ROOT/copier.yml" "$TEMPLATE_REPO/copier.yml"
  git -C "$TEMPLATE_REPO" add copier.yml
  git -C "$TEMPLATE_REPO" commit --allow-empty --quiet -m "test: require repository language"
  CURRENT_REF=$(git -C "$TEMPLATE_REPO" rev-parse HEAD)

  export REPO_ROOT TEST_ROOT TEMPLATE_REPO CURRENT_REF
}

teardown_file() {
  rm -rf "$TEST_ROOT"
}

setup() {
  TEST_DIR=$(mktemp -d "$TEST_ROOT/case.XXXXXX")
}

teardown() {
  rm -rf "$TEST_DIR"
}

run_copier() {
  if command -v copier > /dev/null 2>&1; then
    copier "$@"
  else
    pipx run copier "$@"
  fi
}

@test "requires repo_language when copying without an answer" {
  answers_file="$TEST_DIR/answers.yml"
  cp "$REPO_ROOT/tests/fixtures/base.yml" "$answers_file"
  awk '!/^repo_language:/' "$answers_file" > "$answers_file.tmp"
  mv "$answers_file.tmp" "$answers_file"

  run run_copier copy --trust --defaults --vcs-ref "$CURRENT_REF" \
    --data-file "$answers_file" "$TEMPLATE_REPO" "$TEST_DIR/project"

  [ "$status" -ne 0 ]
  [[ "$output" == *"repo_language"* ]]
}

@test "updates a project with a recorded repo_language answer" {
  project="$TEST_DIR/project"
  run run_copier copy --trust --defaults --vcs-ref "$CURRENT_REF" \
    --data-file "$REPO_ROOT/tests/fixtures/base.yml" "$TEMPLATE_REPO" "$project"
  [ "$status" -eq 0 ]

  git -C "$project" init --quiet
  git -C "$project" config user.name "Bats"
  git -C "$project" config user.email "bats@example.invalid"
  git -C "$project" add --all
  git -C "$project" commit --quiet -m "test: initialize generated project"

  run run_copier update --trust --defaults --vcs-ref "$CURRENT_REF" "$project"

  [ "$status" -eq 0 ]
}
