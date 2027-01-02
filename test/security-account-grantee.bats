#!/usr/bin/env bats
# Regression tests: the sandbox-account sudoers grant is rendered as root with
# the grantee taken from SUDO_USER. An unvalidated grantee (whitespace, a
# newline, sudoers specials) would write extra lines or change how the grant
# parses, so setup must reject anything that is not a plain login name BEFORE it
# creates the account or touches any state.

setup() {
  load "$(dirname "$BATS_TEST_FILENAME")/helper.bash"
  load_libs
  isopod_setup_env
  load_isopod
}
teardown() { isopod_teardown_env; }

@test "valid_grantee accepts plain login names only" {
  local good bad
  for good in dev alice bob_smith user-1 _service jane.doe; do
    valid_grantee "$good" || {
      echo "rejected a valid name: $good" >&2
      return 1
    }
  done
  for bad in 'bad user' $'two\nlines' 'root;ALL=(ALL) NOPASSWD:ALL' 'a"b' "a'b" 'a#b' 'a\\b' '1leading' 'UPPER' '' 'a b c'; do
    if valid_grantee "$bad"; then
      echo "accepted an invalid name: $bad" >&2
      return 1
    fi
  done
}

@test "grantee existence is checked through the system account database" {
  id() {
    [[ "$1" == -u && "$2" == jane.doe ]]
  }

  grantee_exists jane.doe
  ! grantee_exists missing.user
}

@test "account setup rejects a crafted grantee before creating anything" {
  # Stop right after the grantee check would run: record whether setup went on
  # to create the account, and give podman a resolvable path so the only thing
  # that can stop setup early is the grantee validation itself.
  account_require_root() { :; }
  is_macos() { return 1; }
  have() { return 0; }
  cat >"$STUB_DIR/podman" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
  chmod +x "$STUB_DIR/podman"
  cat >"$STUB_DIR/useradd" <<EOF
#!/usr/bin/env bash
printf 'useradd %s\n' "\$*" >>"$STUB_LOG"
exit 0
EOF
  chmod +x "$STUB_DIR/useradd"
  export ISOPOD_ACCOUNT=sandbox-no-such-user

  SUDO_USER='bad user' run cmd_account_setup
  assert_failure
  assert_output --partial 'invalid grantee'
  # Nothing may have been created on the strength of an unvalidated name.
  ! grep -q useradd "$STUB_LOG"
}

@test "account setup rejects a nonexistent grantee before creating anything" {
  account_require_root() { :; }
  is_macos() { return 1; }
  have() { return 0; }
  id() { return 1; }
  cat >"$STUB_DIR/useradd" <<EOF
#!/usr/bin/env bash
printf 'useradd %s\n' "\$*" >>"$STUB_LOG"
exit 0
EOF
  chmod +x "$STUB_DIR/useradd"
  export ISOPOD_ACCOUNT=sandbox-no-such-user

  SUDO_USER='missing.user' run cmd_account_setup
  assert_failure
  assert_output --partial 'does not exist'
  ! grep -q useradd "$STUB_LOG"
}
