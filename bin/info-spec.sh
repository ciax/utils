#!/bin/bash
#Show Machine Spec
#Required Packages: lshw
#alias spec
br(){
    echo
    echo "<$1>"
    printf "~%.0s" {1..80}; echo
}
br CPU
lscpu
br MEM
free -h
br HDD
lsblk
br GPU
lspci -nn|grep -E "VGA|3D|Display"
br OS
cat /etc/os-release
br TOTAL
sudo lshw -short
