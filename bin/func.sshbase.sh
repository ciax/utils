#!/bin/bash
# func.sshbase - ssh/scp 共通ログイン基盤
# Required: expect, func.getpar, db-trace, info-host, (crypt-init crypt-de)
# ラッパー側で定義するもの:
#   _sshb_cmd <dest>  ... 配列 SSHB_CMD に実行コマンドを組み立てる
#   SSHB_TOOL        ... ssh | scp
. func.getpar

# ---------- バージョン吸収 ----------
_sshb_version(){                       # "9.6" のように major.minor を返す
    local v
    v=$(ssh -V 2>&1) || return 1
    [[ $v =~ OpenSSH_([0-9]+)\.([0-9]+) ]] || return 1
    echo "${BASH_REMATCH[1]}.${BASH_REMATCH[2]}"
}
_sshb_ver_ge(){                        # 現在の ssh が $1 (例 7.6) 以上なら真
    local a=(${1//./ }) b=(${SSHB_VER//./ })
    (( b[0] > a[0] || (b[0] == a[0] && b[1] >= a[1]) ))
}

# 共通オプション(ssh/scp 両方で有効なものだけ)を配列 SSHB_COMMON に作る
_sshb_common_opts(){
    local o hk
    SSHB_COMMON=()
    for o in ${options//,/ }; do SSHB_COMMON+=(-o "$o"); done

    # accept-new は 7.6 以降。古ければ従来どおり no
    if _sshb_ver_ge 7.6; then hk=${SSHB_STRICT:-accept-new}; else hk=no; fi
    SSHB_COMMON+=(-o "StrictHostKeyChecking=$hk")

    # ポートは -o Port= で ssh/scp 共通(-p / -P の違いを回避)
    [ "$port" ] && SSHB_COMMON+=(-o "Port=$port")

    # 古いサーバ向け(ssh-rsa)。SSHB_LEGACY=1 で有効化
    if [ "$SSHB_LEGACY" ]; then
        SSHB_COMMON+=(-o "HostKeyAlgorithms=+ssh-rsa")
        if _sshb_ver_ge 8.5; then      # 8.5 で PubkeyAcceptedKeyTypes から改名
            SSHB_COMMON+=(-o "PubkeyAcceptedAlgorithms=+ssh-rsa")
        else
            SSHB_COMMON+=(-o "PubkeyAcceptedKeyTypes=+ssh-rsa")
        fi
    fi
    _sshb_mux_opts
}

# ---------- 宛先の解決 ----------
_sshb_in_config(){                     # ssh_config(Include含む)で別名解決されるHostか
    local hn
    hn=$(ssh -G "$1" 2>/dev/null | awk '$1=="hostname"{print $2; exit}')
    [ -n "$hn" ] && [ "$hn" != "$1" ]
}

_sshb_decrypt_pw(){
    [[ "$password" == jA0E* ]] || return 0
    crypt-init
    password=$(echo "$password" | crypt-de)
    local mid=${password:1:-1}
    local ast=${mid//?/*}
    _warn "Using Password (${password/$mid/$ast})"
}

_sshb_resolve_db(){                    # 成功すると SSHB_DEST と password が決まる
    eval "$(db-trace $id ssh)"
    eval "$(db-trace $id host)"
    if [ "$resolv" = 'ddns' ]; then
        eval "$(db-trace $id ddns)"
        host="${ip:-$fdqn}"
    fi
    [ "$host" ] || return 1
    eval "$(db-trace $auth auth)"     # ここで user/password 等が上書きされる
    local addr
    addr=$(info-host "$host")
    SSHB_DEST="${user:+$user@}$addr"
    _warn "Found in DB [$SSHB_DEST]"
}

_sshb_trust_dest(){                    # authorized_keys のコメントから user@host を探す
    SSHB_DEST=$(cut -d' ' -f3 ~/.ssh/authorized_keys | tr , $'\n' | grep "@$id$" | head -1)
    [ "$SSHB_DEST" ] && _warn "Found in Authorizedkeys [$SSHB_DEST]"
}

# ---------- 実行 ----------
_sshb_run(){
    [ "$SSHB_DEBUG" ] && printf '+ %q ' "${SSHB_CMD[@]}" >&2 && echo >&2
    "${SSHB_CMD[@]}"
}

_sshb_pubkey_ok(){                     # 非対話で通るか確認。通らなければ理由を判定
    local out rc
    out=$(ssh "${SSHB_COMMON[@]}" -o BatchMode=yes \
              -o ConnectTimeout=${SSHB_TMO:-8} "$SSHB_DEST" : 2>&1)
    rc=$?
    [ $rc -eq 0 ] && return 0
    # 認証失敗以外(接続不可など)はパスワードを試しても無駄なので終了
    [[ $out == *"Permission denied"* ]] || { echo "$out" >&2; exit 1; }
    return 1
}

_sshb_expect(){
    _temp expfile
    chmod 600 "$expfile"
    cat > "$expfile" <<'EOF'
set timeout 20
set tries 0
set mode $env(SSHB_TOOL)
spawn -noecho {*}$argv

if {$mode eq "ssh"} {
    # 端末サイズの変更に追従
    trap { set r [stty rows]; set c [stty columns]
           stty rows $r columns $c < $spawn_out(slave,name) } WINCH
}

expect {
    -re {\(yes/no[^)]*\)\?}  { send "yes\r"; exp_continue }
    -re {[Pp]assword[^:]*: ?$} {
        if {[incr tries] > 1} { send_user "\nauth failed\n"; exit 1 }
        send -- "$env(SSHB_PW)\r"
        # scp は eof まで待つ。ssh はここで抜けて interact へ
        if {$mode eq "scp"} { exp_continue }
    }
    timeout { send_user "\ntimeout\n"; exit 1 }
    eof     { }
}

if {$mode eq "ssh"} {
    if {[info exists env(SSHB_RCMD)] && $env(SSHB_RCMD) ne ""} {
        expect -re {[$#>%] ?$}
        send -- "$env(SSHB_RCMD)\r"
    }
    interact
}
set result [wait]
exit [lindex $result 3]
EOF
    SSHB_PW="$password" SSHB_TOOL="$SSHB_TOOL" SSHB_RCMD="$rcmd" \
        expect -f "$expfile" -- "${SSHB_CMD[@]}"
}
_sshb_mux_opts(){
    [ "$SSHB_MUX" ] || return 0
    SSHB_SOCK=${SSHB_SOCK:-/tmp/sshb-$$.sock}
    SSHB_COMMON+=(-o ControlMaster=auto -o "ControlPath=$SSHB_SOCK"
                  -o "ControlPersist=${SSHB_MUXTIME:-300}")
}
# ---------- メイン ----------
_sshb_main(){
    SSHB_VER=$(_sshb_version) || SSHB_VER=0.0

    # 1) ssh_config にあればそれを使う(オプションは config 任せ)
    if _sshb_in_config "$id"; then
        _warn "Found in sshconfig"
        SSHB_COMMON=()
	_sshb_mux_opts
	SSHB_DEST=$id
        _sshb_cmd "$id"
        _sshb_run; return $?
    fi

    # 2) DB を引く
    if _sshb_resolve_db; then
        _sshb_common_opts
        _sshb_cmd "$SSHB_DEST"
        _warn "Try pubkey_auth"
        _sshb_pubkey_ok && { _sshb_run; return $?; }

        _sshb_decrypt_pw
        if [ "$password" ]; then
            _warn "Try password_auth"
            _sshb_expect; return $?
        fi
        _warn "No password in DB. Interactive."
        _sshb_run; return $?
    fi

    # 3) authorized_keys のコメントから
    if _sshb_trust_dest; then
        SSHB_COMMON=()
	_sshb_mux_opts
        _sshb_cmd "$SSHB_DEST"
        _sshb_run; return $?
    fi

    _warn "Not found: $id"
    return 1
}
_chkfunc $*
