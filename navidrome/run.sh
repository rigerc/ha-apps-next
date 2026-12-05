#!/bin/bash
#
# Configure Navidrome from Home Assistant app options and start upstream
# Navidrome.

set -euo pipefail

readonly OPTIONS_FILE="/data/options.json"
readonly DATA_DIR="/data/navidrome"
readonly KEY_FILE="/data/password_encryption_key"
readonly CONFIG_FILE="/config/navidrome.toml"
readonly NAVIDROME_BIN="/app/navidrome"
readonly DEFAULT_MUSIC_FOLDER="/media/music"
readonly DEFAULT_LOG_LEVEL="info"

log() {
  printf '[navidrome] %s\n' "$*"
}

fail() {
  printf '[navidrome] ERROR: %s\n' "$*" >&2
  exit 1
}

# Print a string option, the default when it is absent or null, and fail when
# it has another JSON type.
option_string() {
  local key="$1"
  local default_value="$2"

  jq -er \
    --arg key "${key}" \
    --arg default_value "${default_value}" \
    '.[$key] // $default_value
    | if type == "string" then . else error("not a string") end' \
    "${OPTIONS_FILE}" 2>/dev/null
}

option_bool() {
  local key="$1"
  local default_value="$2"

  jq -er \
    --arg key "${key}" \
    --argjson default_value "${default_value}" \
    'if has($key) and .[$key] != null then .[$key] else $default_value end
    | if type == "boolean" then tostring else error("not a Boolean") end' \
    "${OPTIONS_FILE}" 2>/dev/null
}

# Paths are accepted only below the read-only /media and /share mappings.
is_allowed_music_path() {
  local path="$1"

  case "${path}" in
    /media | /media/* | /share | /share/*) ;;
    *) return 1 ;;
  esac
  case "${path}/" in
    */../* | */./* | *//*) return 1 ;;
  esac
}

resolve_music_folder() {
  local music_folder="$1"
  local resolved

  music_folder="${music_folder%/}"
  is_allowed_music_path "${music_folder}" \
    || fail "music_folder must be an absolute path below /media or /share"

  if [[ ! -e "${music_folder}" ]]; then
    log "WARNING: music_folder ${music_folder} does not exist yet;" \
      "Navidrome will report an empty library until it is created" >&2
    printf '%s\n' "${music_folder}"
    return
  fi

  resolved="$(realpath "${music_folder}")" \
    || fail "Unable to resolve music_folder ${music_folder}"
  is_allowed_music_path "${resolved}" \
    || fail "music_folder must not resolve outside /media or /share"
  [[ -d "${resolved}" ]] \
    || fail "music_folder ${music_folder} is not a directory"
  printf '%s\n' "${resolved}"
}

validate_base_url() {
  local base_url="$1"

  [[ "${base_url}" =~ ^/[^[:space:]]*$ ]] \
    || [[ "${base_url}" =~ ^https?://[^[:space:]/]+(/[^[:space:]]*)?$ ]]
}

create_password_encryption_key() {
  if [[ ! -s "${KEY_FILE}" ]]; then
    log "Generating a persistent password encryption key"
    (
      umask 077
      od -An -N32 -tx1 /dev/urandom | tr -d ' \n' >"${KEY_FILE}"
    )
  fi
  chmod 0600 "${KEY_FILE}"
  [[ "$(<"${KEY_FILE}")" =~ ^[0-9a-f]{64}$ ]] \
    || fail "The stored password encryption key is malformed"
}

export_optional_secret() {
  local option_name="$1"
  local environment_name="$2"
  local value

  value="$(option_string "${option_name}" "")" \
    || fail "${option_name} must be a string"
  if [[ -n "${value}" ]]; then
    export "${environment_name}=${value}"
  else
    unset "${environment_name}"
  fi
}

main() {
  local music_folder
  local log_level
  local scan_on_startup
  local watch_music_folder
  local scan_schedule
  local base_url
  local insights

  [[ -f "${OPTIONS_FILE}" ]] \
    || fail "Missing Home Assistant options file: ${OPTIONS_FILE}"

  music_folder="$(option_string music_folder "${DEFAULT_MUSIC_FOLDER}")" \
    || fail "music_folder must be a string"
  music_folder="$(resolve_music_folder "${music_folder}")"

  log_level="$(option_string log_level "${DEFAULT_LOG_LEVEL}")" \
    || fail "log_level must be a string"
  [[ "${log_level}" =~ ^(error|warn|info|debug|trace)$ ]] \
    || fail "log_level must be error, warn, info, debug, or trace"

  scan_on_startup="$(option_bool scan_on_startup true)" \
    || fail "scan_on_startup must be a Boolean"
  watch_music_folder="$(option_bool watch_music_folder true)" \
    || fail "watch_music_folder must be a Boolean"
  insights="$(option_bool enable_insights_collector true)" \
    || fail "enable_insights_collector must be a Boolean"

  scan_schedule="$(option_string scan_schedule "")" \
    || fail "scan_schedule must be a string"
  [[ "${scan_schedule}" != *[[:cntrl:]]* ]] \
    || fail "scan_schedule must be a single line"

  base_url="$(option_string base_url "")" \
    || fail "base_url must be a string"
  if [[ -n "${base_url}" ]] && ! validate_base_url "${base_url}"; then
    fail "base_url must be a path such as /music or an http(s) URL"
  fi

  (
    umask 077
    mkdir -p "${DATA_DIR}"
  )
  create_password_encryption_key

  # Drop anything inherited from the upstream image or the environment so the
  # Home Assistant options and the optional config file are the only inputs.
  while IFS= read -r name; do
    unset "${name}"
  done < <(compgen -e | grep '^ND_' || true)

  export ND_ADDRESS="0.0.0.0"
  export ND_PORT="4533"
  export ND_DATAFOLDER="${DATA_DIR}"
  export ND_MUSICFOLDER="${music_folder}"
  export ND_CONFIGFILE="${CONFIG_FILE}"
  export ND_LOGLEVEL="${log_level}"
  export ND_SCANNER_SCANONSTARTUP="${scan_on_startup}"
  export ND_ENABLEINSIGHTSCOLLECTOR="${insights}"
  ND_PASSWORDENCRYPTIONKEY="$(<"${KEY_FILE}")"
  export ND_PASSWORDENCRYPTIONKEY

  if [[ "${watch_music_folder}" == "false" ]]; then
    export ND_SCANNER_WATCHERWAIT="0"
  fi
  if [[ -n "${scan_schedule}" ]]; then
    export ND_SCANNER_SCHEDULE="${scan_schedule}"
  fi
  if [[ -n "${base_url}" ]]; then
    export ND_BASEURL="${base_url}"
  fi
  export_optional_secret lastfm_api_key ND_LASTFM_APIKEY
  export_optional_secret lastfm_secret ND_LASTFM_SECRET

  if [[ -f "${CONFIG_FILE}" ]]; then
    log "Loading additional settings from ${CONFIG_FILE}"
  fi

  cd "${DATA_DIR}"
  log "Starting Navidrome 0.65.0 with music folder ${music_folder}"
  exec "${NAVIDROME_BIN}"
}

main "$@"
