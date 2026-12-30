copier_test_setup_file() {
  local test_filename=$1

  SCRIPT_DIR="$(cd "$(dirname "$test_filename")" && pwd)"
  REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
  TEST_ROOT=$(mktemp -d)
  TEST_ROOT="$(cd "$TEST_ROOT" && pwd -P)"
  TEMPLATE_REPO="$TEST_ROOT/template"

  git clone --quiet --shared "$REPO_ROOT" "$TEMPLATE_REPO"
  git -C "$TEMPLATE_REPO" config user.name "Bats"
  git -C "$TEMPLATE_REPO" config user.email "bats@example.invalid"
}

copier_test_setup() {
  TEST_DIR=$(mktemp -d "$TEST_ROOT/case.XXXXXX")
}

copier_test_teardown() {
  rm -rf "$TEST_DIR"
}

copier_test_teardown_file() {
  rm -rf "$TEST_ROOT"
}

copier_test_run() {
  if command -v copier > /dev/null 2>&1; then
    copier "$@"
  else
    pipx run copier "$@"
  fi
}

copier_test_update_project() {
  copier_test_run update --trust --defaults --vcs-ref "$CURRENT_REF" "$1"
}

copier_test_assert_succeeded() {
  if [ "$status" -ne 0 ]; then
    printf '%s\n' "$output" >&2
    return 1
  fi
}

copier_test_initialize_project_repo() {
  local project=$1

  git -C "$project" init --quiet
  git -C "$project" config user.name "Bats"
  git -C "$project" config user.email "bats@example.invalid"
  git -C "$project" add --all
  git -C "$project" commit --quiet -m "test: initialize generated project"
}
