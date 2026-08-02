#!/bin/bash

# where backups are stored
BACKUP_DIR="${HOME}/backups"

# Log file to be maintained
LOG_FILE="${BACKUP_DIR}/activity.log"

mkdir -p "$BACKUP_DIR"
touch "$LOG_FILE"

# print status messages using each functions first argument supplied
info() { echo "[INFO] $1"; }
ok() { echo "[OK] $1"; }
warn() { echo "[WARN] $1"; }
error() { echo "[FAIL] $1"; }

# Appends a timestamped line to LOG_FILE. Called after every backup, restore, delete
logging_file() {
        local action="$1"
        local details="$2"
        local timestamp=$(date +"%Y-%m-%d %H:%M:%S")
        echo "[$timestamp] $action: $details" >>"$LOG_FILE"
}

# show_disk_space <path>
# Prints filesystem usage for the given path.
show_disk_space() {
        local path="$1"
        info "Disk space at '$path':"
        df -h "$path"
}

# Compares source size to destination free space using `du` and `df`. Warns and asks for
# confirmation if the backup might not fit; does not hard-block.
check_space_sufficient() {
        local src_dir="$1"
        local dest_dir="$2"
        local required_space=$(du -sk "$src_dir" 2>/dev/null | cut -f1)
        local available_space=$(df -k --output=avail "$dest_dir" 2>/dev/null | tail -n1 | tr -d ' ')

        if [[ -z "$required_space" || -z "$available_space" ]]; then
                warn "Could not determine disk usage — proceeding without a space check."
                return 0
        fi

        if ((required_space > available_space)); then
                warn "Source is roughly $((required_space / 1024)) MB; only around $((available_space / 1024)) MB free at destination."
                read -rp "Continue anyway? (y/n): " confirm
                if [[ "$confirm" =~ ^[Yy]$ ]]; then
                        return 0
                else
                        return 1
                fi
        fi
        return 0
}

# backup function
create_backup() {
        read -rp "Enter directory to back up: " target_dir
        target_dir="${target_dir/#\~/$HOME}" # expand ~ to HOME if target dir starts with ~
        target_dir="${target_dir%/}"         # removes the shortest match of / from the end of the string.

        # check if string length is 0/not entered
        if [[ -z "$target_dir" ]]; then
                error "No directory entered."
                return
        fi

        # check if target dir is directory and exists
        if [[ ! -d "$target_dir" ]]; then
                error "'$target_dir' is not a valid directory."
                logging_file "BACKUP_FAILED" "missing source directory: $target_dir"
                return
        fi

        show_disk_space "$BACKUP_DIR"
        # check if space is sufficient, otherwise output message
        check_space_sufficient "$target_dir" "$BACKUP_DIR" || {
                warn "Backup cancelled."
                return
        }

        echo "Backup type:"
        echo "  1) Compressed archive (.tar.gz)"
        echo "  2) Plain folder copy"
        read -rp "Choose [1-2]: " backup_type

        local base_name timestamp backup_name backup_path
        base_name=$(basename "$target_dir")
        timestamp=$(date +"%Y%m%d_%H%M%S")

        case "$backup_type" in
        1)
                backup_name="${base_name}_${timestamp}.tar.gz"
                backup_path="${BACKUP_DIR}/${backup_name}"
                info "Creating compressed backup: $backup_name"
                # change to directory before performing any operations
                if tar -czf "$backup_path" -C "$(dirname "$target_dir")" "$base_name"; then
                        ok "Backup created: $backup_path"
                        logging_file "BACKUP_CREATED" "source=$target_dir type=tar.gz dest=$backup_path"
                else
                        error "Backup failed."
                        logging_file "BACKUP_FAILED" "source=$target_dir type=tar.gz"
                fi
                ;;
        2)
                backup_name="${base_name}_${timestamp}"
                backup_path="${BACKUP_DIR}/${backup_name}"
                info "Creating folder backup: $backup_name"
                if cp -r "$target_dir" "$backup_path"; then
                        ok "Backup created: $backup_path"
                        logging_file "BACKUP_CREATED" "source=$target_dir type=folder dest=$backup_path"
                else
                        error "Backup failed."
                        logging_file "BACKUP_FAILED" "source=$target_dir type=folder"
                fi
                ;;
        *)
                error "Invalid choice — backup cancelled."
                ;;
        esac
}

# outputs list of all backups with backup names in BACKUP_DIR sorted alphabetically
list_backups() {
        # looks for direct children with tar.gz or normal file backups in backup_dir
        # find ... | sort ... prints each matching path followed by a null byte (\0) instead of a newline
        #
        #
        BACKUPS=()
        while IFS= read -r -d '' entry; do
                BACKUPS+=("$(basename "$entry")")
        done < <(find "$BACKUP_DIR" -mindepth 1 -maxdepth 1 \( -name "*.tar.gz" -o -type d \) -print0 | sort -z)
}

# function to view backup history
view_backup_history() {
        list_backups
        if [[ ${#BACKUPS[@]} -eq 0 ]]; then
                warn "No backups found in $BACKUP_DIR"
                return
        fi
        info "Available backups:"
        local i=1 full_path size mtime
        for b in "${BACKUPS[@]}"; do
                full_path="${BACKUP_DIR}/${b}"
                size=$(du -sh "$full_path" 2>/dev/null | cut -f1)
                mtime=$(date -r "$full_path" +"%Y-%m-%d %H:%M:%S")
                printf "  %2d) %-55s %8s  %s\n" "$i" "$b" "$size" "$mtime"
                ((i++))
        done
}

# Shows history, prompts for a number, and sets SELECTED_BACKUP.
# Returns 1 (and clears SELECTED_BACKUP) on empty list, cancel, or bad input.
select_backup() {
        list_backups
        if [[ ${#BACKUPS[@]} -eq 0 ]]; then
                warn "No backups available."
                SELECTED_BACKUP=""
                return 1
        fi
        view_backup_history
        read -rp "Enter backup number (or 0 to cancel): " choice
        if ! [[ "$choice" =~ ^[0-9]+$ ]] || ((choice == 0)) || ((choice > ${#BACKUPS[@]})); then
                warn "Cancelled or invalid selection."
                SELECTED_BACKUP=""
                return 1
        fi
        SELECTED_BACKUP="${BACKUPS[$((choice - 1))]}"
        return 0
}

# Function to restore a backup
restore_backup() {
        select_backup || return
        local backup_path="${BACKUP_DIR}/${SELECTED_BACKUP}"

        if [[ ! -e "$backup_path" ]]; then
                error "Backup no longer exists on disk: $backup_path"
                logging_file "RESTORE_FAILED" "missing backup: $SELECTED_BACKUP"
                return
        fi

        read -rp "Restore destination [default: ${HOME}/restored]: " dest_dir
        dest_dir="${dest_dir/#\~/$HOME}"
        dest_dir="${dest_dir:-${HOME}/restored}"
        dest_dir="${dest_dir%/}"

        mkdir -p "$dest_dir"
        show_disk_space "$dest_dir"

        if [[ "$SELECTED_BACKUP" == *.tar.gz ]]; then
                info "Extracting $SELECTED_BACKUP into $dest_dir"
                if tar -xzf "$backup_path" -C "$dest_dir"; then
                        ok "Restored to $dest_dir"
                        logging_file "RESTORE_SUCCESS" "backup=$SELECTED_BACKUP dest=$dest_dir"
                else
                        error "Restore failed."
                        logging_file "RESTORE_FAILED" "backup=$SELECTED_BACKUP dest=$dest_dir"
                fi
        else
                info "Copying $SELECTED_BACKUP into $dest_dir"
                if cp -r "$backup_path" "$dest_dir/"; then
                        ok "Restored to $dest_dir/$SELECTED_BACKUP"
                        logging_file "RESTORE_SUCCESS" "backup=$SELECTED_BACKUP dest=$dest_dir"
                else
                        error "Restore failed."
                        logging_file "RESTORE_FAILED" "backup=$SELECTED_BACKUP dest=$dest_dir"
                fi
        fi
}

# Function to delete a backup
delete_backup() {
        select_backup || return
        local backup_path="${BACKUP_DIR}/${SELECTED_BACKUP}"

        read -rp "Really delete '$SELECTED_BACKUP'? This cannot be undone. (y/n): " confirm
        if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
                info "Deletion cancelled."
                return
        fi

        if rm -rf "$backup_path"; then
                ok "Deleted: $SELECTED_BACKUP"
                logging_file "BACKUP_DELETED" "$SELECTED_BACKUP"
        else
                error "Failed to delete: $SELECTED_BACKUP"
                logging_file "DELETE_FAILED" "$SELECTED_BACKUP"
        fi
}

# Function to view or clear the log.
view_or_clear_log() {
        echo "1) View log"
        echo "2) Clear log"
        echo "0) Cancel"
        read -rp "Choose [0-2]: " choice
        case "$choice" in
        1)
                # -s checks if file exists with size > 0
                if [[ -s "$LOG_FILE" ]]; then
                        cat "$LOG_FILE"
                        echo "--------------------------------------------------"
                else
                        info "Log is empty."
                fi
                ;;
        2)
                read -rp "Clear the entire log? (y/n): " confirm
                if [[ "$confirm" =~ ^[Yy]$ ]]; then
                        : >"$LOG_FILE" # truncating a file to zero bytes without deleting and recreating it.
                        # open the file, truncate it to empty, write nothing, close it.
                        ok "Log cleared."
                        logging_file "LOG_CLEARED" "by user"
                else
                        info "Cancelled."
                fi
                ;;
        0) return ;;
        *) warn "Invalid choice." ;;
        esac
}

main_menu() {
        while true; do
                echo ""
                echo "Linux File Backup and Recovery Manager Menu"
                echo "=================================================="
                echo ""
                echo " 1) Create a backup"
                echo " 2) Restore a backup"
                echo " 3) View backup history"
                echo " 4) Delete an existing backup"
                echo " 5) View or clear the activity log"
                echo " 6) Exit"
                echo "--------------------------------------------------"
                read -rp "Select an option [1-6]: " choice

                case "$choice" in
                1)
                        create_backup
                        ;;
                2)
                        restore_backup
                        ;;
                3)
                        view_backup_history
                        ;;
                4)
                        delete_backup
                        ;;
                5)
                        view_or_clear_log
                        ;;
                6)
                        info "Goodbye."
                        exit 0
                        ;;
                *) warn "Invalid option — please choose 1-6." ;;
                esac
        done
}

# program starting point
main_menu
