#!/bin/bash
#alias sc2
. func.sshbase

_usage "[host] (srcdir) (dstdir)" $(db-list ssh)
id=$1
srcdir=$2
dstdir=${3:-.}
SSHB_TOOL=scp

sshb_cmd(){
    SSHB_CMD=(scp -r)
    SSHB_CMD+=(${SSHB_CIPHER:+-c $SSHB_CIPHER})
    # scp 9.0 以降は既定が SFTP。古いサーバで失敗するときは SSHB_SCP_LEGACY=1 で -O
    [ "$SSHB_SCP_LEGACY" ] && sshb_ver_ge 9.0 && SSHB_CMD+=(-O)
    SSHB_CMD+=("${SSHB_COMMON[@]}" "$1:$srcdir" "$dstdir")
}

sshb_main
