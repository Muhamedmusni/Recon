#!/usr/bin/env bash
#
# install_tools.sh — Installs/updates the recon toolchain with a clean
# progress-driven CLI UI. Run this once, then use recon.sh / menu.sh.
#
set -uo pipefail

# ---------------------------------------------------------------
# Colors / UI helpers
# ---------------------------------------------------------------
BOLD="\033[1m"; DIM="\033[2m"; RESET="\033[0m"
GREEN="\033[1;32m"; RED="\033[1;31m"; YELLOW="\033[1;33m"
CYAN="\033[1;36m"; BLUE="\033[1;34m"; GRAY="\033[0;90m"

TERM_WIDTH=$(tput cols 2>/dev/null || echo 70)
[[ "$TERM_WIDTH" -gt 78 ]] && TERM_WIDTH=78

hr() { printf "${GRAY}%${TERM_WIDTH}s${RESET}\n" | tr ' ' '─'; }

banner() {
    clear 2>/dev/null || true
    echo -e "${CYAN}${BOLD}"
    cat <<'EOF'
   ___                       ______           _ _   _   _ _
  |  _ \                    |  ____|         | | | | | (_) |
  | |_) |_   _  __ _        | |__ ___  ___ __| | | | |_ _| |
  |  _ <| | | |/ _` |       |  __/ _ \/ __/ _` | | | __| | |
  | |_) | |_| | (_| |       | | |  __/ (_| (_| | | | |_| | |
  |____/ \__,_|\__, |       |_|  \___|\___\__,_|_|_|\__|_|_|
                __/ | Recon Toolkit — Installer
               |___/
EOF
    echo -e "${RESET}"
    hr
}

spinner_run() {
    # spinner_run "Label" -- command args...
    local label="$1"; shift
    shift # drop the --
    local logfile
    logfile=$(mktemp)
    ("$@" >"$logfile" 2>&1) &
    local pid=$!
    local frames=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
    local i=0
    printf "  ${YELLOW}%s${RESET} %-40s" "${frames[0]}" "$label"
    while kill -0 "$pid" 2>/dev/null; do
        i=$(( (i + 1) % ${#frames[@]} ))
        printf "\r  ${YELLOW}%s${RESET} %-40s" "${frames[$i]}" "$label"
        sleep 0.1
    done
    wait "$pid"
    local status=$?
    if [[ $status -eq 0 ]]; then
        printf "\r  ${GREEN}✔${RESET} %-40s ${GREEN}installed${RESET}\n" "$label"
    else
        printf "\r  ${RED}✘${RESET} %-40s ${RED}failed${RESET}\n" "$label"
        echo -e "${GRAY}    └─ log: $logfile${RESET}"
    fi
    rm -f "$logfile" 2>/dev/null || true
    return $status
}

# ---------------------------------------------------------------
# Pre-flight
# ---------------------------------------------------------------
banner

if ! command -v go >/dev/null 2>&1; then
    echo -e "${RED}${BOLD}Go is not installed.${RESET}"
    echo "  Install Go first: https://go.dev/doc/install"
    exit 1
fi

GOBIN="$(go env GOPATH 2>/dev/null)/bin"
GOVER="$(go version | awk '{print $3}')"

echo -e "  ${BOLD}Go version:${RESET}    $GOVER"
echo -e "  ${BOLD}Install path:${RESET}  $GOBIN"
if ! echo ":$PATH:" | grep -q ":$GOBIN:"; then
    echo -e "  ${YELLOW}⚠  $GOBIN is not on your \$PATH yet${RESET}"
fi
hr
echo -e "${BOLD}Installing tools:${RESET}\n"

# name | module path
TOOLS=(
    "subfinder|github.com/projectdiscovery/subfinder/v2/cmd/subfinder@latest"
    "httpx|github.com/projectdiscovery/httpx/cmd/httpx@latest"
    "naabu|github.com/projectdiscovery/naabu/v2/cmd/naabu@latest"
    "nuclei|github.com/projectdiscovery/nuclei/v3/cmd/nuclei@latest"
    "katana|github.com/projectdiscovery/katana/cmd/katana@latest"
    "assetfinder|github.com/tomnomnom/assetfinder@latest"
    "gau|github.com/lc/gau/v2/cmd/gau@latest"
    "waybackurls|github.com/tomnomnom/waybackurls@latest"
    "gowitness|github.com/sensepost/gowitness@latest"
)

declare -A RESULT
TOTAL=${#TOOLS[@]}
DONE=0

for entry in "${TOOLS[@]}"; do
    name="${entry%%|*}"
    mod="${entry##*|}"
    DONE=$((DONE + 1))
    printf "${GRAY}[%d/%d]${RESET} " "$DONE" "$TOTAL"
    if spinner_run "$name" -- go install "$mod"; then
        RESULT["$name"]="ok"
    else
        RESULT["$name"]="fail"
    fi
done

hr
echo -e "${BOLD}Summary${RESET}\n"
printf "  %-16s %-10s %s\n" "TOOL" "STATUS" "PATH"
printf "  %-16s %-10s %s\n" "----" "------" "----"
for entry in "${TOOLS[@]}"; do
    name="${entry%%|*}"
    if [[ "${RESULT[$name]}" == "ok" ]]; then
        loc=$(command -v "$name" 2>/dev/null || echo "$GOBIN/$name (not on PATH)")
        printf "  %-16s ${GREEN}%-10s${RESET} ${GRAY}%s${RESET}\n" "$name" "OK" "$loc"
    else
        printf "  %-16s ${RED}%-10s${RESET}\n" "$name" "FAILED"
    fi
done

hr
OK_COUNT=0
for k in "${!RESULT[@]}"; do [[ "${RESULT[$k]}" == "ok" ]] && OK_COUNT=$((OK_COUNT+1)); done
echo -e "  ${BOLD}$OK_COUNT / $TOTAL${RESET} tools installed successfully.\n"

if ! echo ":$PATH:" | grep -q ":$GOBIN:"; then
    echo -e "${YELLOW}Add Go's bin directory to your PATH:${RESET}"
    echo -e "  ${CYAN}echo 'export PATH=\$PATH:$GOBIN' >> ~/.bashrc && source ~/.bashrc${RESET}"
    echo "  (use ~/.zshrc instead if you're on zsh)"
    echo
fi

echo -e "${GREEN}Done.${RESET} Run ${BOLD}./menu.sh${RESET} to launch the recon toolkit, or ${BOLD}./recon.sh -d target.com${RESET} directly."
