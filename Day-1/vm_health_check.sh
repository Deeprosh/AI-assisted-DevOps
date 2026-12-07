#!/bin/bash
#
# VM Health Check Script (target: Ubuntu VMs)
# Checks CPU, memory, and disk usage. A resource is HEALTHY when its
# usage is below the threshold (default 60%), otherwise NOT HEALTHY.
#
# Usage: ./vm_health_check.sh [explain]
#   explain : additionally print the reason behind each resource's status

THRESHOLD=60

GREEN='\033[0;32m'
RED='\033[0;31m'
BOLD='\033[1m'
NC='\033[0m'

status=""
overall=0

# Handle the optional "explain" argument
EXPLAIN=0
for arg in "$@"; do
    case "$arg" in
        explain)
            EXPLAIN=1
            ;;
        -h|--help)
            echo "Usage: $0 [explain]"
            echo "  explain : also print why each resource is healthy or not"
            exit 0
            ;;
        *)
            echo "Unknown argument: $arg"
            echo "Usage: $0 [explain]"
            exit 2
            ;;
    esac
done

report() {
    local name="$1"
    local value="$2"
    local explain_text="$3"
    if (( value < THRESHOLD )); then
        status="${GREEN}HEALTHY${NC}"
    else
        status="${RED}NOT HEALTHY${NC}"
        overall=1
    fi
    printf "%-12s : %5s%%  [%b]\n" "$name" "$value" "$status"
    if (( EXPLAIN == 1 )); then
        printf "%-12s   reason: %s\n" "" "$explain_text"
    fi
}

cpu_usage() {
    local s_idle s_total e_idle e_total
    read -r _ s_idle s_total <<EOF
$(awk '/^cpu /{idle=$5; total=0; for(i=2;i<=NF;i++) total+=$i; print $1, idle, total}' /proc/stat)
EOF
    sleep 1
    read -r _ e_idle e_total <<EOF
$(awk '/^cpu /{idle=$5; total=0; for(i=2;i<=NF;i++) total+=$i; print $1, idle, total}' /proc/stat)
EOF
    local d_idle=$((e_idle - s_idle))
    local d_total=$((e_total - s_total))
    if (( d_total <= 0 )); then
        echo 0
    else
        echo $(( (100 * (d_total - d_idle)) / d_total ))
    fi
}

mem_usage() {
    awk '
    /MemTotal/ {total=$2}
    /MemAvailable/ {avail=$2}
    END {
        if (total > 0)
            printf "%d", (100 * (total - avail)) / total
        else
            print 0
    }' /proc/meminfo
}

disk_usage() {
    # Usage percentage of the root filesystem
    df -P / | awk 'NR==2 {gsub("%",""); print $5}'
}

# Read memory numbers again for the explain text
mem_total_mb=$(awk '/MemTotal/ {printf "%d", $2/1024}' /proc/meminfo)
mem_avail_mb=$(awk '/MemAvailable/ {printf "%d", $2/1024}' /proc/meminfo)
disk_total_gb=$(df -P / | awk 'NR==2 {printf "%.1f", $2*1024/1024/1024/1024}')
disk_free_gb=$(df -P / | awk 'NR==2 {printf "%.1f", $4*1024/1024/1024/1024}')
nproc=$(nproc 2>/dev/null || echo "?")

echo "======================================"
echo "        VM HEALTH CHECK REPORT        "
echo "======================================"
echo "Threshold: usage below ${THRESHOLD}% = healthy"
echo "--------------------------------------"

cpu=$(cpu_usage)
mem=$(mem_usage)
disk=$(disk_usage)

report "CPU" "$cpu" \
    "CPU is ${cpu}% used over a 1-second sample across ${nproc} core(s). A healthy VM keeps sustained CPU use below ${THRESHOLD}%; higher means processes are competing for processor time."

report "Memory" "$mem" \
    "Memory is ${mem}% used (${mem_avail_mb} MB of ${mem_total_mb} MB still available). Below ${THRESHOLD}% use, the VM has room to work without swapping; above it, the system is close to memory pressure."

report "Disk (/)" "$disk" \
    "The root filesystem is ${disk}% used (${disk_free_gb} GB free of ${disk_total_gb} GB). Below ${THRESHOLD}% there is plenty of space for logs and updates; above it, the VM risks running out of disk."

echo "--------------------------------------"
if (( overall == 0 )); then
    echo -e "OVERALL STATUS : ${GREEN}${BOLD}HEALTHY${NC}"
    if (( EXPLAIN == 1 )); then
        echo "All monitored resources (CPU, memory, disk) are used less than ${THRESHOLD}%, so the VM is considered healthy."
    fi
else
    echo -e "OVERALL STATUS : ${RED}${BOLD}NOT HEALTHY${NC}"
    if (( EXPLAIN == 1 )); then
        echo "One or more resources (CPU, memory, disk) are used at or above ${THRESHOLD}%, so the VM is considered not healthy. See the reasons above for which resource crossed the threshold."
    fi
fi
echo "======================================"

exit $overall
