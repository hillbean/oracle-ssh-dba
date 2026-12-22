#!/bin/bash
# Print Oracle identity in KEY=value lines. Run as oracle (login env).
set -u
. "$(dirname "$0")/oracle_env.sh"

list_sids() {
  if [ -n "${ORATAB:-}" ]; then
    awk -F: '!/^#/ && NF>=2 && $1!="" {print $1":"$2}' "$ORATAB"
  fi
}

echo "HOST=$(hostname)"
echo "ORACLE_SID=$ORACLE_SID"
echo "ORACLE_HOME=$ORACLE_HOME"
echo "ORACLE_USER_HOME=$ORACLE_USER_HOME"
echo "ORATAB=${ORATAB:-none}"
echo "---- oratab ----"
list_sids
echo "---- processes ----"
ps -ef | grep -E "[o]ra_pmon_${ORACLE_SID}|[t]nslsnr" || echo "NO_PMON_OR_LISTENER"
echo "---- df ----"
df -h / "$ORACLE_HOME" "$ORACLE_USER_HOME" 2>/dev/null | awk 'NR==1 || !seen[$1]++'
echo "---- sqlplus ----"

sqlplus -s / as sysdba <<'SQL'
WHENEVER SQLERROR CONTINUE
SET HEADING OFF FEEDBACK OFF PAGESIZE 0 LINESIZE 400 TRIMSPOOL ON
SELECT 'INSTANCE='||instance_name||' STATUS='||status||' HOST_NAME='||host_name FROM v$instance;
SELECT 'VERSION='||version FROM v$instance;
SELECT 'VERSION_FULL='||version_full FROM v$instance;
SELECT 'EDITION_COL='||edition FROM v$instance;
SELECT 'BANNER='||banner FROM v$version;
SELECT 'BANNER_FULL='||banner_full FROM v$version WHERE banner_full IS NOT NULL;
SELECT CASE
         WHEN SUM(CASE WHEN banner LIKE '%Enterprise Edition%' THEN 1 ELSE 0 END)>0 THEN 'EDITION=Enterprise Edition'
         WHEN SUM(CASE WHEN banner LIKE '%Standard Edition 2%' THEN 1 ELSE 0 END)>0 THEN 'EDITION=Standard Edition 2'
         WHEN SUM(CASE WHEN banner LIKE '%Standard Edition One%' THEN 1 ELSE 0 END)>0 THEN 'EDITION=Standard Edition One'
         WHEN SUM(CASE WHEN banner LIKE '%Standard Edition%' THEN 1 ELSE 0 END)>0 THEN 'EDITION=Standard Edition'
         WHEN SUM(CASE WHEN banner LIKE '%Express%' THEN 1 ELSE 0 END)>0 THEN 'EDITION=Express Edition'
         WHEN SUM(CASE WHEN banner LIKE '%Personal Edition%' THEN 1 ELSE 0 END)>0 THEN 'EDITION=Personal Edition'
         ELSE 'EDITION=unknown'
       END FROM v$version;
SELECT 'DB_NAME='||name||' DBID='||dbid||' OPEN_MODE='||open_mode||' LOG_MODE='||log_mode||' ROLE='||database_role FROM v$database;
SELECT 'PLATFORM='||platform_name FROM v$database;
SELECT 'DB_UNIQUE_NAME='||db_unique_name FROM v$database;
SELECT 'CDB='||cdb FROM v$database;
SELECT 'CREATED='||TO_CHAR(created,'YYYY-MM-DD HH24:MI:SS') FROM v$database;
SELECT 'RESETLOGS='||TO_CHAR(resetlogs_time,'YYYY-MM-DD HH24:MI:SS') FROM v$database;
SELECT 'COMP='||product||'|'||version||'|'||status FROM product_component_version WHERE product LIKE 'Oracle%' AND ROWNUM<=8;
PROMPT ---- sqlpatch ----
SELECT 'SQLPATCH='||patch_id||'|'||patch_type||'|'||action||'|'||status||'|'||description||'|'||TO_CHAR(action_time,'YYYY-MM-DD HH24:MI:SS')
  FROM (
        SELECT patch_id, patch_type, action, status, description, action_time
          FROM dba_registry_sqlpatch
         ORDER BY action_time DESC
       )
 WHERE ROWNUM <= 20;
PROMPT ---- archive dest ----
SELECT 'ARCH_DEST='||dest_id||'|'||status||'|'||destination
  FROM v$archive_dest
 WHERE destination IS NOT NULL;
PROMPT ---- fra ----
SELECT 'FRA='||name||'|LIMIT_MB='||ROUND(space_limit/1024/1024)||'|USED_MB='||ROUND(space_used/1024/1024)||'|RECLAIMABLE_MB='||ROUND(space_reclaimable/1024/1024)
  FROM v$recovery_file_dest;
PROMPT ---- tablespace ----
SELECT 'TBS='||tablespace_name||'|USED_PCT='||ROUND(used_percent,1)
  FROM dba_tablespace_usage_metrics
 ORDER BY used_percent DESC;
PROMPT ---- rman jobs ----
SELECT 'RMAN_JOB='||TO_CHAR(start_time,'YYYY-MM-DD HH24:MI:SS')||'|'||NVL(TO_CHAR(end_time,'YYYY-MM-DD HH24:MI:SS'),'-')||'|'||status||'|'||input_type
  FROM (
        SELECT start_time, end_time, status, input_type
          FROM v$rman_backup_job_details
         ORDER BY start_time DESC
       )
 WHERE ROWNUM <= 5;
EXIT;
SQL

echo "---- archive dest disk ----"
# Filesystem archive destinations only. Read-only df.
if [ -f /tmp/ora_ssh_inspect_dests.$$ ]; then rm -f /tmp/ora_ssh_inspect_dests.$$; fi
sqlplus -s / as sysdba <<'SQL' > /tmp/ora_ssh_inspect_dests.$$
WHENEVER SQLERROR CONTINUE
SET HEADING OFF FEEDBACK OFF PAGESIZE 0 LINESIZE 400 TRIMSPOOL ON
SELECT destination FROM v$archive_dest WHERE destination IS NOT NULL;
EXIT;
SQL
while IFS= read -r dest; do
  dest=$(echo "$dest" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  case "$dest" in
    /*) df -h "$dest" 2>/dev/null | awk 'NR==1 || !seen[$1]++' ;;
  esac
done < /tmp/ora_ssh_inspect_dests.$$
rm -f /tmp/ora_ssh_inspect_dests.$$

echo "---- listener ----"
lsnrctl status 2>/dev/null | grep -E 'Alias|VERSION|STATUS of the LISTENER|Instance|READY|BLOCKED|Service ' | head -40 || echo "LISTENER=unknown"
echo "INSPECT_DONE"
