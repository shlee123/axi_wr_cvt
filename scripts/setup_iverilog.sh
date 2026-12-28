#!/usr/bin/env bash
# Check or install the Icarus tools in the current Linux/WSL environment.
set -euo pipefail

usage() {
    echo "Usage: bash scripts/setup_iverilog.sh [--check|--install]"
}
case "${1:---check}" in
    --check) install=0 ;;
    --install) install=1 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac

iverilog_bin=${IVERILOG:-iverilog}
vvp_bin=${VVP:-vvp}
missing=0
for tool in "$iverilog_bin" "$vvp_bin" make; do
    if command -v "$tool" >/dev/null 2>&1; then
        printf '%s: %s\n' "$tool" "$(command -v "$tool")"
    else
        printf 'Missing: %s\n' "$tool" >&2
        missing=1
    fi
done
if (( missing == 0 )); then
    "$iverilog_bin" -V 2>&1 | sed -n '1p'
    exit 0
fi
if (( install == 0 )); then
    echo "On Debian/Ubuntu WSL, run: bash scripts/setup_iverilog.sh --install" >&2
    exit 1
fi
if [[ ! -r /etc/os-release ]]; then
    echo "Cannot identify distribution. Install iverilog and make with your package manager." >&2
    exit 1
fi
. /etc/os-release
case " ${ID:-} ${ID_LIKE:-} " in
    *" debian "*|*" ubuntu "*) ;;
    *) echo "Automatic installation supports Debian/Ubuntu only." >&2; exit 1 ;;
esac
command -v apt-get >/dev/null || { echo "apt-get not found" >&2; exit 1; }
if (( EUID == 0 )); then
    apt_get=(apt-get)
else
    command -v sudo >/dev/null || { echo "sudo is required to install packages." >&2; exit 1; }
    apt_get=(sudo apt-get)
fi
"${apt_get[@]}" update
"${apt_get[@]}" install -y iverilog make
exec bash "$0" --check
