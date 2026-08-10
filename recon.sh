#!/usr/bin/env bash
#
# recon.sh — All-in-one bug bounty recon runner
# Usage: ./recon.sh -d target.com [-o output_dir]
#
# Only run this against domains/assets you are authorized to test
# (i.e. in-scope for a bug bounty program you're enrolled in, or
# infrastructure you own).
#
# Requires (script auto-skips any that are missing):
#   subfinder, assetfinder, amass, httpx, dnsx, naabu, nmap,
#   nuclei, gau, waybackurls, katana, gowitness
#
set -uo pipefail

DOMAIN=""
OUTDIR=""
TS="$(date +%Y%m%d_%H%M%S)"

usage() {
    echo "Usage: $0 -d <domain> [-o <output_dir>]"
    echo "  -d   Target root domain (e.g. example.com) — must be in-scope/authorized"
    echo "  -o   Output directory (default: ./recon_<domain>_<timestamp>)"
    exit 1
}

while getopts "d:o:h" opt; do
    case "$opt" in
        d) DOMAIN="$OPTARG" ;;
        o) OUTDIR="$OPTARG" ;;
        h) usage ;;
        *) usage ;;
    esac
done

[[ -z "$DOMAIN" ]] && usage
[[ -z "$OUTDIR" ]] && OUTDIR="recon_${DOMAIN}_${TS}"

mkdir -p "$OUTDIR"/{raw,screenshots}
REPORT="$OUTDIR/REPORT.md"

log()  { echo -e "\033[1;34m[*]\033[0m $*"; }
ok()   { echo -e "\033[1;32m[+]\033[0m $*"; }
warn() { echo -e "\033[1;33m[!]\033[0m $*"; }

have() { command -v "$1" >/dev/null 2>&1; }

skip_note() {
    echo "_Skipped: \`$1\` not installed._" >> "$REPORT"
}

# ---------------------------------------------------------------
# Report header
# ---------------------------------------------------------------
cat > "$REPORT" <<EOF
# Recon Report — $DOMAIN

**Generated:** $(date)
**Target:** $DOMAIN
**Output directory:** $OUTDIR

> Only proceed with results here if $DOMAIN is authorized for testing
> under a bug bounty program's scope or you otherwise have permission.

---

EOF

# ---------------------------------------------------------------
# 1. Subdomain enumeration
# ---------------------------------------------------------------
log "Enumerating subdomains..."
SUBS_RAW="$OUTDIR/raw/subdomains_all.txt"
: > "$SUBS_RAW"

echo "## 1. Subdomain Enumeration" >> "$REPORT"
echo >> "$REPORT"

if have subfinder; then
    subfinder -d "$DOMAIN" -silent -o "$OUTDIR/raw/subfinder.txt" 2>/dev/null
    cat "$OUTDIR/raw/subfinder.txt" >> "$SUBS_RAW" 2>/dev/null
    ok "subfinder done"
else
    skip_note "subfinder"
fi

if have assetfinder; then
    assetfinder --subs-only "$DOMAIN" > "$OUTDIR/raw/assetfinder.txt" 2>/dev/null
    cat "$OUTDIR/raw/assetfinder.txt" >> "$SUBS_RAW" 2>/dev/null
    ok "assetfinder done"
else
    skip_note "assetfinder"
fi

if have amass; then
    amass enum -passive -d "$DOMAIN" -o "$OUTDIR/raw/amass.txt" 2>/dev/null
    cat "$OUTDIR/raw/amass.txt" >> "$SUBS_RAW" 2>/dev/null
    ok "amass done"
else
    skip_note "amass"
fi

# crt.sh fallback (no tool required, just curl)
if have curl; then
    curl -s "https://crt.sh/?q=%25.${DOMAIN}&output=json" \
        | grep -oE '"name_value":"[^"]+"' \
        | sed -e 's/"name_value":"//' -e 's/"//' \
        | sed 's/\*\.//g' \
        | sort -u > "$OUTDIR/raw/crtsh.txt" 2>/dev/null
    cat "$OUTDIR/raw/crtsh.txt" >> "$SUBS_RAW" 2>/dev/null
    ok "crt.sh lookup done"
fi

sort -u "$SUBS_RAW" -o "$SUBS_RAW"
SUB_COUNT=$(wc -l < "$SUBS_RAW" | tr -d ' ')
ok "Total unique subdomains found: $SUB_COUNT"

echo "**Total unique subdomains found:** $SUB_COUNT" >> "$REPORT"
echo >> "$REPORT"
echo '```' >> "$REPORT"
head -n 50 "$SUBS_RAW" >> "$REPORT"
[[ "$SUB_COUNT" -gt 50 ]] && echo "... (truncated, see raw/subdomains_all.txt for full list)" >> "$REPORT"
echo '```' >> "$REPORT"
echo >> "$REPORT"

# ---------------------------------------------------------------
# 2. Resolve + find live hosts
# ---------------------------------------------------------------
log "Probing for live hosts..."
LIVE="$OUTDIR/raw/live_hosts.txt"

echo "## 2. Live Hosts" >> "$REPORT"
echo >> "$REPORT"

if have httpx && [[ -s "$SUBS_RAW" ]]; then
    httpx -l "$SUBS_RAW" -silent -status-code -title -tech-detect -follow-redirects \
        -o "$OUTDIR/raw/httpx_full.txt" 2>/dev/null
    cut -d' ' -f1 "$OUTDIR/raw/httpx_full.txt" > "$LIVE" 2>/dev/null
    LIVE_COUNT=$(wc -l < "$LIVE" | tr -d ' ')
    ok "Live hosts: $LIVE_COUNT"
    echo "**Live hosts found:** $LIVE_COUNT" >> "$REPORT"
    echo >> "$REPORT"
    echo '```' >> "$REPORT"
    head -n 50 "$OUTDIR/raw/httpx_full.txt" >> "$REPORT"
    [[ "$LIVE_COUNT" -gt 50 ]] && echo "... (truncated, see raw/httpx_full.txt for full list)" >> "$REPORT"
    echo '```' >> "$REPORT"
else
    skip_note "httpx (or no subdomains to probe)"
    cp "$SUBS_RAW" "$LIVE" 2>/dev/null
fi
echo >> "$REPORT"

# ---------------------------------------------------------------
# 3. Port scanning (only on live hosts, lightweight by default)
# ---------------------------------------------------------------
log "Port scanning live hosts..."
echo "## 3. Port Scan" >> "$REPORT"
echo >> "$REPORT"

if have naabu && [[ -s "$LIVE" ]]; then
    naabu -l "$LIVE" -silent -top-ports 100 -o "$OUTDIR/raw/naabu.txt" 2>/dev/null
    ok "naabu done"
    echo '```' >> "$REPORT"
    head -n 50 "$OUTDIR/raw/naabu.txt" >> "$REPORT"
    echo '```' >> "$REPORT"
elif have nmap && [[ -s "$LIVE" ]]; then
    # strip scheme/path for nmap targets
    sed -E 's#https?://##; s#/.*##' "$LIVE" | sort -u > "$OUTDIR/raw/nmap_targets.txt"
    nmap -iL "$OUTDIR/raw/nmap_targets.txt" -T4 --top-ports 100 -oN "$OUTDIR/raw/nmap.txt" >/dev/null 2>&1
    ok "nmap done"
    echo '```' >> "$REPORT"
    head -n 80 "$OUTDIR/raw/nmap.txt" >> "$REPORT"
    echo '```' >> "$REPORT"
else
    skip_note "naabu/nmap (or no live hosts)"
fi
echo >> "$REPORT"

# ---------------------------------------------------------------
# 4. URL / endpoint discovery
# ---------------------------------------------------------------
log "Gathering historical URLs..."
URLS="$OUTDIR/raw/urls_all.txt"
: > "$URLS"

echo "## 4. URL / Endpoint Discovery" >> "$REPORT"
echo >> "$REPORT"

if have gau; then
    gau "$DOMAIN" --subs > "$OUTDIR/raw/gau.txt" 2>/dev/null
    cat "$OUTDIR/raw/gau.txt" >> "$URLS" 2>/dev/null
    ok "gau done"
else
    skip_note "gau"
fi

if have waybackurls; then
    echo "$DOMAIN" | waybackurls > "$OUTDIR/raw/wayback.txt" 2>/dev/null
    cat "$OUTDIR/raw/wayback.txt" >> "$URLS" 2>/dev/null
    ok "waybackurls done"
else
    skip_note "waybackurls"
fi

if have katana && [[ -s "$LIVE" ]]; then
    katana -list "$LIVE" -silent -jc -o "$OUTDIR/raw/katana.txt" 2>/dev/null
    cat "$OUTDIR/raw/katana.txt" >> "$URLS" 2>/dev/null
    ok "katana crawl done"
else
    skip_note "katana (or no live hosts)"
fi

sort -u "$URLS" -o "$URLS" 2>/dev/null
URL_COUNT=$(wc -l < "$URLS" 2>/dev/null | tr -d ' ')
echo "**Total unique URLs collected:** ${URL_COUNT:-0}" >> "$REPORT"
echo >> "$REPORT"
echo '```' >> "$REPORT"
head -n 40 "$URLS" >> "$REPORT" 2>/dev/null
echo '```' >> "$REPORT"
echo >> "$REPORT"

# ---------------------------------------------------------------
# 5. Screenshots
# ---------------------------------------------------------------
log "Capturing screenshots..."
echo "## 5. Screenshots" >> "$REPORT"
echo >> "$REPORT"

if have gowitness && [[ -s "$LIVE" ]]; then
    gowitness file -f "$LIVE" -P "$OUTDIR/screenshots" --no-http-server >/dev/null 2>&1
    ok "gowitness done"
    echo "Screenshots saved to \`$OUTDIR/screenshots/\`." >> "$REPORT"
else
    skip_note "gowitness (or no live hosts)"
fi
echo >> "$REPORT"

# ---------------------------------------------------------------
# 6. Vulnerability scanning (nuclei)
# ---------------------------------------------------------------
log "Running nuclei vulnerability templates..."
echo "## 6. Nuclei Findings" >> "$REPORT"
echo >> "$REPORT"

if have nuclei && [[ -s "$LIVE" ]]; then
    nuclei -l "$LIVE" -silent -o "$OUTDIR/raw/nuclei.txt" 2>/dev/null
    FINDING_COUNT=$(wc -l < "$OUTDIR/raw/nuclei.txt" 2>/dev/null | tr -d ' ')
    ok "nuclei done — $FINDING_COUNT findings"
    echo "**Findings:** ${FINDING_COUNT:-0}" >> "$REPORT"
    echo >> "$REPORT"
    if [[ "${FINDING_COUNT:-0}" -gt 0 ]]; then
        echo '```' >> "$REPORT"
        cat "$OUTDIR/raw/nuclei.txt" >> "$REPORT"
        echo '```' >> "$REPORT"
    else
        echo "_No findings from default nuclei templates._" >> "$REPORT"
    fi
else
    skip_note "nuclei (or no live hosts)"
fi
echo >> "$REPORT"

# ---------------------------------------------------------------
# Summary
# ---------------------------------------------------------------
cat >> "$REPORT" <<EOF
---

## Summary

| Metric | Count |
|---|---|
| Subdomains discovered | ${SUB_COUNT:-0} |
| Live hosts | ${LIVE_COUNT:-0} |
| Unique URLs | ${URL_COUNT:-0} |
| Nuclei findings | ${FINDING_COUNT:-0} |

Raw tool output is kept in \`$OUTDIR/raw/\` for further manual triage.
EOF

ok "Recon complete. Report: $REPORT"
