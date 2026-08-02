# Linux File Backup and Recovery Manager

Interactive bash CLI for backing up, restoring, and managing directory backups, with full activity logging.

## Features
- Create timestamped backups as `.tar.gz` archives or plain folder copies
- Restore a backup to a chosen (or default) destination
- View backup history (timestamps + sizes)
- Delete an existing backup, with confirmation before removal
- View or clear the activity log
- Displays available disk space before creating a backup
- Input validation — invalid menu choices, missing directories, and unavailable backup files are caught and reported rather than crashing the script
- Organized into reusable, single-responsibility functions

## Requirements
- Bash (Linux/macOS)
- Standard coreutils: `tar`, `du`, `df`, `find`

## Usage
```bash
chmod +x backup_manager.sh
./backup_manager.sh
```

Menu:
1. Create a backup
2. Restore a backup
3. View backup history
4. Delete an existing backup
5. View or clear the activity log
6. Exit

Backups and the log live under `~/backups` by default — edit `BACKUP_DIR` near the top of the script to change the location.

## Design notes
- Every operation, success or failure, is written to `~/backups/activity.log` via `logging_file`, giving a complete audit trail of backup/recovery activity.

## Files
- `backup_manager.sh` — the script
