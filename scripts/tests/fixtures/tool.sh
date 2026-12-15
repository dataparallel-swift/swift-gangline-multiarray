#!/usr/bin/env bash

set -euo pipefail
name="$(basename "$0")"
if [[ "${name}" == uname ]]; then printf '%s\n' "${MOCK_OS}"; exit 0; fi
{
  printf '%s' "${name}"
  printf '<%s>' "$@"
  printf '\n'
} >> "${MOCK_TRACE}"
case "${name}" in
  swift)
    if [[ "${*: -1}" == --show-bin-path ]]; then
      printf '%s\n' "${MOCK_BIN_PATH:-}"
      exit "${MOCK_BIN_PATH_STATUS:-0}"
    else
      printf 'Swift version 6.3.3 (test fixture)\n'
    fi
    exit "${MOCK_SWIFT_STATUS:-0}"
    ;;
  podman)
    printf 'container stdout\n'
    printf 'container stderr\n' >&2
    exit "${MOCK_CONTAINER_STATUS:-0}" ;;
esac
