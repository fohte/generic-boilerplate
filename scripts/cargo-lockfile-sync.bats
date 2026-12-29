#!/usr/bin/env bats

workflow_sync_script() {
  yq -r '[.jobs[].steps[] | select(.id == "sync-cargo-lockfiles")][0].run' "$1"
}

locked_demo_version() {
  awk '$0 == "name = \"demo\"" { getline; print $3; exit }' "$1"
}

setup() {
  SCRIPT_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
  TEMP_BASE="${AGENT_TMPDIR:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}}"
  TEST_DIR="$(mktemp -d "$TEMP_BASE/cargo-lockfile-sync.XXXXXX")"
  PROJECT="$TEST_DIR/project"
  REGISTRY="$TEST_DIR/registry"
  CARGO_HOME="$TEST_DIR/cargo-home"
  SYNC_SCRIPT="$TEST_DIR/sync-cargo-lockfiles.sh"
  REGISTRY_PORT_FILE="$TEST_DIR/registry-port"
  REGISTRY_SERVER_PID=
  export CARGO_HOME

  WORKFLOWS=(
    "$REPO_ROOT/.github/workflows/boilerplate-update.yml"
    "$REPO_ROOT/template/.github/workflows/boilerplate-update.yml"
  )
  while IFS= read -r workflow; do
    WORKFLOWS+=("$workflow")
  done < <(rg --files "$REPO_ROOT/generated" -g 'boilerplate-update.yml' | sort)
}

teardown() {
  if [[ -n "$REGISTRY_SERVER_PID" ]]; then
    kill "$REGISTRY_SERVER_PID" 2>/dev/null || true
    wait "$REGISTRY_SERVER_PID" 2>/dev/null || true
  fi
  rm -r "$TEST_DIR"
}

start_registry() {
  cat > "$TEST_DIR/registry-server.py" <<'PYTHON'
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import sys

root = Path(sys.argv[1])
port_file = Path(sys.argv[2])


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        path = root / self.path.split("?", 1)[0].lstrip("/")
        try:
            body = path.read_bytes()
        except OSError:
            self.send_error(404)
            return

        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, _format, *_args):
        pass


server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
port_file.write_text(str(server.server_port))
server.serve_forever()
PYTHON

  python3 "$TEST_DIR/registry-server.py" "$REGISTRY" "$REGISTRY_PORT_FILE" \
    > "$TEST_DIR/registry-server.log" 2>&1 &
  REGISTRY_SERVER_PID=$!

  for _ in {1..100}; do
    [ -s "$REGISTRY_PORT_FILE" ] && return 0
    sleep 0.05
  done

  return 1
}

write_manifest() {
  local version="$1"

  cat > "$PROJECT/Cargo.toml" <<TOML
[package]
name = "lockfile-test"
version = "0.1.0"
edition = "2021"

[dependencies]
demo = { version = "=$version", registry = "test-registry" }
TOML
}

write_registry_index() {
  local first_yanked="$1"

  cat > "$REGISTRY/de/mo/demo" <<JSON
{"name":"demo","vers":"0.1.0","deps":[],"cksum":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","features":{},"yanked":$first_yanked}
{"name":"demo","vers":"0.2.0","deps":[],"cksum":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","features":{},"yanked":false}
JSON
}

run_sync_step() {
  run bash -e -c 'cd "$1" && bash "$2"' _ "$PROJECT" "$SYNC_SCRIPT"
  [ "$status" -eq 0 ]
}

@test "Cargo lockfile sync preserves yanked versions and updates manifest changes" {
  [ "${#WORKFLOWS[@]}" -eq 22 ]

  local workflow expected_script script
  expected_script="$(workflow_sync_script "${WORKFLOWS[0]}")"
  [ -n "$expected_script" ]

  for workflow in "${WORKFLOWS[@]}"; do
    script="$(workflow_sync_script "$workflow")"
    [ "$script" = "$expected_script" ]
    [ "$(rg -F -c 'cargo update --workspace' "$workflow")" -eq 3 ]
    run rg -Fq 'cargo generate-lockfile' "$workflow"
    [ "$status" -eq 1 ]
  done

  printf '%s\n' "$expected_script" > "$SYNC_SCRIPT"
  mkdir -p "$PROJECT/.cargo" "$PROJECT/src" "$REGISTRY/de/mo"
  : > "$PROJECT/src/lib.rs"
  cat > "$REGISTRY/config.json" <<'JSON'
{"dl":"https://example.invalid/{crate}/{version}/download"}
JSON
  write_registry_index false
  start_registry

  cat > "$PROJECT/.cargo/config.toml" <<TOML
[registries.test-registry]
index = "sparse+http://127.0.0.1:$(cat "$REGISTRY_PORT_FILE")/"
TOML
  write_manifest 0.1.0

  (cd "$PROJECT" && cargo generate-lockfile)
  [ "$(locked_demo_version "$PROJECT/Cargo.lock")" = '"0.1.0"' ]

  write_registry_index true
  run_sync_step
  [ "$(locked_demo_version "$PROJECT/Cargo.lock")" = '"0.1.0"' ]

  write_manifest 0.2.0
  run_sync_step
  [ "$(locked_demo_version "$PROJECT/Cargo.lock")" = '"0.2.0"' ]
}
