
. "$CRASHDIR"/libs/subvault.sh

clash_check() { #clash启动前检查
    # SubVault 零明文加密配置：跳过明文 grep，强制使用支持 CLASH_AGE_SECRET_KEY 的 Mihomo 内核
    if is_vault_config "$core_config"; then
        [ "$crashcore" != "meta" ] && core_exchange meta 'SubVault加密配置'
        check_core
        if ! subvault_core_supports_age "$TMPDIR/CrashCore"; then
            logger "当前 Mihomo 内核不支持 CLASH_AGE_SECRET_KEY，请升级至官方最新版 Mihomo！" 31
            exit 1
        fi
        if ! subvault_bin >/dev/null 2>&1; then
            logger "未找到 subvault-helper，请将其放置于 $CRASHDIR/tools/subvault-helper！" 31
            exit 1
        fi
        return 0
    fi
    #检测vless/hysteria协议
    [ "$crashcore" != "meta" ] && [ -n "$(cat $core_config | grep -oE 'type: vless|type: hysteria')" ] && core_exchange meta 'vless/hy协议'
    #检测是否存在高级版规则或者tun模式
    if [ "$crashcore" = "clash" ]; then
        [ -n "$(cat $core_config | grep -aiE '^script:|proxy-providers|rule-providers|rule-set')" ] ||
            [ "$redir_mod" = "Mix" ] ||
            [ "$redir_mod" = "Tun" ] && core_exchange meta '当前内核不支持的配置'
    fi
    [ "$crashcore" = "clash" ] && [ "$firewall_area" = 2 -o "$firewall_area" = 3 ] && [ -z "$(grep '0:7890' /etc/passwd)" ] &&
        core_exchange meta '当前内核不支持非root用户启用本机代理'
    check_core
    #预下载GeoIP数据库
    grep -qEi 'GEOIP,CN' "$CRASHDIR"/yamls/config.yaml && ! grep -Eq '^[[:space:]]*geodata-mode:' "$CRASHDIR"/yamls/*.yaml && check_geo Country.mmdb cn_mini.mmdb
    #预下载GeoSite数据库
    grep -qEi 'GEOSITE,' "$CRASHDIR"/yamls/config.yaml && ! grep -Eq '^[[:space:]]*geosite:' "$CRASHDIR"/yamls/*.yaml && check_geo GeoSite.dat geosite.dat
    #预下载cn.mrs数据库
    [ "$dns_mod" = "mix" ] || [ "$dns_mod" = "route" ] && ! grep -Eq '^[[:space:]]*cn:' "$CRASHDIR"/yamls/*.yaml && check_geo ruleset/cn.mrs mrs_geosite_cn.mrs
    return 0
}
