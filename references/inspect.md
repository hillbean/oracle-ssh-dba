# 查 Oracle 型号 / 版本

「型号」按下面几项一起报，不要只报 `version=19.0.0.0.0`（19c 的 version 列经常停在 19.0）。

| 含义 | 来源 |
|------|------|
| 产品线 + Edition | `v$version.banner` / `banner_full` |
| 精确版本 | `v$instance.version_full`（12.2+）；否则看 banner 里的 Version |
| 实例状态 | `v$instance.status`、`v$database.open_mode` |
| 身份 | `name`、`dbid`、`db_unique_name` |
| 架构 | `platform_name`、是否 CDB、是否 RAC |

## 默认做法

```bash
python scripts/ora_ssh.py inspect --profile oracle-db
```

`inspect` 会：解析 oratab、看 pmon/监听、跑 sqlplus、`df -h`。11g 没有的列（`version_full`、`cdb`、`edition`）会报 ORA-00904，忽略即可。

还会只读查看：

- 补丁级别：`dba_registry_sqlpatch` 最近 20 条。这个视图不存在时会报 ORA-00942，忽略即可，改看 banner 和 `product_component_version`。
- 归档位置：`v$archive_dest`。路径在文件系统上时，再看该路径的磁盘剩余。
- 快速恢复区：`v$recovery_file_dest` 的上限、已用和可回收空间。没有配置时可能没有行。
- 表空间使用率：`dba_tablespace_usage_metrics`。
- 最近 5 次 RMAN 作业：`v$rman_backup_job_details` 的开始、结束、状态和类型。这只说明库里记录的 RMAN 作业。已有定时备份是否成功，仍要看这台机器上实际的备份脚本和日志。

## 手工 SQL（sqlplus --sql / --file）

```sql
SET LINES 200 PAGES 100
COL banner FOR A80
SELECT banner FROM v$version;
SELECT banner_full FROM v$version WHERE banner_full IS NOT NULL;

SELECT instance_name, host_name, version, status FROM v$instance;
-- 18c/19c:
-- SELECT version_full, edition FROM v$instance;

SELECT name, dbid, open_mode, log_mode, database_role, platform_name
  FROM v$database;

SELECT product, version, status
  FROM product_component_version
 WHERE product LIKE 'Oracle%';

SELECT patch_id, patch_type, action, status, description, action_time
  FROM dba_registry_sqlpatch
 ORDER BY action_time DESC;
```

Edition 从 banner 判断：`Enterprise Edition` / `Standard Edition 2` / `Standard Edition` / `Express Edition`。

## 报给用户的格式

- 主机 / IP / SID
- 型号：`Oracle Database 19c Enterprise Edition 19.3.0.0.0`
- 状态：OPEN + READ WRITE / MOUNTED / NOMOUNT
- DBID、归档模式、平台
- 补丁级别（`dba_registry_sqlpatch`，能查到时）
- 监听 READY 与否、根盘使用率
- 归档位置和所在磁盘剩余、快速恢复区占用、表空间使用率
- 最近 RMAN 作业状态；已有备份结果再对照实际备份日志

库没起来时不要假装查到了版本：先报 pmon/oratab，再问是否要 `STARTUP`。
