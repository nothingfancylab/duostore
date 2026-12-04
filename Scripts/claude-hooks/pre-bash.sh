#!/bin/bash
# Claude Code PreToolUse hook for the Bash tool. Reads the hook JSON on stdin; exit 2 blocks the call.
#
# 1. Blocks commands that mention the private folder, key files or Keychain secret reads, and the common
#    recursive reads and listings that would sweep it up without naming it: grep -r, any find over the
#    project root (also inside $(...), loops and pipes to xargs), ls -R, tree, du -a, fd -I/-u, ag -u,
#    rg --no-ignore/-u, git status --ignored, git ls-files -o/-i without --exclude-standard, git clean -x/-X,
#    and tar/cp/rsync/zip of the project root.
#    Allowed: existence checks (test/[ -e|-f|-s|-d .local/...), "mkdir -p .local", "git check-ignore .local/...",
#    "grep -r --exclude-dir=.local", the one find exclusion "find . -path ./.local -prune -o ...", listings of
#    a named subdirectory, and running Scripts/guard.sh or Scripts/setup-dev.sh (they name none of these paths).
# 2. For "git commit" and "git push" runs Scripts/guard.sh first and blocks on failure. Refuses --no-verify,
#    any short-flag cluster with n (-n, -anm), and commit -a / --all (the git pre-commit hook is the real check;
#    this one only looks at the index as it is now). The command text of a commit goes through guard.sh --text.
# 3. For gh commands that write text to GitHub (pr/issue/release create|edit|comment|review|merge|close|reopen, gh api), the
#    command text and any body file it names go through guard.sh --text; a hit blocks the call.
# 4. Fails closed: without jq, or without a command in the input, the call is blocked.
#
# This is a guard rail against accidents, not a security boundary: obfuscated commands or scripts that open
# files themselves can evade it. Read-deny rules in .claude/settings.json cover the built-in file tools.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
project="${CLAUDE_PROJECT_DIR:-$(cd "$here/../.." && pwd)}"

PASS2=0
block() {
    echo "Blocked by Scripts/claude-hooks/pre-bash.sh: $1" >&2
    if [ "$PASS2" = 1 ]; then
        echo "(Found with quotes ignored. If the command only mentions this in a comment, heredoc or message, write that text with a file tool or a body file.)" >&2
    fi
    echo "See docs/development/real-accounts.md. Ask the owner to run it instead." >&2
    exit 2
}

input="$(cat)"
command -v jq >/dev/null 2>&1 || block "jq is required by this hook and was not found (brew install jq)"
cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null)"
[ -n "$cmd" ] || block "no command found in the hook input"
command -v awk >/dev/null 2>&1 || block "awk is required by this hook and was not found"
[ ${#cmd} -le 100000 ] || block "the command is over 100 KB; write long text to a file and pass the file"
# Relative paths in the command are resolved against the shell's working directory (project root if unknown).
base="$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)"
[ -n "$base" ] || base="$project"

# --- 1. private paths -------------------------------------------------------------------------
rest="$cmd"
strip() { rest="$(printf '%s' "$rest" | sed -E -e "$1")"; }
# Home-level ~/.local (pipx, uv, ...) is not the project's private folder.
strip 's#(~|\$HOME|\$\{HOME\}|/Users/[^/ ]+|/home/[^/ ]+)/\.local/#HOMELOCAL/#g'
# Allowed forms, removed before the check so that "test -s .local/x && cat .local/x" still blocks.
strip 's#(^|[;&|[:space:](])(test|\[)[[:space:]]+-[efsdr][[:space:]]+[^[:space:];&|)]*\.local(/[A-Za-z0-9._-]*)?#\1#g'
strip 's#mkdir[[:space:]]+-p[[:space:]]+\.local/?#mkdir#g'
strip 's#git[[:space:]]+check-ignore([[:space:]]+-[a-z]+)*[[:space:]]+[^[:space:];&|)]*\.local/?[^[:space:];&|)]*#git check-ignore#g'
strip "s#--exclude-dir=['\"]?\\.local/?['\"]?#--exclude-dir=EXCLUDED#g"
# The one allowed find exclusion: "find . -path ./.local -prune -o ..." (its position is checked in 1b).
strip "s#-path[[:space:]]+['\"]?\\./\\.local['\"]?[[:space:]]+-prune[[:space:]]+-o([[:space:]]|\$)#-path EXCLUDED -prune -o\\1#g"
strip 's#\.env\.(example|sample)#ENVEXAMPLE#g'

pat_local='(^|[^A-Za-z0-9_.-])\.local($|[^A-Za-z0-9_-])'
pat_files='[A-Za-z0-9_*?}"]\.(p8|p12|pem|key|keystore|jks|mobileprovision|provisionprofile)($|[^A-Za-z0-9_])'
pat_names='AuthKey_|service-account|GoogleService-Info|google-services\.json|Local\.xcconfig|credentials[A-Za-z0-9_.-]*\.json|denylist\.txt|(^|[^A-Za-z0-9_.-])\.env($|[^A-Za-z0-9_-])|\.env\.[A-Za-z]'
pat_keychain='security[[:space:]]+(-[a-z]+[[:space:]]+)*(find-(generic|internet)-password|dump-keychain|export)'

printf '%s' "$rest" | grep -q -i -E -e "$pat_local" && block "command mentions the private .local/ folder"
printf '%s' "$rest" | grep -q -i -E -e "$pat_files" && block "command mentions a key file"
printf '%s' "$rest" | grep -q -i -E -e "$pat_names" && block "command mentions a credential or private file"
printf '%s' "$rest" | grep -q -E -e "$pat_keychain" && block "command reads Keychain secrets"

# --- 1b. recursive reads and listings that do not name the folder -----------------------------
unquote() {
    local t="$1"
    t="${t#[\"\']}"
    t="${t%[\"\']}"
    printf '%s' "$t"
}
is_root_tok() { # true for ".", "./", "*", the project root and similar
    local t
    t="$(unquote "$1")"
    # Trailing "/" and "/." do not change the directory: ./. and $PWD/ are the root too.
    while :; do
        case "$t" in
            ?*/.) t="${t%/.}" ;;
            ?*/) t="${t%/}" ;;
            *) break ;;
        esac
    done
    case "$t" in
        . | ./\* | \* | .. | ~ | / | '$PWD' | '${PWD}' | '$CLAUDE_PROJECT_DIR' | '${CLAUDE_PROJECT_DIR}') return 0 ;;
    esac
    [ "$t" = "$project" ] || [ "$t" = "$project/" ]
}

norm_path() { # absolute path -> without "." and ".." parts and trailing slashes
    local part out=""
    local IFS=/
    set -f
    for part in $1; do
        case "$part" in
            '' | .) ;;
            ..) out="${out%/*}" ;;
            *) out="$out/$part" ;;
        esac
    done
    set +f
    printf '%s' "${out:-/}"
}
proj_n="$(norm_path "$project")"

CD_SEEN=0
RESOLVED=""
resolve() { # path token -> RESOLVED (absolute); fails when the token cannot be known from the text
    local t
    t="$(unquote "$1")"
    case "$t" in "~") t="$HOME" ;; "~/"*) t="$HOME/${t#"~/"}" ;; esac
    case "$t" in '' | *'$'* | *'`'* | *'*'* | *'?'* | *'['* | '~'*) return 1 ;; esac
    case "$t" in
        /*) ;;
        *)
            [ $CD_SEEN = 1 ] && return 1 # "cd elsewhere && find x": x is not relative to the known directory
            t="$base/$t"
            ;;
    esac
    RESOLVED="$(norm_path "$t")" || return 1
    [ -n "$RESOLVED" ]
}
covers_project() { # true when the path token is the project root, one of its parents, or unknowable
    resolve "$1" || return 0
    [ "$RESOLVED" = "/" ] && return 0
    [ "$RESOLVED" = "$proj_n" ] && return 0
    case "$proj_n/" in "$RESOLVED"/*) return 0 ;; esac
    return 1
}
listing_covers_project() { # $1 = options that take a value; then the arguments. True unless every path is safe
    local takes=" $1 " t skip=0 real=0
    shift
    for t in "$@"; do
        if [ $skip = 1 ]; then
            skip=0
            continue
        fi
        case "$t" in
            -*)
                case "$takes" in *" $t "*) skip=1 ;; esac
                continue
                ;;
        esac
        covers_project "$t" && return 0
        [ -e "$RESOLVED" ] && real=1
    done
    [ $real = 1 ] && return 1
    covers_project . # no path given: the working directory
}

# shell_words MODE TEXT: a left-to-right pass over the text that tracks single quotes, double quotes,
# backslash escapes, $( ), backticks and ( ), so a closing quote never pairs with the next opening one.
#   seg:   one simple command per line, its words separated by \037, quotes removed; a word that
#          had any quoted part starts with \002. Command substitutions are commands of their own.
#   words: one shell word per line, raw (quotes kept); separators (; & |) end a word.
shell_words() {
    printf '%s' "${2//$'\001'/ }" | awk -v mode="$1" '
    function top() { return substr(st, length(st), 1) }
    function push(c) { st = st c }
    function pop() { st = substr(st, 1, length(st) - 1) }
    function flush() {
        if (INW[dp]) { SEG[dp] = SEG[dp] (NW[dp] ? US : "") (Q[dp] ? QM : "") W[dp]; NW[dp]++ }
        W[dp] = ""; INW[dp] = 0; Q[dp] = 0
    }
    function brk() { flush(); if (NW[dp]) print SEG[dp]; SEG[dp] = ""; NW[dp] = 0 }
    function add(c) { if (mode == "words") { word = word c; inword = 1 } else { W[dp] = W[dp] c; INW[dp] = 1 } }
    function opensub(kind) { add("$("); push(kind); dp++; W[dp] = ""; INW[dp] = 0; Q[dp] = 0; SEG[dp] = ""; NW[dp] = 0 }
    function closesub() { brk(); dp--; pop() }
    function rawflush() { if (inword) print word; word = ""; inword = 0 }
    BEGIN { RS = "\001"; US = sprintf("%c", 31); QM = sprintf("%c", 2)
        SQ = sprintf("%c", 39); DQ = sprintf("%c", 34); BS = sprintf("%c", 92); BT = sprintf("%c", 96) }
    {
        text = $0; n = length(text); st = ""; word = ""; inword = 0; dp = 0
        W[0] = ""; INW[0] = 0; Q[0] = 0; SEG[0] = ""; NW[0] = 0
        for (i = 1; i <= n; i++) {
            c = substr(text, i, 1); d = substr(text, i + 1, 1); t = top()
            if (mode == "words") {
                if (t == "S") { add(c); if (c == SQ) pop(); continue }
                if (c == BS) { add(c d); i++; continue }
                if (t == "D") {
                    add(c)
                    if (c == DQ) pop()
                    else if (c == "$" && d == "(") { add(d); i++; push("P") }
                    else if (c == BT) push("B")
                    continue
                }
                if (st == "" && (c == " " || c == "\t" || c == "\n")) { rawflush(); continue }
                if (st == "" && (c == ";" || c == "&" || c == "|")) { rawflush(); continue }
                add(c)
                if (c == SQ) push("S")
                else if (c == DQ) push("D")
                else if (c == "$" && d == "(") { add(d); i++; push("P") }
                else if (c == BT) { if (t == "B") pop(); else push("B") }
                else if (c == "(") push("G")
                else if (c == ")" && (t == "P" || t == "G")) pop()
                continue
            }
            if (t == "S") { if (c == SQ) pop(); else add(c == "\n" ? " " : c); continue }
            if (t == "D") {
                if (c == DQ) pop()
                else if (c == BS) { add(d == "\n" ? " " : d); i++ }
                else if (c == "$" && d == "(") { opensub("P"); i++ }
                else if (c == BT) opensub("B")
                else add(c == "\n" ? " " : c)
                continue
            }
            if (c == " " || c == "\t") { flush(); continue }
            if (c == "\n") { brk(); continue }
            if (c == BS) { if (d != "\n") add(d); i++; continue }
            if (c == SQ) { push("S"); INW[dp] = 1; Q[dp] = 1; continue }
            if (c == DQ) { push("D"); INW[dp] = 1; Q[dp] = 1; continue }
            if (c == "$" && d == "(") { opensub("P"); i++; continue }
            if (c == "$" && d == "{") {
                k = index(substr(text, i), "}")
                if (k) { add(substr(text, i, k)); i += k - 1; continue }
            }
            if (c == BT) { if (t == "B") closesub(); else opensub("B"); continue }
            if (c == "(") { brk(); push("G"); continue }
            if (c == ")") { if (t == "P") closesub(); else { brk(); if (t == "G") pop() }; continue }
            if (c == ";" || c == "&" || c == "|") { brk(); continue }
            if ((c == "{" || c == "}") && !INW[dp]) { brk(); continue }
            add(c)
        }
        if (mode == "words") rawflush(); else { while (dp > 0) { brk(); dp-- }; brk() }
    }'
}

segments() { shell_words seg "$1"; }

# Pass 2, deliberately dumb: quotes and backslashes deleted, redirections dropped, split on every
# separator and on $( and backticks. It only adds blocks; it never allows anything by itself.
blind_segments() {
    printf '%s' "$1" | tr -d "\"'\\\\" | sed -E \
        -e 's/[0-9]*>&[0-9-]*/ /g' \
        -e 's/&>>?/ > /g' \
        -e 's/[0-9]*(>>?|<<?<?)[[:space:]]*[^[:space:];&|()<>{}]*/ /g' \
        -e 's/\$\(/\n/g' |
        tr ';&|(){}`' '\n\n\n\n\n\n\n\n' | tr -s '[:blank:]' '\037'
}

SEG_CMD=""
SEG_ARGS=()
SEG_QUOTED=()
US=$'\037'
QM=$'\002'
wrapper_takes_value() { # $1 = wrapper, $2 = option: true when the option takes the next word
    case "$1:$2" in
        sudo:-u | sudo:-g | sudo:-h | sudo:-p | sudo:-C | sudo:-D | sudo:-R | sudo:-T | sudo:-U | sudo:-r | sudo:-t) return 0 ;;
        doas:-u | doas:-C) return 0 ;;
        env:-u | env:-C | env:-P | env:-S) return 0 ;;
        nice:-n) return 0 ;;
        timeout:-s | timeout:-k) return 0 ;;
        exec:-a) return 0 ;;
        stdbuf:-i | stdbuf:-o | stdbuf:-e) return 0 ;;
        caffeinate:-t | caffeinate:-w) return 0 ;;
        xargs:-I | xargs:-J | xargs:-L | xargs:-n | xargs:-P | xargs:-s | xargs:-E | xargs:-R | xargs:-S) return 0 ;;
    esac
    return 1
}
parse_segment() { # sets SEG_CMD, SEG_ARGS and SEG_QUOTED from one line of segments output
    local -a w wq
    local t raw
    w=()
    wq=()
    local IFS="$US"
    set -f
    for raw in $1; do
        [ -n "$raw" ] || continue
        case "$raw" in
            "$QM"*)
                w+=("${raw#"$QM"}")
                wq+=(1)
                ;;
            *)
                w+=("$raw")
                wq+=(0)
                ;;
        esac
    done
    set +f
    unset IFS
    local i=0 n=${#w[@]} wrap
    while [ $i -lt $n ]; do
        t="${w[$i]}"
        # A wrapper may be given by path (/usr/bin/env); a quoted word is never a redirection.
        [ "${wq[$i]}" = 1 ] || case "$t" in
            [0-9]*'>'* | [0-9]*'<'* | '>'* | '<'* | '&>'*)
                case "$t" in
                    *[\<\>] | *'>&') i=$((i + 2)) ;; # the target is the next word
                    *) i=$((i + 1)) ;;
                esac
                continue
                ;;
        esac
        case "$t" in */*) case "${t##*/}" in sudo | doas | env | command | builtin | time | nice | nohup | exec | timeout | xargs | stdbuf | caffeinate) t="${t##*/}" ;; esac ;; esac
        case "$t" in
            [A-Za-z_]*=*) i=$((i + 1)) ;; # an assignment before the command
            sudo | doas | env | command | builtin | time | nice | nohup | exec | timeout | xargs | stdbuf | caffeinate)
                wrap="$t"
                i=$((i + 1))
                while [ $i -lt $n ]; do
                    case "${w[$i]}" in
                        --)
                            i=$((i + 1))
                            break
                            ;;
                        -*)
                            if wrapper_takes_value "$wrap" "${w[$i]}"; then i=$((i + 2)); else i=$((i + 1)); fi
                            ;;
                        [A-Za-z_]*=*) [ "$wrap" = env ] || break; i=$((i + 1)) ;;
                        *) break ;;
                    esac
                done
                [ "$wrap" = timeout ] && i=$((i + 1)) # the duration
                ;;
            eval | do | then | else | elif | if | while | until | !) i=$((i + 1)) ;;
            bash | sh | zsh | dash | ksh) # bash -c "...", seen with the quotes removed
                case "${w[$((i + 1))]:-}" in
                    -*c*) i=$((i + 2)) ;;
                    *) break ;;
                esac
                ;;
            *) break ;;
        esac
    done
    SEG_CMD=""
    SEG_ARGS=()
    SEG_QUOTED=()
    [ $i -lt $n ] || return 0
    SEG_CMD="${w[$i]##*/}"
    i=$((i + 1))
    while [ $i -lt $n ]; do
        SEG_ARGS+=("${w[$i]}")
        SEG_QUOTED+=("${wq[$i]}")
        i=$((i + 1))
    done
}

check_grep() {
    local t rec=0 npos=0 roots=0 patgiven=0 excl=0 skip=0 paths dval=0
    for t in "$@"; do
        if [ $dval = 1 ]; then # -d ACTION
            dval=0
            [ "$t" = recurse ] && rec=1
            continue
        fi
        if [ $skip = 1 ]; then
            skip=0
            continue
        fi
        case "$t" in
            --recursive | --dereference-recursive | --directories=recurse) rec=1 ;;
            --exclude-dir=.local | --exclude-dir=.local/) excl=1 ;;
            --*) ;;
            -e | -f) patgiven=1 skip=1 ;;
            -A | -B | -C | -m | -D) skip=1 ;;
            -d) dval=1 ;;
            -*[rR]*) rec=1 ;;
            -*) ;;
            *)
                npos=$((npos + 1))
                is_root_tok "$t" && roots=1
                ;;
        esac
    done
    paths=$npos
    [ $patgiven = 0 ] && paths=$((npos - 1))
    if [ $rec = 1 ] && [ $excl = 0 ] && { [ $roots = 1 ] || [ $paths -le 0 ]; }; then
        block "recursive grep over the project root would read the private folder; use git grep or rg, or name a subdirectory"
    fi
}

check_find() {
    local -a a roots
    local n i=0 t excl=0 depth=0 r
    a=("$@")
    n=${#a[@]}
    roots=()
    while [ $i -lt $n ]; do # options and roots before the expression
        t="${a[$i]}"
        case "$t" in
            -H | -L | -P | -E | -X | -s | -x | -O*) ;;
            -d) depth=1 ;;
            -D) i=$((i + 1)) ;;
            -f)
                i=$((i + 1))
                [ $i -lt $n ] && roots+=("${a[$i]}")
                ;;
            -* | \( | \! | \\\( | \\\!) break ;;
            *) roots+=("$t") ;;
        esac
        i=$((i + 1))
    done
    # The exclusion counts only directly after the roots: -path ./.local -prune -o
    if [ $((i + 3)) -lt $n ] && [ "${a[$i]}" = -path ] && [ "$(unquote "${a[$((i + 1))]}")" = ./.local ] \
        && [ "${a[$((i + 2))]}" = -prune ] && [ "${a[$((i + 3))]}" = -o ]; then
        excl=1
    fi
    while [ $i -lt $n ]; do
        case "${a[$i]}" in -depth | -d | -delete) depth=1 ;; esac
        i=$((i + 1))
    done
    [ ${#roots[@]} -gt 0 ] || roots=(.)
    for r in "${roots[@]}"; do
        covers_project "$r" || continue
        if [ $excl = 1 ] && [ $depth = 0 ] && [ "$r" = . ] && [ "$RESOLVED" = "$proj_n" ]; then
            continue
        fi
        block "find over the project root would list or read the private folder; name a subdirectory, use git ls-files, or start with: find . -path ./.local -prune -o"
    done
}

check_git_reads() {
    local t sub="" skip=0
    local -a s
    s=()
    for t in "$@"; do
        if [ -z "$sub" ]; then
            if [ $skip = 1 ]; then
                skip=0
                continue
            fi
            case "$t" in
                -C | -c | --git-dir | --work-tree | --namespace) skip=1 ;;
                -*) ;;
                *) sub="$t" ;;
            esac
            continue
        fi
        s+=("$t")
    done
    local others=0 ign=0 std=0 xprev=""
    case "$sub" in ls-files | status | clean)
        for t in ${s[@]+"${s[@]}"}; do
            case "$xprev:$t" in
                -x:!* | -e:!* | --exclude:!* | *:--exclude=!* | *:-x!* | *:-e!*) block "a negated exclude (!pattern) brings ignored files, the private folder among them, back in" ;;
            esac
            xprev="$t"
        done
        ;;
    esac
    case "$sub" in
        add)
            for t in ${s[@]+"${s[@]}"}; do
                case "$t" in
                    --f*) block "git add --force adds ignored files, the private folder among them" ;;
                    --*) ;;
                    -*f*) block "git add -f adds ignored files, the private folder among them" ;;
                esac
            done
            ;;
        grep)
            for t in ${s[@]+"${s[@]}"}; do
                case "$t" in
                    --no-i* | --no-e* | --u*) block "git grep over untracked or ignored files would read the private folder" ;;
                esac
            done
            ;;
        status)
            for t in ${s[@]+"${s[@]}"}; do
                case "$t" in --ignored*) block "git status --ignored lists the private folder's files" ;; esac
            done
            ;;
        ls-files)
            for t in ${s[@]+"${s[@]}"}; do
                case "$t" in
                    # Long options as git accepts them, abbreviated too: --o* is --others, --i* --ignored.
                    --o*) others=1 ;;
                    --i*) ign=1 ;;
                    --exclude-s*) [[ --exclude-standard == "$t"* ]] && std=1 ;;
                    --*) ;;
                    -*)
                        case "$t" in *o*) others=1 ;; esac
                        case "$t" in *i*) ign=1 ;; esac
                        ;;
                esac
            done
            [ $ign = 1 ] && block "git ls-files --ignored lists the private folder's files"
            [ $others = 1 ] && [ $std = 0 ] && block "git ls-files --others without --exclude-standard lists the private folder's files"
            ;;
        stash)
            for t in ${s[@]+"${s[@]}"}; do
                case "$t" in
                    --a*) block "git stash --all moves ignored private files into a stash and deletes them; use git stash -u" ;;
                    --*) ;;
                    -*a*) block "git stash -a moves ignored private files into a stash and deletes them; use git stash -u" ;;
                esac
            done
            ;;
        clean)
            for t in ${s[@]+"${s[@]}"}; do
                case "$t" in
                    --*) ;;
                    -*[xX]*) block "git clean -x or -X would delete (or with -n list) the private folder" ;;
                esac
            done
            ;;
    esac
}

is_root_dot_glob() { # an unquoted glob at the root that matches the private folder: .*, .*/*, .[!.]*, ./.*
    local t="${1#./}" comp
    comp="${t%%/*}"
    case "$comp" in .*[*?[]*) ;; *) return 1 ;; esac
    # shellcheck disable=SC2053 # the right side is the glob itself
    [[ .local == $comp ]] || return 1
    covers_project .
}

check_segment() { # SEG_CMD and SEG_ARGS are set
    local t first any k skip target
    local -a pos
    # Root dot globs: pass 1 only, because only pass 1 knows a word was quoted (a quoted ".*" is a
    # regex). Every command, except those that only print their words and the pattern of a search.
    if [ "$PASS2" = 0 ]; then
        local patpos=-1
        case "$SEG_CMD" in
            echo | printf | : | true) patpos=-2 ;;
            grep | egrep | fgrep | zgrep | rg | sed | awk)
                for k in "${!SEG_ARGS[@]}"; do
                    case "${SEG_ARGS[$k]}" in -e | -f | --regexp | --file) patpos=-3 ;; -*) ;; *)
                        [ "$patpos" = -1 ] && patpos=$k
                        break
                        ;;
                    esac
                done
                ;;
        esac
        if [ "$patpos" != -2 ]; then
            for k in "${!SEG_ARGS[@]}"; do
                [ "${SEG_QUOTED[$k]}" = 1 ] && continue
                [ "$k" = "$patpos" ] && continue
                is_root_dot_glob "${SEG_ARGS[$k]}" && block "a dot-file glob at the project root also matches the private folder; name the files"
            done
        fi
    fi
    case "$SEG_CMD" in
        ack)
            listing_covers_project "--type -t -G --ignore-dir --match" ${SEG_ARGS[@]+"${SEG_ARGS[@]}"} \
                && block "ack reads ignored files; over the project root it would read the private folder. Use git grep or rg"
            ;;
        grep | egrep | fgrep | zgrep) check_grep ${SEG_ARGS[@]+"${SEG_ARGS[@]}"} ;;
        find) check_find ${SEG_ARGS[@]+"${SEG_ARGS[@]}"} ;;
        ls)
            for t in ${SEG_ARGS[@]+"${SEG_ARGS[@]}"}; do
                case "$t" in
                    --recursive) ;;
                    --*) continue ;;
                    -*R*) ;;
                    *) continue ;;
                esac
                listing_covers_project "" ${SEG_ARGS[@]+"${SEG_ARGS[@]}"} \
                    && block "ls -R over the project root lists the private folder; name a subdirectory or use git ls-files"
            done
            ;;
        diff)
            for t in ${SEG_ARGS[@]+"${SEG_ARGS[@]}"}; do
                case "$t" in
                    --recursive) ;;
                    --*) continue ;;
                    -*r*) ;;
                    *) continue ;;
                esac
                listing_covers_project "-x -X -I -L -U -C -F -S --label --exclude --exclude-from" ${SEG_ARGS[@]+"${SEG_ARGS[@]}"} \
                    && block "diff -r over the project root reads the private folder; name subdirectories"
            done
            ;;
        tree)
            listing_covers_project "-L -I -P -o -H -T --charset --filelimit --timefmt" ${SEG_ARGS[@]+"${SEG_ARGS[@]}"} \
                && block "tree over the project root lists the private folder; name a subdirectory or use git ls-files"
            ;;
        du)
            for t in ${SEG_ARGS[@]+"${SEG_ARGS[@]}"}; do
                case "$t" in
                    --all) ;;
                    --*) continue ;;
                    -*a*) ;;
                    *) continue ;;
                esac
                listing_covers_project "-d -B -I -t" ${SEG_ARGS[@]+"${SEG_ARGS[@]}"} \
                    && block "du -a over the project root lists the private folder; name a subdirectory"
            done
            ;;
        fd | fdfind)
            for t in ${SEG_ARGS[@]+"${SEG_ARGS[@]}"}; do
                case "$t" in
                    --no-ignore* | --unrestricted) block "fd without ignore rules would list the private folder" ;;
                    --*) ;;
                    -*[Iu]*) block "fd -I or -u would list the private folder" ;;
                esac
            done
            ;;
        ag)
            for t in ${SEG_ARGS[@]+"${SEG_ARGS[@]}"}; do
                case "$t" in
                    --unrestricted | --skip-vcs-ignores) block "ag without ignore rules would read the private folder" ;;
                    --*) ;;
                    -*[uU]*) block "ag -u or -U would read the private folder" ;;
                esac
            done
            ;;
        git) check_git_reads ${SEG_ARGS[@]+"${SEG_ARGS[@]}"} ;;
        rg)
            for t in ${SEG_ARGS[@]+"${SEG_ARGS[@]}"}; do
                case "$t" in
                    --no-ignore* | --unrestricted) block "rg without ignore rules would read the private folder" ;;
                    --*) ;;
                    -*u*) block "rg -u would read the private folder" ;;
                esac
            done
            ;;
        cp | mv | rsync | scp)
            # Sources are the words that are neither options nor option values. The last one is the
            # destination unless -t/--target-directory names it or it is the only one (rsync -r . lists).
            pos=()
            skip=0
            target=0
            for t in ${SEG_ARGS[@]+"${SEG_ARGS[@]}"}; do
                if [ $skip = 1 ]; then
                    skip=0
                    continue
                fi
                case "$SEG_CMD:$t" in
                    *:-t | *:--target-directory) skip=1 target=1 ;;
                    *:--target-directory=* | *:-t?*) target=1 ;;
                    rsync:--exclude | rsync:--include | rsync:--filter | rsync:-f | rsync:--exclude-from \
                        | rsync:--include-from | rsync:--files-from | rsync:-e | rsync:--rsh | rsync:--rsync-path \
                        | rsync:--partial-dir | rsync:-T | rsync:--temp-dir | rsync:--compare-dest | rsync:--copy-dest \
                        | rsync:--link-dest | rsync:--backup-dir | rsync:--suffix | rsync:--chmod | rsync:--chown \
                        | rsync:--log-file | rsync:--password-file | rsync:--out-format | rsync:-B | rsync:-M \
                        | rsync:--remote-option | rsync:--max-size | rsync:--min-size | rsync:--timeout | rsync:--port \
                        | cp:-S | mv:-S | scp:-i | scp:-F | scp:-o | scp:-P | scp:-c | scp:-l | scp:-J | scp:-S | scp:-D | scp:-X)
                        skip=1
                        ;;
                    *:-*) ;;
                    *) pos+=("$t") ;;
                esac
            done
            first=${#pos[@]}
            [ $target = 0 ] && [ "$first" -gt 1 ] && first=$((first - 1))
            for t in ${pos[@]+"${pos[@]:0:$first}"}; do
                is_root_tok "$t" && block "copying the project root would copy the private folder"
                case "$t" in ..*) covers_project "$t" && block "copying the project root (or a parent of it) would copy the private folder" ;; esac
                case "$t" in *'$'* | *'`'*) block "the copy source comes from a variable or command substitution, so it cannot be checked; name the path" ;; esac
            done
            ;;
        tar | zip | ditto)
            any=0
            case "${SEG_ARGS[0]:-}" in -* | '') ;; *[cru]*) any=1 ;; esac
            for t in ${SEG_ARGS[@]+"${SEG_ARGS[@]}"}; do
                case "$t" in
                    --create | --append | --update) any=1 ;;
                    --*) ;;
                    -*[cru]*) any=1 ;;
                esac
            done
            [ "$SEG_CMD" = tar ] || any=1
            for t in ${SEG_ARGS[@]+"${SEG_ARGS[@]}"}; do
                [ $any = 1 ] && is_root_tok "$t" && block "archiving the project root would include the private folder"
                [ $any = 1 ] && case "$t" in ..*) covers_project "$t" && block "archiving the project root (or a parent of it) would include the private folder" ;; esac
                [ $any = 1 ] && case "$t" in *'$'* | *'`'*) block "the archive input comes from a variable or command substitution, so it cannot be checked; name the path" ;; esac
            done
            ;;
    esac
}

check_recursive_reads() { # $1 = segments, one per line
    local seg
    CD_SEEN=0
    while IFS= read -r seg; do
        parse_segment "$seg"
        case "$SEG_CMD" in cd | pushd | popd) CD_SEEN=1 ;; esac
    done <<< "$1"
    while IFS= read -r seg; do
        parse_segment "$seg"
        [ -n "$SEG_CMD" ] || continue
        check_segment
    done <<< "$1"
}
# Pass 1: quote-aware. The parser must succeed and find something in a command that has words.
segs="$(segments "$cmd")" || block "the command parser failed, so the command cannot be checked"
if [ -z "$segs" ] && printf '%s' "$cmd" | grep -q '[^[:space:]]'; then
    block "the command parser found no command, so the command cannot be checked"
fi
check_recursive_reads "$segs"
# Pass 2: quote-blind; block if either pass blocks.
PASS2=1
check_recursive_reads "$(blind_segments "$cmd")"
PASS2=0

# --- 2. commit and push -----------------------------------------------------------------------
# Simple and fail-closed: if the text anywhere holds the word git and, as a word, commit or push
# (plain, in a subshell, a substitution, after a keyword or wrapper, inside bash -c "..."), the whole
# text is treated as a commit or push: bypass flags found anywhere are refused and the guard runs.
# False positives only cost a guard run or ask the agent to run the plain command on its own.
# Quoted strings (commit messages) are replaced so their words cannot be mistaken for flags, unless
# git itself is only inside quotes or a shell wrapper is present, then the unscrubbed text is used.
scrubbed="$(printf '%s' "$cmd" | tr '\n' ' ' | sed -E -e "s/\"[^\"]*\"/Q/g" -e "s/'[^']*'/Q/g")"
flat="$(printf '%s' "$cmd" | tr '\n' ' ')"

# git as a bare word or as the basename of a path (/usr/bin/git, ./git)
has_git() { printf '%s' "$1" | grep -q -E -e '(^|[^A-Za-z0-9_.-])git([^A-Za-z0-9_-]|$)'; }
has_verb() { printf '%s' "$1" | grep -q -E -e "(^|[^A-Za-z0-9_-])$2([^A-Za-z0-9_-]|\$)"; }

run_guard() { # args for guard.sh; blocks with its output on failure
    local what="$1" out
    shift
    [ -x "$project/Scripts/guard.sh" ] || block "Scripts/guard.sh is missing or not executable"
    out="$(cd "$project" && "$project/Scripts/guard.sh" "$@" 2>&1)" || block "guard failed on $what:
$out"
}

text_guard() { # $1 = what, $2 = text. Blocks on any finding; output names rules and lines only
    local what="$1" out
    [ -x "$project/Scripts/guard.sh" ] || block "Scripts/guard.sh is missing or not executable"
    out="$(cd "$project" && printf '%s\n' "$2" | "$project/Scripts/guard.sh" --text 2>&1)" || block "guard failed on $what (matched text not shown):
$out"
}

# --- 3. text sent to GitHub -------------------------------------------------------------------
check_gh() {
    local t prev="" f text="$flat"
    local -a toks
    printf '%s' "$flat" | grep -q -E -e '(^|[^A-Za-z0-9_.-])gh([^A-Za-z0-9_-]|$)' || return 0
    if printf '%s' "$flat" | grep -q -E -e '(^|[^A-Za-z0-9_-])gist([^A-Za-z0-9_-]|$)' \
        && printf '%s' "$flat" | grep -q -E -e '(^|[^A-Za-z0-9_-])(create|new|edit)([^A-Za-z0-9_-]|$)'; then
        block "gh gist create/edit: gists are public text outside the guard; ask the owner"
    fi
    printf '%s' "$flat" | grep -q -E -e '(^|[^A-Za-z0-9_-])(secret|variable)[[:space:]]+set([^A-Za-z0-9_-]|$)' \
        && block "gh secret set and gh variable set send values the guard cannot check; ask the owner"
    printf '%s' "$flat" | grep -q -E -e '(^|[^A-Za-z0-9_-])release[[:space:]]+upload([^A-Za-z0-9_-]|$)' \
        && block "gh release upload publishes files outside the guard; ask the owner"
    printf '%s' "$flat" | grep -q -E -e '(^|[^A-Za-z0-9_-])(create|edit|comment|review|merge|close|reopen|api|workflow)([^A-Za-z0-9_-]|$)' || return 0
    # Text values built with command substitution cannot be checked; elsewhere ($(git rev-parse HEAD)
    # in an api path) a substitution is fine.
    local raw rprev="" val
    while IFS= read -r raw; do
        val=""
        case "$rprev" in
            --body | -b | --title | -t | --subject | --comment | -c | --message | -m | --notes | -n | --field | -f | --raw-field | -F) val="$raw" ;;
        esac
        case "$raw" in
            --body=* | --title=* | --subject=* | --comment=* | --message=* | --notes=* | --field=* | --raw-field=*) val="${raw#*=}" ;;
            -[btcmnfF]?*) val="${raw#-?}" ;;
        esac
        rprev="$raw"
        case "$val" in
            "'"*"'") ;;
            *'$'* | *'`'*) block "gh text taken from a variable or command substitution cannot be checked; write it to a file and pass it with --body-file (or -F)" ;;
        esac
    done <<< "$(shell_words words "$cmd" || echo '--body $(parser-failed)')"
    set -f
    # shellcheck disable=SC2207
    toks=($(printf '%s' "$flat" | tr -d "\"'"))
    set +f
    for t in ${toks[@]+"${toks[@]}"}; do
        f=""
        case "$prev" in
            --body-file | --notes-file | -F | --input | --field)
                case "$t" in *=@*) f="${t#*=@}" ;; *=*) ;; *) f="$t" ;; esac
                ;;
        esac
        case "$t" in
            --body-file=* | --notes-file=* | --input=*) f="${t#*=}" ;;
            *=@*) f="${t#*=@}" ;;
            -F?*) case "${t#-F}" in *=*) ;; *) f="${t#-F}" ;; esac ;;
        esac
        prev="$t"
        [ -n "$f" ] || continue
        [ "$f" = - ] && block "a gh body read from stdin cannot be checked; pass it inline or as a file"
        case "$f" in /*) ;; *) f="$base/$f" ;; esac
        [ -f "$f" ] && [ -r "$f" ] || block "the gh body file named in the command cannot be read for the check"
        text="$text
$(cat "$f")"
    done
    text_guard "text sent to GitHub" "$text"
}
check_gh

check_git() {
    local text="$scrubbed" is_commit=0 is_push=0 t flag remote branch spec prev
    local -a toks qtoks
    has_git "$flat" || return 0
    has_verb "$flat" commit && is_commit=1
    has_verb "$flat" push && is_push=1
    [ $is_commit = 1 ] || [ $is_push = 1 ] || return 0

    # Choose the text to look for flags in.
    if ! has_git "$scrubbed" || { [ $is_commit = 1 ] && ! has_verb "$scrubbed" commit && [ $is_push = 0 ]; } \
        || { [ $is_push = 1 ] && ! has_verb "$scrubbed" push && [ $is_commit = 0 ]; } \
        || printf '%s' "$scrubbed" | grep -q -E -e '(^|[^A-Za-z0-9_-])(bash|sh|zsh|dash|ksh|eval|xargs|su|ssh)([^A-Za-z0-9_-]|$)'; then
        text="$flat"
    fi
    printf '%s' "$text" | grep -q -E -e 'hooksPath' && block "overriding core.hooksPath skips the git hooks"

    set -f
    # shellcheck disable=SC2207
    toks=($(printf '%s' "$text" | tr ';&|(){}`$"'"'"'' '          '))
    set +f
    # Words that contain a quote character are also checked with the quotes removed and their contents
    # kept ("-n", '--no-verify', --no-"verify", core."hooksPath=x"). More false positives, never fewer.
    set -f
    # shellcheck disable=SC2207
    qtoks=($(printf '%s' "$flat" | tr ';&|(){}`$' '         ' | tr -s '[:space:]' '\n' | grep -E "[\"']" | tr -d "\"'"))
    set +f
    toks=(${toks[@]+"${toks[@]}"} ${qtoks[@]+"${qtoks[@]}"})
    for t in ${qtoks[@]+"${qtoks[@]}"}; do
        case "$t" in *hooksPath*) block "overriding core.hooksPath skips the git hooks" ;; esac
    done
    for t in ${toks[@]+"${toks[@]}"}; do
        case "$t" in
            --no-v*) block "--no-verify (or an abbreviation) is not allowed here" ;;
            --all) [ $is_commit = 1 ] && block "git commit --all stages files after the guard looked; run git add on named files instead" ;;
            --*) ;;
            -?*)
                flag="${t#-}"
                case "$flag" in *n*) block "short flags containing n (-n, -anm) skip hooks or do a dry run; run the plain git command on its own" ;; esac
                case "$flag" in *a*) [ $is_commit = 1 ] && block "git commit -a stages files after the guard looked; run git add on named files instead" ;; esac
                ;;
        esac
    done

    if [ $is_commit = 1 ]; then
        text_guard "the commit command and its message" "$flat"
        run_guard "staged changes" --staged
    fi
    if [ $is_push = 1 ]; then
        remote=""
        prev=""
        for t in ${toks[@]+"${toks[@]}"}; do
            if [ "$prev" = push ]; then
                case "$t" in -*) ;; *)
                    remote="$t"
                    break
                    ;;
                esac
                continue
            fi
            [ "$t" = push ] && prev=push
        done
        if [ -z "$remote" ]; then
            branch="$(cd "$project" && git branch --show-current 2>/dev/null)"
            [ -n "$branch" ] && remote="$(cd "$project" && git config "branch.$branch.remote" 2>/dev/null)"
        fi
        # Skip only what the destination remote already has; unknown or unparsable means the full history.
        if [ -n "$remote" ] && (cd "$project" && git remote get-url "$remote" >/dev/null 2>&1); then
            spec="--branches --tags --not --remotes=$remote"
        else
            spec="--branches --tags"
        fi
        run_guard "commits to be pushed" --range "$spec"
    fi
}
check_git
exit 0
