#! /bin/bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/tools/discover_sets.sh"

# parse_args: sets MODE and PACKAGES_TO_INSTALL from YAML config.
# Returns 0 on success, 1 for help/list, 2 for invalid arg, 3 for platform skip.
parse_args() {
    # Runnable on its own (README: "bash linux-apt-package-install.sh iot"), so
    # it checks the config tooling's dependencies for itself rather than relying
    # on bootstrap.sh having done it.
    require_python_deps || return 2

    if [ "$1" = "--list" ]; then
        discover_sets "$SCRIPT_DIR" || return 2
        echo "Available sets: ${AVAILABLE_SETS[*]}"
        return 1
    fi

    if [ "$1" = "--help" ] || [ "$1" = "-h" ] || [ -z "$1" ]; then
        discover_sets "$SCRIPT_DIR" || return 2
        echo "Usage: linux-apt-package-install.sh [--help|-h|--list] <set>"
        echo "Available sets: ${AVAILABLE_SETS[*]}"
        return 1
    fi

    discover_sets "$SCRIPT_DIR" || return 2

    if ! is_valid_set "$1"; then
        echo "Invalid option: $1"
        echo "Available sets: ${AVAILABLE_SETS[*]}"
        return 2
    fi

    # Check this set has linux config. A failed check is not the same as "no
    # linux section" -- treating it as one would return 3, which main reads as
    # "nothing to do here" and exits 0 on.
    check_set_platform "$SCRIPT_DIR" "$1" "linux" || return 2
    if [ "$HAS_PLATFORM" != "true" ]; then
        echo "Set '$1' has no Linux package configuration. Nothing to install."
        return 3
    fi

    if ! validate_configs "$SCRIPT_DIR"; then
        echo "Config validation failed. Aborting." >&2
        return 2
    fi

    MODE="$1"
    load_config_array "$SCRIPT_DIR" PACKAGES_TO_INSTALL \
        --set "$MODE" --platform linux || return 2
    return 0
}

# detect_privilege: sets SUDO and PRIV_MODE based on uid.
detect_privilege() {
    if [ "$(id -u)" -eq 0 ]; then
        SUDO=""
        PRIV_MODE="root (no sudo required)"
    else
        SUDO="sudo"
        PRIV_MODE="non-root (sudo will be used where required)"
    fi
}

# execute_install: runs apt-get update/upgrade, installs packages, starship, autoremove.
execute_install() {
    echo "Privilege mode: $PRIV_MODE"
    echo "Installing packages for $MODE mode..."

    $SUDO apt-get update
    $SUDO apt-get upgrade -y

    for package in "${PACKAGES_TO_INSTALL[@]}"; do
        if ! apt list --installed 2>/dev/null | grep -q "^${package}/"; then
            $SUDO apt-get install -y "$package"
        else
            echo "$package is already installed."
        fi
    done

    # Install starship. Run the installer as root: as a normal user it
    # escalates with sudo -v, which demands a password even on a
    # NOPASSWD account (a NOPASSWD command creates no credential
    # timestamp for -v to validate), so it stalls on passwordless hosts.
    # -y skips the confirmation prompt; skip entirely if already present.
    if command -v starship >/dev/null 2>&1; then
        echo "starship is already installed."
    else
        curl -sS https://starship.rs/install.sh | $SUDO sh -s -- -y
    fi
    # Ghostty sends TERM=xterm-ghostty, which stock Ubuntu terminfo lacks;
    # tmux then dies on login and takes the session with it. Install an
    # entry cloned from xterm-256color if the host doesn't know it.
    if ! infocmp xterm-ghostty >/dev/null 2>&1; then
        echo "Installing xterm-ghostty terminfo entry..."
        mkdir -p "$HOME/.terminfo"
        infocmp xterm-256color \
            | sed 's/^xterm-256color|xterm with 256 colors,/xterm-ghostty|Ghostty terminal emulator,/' \
            > /tmp/xterm-ghostty.ti
        tic -o "$HOME/.terminfo" /tmp/xterm-ghostty.ti
    fi

    # Remove outdated versions from the cellar.
    $SUDO apt-get autoremove -y
}

main() {
    parse_args "$@"
    local rc=$?
    if [ $rc -eq 1 ]; then exit 0; fi
    if [ $rc -eq 2 ]; then exit 1; fi
    if [ $rc -eq 3 ]; then exit 0; fi
    detect_privilege
    execute_install
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
