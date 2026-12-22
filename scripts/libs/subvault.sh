#!/bin/sh
# Generic zero-plaintext SubVault integration helpers for ShellCrash.
# Contains no embedded keys, domains, or credentials; delegates cryptographic
# operations to the external subvault-helper binary when present.

subvault_bin() {
    if [ -n "$SUBVAULT_HELPER" ] && [ -x "$SUBVAULT_HELPER" ]; then
        printf '%s\n' "$SUBVAULT_HELPER"
        return 0
    fi
    for _sv_cand in \
        "$CRASHDIR/tools/subvault-helper" \
        "$BINDIR/subvault-helper" \
        "/usr/local/bin/subvault-helper"; do
        [ -n "$_sv_cand" ] && [ -x "$_sv_cand" ] && {
            printf '%s\n' "$_sv_cand"
            return 0
        }
    done
    if command -v subvault-helper >/dev/null 2>&1; then
        command -v subvault-helper
        return 0
    fi
    return 1
}

is_vault_config() {
    [ -n "$1" ] && [ -f "$1" ] &&
        head -n 1 "$1" 2>/dev/null | grep -q '^-----BEGIN AGE ENCRYPTED FILE-----$'
}

subvault_dir() {
    printf '%s/vault\n' "$CRASHDIR"
}

subvault_seed_path() {
    printf '%s/vault/.sv_age_v5\n' "$CRASHDIR"
}

subvault_meta_path() {
    printf '%s/vault/meta.env\n' "$CRASHDIR"
}

subvault_ensure_seed() {
    _sv_dir=$(subvault_dir)
    _sv_seed=$(subvault_seed_path)
    [ -d "$_sv_dir" ] || {
        mkdir -p "$_sv_dir" || return 1
        chmod 700 "$_sv_dir" 2>/dev/null
    }
    if [ -s "$_sv_seed" ]; then
        chmod 600 "$_sv_seed" 2>/dev/null
        return 0
    fi
    _sv_hex=''
    if command -v openssl >/dev/null 2>&1; then
        _sv_hex=$(openssl rand -hex 32 2>/dev/null | tr -cd '0-9a-fA-F' | tr 'A-F' 'a-f')
    fi
    if [ "${#_sv_hex}" -lt 64 ] && [ -r /dev/urandom ]; then
        if command -v od >/dev/null 2>&1; then
            _sv_hex=$(od -An -tx1 -N32 /dev/urandom 2>/dev/null | tr -cd '0-9a-fA-F' | tr 'A-F' 'a-f')
        elif command -v hexdump >/dev/null 2>&1; then
            _sv_hex=$(hexdump -vn32 -e '32/1 "%02x"' /dev/urandom 2>/dev/null | tr -cd '0-9a-fA-F' | tr 'A-F' 'a-f')
        fi
    fi
    _sv_hex=$(printf '%s' "$_sv_hex" | cut -c 1-64)
    if [ "${#_sv_hex}" -ne 64 ]; then
        return 1
    fi
    (
        umask 077
        printf 'a5.%s:\n' "$_sv_hex" >"$_sv_seed.tmp.$$" &&
            chmod 600 "$_sv_seed.tmp.$$" &&
            mv -f "$_sv_seed.tmp.$$" "$_sv_seed"
    )
    _sv_rc=$?
    unset _sv_hex
    return "$_sv_rc"
}

subvault_core_supports_age() {
    [ -n "$1" ] && [ -f "$1" ] && grep -qa 'CLASH_AGE_SECRET_KEY' "$1" 2>/dev/null
}

subvault_json_esc() {
    printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

subvault_load_meta() {
    VAULT_NAME=''
    VAULT_QT=''
    VAULT_USERINFO=''
    VAULT_STATUS=''
    VAULT_HASH=''
    VAULT_UPDATED=''
    _sv_meta=$(subvault_meta_path)
    [ -r "$_sv_meta" ] && . "$_sv_meta"
}

subvault_proxy_port() {
    if [ -n "$(pidof CrashCore 2>/dev/null)" ]; then
        printf '%s\n' "${mix_port:-7890}"
    else
        printf '0\n'
    fi
}

subvault_ca_bundle() {
    for _sv_ca in \
        /etc/ssl/certs/ca-certificates.crt \
        /etc/ssl/cert.pem \
        /etc/pki/tls/certs/ca-bundle.crt; do
        if [ -s "$_sv_ca" ]; then
            printf '%s\n' "$_sv_ca"
            return 0
        fi
    done
    return 1
}

subvault_fetch() {
    _sv_code="$1"
    _sv_otp="$2"
    _sv_name="$3"
    _sv_helper=$(subvault_bin) || {
        printf '未找到 subvault-helper，请先放置于 %s/tools/subvault-helper\n' "$CRASHDIR" >&2
        return 1
    }
    subvault_ensure_seed || {
        printf '初始化本地密钥种子失败\n' >&2
        return 1
    }
    _sv_seed=$(subvault_seed_path)
    _sv_meta=$(subvault_meta_path)
    mkdir -p "$CRASHDIR/yamls" || return 1
    _sv_out="$CRASHDIR/yamls/config.yaml"
    if [ -n "$_sv_name" ]; then
        "$_sv_helper" cli-fetch "$_sv_seed" "$_sv_code" "$_sv_otp" "$_sv_out" "$_sv_meta" "$_sv_name"
    else
        "$_sv_helper" cli-fetch "$_sv_seed" "$_sv_code" "$_sv_otp" "$_sv_out" "$_sv_meta"
    fi
    _sv_rc=$?
    if [ "$_sv_rc" = 0 ]; then
        # Switch to Mihomo/meta and clear plaintext URLs so auto-update cannot overwrite Vault config
        if command -v setconfig >/dev/null 2>&1; then
            setconfig crashcore meta
            setconfig Url
            setconfig Https
        fi
        crashcore=meta
        Url=''
        Https=''
    fi
    return "$_sv_rc"
}

subvault_quota() {
    _sv_helper=$(subvault_bin) || {
        printf '未找到 subvault-helper\n' >&2
        return 1
    }
    _sv_meta=$(subvault_meta_path)
    [ -s "$_sv_meta" ] || {
        printf '尚未导入 SubVault 加密订阅\n' >&2
        return 1
    }
    _sv_port=$(subvault_proxy_port)
    "$_sv_helper" cli-quota "$_sv_meta" "$_sv_port" "$_sv_meta"
}

subvault_delta() {
    _sv_otp="$1"
    _sv_helper=$(subvault_bin) || {
        printf '未找到 subvault-helper\n' >&2
        return 1
    }
    _sv_seed=$(subvault_seed_path)
    _sv_meta=$(subvault_meta_path)
    _sv_yaml="$CRASHDIR/yamls/config.yaml"
    [ -s "$_sv_seed" ] && [ -s "$_sv_meta" ] && is_vault_config "$_sv_yaml" || {
        printf '本地不存在有效的 SubVault 加密订阅\n' >&2
        return 1
    }
    _sv_port=$(subvault_proxy_port)
    "$_sv_helper" cli-delta "$_sv_seed" "$_sv_meta" "$_sv_yaml" "$_sv_otp" "$_sv_port" "$_sv_meta"
}

subvault_render() {
    _sv_base="$1"
    _sv_out="$2"
    _sv_helper=$(subvault_bin) || return 1
    subvault_ensure_seed || return 1
    _sv_seed=$(subvault_seed_path)
    _sv_hint=$(tr -d '\r\n' <"$_sv_seed" 2>/dev/null)
    [ -n "$_sv_hint" ] || return 1

    _sv_overlay=''
    [ -s "$TMPDIR/set.yaml" ] && _sv_overlay="$TMPDIR/set.yaml"
    _sv_hosts=''
    [ -s "$TMPDIR/hosts.yaml" ] && _sv_hosts="$TMPDIR/hosts.yaml"
    _sv_user=''
    [ -s "$CRASHDIR/yamls/user.yaml" ] && _sv_user="$CRASHDIR/yamls/user.yaml"
    _sv_others=''
    [ -s "$CRASHDIR/yamls/others.yaml" ] && _sv_others="$CRASHDIR/yamls/others.yaml"
    _sv_rules=''
    [ -s "$CRASHDIR/yamls/rules.yaml" ] && _sv_rules="$CRASHDIR/yamls/rules.yaml"
    _sv_ca=$(subvault_ca_bundle 2>/dev/null || true)

    [ "$ipv6_dns" != "OFF" ] && _sv_v6='true' || _sv_v6='false'
    [ "$skip_cert" = "ON" ] && _sv_sc='true' || _sv_sc='false'
    _sv_dport="${dns_port:-1053}"
    _sv_f4="${fakeip4:-198.18.0.0/15}"
    _sv_f6="${fakeip6:-2001:2::/64}"

    _sv_res=$(printf '{"hint":"%s","base_path":"%s","overlay_path":"%s","hosts_path":"%s","user_path":"%s","others_path":"%s","rules_path":"%s","ca_bundle_path":"%s","dns_port":%s,"dns_ipv6":%s,"fakeip4":"%s","fakeip6":"%s","skip_cert":%s,"out_path":"%s"}' \
        "$(subvault_json_esc "$_sv_hint")" \
        "$(subvault_json_esc "$_sv_base")" \
        "$(subvault_json_esc "$_sv_overlay")" \
        "$(subvault_json_esc "$_sv_hosts")" \
        "$(subvault_json_esc "$_sv_user")" \
        "$(subvault_json_esc "$_sv_others")" \
        "$(subvault_json_esc "$_sv_rules")" \
        "$(subvault_json_esc "$_sv_ca")" \
        "$_sv_dport" \
        "$_sv_v6" \
        "$(subvault_json_esc "$_sv_f4")" \
        "$(subvault_json_esc "$_sv_f6")" \
        "$_sv_sc" \
        "$(subvault_json_esc "$_sv_out")" | "$_sv_helper" cli-render -)
    _sv_rc=$?
    unset _sv_hint
    if [ "$_sv_rc" != 0 ]; then
        [ -n "$_sv_res" ] && printf '%s\n' "$_sv_res" >&2
        return 1
    fi
    return 0
}
