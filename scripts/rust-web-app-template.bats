#!/usr/bin/env bats

setup() {
  SCRIPT_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
}

@test "standalone Rust web apps include Sentry setup and stdout logging" {
  local project="$REPO_ROOT/generated/rust-web-app"

  run rg -Fq 'fohte-service-kit = { git = "https://github.com/fohte/service-kit", tag = "rust-v0.1.1" }' "$project/Cargo.toml"
  [ "$status" -eq 0 ]

  run rg -Fq 'tracing-subscriber = { version = "=0.3.24", features = ["fmt", "registry"] }' "$project/Cargo.toml"
  [ "$status" -eq 0 ]

  run rg -Fq '.with_writer(std::io::stdout)' "$project/src/main.rs"
  [ "$status" -eq 0 ]
}

@test "standalone Rust web apps omit Node.js container scaffolding" {
  local project="$REPO_ROOT/generated/rust-web-app"

  [ ! -e "$project/Dockerfile" ]
  [ ! -e "$project/.dockerignore" ]
  [ ! -e "$project/.github/workflows/docker-publish.yml" ]
  [ ! -e "$project/.github/actionlint.yaml" ]
  [ ! -e "$project/pnpm-workspace.yaml" ]
}

@test "mixed Node.js and Rust web apps publish only the Node.js package" {
  local project="$REPO_ROOT/generated/monorepo-node-rust-web-app"
  local workflow="$project/.github/workflows/docker-publish.yml"

  [ -e "$project/node-service/Dockerfile" ]
  [ ! -e "$project/rust-service/Dockerfile" ]

  run rg -Fq 'component: node-service' "$workflow"
  [ "$status" -eq 0 ]

  run rg -Fq 'component: rust-service' "$workflow"
  [ "$status" -eq 1 ]
}
