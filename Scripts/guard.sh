#!/bin/bash
# Guard: stops real secrets and private identifiers from reaching git.
#
#   Scripts/guard.sh [--staged | --range <rev-list args> | --tree | --text]
#
# --text reads text on stdin (a commit message, a pull request body) and reports "text:<line>: <rule>".
#
# Exit 0 clean, 1 findings (one "<file>:<line>: <rule>" line each, never the matched text),
# 2 the guard itself could not run (for example gitleaks is missing). Never exits 0 on doubt.
# Works with macOS bash 3.2 and BSD tools.
set -u

# Byte-exact, ASCII-only behaviour everywhere, except explicit UTF-8 passes for the denylist
# (git GUIs and hooks often run without LANG, so never rely on the caller's locale).
UTF8=""
for loc in en_US.UTF-8 C.UTF-8 en_US.utf8 en_GB.UTF-8; do
    if locale -a 2>/dev/null | grep -q -x -F "$loc"; then
        UTF8="$loc"
        break
    fi
done
export LC_ALL=C

MODE=staged
SPEC=""
while [ $# -gt 0 ]; do
    case "$1" in
        --staged) MODE=staged ;;
        --tree) MODE=tree ;;
        --text) MODE=text ;;
        --range)
            MODE=range
            shift
            if [ $# -eq 0 ] || [ -z "$1" ]; then
                echo "guard: --range needs an argument" >&2
                exit 2
            fi
            SPEC="$1"
            ;;
        *)
            echo "guard: unknown option: $1" >&2
            echo "usage: guard.sh [--staged | --range <a>..<b> | --tree | --text]" >&2
            exit 2
            ;;
    esac
    shift
done

if ! command -v gitleaks >/dev/null 2>&1; then
    echo "guard: gitleaks is not installed (brew install gitleaks). Refusing to continue." >&2
    exit 2
fi

TOP="$(git rev-parse --show-toplevel 2>/dev/null)" || {
    echo "guard: not inside a git repository" >&2
    exit 2
}
cd "$TOP" || exit 2

TMP="$(mktemp -d)" || exit 2
trap 'rm -rf "$TMP"' EXIT
FINDINGS="$TMP/findings"
: > "$FINDINGS"

# True if the text on stdin contains a denylist entry (case-insensitive; ASCII pass plus a UTF-8 pass).
deny_match() {
    local text
    [ -n "${DENY:-}" ] || return 1
    text="$(cat)"
    printf '%s\n' "$text" | LC_ALL=C grep -a -q -i -F -f "$DENY" && return 0
    [ -n "$UTF8" ] && printf '%s\n' "$text" | LC_ALL="$UTF8" grep -a -q -i -F -f "$DENY" 2>/dev/null && return 0
    return 1
}

# Line numbers in file $1 that contain a denylist entry.
deny_lines() {
    [ -n "${DENY:-}" ] || return 0
    {
        LC_ALL=C grep -a -n -i -F -f "$DENY" "$1" 2>/dev/null
        [ -n "$UTF8" ] && LC_ALL="$UTF8" grep -a -n -i -F -f "$DENY" "$1" 2>/dev/null
    } | cut -d: -f1 | sort -u
}

# Labels (paths) can themselves hold a private string (an app name, a Key ID), so mask those too.
# Every finding, including the ones reported by gitleaks, goes through here.
add_finding() {
    local label="$1"
    if printf '%s\n' "$label" | deny_match; then
        label="<path matching denylist>"
    fi
    label="$(printf '%s' "$label" | sed -e 's#AuthKey_[^/.]*#AuthKey_<id>#')"
    printf '%s:%s: %s\n' "$label" "$2" "$3" >> "$FINDINGS"
}

# ---------------------------------------------------------------- denylist
DENY=""
DENYFILE=""
for candidate in "$TOP/.local/denylist.txt" "$(cd "$(git rev-parse --git-common-dir)/.." 2>/dev/null && pwd)/.local/denylist.txt"; do
    if [ -s "$candidate" ]; then
        DENYFILE="$candidate"
        break
    fi
done
if [ -n "$DENYFILE" ]; then
    tr -d '\r' < "$DENYFILE" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' | grep -v -E '^(#|$)' > "$TMP/deny"
    [ -s "$TMP/deny" ] && DENY="$TMP/deny"
fi
if [ -z "$DENY" ] && [ "${CI:-}" != "true" ]; then
    add_finding ".local/denylist.txt" 0 "denylist-missing-or-empty"
fi

# ---------------------------------------------------------------- path rules
PATH_RE='(^|/)\.local/|(^|/)denylist[^/]*\.txt$|\.(p8|p12|pem|key|keystore|jks|mobileprovision|provisionprofile|xcresult|xcarchive|dSYM|ipa)$|\.(xcresult|xcarchive|dSYM)/|(^|/)AuthKey_[^/]*$|service-account[^/]*\.json$|(^|/)[^/]*credentials[^/]*\.json$|(^|/)GoogleService-Info\.plist$|(^|/)google-services\.json$|(^|/)Local\.xcconfig$|(^|/)\.env$|(^|/)\.env\.[^/]+$'

check_path() { # $1 = path
    if printf '%s\n' "$1" | grep -q -i -E -e "$PATH_RE"; then
        add_finding "$1" 1 "forbidden-path"
    fi
    if printf '%s\n' "$1" | deny_match; then
        add_finding "$1" 1 "denylist"
    fi
}

# ---------------------------------------------------------------- content rules
# Patterns are assembled from pieces so this file does not match itself.
D5='-----'
RE_PEM="${D5}BEGIN [A-Z ]*PRIVATE KEY${D5}"
RE_JSONKEY="[\"']private_key[\"'][[:space:]]*[:=][[:space:]]*[\"'][^\"']"
RE_SVC="\"type\"[[:space:]]*:[[:space:]]*\"service_account\""
RE_SK="(^|[^A-Za-z0-9])sk_((live|test)_)?[A-Za-z0-9]{20,}"
RE_RC="(^|[^A-Za-z0-9])(appl|goog|amzn|strp|rcb)_[A-Za-z0-9]{20,}"
RE_GKEY="AIza[0-9A-Za-z_-]{35}"
RE_JWT="eyJ[A-Za-z0-9_-]{10,}\\.eyJ[A-Za-z0-9_-]{10,}\\.[A-Za-z0-9_-]{10,}"

# .guard-allowlist: tab-separated "<rule><TAB><path ERE><TAB><line ERE>". A finding is dropped only when
# the rule, the path and the text of the line all match, so a real secret next to it is still caught.
ALLOWFILE="$TOP/.guard-allowlist"
allowed() { # $1 = rule, $2 = label, $3 = line text
    [ -f "$ALLOWFILE" ] || return 1
    local r p l
    while IFS=$'\t' read -r r p l; do
        case "$r" in "" | "#"*) continue ;; esac
        [ "$r" = "$1" ] || continue
        printf '%s\n' "$2" | grep -q -E -e "$p" || continue
        printf '%s\n' "$3" | grep -q -E -e "$l" || continue
        return 0
    done < "$ALLOWFILE"
    return 1
}

rule_lines() { # $1 = file, $2 = label, $3 = rule name, $4 = ERE
    grep -a -n -E -e "$4" "$1" 2>/dev/null | cut -d: -f1 | while IFS= read -r ln; do
        allowed "$3" "$2" "$(sed -n "${ln}p" "$1")" && continue
        add_finding "$2" "$ln" "$3"
    done
}

scan_file() { # $1 = file on disk, $2 = label to report
    rule_lines "$1" "$2" private-key-block "$RE_PEM"
    rule_lines "$1" "$2" private-key-json "$RE_JSONKEY"
    rule_lines "$1" "$2" service-account-json "$RE_SVC"
    rule_lines "$1" "$2" secret-key-prefix "$RE_SK"
    rule_lines "$1" "$2" vendor-api-key "$RE_RC"
    rule_lines "$1" "$2" google-api-key "$RE_GKEY"
    rule_lines "$1" "$2" jwt "$RE_JWT"
    deny_lines "$1" | while IFS= read -r ln; do
        add_finding "$2" "$ln" "denylist"
    done
}

scan_blob() { # $1 = git object spec (rev:path), $2 = label
    if git show "$1" > "$TMP/blob" 2>/dev/null; then
        scan_file "$TMP/blob" "$2"
    else
        add_finding "$2" 0 "unreadable"
    fi
}

# ---------------------------------------------------------------- gitleaks
printf '%s' '{{ range . }}{{ .File }}:{{ .StartLine }}: gitleaks-{{ .RuleID }}{{ "\n" }}{{ end }}' > "$TMP/tmpl"

run_gitleaks() { # args: subcommand and scope flags
    local rc
    rm -f "$TMP/gl.report"
    gitleaks "$@" --no-banner --redact --log-level error --exit-code 3 \
        --report-format template --report-template "$TMP/tmpl" --report-path "$TMP/gl.report" > /dev/null 2> "$TMP/gl.err"
    rc=$?
    case $rc in
        0) ;;
        3)
            if [ -s "$TMP/gl.report" ]; then
                # "<file>:<line>: <rule>" - split from the right so file names with colons survive.
                sed -e 's#^.*gl-src-export/##' "$TMP/gl.report" | grep -v '^$' | while IFS= read -r gl; do
                    gl_rule="${gl##*: }"
                    gl_rest="${gl%: *}"
                    add_finding "${gl_rest%:*}" "${gl_rest##*:}" "$gl_rule"
                done
            else
                add_finding "gitleaks" 0 "leak"
            fi
            ;;
        *)
            echo "guard: gitleaks failed to run (exit $rc)" >&2
            head -n 5 "$TMP/gl.err" >&2
            exit 2
            ;;
    esac
}

# ---------------------------------------------------------------- scopes
case "$MODE" in
    staged)
        run_gitleaks protect --staged --source .
        git diff --cached --name-only -z --diff-filter=ACMRT > "$TMP/files" || exit 2
        while IFS= read -r -d '' f; do
            check_path "$f"
            scan_blob ":0:$f" "$f"
        done < "$TMP/files"
        if [ -n "$DENY" ]; then
            for who in GIT_AUTHOR_IDENT GIT_COMMITTER_IDENT; do
                git var "$who" 2>/dev/null | deny_match && add_finding "git-identity" 1 "denylist"
            done
        fi
        ;;
    tree)
        mkdir -p "$TMP/gl-src-export" || exit 2
        git checkout-index -a --prefix="$TMP/gl-src-export/" || exit 2
        run_gitleaks detect --no-git --source "$TMP/gl-src-export"
        git ls-files -z > "$TMP/files" || exit 2
        while IFS= read -r -d '' f; do
            check_path "$f"
            scan_blob ":0:$f" "$f"
        done < "$TMP/files"
        ;;
    text)
        mkdir -p "$TMP/gl-src-export" || exit 2
        cat > "$TMP/gl-src-export/text" || exit 2
        run_gitleaks detect --no-git --source "$TMP/gl-src-export"
        scan_file "$TMP/gl-src-export/text" "text"
        ;;
    range)
        set -f
        # shellcheck disable=SC2086
        git rev-list $SPEC > "$TMP/commits" 2> "$TMP/revlist.err" || {
            echo "guard: cannot resolve range" >&2
            head -n 3 "$TMP/revlist.err" >&2
            exit 2
        }
        run_gitleaks detect --source . --log-opts="$SPEC"
        while IFS= read -r c; do
            [ -n "$c" ] || continue
            short="$(printf '%s' "$c" | cut -c1-7)"
            git log -1 --format='%an <%ae>%n%cn <%ce>%n%B' "$c" > "$TMP/msg" 2>/dev/null || add_finding "commit-$short" 0 "unreadable"
            scan_file "$TMP/msg" "commit-$short"
            git diff-tree -r -z -m --root --no-commit-id --name-only --diff-filter=ACMRT "$c" > "$TMP/files" || {
                add_finding "commit-$short" 0 "unreadable"
                continue
            }
            while IFS= read -r -d '' f; do
                check_path "$f"
                scan_blob "$c:$f" "$f"
            done < "$TMP/files"
        done < "$TMP/commits"
        ;;
esac

if [ -s "$FINDINGS" ]; then
    sort -u "$FINDINGS"
    echo "guard: findings above (matched text is never printed). See docs/development/real-accounts.md." >&2
    exit 1
fi
exit 0
