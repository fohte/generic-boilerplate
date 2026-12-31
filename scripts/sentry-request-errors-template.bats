#!/usr/bin/env bats

setup() {
  SCRIPT_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
}

@test "Node.js web apps include the shared Sentry request error handler rule" {
  local agents="$REPO_ROOT/generated/node/AGENTS.md"

  run grep -Fq 'Register the framework' "$agents"
  [ "$status" -eq 0 ]

  run grep -Fq '`app.onError`' "$agents"
  [ "$status" -eq 0 ]

  run grep -Fq "['api.unhandled-error', '{{ default }}']" "$agents"
  [ "$status" -eq 0 ]

  run grep -Fq 'Do not send expected 4xx errors.' "$agents"
  [ "$status" -eq 0 ]
}

@test "Rust web apps include the Sentry request error logging rule" {
  local agents="$REPO_ROOT/generated/rust-web-app/AGENTS.md"

  run grep -Fq 'tracing::error!(error = %error, "request failed")' "$agents"
  [ "$status" -eq 0 ]

  run grep -Fq 'Do not send expected 4xx errors.' "$agents"
  [ "$status" -eq 0 ]
}

@test "web app subpackages include their language-specific Sentry request rules" {
  local agents="$REPO_ROOT/generated/monorepo-node-rust-web-app/AGENTS.md"

  run grep -Fq 'Register the framework' "$agents"
  [ "$status" -eq 0 ]

  run grep -Fq 'tracing::error!(error = %error, "request failed")' "$agents"
  [ "$status" -eq 0 ]
}

@test "Node.js web app subpackages without tests include the request error rule" {
  local agents="$REPO_ROOT/generated/rust-with-node-subpackage/AGENTS.md"

  run grep -Fq '`app.onError`' "$agents"
  [ "$status" -eq 0 ]
}

@test "projects without web apps omit the Sentry request error rules" {
  local base_agents="$REPO_ROOT/generated/base/AGENTS.md"
  local monorepo_agents="$REPO_ROOT/generated/node-rust-subpackage-db/AGENTS.md"

  run grep -Fq '## Sentry request error reporting' "$base_agents"
  [ "$status" -eq 1 ]

  run grep -Fq '## Sentry request error reporting' "$monorepo_agents"
  [ "$status" -eq 1 ]
}
