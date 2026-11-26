#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "$(readlink -f "$0")")" && pwd -P)"
# shellcheck source=config.sh
source "${script_dir}/config.sh"

usage() {
    cat >&2 <<EOF
Usage: $(basename "$0") [OPTIONS] [APK_DIR]

Install or update this workdir's delamain container (state in <workdir>/.delamain)
and write the matching MCP config to .pi/mcp.d/<slug>.json.

Arguments:
  APK_DIR                 Host directory mounted at /apks (default: ${DEFAULT_APK_DIR})

Options:
  --apk-dir DIR           Same as APK_DIR
  --rotate-token          Generate a new MCP bearer token and update the auth file
  --no-pull               Skip pulling the latest image
  --force                 Recreate the container even if it is already running
  -h, --help              Show this help
EOF
}

APK_DIR_ARG=""
ROTATE_TOKEN=0
NO_PULL=0
FORCE=0

while (($# > 0)); do
    case "$1" in
        --apk-dir)
            [[ $# -ge 2 ]] || die "--apk-dir requires a directory"
            APK_DIR_ARG="$2"
            shift 2
            ;;
        --rotate-token)
            ROTATE_TOKEN=1
            shift
            ;;
        --no-pull)
            NO_PULL=1
            shift
            ;;
        --force)
            FORCE=1
            shift
            ;;
        -h | --help)
            usage
            exit 0
            ;;
        --)
            shift
            break
            ;;
        -*)
            die "unknown option: $1 (use --help)"
            ;;
        *)
            APK_DIR_ARG="$1"
            shift
            ;;
    esac
done

if [[ -n "${APK_DIR_ARG}" ]]; then
    APK_DIR="${APK_DIR_ARG}"
    APK_DIR_MODE="explicit"
fi

if [[ -n "${IMAGE_MIGRATED_FROM}" ]]; then
    log "migrating pinned image '${IMAGE_MIGRATED_FROM}' to ${IMAGE}"
fi

require_commands || exit $?
docker_ok || exit $?

if port_in_use; then
    if our_container_running; then
        log "port ${PORT} is already served by ${CONTAINER_NAME}"
    else
        echo "DELAMAIN_PORT_IN_USE: port ${PORT} is already in use by another process." >&2
        ss -ltnp 2>/dev/null | grep -E "[:.]${PORT}[[:space:]]" >&2 || true
        cat >&2 <<EOF
Identify the process or service that owns the port, stop it, then rerun this
installer. This Skill never kills user-owned processes.

    ss -ltnp | grep ':${PORT}'

If it is a stopped old container, remove it explicitly; if it is another MCP
server, stop that service first.
EOF
        exit 1
    fi
fi

if [[ -z "${APK_DIR}" ]]; then
    die "APK directory is empty"
fi
mkdir -p "${APK_DIR}"
APK_DIR="$(readlink -f "${APK_DIR}")"

mkdir -p "${STATE_DIR}" "${STATE_DIR}/output" "${STATE_DIR}/indices" \
    "${STATE_DIR}/config" "${STATE_DIR}/logs"
chmod 700 "${STATE_DIR}"

if ((ROTATE_TOKEN)) || [[ -z "${TOKEN}" ]]; then
    TOKEN="$(generate_token)"
fi

write_env_file
write_auth_file

install -m 0644 "${script_dir}/delamain-compose.yml" "${COMPOSE_FILE}"

# Per-workdir MCP config: a copy of .pi/mcp.json with this container's URL and
# token command. The ./pi launcher picks it for the matching workdir, so several
# workdirs can keep their own delamain entries in the shared repository config.
if ! write_mcp_config; then
    echo "DELAMAIN_MCP_CONFIG_INVALID: ${MCP_CONFIG_BASE} is not valid JSON or its mcpServers is not an object." >&2
    echo "The generated config was left untouched; fix the base file, then rerun this installer." >&2
    exit 1
fi
log "wrote ${MCP_CONFIG_GENERATED}"

if ((NO_PULL == 0)); then
    log "pulling ${IMAGE}"
    compose pull
fi

log "starting ${CONTAINER_NAME} on 127.0.0.1:${PORT}"
if ((FORCE)); then
    compose up -d --force-recreate
else
    compose up -d
fi

log "waiting for /health (up to 180s)"
if ! health_json="$(wait_for_health 180)"; then
    echo "DELAMAIN_HEALTH_TIMEOUT: /health did not become healthy." >&2
    compose ps >&2 || true
    compose logs --tail=100 >&2 || true
    exit 1
fi

if ! mcp_probe "${TOKEN}"; then
    echo "DELAMAIN_MCP_PROBE_FAILED: the MCP endpoint is not callable." >&2
    compose logs --tail=100 >&2 || true
    exit 1
fi

cat <<EOF

delamain is ready.

  MCP endpoint : ${MCP_URL}
  APK directory: ${APK_DIR}  (mounted at /apks)
  State        : ${STATE_DIR}
  Auth file    : ${AUTH_FILE}
  Container    : ${CONTAINER_NAME}
  MCP config   : ${MCP_CONFIG_GENERATED}
  Image        : ${IMAGE}
  Image ID     : $(local_image_id "${IMAGE}")
  Health       : $(printf '%s' "${health_json}" | jq -c . 2>/dev/null || printf '%s' "${health_json}")

Next steps:
  1. Restart Pi, or run /reload, so it reads ${MCP_CONFIG_GENERATED}.
  2. Verify the connection with: pi mcp list
  3. Put APK/DEX files in ${APK_DIR}, then call load_file_tool(path="...")
     through the Delamain MCP server.
  4. Check for future image updates with: ${script_dir}/check-update-delamain.sh
EOF
