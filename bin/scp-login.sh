#!/bin/bash
#alias sc
. func.sshbase

_usage "[host] (srcdir) (dstdir)" $(db-list ssh)
id=$1
srcdir=$2
dstdir=${3:-.}
SSHB_TOOL=scp

_sshb_cmd(){
    SSHB_CMD=(scp -r)
    SSHB_CMD+=(${SSHB_CIPHER:+-c $SSHB_CIPHER})
    # scp 9.0 以降は既定が SFTP。古いサーバで失敗するときは SSHB_SCP_LEGACY=1 で -O
    [ "$SSHB_SCP_LEGACY" ] && _sshb_ver_ge 9.0 && SSHB_CMD+=(-O)
    SSHB_CMD+=("${SSHB_COMMON[@]}" "$1:$srcdir" "$dstdir")
}

_sshb_main
