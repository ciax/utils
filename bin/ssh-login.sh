#!/bin/bash
#alias sl
. func.sshbase

_usage "[host] (command...)" $(db-list ssh)
id=$1; shift
REMOTE=("$@")
SSHB_TOOL=ssh

_sshb_cmd(){
    SSHB_CMD=(ssh)
    [ -t 0 ] && SSHB_CMD+=(-t)
    SSHB_CMD+=("${SSHB_COMMON[@]}" "$1" "${REMOTE[@]}")
}

_sshb_main
