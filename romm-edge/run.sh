#!/bin/bash
#
# Configure RomM (edge) from Home Assistant app options and start the
# upstream RomM pre-release.

set -euo pipefail

readonly OPTIONS_FILE="/data/options.json"
readonly SECRET_FILE="/data/romm_auth_secret_key"
readonly REDIS_DATA_PATH="/data/redis"
readonly UPSTREAM_LIBRARY_PATH="/romm/library"
readonly SUPERVISOR_URL="${SUPERVISOR_URL:-http://supervisor}"
readonly MYSQL_SERVICE_URL="${SUPERVISOR_URL}/services/mysql"
readonly DEFAULT_STORAGE_PATH="/share/romm-edge"
readonly DEFAULT_DATABASE_NAME="romm_edge"
readonly DEFAULT_LOG_LEVEL="INFO"
readonly DEFAULT_RESCAN_CRON="0 3 * * *"
readonly DEFAULT_WEB_SERVER_CONCURRENCY=2
readonly DEFAULT_SCAN_WORKERS=2
readonly SERVICE_RETRIES=60
readonly DATABASE_RETRIES=60

MYSQL_CLIENT_FILE=""

log() {
  printf '[romm] %s\n' "$*"
}

fail() {
  printf '[romm] ERROR: %s\n' "$*" >&2
  exit 1
}

cleanup() {
  if [[ -n "${MYSQL_CLIENT_FILE}" ]]; then
    rm -f "${MYSQL_CLIENT_FILE}"
  fi
}

option_string() {
  local key="$1"
  local default_value="$2"

  jq -er \
    --arg key "${key}" \
    --arg default_value "${default_value}" \
    'if has($key) and .[$key] != null then
      .[$key]
    else
      $default_value
    end' \
    "${OPTIONS_FILE}"
}

option_bool() {
  local key="$1"
  local default_value="$2"

  jq -r \
    --arg key "${key}" \
    --argjson default_value "${default_value}" \
    'if has($key) and .[$key] != null then
      .[$key]
    else
      $default_value
    end' \
    "${OPTIONS_FILE}"
}

option_int() {
  local key="$1"
  local default_value="$2"
  local minimum="$3"
  local maximum="$4"

  jq -er \
    --arg key "${key}" \
    --argjson default_value "${default_value}" \
    --argjson minimum "${minimum}" \
    --argjson maximum "${maximum}" \
    'if has($key) and .[$key] != null then .[$key] else $default_value end
    | if type == "number" and . == floor
        and . >= $minimum and . <= $maximum
      then tostring
      else error("out of range")
      end' \
    "${OPTIONS_FILE}" 2>/dev/null
}

optional_string() {
  local key="$1"

  jq -er \
    --arg key "${key}" \
    'select(has($key) and .[$key] != null and .[$key] != "")
    | .[$key]' \
    "${OPTIONS_FILE}" 2>/dev/null || true
}

service_field() {
  local response="$1"
  local field="$2"

  jq -er \
    --arg field "${field}" \
    '(.data // .)[$field] | select(. != null and . != "")' \
    <<<"${response}"
}

wait_for_mysql_service() {
  local response=""
  local attempt

  for ((attempt = 1; attempt <= SERVICE_RETRIES; attempt += 1)); do
    if response="$(
      curl \
        --fail \
        --silent \
        --show-error \
        --header "Authorization: Bearer ${SUPERVISOR_TOKEN}" \
        --header "Content-Type: application/json" \
        "${MYSQL_SERVICE_URL}" 2>/dev/null
    )" && service_field "${response}" "host" >/dev/null; then
      printf '%s' "${response}"
      return 0
    fi

    log \
      "Waiting for the Home Assistant MariaDB service" \
      "(${attempt}/${SERVICE_RETRIES})..." >&2
    sleep 2
  done

  return 1
}

write_mysql_client_file() {
  local host="$1"
  local port="$2"
  local user="$3"
  local password="$4"

  MYSQL_CLIENT_FILE="$(mktemp)"
  chmod 0600 "${MYSQL_CLIENT_FILE}"
  {
    printf '[client]\n'
    printf 'host=%s\n' "${host}"
    printf 'port=%s\n' "${port}"
    printf 'user=%s\n' "${user}"
    printf 'password=%s\n' "${password}"
  } >"${MYSQL_CLIENT_FILE}"
}

wait_for_database() {
  local attempt

  for ((attempt = 1; attempt <= DATABASE_RETRIES; attempt += 1)); do
    if mariadb \
      --defaults-extra-file="${MYSQL_CLIENT_FILE}" \
      --execute="SELECT 1" >/dev/null 2>&1; then
      return 0
    fi

    log "Waiting for MariaDB (${attempt}/${DATABASE_RETRIES})..."
    sleep 2
  done

  return 1
}

create_auth_secret() {
  if [[ ! -s "${SECRET_FILE}" ]]; then
    umask 077
    python3 -c \
      'import secrets; print(secrets.token_hex(32))' >"${SECRET_FILE}"
  fi

  chmod 0600 "${SECRET_FILE}"
}

# RomM 5.3+ no longer auto-detects a `{platform}/roms` library and refuses to
# start until the layout is declared. Libraries created by earlier app versions
# relied on that detection, so declare it for them before RomM starts. The
# file is only rewritten when it holds the empty placeholder this app creates,
# or extended when it has no `filesystem` section; anything else is left for
# the user, with RomM's own error explaining the required change.
declare_library_structure() {
  local config_file="$1"
  local library_path="$2"

  python3 - "${config_file}" "${library_path}" <<'PY'
import glob
import os
import shutil
import sys

import yaml

config_file, library_path = sys.argv[1:]
TEMPLATE = (
    "filesystem:\n"
    "  structure:\n"
    '    default: "{platform}/roms/{game}"\n'
    '    firmware: "{platform}/bios"\n'
)


def log(message):
    print(f"[romm] {message}", flush=True)


# Mirror RomM's detection: a root-level `roms` folder means the default
# layout, and only `<platform>/roms` folders mean the platform-first layout.
if os.path.isdir(os.path.join(library_path, "roms")):
    sys.exit(0)
if not any(
    os.path.isdir(path)
    for path in glob.iglob(os.path.join(glob.escape(library_path), "*", "roms"))
):
    sys.exit(0)

with open(config_file, encoding="utf-8") as handle:
    original = handle.read()
try:
    config = yaml.safe_load(original) or {}
except yaml.YAMLError:
    sys.exit(0)  # RomM reports the syntax error itself.
if not isinstance(config, dict):
    sys.exit(0)

filesystem = config.get("filesystem")
if isinstance(filesystem, dict):
    if {"roms_folder", "firmware_folder"} & filesystem.keys():
        sys.exit(0)  # RomM migrates the retired keys itself.
    structure = filesystem.get("structure")
    if isinstance(structure, dict) and "default" in {
        str(key).lower() for key in structure
    }:
        sys.exit(0)

if original.strip() in ("", "{}"):
    updated = TEMPLATE
elif filesystem is None and not original.lstrip().startswith("{"):
    updated = original.rstrip("\n") + "\n\n" + TEMPLATE
else:
    log(
        "WARNING: the library uses the {platform}/roms layout, but "
        "config.yml already has a filesystem section. Add "
        'filesystem.structure.default: "{platform}/roms/{game}" and '
        'filesystem.structure.firmware: "{platform}/bios" to it.'
    )
    sys.exit(0)

reparsed = yaml.safe_load(updated)
if reparsed.get("filesystem", {}).get("structure", {}).get("default") != (
    "{platform}/roms/{game}"
):
    log("WARNING: unable to declare the library layout in config.yml")
    sys.exit(0)

backup = f"{config_file}.bak"
shutil.copy2(config_file, backup)
temporary = f"{config_file}.tmp"
with open(temporary, "w", encoding="utf-8") as handle:
    handle.write(updated)
shutil.copymode(config_file, temporary)
os.replace(temporary, config_file)
log(
    "Declared the existing {platform}/roms library layout in config.yml "
    f"for RomM 5.3+; the previous file was saved as {backup}"
)
PY
}

export_optional_secret() {
  local option_name="$1"
  local environment_name="$2"
  local value

  value="$(optional_string "${option_name}")"
  if [[ -n "${value}" ]]; then
    export "${environment_name}=${value}"
  fi
}

main() {
  local storage_path
  local database_name
  local log_level
  local mysql_response
  local db_host
  local db_port
  local db_user
  local db_password
  local base_url

  [[ -f "${OPTIONS_FILE}" ]] \
    || fail "Missing Home Assistant options file: ${OPTIONS_FILE}"
  [[ -n "${SUPERVISOR_TOKEN:-}" ]] \
    || fail "SUPERVISOR_TOKEN is not set"

  storage_path="$(
    option_string "storage_path" "${DEFAULT_STORAGE_PATH}"
  )"
  storage_path="$(
    python3 -c \
      'import os, sys; print(os.path.realpath(sys.argv[1]))' \
      "${storage_path}"
  )"
  database_name="$(
    option_string "database_name" "${DEFAULT_DATABASE_NAME}"
  )"
  log_level="$(option_string "log_level" "${DEFAULT_LOG_LEVEL}")"

  case "${storage_path}" in
    /share/*) ;;
    *) fail "storage_path must be a directory below /share" ;;
  esac

  if [[ -z "${database_name}" ]] \
    || [[ "${database_name}" =~ [^A-Za-z0-9_] ]]; then
    fail "database_name may contain only letters, numbers, and underscores"
  fi

  WEB_SERVER_CONCURRENCY="$(
    option_int "web_server_concurrency" \
      "${DEFAULT_WEB_SERVER_CONCURRENCY}" 1 8
  )" || fail "web_server_concurrency must be a whole number from 1 to 8"
  SCAN_WORKERS="$(
    option_int "scan_workers" "${DEFAULT_SCAN_WORKERS}" 1 8
  )" || fail "scan_workers must be a whole number from 1 to 8"

  mysql_response="$(wait_for_mysql_service)" \
    || fail "The Home Assistant MariaDB service is unavailable"
  db_host="$(service_field "${mysql_response}" "host")"
  db_port="$(service_field "${mysql_response}" "port")"
  db_user="$(service_field "${mysql_response}" "username")"
  db_password="$(service_field "${mysql_response}" "password")"

  write_mysql_client_file \
    "${db_host}" \
    "${db_port}" \
    "${db_user}" \
    "${db_password}"
  wait_for_database || fail "MariaDB did not become ready"

  log "Ensuring MariaDB database '${database_name}' exists"
  mariadb \
    --defaults-extra-file="${MYSQL_CLIENT_FILE}" \
    --execute="CREATE DATABASE IF NOT EXISTS \`${database_name}\`
      CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"

  mkdir -p \
    "${storage_path}/assets" \
    "${storage_path}/config" \
    "${storage_path}/library" \
    "${storage_path}/resources" \
    "${storage_path}/sync" \
    "${REDIS_DATA_PATH}"
  chown romm:romm "${REDIS_DATA_PATH}"

  if [[ -e "${UPSTREAM_LIBRARY_PATH}" ]] \
    && [[ ! -L "${UPSTREAM_LIBRARY_PATH}" ]]; then
    fail \
      "Cannot link ${UPSTREAM_LIBRARY_PATH} to ${storage_path}/library:" \
      "the upstream path already exists and is not a symbolic link"
  fi
  ln -sfn "${storage_path}/library" "${UPSTREAM_LIBRARY_PATH}"

  if [[ ! -f "${storage_path}/config/config.yml" ]]; then
    printf '{}\n' >"${storage_path}/config/config.yml"
  fi
  declare_library_structure \
    "${storage_path}/config/config.yml" \
    "${storage_path}/library"

  create_auth_secret

  KIOSK_MODE="$(option_bool "kiosk_mode" false)"
  ENABLE_RESCAN_ON_FILESYSTEM_CHANGE="$(
    option_bool "enable_rescan_on_filesystem_change" false
  )"
  ENABLE_SCHEDULED_RESCAN="$(
    option_bool "enable_scheduled_rescan" false
  )"
  ENABLE_SCHEDULED_CLEANUP_ORPHANED_RESOURCES="$(
    option_bool "enable_scheduled_cleanup_orphaned_resources" false
  )"
  SCHEDULED_RESCAN_CRON="$(
    option_string "scheduled_rescan_cron" "${DEFAULT_RESCAN_CRON}"
  )"
  ROMM_SESSION_SECURE_COOKIE="$(
    option_bool "session_secure_cookie" false
  )"
  DISABLE_EMULATOR_JS="$(option_bool "disable_emulator_js" false)"
  DISABLE_RUFFLE_RS="$(option_bool "disable_ruffle_rs" false)"
  DISABLE_JSDOS="$(option_bool "disable_jsdos" false)"
  DISABLE_PICO8="$(option_bool "disable_pico8" false)"
  DISABLE_EASYRPG="$(option_bool "disable_easyrpg" false)"
  HASHEOUS_API_ENABLED="$(option_bool "hasheous_api_enabled" true)"

  export DB_HOST="${db_host}"
  export DB_PORT="${db_port}"
  export DB_NAME="${database_name}"
  export DB_USER="${db_user}"
  export DB_PASSWD="${db_password}"
  export ROMM_DB_DRIVER="mariadb"
  export ROMM_AUTH_SECRET_KEY_FILE="${SECRET_FILE}"
  export ROMM_BASE_PATH="${storage_path}"
  export ROMM_PORT="8080"
  export LOGLEVEL="${log_level}"
  export KIOSK_MODE
  export ENABLE_RESCAN_ON_FILESYSTEM_CHANGE
  export ENABLE_SCHEDULED_RESCAN
  export ENABLE_SCHEDULED_CLEANUP_ORPHANED_RESOURCES
  export SCHEDULED_RESCAN_CRON
  export ROMM_SESSION_SECURE_COOKIE
  export DISABLE_EMULATOR_JS
  export DISABLE_RUFFLE_RS
  export DISABLE_JSDOS
  export DISABLE_PICO8
  export DISABLE_EASYRPG
  export HASHEOUS_API_ENABLED
  export WEB_SERVER_CONCURRENCY
  export SCAN_WORKERS

  base_url="$(optional_string "base_url")"
  if [[ -n "${base_url}" ]]; then
    export ROMM_BASE_URL="${base_url}"
  fi

  export_optional_secret "igdb_client_id" "IGDB_CLIENT_ID"
  export_optional_secret "igdb_client_secret" "IGDB_CLIENT_SECRET"
  export_optional_secret "screenscraper_user" "SCREENSCRAPER_USER"
  export_optional_secret "screenscraper_password" "SCREENSCRAPER_PASSWORD"
  export_optional_secret \
    "retroachievements_api_key" \
    "RETROACHIEVEMENTS_API_KEY"
  export_optional_secret "steamgriddb_api_key" "STEAMGRIDDB_API_KEY"
  export_optional_secret "mobygames_api_key" "MOBYGAMES_API_KEY"

  cleanup
  trap - EXIT

  log "Starting RomM 5.5.0-beta.3 (edge)"
  exec /docker-entrypoint.sh /init
}

trap cleanup EXIT
main "$@"
