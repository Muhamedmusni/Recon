#!/usr/bin/env bash
#
# menu.sh — Interactive CLI front-end for the recon toolkit.
# Wraps install_tools.sh and recon.sh behind a simple numbered menu.
#
set -uo pipefail
cd "$(dirname "$0")"

BOLD="\033[1m"; RESET="\033[0m"
GREEN="\033[1;32m"; CYAN="\033[1;36m"; YELLOW="\033[1;33m"; GRAY="\033[0;90m"; RED="\033[1;31m"

TERM_WIDTH=$(tput cols 2>/dev/null || echo 70)
[[ "$TERM_WIDTH" -gt 78 ]] && TERM_WIDTH=78
hr() { printf "${GRAY}%${TERM_WIDTH}s${RESET}\n" | tr ' ' '─'; }

STATE_FILE="$HOME/.reconkit_last"
[[ -f "$STATE_FILE" ]] && LAST_OUTDIR=$(cat "$STATE_FILE") || LAST_OUTDIR=""

banner() {
    clear 2>/dev/null || true
    echo -e "${CYAN}${BOLD}"
    cat <<'EOF'
  ┌─────────────────────────────────────────┐
  │        BUG BOUNTY RECON TOOLKIT          │
  └─────────────────────────────────────────┘
EOF
    echo -e "${RESET}"
    if [[ -n "$LAST_OUTDIR" ]]; then
        echo -e "  ${GRAY}Last report:${RESET} $LAST_OUTDIR/REPORT.md"
    fi
    hr
}

pause() { echo; read -rp "  Press Enter to continue..." _; }

check_tools_status() {
    local tools=(subfinder assetfinder amass httpx naabu nmap katana gau waybackurls gowitness nuclei)
    local ok=0 total=${#tools[@]}
    for t in "${tools[@]}"; do
        command -v "$t" >/dev/null 2>&1 && ok=$((ok+1))
    done
    echo "$ok/$total"
}

main_menu() {
    while true; do
        banner
        local status
        status=$(check_tools_status)
        echo -e "  ${BOLD}Tools available:${RESET} $status\n"
        echo -e "  ${BOLD}1${RESET}) Install / update recon tools"
        echo -e "  ${BOLD}2${RESET}) Run full recon on a target"
        echo -e "  ${BOLD}3${RESET}) View last report"
        echo -e "  ${BOLD}4${RESET}) List past recon runs"
        echo -e "  ${BOLD}5${RESET}) Exit"
        echo
        read -rp "  Select an option [1-5]: " choice
        echo

        case "$choice" in
            1)
                ./install_tools.sh
                pause
                ;;
            2)
                read -rp "  Target domain (must be authorized/in-scope): " domain
                [[ -z "$domain" ]] && { echo -e "  ${RED}No domain entered.${RESET}"; pause; continue; }
                read -rp "  Output dir [default: recon_${domain}_$(date +%Y%m%d_%H%M%S)]: " outdir
                echo
                if [[ -n "$outdir" ]]; then
                    ./recon.sh -d "$domain" -o "$outdir"
                else
                    outdir="recon_${domain}_$(date +%Y%m%d_%H%M%S)"
                    ./recon.sh -d "$domain" -o "$outdir"
                fi
                echo "$outdir" > "$STATE_FILE"
                LAST_OUTDIR="$outdir"
                pause
                ;;
            3)
                if [[ -n "$LAST_OUTDIR" && -f "$LAST_OUTDIR/REPORT.md" ]]; then
                    if command -v less >/dev/null 2>&1; then
                        less "$LAST_OUTDIR/REPORT.md"
                    else
                        cat "$LAST_OUTDIR/REPORT.md"
                        pause
                    fi
                else
                    echo -e "  ${YELLOW}No report found yet. Run recon first.${RESET}"
                    pause
                fi
                ;;
            4)
                echo -e "  ${BOLD}Past recon directories:${RESET}\n"
                ls -1dt recon_*/ 2>/dev/null | nl -w2 -s') ' || echo "  None found."
                pause
                ;;
            5)
                echo -e "  ${GREEN}Happy hunting.${RESET}"
                exit 0
                ;;
            *)
                echo -e "  ${RED}Invalid option.${RESET}"
                pause
                ;;
        esac
    done
}

main_menu
