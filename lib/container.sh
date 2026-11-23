#!/usr/bin/env bash
# Shared helpers for the containerised linters. Source this file; do not execute it.

set -uo pipefail

# Git Bash rewrites arguments that look like Unix paths, which would mangle the
# container-side paths (/workspace, /config, /tmp) before Podman ever sees them.
export MSYS_NO_PATHCONV=1
export MSYS2_ARG_CONV_EXCL='*'

# Names the messages after the calling script, for example "markdownlint".
command_name="$(basename -- "$0" .sh)"

fail() {
  echo "$command_name: $1" >&2
  exit "$2"
}

# Podman needs a Windows-style path for the host side of a volume mount.
to_host_path() {
  if command -v cygpath >/dev/null 2>&1; then
    cygpath --mixed "$1"
  else
    printf '%s' "$1"
  fi
}

container_platform_recover() {
  echo "$command_name: Starting the Podman machine..." >&2
  podman machine start >/dev/null ||
    fail "The Podman engine could not be started." 125
}

# Usage: container_run [--mount HOST_PATH TARGET] [--env NAME=VALUE] [--tmpfs SPEC] [--writable] [--interactive] [--allow-network] IMAGE [ARG...]
container_run() {
  command -v podman >/dev/null 2>&1 ||
    fail "Podman is not installed or is not available on PATH." 127

  local mounts=()
  local env_options=()
  local mount_mode="ro"
  local stdin_options=()
  local network_options=(--network none)
  local tmpfs_options=()

  while [ "$#" -gt 0 ]; do
    case "$1" in
      --mount)
        mounts+=(--volume "$(to_host_path "$2"):$3")
        shift 3
        ;;
      --env)
        env_options+=(--env "$2")
        shift 2
        ;;
      --tmpfs)
        tmpfs_options+=(--tmpfs "$2")
        shift 2
        ;;
      --writable)
        mount_mode="rw"
        shift
        ;;
      --interactive)
        stdin_options=(--interactive)
        shift
        ;;
      --allow-network)
        network_options=()
        shift
        ;;
      --)
        shift
        break
        ;;
      *)
        break
        ;;
    esac
  done

  local image="$1"
  shift

  local host_workspace
  host_workspace="$(to_host_path "$(pwd)")"

  local podman_args=(run --rm --pull=missing
    "${network_options[@]}"
    --read-only
    --cap-drop all
    --security-opt no-new-privileges
    --pids-limit 128
    --tmpfs "/tmp:rw,noexec,nosuid,nodev,size=64m"
    "${tmpfs_options[@]}"
    "${env_options[@]}"
    "${stdin_options[@]}"
    "${mounts[@]}"
    --volume "$host_workspace:/workspace:$mount_mode"
    --workdir /workspace
    "$image" "$@")

  if ! podman info >/dev/null 2>&1; then
    container_platform_recover
  fi

  podman "${podman_args[@]}"
}
