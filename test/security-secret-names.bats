#!/usr/bin/env bats
# Regression tests: secret names must be validated on EVERY path that reaches
# the store, not just `secret set` / create --secret. The file backend joins the
# name onto $SECRETS_DIR, so an unvalidated name is a path traversal: `secret rm
# ../../x` deleted an arbitrary user file, and a read/store with the same shape
# read/wrote outside the store.

setup() {
  load "$(dirname "$BATS_TEST_FILENAME")/helper.bash"
  load_libs
  isopod_setup_env
  load_isopod
  export ISOPOD_SECRET_BACKEND=file
  mkdir -p "$SECRETS_DIR"
  # A file OUTSIDE the store that no secret operation may touch.
  export OUTSIDE="$TEST_TMP/outside"
  mkdir -p "$OUTSIDE"
  printf 'host-file-contents' >"$OUTSIDE/keep.txt"
  # Relative path from the store to that outside file, whatever the depth.
  export OUTSIDE_REL
  OUTSIDE_REL="$(realpath --relative-to="$SECRETS_DIR" "$OUTSIDE")"
}
teardown() { isopod_teardown_env; }

# Feed a value on stdin, the way `secret set` does, with a caller-chosen name.
store_named() { printf 'changed' | secret_store_set "$1"; }

@test "secret rm refuses a traversal name and leaves outside files alone" {
  run cmd_secret rm "$OUTSIDE_REL/keep.txt"
  assert_failure
  [ -f "$OUTSIDE/keep.txt" ]
}

@test "secret rm still removes a real, valid secret" {
  printf 'tok' >"$SECRETS_DIR/TOK"
  cmd_secret rm TOK
  [ ! -e "$SECRETS_DIR/TOK" ]
}

@test "secret_store_get with a traversal name returns 1, not outside contents" {
  run secret_store_get "$OUTSIDE_REL/keep.txt"
  assert_failure
  refute_output --partial 'host-file-contents'
}

@test "secret_store_get still reads a valid secret" {
  printf 'tok-value' >"$SECRETS_DIR/TOK"
  run secret_store_get TOK
  assert_success
  assert_output 'tok-value'
}

@test "secret_store_set with a traversal name dies instead of writing outside" {
  run store_named "$OUTSIDE_REL/planted.txt"
  assert_failure
  [ ! -e "$OUTSIDE/planted.txt" ]
}

@test "secret_store_set with a traversal name cannot overwrite an outside file" {
  run store_named "$OUTSIDE_REL/keep.txt"
  assert_failure
  [ "$(cat "$OUTSIDE/keep.txt")" = 'host-file-contents' ]
}

@test "secret_store_set still stores a valid secret" {
  printf 'tok-value' | secret_store_set TOK
  [ "$(cat "$SECRETS_DIR/TOK")" = 'tok-value' ]
}

@test "secret rm rejects absolute paths, empty-ish names and shell metacharacters" {
  local n
  for n in '/etc/passwd' 'a b' 'x;id' '$(id)' '9leading' '../..' 'a/b'; do
    run cmd_secret rm "$n"
    assert_failure
  done
  [ -f "$OUTSIDE/keep.txt" ]
}
