#!/bin/bash
# Searches for personal data and secrets.
#   check-privacy.sh             the whole repo
#   check-privacy.sh FILE ...    only these files
# Exit code 0: nothing found, 1: matches (printed), 2: broken search
set -uo pipefail
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

if (( $# )); then files=("$@")
else mapfile -d '' -t files < <(find "$REPO" -name .git -prune -o -type f -print0); fi

# Harmless strings that look like an email address (add-on IDs)
ALLOWED='uBlock0@raymondhill\.net|addon@darkreader\.org'
found=0

search() { # LABEL PATTERN [grep options]
  local name=$1 pattern=$2 z rc=0; shift 2
  # A broken pattern must not look like "nothing found"
  grep -qP -e "$pattern" /dev/null || rc=$?
  (( rc < 2 )) || { echo "Search '$name' is broken." >&2; exit 2; }
  while IFS= read -r z; do
    grep -qP -e "$pattern" <<< "$(sed -E "s#$ALLOWED##g" <<< "${z#*:*:}")" || [[ $* == *i* ]] || continue
    printf '%s: %s\n' "$name" "${z:0:220}"; found=1
  done < <(grep -anHP "$@" -e "$pattern" -- "${files[@]}" 2>/dev/null)
}

word() { printf '(?<![A-Za-z0-9])\\Q%s\\E(?![A-Za-z0-9])' "$1"; }
# Generic names reveal nothing and appear all over the text
case $(id -un) in
  user|debian|admin|test) ;;
  *) search "User name" "$(word "$(id -un)")" -i ;;
esac
case $(hostname) in
  debian|localhost|linux|desktop|xfce) ;;
  *) search "Host name" "$(word "$(hostname)")" -i ;;
esac
search "Home path" '/home/[A-Za-z0-9_.-]+'
search "IPv4" '(?<![\d.])(?!127\.0\.0\.1|0\.0\.0\.0)(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)(?![\d.])'
search "IPv6" '(?<![\w:])(?:[0-9a-fA-F]{1,4}:){4,7}[0-9a-fA-F]{1,4}(?![\w:])'
search "Email" '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}'
search "Key" '-----BEGIN [A-Z ]*(PRIVATE KEY|PGP|CERTIFICATE)|ssh-(rsa|ed25519) AAAA|gh[pousr]_[A-Za-z0-9]{20,}|github[_]pat_|sk-[A-Za-z0-9_-]{20,}|AKIA[0-9A-Z]{16}|xox[abprs]-|tske[y]-'
search "Credentials" '(?:password|passwort|passwd|token|secret|api_?key)\s*[=:]\s*["'"'"']?[^\s"'"'"']{6,}' -i
for d in "${files[@]}"; do
  case $(basename "$d") in
    *_history|.env*|*.pem|*.key|*.p12|*.bak*|id_rsa*|id_ed25519*|logins.json|cookies.sqlite|places.sqlite|extensions.json)
      echo "File name: $d"; found=1 ;;
  esac
done
exit "$found"
