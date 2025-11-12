#!/bin/bash

###############################################################################
# VPC Cleanup Script - Complete Network Teardown
# Safely removes all VPC resources, namespaces, bridges, and firewall rules
###############################################################################

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Configuration
STATE_DIR="${STATE_DIR:-/var/lib/vpcctl}"
LOG_FILE="${LOG_FILE:-/var/log/vpcctl-cleanup.log}"
BACKUP_DIR="/var/lib/vpcctl/backups"
FORCE_MODE=false
DRY_RUN=false
VERBOSE=false

###############################################################################
# Utility Functions
###############################################################################

log() {
    local level=$1
    shift
    local message="$@"
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo "[${timestamp}] [${level}] ${message}" >> "${LOG_FILE}"
}

info() {
    echo -e "${BLUE}[INFO]${NC} $@"
    log "INFO" "$@"
}

success() {
    echo -e "${GREEN}[SUCCESS]${NC} $@"
    log "SUCCESS" "$@"
}

warn() {
    echo -e "${YELLOW}[WARN]${NC} $@"
    log "WARN" "$@"
}

error() {
    echo -e "${RED}[ERROR]${NC} $@" >&2
    log "ERROR" "$@"
}

verbose() {
    if [[ "${VERBOSE}" == "true" ]]; then
        echo -e "${CYAN}[DEBUG]${NC} $@"
        log "DEBUG" "$@"
    fi
}

check_root() {
    if [[ $EUID -ne 0 ]]; then
        error "This script must be run as root"
        exit 1
    fi
}

confirm_action() {
    local message=$1
    if [[ "${FORCE_MODE}" == "true" ]]; then
        return 0
    fi
    
    echo -e "${YELLOW}WARNING:${NC} ${message}"
    read -p "Are you sure you want to continue? (yes/NO): " -r
    echo
    if [[ ! $REPLY =~ ^[Yy][Ee][Ss]$ ]]; then
        info "Operation cancelled by user"
        exit 0
    fi
}

###############################################################################
# Backup Functions
###############################################################################

backup_state() {
    info "Creating backup of current state..."
    
    mkdir -p "${BACKUP_DIR}"
    local backup_file="${BACKUP_DIR}/vpc-state-$(date +%Y%m%d-%H%M%S).tar.gz"
    
    if [[ -d "${STATE_DIR}" ]]; then
        tar -czf "${backup_file}" -C "$(dirname ${STATE_DIR})" "$(basename ${STATE_DIR})" 2>/dev/null || true
        
        if [[ -f "${backup_file}" ]]; then
            success "State backed up to: ${backup_file}"
        else
            warn "Failed to create backup"
        fi
    else
        verbose "No state directory to backup"
    fi
    
    # Backup current network configuration
    local net_backup="${BACKUP_DIR}/network-config-$(date +%Y%m%d-%H%M%S).txt"
    {
        echo "=== IP Links ==="
        ip link show
        echo ""
        echo "=== IP Addresses ==="
        ip addr show
        echo ""
        echo "=== IP Routes ==="
        ip route show
        echo ""
        echo "=== Network Namespaces ==="
        ip netns list
        echo ""
        echo "=== iptables NAT Rules ==="
        iptables -t nat -L -n -v
        echo ""
        echo "=== iptables Filter Rules ==="
        iptables -L -n -v
    } > "${net_backup}" 2>&1
    
    success "Network configuration backed up to: ${net_backup}"
}

###############################################################################
# Resource Discovery
###############################################################################

discover_resources() {
    info "Discovering VPC resources..."
    
    # Discover VPC-related namespaces
    NAMESPACES=($(ip netns list 2>/dev/null | grep -E "ns-.*" | awk '{print $1}' || true))
    
    # Discover VPC bridges
    BRIDGES=($(ip link show type bridge 2>/dev/null | grep -E "br-.*" | awk -F': ' '{print $2}' | awk '{print $1}' || true))
    
    # Discover veth pairs
    VETHS=($(ip link show type veth 2>/dev/null | grep -E "(veth-|peer-)" | awk -F': ' '{print $2}' | awk '{print $1}' || true))
    
    # Discover VPC-related processes
    VPC_PIDS=($(ps aux | grep -E "(ns-.*-.*|vpcctl)" | grep -v grep | awk '{print $2}' || true))
    
    # Count resources
    local ns_count=${#NAMESPACES[@]}
    local br_count=${#BRIDGES[@]}
    local veth_count=${#VETHS[@]}
    local pid_count=${#VPC_PIDS[@]}
    
    echo ""
    echo -e "${CYAN}=== Resource Discovery Summary ===${NC}"
    echo "  Network Namespaces: ${ns_count}"
    echo "  Bridge Interfaces: ${br_count}"
    echo "  Veth Interfaces: ${veth_count}"
    echo "  Running Processes: ${pid_count}"
    echo ""
    
    if [[ "${VERBOSE}" == "true" ]]; then
        if [[ ${ns_count} -gt 0 ]]; then
            echo "Namespaces:"
            printf '  - %s\n' "${NAMESPACES[@]}"
        fi
        
        if [[ ${br_count} -gt 0 ]]; then
            echo "Bridges:"
            printf '  - %s\n' "${BRIDGES[@]}"
        fi
        
        if [[ ${veth_count} -gt 0 ]]; then
            echo "Veth Pairs:"
            printf '  - %s\n' "${VETHS[@]}"
        fi
        echo ""
    fi
}

###############################################################################
# Cleanup Functions
###############################################################################

stop_applications() {
    info "Stopping VPC applications..."
    
    local stopped=0
    
    # Stop processes by PID files
    for pid_file in /tmp/vpcctl-*.pid; do
        if [[ -f "${pid_file}" ]]; then
            local pid=$(cat "${pid_file}" 2>/dev/null || echo "")
            if [[ -n "${pid}" ]] && kill -0 "${pid}" 2>/dev/null; then
                if [[ "${DRY_RUN}" == "false" ]]; then
                    verbose "Stopping process ${pid} from ${pid_file}"
                    kill -TERM "${pid}" 2>/dev/null || true
                    sleep 1
                    kill -KILL "${pid}" 2>/dev/null || true
                    rm -f "${pid_file}"
                    stopped=$((stopped + 1))
                else
                    echo "[DRY RUN] Would stop process ${pid}"
                fi
            else
                rm -f "${pid_file}"
            fi
        fi
    done
    
    # Stop any Python HTTP servers in namespaces
    for pid in "${VPC_PIDS[@]}"; do
        if [[ -n "${pid}" ]]; then
            if [[ "${DRY_RUN}" == "false" ]]; then
                verbose "Killing process ${pid}"
                kill -TERM "${pid}" 2>/dev/null || true
                stopped=$((stopped + 1))
            else
                echo "[DRY RUN] Would kill process ${pid}"
            fi
        fi
    done
    
    if [[ ${stopped} -gt 0 ]]; then
        success "Stopped ${stopped} application(s)"
    else
        verbose "No applications to stop"
    fi
}

cleanup_namespaces() {
    info "Cleaning up network namespaces..."
    
    local cleaned=0
    
    for ns in "${NAMESPACES[@]}"; do
        if [[ -n "${ns}" ]]; then
            verbose "Deleting namespace: ${ns}"
            
            if [[ "${DRY_RUN}" == "false" ]]; then
                # Clean up iptables rules inside namespace first
                ip netns exec "${ns}" iptables -F 2>/dev/null || true
                ip netns exec "${ns}" iptables -X 2>/dev/null || true
                ip netns exec "${ns}" iptables -t nat -F 2>/dev/null || true
                ip netns exec "${ns}" iptables -t nat -X 2>/dev/null || true
                
                # Delete the namespace
                ip netns del "${ns}" 2>/dev/null || warn "Failed to delete namespace ${ns}"
                cleaned=$((cleaned + 1))
            else
                echo "[DRY RUN] Would delete namespace: ${ns}"
            fi
        fi
    done
    
    # Catch any remaining namespaces
    if [[ "${DRY_RUN}" == "false" ]]; then
        ip -all netns delete 2>/dev/null || true
    fi
    
    if [[ ${cleaned} -gt 0 ]]; then
        success "Cleaned up ${cleaned} namespace(s)"
    else
        verbose "No namespaces to clean up"
    fi
}

cleanup_bridges() {
    info "Cleaning up bridge interfaces..."
    
    local cleaned=0
    
    for bridge in "${BRIDGES[@]}"; do
        if [[ -n "${bridge}" ]]; then
            verbose "Deleting bridge: ${bridge}"
            
            if [[ "${DRY_RUN}" == "false" ]]; then
                # Bring down the bridge
                ip link set "${bridge}" down 2>/dev/null || true
                
                # Remove all attached interfaces
                for iface in $(bridge link show | grep "master ${bridge}" | awk '{print $2}' | cut -d@ -f1); do
                    verbose "Detaching ${iface} from ${bridge}"
                    ip link set "${iface}" nomaster 2>/dev/null || true
                done
                
                # Delete the bridge
                ip link del "${bridge}" 2>/dev/null || warn "Failed to delete bridge ${bridge}"
                cleaned=$((cleaned + 1))
            else
                echo "[DRY RUN] Would delete bridge: ${bridge}"
            fi
        fi
    done
    
    if [[ ${cleaned} -gt 0 ]]; then
        success "Cleaned up ${cleaned} bridge(s)"
    else
        verbose "No bridges to clean up"
    fi
}

cleanup_veth_pairs() {
    info "Cleaning up veth pairs..."
    
    local cleaned=0
    
    for veth in "${VETHS[@]}"; do
        if [[ -n "${veth}" ]]; then
            # Check if interface still exists
            if ip link show "${veth}" &>/dev/null; then
                verbose "Deleting veth: ${veth}"
                
                if [[ "${DRY_RUN}" == "false" ]]; then
                    ip link del "${veth}" 2>/dev/null || warn "Failed to delete veth ${veth}"
                    cleaned=$((cleaned + 1))
                else
                    echo "[DRY RUN] Would delete veth: ${veth}"
                fi
            fi
        fi
    done
    
    if [[ ${cleaned} -gt 0 ]]; then
        success "Cleaned up ${cleaned} veth pair(s)"
    else
        verbose "No veth pairs to clean up"
    fi
}

cleanup_iptables() {
    info "Cleaning up iptables rules..."
    
    if [[ "${DRY_RUN}" == "false" ]]; then
        # Flush VPC-related NAT rules
        verbose "Flushing NAT POSTROUTING chain"
        local nat_rules=$(iptables -t nat -L POSTROUTING -n --line-numbers | grep -E "10\.[0-9]+\.[0-9]+\.[0-9]+" | awk '{print $1}' | sort -rn)
        for rule_num in ${nat_rules}; do
            iptables -t nat -D POSTROUTING ${rule_num} 2>/dev/null || true
        done
        
        # Flush VPC-related FORWARD rules
        verbose "Flushing FORWARD chain"
        local fwd_rules=$(iptables -L FORWARD -n --line-numbers | grep -E "(br-|10\.[0-9]+)" | awk '{print $1}' | sort -rn)
        for rule_num in ${fwd_rules}; do
            iptables -D FORWARD ${rule_num} 2>/dev/null || true
        done
        
        success "iptables rules cleaned up"
    else
        echo "[DRY RUN] Would clean up iptables rules"
    fi
}

cleanup_state_files() {
    info "Cleaning up state files..."
    
    if [[ "${DRY_RUN}" == "false" ]]; then
        if [[ -d "${STATE_DIR}" ]]; then
            local file_count=$(find "${STATE_DIR}" -name "*.json" | wc -l)
            rm -f "${STATE_DIR}"/*.json 2>/dev/null || true
            success "Removed ${file_count} state file(s)"
        else
            verbose "No state directory found"
        fi
        
        # Clean up temporary files
        rm -f /tmp/vpcctl-*.pid 2>/dev/null || true
        rm -f /tmp/web-security-policy.json 2>/dev/null || true
    else
        echo "[DRY RUN] Would remove state files from ${STATE_DIR}"
    fi
}

verify_cleanup() {
    info "Verifying cleanup..."
    
    local issues=0
    
    # Check for remaining namespaces
    local remaining_ns=$(ip netns list 2>/dev/null | grep -E "ns-.*" | wc -l)
    if [[ ${remaining_ns} -gt 0 ]]; then
        warn "Found ${remaining_ns} remaining namespace(s)"
        ip netns list | grep -E "ns-.*" | sed 's/^/  - /'
        issues=$((issues + 1))
    else
        success "✓ All namespaces removed"
    fi
    
    # Check for remaining bridges
    local remaining_br=$(ip link show type bridge 2>/dev/null | grep -E "br-.*" | wc -l)
    if [[ ${remaining_br} -gt 0 ]]; then
        warn "Found ${remaining_br} remaining bridge(s)"
        ip link show type bridge | grep -E "br-.*" | sed 's/^/  - /'
        issues=$((issues + 1))
    else
        success "✓ All bridges removed"
    fi
    
    # Check for remaining veth pairs
    local remaining_veth=$(ip link show type veth 2>/dev/null | grep -E "(veth-|peer-)" | wc -l)
    if [[ ${remaining_veth} -gt 0 ]]; then
        warn "Found ${remaining_veth} remaining veth pair(s)"
        ip link show type veth | grep -E "(veth-|peer-)" | sed 's/^/  - /'
        issues=$((issues + 1))
    else
        success "✓ All veth pairs removed"
    fi
    
    echo ""
    if [[ ${issues} -eq 0 ]]; then
        success "All resources cleaned up successfully!"
        return 0
    else
        warn "Cleanup completed with ${issues} issue(s)"
        return 1
    fi
}

###############################################################################
# Main Cleanup Orchestration
###############################################################################

show_usage() {
    cat <<EOF
Usage: $(basename $0) [OPTIONS]

Complete teardown of all VPC resources including namespaces, bridges, 
veth pairs, iptables rules, and state files.

Options:
  -f, --force          Skip confirmation prompts
  -d, --dry-run        Show what would be deleted without actually deleting
  -v, --verbose        Show detailed output
  -b, --no-backup      Skip backup creation
  -h, --help           Show this help message

Examples:
  # Interactive cleanup with backup
  sudo $(basename $0)
  
  # Force cleanup without prompts
  sudo $(basename $0) --force
  
  # Dry run to see what would be deleted
  sudo $(basename $0) --dry-run --verbose
  
  # Quick cleanup without backup
  sudo $(basename $0) --force --no-backup

EOF
}

main() {
    local CREATE_BACKUP=true
    
    # Parse command-line arguments
    while [[ $# -gt 0 ]]; do
        case $1 in
            -f|--force)
                FORCE_MODE=true
                shift
                ;;
            -d|--dry-run)
                DRY_RUN=true
                shift
                ;;
            -v|--verbose)
                VERBOSE=true
                shift
                ;;
            -b|--no-backup)
                CREATE_BACKUP=false
                shift
                ;;
            -h|--help)
                show_usage
                exit 0
                ;;
            *)
                error "Unknown option: $1"
                show_usage
                exit 1
                ;;
        esac
    done
    
    check_root
    
    # Show header
    echo ""
    echo -e "${CYAN}╔════════════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║                                                ║${NC}"
    echo -e "${CYAN}║      VPC Complete Cleanup & Teardown           ║${NC}"
    echo -e "${CYAN}║                                                ║${NC}"
    echo -e "${CYAN}╚════════════════════════════════════════════════╝${NC}"
    echo ""
    
    if [[ "${DRY_RUN}" == "true" ]]; then
        warn "DRY RUN MODE - No changes will be made"
        echo ""
    fi
    
    # Discover resources
    discover_resources
    
    # Check if there's anything to clean
    if [[ ${#NAMESPACES[@]} -eq 0 ]] && [[ ${#BRIDGES[@]} -eq 0 ]] && [[ ${#VETHS[@]} -eq 0 ]]; then
        info "No VPC resources found. System is already clean."
        exit 0
    fi
    
    # Confirm deletion
    if [[ "${DRY_RUN}" == "false" ]]; then
        confirm_action "This will delete ALL VPC resources permanently!"
    fi
    
    # Create backup
    if [[ "${CREATE_BACKUP}" == "true" ]] && [[ "${DRY_RUN}" == "false" ]]; then
        backup_state
        echo ""
    fi
    
    # Execute cleanup steps
    info "Starting cleanup process..."
    echo ""
    
    stop_applications
    cleanup_namespaces
    cleanup_bridges
    cleanup_veth_pairs
    cleanup_iptables
    cleanup_state_files
    
    echo ""
    
    # Verify cleanup
    if [[ "${DRY_RUN}" == "false" ]]; then
        verify_cleanup
    else
        info "Dry run completed - no changes were made"
    fi
    
    echo ""
    info "Cleanup process finished"
    info "Log file: ${LOG_FILE}"
    
    if [[ "${CREATE_BACKUP}" == "true" ]] && [[ "${DRY_RUN}" == "false" ]]; then
        info "Backups saved to: ${BACKUP_DIR}"
    fi
    
    echo ""
}

# Run main function
main "$@"