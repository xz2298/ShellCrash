#!/bin/sh
# Zero-plaintext Mihomo launcher wrapper for ShellCrash.
# If the target config file (-f <path>) is Age-encrypted, derives
# CLASH_AGE_SECRET_KEY in memory via subvault-helper, exports curated-CA
# flags, and execs the core directly so no secret ever touches disk.

[ -z "$CRASHDIR" ] && CRASHDIR=$(
    cd "$(dirname "$0")/.." 2>/dev/null && pwd
)

_sv_cfg=''
_sv_next=0
for _sv_arg in "$@"; do
    if [ "$_sv_next" = 1 ]; then
        _sv_cfg="$_sv_arg"
        _sv_next=0
        break
    fi
    case "$_sv_arg" in
        -f) _sv_next=1 ;;
        -f*) _sv_cfg="${_sv_arg#-f}" ; break ;;
    esac
done

[ -z "$_sv_cfg" ] && [ -n "$TMPDIR" ] && _sv_cfg="$TMPDIR/config.yaml"

if [ -n "$_sv_cfg" ] && [ -f "$_sv_cfg" ] &&
    head -n 1 "$_sv_cfg" 2>/dev/null | grep -q '^-----BEGIN AGE ENCRYPTED FILE-----$'; then
    [ -f "$CRASHDIR/configs/directories.env" ] && . "$CRASHDIR/configs/directories.env" 2>/dev/null
    . "$CRASHDIR/libs/subvault.sh"
    _sv_helper=$(subvault_bin) || {
        echo "vault_exec: subvault-helper not found" >&2
        exit 1
    }
    _sv_seed=$(subvault_seed_path)
    if [ ! -s "$_sv_seed" ]; then
        echo "vault_exec: missing local seed file" >&2
        exit 1
    fi
    CLASH_AGE_SECRET_KEY=$("$_sv_helper" cli-age-key "$_sv_seed") || {
        echo "vault_exec: failed to derive CLASH_AGE_SECRET_KEY" >&2
        exit 1
    }
    if [ -z "$CLASH_AGE_SECRET_KEY" ]; then
        echo "vault_exec: empty CLASH_AGE_SECRET_KEY" >&2
        exit 1
    fi
    export CLASH_AGE_SECRET_KEY
    export DISABLE_SYSTEM_CA=true
    export DISABLE_EMBED_CA=true
fi

# Strip literal shell redirection tokens (e.g. ">/dev/null") when invoked via systemd ExecStart
_sv_argc=$#
_sv_i=0
while [ "$_sv_i" -lt "$_sv_argc" ]; do
    _sv_arg=$1
    shift
    _sv_i=$((_sv_i + 1))
    case "$_sv_arg" in
        '>/dev/null'|'2>/dev/null'|'>/dev/null 2>&1') continue ;;
    esac
    set -- "$@" "$_sv_arg"
done

exec "$@"
