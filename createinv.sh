#!/bin/bash

err="[31m"
grn="[32m"
wrn="[33m"
inf="[1m[30m"
zer="[0m"

fail () {
  local msg=($@)
  echo -e "\n${err}${msg[@]}${zer}"
  exit
}

usage () {
  echo "Create the ansible inventory for a cluster from the rack spreadsheet export."
  echo
  echo "   $0 -c <cluster> -r <rack> -m <802.3ad|active-backup>"
  echo "   $0 -h | --help"
  echo
  echo "Options:"
  echo "  -c, --cluster                  cluster name"
  echo "  -r, --rack                     rack name"
  echo "  -m, --mode                     bond mode"
  echo "  -h, --help                     this help"
  echo
  echo "Example: $0 -c wh-ocp-hub -r rack2 -m active-backup"

  if [[ $# -gt 0 ]]
  then
    fail "$@"
  fi

  exit
}

if [[ $# -eq 0 ]]
then
  usage
fi

ARGS=("$@")
OPTIONS=$(getopt -q -o 'c:r:m:h' -l 'cluster:,rack:,mode:,help' -n "$0" -- "${ARGS[@]}")
if [[ $? -ne 0 ]]
then
  OPTERROR=$(getopt -Q -o 'c:r:m:h' -l 'cluster:,rack:,mode:,help' -n "$0" -- "${ARGS[@]}" 2>&1)
  usage $OPTERROR
fi

# set the positional parameters
eval set -- "$OPTIONS"
unset OPTIONS

overwrite=0

while :; do
  case "$1" in
    '-c'|'--cluster')
       cluster=$2
       shift 2
       continue
    ;;
    '-r'|'--rack')
       rack=$2
       shift 2
       continue
    ;;
    '-m'|'--mode')
       mode=$2
       shift 2
       continue
    ;;
    '-h'|'--help')
       usage
       exit
    ;;
    '-o'|'--overwrite')
       case "$2" in
         '')
           overwrite=1
         ;;
         'true'|'TRUE')
           overwrite=1
         ;;
         'false'|'FALSE')
           overwrite=0
         ;;
       esac
       shift 2
       continue
    ;;
    '--')
      shift
      break
    ;;
    *)
      usage
      exit 1
    ;;
  esac
done

if [[ ! -v cluster ]] ; then usage "Options error: cluster argument is required" ; fi
if [[ ! -v rack ]] ; then usage "Options error: rack argument is required" ; fi
if [[ ! -v mode ]] ; then usage "Options error: mode argument is required" ; fi

# check if the rack def exists
hostsfile=hosts_${rack}.txt
if [[ ! -f $hostsfile ]]
then
  fail "Cannot find file $hostsfile"
fi

# check if the cluster is defined
c=`grep -c -e "api\.${cluster}\." "$hostsfile"`
if [[ $c -eq 0 ]]
then
  fail "Cluster $cluster not found."
fi

printnode() {
  r=$1
  shift
  n="$@"

  role=`echo "$n" | awk '{print $14}'`
  if [[ $role == $r ]]
  then
    hostname=`echo "$n" | awk '{print $1}'`
    short=${hostname%%.*}
    ip=`echo "$n" | awk '{print $2}'`
    netmask=`echo "$n" | awk '{print $12}'`
    gateway=`echo "$n" | awk '{print $13}'`
    mac1=`echo "$n" | awk '{print $5}'`
    mac2=`echo "$n" | awk '{print $6}'`
    ilo=`echo "$n" | awk '{print $4}'`
    api=`echo "$n" | awk '{print $9}'`
    ingress=`echo "$n" | awk '{print $11}'`
    vendor=`echo "$n" | awk '{print $17}'`
    if1=`echo "$n" | awk '{print $18}'`
    if2=`echo "$n" | awk '{print $19}'`
    if3=`echo "$n" | awk '{print $20}'`
    if4=`echo "$n" | awk '{print $21}'`
    
    printf "            %s:\n" $hostname
    printf "              role: %s\n" $role
    printf "              vendor: %s\n" $vendor
    printf "              bmc_ip_addr: %s\n" $ilo
    printf "              boot_mac_addr: %s\n" $mac1
    printf "              net_interfaces:\n"
    printf "                bond:\n"
    printf "                  name: bond0\n"
    printf "                  type: bond\n"
    printf "                  mode: %s\n" $mode
    printf "                  state: up\n"
    printf "                  ipv4: %s\n" $ip
    printf "                  prefix: %s\n" $netmask
    printf "                  gateway: %s\n" $gateway
    printf "                if1:\n"
    printf "                  name: %s\n" $if1
    printf "                  type: ethernet\n"
    printf "                  state: down\n"
    printf "                  mac: %s\n" $mac1
    printf "                if2:\n"
    printf "                  name: %s\n" $if2
    printf "                  type: ethernet\n"
    printf "                  state: down\n"
    printf "                  mac: %s\n" $mac2
    printf "                if3:\n"
    printf "                  name: %s\n" $if3
    printf "                  type: ethernet\n"
    printf "                  dhcp: false\n"
    printf "                  enabled: false\n"
    printf "                  state: up\n"
    printf "                if4:\n"
    printf "                  name: %s\n" $if4
    printf "                  type: ethernet\n"
    printf "                  dhcp: false\n"
    printf "                  enabled: false\n"
    printf "                  state: up\n"
  fi
}

cat << EOF
all:
  children:
    provisioners:
      hosts:
        provisioner:
          ansible_connection: local
          ansible_python_interpreter: /usr/bin/python3
          ansible_user: ansible
    openshift_nodes:
      vars:
        ansible_ssh_common_args: '-o StrictHostKeyChecking=no'
        ansible_ssh_user: core
        bmc_type: ilo
        bmc_username: "{{ secret_bmc_username }}"
        bmc_password: "{{ secret_bmc_password }}"
      children:
        masters:
          hosts:
EOF

# masters
mcount=0
grep -e "api\.${cluster}\." "$hostsfile" | while read l
do
  printnode "master" "$l"
  mcount=$(($mcount+1))
done

echo "        workers:"
echo "          hosts:"

# workers
wcount=0
grep -e "api\.${cluster}\." "$hostsfile" | while read l
do
  printnode "worker" "$l"
  wcount=$(($wcount+1))
done
