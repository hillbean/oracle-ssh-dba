#!/bin/bash
# RMAN restore from a backup set directory. DESTRUCTIVE. Run as oracle.
# One RMAN session: spfile + controlfile + catalog + restore + recover [+ resetlogs].
set -euo pipefail

. "$(dirname "$0")/oracle_env.sh"
: "${BACKUP_SET_DIR:?}"
: "${DBID:?}"
ARCH_DIR="${ARCH_DIR:-}"
UNTIL_SEQUENCE="${UNTIL_SEQUENCE:-}"
export THREAD="${THREAD:-}"
OPEN_RESETLOGS="${OPEN_RESETLOGS:-1}"
LISTENER_HOST="${LISTENER_HOST:-}"
LISTENER_PORT="${LISTENER_PORT:-1521}"

CONTROLFILE_BKP="${CONTROLFILE_BKP:-}"
SPFILE_BKP="${SPFILE_BKP:-}"
LOCATE_ONLY="${LOCATE_ONLY:-0}"

if [ ! -d "$BACKUP_SET_DIR" ]; then
  echo "ERROR=backup directory not found: $BACKUP_SET_DIR"
  exit 2
fi

# Pick one backup piece. An explicit file wins. Otherwise use the only match
# in BACKUP_SET_DIR itself, or the only match in its subdirectories.
# If none or more than one remain, list what was found and fail.
choose_piece() {
  local label="$1" pattern="$2" explicit="$3"
  local -a top=() all=()
  local p
  CHOSEN=""
  if [ -n "$explicit" ]; then
    if [ ! -f "$explicit" ]; then
      echo "ERROR=${label} backup not found: $explicit"
      return 2
    fi
    CHOSEN="$explicit"
    echo "${label}=${CHOSEN}"
    return 0
  fi
  while IFS= read -r p; do
    [ -n "$p" ] && top+=("$p")
  done < <(find "$BACKUP_SET_DIR" -maxdepth 1 -type f -name "$pattern" -print 2>/dev/null | LC_ALL=C sort)
  while IFS= read -r p; do
    [ -n "$p" ] && all+=("$p")
  done < <(find "$BACKUP_SET_DIR" -type f -name "$pattern" -print 2>/dev/null | LC_ALL=C sort)
  for p in "${all[@]}"; do
    echo "${label}_FOUND=$p"
  done
  if [ "${#top[@]}" -eq 1 ]; then
    CHOSEN="${top[0]}"
    echo "${label}=${CHOSEN}"
    return 0
  fi
  if [ "${#top[@]}" -eq 0 ] && [ "${#all[@]}" -eq 1 ]; then
    CHOSEN="${all[0]}"
    echo "${label}=${CHOSEN}"
    return 0
  fi
  if [ "${#all[@]}" -eq 0 ]; then
    echo "ERROR=${label} backup not found under $BACKUP_SET_DIR"
  else
    echo "ERROR=${label} backup is not unique under $BACKUP_SET_DIR; pass the file explicitly"
  fi
  return 2
}

locate_rc=0
if choose_piece CONTROLFILE 'controlfile_*.bkp' "$CONTROLFILE_BKP"; then
  CTL="$CHOSEN"
else
  locate_rc=2
  CTL=""
fi
if choose_piece SPFILE 'spfile_*.bkp' "$SPFILE_BKP"; then
  SPF="$CHOSEN"
else
  locate_rc=2
  SPF=""
fi
if [ "$locate_rc" -ne 0 ]; then
  echo "ERROR=controlfile or spfile backup was not identified; database was not shut down"
  exit 2
fi
if [ "$LOCATE_ONLY" = "1" ]; then
  echo "LOCATE_OK"
  exit 0
fi

LOG_DIR="${LOG_DIR}"
DATE_TAG="${DATE_TAG:-$(date +%Y%m%d_%H%M%S)}"
mkdir -p "$LOG_DIR"
LOG_FILE="${LOG_DIR}/ora_ssh_restore_${DATE_TAG}.log"


# PITR redo thread. An explicit THREAD (--thread) is used as given. Otherwise,
# after ALTER DATABASE MOUNT and before RECOVER, the same RMAN session runs
# HOST to detect the distinct THREAD# values in V$LOG, then runs the generated
# command file. Exactly one thread: use it. More than one, or detection
# failed: write a statement that stops RMAN with an error, so restore/recover
# and OPEN RESETLOGS are not run and the database stays MOUNTED.
if [ -n "$THREAD" ]; then
  case "$THREAD" in
    *[!0-9]*|0) echo "ERROR=--thread must be a positive integer: $THREAD"; exit 2 ;;
  esac
fi
export PITR_CMD="$LOG_DIR/ora_ssh_pitr_until_${DATE_TAG}.rman"
PITR_SH="$LOG_DIR/ora_ssh_pitr_thread_${DATE_TAG}.sh"
if [ -n "$UNTIL_SEQUENCE" ]; then
  cat > "$PITR_SH" <<'PITR'
#!/bin/bash
# Called by RMAN HOST while the database is MOUNTED. Writes $PITR_CMD.
set -uo pipefail
out="${PITR_CMD:?}"
stop_pitr() {
  echo "ERROR=$1"
  echo "ORA_SSH_STOP_PITR_$2;" > "$out"
  exit 0
}
if [ -n "${THREAD:-}" ]; then
  thread="$THREAD"
  echo "PITR_THREAD=$thread SOURCE=--thread"
else
  rows=$(sqlplus -s / as sysdba <<'SQL'
WHENEVER OSERROR EXIT FAILURE
WHENEVER SQLERROR EXIT FAILURE
SET HEADING OFF FEEDBACK OFF PAGESIZE 0 VERIFY OFF ECHO OFF TRIMSPOOL ON
SELECT 'THREAD=' || thread# FROM (SELECT DISTINCT thread# FROM v$log ORDER BY thread#);
EXIT;
SQL
  )
  qrc=$?
  if [ "$qrc" -ne 0 ]; then
    stop_pitr "cannot detect redo threads from V\$LOG (sqlplus rc=$qrc); rerun with --thread <n>" detect_failed
  fi
  threads=()
  while IFS= read -r line; do
    line=${line//[[:space:]]/}
    [ -z "$line" ] && continue
    case "$line" in
      THREAD=*) ;;
      *) stop_pitr "unexpected output while detecting redo threads; rerun with --thread <n>" detect_failed ;;
    esac
    n=${line#THREAD=}
    case "$n" in
      ""|*[!0-9]*) stop_pitr "unexpected output while detecting redo threads; rerun with --thread <n>" detect_failed ;;
    esac
    threads+=("$n")
  done <<< "$rows"
  if [ "${#threads[@]}" -eq 0 ]; then
    stop_pitr "no redo thread found in V\$LOG; rerun with --thread <n>" detect_failed
  elif [ "${#threads[@]}" -gt 1 ]; then
    stop_pitr "multiple redo threads found (${threads[*]}); rerun with --thread <n>" multiple_threads
  fi
  thread="${threads[0]}"
  echo "PITR_THREAD=$thread SOURCE=detected"
fi
cat > "$out" <<EOF
SET UNTIL SEQUENCE ${UNTIL_SEQUENCE} THREAD ${thread};
RESTORE DATABASE;
RECOVER DATABASE;
EOF
PITR
  chmod 755 "$PITR_SH"
  # Until detection succeeds, the command file stops RMAN.
  echo "ORA_SSH_STOP_PITR_not_prepared;" > "$PITR_CMD"
fi

ARCH_SQL=""
if [ -n "$ARCH_DIR" ]; then
  ARCH_SQL="CATALOG START WITH '${ARCH_DIR}/' NOPROMPT;"
fi

if [ -n "$UNTIL_SEQUENCE" ]; then
  RESTORE_SQL="
HOST 'bash $PITR_SH';
@$PITR_CMD
"
else
  RESTORE_SQL="
RESTORE DATABASE;
RECOVER DATABASE;
"
fi

OPEN_SQL=""
if [ "$OPEN_RESETLOGS" = "1" ]; then
  OPEN_SQL="ALTER DATABASE OPEN RESETLOGS;"
fi

{
  echo "==== ora_ssh restore start $(date '+%Y-%m-%d %H:%M:%S') ===="
  echo "SID=$ORACLE_SID DBID=$DBID"
  echo "BACKUP_SET_DIR=$BACKUP_SET_DIR CTL=$CTL SPF=$SPF"
  echo "ARCH_DIR=${ARCH_DIR:-none} UNTIL_SEQUENCE=${UNTIL_SEQUENCE:-none}"
  ls -lh "$BACKUP_SET_DIR"
  [ -n "$ARCH_DIR" ] && ls -lh "$ARCH_DIR"

  sqlplus -s / as sysdba <<'SQL' || true
WHENEVER SQLERROR CONTINUE
SHUTDOWN IMMEDIATE;
SHUTDOWN ABORT;
EXIT;
SQL

  rman target / <<RMAN
SET ECHO ON;
SET DBID ${DBID};
STARTUP NOMOUNT;
RESTORE SPFILE FROM '${SPF}';
STARTUP FORCE NOMOUNT;
RESTORE CONTROLFILE FROM '${CTL}';
ALTER DATABASE MOUNT;
CATALOG START WITH '${BACKUP_SET_DIR}/' NOPROMPT;
${ARCH_SQL}
${RESTORE_SQL}
${OPEN_SQL}
EXIT;
RMAN

  sqlplus -s / as sysdba <<'SQL' || true
SET LINES 200
SELECT instance_name, status, database_status FROM v$instance;
SELECT name, open_mode, dbid FROM v$database;
EXIT;
SQL

  lsnrctl start || true
  if [ -n "$LISTENER_HOST" ]; then
    sqlplus -s / as sysdba <<SQL
ALTER SYSTEM SET local_listener='(ADDRESS=(PROTOCOL=TCP)(HOST=${LISTENER_HOST})(PORT=${LISTENER_PORT}))' SCOPE=BOTH;
ALTER SYSTEM REGISTER;
EXIT;
SQL
  fi
  lsnrctl status || true
  echo "==== ora_ssh restore end $(date '+%Y-%m-%d %H:%M:%S') ===="
  echo RESTORE_OK
} >> "$LOG_FILE" 2>&1

echo "OK LOG=$LOG_FILE"
