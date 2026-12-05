#!/bin/bash
# Exercise fresh, persistent, configured, rejected, and migrated Navidrome app
# containers.

set -euo pipefail

readonly IMAGE="${1:?usage: smoke.sh IMAGE}"
readonly EXPECTED_VERSION="0.65.0"
readonly OLD_IMAGE="docker.io/navidrome/navidrome:0.64.2@sha256:\
38dc2727bfcfd5ede290f8ada114fc90368146f265ae4701ddddbcbe2a44ee52"
readonly ADMIN_USER="admin"
readonly ADMIN_PASSWORD="smoke-admin-password-123"
readonly DEFAULT_NAME="navidrome-smoke-default-$$"
readonly FULL_NAME="navidrome-smoke-full-$$"
readonly RESTORE_NAME="navidrome-smoke-restore-$$"
readonly OLD_UPGRADE_NAME="navidrome-smoke-old-upgrade-$$"
readonly UPGRADE_NAME="navidrome-smoke-upgrade-$$"
TEST_ROOT="$(mktemp -d -t navidrome-smoke.XXXXXX)"
readonly TEST_ROOT
readonly MEDIA_DIR="${TEST_ROOT}/media"
readonly SHARE_DIR="${TEST_ROOT}/share"
readonly DEFAULT_DATA_DIR="${TEST_ROOT}/default-data"
readonly DEFAULT_CONFIG_DIR="${TEST_ROOT}/default-config"
readonly RESTORE_DATA_DIR="${TEST_ROOT}/restore-data"
readonly FULL_DATA_DIR="${TEST_ROOT}/full-data"
readonly FULL_CONFIG_DIR="${TEST_ROOT}/full-config"
readonly UPGRADE_DATA_DIR="${TEST_ROOT}/upgrade-data"
readonly UPGRADE_CONFIG_DIR="${TEST_ROOT}/upgrade-config"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR

CONTAINERS=()
DOCKER_SECURITY_ARGS=()

if [[ -n "${APPARMOR_PROFILE:-}" ]]; then
  DOCKER_SECURITY_ARGS+=(--security-opt "apparmor=${APPARMOR_PROFILE}")
fi
readonly -a DOCKER_SECURITY_ARGS

log() {
  printf '[navidrome-smoke] %s\n' "$*"
}

fail() {
  printf '[navidrome-smoke] ERROR: %s\n' "$*" >&2
  exit 1
}

cleanup() {
  local name

  for name in "${CONTAINERS[@]}"; do
    docker rm --force --volumes "${name}" >/dev/null 2>&1 || true
  done
  # Navidrome runs as root and leaves root-owned SQLite files behind. Use the
  # image itself to remove only this explicitly created temporary tree.
  docker run --rm --entrypoint sh \
    --volume "${TEST_ROOT}:/test:rw" "${IMAGE}" \
    -c 'find /test -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +' \
    >/dev/null 2>&1 || true
  rmdir "${TEST_ROOT}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

prepare_app_dirs() {
  local data_dir="$1"
  local config_dir="$2"
  local options_file="$3"

  mkdir -p -- "${data_dir}" "${config_dir}"
  cp -- "${options_file}" "${data_dir}/options.json"
  chmod 0777 "${data_dir}" "${config_dir}"
}

# Generate small tagged audio fixtures with the ffmpeg shipped in the image.
create_music_fixtures() {
  mkdir -p -- "${MEDIA_DIR}" "${SHARE_DIR}"
  chmod 0777 "${MEDIA_DIR}" "${SHARE_DIR}"
  docker run --rm --entrypoint sh \
    --volume "${MEDIA_DIR}:/media:rw" \
    --volume "${SHARE_DIR}:/share:rw" \
    "${IMAGE}" -c '
set -eu
make_track() {
  directory="$1"
  title="$2"
  track="$3"
  mkdir -p "${directory}"
  ffmpeg -loglevel error -f lavfi -i "sine=frequency=440:duration=1" \
    -metadata "title=${title}" \
    -metadata "artist=Smoke Artist" \
    -metadata "album=Smoke Album" \
    -metadata "track=${track}" \
    "${directory}/${track} ${title}.mp3"
}
make_track "/media/music/Smoke Artist/Smoke Album" "Media Song" 1
make_track "/media/music/Smoke Artist/Smoke Album" "Second Song" 2
make_track "/share/navidrome-smoke/library/Smoke Artist/Smoke Album" \
  "Share Song" 1
chmod -R a+rwX /media /share
'
  # A link that escapes the allowed mappings must be rejected by the wrapper.
  ln -s /data "${SHARE_DIR}/escape"
}

start_app() {
  local name="$1"
  local data_dir="$2"
  local config_dir="$3"

  CONTAINERS+=("${name}")
  docker run --detach --name "${name}" \
    --publish 127.0.0.1::4533 \
    --volume "${data_dir}:/data:rw" \
    --volume "${config_dir}:/config:rw" \
    --volume "${MEDIA_DIR}:/media:ro" \
    --volume "${SHARE_DIR}:/share:ro" \
    "${DOCKER_SECURITY_ARGS[@]}" \
    "${IMAGE}" >/dev/null
}

wait_for_health() {
  local name="$1"
  local attempt

  for ((attempt = 1; attempt <= 120; attempt += 1)); do
    if ! docker inspect --format '{{.State.Running}}' "${name}" \
      2>/dev/null | grep -qx true; then
      docker logs "${name}" >&2 || true
      return 1
    fi
    if docker exec "${name}" curl --fail --silent \
      http://127.0.0.1:4533/ping >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  docker logs "${name}" >&2 || true
  return 1
}

wait_for_stop() {
  local name="$1"
  local attempt

  for ((attempt = 1; attempt <= 60; attempt += 1)); do
    if docker inspect --format '{{.State.Running}}' "${name}" \
      2>/dev/null | grep -qx false; then
      return 0
    fi
    sleep 1
  done
  docker logs "${name}" >&2 || true
  return 1
}

stop_cleanly() {
  local name="$1"

  docker stop --time 30 "${name}" >/dev/null
  wait_for_stop "${name}"
  [[ "$(docker inspect --format '{{.State.ExitCode}}' "${name}")" == "0" ]] \
    || { docker logs "${name}" >&2 || true; return 1; }
}

assert_profile() {
  local name="$1"

  if [[ -n "${APPARMOR_PROFILE:-}" ]]; then
    docker exec "${name}" grep -Fq "${APPARMOR_PROFILE}" \
      /proc/1/attr/current \
      || { docker logs "${name}" >&2 || true; return 1; }
  fi
}

container_environment() {
  local name="$1"

  docker exec "${name}" sh -c 'tr "\000" "\n" </proc/1/environ'
}

assert_environment() {
  local environment="$1"
  local expected="$2"

  grep -Fqx "${expected}" <<<"${environment}" \
    || fail "missing environment entry: ${expected%%=*}"
}

refute_environment() {
  local environment="$1"
  local name="$2"

  if grep -Fq "${name}=" <<<"${environment}"; then
    fail "unexpected environment entry: ${name}"
  fi
}

create_admin() {
  local name="$1"
  local base_path="${2:-}"
  local response

  response="$(docker exec "${name}" curl --fail --silent --show-error \
    --header 'content-type: application/json' \
    --data "{\"username\":\"${ADMIN_USER}\",\"password\":\"${ADMIN_PASSWORD}\"}" \
    "http://127.0.0.1:4533${base_path}/auth/createAdmin")"
  jq -e '.isAdmin == true' <<<"${response}" >/dev/null
}

subsonic() {
  local name="$1"
  local endpoint="$2"
  local base_path="${3:-}"

  docker exec "${name}" curl --fail --silent --show-error --get \
    --data-urlencode "u=${ADMIN_USER}" \
    --data-urlencode "p=${ADMIN_PASSWORD}" \
    --data-urlencode v=1.16.1 \
    --data-urlencode c=ha-smoke \
    --data-urlencode f=json \
    "http://127.0.0.1:4533${base_path}/rest/${endpoint}"
}

assert_subsonic_login() {
  local name="$1"
  local expected_version="$2"
  local base_path="${3:-}"

  subsonic "${name}" ping "${base_path}" \
    | jq -e --arg version "${expected_version}" \
      '."subsonic-response".status == "ok"
      and (."subsonic-response".serverVersion | startswith($version))' \
      >/dev/null \
    || fail "Subsonic login failed for ${name}"
}

scan_count() {
  local name="$1"
  local base_path="${2:-}"

  subsonic "${name}" getScanStatus "${base_path}" \
    | jq -er '."subsonic-response".scanStatus
      | select(.scanning == false) | .count'
}

wait_for_scan_count() {
  local name="$1"
  local expected="$2"
  local base_path="${3:-}"
  local attempt

  for ((attempt = 1; attempt <= 60; attempt += 1)); do
    if [[ "$(scan_count "${name}" "${base_path}" 2>/dev/null)" \
      == "${expected}" ]]; then
      return 0
    fi
    sleep 1
  done
  docker logs "${name}" >&2 || true
  fail "${name} did not index ${expected} tracks"
}

assert_host_port_contract() {
  local name="$1"
  local host_port

  host_port="$(docker port "${name}" 4533/tcp | awk -F: 'NR == 1 {print $NF}')"
  [[ "${host_port}" =~ ^[0-9]+$ ]]
  curl --fail --silent --show-error \
    "http://127.0.0.1:${host_port}/ping" >/dev/null
}

file_sha256() {
  local name="$1"
  local path="$2"

  docker exec "${name}" sha256sum "${path}" | awk '{print $1}'
}

assert_no_secret_leaks() {
  local name="$1"
  local logs
  local secret

  logs="$(docker logs "${name}" 2>&1)"
  for secret in \
    "${ADMIN_PASSWORD}" \
    smoke-lastfm-key-must-not-leak \
    smoke-lastfm-secret-must-not-leak \
    "$(docker exec "${name}" cat /data/password_encryption_key)"; do
    if grep -Fq -- "${secret}" <<<"${logs}"; then
      fail "a secret appeared in ${name} logs"
    fi
  done
}

assert_rejected() {
  local label="$1"
  local options_json="$2"
  local expected_message="$3"
  local name="navidrome-smoke-invalid-${label}-$$"
  local data_dir="${TEST_ROOT}/invalid-${label}"
  local output

  mkdir -p -- "${data_dir}"
  printf '%s\n' "${options_json}" >"${data_dir}/options.json"
  chmod 0777 "${data_dir}"
  CONTAINERS+=("${name}")
  if output="$(docker run --name "${name}" \
    --volume "${data_dir}:/data:rw" \
    --volume "${MEDIA_DIR}:/media:ro" \
    --volume "${SHARE_DIR}:/share:ro" \
    "${DOCKER_SECURITY_ARGS[@]}" \
    "${IMAGE}" 2>&1)"; then
    fail "invalid options unexpectedly started: ${label}"
  fi
  grep -Fq -- "${expected_message}" <<<"${output}" \
    || { printf '%s\n' "${output}" >&2; fail "wrong rejection: ${label}"; }
  if grep -Fq smoke-lastfm-secret-must-not-leak <<<"${output}"; then
    fail "secret leaked while rejecting options: ${label}"
  fi
}

run_default_test() {
  local environment
  local key_hash

  log "testing a fresh install, scan, restart, and cold backup restore"
  prepare_app_dirs "${DEFAULT_DATA_DIR}" "${DEFAULT_CONFIG_DIR}" \
    "${SCRIPT_DIR}/options-default.json"
  start_app "${DEFAULT_NAME}" "${DEFAULT_DATA_DIR}" "${DEFAULT_CONFIG_DIR}"
  wait_for_health "${DEFAULT_NAME}"
  assert_profile "${DEFAULT_NAME}"
  assert_host_port_contract "${DEFAULT_NAME}"
  create_admin "${DEFAULT_NAME}"
  assert_subsonic_login "${DEFAULT_NAME}" "${EXPECTED_VERSION}"
  wait_for_scan_count "${DEFAULT_NAME}" 2

  environment="$(container_environment "${DEFAULT_NAME}")"
  assert_environment "${environment}" ND_DATAFOLDER=/data/navidrome
  assert_environment "${environment}" ND_MUSICFOLDER=/media/music
  assert_environment "${environment}" ND_CONFIGFILE=/config/navidrome.toml
  assert_environment "${environment}" ND_LOGLEVEL=info
  assert_environment "${environment}" ND_SCANNER_SCANONSTARTUP=true
  assert_environment "${environment}" ND_ENABLEINSIGHTSCOLLECTOR=false
  refute_environment "${environment}" ND_SCANNER_WATCHERWAIT
  refute_environment "${environment}" ND_SCANNER_SCHEDULE
  refute_environment "${environment}" ND_BASEURL
  refute_environment "${environment}" ND_LASTFM_APIKEY

  docker exec "${DEFAULT_NAME}" test -s /data/navidrome/navidrome.db
  [[ "$(docker exec "${DEFAULT_NAME}" stat -c %a \
    /data/password_encryption_key)" == "600" ]]
  key_hash="$(file_sha256 "${DEFAULT_NAME}" /data/password_encryption_key)"
  assert_no_secret_leaks "${DEFAULT_NAME}"
  stop_cleanly "${DEFAULT_NAME}"

  docker start "${DEFAULT_NAME}" >/dev/null
  wait_for_health "${DEFAULT_NAME}"
  assert_subsonic_login "${DEFAULT_NAME}" "${EXPECTED_VERSION}"
  wait_for_scan_count "${DEFAULT_NAME}" 2
  [[ "$(file_sha256 "${DEFAULT_NAME}" /data/password_encryption_key)" \
    == "${key_hash}" ]] || fail "password encryption key changed on restart"
  stop_cleanly "${DEFAULT_NAME}"

  mkdir -p -- "${RESTORE_DATA_DIR}"
  chmod 0777 "${RESTORE_DATA_DIR}"
  docker run --rm --entrypoint sh \
    --volume "${DEFAULT_DATA_DIR}:/source:ro" \
    --volume "${RESTORE_DATA_DIR}:/destination:rw" \
    "${IMAGE}" -c 'cp -a /source/. /destination/'
  start_app "${RESTORE_NAME}" "${RESTORE_DATA_DIR}" "${DEFAULT_CONFIG_DIR}"
  wait_for_health "${RESTORE_NAME}"
  assert_profile "${RESTORE_NAME}"
  assert_subsonic_login "${RESTORE_NAME}" "${EXPECTED_VERSION}"
  wait_for_scan_count "${RESTORE_NAME}" 2
  stop_cleanly "${RESTORE_NAME}"
}

run_full_options_test() {
  local environment
  local index

  log "testing all option mappings and the optional config file"
  prepare_app_dirs "${FULL_DATA_DIR}" "${FULL_CONFIG_DIR}" \
    "${SCRIPT_DIR}/options-full.json"
  # App options take precedence over the file: ScanOnStartup stays disabled.
  cat >"${FULL_CONFIG_DIR}/navidrome.toml" <<'TOML'
UIWelcomeMessage = "Home Assistant smoke welcome"

[Scanner]
ScanOnStartup = true
TOML
  start_app "${FULL_NAME}" "${FULL_DATA_DIR}" "${FULL_CONFIG_DIR}"
  wait_for_health "${FULL_NAME}"
  assert_profile "${FULL_NAME}"

  environment="$(container_environment "${FULL_NAME}")"
  assert_environment "${environment}" \
    ND_MUSICFOLDER=/share/navidrome-smoke/library
  assert_environment "${environment}" ND_LOGLEVEL=debug
  assert_environment "${environment}" ND_SCANNER_SCANONSTARTUP=false
  assert_environment "${environment}" ND_SCANNER_WATCHERWAIT=0
  assert_environment "${environment}" 'ND_SCANNER_SCHEDULE=@every 12h'
  assert_environment "${environment}" ND_BASEURL=/navidrome
  assert_environment "${environment}" ND_ENABLEINSIGHTSCOLLECTOR=false
  assert_environment "${environment}" \
    ND_LASTFM_APIKEY=smoke-lastfm-key-must-not-leak
  assert_environment "${environment}" \
    ND_LASTFM_SECRET=smoke-lastfm-secret-must-not-leak

  index="$(docker exec "${FULL_NAME}" curl --fail --silent --show-error \
    --location http://127.0.0.1:4533/navidrome/app/)"
  grep -Fq 'Home Assistant smoke welcome' <<<"${index}" \
    || fail "the optional navidrome.toml was not loaded"

  create_admin "${FULL_NAME}" /navidrome
  assert_subsonic_login "${FULL_NAME}" "${EXPECTED_VERSION}" /navidrome
  [[ "$(scan_count "${FULL_NAME}" /navidrome)" == "0" ]] \
    || fail "scan_on_startup=false did not override navidrome.toml"
  subsonic "${FULL_NAME}" startScan /navidrome >/dev/null
  wait_for_scan_count "${FULL_NAME}" 1 /navidrome
  assert_no_secret_leaks "${FULL_NAME}"
  stop_cleanly "${FULL_NAME}"
}

run_rejection_test() {
  log "testing rejected options"
  assert_rejected outside-mapping \
    '{"music_folder":"/config/music","lastfm_secret":"smoke-lastfm-secret-must-not-leak"}' \
    'music_folder must be an absolute path below /media or /share'
  assert_rejected traversal \
    '{"music_folder":"/media/../data"}' \
    'music_folder must be an absolute path below /media or /share'
  assert_rejected symlink-escape \
    '{"music_folder":"/share/escape"}' \
    'music_folder must not resolve outside /media or /share'
  assert_rejected log-level \
    '{"log_level":"verbose"}' \
    'log_level must be error, warn, info, debug, or trace'
  assert_rejected base-url \
    '{"base_url":"navidrome"}' \
    'base_url must be a path such as /music or an http(s) URL'
  assert_rejected boolean-type \
    '{"scan_on_startup":"yes"}' \
    'scan_on_startup must be a Boolean'
}

run_upgrade_test() {
  local old_data="${UPGRADE_DATA_DIR}/navidrome"

  log "testing migration of a standalone Navidrome 0.64.2 data directory"
  prepare_app_dirs "${UPGRADE_DATA_DIR}" "${UPGRADE_CONFIG_DIR}" \
    "${SCRIPT_DIR}/options-default.json"
  mkdir -p -- "${old_data}"
  chmod 0777 "${old_data}"

  CONTAINERS+=("${OLD_UPGRADE_NAME}")
  docker run --detach --name "${OLD_UPGRADE_NAME}" \
    --volume "${old_data}:/data:rw" \
    --volume "${MEDIA_DIR}/music:/music:ro" \
    "${OLD_IMAGE}" >/dev/null
  wait_for_health "${OLD_UPGRADE_NAME}"
  create_admin "${OLD_UPGRADE_NAME}"
  assert_subsonic_login "${OLD_UPGRADE_NAME}" 0.64.2
  wait_for_scan_count "${OLD_UPGRADE_NAME}" 2
  stop_cleanly "${OLD_UPGRADE_NAME}"

  # Passwords stored with upstream's default key must be re-encrypted with the
  # app's generated key on first start.
  start_app "${UPGRADE_NAME}" "${UPGRADE_DATA_DIR}" "${UPGRADE_CONFIG_DIR}"
  wait_for_health "${UPGRADE_NAME}"
  assert_profile "${UPGRADE_NAME}"
  assert_subsonic_login "${UPGRADE_NAME}" "${EXPECTED_VERSION}"
  wait_for_scan_count "${UPGRADE_NAME}" 2
  grep -Fq 'New PasswordEncryptionKey set. Encrypting all passwords' \
    <<<"$(docker logs "${UPGRADE_NAME}" 2>&1)" \
    || fail "existing passwords were not re-encrypted"
  stop_cleanly "${UPGRADE_NAME}"

  docker start "${UPGRADE_NAME}" >/dev/null
  wait_for_health "${UPGRADE_NAME}"
  assert_subsonic_login "${UPGRADE_NAME}" "${EXPECTED_VERSION}"
  stop_cleanly "${UPGRADE_NAME}"
}

main() {
  command -v docker >/dev/null 2>&1 || fail "docker is required"
  command -v jq >/dev/null 2>&1 || fail "jq is required"
  command -v curl >/dev/null 2>&1 || fail "curl is required"
  create_music_fixtures
  run_default_test
  run_full_options_test
  run_rejection_test
  run_upgrade_test
  log "all Navidrome smoke and migration checks passed"
}

main "$@"
