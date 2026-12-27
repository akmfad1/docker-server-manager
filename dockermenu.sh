#!/bin/bash
# Version: 1.2.0
# Docker Server Manager - https://github.com/akmfad1/docker-server-manager

GITHUB_REPO="akmfad1/docker-server-manager"
GITHUB_RAW="https://raw.githubusercontent.com/${GITHUB_REPO}/main/dockermenu.sh"
INSTALL_PATH="/usr/local/bin/dockermenu"

CONFIG_FILE="$HOME/.config/dockermenu/config"
RCLONE_CONF="$HOME/.config/dockermenu/rclone.conf"
LOG_FILE="/var/log/dockermenu.log"
BASE_DIR="/root/docker-services"
UPDATE_CACHE_FILE="/tmp/dockermenu_update_cache"
SSH_REVERT_UNIT="dockermenu-ssh-revert"

# Extract current version from script header
CURRENT_VERSION=$(grep -m1 '^# Version:' "$0" | awk '{print $3}')

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

# Handle Ctrl+C gracefully
on_interrupt() {
    # $1 is the command that was running: at a prompt quit, in a live view (logs, stats) go back to the menu
    case "$1" in
        read*|select*) echo -e "\n${RED}برنامه با دستور کاربر متوقف شد.${NC}"; exit 130 ;;
    esac
    echo ""
}
trap 'on_interrupt "$BASH_COMMAND"' SIGINT

log_action() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - $1" >> "$LOG_FILE"
}

pause() {
    read -p "Press Enter to continue..."
}

# Run version check in background, cache result to /tmp
check_update_async() {
    (
        # Skip if cache is fresh (less than 1 hour old)
        if [[ -f "$UPDATE_CACHE_FILE" ]]; then
            local cache_age=$(( $(date +%s) - $(date -r "$UPDATE_CACHE_FILE" +%s 2>/dev/null || echo 0) ))
            [[ $cache_age -lt 3600 ]] && exit 0
        fi
        # Fetch remote version silently
        if command -v curl &>/dev/null; then
            local remote_ver
            remote_ver=$(curl -fsSL --max-time 5 "$GITHUB_RAW" 2>/dev/null | grep -m1 '^# Version:' | awk '{print $3}')
            if [[ -n "$remote_ver" ]]; then
                echo "$remote_ver" > "$UPDATE_CACHE_FILE"
            fi
        fi
    ) &>/dev/null &
    disown
}

# Read cache and compare versions. Returns: "available <remote_ver>" or "uptodate"
get_update_status() {
    [[ ! -f "$UPDATE_CACHE_FILE" ]] && echo "unknown" && return
    local remote_ver
    remote_ver=$(cat "$UPDATE_CACHE_FILE" 2>/dev/null)
    [[ -z "$remote_ver" ]] && echo "unknown" && return
    if [[ "$remote_ver" != "$CURRENT_VERSION" ]]; then
        # Simple semver-style: compare version strings
        local latest
        latest=$(printf '%s\n' "$CURRENT_VERSION" "$remote_ver" | sort -V | tail -1)
        if [[ "$latest" == "$remote_ver" && "$remote_ver" != "$CURRENT_VERSION" ]]; then
            echo "available $remote_ver"
        else
            echo "uptodate"
        fi
    else
        echo "uptodate"
    fi
}

get_system_info() {
    local os_info ip_addr firewall_status docker_status crowdsec_status
    
    # OS Information
    os_info=$(grep PRETTY_NAME /etc/os-release 2>/dev/null | cut -d'"' -f2 || echo "Unknown")
    
    # IP Address (primary IP)
    ip_addr=$(hostname -I 2>/dev/null | awk '{print $1}' || echo "N/A")
    
    # Firewall Status
    firewall_status=$(sudo ufw status 2>/dev/null | head -1 || echo "N/A")
    
    # Docker Status
    if command -v docker &>/dev/null && docker info &>/dev/null 2>&1; then
        docker_status="✓ Installed & Running"
    elif command -v docker &>/dev/null; then
        docker_status="✗ Installed (not running)"
    else
        docker_status="✗ Not installed"
    fi
    
    # CrowdSec Status
    if command -v cscli &>/dev/null; then
        crowdsec_status="✓ Installed"
    else
        crowdsec_status="✗ Not installed"
    fi
    
    echo "$os_info|$ip_addr|$firewall_status|$docker_status|$crowdsec_status"
}

load_config() {
    if [[ -f "$CONFIG_FILE" ]]; then
        # shellcheck source=/dev/null
        source "$CONFIG_FILE"
    fi
}

save_config() {
    mkdir -p "$(dirname "$CONFIG_FILE")"
    cat > "$CONFIG_FILE" <<EOF
BASE_DIR="$BASE_DIR"
EOF
    echo -e "${GREEN}Config saved: $CONFIG_FILE${NC}"
}

first_run_wizard() {
    if [[ ! -f "$CONFIG_FILE" ]]; then
        clear
        echo -e "${GREEN}=====================================${NC}"
        echo -e "${GREEN}  Docker Server Manager - First Run  ${NC}"
        echo -e "${GREEN}=====================================${NC}"
        echo ""
        echo -e "This wizard will set up your configuration."
        echo ""
        read -p "Enter your Docker projects base directory [/root/docker-services]: " input_dir
        BASE_DIR="${input_dir:-/root/docker-services}"
        if [[ ! -d "$BASE_DIR" ]]; then
            read -p "Directory '$BASE_DIR' does not exist. Create it? (Y/n): " mk
            if [[ ! "$mk" =~ ^[nN]$ ]]; then
                mkdir -p "$BASE_DIR"
                echo -e "${GREEN}Created: $BASE_DIR${NC}"
            fi
        fi
        save_config
        echo ""
        echo -e "${GREEN}Setup complete! Starting menu...${NC}"
        sleep 1
    fi
}

self_update() {
    clear
    echo -e "${YELLOW}=== Self Update ===${NC}"
    echo -e "Fetching latest version from: ${GREEN}${GITHUB_REPO}${NC}"
    echo ""
    if ! command -v curl &>/dev/null; then
        echo -e "${RED}curl is required for updates. Install with: apt install curl${NC}"
        pause; return
    fi
    local tmp_file
    tmp_file=$(mktemp)
    if curl -fsSL "$GITHUB_RAW" -o "$tmp_file"; then
        local remote_ver local_ver
        remote_ver=$(grep -m1 '^# Version:' "$tmp_file" | awk '{print $3}')
        local_ver=$(grep -m1 '^# Version:' "$INSTALL_PATH" 2>/dev/null | awk '{print $3}')
        echo -e "Installed : ${YELLOW}${local_ver:-unknown}${NC}"
        echo -e "Available : ${GREEN}${remote_ver:-unknown}${NC}"
        echo ""
        read -p "Update now? (y/N): " confirm
        if [[ "$confirm" =~ ^[yY]$ ]]; then
            chmod +x "$tmp_file"
            if sudo cp "$tmp_file" "$INSTALL_PATH"; then
                sudo chmod +x "$INSTALL_PATH"
                echo -e "${GREEN}Update successful! Please restart dockermenu.${NC}"
                log_action "self-update to version $remote_ver"
                rm -f "$tmp_file" "$UPDATE_CACHE_FILE"
                exit 0
            else
                echo -e "${RED}Update failed. Could not write to $INSTALL_PATH${NC}"
            fi
        else
            echo "Update cancelled."
        fi
    else
        echo -e "${RED}Failed to fetch update. Check your internet connection or GitHub URL.${NC}"
        echo -e "Current repo: ${YELLOW}$GITHUB_RAW${NC}"
    fi
    rm -f "$tmp_file"
    pause
}

install_docker() {
    echo -e "${YELLOW}Installing Docker...${NC}"
    sudo apt update && sudo apt upgrade -y
    if ! { curl -fsSL https://get.docker.com -o /tmp/get-docker.sh && sudo sh /tmp/get-docker.sh; }; then
        echo -e "${RED}Docker installation failed.${NC}"
        exit 1
    fi
    sudo usermod -aG docker "$USER"
    rm -f /tmp/get-docker.sh
    echo -e "${GREEN}Docker installed successfully.${NC}"
    docker --version
    echo -e "${YELLOW}Note: You may need to log out and back in for group changes to take effect.${NC}"
    echo -e "${YELLOW}Running: newgrp docker${NC}"
    newgrp docker
}

install_crowdsec() {
    echo -e "${YELLOW}Installing CrowdSec...${NC}"
    curl -s https://install.crowdsec.net | sudo sh
    if sudo apt install -y crowdsec crowdsec-firewall-bouncer-iptables; then
        echo -e "${GREEN}CrowdSec installed successfully.${NC}"
    else
        echo -e "${RED}CrowdSec installation failed.${NC}"
    fi
    pause
}

install_speedtest() {
    echo -e "${YELLOW}Installing Speedtest CLI...${NC}"
    if curl -s https://packagecloud.io/install/repositories/ookla/speedtest-cli/script.deb.sh | sudo bash && \
       sudo apt-get install -y speedtest; then
        echo -e "${GREEN}Speedtest CLI installed successfully.${NC}"
        speedtest --version
        pause
        return
    fi

    # fallback method if packagecloud script fails (e.g. network or repo issues)
    echo -e "${YELLOW}Primary installation failed, attempting manual download...${NC}"
    local arch tmp_dir
    case "$(uname -m)" in
        aarch64|arm64) arch="aarch64" ;;
        armv7l) arch="armhf" ;;
        *) arch="$(uname -m)" ;;
    esac
    tmp_dir=$(mktemp -d)
    if curl -fsSL "https://install.speedtest.net/app/cli/ookla-speedtest-1.2.0-linux-${arch}.tgz" | tar -xz -C "$tmp_dir" \
        && sudo install -m 755 "$tmp_dir/speedtest" /usr/local/bin/speedtest; then
        echo -e "${GREEN}Speedtest CLI installed via manual download.${NC}"
        speedtest --version
    else
        echo -e "${RED}Failed to install Speedtest CLI for $arch. Check the network and try again.${NC}"
    fi
    rm -rf "$tmp_dir"
    pause
} # end install_speedtest
# tests:
# speedtest                # normal run
# speedtest -s 4427        # Finland-Helsinki-DNA Oy
# speedtest -s 19035       # Germany-Berlin-Vodafone
# speedtest -s 10923       # United States-Chicago

# Create a folder under BASE_DIR/backups and print its path. Backups hold secrets, so new folders are private.
_backup_dir() {
    local dir="$BASE_DIR/backups/$1"
    (umask 077; mkdir -p "$dir") && echo "$dir"
}

# Let the user pick a file from BASE_DIR/backups/$1 and print its path. Fails when nothing was picked.
_pick_backup() {
    local dir="$BASE_DIR/backups/$1" files file COLUMNS=1
    mapfile -t files < <(find "$dir" -maxdepth 1 -name '*_backup_*.gz' -printf '%T@ %f\n' 2>/dev/null | sort -rn | cut -d' ' -f2-)
    if [[ ${#files[@]} -eq 0 ]]; then
        echo -e "${RED}No backups found in $dir${NC}" >&2
        pause; return 1
    fi
    local PS3="Select backup to restore, newest first: "
    select file in "${files[@]}" "Back"; do
        [[ -n "$file" && "$file" != "Back" ]] && echo "$dir/$file"
        return
    done
}

_confirm_restore() {
    local answer
    echo ""
    read -p "This cannot be undone. Type 'restore' to continue: " answer
    [[ "$answer" == "restore" ]] || { echo "Cancelled. Nothing was changed."; return 1; }
}

_volume_backup() {
    local vol="$1" backup_dir backup_file size
    backup_dir=$(_backup_dir volumes) || return 1
    backup_file="$backup_dir/volume_backup_${vol}_$(date +%Y%m%d_%H%M%S).tar.gz"

    echo -e "${YELLOW}Backing up volume: $vol${NC}"
    if docker run --rm -v "$vol":/volume -v "$backup_dir":/backup alpine sh -c 'umask 077; tar -czf "$1" -C /volume ./' sh "/backup/$(basename "$backup_file")"; then
        size=$(du -h "$backup_file" | awk '{print $1}')
        echo -e "${GREEN}✓ Backup saved: $backup_file ($size)${NC}"
        log_action "Docker volume backup: $vol -> $(basename "$backup_file") ($size)"
    else
        echo -e "${RED}✗ Backup of volume $vol failed! See the error above.${NC}"
        log_action "Docker volume backup FAILED: $vol"
        rm -f "$backup_file"
        return 1
    fi
}

backup_docker_volumes() {
    clear
    echo -e "${YELLOW}=== Docker Volumes Backup ===${NC}"
    echo ""
    
    mapfile -t volumes < <(docker volume ls --format '{{.Name}}')
    
    if [[ ${#volumes[@]} -eq 0 ]]; then
        echo -e "${RED}No Docker volumes found.${NC}"
        pause
        return
    fi
    
    echo -e "${YELLOW}Available volumes:${NC}"
    local PS3="Select volume to backup (0 to cancel): "
    select vol in "${volumes[@]}" "Back"; do
        [[ "$vol" == "Back" || -z "$vol" ]] && return
        _volume_backup "$vol"
        pause
        break
    done
}

restore_docker_volume() {
    clear
    echo -e "${YELLOW}=== Restore a Docker Volume ===${NC}"
    echo ""
    local file vol users
    file=$(_pick_backup volumes) || return
    vol=$(basename "$file" | sed -E 's/^volume_backup_(.*)_[0-9]+_[0-9]+\.tar\.gz$/\1/')

    users=$(docker ps --filter "volume=$vol" --format '{{.Names}}')
    if [[ -n "$users" ]]; then
        echo -e "${RED}Volume $vol is in use. Stop these containers first:${NC}"
        echo "$users"
        pause; return
    fi
    if ! tar -tzf "$file" > /dev/null; then
        echo -e "${RED}✗ The backup file is damaged. Nothing was changed.${NC}"
        pause; return
    fi

    echo ""
    if docker volume inspect "$vol" &>/dev/null; then
        echo -e "${YELLOW}Everything in volume ${RED}$vol${YELLOW} will be deleted and replaced by $(basename "$file").${NC}"
    else
        echo -e "${YELLOW}Volume $vol does not exist and will be created.${NC}"
    fi
    _confirm_restore || { pause; return; }

    if docker run --rm -v "$vol":/volume -v "$(dirname "$file")":/backup:ro alpine sh -c 'find /volume -mindepth 1 -delete && tar -xzf "$1" -C /volume' sh "/backup/$(basename "$file")"; then
        echo -e "${GREEN}✓ Volume $vol restored.${NC}"
        log_action "Docker volume restore: $vol <- $(basename "$file")"
    else
        echo -e "${RED}✗ Restore failed! Volume $vol may be incomplete. See the error above.${NC}"
        log_action "Docker volume restore FAILED: $vol <- $(basename "$file")"
    fi
    pause
}

manage_docker_logs() {
    clear
    echo -e "${YELLOW}=== Docker Logs Management ===${NC}"
    echo ""
    echo "1) View Docker log disk usage"
    echo "2) Truncate all Docker container logs (clear without stopping)"
    echo "3) Clean system journal (includes Docker daemon logs)"
    echo "4) Back"
    echo ""
    
    read -p "Select: " choice
    case $choice in
        1)
            echo -e "${YELLOW}Docker logs disk usage:${NC}"
            du -sh /var/lib/docker/containers/*/*-json.log 2>/dev/null | sort -rh | head -20 || echo "No logs found"
            echo ""
            echo -e "${YELLOW}Total logs size:${NC}"
            du -sh /var/lib/docker/containers 2>/dev/null || echo "Unable to calculate"
            pause
            ;;
        2)
            echo -e "${RED}This will clear all Docker container logs WITHOUT stopping containers.${NC}"
            read -p "Continue? (y/N): " confirm
            if [[ "$confirm" =~ ^[yY]$ ]]; then
                echo -e "${YELLOW}Truncating Docker logs...${NC}"
                if sudo find /var/lib/docker/containers -name "*-json.log" -exec truncate -s 0 {} +; then
                    echo -e "${GREEN}✓ All Docker logs truncated successfully!${NC}"
                    log_action "Docker logs truncated"
                else
                    echo -e "${RED}✗ Truncating failed!${NC}"
                fi
            fi
            pause
            ;;
        3)
            echo -e "${RED}This removes journal logs of ALL services older than 7 days or beyond 100 MB.${NC}"
            read -p "Continue? (y/N): " confirm
            if [[ "$confirm" =~ ^[yY]$ ]]; then
                if sudo journalctl --vacuum-time=7d --vacuum-size=100M; then
                    echo -e "${GREEN}✓ System journal cleaned!${NC}"
                    log_action "System journal cleaned"
                else
                    echo -e "${RED}✗ Cleaning failed!${NC}"
                fi
            fi
            pause
            ;;
        4) return ;;
        *) echo "Invalid option" ;;
    esac
}

fail2ban_menu() {
    if ! command -v fail2ban-client &>/dev/null; then
        echo -e "${RED}fail2ban is not installed.${NC}"
        read -p "Install fail2ban now? (y/N): " confirm
        if [[ "$confirm" =~ ^[yY]$ ]]; then
            echo -e "${YELLOW}Installing fail2ban...${NC}"
            if sudo apt update && sudo apt install -y fail2ban && sudo systemctl enable --now fail2ban; then
                echo -e "${GREEN}fail2ban installed and started.${NC}"
            else
                echo -e "${RED}fail2ban installation failed.${NC}"
                pause; return
            fi
        else
            pause
            return
        fi
    fi
    
    while true; do
        clear
        echo -e "${YELLOW}=== Fail2Ban Management ===${NC}"
        echo "Tip: Press 'b' to go back, 'e' to exit"
        echo ""
        echo "1) Show banned IPs (SSH)"
        echo "2) Show banned IPs (all jails)"
        echo "3) Unban a specific IP"
        echo "4) View fail2ban status"
        echo "5) Show jail statistics"
        echo "6) Back"
        echo ""
        
        read -p "Select: " choice
        case $choice in
            1)
                echo -e "${YELLOW}Banned IPs in SSH jail:${NC}"
                sudo fail2ban-client status sshd 2>/dev/null || echo "SSH jail not found"
                pause
                ;;
            2)
                echo -e "${YELLOW}All fail2ban jails status:${NC}"
                sudo fail2ban-client status 2>/dev/null || echo "fail2ban service not running"
                pause
                ;;
            3)
                read -p "Enter SSH jail name [sshd]: " jail_name
                jail_name="${jail_name:-sshd}"
                
                echo -e "${YELLOW}Banned IPs in '$jail_name':${NC}"
                sudo fail2ban-client status "$jail_name" 2>/dev/null || { echo "Jail not found"; pause; continue; }
                
                echo ""
                read -p "Enter IP to unban (or press Enter to skip): " ip_to_unban
                if [[ -n "$ip_to_unban" ]]; then
                    if sudo fail2ban-client set "$jail_name" unbanip "$ip_to_unban" 2>/dev/null; then
                        echo -e "${GREEN}✓ IP $ip_to_unban has been unbanned from $jail_name${NC}"
                        log_action "fail2ban - unbanned $ip_to_unban from $jail_name"
                    else
                        echo -e "${RED}✗ Failed to unban IP (check jail name or IP format)${NC}"
                    fi
                fi
                pause
                ;;
            4)
                echo -e "${YELLOW}fail2ban service status:${NC}"
                sudo systemctl status fail2ban --no-pager 2>/dev/null || echo "fail2ban not running"
                echo ""
                echo -e "${YELLOW}fail2ban active jails:${NC}"
                sudo fail2ban-client status 2>/dev/null | grep "Jail list" || echo "No active jails"
                pause
                ;;
            5)
                echo -e "${YELLOW}Fail2Ban Statistics:${NC}"
                local jails
                jails=$(sudo fail2ban-client status 2>/dev/null | grep "Jail list" | sed 's/.*Jail list:[ \t]*//' | tr ',' '\n' | sed 's/^[ \t]*//;s/[ \t]*$//')
                if [[ -n "$jails" ]]; then
                    printf "%-20s %-15s %-15s\n" "Jail" "Failed" "Banned"
                    printf "%-20s %-15s %-15s\n" "----" "------" "------"
                    while IFS= read -r jail; do
                        local status=$(sudo fail2ban-client status "$jail" 2>/dev/null)
                        local failed=$(echo "$status" | grep "Currently failed" | awk -F': ' '{print $2}')
                        local banned=$(echo "$status" | grep "Currently banned" | awk -F': ' '{print $2}')
                        printf "%-20s %-15s %-15s\n" "$jail" "${failed:-0}" "${banned:-0}"
                    done <<< "$jails"
                else
                    echo "No active jails"
                fi
                pause
                ;;
            6) break ;;
            b|B) break ;;
            e|E) exit 0 ;;
            *) echo "Invalid option" ;;
        esac
    done
}

health_check_all() {
    clear
    echo -e "${YELLOW}=== Health Check All Services ===${NC}"
    echo ""

    local running
    running=$(docker ps -q 2>/dev/null)
    if [[ -z "$running" ]]; then
        echo -e "${RED}No running containers found.${NC}"
        pause; return
    fi

    echo -e "${YELLOW}Container Status Overview:${NC}"
    echo ""
    docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
    echo ""

    # Highlight unhealthy / restarting
    local problems=0
    echo -e "${YELLOW}Containers with issues (unhealthy / restarting):${NC}"
    while IFS= read -r line; do
        if echo "$line" | grep -qiE "unhealthy|restarting"; then
            echo -e "${RED}  ✗ $line${NC}"
            ((problems++))
        fi
    done < <(docker ps --format "{{.Names}}: {{.Status}}")
    [[ $problems -eq 0 ]] && echo -e "${GREEN}  ✓ All containers healthy${NC}"
    echo ""

    # High restart count warning (>3)
    echo -e "${YELLOW}Containers with high restart count (>3):${NC}"
    local found_restarts=0
    while IFS= read -r cid; do
        local name count
        name=$(docker inspect "$cid" --format '{{.Name}}' | sed 's|/||')
        count=$(docker inspect "$cid" --format '{{.RestartCount}}')
        if [[ "$count" -gt 3 ]]; then
            echo -e "${RED}  ⚠ $name: RestartCount=$count${NC}"
            ((found_restarts++))
        fi
    done < <(docker ps -q)
    [[ $found_restarts -eq 0 ]] && echo -e "${GREEN}  ✓ No abnormal restarts${NC}"
    echo ""

    # Summary
    local total running_count
    total=$(docker ps -a --format '{{.Names}}' | wc -l)
    running_count=$(docker ps --format '{{.Names}}' | wc -l)
    local stopped=$(( total - running_count ))
    echo -e "${YELLOW}Summary:${NC} ${GREEN}$running_count running${NC}  |  ${RED}$stopped stopped${NC}  |  Total: $total"

    pause
}

resource_menu() {
    while true; do
        clear
        echo -e "${YELLOW}=== Resource Management ===${NC}"
        echo "Tip: Press 'b' to go back, 'e' to exit"
        echo ""
        echo "1) Live resource usage (CPU/MEM)"
        echo "2) Snapshot resource usage"
        echo "3) Containers WITHOUT memory limits ⚠"
        echo "4) OOM Kill history (dmesg)"
        echo "5) Back"
        echo ""
        read -p "Select: " choice
        case $choice in
            1)
                docker stats --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.MemPerc}}\t{{.NetIO}}\t{{.BlockIO}}"
                ;;
            2)
                echo -e "${YELLOW}Resource Snapshot:${NC}"
                docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.MemPerc}}\t{{.NetIO}}\t{{.BlockIO}}"
                pause
                ;;
            3)
                echo -e "${YELLOW}Containers with NO memory limit (Memory=0):${NC}"
                echo ""
                local found=0
                local running
                running=$(docker ps -q 2>/dev/null)
                if [[ -z "$running" ]]; then
                    echo "No running containers."
                    pause; continue
                fi
                if ! command -v jq &>/dev/null; then
                    echo -e "${YELLOW}Checking without jq...${NC}"
                    while IFS= read -r cid; do
                        local name mem
                        name=$(docker inspect "$cid" --format '{{.Name}}' | sed 's|/||')
                        mem=$(docker inspect "$cid" --format '{{.HostConfig.Memory}}')
                        if [[ "$mem" == "0" ]]; then
                            echo -e "${RED}  ⚠ $name : No memory limit set${NC}"
                            ((found++))
                        fi
                    done < <(echo "$running")
                else
                    while IFS= read -r cid; do
                        local name mem
                        name=$(docker inspect "$cid" --format '{{.Name}}' | sed 's|/||')
                        mem=$(docker inspect "$cid" | jq -r '.[0].HostConfig.Memory')
                        if [[ "$mem" == "0" ]]; then
                            echo -e "${RED}  ⚠ $name : No memory limit set${NC}"
                            ((found++))
                        fi
                    done < <(echo "$running")
                fi
                [[ $found -eq 0 ]] && echo -e "${GREEN}  ✓ All containers have memory limits${NC}"
                pause
                ;;
            4)
                echo -e "${YELLOW}OOM Kill history (last 20 entries):${NC}"
                sudo dmesg 2>/dev/null | grep -iE "oom|killed process|out of memory" | tail -20 \
                    || echo "No OOM events found (or no dmesg access)"
                pause
                ;;
            5) break ;;
            b|B) break ;;
            e|E) exit 0 ;;
            *) echo "Invalid option" ;;
        esac
    done
}

_db_engine() {
    case "${1,,}" in
        *postgres*|*pgvector*|*postgis*|*timescale*) echo postgres ;;
        *mysql*|*mariadb*) echo mysql ;;
        *mongo*) echo mongo ;;
    esac
}

# Runs inside a MySQL/MariaDB container: find the root password, exit 42 when it is not known
MYSQL_LOGIN='p="${MYSQL_PWD:-${MARIADB_ROOT_PASSWORD:-$MYSQL_ROOT_PASSWORD}}"
    f="${MARIADB_ROOT_PASSWORD_FILE:-$MYSQL_ROOT_PASSWORD_FILE}"
    if [ -z "$p" ] && [ -n "$f" ]; then p=$(cat "$f"); fi
    [ -n "$p" ] || [ -n "${MYSQL_PWD+set}" ] || exit 42
    export MYSQL_PWD="$p"'

# Print "name engine" for every running database container, detected by image, then by name
_db_containers() {
    local name image engine
    while read -r name image; do
        engine=$(_db_engine "$image")
        engine="${engine:-$(_db_engine "$name")}"
        [[ -n "$engine" ]] && echo "$name $engine"
    done < <(docker ps --format "{{.Names}} {{.Image}}")
}

# Dump all databases of a container to a gzip file. Fails when the dump itself fails, not only gzip.
# Passwords are read inside the container. Returns 42 when no MySQL root password is known;
# call again with MYSQL_PWD set in that case.
_db_dump() {
    local container="$1" engine="$2" file="$3" cmd
    case "$engine" in
        postgres)
            cmd='exec pg_dumpall -U "${POSTGRES_USER:-postgres}"' ;;
        mysql)
            cmd="$MYSQL_LOGIN"'
                exec "$(command -v mariadb-dump || command -v mysqldump)" -uroot --all-databases --single-transaction --routines --events' ;;
        mongo)
            cmd='if [ -n "$MONGO_INITDB_ROOT_USERNAME" ]; then
                    exec mongodump --quiet --archive --authenticationDatabase admin -u "$MONGO_INITDB_ROOT_USERNAME" -p "$MONGO_INITDB_ROOT_PASSWORD"
                fi
                exec mongodump --quiet --archive' ;;
    esac
    (
        umask 077
        set -o pipefail
        docker exec ${MYSQL_PWD+-e MYSQL_PWD} "$container" sh -c "$cmd" | gzip > "$file"
    )
}

# Same status as _db_dump
_db_backup() {
    local container="$1" engine="$2" ext="sql.gz" backup_dir backup_file status size
    backup_dir=$(_backup_dir db) || return 1
    [[ "$engine" == "mongo" ]] && ext="archive.gz"
    backup_file="$backup_dir/${engine}_backup_${container}_$(date +%Y%m%d_%H%M%S).${ext}"

    echo -e "${YELLOW}Backing up $engine: $container${NC}"
    _db_dump "$container" "$engine" "$backup_file"; status=$?
    if [[ $status -eq 0 ]]; then
        size=$(du -h "$backup_file" | awk '{print $1}')
        echo -e "${GREEN}✓ Backup saved: $backup_file ($size)${NC}"
        log_action "DB backup: $engine $container -> $(basename "$backup_file") ($size)"
    else
        [[ $status -eq 42 ]] && echo -e "${YELLOW}The root password is not in the settings of $container.${NC}"
        echo -e "${RED}✗ Backup of $container failed! See the error above.${NC}"
        log_action "DB backup FAILED: $engine $container"
        rm -f "$backup_file"
    fi
    return $status
}

db_backup_menu() {
    clear
    echo -e "${YELLOW}=== Database Backup ===${NC}"
    echo ""

    local containers item container engine mysql_pass
    mapfile -t containers < <(_db_containers)
    if [[ ${#containers[@]} -eq 0 ]]; then
        echo -e "${RED}No database containers detected (postgres/mysql/mariadb/mongo).${NC}"
        pause; return
    fi

    echo -e "${YELLOW}Detected database containers:${NC}"
    local PS3="Select container to backup: "
    select item in "${containers[@]}" "Back"; do
        [[ "$item" == "Back" || -z "$item" ]] && return
        read -r container engine <<< "$item"
        _db_backup "$container" "$engine"
        if [[ $? -eq 42 ]]; then
            read -rsp "Enter MySQL root password (empty if none): " mysql_pass; echo ""
            MYSQL_PWD="$mysql_pass" _db_backup "$container" "$engine"
        fi
        pause
        break
    done
}

# Load a dump made by _db_dump. $4 is the list of databases in it (postgres only).
_db_restore() {
    local container="$1" engine="$2" file="$3" databases="$4" edit="" cmd
    case "$engine" in
        postgres)
            # pg_dumpall output expects an empty server. Existing roles are kept and updated, and the databases
            # of the dump are dropped just before the first \connect, so an error above that line changes no data.
            edit='1,/^\\connect /{
                s/^CREATE ROLE .*;$/DO $do$ BEGIN & EXCEPTION WHEN duplicate_object THEN NULL; END $do$;/
                /^\\connect /i\
SELECT format('"'ALTER DATABASE %I IS_TEMPLATE false'"', datname), format('"'DROP DATABASE %I WITH (FORCE)'"', datname) FROM pg_database WHERE datname = ANY (string_to_array(:'"'dbs'"', chr(10))) \\gexec\
SELECT '"'CREATE DATABASE postgres'"' WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = '"'postgres'"') \\gexec
            }'
            cmd='exec psql -X -q -o /dev/null -v ON_ERROR_STOP=1 -v dbs="$1" -U "${POSTGRES_USER:-postgres}" -d template1' ;;
        mysql)
            # The dump also replaces the user tables; they are only read again after a flush
            edit='$a FLUSH PRIVILEGES;'
            cmd="$MYSQL_LOGIN"'
                exec "$(command -v mariadb || command -v mysql)" -uroot' ;;
        mongo)
            cmd='if [ -n "$MONGO_INITDB_ROOT_USERNAME" ]; then
                    exec mongorestore --archive --drop --stopOnError --authenticationDatabase admin -u "$MONGO_INITDB_ROOT_USERNAME" -p "$MONGO_INITDB_ROOT_PASSWORD"
                fi
                exec mongorestore --archive --drop --stopOnError' ;;
    esac
    (
        set -o pipefail
        gunzip -c "$file" | LC_ALL=C sed "$edit" | docker exec -i ${MYSQL_PWD+-e MYSQL_PWD} "$container" sh -c "$cmd" sh "$databases"
    )
}

db_restore_menu() {
    clear
    echo -e "${YELLOW}=== Restore a Database ===${NC}"
    echo ""
    local file engine container list="" databases
    file=$(_pick_backup db) || return
    read -r engine container < <(basename "$file" | sed -E 's/^([a-z]+)_backup_(.*)_[0-9]+_[0-9]+\.[a-z.]+$/\1 \2/')

    if [[ "$(docker inspect -f '{{.State.Running}}' "$container" 2>/dev/null)" != "true" ]]; then
        echo -e "${RED}Container $container is not running. Start it first.${NC}"
        pause; return
    fi
    if [[ "$(docker inspect -f '{{.Config.Image}}' "$container")" == *timescale* ]]; then
        echo -e "${RED}TimescaleDB needs its own restore steps and is not supported here.${NC}"
        pause; return
    fi

    echo "Checking the backup file..."
    case "$engine" in
        postgres) list='s/^\\connect -reuse-previous=on "dbname='"'\(.*\)'"'"$/\1/p; s/^\\connect \([^-].*\)/\1/p' ;;
        mysql)    list='s/^CREATE DATABASE .*EXISTS\*\/ `\(.*\)` .*/\1/p' ;;
    esac
    if ! databases=$(set -o pipefail; gunzip -c "$file" | LC_ALL=C sed -n "$list"); then
        echo -e "${RED}✗ The backup file is damaged. Nothing was changed.${NC}"
        pause; return
    fi
    [[ "$engine" == "postgres" ]] && databases=$(grep -vx template1 <<< "$databases" | sort -u)

    echo ""
    echo -e "${YELLOW}Container ${RED}$container${YELLOW} will be overwritten by $(basename "$file"):${NC}"
    [[ -n "$databases" ]] && echo "  - ${databases//$'\n'/$'\n'  - }"
    case "$engine" in
        postgres) echo "These databases are deleted and created again." ;;
        mysql)    echo "Tables in the backup are replaced. Tables created after the backup stay." ;;
        mongo)    echo "Collections in the backup are replaced. Collections created after the backup stay." ;;
    esac
    echo "Database users and passwords also go back to the time of the backup."
    echo "Stop the apps that use it first, and make a new backup if you may need the current data."
    _confirm_restore || { pause; return; }

    if [[ "$engine" == "mysql" ]]; then
        docker exec "$container" sh -c "$MYSQL_LOGIN"
        if [[ $? -eq 42 ]]; then
            local -x MYSQL_PWD
            read -rsp "Enter MySQL root password (empty if none): " MYSQL_PWD; echo ""
        fi
    fi
    if _db_restore "$container" "$engine" "$file" "$databases"; then
        echo -e "${GREEN}✓ $container restored.${NC}"
        log_action "DB restore: $engine $container <- $(basename "$file")"
    else
        echo -e "${RED}✗ Restore failed! The databases may be incomplete. See the error above.${NC}"
        log_action "DB restore FAILED: $engine $container <- $(basename "$file")"
    fi
    pause
}

# Config files only. Bind-mounted data is larger or deeper and needs the volume/database backup.
backup_compose_files() {
    local backup_dir backup_file files
    backup_dir=$(_backup_dir compose) || return 1
    backup_file="$backup_dir/compose_backup_$(date +%Y%m%d_%H%M%S).tar.gz"

    mapfile -d '' -t files < <(cd "$BASE_DIR" && find . -maxdepth 4 \
        \( -path ./backups -o -name node_modules -o -name .git \) -prune -o \
        \( -type f -o -type l \) -size -1025k -print0)

    if [[ ${#files[@]} -eq 0 ]]; then
        echo -e "${RED}✗ No files found in $BASE_DIR${NC}"
        return 1
    elif (umask 077; tar -czf "$backup_file" -C "$BASE_DIR" --null -T <(printf '%s\0' "${files[@]}")); then
        echo -e "${GREEN}✓ Backup saved: $backup_file (${#files[@]} files)${NC}"
        echo -e "${YELLOW}Included: files up to 1 MB, up to 3 folders deep. Databases and data folders are NOT included.${NC}"
        echo -e "${YELLOW}The archive contains .env files: keep it private.${NC}"
        log_action "Compose backup: $(basename "$backup_file") (${#files[@]} files)"
    else
        echo -e "${RED}✗ Backup failed! See the error above.${NC}"
        log_action "Compose backup FAILED"
        rm -f "$backup_file"
        return 1
    fi
}

restore_compose_files() {
    clear
    echo -e "${YELLOW}=== Restore Compose Files ===${NC}"
    echo ""
    local file changes
    file=$(_pick_backup compose) || return
    if ! tar -tzf "$file" > /dev/null; then
        echo -e "${RED}✗ The backup file is damaged. Nothing was changed.${NC}"
        pause; return
    fi

    changes=$(LC_ALL=C tar -dzf "$file" -C "$BASE_DIR" 2>&1 | grep -v ': Mod time differs$' |
        sed 's/^tar: \(.*\): Warning: Cannot stat.*/\1: missing now, will be created/')
    if [[ -z "$changes" ]]; then
        echo -e "${GREEN}The files in $BASE_DIR are the same as this backup. Nothing to restore.${NC}"
        pause; return
    fi
    echo ""
    echo -e "${YELLOW}These files in ${RED}$BASE_DIR${YELLOW} will be overwritten by $(basename "$file"):${NC}"
    echo "$changes"
    _confirm_restore || { pause; return; }

    if tar -xzf "$file" -C "$BASE_DIR"; then
        echo -e "${GREEN}✓ Compose files restored.${NC} Run 'Up' on the projects to apply them."
        log_action "Compose restore: $(basename "$file")"
    else
        echo -e "${RED}✗ Restore failed! Some files may not be restored. See the error above.${NC}"
        log_action "Compose restore FAILED: $(basename "$file")"
    fi
    pause
}

# Read backup paths and print those older than the newest $1 of every database, volume and of the compose files.
# Counted, not by age, so the last good backup stays when new ones fail.
_old_backups() {
    sort -r | awk -v keep="$1" '{ item = $0; if (sub(/_[0-9]+_[0-9]+\.[a-z.]+$/, "", item) && ++count[item] > keep) print }'
}

_prune_backups() {
    local file
    find "$BASE_DIR"/backups/{compose,db,volumes} -maxdepth 1 -type f -name '*_backup_*.gz' 2>/dev/null | _old_backups "$1" |
        while IFS= read -r file; do
            rm -f "$file" && echo "Old backup removed: $(basename "$file")"
        done
}

_rclone() {
    rclone --config "$RCLONE_CONF" --contimeout 10s --retries 2 --low-level-retries 3 "$@"
}

# Copy the backups to the storage set up in s3_setup_menu and keep the newest 30 of each there.
# Copy, not sync: files lost on this server must stay in the storage.
_s3_upload() {
    local keep=30 files old file
    echo -e "${YELLOW}Uploading backups to S3...${NC}"
    # Older local files are left out, or they would be uploaded and removed again on every run
    if ! _rclone copy "$BASE_DIR/backups" dockermenu: --exclude /last-run.log \
        --exclude-from <(cd "$BASE_DIR/backups" && find . -type f -name '*_backup_*.gz' -printf '/%P\n' | _old_backups "$keep"); then
        echo -e "${RED}✗ Upload to S3 failed! See the error above. The backups are still in $BASE_DIR/backups${NC}"
        log_action "S3 upload FAILED"
        return 1
    fi
    echo -e "${GREEN}✓ Backups uploaded to S3${NC}"
    log_action "S3 upload finished"

    files=$(_rclone lsf -R --files-only dockermenu:) || return 1
    mapfile -t old < <(_old_backups "$keep" <<< "$files")
    for file in "${old[@]}"; do
        _rclone deletefile "dockermenu:$file" || return 1
        echo "Old backup removed from S3: $file"
    done
}

# dockermenu backup --all [--keep N]: runs from cron, so it never asks anything. Fails when any part fails.
backup_all() {
    local keep="$1" containers volumes item container engine skip failed=0

    backup_compose_files || ((failed++))

    mapfile -t containers < <(_db_containers)
    for item in "${containers[@]}"; do
        read -r container engine <<< "$item"
        _db_backup "$container" "$engine" || ((failed++))
        # A file copy of a running database is not usable; the dump replaces it
        skip+=$(docker inspect -f '{{range .Mounts}}{{println .Name}}{{end}}' "$container")$'\n'
    done
    [[ -n "${skip//[[:space:]]/}" ]] && echo -e "${YELLOW}Database volumes are not copied, the dumps cover them.${NC}"
    # Nameless leftovers that no container uses
    skip+=$(docker volume ls -q -f dangling=true -f label=com.docker.volume.anonymous)

    mapfile -t volumes < <(docker volume ls -q | grep -vxF -e "$skip")
    for item in "${volumes[@]}"; do
        _volume_backup "$item" || ((failed++))
    done

    [[ -n "$keep" ]] && _prune_backups "$keep"
    if [[ -f "$RCLONE_CONF" ]]; then
        _s3_upload || ((failed++))
    fi

    log_action "Backup of everything finished, failed parts: $failed"
    if [[ $failed -gt 0 ]]; then
        echo -e "${RED}✗ $failed part(s) failed. See the errors above.${NC}"
        return 1
    fi
    echo -e "${GREEN}✓ Everything is backed up in $BASE_DIR/backups${NC}"
}

s3_setup_menu() {
    clear
    echo -e "${YELLOW}=== Upload Backups to S3 ===${NC}"
    echo ""
    echo "Every daily backup and 'dockermenu backup --all' is also encrypted and sent to S3-compatible"
    echo "storage. The last 30 backups of each item are kept there."
    echo ""
    local answer endpoint bucket key secret pass
    if [[ -f "$RCLONE_CONF" ]]; then
        echo -e "Uploading now to: ${GREEN}$(sed -n 's/^remote = s3://p' "$RCLONE_CONF")${NC}"
        read -r -p "Type 'new' to change it, 'off' to stop uploading, Enter to go back: " answer
        case "$answer" in
            new) ;;
            off)
                mv -f "$RCLONE_CONF" "$RCLONE_CONF.old" && echo "Uploading is off. The settings are kept in $RCLONE_CONF.old"
                log_action "S3 upload turned off"
                pause; return ;;
            *) return ;;
        esac
    fi
    command -v rclone &>/dev/null || _pkg_install rclone
    command -v rclone &>/dev/null || return

    read -r -p "Endpoint (e.g. https://s3.ir-thr-at1.arvanstorage.ir): " endpoint
    read -r -p "Bucket and a folder for this server (e.g. my-bucket/server1): " bucket
    read -r -p "Access key: " key
    read -rs -p "Secret key (not shown): " secret; echo ""
    if [[ -z "$endpoint" || -z "$bucket" || -z "$key" || -z "$secret" ]]; then
        echo -e "${RED}All four are needed. Nothing was changed.${NC}"
        pause; return
    fi
    read -r -p "Encryption password, the old one to read earlier uploads (Enter to make a new one): " pass
    [[ -n "$pass" ]] || pass=$(head -c 18 /dev/urandom | base64)

    # Written by hand, because 'rclone config create' would show the keys in the process list.
    # 'rclone obscure -' (password from stdin) is not usable: rclone 1.50 in Ubuntu 20.04 takes "-" as the password.
    mkdir -p "$(dirname "$RCLONE_CONF")"
    (umask 077; cat > "$RCLONE_CONF.new" <<EOF
[s3]
type = s3
provider = Other
endpoint = $endpoint
access_key_id = $key
secret_access_key = $secret
no_check_bucket = true

[dockermenu]
type = crypt
remote = s3:$bucket
password = $(rclone obscure -- "$pass")
EOF
    )
    echo "Checking the connection, up to a minute..."
    local check=(timeout --foreground 60 rclone --config "$RCLONE_CONF.new" --contimeout 10s --retries 1 --low-level-retries 1)
    if ! { echo ok | "${check[@]}" rcat dockermenu:connection-test && "${check[@]}" deletefile dockermenu:connection-test; }; then
        rm -f "$RCLONE_CONF.new"
        echo -e "${RED}✗ Could not write to the storage. See the error above. Nothing was changed.${NC}"
        pause; return
    fi
    [[ -f "$RCLONE_CONF" ]] && mv -f "$RCLONE_CONF" "$RCLONE_CONF.old"
    mv -f "$RCLONE_CONF.new" "$RCLONE_CONF"
    log_action "S3 upload set up: $bucket"
    echo -e "${GREEN}✓ Saved. The next daily backup or 'dockermenu backup --all' is uploaded too.${NC}"
    echo ""
    echo "Encryption password: $pass"
    echo -e "${RED}Keep it somewhere outside this server. Without it the uploaded backups cannot be opened.${NC}"
    pause
}

backup_schedule_menu() {
    clear
    echo -e "${YELLOW}=== Daily Backup Schedule ===${NC}"
    echo ""
    if ! command -v crontab &>/dev/null; then
        echo -e "${RED}cron is not installed. Install with: apt install cron${NC}"
        pause; return
    fi
    local mark="# dockermenu-backup" backups current hour job=""
    backups=$(_backup_dir "") || { pause; return; }
    current=$(crontab -l 2>/dev/null)

    echo "Backs up compose files, databases and volumes, and keeps the last 7 backups of each."
    [[ -f "$RCLONE_CONF" ]] && echo "They are also uploaded to S3."
    echo -e "Scheduled now: ${GREEN}$(grep -F "$mark" <<< "$current" || echo no)${NC}"
    [[ -f "${backups}last-run.log" ]] && echo "Last run: $(date -r "${backups}last-run.log" '+%F %H:%M')  $(tail -n 1 "${backups}last-run.log")"
    echo ""
    read -p "Hour of the daily backup (0-23), 'off' to remove it, Enter to go back: " hour
    [[ -z "$hour" ]] && return
    if [[ "$hour" =~ ^([01]?[0-9]|2[0-3])$ ]]; then
        job="0 $((10#$hour)) * * * /bin/bash '$(readlink -f "$0")' backup --all --keep 7 > '${backups}last-run.log' 2>&1 $mark"
    elif [[ "$hour" != "off" ]]; then
        echo -e "${RED}Invalid hour. Nothing was changed.${NC}"
        pause; return
    fi

    if { grep -vF "$mark" <<< "$current"; [[ -z "$job" ]] || echo "$job"; } | crontab -; then
        echo -e "${GREEN}✓ Schedule saved.${NC}"
        [[ -n "$job" ]] && echo "$job"
        log_action "Backup schedule: ${job:-removed}"
    else
        echo -e "${RED}✗ Could not save the schedule. See the error above.${NC}"
    fi
    pause
}

security_audit() {
    clear
    echo -e "${YELLOW}=== Container Security Audit ===${NC}"
    echo ""

    local running
    running=$(docker ps -q 2>/dev/null)
    if [[ -z "$running" ]]; then
        echo -e "${RED}No running containers found.${NC}"
        pause; return
    fi

    local issues=0

    # 1) Privileged containers
    echo -e "${YELLOW}⚠  Privileged containers:${NC}"
    local priv_found=0
    while IFS= read -r cid; do
        local name priv
        name=$(docker inspect "$cid" --format '{{.Name}}' | sed 's|/||')
        priv=$(docker inspect "$cid" --format '{{.HostConfig.Privileged}}')
        if [[ "$priv" == "true" ]]; then
            echo -e "${RED}   ✗ $name (--privileged)${NC}"
            ((priv_found++)); ((issues++))
        fi
    done < <(echo "$running")
    [[ $priv_found -eq 0 ]] && echo -e "${GREEN}   ✓ None${NC}"
    echo ""

    # 2) Containers running as root (no User set)
    echo -e "${YELLOW}⚠  Containers running as root (no User defined):${NC}"
    local root_found=0
    while IFS= read -r cid; do
        local name user
        name=$(docker inspect "$cid" --format '{{.Name}}' | sed 's|/||')
        user=$(docker inspect "$cid" --format '{{.Config.User}}')
        if [[ -z "$user" ]]; then
            echo -e "${YELLOW}   ~ $name (no user set — may run as root)${NC}"
            ((root_found++)); ((issues++))
        fi
    done < <(echo "$running")
    [[ $root_found -eq 0 ]] && echo -e "${GREEN}   ✓ All containers define a non-root user${NC}"
    echo ""

    # 3) Ports exposed on 0.0.0.0 (accessible to the world)
    echo -e "${YELLOW}⚠  Ports bound on 0.0.0.0 (public exposure):${NC}"
    local pub_found=0
    while IFS= read -r line; do
        if echo "$line" | grep -q "0.0.0.0"; then
            echo -e "${YELLOW}   ~ $line${NC}"
            ((pub_found++))
        fi
    done < <(docker ps --format "{{.Names}}: {{.Ports}}")
    [[ $pub_found -eq 0 ]] && echo -e "${GREEN}   ✓ No ports exposed on 0.0.0.0${NC}"
    echo ""

    # 4) Trivy scan (if available)
    echo -e "${YELLOW}⚠  Vulnerability scan (Trivy):${NC}"
    if command -v trivy &>/dev/null; then
        echo -e "${YELLOW}Running Trivy on all images (HIGH/CRITICAL only)...${NC}"
        while IFS= read -r img; do
            echo -e "${CYAN}--- Image: $img ---${NC}"
            trivy image --severity HIGH,CRITICAL --quiet "$img" 2>/dev/null || echo "  Scan failed for $img"
        done < <(docker images -q | sort -u)
    else
        echo -e "${YELLOW}   Trivy not installed. Install for full CVE scanning:${NC}"
        echo -e "   ${CYAN}curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh | sh -s -- -b /usr/local/bin${NC}"
    fi
    echo ""

    # Summary
    echo -e "${YELLOW}--- Audit Summary ---${NC}"
    if [[ $issues -eq 0 ]]; then
        echo -e "${GREEN}✓ No critical security issues detected${NC}"
    else
        echo -e "${RED}⚠ $issues issue(s) found — review above${NC}"
    fi
    log_action "security audit completed ($issues issues found)"
    pause
}

# Built-in copy of https://www.arvancloud.ir/en/ips.txt (2026-12-27)
ARVAN_RANGES="185.143.232.0/22 188.229.116.16/30 94.101.182.0/27 2.144.3.128/28 37.32.16.0/27
37.32.17.0/27 37.32.18.0/27 37.32.19.0/27 185.215.232.0/22 178.131.120.48/28
94.101.183.0/28 78.157.36.112/28 95.38.61.80/28 193.24.119.0/29"

apply_arvan_whitelist() {
    clear
    echo -e "${YELLOW}=== ArvanCloud Whitelist Configuration ===${NC}"
    echo ""
    echo -e "${YELLOW}Creating ArvanCloud whitelist file...${NC}"
    echo ""
    
    # Check if CrowdSec is installed
    if ! command -v crowdsec &>/dev/null; then
        echo -e "${RED}CrowdSec is not installed.${NC}"
        read -p "Install CrowdSec now? (y/N): " confirm
        if [[ "$confirm" =~ ^[yY]$ ]]; then
            install_crowdsec
        else
            echo -e "${RED}CrowdSec is required for this operation.${NC}"
            pause; return
        fi
    fi
    
    # Create parser directory if it doesn't exist
    sudo mkdir -p /etc/crowdsec/parsers/s02-enrich
    
    # Official list, or the built-in copy when it cannot be downloaded
    local ranges
    ranges=$(curl -fsSL --max-time 10 https://www.arvancloud.ir/en/ips.txt 2>/dev/null | tr -d '\r' \
        | grep -xE '([0-9]{1,3}\.){3}[0-9]{1,3}/(1[6-9]|2[0-9]|3[0-2])')
    if [[ -z "$ranges" ]]; then
        echo -e "${YELLOW}Could not download the official IP list. Using the built-in copy.${NC}"
        ranges="$ARVAN_RANGES"
    fi

    # Create the whitelist file
    {
        echo 'name: crowdsecurity/arvan-whitelist'
        echo 'description: "Whitelist ArvanCloud IPs"'
        echo 'whitelist:'
        echo '  reason: "ArvanCloud CDN Nodes"'
        echo '  cidr:'
        printf '    - "%s"\n' $ranges
    } | sudo tee /etc/crowdsec/parsers/s02-enrich/arvan-whitelist.yaml > /dev/null
    
    echo -e "${GREEN}✓ Whitelist file created successfully${NC}"
    echo ""
    echo -e "${YELLOW}Testing CrowdSec configuration...${NC}"
    
    if sudo crowdsec -t &>/dev/null; then
        echo -e "${GREEN}✓ Configuration test passed${NC}"
        echo ""
        echo -e "${YELLOW}Restarting CrowdSec service...${NC}"
        sudo systemctl restart crowdsec
        echo -e "${GREEN}✓ CrowdSec restarted successfully${NC}"
        log_action "ArvanCloud whitelist applied - CrowdSec restarted"
    else
        echo -e "${RED}✗ Configuration test failed${NC}"
        echo -e "${YELLOW}Output:${NC}"
        sudo crowdsec -t
        log_action "ArvanCloud whitelist application failed - config test error"
    fi
    
    pause
}

# With "batch" nothing is asked: a missing requirement is an error
check_requirements() {
    # Load config if exists, otherwise run first-run wizard
    [[ "$1" == "batch" ]] || first_run_wizard
    load_config
    
    # Verify BASE_DIR exists
    if [[ ! -d "$BASE_DIR" ]]; then
        echo -e "${RED}Error: BASE_DIR '$BASE_DIR' does not exist.${NC}"
        exit 1
    fi
    
    # Check Docker installation
    if ! command -v docker &>/dev/null; then
        echo -e "${YELLOW}Docker is not installed.${NC}"
        [[ "$1" == "batch" ]] && exit 1
        read -p "Install Docker now? (y/N): " confirm
        if [[ "$confirm" =~ ^[yY]$ ]]; then
            install_docker
        else
            echo -e "${RED}Docker is required. Exiting.${NC}"
            exit 1
        fi
    fi
    
    # Check Docker daemon is running
    if ! docker info &>/dev/null; then
        echo -e "${RED}Error: Docker daemon is not running.${NC}"
        exit 1
    fi
    
    # Setup logging
    mkdir -p "$(dirname "$LOG_FILE")" && touch "$LOG_FILE" 2>/dev/null || {
        echo -e "${YELLOW}Warning: Cannot write to log file '$LOG_FILE'. Logging disabled.${NC}"
        LOG_FILE="/dev/null"
    }
}

get_projects() {
    find "$BASE_DIR" -maxdepth 2 \( -name "docker-compose.y*ml" -o -name "compose.y*ml" \) -printf '%h\n' | sort -u
}

select_service() {
    SERVICE=""
    mapfile -t services < <(docker compose config --services)
    select svc in "${services[@]}" "Back"; do
        if [[ "$svc" == "Back" ]]; then
            break
        elif [[ -n "$svc" ]]; then
            SERVICE="$svc"
            return
        else
            echo "Invalid selection"
        fi
    done
}

project_menu() {
    cd "$1" || return
    PROJECT_NAME=$(basename "$1")

    while true; do
        clear
        echo -e "${GREEN}Project: $PROJECT_NAME${NC}"
        echo "1)  Up (no build)"
        echo "2)  Up (with build)"
        echo "3)  Down"
        echo "4)  Restart all services"
        echo "5)  Restart single service"
        echo "6)  Logs (select service)"
        echo "7)  Logs all services (tail 100)"
        echo "8)  Exec bash (select service)"
        echo "9)  Env variables (select service)"
        echo "10) Status"
        echo "11) Pull"
        echo "12) Validate config"
        echo "13) Auto Update Stack (Pull + Up + Prune)"
        echo "14) Back"

        read -p "Select: " choice

        case $choice in
            1)
                log_action "$PROJECT_NAME - up"
                docker compose up -d
                pause
                ;;
            2)
                log_action "$PROJECT_NAME - up build"
                docker compose up -d --build
                pause
                ;;
            3)
                read -p "Bring down $PROJECT_NAME? (y/N): " confirm
                if [[ "$confirm" =~ ^[yY]$ ]]; then
                    log_action "$PROJECT_NAME - down"
                    docker compose down --remove-orphans
                fi
                pause
                ;;
            4)
                read -p "Restart all services in $PROJECT_NAME? (y/N): " confirm
                if [[ "$confirm" =~ ^[yY]$ ]]; then
                    log_action "$PROJECT_NAME - restart"
                    docker compose restart
                fi
                pause
                ;;
            5)
                select_service
                if [[ -n "$SERVICE" ]]; then
                    log_action "$PROJECT_NAME - restart $SERVICE"
                    docker compose restart "$SERVICE"
                fi
                pause
                ;;
            6)
                select_service
                if [[ -n "$SERVICE" ]]; then
                    log_action "$PROJECT_NAME - logs $SERVICE"
                    docker compose logs -f --tail 200 "$SERVICE"
                fi
                ;;
            7)
                log_action "$PROJECT_NAME - logs all"
                docker compose logs --tail 100
                pause
                ;;
            8)
                select_service
                if [[ -n "$SERVICE" ]]; then
                    log_action "$PROJECT_NAME - exec $SERVICE"
                    docker compose exec "$SERVICE" bash 2>/dev/null || docker compose exec "$SERVICE" sh
                fi
                ;;
            9)
                select_service
                if [[ -n "$SERVICE" ]]; then
                    log_action "$PROJECT_NAME - env $SERVICE"
                    docker compose exec "$SERVICE" env | sort
                    pause
                fi
                ;;
            10)
                docker compose ps
                pause
                ;;
            11)
                log_action "$PROJECT_NAME - pull"
                docker compose pull
                pause
                ;;
            12)
                docker compose config
                pause
                ;;
            13)
                echo -e "${YELLOW}This will Pull + Up + Prune dangling images${NC}"
                read -p "Continue? (y/N): " confirm
                if [[ "$confirm" =~ ^[yY]$ ]]; then
                    log_action "$PROJECT_NAME - auto update"
                    docker compose pull && docker compose up -d && docker image prune -f
                fi
                pause
                ;;
            14)
                break
                ;;
            *)
                echo "Invalid option"
                ;;
        esac
    done
}

monitoring_menu() {
    while true; do
        clear
        echo -e "${YELLOW}Monitoring Menu${NC}"
        echo "Tip: Press 'b' to go back, 'e' to exit"
        echo ""
        echo "1)  htop"
        echo "2)  uptime"
        echo "3)  Memory (free -h)"
        echo "4)  Open ports (ss -tulpn)"
        echo "5)  Docker journal (live)"
        echo "6)  Docker events (last 1h)"
        echo "7)  Top memory processes"
        echo "8)  Disk I/O (iostat)"
        echo "9)  Last logins"
        echo "10) Health check all services"
        echo "11) Resource limits & usage"
        echo "12) Back"

        read -p "Select: " choice

        case $choice in
            1)  htop ;;
            2)  uptime; pause ;;
            3)  free -h; pause ;;
            4)  ss -tulpn; pause ;;
            5)  sudo journalctl -u docker -f ;;
            6)  docker events --since 1h --until "$(date -u +%Y-%m-%dT%H:%M:%SZ)"; pause ;;
            7)  ps aux --sort=-%mem | head -15; pause ;;
            8)  iostat -xz 1 5 2>/dev/null || echo "iostat not found (install sysstat)"; pause ;;
            9)  last -n 20; pause ;;
            10) health_check_all ;;
            11) resource_menu ;;
            12) break ;;
            b|B) break ;;
            e|E) exit 0 ;;
            *)  echo "Invalid option";;
        esac
    done
}


crontab_wizard() {
    clear
    echo -e "${YELLOW}=== Crontab Wizard ===${NC}"
    echo ""
    echo -e "Schedule format: ${GREEN}minute hour day_of_month month day_of_week${NC}"
    echo -e "Use ${YELLOW}*${NC} for 'every', ${YELLOW}*/5${NC} for 'every 5', ${YELLOW}1-5${NC} for ranges"
    echo ""

    read -p "Step 1/6 - Minute   (0-59)  [*]: " c_min;   c_min="${c_min:-*}"
    read -p "Step 2/6 - Hour     (0-23)  [*]: " c_hour;  c_hour="${c_hour:-*}"
    read -p "Step 3/6 - Day/Month(1-31)  [*]: " c_dom;   c_dom="${c_dom:-*}"
    read -p "Step 4/6 - Month    (1-12)  [*]: " c_month; c_month="${c_month:-*}"
    read -p "Step 5/6 - Day/Week (0=Sun, 1=Mon, 2=Tue, 3=Wed, 4=Thu, 5=Fri, 6=Sat) [*]: " c_dow;   c_dow="${c_dow:-*}"
    echo ""
    read -p "Step 6/6 - Command to run: " c_cmd

    if [[ -z "$c_cmd" ]]; then
        echo -e "${RED}Command cannot be empty. Cancelled.${NC}"
        pause; return
    fi

    read -p "Description/comment (optional): " c_comment

    echo ""
    echo -e "${YELLOW}--- Preview ---${NC}"
    [[ -n "$c_comment" ]] && echo "# $c_comment"
    echo "$c_min $c_hour $c_dom $c_month $c_dow $c_cmd"
    echo "----------------"
    read -p "Add this cron job? (y/N): " confirm

    if [[ "$confirm" =~ ^[yY]$ ]]; then
        (
            crontab -l 2>/dev/null
            [[ -n "$c_comment" ]] && echo "# $c_comment"
            echo "$c_min $c_hour $c_dom $c_month $c_dow $c_cmd"
        ) | crontab -
        echo -e "${GREEN}Cron job added successfully.${NC}"
        log_action "crontab - added: $c_min $c_hour $c_dom $c_month $c_dow $c_cmd"
    else
        echo "Cancelled."
    fi
    pause
}

crontab_menu() {
    while true; do
        clear
        echo -e "${YELLOW}=== Crontab Manager ===${NC}"
        echo "Tip: Press 'b' to go back, 'e' to exit"
        echo ""
        echo "1) List all cron jobs"
        echo "2) Add new cron job (wizard)"
        echo "3) Delete a cron job by line number"
        echo "4) Edit crontab directly (nano)"
        echo "5) Back"

        read -p "Select: " choice
        case $choice in
            1)
                echo -e "${YELLOW}Current crontab:${NC}"
                crontab -l 2>/dev/null || echo "No crontab found"
                pause ;;
            2) crontab_wizard ;;
            3)
                current=$(crontab -l 2>/dev/null)
                if [[ -z "$current" ]]; then
                    echo "No crontab found."; pause; continue
                fi
                echo -e "${YELLOW}Current crontab:${NC}"
                echo "$current" | nl -ba
                echo ""
                read -p "Enter line number to delete (0 to cancel): " linenum
                if [[ "$linenum" =~ ^[1-9][0-9]*$ ]]; then
                    total_lines=$(echo "$current" | wc -l)
                    if [[ $linenum -le $total_lines ]]; then
                        echo "$current" | sed "${linenum}d" | crontab -
                        echo -e "${GREEN}Line $linenum removed.${NC}"
                        log_action "crontab - removed line $linenum"
                    else
                        echo -e "${RED}Invalid line number.${NC}"
                    fi
                fi
                pause ;;
            4) EDITOR=nano crontab -e ;;
            5) break ;;
            b|B) break ;;
            e|E) exit 0 ;;
            *) echo "Invalid option" ;;
        esac
    done
}

_pkg_install() {
    local pkgs=("$@")
    local to_install=()
    for pkg in "${pkgs[@]}"; do
        dpkg -s "$pkg" &>/dev/null || to_install+=("$pkg")
    done
    if [[ ${#to_install[@]} -eq 0 ]]; then
        echo -e "${GREEN}All packages already installed.${NC}"
    else
        echo -e "${YELLOW}Installing: ${to_install[*]}${NC}"
        sudo apt update -qq
        if sudo apt install -y "${to_install[@]}"; then
            echo -e "${GREEN}Done.${NC}"
        else
            echo -e "${RED}✗ Installation failed. See the error above.${NC}"
        fi
    fi
    pause
}

package_installer_menu() {
    while true; do
        clear
        echo -e "${YELLOW}=== Package Installer ===${NC}"
        echo "Tip: Press 'b' to go back, 'e' to exit"
        echo ""
        echo "1) Essential bundle (همه ابزارهای پایه) + speedtest"
        echo "2) Network tools      (htop, nethogs, vnstat, nmap, net-tools, dnsutils)"
        echo "3) General tools      (curl, wget, git, nano, vim, unzip, zip, tree, jq, rsync, sysstat)"
        echo "4) Security tools     (fail2ban, ufw, certbot)"
        echo "5) Terminal tools     (tmux, ncdu, iotop)"
        echo "6) Install custom package"
        echo "7) Show installed status"
        echo "8) Back"
        echo ""
        read -p "Select: " choice

        case $choice in
            1)
                _pkg_install \
                    htop ncdu iotop nethogs vnstat nmap net-tools dnsutils \
                    curl wget git nano vim unzip zip tree jq rsync sysstat \
                    fail2ban ufw certbot tmux
                # Not in the Ubuntu/Debian repositories
                command -v speedtest &>/dev/null || install_speedtest
                ;;
            2)
                _pkg_install htop nethogs vnstat nmap net-tools dnsutils
                ;;
            3)
                _pkg_install curl wget git nano vim unzip zip tree jq rsync sysstat
                ;;
            4)
                _pkg_install fail2ban ufw certbot
                ;;
            5)
                _pkg_install tmux ncdu iotop
                ;;
            6)
                read -p "Package name(s) to install (space-separated): " custom_pkgs
                if [[ -n "$custom_pkgs" ]]; then
                    read -ra pkg_arr <<< "$custom_pkgs"
                    _pkg_install "${pkg_arr[@]}"
                fi
                ;;
            7)
                clear
                echo -e "${YELLOW}=== Package Status ===${NC}"
                echo ""
                local all_pkgs=(htop ncdu iotop nethogs vnstat nmap net-tools dnsutils
                                curl wget git nano vim unzip zip tree jq rsync sysstat
                                fail2ban ufw certbot tmux speedtest)
                printf "%-30s %s\n" "Package" "Status"
                printf "%-30s %s\n" "-------" "------"
                for pkg in "${all_pkgs[@]}"; do
                    if dpkg -s "$pkg" &>/dev/null || command -v "$pkg" &>/dev/null; then
                        printf "%-30s ${GREEN}%s${NC}\n" "$pkg" "installed"
                    else
                        printf "%-30s ${RED}%s${NC}\n" "$pkg" "not installed"
                    fi
                done
                pause
                ;;
            8) break ;;
            b|B) break ;;
            e|E) exit 0 ;;
            *) echo "Invalid option" ;;
        esac
    done
}

system_menu() {
    while true; do
        clear
        echo -e "${YELLOW}=== System Menu ===${NC}"
        echo "Tip: Press 'b' to go back, 'e' to exit"
        echo ""
        echo "1) Disk usage (df -h)"
        echo "2) Update system (apt)"
        echo "3) Failed systemd services"
        echo "4) Cron jobs"
        echo "5) Package installer"
        echo "6) Reboot system"
        echo "7) Back"

        read -p "Select: " choice

        case $choice in
            1)  df -h --total; pause ;;
            2)  sudo apt update && sudo apt upgrade -y; pause ;;
            3)  systemctl list-units --state=failed; pause ;;
            4)  crontab_menu ;;
            5)  package_installer_menu ;;
            6)  read -p "Reboot the system? (y/N): " confirm
                [[ "$confirm" =~ ^[yY]$ ]] && sudo reboot ;;
            7)  break ;;
            b|B) break ;;
            e|E) exit 0 ;;
            *)  echo "Invalid option";;
        esac
    done
}

docker_global_menu() {
    while true; do
        clear
        echo -e "${YELLOW}=== Docker Management ===${NC}"
        echo "Tip: Press 'b' to go back, 'e' to exit"
        echo ""
        echo "1) Docker stats (live)"
        echo "2) Docker stats (snapshot)"
        echo "3) Docker system df"
        echo "4) Restart Docker service"
        echo "5) Prune stopped containers"
        echo "6) Prune unused volumes"
        echo "7) Prune unused networks"
        echo "8) Full Docker system prune"
        echo "9) Manage Docker logs"
        echo "10) Back"

        read -p "Select: " choice

        case $choice in
            1)  docker stats ;;
            2)  docker stats --no-stream; pause ;;
            3)  docker system df -v; pause ;;
            4)  read -p "Restart Docker service? (y/N): " confirm
                [[ "$confirm" =~ ^[yY]$ ]] && sudo systemctl restart docker
                pause ;;
            5)  docker container prune; pause ;;
            6)  docker volume prune; pause ;;
            7)  docker network prune; pause ;;
            8)  echo -e "${RED}This removes ALL unused Docker data (images, containers, volumes, networks)!${NC}"
                read -p "Continue? (y/N): " confirm
                [[ "$confirm" =~ ^[yY]$ ]] && docker system prune -af --volumes
                pause ;;
            9)  manage_docker_logs ;;
            10) break ;;
            b|B) break ;;
            e|E) exit 0 ;;
            *)  echo "Invalid option" ;;
        esac
    done
}

network_menu() {
    while true; do
        clear
        echo -e "${YELLOW}=== Network Menu ===${NC}"
        echo "Tip: Press 'b' to go back, 'e' to exit"
        echo ""
        echo "1) List Docker networks"
        echo "2) Inspect a network"
        echo "3) List containers in a network"
        echo "4) Remove unused networks"
        echo "5) Show host routes"
        echo "6) Show iptables rules"
        echo "7) DNS Management"
        echo "8) Network Testing"
        echo "9) Back"

        read -p "Select: " choice

        case $choice in
            1) docker network ls; pause ;;
            2)
                mapfile -t nets < <(docker network ls --format '{{.Name}}')
                select net in "${nets[@]}" "Back"; do
                    [[ "$net" == "Back" || -z "$net" ]] && break
                    docker network inspect "$net"; pause; break
                done
                ;;
            3)
                mapfile -t nets < <(docker network ls --format '{{.Name}}')
                select net in "${nets[@]}" "Back"; do
                    [[ "$net" == "Back" || -z "$net" ]] && break
                    docker network inspect "$net" --format '{{range .Containers}}{{.Name}} ({{.IPv4Address}}){{"\n"}}{{end}}'
                    pause; break
                done
                ;;
            4) docker network prune; pause ;;
            5) ip route show; pause ;;
            6) sudo iptables -L -n --line-numbers 2>/dev/null; pause ;;
            7) dns_menu ;;
            8) network_test_menu ;;
            9) break ;;
            b|B) break ;;
            e|E) exit 0 ;;
            *) echo "Invalid option";;
        esac
    done
}

# Effective sshd value(s), including sshd_config.d drop-ins and defaults. Several ports are joined by spaces.
_sshd_value() {
    sudo mkdir -p /run/sshd   # missing while ssh is socket-activated; sshd -T and -t need it
    sudo sshd -T 2>/dev/null | awk -v k="$1" '$1 == k { printf "%s%s", sep, $2; sep = " " }'
}

# Put back the SSH setup saved by ssh_change_settings
_ssh_revert() {
    echo -e "${RED}Reverting SSH settings...${NC}"
    sudo systemctl stop "$SSH_REVERT_UNIT.timer" 2>/dev/null
    sudo bash "$1/revert.sh"
    echo -e "${YELLOW}Original SSH settings restored.${NC}"
    log_action "SSH config change reverted"
}

ssh_change_settings() {
    clear
    echo -e "${YELLOW}=== SSH Settings Wizard ===${NC}"
    echo ""

    if systemctl is-active --quiet "$SSH_REVERT_UNIT.timer"; then
        echo -e "${RED}An earlier unconfirmed SSH change is about to be reverted. Try again in 3 minutes.${NC}"
        pause; return
    fi

    local cur_port cur_maxtries cur_grace cur_maxsess
    cur_port=$(_sshd_value port)
    if [[ -z "$cur_port" ]]; then
        echo -e "${RED}Cannot read the SSH configuration:${NC}"
        sudo sshd -t
        pause; return
    fi
    cur_maxtries=$(_sshd_value maxauthtries)
    cur_grace=$(_sshd_value logingracetime)
    cur_maxsess=$(_sshd_value maxsessions)

    local new_port new_maxtries new_grace new_maxsess
    echo -e "  ${YELLOW}Port${NC}            : Port SSH listens on"
    read -p "  Port [$cur_port]: " new_port; new_port="${new_port:-$cur_port}"

    echo -e "  ${YELLOW}MaxAuthTries${NC}    : Max failed attempts before disconnect"
    read -p "  MaxAuthTries [$cur_maxtries]: " new_maxtries; new_maxtries="${new_maxtries:-$cur_maxtries}"

    echo -e "  ${YELLOW}LoginGraceTime${NC}  : Seconds allowed for auth after connect"
    read -p "  LoginGraceTime [$cur_grace]: " new_grace; new_grace="${new_grace:-$cur_grace}"

    echo -e "  ${YELLOW}MaxSessions${NC}     : Max simultaneous sessions per connection"
    read -p "  MaxSessions [$cur_maxsess]: " new_maxsess; new_maxsess="${new_maxsess:-$cur_maxsess}"

    if [[ ! "$new_port $new_maxtries $new_grace $new_maxsess" =~ ^[0-9]{1,5}(\ [0-9]{1,5})+$ ]]; then
        echo -e "${RED}All values must be numbers. Nothing was changed.${NC}"
        pause; return
    fi

    local p added_ports=()
    for p in $new_port; do
        if [[ ! "$p" =~ ^[1-9] || "$p" -gt 65535 ]]; then
            echo -e "${RED}Invalid port: $p${NC}"
            pause; return
        fi
        [[ " $cur_port " == *" $p "* ]] && continue
        if [[ -n "$(sudo ss -tlnH "sport = :$p")" ]]; then
            echo -e "${RED}Port $p is already used by another program.${NC}"
            pause; return
        fi
        added_ports+=("$p")
    done

    echo ""
    echo -e "${YELLOW}--- Summary ---${NC}"
    echo "  Port           : $new_port"
    echo "  MaxAuthTries   : $new_maxtries"
    echo "  LoginGraceTime : $new_grace"
    echo "  MaxSessions    : $new_maxsess"
    echo "---------------"
    read -p "Apply these settings? (y/N): " confirm
    [[ ! "$confirm" =~ ^[yY]$ ]] && { echo "Cancelled."; pause; return; }

    # Backup, plus a script that undoes everything below
    local backup_dir
    backup_dir="/etc/ssh/dockermenu-backup.$(date +%F-%H%M%S)"
    if ! { sudo mkdir -m 700 "$backup_dir" && sudo cp -a /etc/ssh/sshd_config "$backup_dir/"; }; then
        echo -e "${RED}Backup failed. Nothing was changed.${NC}"
        pause; return
    fi
    local conf_files=(/etc/ssh/sshd_config) f
    for f in /etc/ssh/sshd_config.d/*.conf; do
        [[ -f "$f" ]] && conf_files+=("$f")
    done
    [[ -d /etc/ssh/sshd_config.d ]] && sudo cp -a /etc/ssh/sshd_config.d "$backup_dir/"
    local socket_used=false
    systemctl is-enabled --quiet ssh.socket 2>/dev/null && socket_used=true
    {
        echo "cp -a '$backup_dir/sshd_config' /etc/ssh/sshd_config"
        echo "[ -d '$backup_dir/sshd_config.d' ] && cp -a '$backup_dir/sshd_config.d/.' /etc/ssh/sshd_config.d/"
        if $socket_used; then
            echo "systemctl disable --now ssh.service"
            echo "systemctl daemon-reload"
            echo "systemctl enable --now ssh.socket"
        else
            echo "systemctl restart ssh"
        fi
    } | sudo tee "$backup_dir/revert.sh" > /dev/null
    echo -e "${GREEN}Backup saved: $backup_dir${NC}"

    # sshd uses the first value it reads, so our block goes on top, before Include and Match.
    # Port is different: every Port line adds a listener, so the old ones are commented out.
    sudo sed -i '/^# BEGIN dockermenu$/,/^# END dockermenu$/d' /etc/ssh/sshd_config
    sudo sed -i -E 's/^[[:space:]]*Port[[:space:]=]/#&/I' "${conf_files[@]}"
    {
        echo "# BEGIN dockermenu"
        printf 'Port %s\n' $new_port
        echo "MaxAuthTries $new_maxtries"
        echo "LoginGraceTime $new_grace"
        echo "MaxSessions $new_maxsess"
        echo "# END dockermenu"
        sudo cat /etc/ssh/sshd_config
    } | sudo tee "$backup_dir/sshd_config.new" > /dev/null
    sudo cp "$backup_dir/sshd_config.new" /etc/ssh/sshd_config

    echo -e "${YELLOW}Running config syntax test (sshd -t)...${NC}"
    if ! sudo sshd -t; then
        echo -e "${RED}Config has errors!${NC}"
        _ssh_revert "$backup_dir"
        pause; return
    fi
    echo -e "${GREEN}Config syntax OK.${NC}"

    # Open new ports in the firewall before sshd moves to them
    if sudo ufw status 2>/dev/null | grep -q "^Status: active"; then
        for p in "${added_ports[@]}"; do
            if sudo ufw allow "$p/tcp" comment "SSH (dockermenu)" | grep -q "^Rule added"; then
                echo "ufw delete allow $p/tcp" | sudo tee -a "$backup_dir/revert.sh" > /dev/null
                echo -e "${GREEN}Firewall: port $p/tcp opened.${NC}"
            fi
        done
    fi

    # Undo automatically if the connection is lost before the new settings are confirmed
    if ! sudo systemd-run --quiet --collect --unit="$SSH_REVERT_UNIT" --on-active=180 \
            --timer-property=AccuracySec=1s /bin/bash "$backup_dir/revert.sh"; then
        echo -e "${RED}Could not schedule the automatic revert.${NC}"
        _ssh_revert "$backup_dir"
        pause; return
    fi

    if $socket_used; then
        echo -e "${YELLOW}Disabling ssh.socket, enabling ssh.service...${NC}"
        sudo systemctl disable --now ssh.socket
        sudo systemctl enable ssh.service
    fi
    sudo systemctl restart ssh
    sleep 1

    echo -e "${YELLOW}Active SSH listeners:${NC}"
    sudo ss -tlnp | grep ssh
    for p in $new_port; do
        if [[ -z "$(sudo ss -tlnH "sport = :$p")" ]]; then
            echo -e "${RED}SSH is not listening on port $p.${NC}"
            _ssh_revert "$backup_dir"
            pause; return
        fi
    done

    echo ""
    echo -e "${RED}IMPORTANT: Open ANOTHER terminal and test SSH login on port $new_port before confirming!${NC}"
    echo -e "${YELLOW}Without confirmation the old settings come back automatically in 3 minutes.${NC}"
    local ssh_test=""
    read -t 170 -p "Have you confirmed SSH login works from another terminal? (y/N): " ssh_test
    echo ""
    if [[ ! "$ssh_test" =~ ^[yY]$ ]]; then
        _ssh_revert "$backup_dir"
    elif sudo systemctl stop "$SSH_REVERT_UNIT.timer" 2>/dev/null; then
        log_action "SSH config changed - Port:$new_port MaxAuthTries:$new_maxtries LoginGraceTime:$new_grace MaxSessions:$new_maxsess"
        echo -e "${GREEN}SSH configuration applied successfully.${NC}"
        [[ ${#added_ports[@]} -gt 0 ]] && echo -e "${YELLOW}Firewall rules for the old port were kept. Delete them in the Firewall menu if unused.${NC}"
    else
        echo -e "${RED}Too late: the old settings were already restored.${NC}"
    fi
    pause
}

ssh_config_menu() {
    while true; do
        clear
        echo -e "${YELLOW}=== SSH Configuration ===${NC}"
        echo "Tip: Press 'b' to go back, 'e' to exit"
        local cur_port
        cur_port=$(_sshd_value port)
        echo -e "Current port: ${GREEN}${cur_port:-unknown}${NC}"
        echo ""
        echo "1) View current SSH config"
        echo "2) Change SSH settings (wizard)"
        echo "3) Test SSH config syntax (sshd -t)"
        echo "4) Restart SSH service"
        echo "5) Show active SSH listeners"
        echo "6) Back"

        read -p "Select: " choice
        case $choice in
            1) sudo grep -vE "^#|^$" /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null; pause ;;
            2) ssh_change_settings ;;
            3) sudo sshd -t && echo -e "${GREEN}Config OK${NC}" || echo -e "${RED}Config has errors!${NC}"; pause ;;
            4)
                read -p "Restart SSH service? (y/N): " confirm
                if [[ "$confirm" =~ ^[yY]$ ]]; then
                    sudo sshd -t && sudo systemctl restart ssh
                    sudo ss -tlnp | grep ssh
                fi
                pause ;;
            5) sudo ss -tlnp | grep ssh; pause ;;
            6) break ;;
            b|B) break ;;
            e|E) exit 0 ;;
            *) echo "Invalid option" ;;
        esac
    done
}

firewall_menu() {
    while true; do
        clear
        echo -e "${YELLOW}=== Firewall (UFW) ===${NC}"
        echo "Tip: Press 'b' to go back, 'e' to exit"
        local ufw_status
        ufw_status=$(sudo ufw status 2>/dev/null | head -1)
        echo -e "Status: ${GREEN}${ufw_status}${NC}"
        echo ""
        echo "1) Show full rules"
        echo "2) Enable UFW"
        echo "3) Disable UFW"
        echo "4) Allow a port/service"
        echo "5) Deny a port/service"
        echo "6) Delete a rule"
        echo "7) Fail2Ban Management"
        echo "8) Back"

        read -p "Select: " choice
        case $choice in
            1) sudo ufw status verbose; pause ;;
            2) sudo ufw enable; pause ;;
            3)
                read -p "Disable firewall? (y/N): " confirm
                [[ "$confirm" =~ ^[yY]$ ]] && sudo ufw disable
                pause ;;
            4)
                read -p "Port/service to ALLOW (e.g. 80, 443, ssh, 8080/tcp): " fw_port
                [[ -z "$fw_port" ]] && { pause; continue; }
                read -p "Comment/description: " fw_comment
                sudo ufw allow "$fw_port" comment "${fw_comment:-added by dockermenu}"
                log_action "firewall - allow $fw_port ($fw_comment)"
                pause ;;
            5)
                read -p "Port/service to DENY (e.g. 23, telnet): " fw_port
                [[ -z "$fw_port" ]] && { pause; continue; }
                read -p "Comment/description: " fw_comment
                sudo ufw deny "$fw_port" comment "${fw_comment:-added by dockermenu}"
                log_action "firewall - deny $fw_port ($fw_comment)"
                pause ;;
            6)
                sudo ufw status numbered
                echo ""
                read -p "Enter rule number to delete (0 to cancel): " rule_num
                if [[ "$rule_num" =~ ^[1-9][0-9]*$ ]]; then
                    echo "y" | sudo ufw delete "$rule_num"
                    log_action "firewall - deleted rule #$rule_num"
                fi
                pause ;;
            7)
                fail2ban_menu
                ;;
            8) break ;;
            b|B) break ;;
            e|E) exit 0 ;;
            *) echo "Invalid option" ;;
        esac
    done
}



dns_menu() {
    while true; do
        clear
        echo -e "${YELLOW}=== DNS Management ===${NC}"
        echo "Tip: Press 'b' to go back, 'e' to exit"
        echo ""
        echo "Current DNS Configuration:"
        echo "--------------------------"
        grep -E "^DNS=|^FallbackDNS=" /etc/systemd/resolved.conf 2>/dev/null || echo "No custom DNS configured"
        echo ""
        echo "1) Custom DNS (دریافت از کاربر)"
        echo "2) Public DNS (عمومی) - Google & Cloudflare"
        echo "   DNS=8.8.8.8 1.1.1.1"
        echo "   FallbackDNS=9.9.9.9"
        echo "3) Shecan (شکن)"
        echo "   DNS=178.22.122.100 185.51.200.2"
        echo "   FallbackDNS=8.8.8.8"
        echo "4) Infrastructure (زیرساخت)"
        echo "   DNS=217.218.127.127 217.218.155.155"
        echo "   FallbackDNS=8.8.8.8"
        echo "5) Reset to Default (DHCP)"
        echo "6) Back"

        read -p "Select: " choice
        case $choice in
            1)
                echo -e "${YELLOW}Enter primary DNS (e.g., 8.8.8.8):${NC}"
                read -p "Primary DNS: " primary_dns
                read -p "Secondary DNS (optional): " secondary_dns
                read -p "Fallback DNS (optional): " fallback_dns
                
                if [[ -z "$primary_dns" ]]; then
                    echo -e "${RED}Primary DNS cannot be empty${NC}"
                    pause; continue
                fi
                
                if [[ ! "$primary_dns$secondary_dns$fallback_dns" =~ ^[0-9a-fA-F.:]+$ ]]; then
                    echo -e "${RED}DNS servers must be IP addresses${NC}"
                    pause; continue
                fi
                
                _apply_dns "$primary_dns${secondary_dns:+ $secondary_dns}" "$fallback_dns" "Custom"
                ;;
            2)
                _apply_dns "8.8.8.8 1.1.1.1" "9.9.9.9" "Public DNS"
                ;;
            3)
                _apply_dns "178.22.122.100 185.51.200.2" "8.8.8.8" "Shecan"
                ;;
            4)
                _apply_dns "217.218.127.127 217.218.155.155" "8.8.8.8" "Infrastructure"
                ;;
            5)
                echo -e "${YELLOW}Resetting DNS to DHCP...${NC}"
                sudo sed -i "s/^DNS=.*/# DNS=/; s/^FallbackDNS=.*/# FallbackDNS=/" /etc/systemd/resolved.conf
                if sudo systemctl restart systemd-resolved; then
                    echo -e "${GREEN}DNS reset to DHCP defaults${NC}"
                    log_action "DNS reset to DHCP defaults"
                else
                    echo -e "${RED}✗ Could not restart systemd-resolved${NC}"
                fi
                pause
                ;;
            6) break ;;
            b|B) break ;;
            e|E) exit 0 ;;
            *) echo "Invalid option" ;;
        esac
    done
}

# Set DNS in resolved.conf. An empty fallback leaves the current FallbackDNS as it is.
_apply_dns() {
    local dns_servers="$1" fallback_dns="$2" preset_name="$3"
    local conf=/etc/systemd/resolved.conf setting

    if ! systemctl is-active --quiet systemd-resolved; then
        echo -e "${RED}systemd-resolved is not running on this server, so DNS cannot be set here.${NC}"
        pause; return
    fi

    echo -e "${YELLOW}Applying $preset_name DNS configuration...${NC}"

    if [[ -f "$conf" ]]; then
        sudo cp "$conf" "$conf.bak.$(date +%s)"
    fi
    grep -q '^\[Resolve\]' "$conf" 2>/dev/null || echo "[Resolve]" | sudo tee -a "$conf" > /dev/null

    for setting in "DNS=$dns_servers" ${fallback_dns:+"FallbackDNS=$fallback_dns"}; do
        if grep -q "^${setting%%=*}=" "$conf"; then
            sudo sed -i "s/^${setting%%=*}=.*/$setting/" "$conf"
        else
            sudo sed -i "/^\[Resolve\]/a $setting" "$conf"
        fi
    done

    if grep -qxF "DNS=$dns_servers" "$conf" && sudo systemctl restart systemd-resolved; then
        echo -e "${GREEN}✓ $preset_name DNS applied successfully${NC}"
        echo -e "${YELLOW}DNS Servers:${NC} $dns_servers"
        echo -e "${YELLOW}Fallback DNS:${NC} ${fallback_dns:-unchanged}"
        log_action "DNS changed to $preset_name: $dns_servers (Fallback: ${fallback_dns:-unchanged})"
    else
        echo -e "${RED}✗ Failed to apply $preset_name DNS${NC}"
    fi
    pause
}

network_test_menu() {
    while true; do
        clear
        echo -e "${YELLOW}=== Network Testing ===${NC}"
        echo "Tip: Press 'b' to go back, 'e' to exit"
        echo ""
        echo "1) Ping google.com (4 packets)"
        echo "2) DNS Lookup google.com"
        echo "3) DNS Lookup (current resolver)"
        echo "4) Network interface info (ip addr)"
        echo "5) Network routes"
        echo "6) Speed test (download test)"
        echo "7) Speedtest CLI (Ookla Speedtest)"
        echo "8) DNS servers being used (systemd-resolved)"
        echo "9) Back"

        read -p "Select: " choice
        case $choice in
            1)
                echo -e "${YELLOW}Pinging google.com...${NC}"
                ping -c 4 google.com
                pause
                ;;
            2)
                echo -e "${YELLOW}Performing DNS lookup for google.com...${NC}"
                nslookup google.com
                pause
                ;;
            3)
                echo -e "${YELLOW}Using host command for DNS lookup...${NC}"
                host google.com
                pause
                ;;
            4)
                echo -e "${YELLOW}Network Interfaces:${NC}"
                ip addr
                pause
                ;;
            5)
                echo -e "${YELLOW}Network Routes:${NC}"
                ip route
                pause
                ;;
            6)
                echo -e "${YELLOW}Testing network speed (downloading 10 MB from Cloudflare)...${NC}"
                curl -f -o /dev/null -sS --max-time 60 -w "%{speed_download} %{time_total}\n" "https://speed.cloudflare.com/__down?bytes=10000000" \
                    | awk '$1 > 0 { printf "Speed: %.1f Mbit/s\nTime: %.1f s\n", $1 * 8 / 1000000, $2 }'
                pause
                ;;
            7)
                if ! command -v speedtest &>/dev/null; then
                    echo -e "${RED}Speedtest CLI is not installed.${NC}"
                    read -p "Install Speedtest CLI now? (y/N): " confirm
                    if [[ "$confirm" =~ ^[yY]$ ]]; then
                        install_speedtest
                    else
                        echo -e "${RED}Speedtest CLI is required for this operation.${NC}"
                        pause
                        continue
                    fi
                fi
                echo -e "${YELLOW}Running Speedtest CLI...${NC}"
                echo -e "${YELLOW}This may take a minute...${NC}"
                speedtest
                pause
                ;;
            8)
                echo -e "${YELLOW}Current DNS Configuration:${NC}"
                resolvectl status --no-pager 2>/dev/null || systemd-resolve --status --no-pager
                pause
                ;;
            9) break ;;
            b|B) break ;;
            e|E) exit 0 ;;
            *) echo "Invalid option" ;;
        esac
    done
}

system_settings_menu() {
    while true; do
        clear
        echo -e "${YELLOW}=== System Settings ===${NC}"
        echo "Tip: Press 'b' to go back, 'e' to exit"
        local cur_tz cur_host
        cur_tz=$(timedatectl show --property=Timezone --value 2>/dev/null || cat /etc/timezone 2>/dev/null || echo "unknown")
        cur_host=$(hostname)
        echo -e "  Timezone : ${GREEN}$cur_tz${NC}"
        echo -e "  Hostname : ${GREEN}$cur_host${NC}"
        echo ""
        echo "1) Set timezone to Asia/Tehran"
        echo "2) Set custom timezone"
        echo "3) Change hostname"
        echo "4) Show full system info"
        echo "5) Back"

        read -p "Select: " choice
        case $choice in
            1)
                sudo timedatectl set-timezone Asia/Tehran
                echo -e "${GREEN}Timezone set to Asia/Tehran.${NC}"
                timedatectl
                log_action "timezone set to Asia/Tehran"
                pause ;;
            2)
                echo -e "${YELLOW}Examples: Europe/London, US/Eastern, UTC${NC}"
                read -p "Enter timezone: " tz_input
                if [[ -n "$tz_input" ]] && timedatectl list-timezones | grep -q "^${tz_input}$"; then
                    sudo timedatectl set-timezone "$tz_input"
                    echo -e "${GREEN}Timezone set to $tz_input.${NC}"
                    log_action "timezone set to $tz_input"
                else
                    echo -e "${RED}Invalid or empty timezone: '$tz_input'${NC}"
                fi
                pause ;;
            3)
                read -p "New hostname [$cur_host]: " new_hostname
                if [[ -n "$new_hostname" && "$new_hostname" != "$cur_host" ]]; then
                    sudo hostnamectl set-hostname "$new_hostname"
                    echo -e "${GREEN}Hostname changed to: $new_hostname${NC}"
                    log_action "hostname changed from $cur_host to $new_hostname"
                else
                    echo "No change."
                fi
                pause ;;
            4)
                echo -e "${YELLOW}--- hostnamectl ---${NC}"
                hostnamectl
                echo ""
                echo -e "${YELLOW}--- timedatectl ---${NC}"
                timedatectl
                pause ;;
            5) break ;;
            b|B) break ;;
            e|E) exit 0 ;;
            *) echo "Invalid option" ;;
        esac
    done
}

security_menu() {
    while true; do
        clear
        echo -e "${YELLOW}=== Security Menu ===${NC}"
        echo "Tip: Press 'b' to go back, 'e' to exit"
        echo ""
        echo "1) Firewall (UFW)"
        echo "2) SSH Configuration"
        echo "3) Fail2Ban Management"
        echo "4) CrowdSec metrics"
        echo "5) CrowdSec decisions"
        echo "6) CrowdSec - Apply ArvanCloud Whitelist"
        echo "7) Failed SSH logins (today)"
        echo "8) Security audit (containers)"
        echo "9) Back"

        read -p "Select: " choice
        case $choice in
            1) firewall_menu ;;
            2) ssh_config_menu ;;
            3) fail2ban_menu ;;
            4) if ! command -v cscli &>/dev/null; then
                    echo -e "${YELLOW}CrowdSec is not installed.${NC}"
                    read -p "Install CrowdSec now? (y/N): " confirm
                    [[ "$confirm" =~ ^[yY]$ ]] && install_crowdsec
               else
                    sudo cscli metrics; pause
               fi ;;
            5) if ! command -v cscli &>/dev/null; then
                    echo -e "${YELLOW}CrowdSec is not installed.${NC}"
                    read -p "Install CrowdSec now? (y/N): " confirm
                    [[ "$confirm" =~ ^[yY]$ ]] && install_crowdsec
               else
                    sudo cscli decisions list; pause
               fi ;;
            6) apply_arvan_whitelist ;;
            7) sudo journalctl -u ssh --since today | grep -i "failed\|invalid\|refused" | tail -30; pause ;;
            8) security_audit ;;
            9) break ;;
            b|B) break ;;
            e|E) exit 0 ;;
            *) echo "Invalid option" ;;
        esac
    done
}

backup_menu() {
    while true; do
        clear
        echo -e "${YELLOW}=== Backup & Restore ===${NC}"
        echo "Tip: Press 'b' to go back, 'e' to exit"
        echo ""
        echo "1) Backup compose files (all projects)"
        echo "2) Backup Docker volumes"
        echo "3) Database backup (pg/mysql/mongo)"
        echo "4) Restore compose files"
        echo "5) Restore a Docker volume"
        echo "6) Restore a database"
        echo "7) Schedule a daily backup"
        echo "8) Upload backups to S3"
        echo "9) Back"

        read -p "Select: " choice
        case $choice in
            1)  backup_compose_files; pause ;;
            2)  backup_docker_volumes ;;
            3)  db_backup_menu ;;
            4)  restore_compose_files ;;
            5)  restore_docker_volume ;;
            6)  db_restore_menu ;;
            7)  backup_schedule_menu ;;
            8)  s3_setup_menu ;;
            9)  break ;;
            b|B) break ;;
            e|E) exit 0 ;;
            *) echo "Invalid option" ;;
        esac
    done
}

main_menu() {
    while true; do
        clear
        echo -e "${GREEN}Docker Server Manager${NC}"
        echo "---------------------------------"
        echo -e "${YELLOW}Repository:${NC} https://github.com/${GITHUB_REPO}"
        echo -e "${YELLOW}Version:${NC} ${CURRENT_VERSION}"

        # Check for update and show banner if available
        local update_status
        update_status=$(get_update_status)
        local UPDATE_AVAILABLE=false
        local remote_ver=""
        if [[ "$update_status" == available* ]]; then
            remote_ver="${update_status#available }"
            UPDATE_AVAILABLE=true
            echo -e "${CYAN}╔══════════════════════════════════════════╗${NC}"
            echo -e "${CYAN}║  🆕 نسخه جدید: ${GREEN}v${remote_ver}${CYAN} — برای بروزرسانی 'u' بزنید ║${NC}"
            echo -e "${CYAN}╚══════════════════════════════════════════╝${NC}"
        fi
        echo ""

        # Display System Information
        IFS='|' read -r os_info ip_addr firewall_status docker_status crowdsec_status < <(get_system_info)
        echo -e "${YELLOW}System Information:${NC}"
        echo -e "  OS:        $os_info"
        echo -e "  IP:        $ip_addr"
        echo -e "  Firewall:  $firewall_status"
        echo -e "  Docker:    $docker_status"
        echo -e "  CrowdSec:  $crowdsec_status"
        echo ""
        if $UPDATE_AVAILABLE; then
            echo -e "Tip: Press 'e' to exit | ${CYAN}'u' to update to v${remote_ver}${NC}"
        else
            echo "Tip: Press 'e' to exit"
        fi
        echo ""

        mapfile -t projects < <(get_projects)
        i=1
        for proj in "${projects[@]}"; do
            echo "$i) $(basename "$proj")"
            ((i++))
        done

        echo "$i) Monitoring"
        ((i++))
        echo "$i) Docker Management"
        ((i++))
        echo "$i) Backup & Restore"
        ((i++))
        echo "$i) Network"
        ((i++))
        echo "$i) Security"
        ((i++))
        echo "$i) System"
        ((i++))
        echo "$i) Settings"
        ((i++))
        if $UPDATE_AVAILABLE; then
            echo -e "${CYAN}$i) 🆕 Update dockermenu  →  v${remote_ver} available  [u]${NC}"
        else
            echo "$i) Update dockermenu"
        fi
        ((i++))
        echo "$i) Exit"

        read -p "Select: " choice

        # 'u' hotkey for update when available
        if [[ "$choice" =~ ^[uU]$ ]]; then
            self_update
            continue
        fi

        if [[ "$choice" =~ ^[eE]$ ]]; then
            exit 0
        fi

        # Only plain numbers may reach the arithmetic comparisons below
        [[ "$choice" =~ ^[0-9]{1,4}$ ]] && choice=$((10#$choice)) || choice=0

        local proj_count=${#projects[@]}
        if [[ $choice -ge 1 && $choice -le $proj_count ]]; then
            project_menu "${projects[$((choice-1))]}"
        elif [[ $choice -eq $((proj_count+1)) ]]; then
            monitoring_menu
        elif [[ $choice -eq $((proj_count+2)) ]]; then
            docker_global_menu
        elif [[ $choice -eq $((proj_count+3)) ]]; then
            backup_menu
        elif [[ $choice -eq $((proj_count+4)) ]]; then
            network_menu
        elif [[ $choice -eq $((proj_count+5)) ]]; then
            security_menu
        elif [[ $choice -eq $((proj_count+6)) ]]; then
            system_menu
        elif [[ $choice -eq $((proj_count+7)) ]]; then
            system_settings_menu
        elif [[ $choice -eq $((proj_count+8)) ]]; then
            self_update
        elif [[ $choice -eq $((proj_count+9)) ]]; then
            exit 0
        else
            echo "Invalid option"
            sleep 1
        fi
    done
}


if [[ $# -eq 0 ]]; then
    check_requirements
    check_update_async
    main_menu
elif [[ "$*" =~ ^backup\ --all(\ --keep\ [1-9][0-9]*)?$ ]]; then
    trap - SIGINT
    PATH="$PATH:/usr/local/bin:/snap/bin"    # cron only has /usr/bin:/bin
    [[ -t 1 ]] || RED="" GREEN="" YELLOW="" NC=""
    check_requirements batch
    backup_all "$4"
else
    echo "Usage: dockermenu                           open the menu" >&2
    echo "       dockermenu backup --all [--keep N]   back up compose files, databases and volumes;" >&2
    echo "                                            with --keep, remove all but the last N backups of each" >&2
    exit 2
fi
