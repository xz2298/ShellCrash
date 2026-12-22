#!/bin/sh
# SubVault encrypted subscription management menu for ShellCrash.

[ -n "$__IS_MODULE_SUBVAULT_MENU_LOADED" ] && return
__IS_MODULE_SUBVAULT_MENU_LOADED=1

. "$CRASHDIR"/libs/subvault.sh

_sv_fmt_bytes() {
    awk -v b="${1:-0}" 'BEGIN {
        if (b >= 1073741824) printf "%.2f GB", b/1073741824;
        else if (b >= 1048576) printf "%.2f MB", b/1048576;
        else if (b >= 1024) printf "%.1f KB", b/1024;
        else printf "%d B", b;
    }'
}

_sv_fmt_userinfo() {
    _sv_ui="$1"
    [ -z "$_sv_ui" ] && {
        printf '无'
        return
    }
    _sv_up=$(printf '%s' "$_sv_ui" | sed -n 's/.*upload=\([0-9]*\).*/\1/p')
    _sv_dl=$(printf '%s' "$_sv_ui" | sed -n 's/.*download=\([0-9]*\).*/\1/p')
    _sv_tot=$(printf '%s' "$_sv_ui" | sed -n 's/.*total=\([0-9]*\).*/\1/p')
    _sv_exp=$(printf '%s' "$_sv_ui" | sed -n 's/.*expire=\([0-9]*\).*/\1/p')
    _sv_used=$(awk -v u="${_sv_up:-0}" -v d="${_sv_dl:-0}" 'BEGIN{printf "%.0f", u+d}')
    _sv_u_s=$(_sv_fmt_bytes "$_sv_used")
    _sv_t_s=$(_sv_fmt_bytes "${_sv_tot:-0}")
    if [ -n "$_sv_exp" ] && [ "$_sv_exp" -gt 0 ] 2>/dev/null; then
        _sv_e_s=$(date -d "@$_sv_exp" '+%Y-%m-%d' 2>/dev/null || printf '%s' "$_sv_exp")
        printf '%s / %s (到期: %s)' "$_sv_u_s" "$_sv_t_s" "$_sv_e_s"
    else
        printf '%s / %s' "$_sv_u_s" "$_sv_t_s"
    fi
}

subvault_menu() {
    while true; do
        subvault_load_meta
        _sv_helper_path=$(subvault_bin 2>/dev/null || true)
        if [ -n "$_sv_helper_path" ]; then
            _sv_helper_state="\033[32m已就绪\033[0m ($_sv_helper_path)"
        else
            _sv_helper_state="\033[31m未安装\033[0m (请放到 $CRASHDIR/tools/subvault-helper)"
        fi
        if is_vault_config "$CRASHDIR/yamls/config.yaml"; then
            _sv_cfg_state="\033[32mAge 零明文加密\033[0m"
        elif [ -s "$CRASHDIR/yamls/config.yaml" ]; then
            _sv_cfg_state="\033[33m普通明文配置\033[0m"
        else
            _sv_cfg_state="\033[31m未导入\033[0m"
        fi
        _sv_quota_str=$(_sv_fmt_userinfo "$VAULT_USERINFO")

        comp_box "\033[30;47mSubVault 加密订阅管理（零明文落盘）\033[0m"
        content_line "Helper 组件：$_sv_helper_state"
        content_line "本地配置状态：$_sv_cfg_state"
        [ -n "$VAULT_NAME" ] && content_line "订阅名称：\033[36m$VAULT_NAME\033[0m  状态：\033[32m${VAULT_STATUS:-active}\033[0m"
        [ -n "$VAULT_USERINFO" ] && content_line "流量配额：\033[33m$_sv_quota_str\033[0m"
        [ -n "$VAULT_HASH" ] && content_line "配置摘要：$VAULT_HASH"
        separator_line "-"
        btm_box \
            "1) \033[32m核对码导入加密订阅\033[0m（6 位核对码 + 6 位 2FA）" \
            "2) \033[36m刷新流量与到期配额\033[0m（免 2FA）" \
            "3) \033[33m增量同步节点更新\033[0m（需要 6 位 2FA）" \
            "4) \033[36m校验加密配置与内核兼容性\033[0m（零明文测试）" \
            "" \
            "0) $COMMON_BACK"
        read -r -p "$COMMON_INPUT> " _sv_num
        case "$_sv_num" in
        "" | 0)
            break
            ;;
        1)
            comp_box "\033[36m核对码导入 SubVault 加密订阅\033[0m" \
                "密文将使用本机独立随机种子以 Age v1 加密落盘，绝不写入明文。"
            read -r -p "请输入 6 位核对码（输入 0 返回）> " _sv_code
            [ -z "$_sv_code" ] || [ "$_sv_code" = "0" ] && continue
            read -r -p "请输入 6 位 2FA 动态验证码> " _sv_otp
            [ -z "$_sv_otp" ] && {
                msg_alert "\033[31m2FA 验证码不能为空！\033[0m"
                continue
            }
            read -r -p "自定义订阅名称（直接回车使用默认）> " _sv_cname
            echo "正在通过 ECH/DoH 安全拉取加密订阅..."
            if _sv_out=$(subvault_fetch "$_sv_code" "$_sv_otp" "$_sv_cname" 2>&1); then
                msg_alert "\033[32m加密订阅导入成功！\033[0m\n$_sv_out"
                comp_box "是否立即启动/重启服务以应用加密配置？"
                btm_box "1) 是" "0) 否"
                read -r -p "$COMMON_INPUT> " _sv_res
                [ "$_sv_res" = "1" ] && start_core
            else
                msg_alert "\033[31m导入失败：\033[0m\n$_sv_out"
            fi
            ;;
        2)
            echo "正在同步流量与到期信息..."
            if _sv_out=$(subvault_quota 2>&1); then
                msg_alert "\033[32m配额刷新成功！\033[0m\n$_sv_out"
            else
                msg_alert "\033[31m配额刷新失败：\033[0m\n$_sv_out"
            fi
            ;;
        3)
            read -r -p "请输入 6 位 2FA 动态验证码（输入 0 返回）> " _sv_otp
            [ -z "$_sv_otp" ] || [ "$_sv_otp" = "0" ] && continue
            echo "正在进行增量节点同步..."
            if _sv_out=$(subvault_delta "$_sv_otp" 2>&1); then
                msg_alert "\033[32m增量同步完成！\033[0m\n$_sv_out"
                if printf '%s' "$_sv_out" | grep -q 'changed=1'; then
                    comp_box "检测到节点变更，是否立即重启服务生效？"
                    btm_box "1) 是" "0) 否"
                    read -r -p "$COMMON_INPUT> " _sv_res
                    [ "$_sv_res" = "1" ] && start_core
                fi
            else
                msg_alert "\033[31m增量同步失败：\033[0m\n$_sv_out"
            fi
            ;;
        4)
            if ! is_vault_config "$CRASHDIR/yamls/config.yaml"; then
                msg_alert "\033[33m当前配置不是 SubVault Age 加密文件。\033[0m"
                continue
            fi
            echo "正在执行零明文渲染与 Mihomo -t 校验..."
            if "$CRASHDIR"/starts/bfstart.sh &&
                "$CRASHDIR"/starts/vault_exec.sh "$TMPDIR"/CrashCore -t -d "$BINDIR" -f "$TMPDIR"/config.yaml; then
                msg_alert "\033[32m零明文加密配置与 Mihomo 内核校验通过！\033[0m"
            else
                msg_alert "\033[31m校验失败！请检查内核是否支持 CLASH_AGE_SECRET_KEY 以及日志输出。\033[0m"
            fi
            ;;
        *)
            error_input
            ;;
        esac
    done
}
