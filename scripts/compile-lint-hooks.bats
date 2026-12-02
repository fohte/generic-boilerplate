#!/usr/bin/env bats

setup() {
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
}

@test "Rust Clippy runs in CI and stays out of pre-commit" {
  local lefthook="$REPO_ROOT/generated/rust/lefthook.yml"
  local workflow="$REPO_ROOT/generated/rust/.github/workflows/test.yml"

  ! grep -q '^    cargo-clippy:' "$lefthook"
  grep -q '^    cargo-fmt:' "$lefthook"
  grep -qF 'run: cargo clippy --all-targets -- -D warnings' "$workflow"
}

@test "Go vet runs in CI and stays out of pre-commit" {
  local lefthook="$REPO_ROOT/generated/monorepo-go-release/lefthook.yml"
  local workflow="$REPO_ROOT/generated/monorepo-go-release/.github/workflows/test.yml"

  ! grep -q '^    go-vet:' "$lefthook"
  grep -q '^    go-fmt:' "$lefthook"
  ! grep -q -- '--command go-vet' "$workflow"
  grep -qF 'run: go vet ./...' "$workflow"
}

@test "multi-package Go vet runs without a pre-commit hook" {
  local lefthook="$REPO_ROOT/generated/monorepo-multiple-go/lefthook.yml"
  local workflow="$REPO_ROOT/generated/monorepo-multiple-go/.github/workflows/test.yml"

  ! grep -q '^    go-vet-' "$lefthook"
  grep -q '^    go-fmt-' "$lefthook"
  ! grep -q -- '--command go-vet-' "$workflow"
  grep -qF 'run: go vet ./...' "$workflow"
}
