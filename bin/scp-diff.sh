#!/bin/bash
#alias sd
# 使い方: sd [host] [リモートdir] (ローカルdir)
#   SSHB_DRY=1 で転送対象の表示のみ
. func.sshbase

_usage "[host] [remote-dir] (local-dir)" $(db-list ssh)
id=$1
srcdir=${2%/}
dstdir=${3:-.}
SSHB_TOOL=mux          # expect を「eofまで待つ」モードで動かす
SSHB_MUX=1

# 認証だけ済ませてマスター接続を張るコマンド
_sshb_cmd(){ SSHB_CMD=(ssh "${SSHB_COMMON[@]}" "$1" :); }

_sshb_main || exit $?
trap 'ssh "${SSHB_COMMON[@]}" -O exit "$SSHB_DEST" 2>/dev/null' EXIT

copied=0; skipped=0; failed=0

while read -r size mtime path; do
    rel=${path#"$srcdir"/}
    loc="$dstdir/$rel"

    if [ -f "$loc" ] && [ "$(stat -c %s "$loc")" = "$size" ] \
                     && [ "$(stat -c %Y "$loc")" = "$mtime" ]; then
        ((skipped++)); continue
    fi
    if [ "$SSHB_DRY" ]; then echo "copy: $rel ($size)"; ((copied++)); continue; fi

    # 旧クライアント(9.0未満)は遠隔パスをシェル解釈するので空白をエスケープ
    rp=$path
    _sshb_ver_ge 9.0 || rp=${path// /\\ }

    mkdir -p "$(dirname "$loc")"
    _warn "copy: $rel"
    if scp -p ${SSHB_CIPHER:+-c $SSHB_CIPHER} "${SSHB_COMMON[@]}" \
           "$SSHB_DEST:$rp" "$loc.part" </dev/null; then
        mv -f "$loc.part" "$loc"; ((copied++))
    else
        rm -f "$loc.part"; ((failed++))
    fi
done < <(ssh "${SSHB_COMMON[@]}" "$SSHB_DEST" \
         "find '$srcdir' -type f -exec stat -c '%s %Y %n' {} +")

_warn "done: copied=$copied skipped=$skipped failed=$failed"
[ $failed -eq 0 ]
