# 还原

还原会覆盖要还原的实例上的数据。先说清楚再动手。

还原到哪台库，只按用户这次指定的 profile 或主机。先看实际备份目录和已有的恢复说明，再出计划。

## 确认清单（必须跟用户对齐）

- 用户这次点名的主机、SID
- 备份目录、是否带归档
- DBID（`inspect` 或备份日志里的 `DBID=`）
- 完全恢复还是 PITR（`SET UNTIL SEQUENCE`）
- 是否 `OPEN RESETLOGS`（默认会开，新 incarnation，还原点之后的数据没了）

用户明确说「确认还原」或 `CONFIRM_RESTORE` 之后，才加 `--confirm CONFIRM_RESTORE`。先 `--dry-run` 把计划打出来。

还原开始时，脚本会在 `--backup-dir` 及其子目录里查找 `controlfile_*.bkp` 和 `spfile_*.bkp`，并列出找到的位置。这一层只有一个时用这一层的；这一层没有、子目录里只有一个时用子目录里的。找不到，或有多个无法唯一确定时，在清表和停库之前停止。多个时，把列出的实际文件分别用 `--controlfile` 和 `--spfile` 指定。不要猜文件名，也不要假设某一种目录结构。

## 清表

还原默认不清业务表。

只有用户单独同意清表时，才加 `--wipe-tables`。清表会 DROP 非 Oracle 维护用户下的表（`CASCADE CONSTRAINTS PURGE`）。

- 不动 `SYS` / `SYSTEM` / `XDB` 等维护用户。
- 库必须是 `OPEN READ WRITE`。RMAN 若要还原的库已经关掉，会跳过清表（随后数据文件会被整库覆盖）。Data Pump 若用户同意清表，必须先清成功再导入。
- 只清某些用户：`--owners SCOTT,HR`。
- Data Pump 在不清表且 `TABLE_EXISTS=SKIP` 时会拒绝执行，避免留下旧行。这时要用户选择清表，或改用 `--table-exists REPLACE` 等明确策略。

单独清表仍要用户同意：

```bash
python scripts/ora_ssh.py wipe-tables --profile <name> --dry-run
python scripts/ora_ssh.py wipe-tables --profile <name> --confirm CONFIRM_WIPE
```

## RMAN 还原

```bash
python scripts/ora_ssh.py restore --profile <name> --type rman \
  --backup-dir <实际备份目录> \
  --arch-dir <实际归档目录> \
  --dbid 1234567890 --dry-run

python scripts/ora_ssh.py restore --profile <name> --type rman \
  --backup-dir <实际备份目录> \
  --arch-dir <实际归档目录> \
  --dbid 1234567890 --confirm CONFIRM_RESTORE
```

没有用户同意时，不要加 `--wipe-tables`。模板步骤（单次 RMAN 会话，不要拆成多次 RMAN 以免丢掉 MOUNT/catalog）：

1. 仅当用户同意清表，且库仍 OPEN 时，DROP 业务表
2. `SHUTDOWN IMMEDIATE`，不行再 `ABORT`
3. `SET DBID` → `STARTUP NOMOUNT` → restore spfile → `STARTUP FORCE NOMOUNT`
4. restore controlfile → `ALTER DATABASE MOUNT`
5. `CATALOG START WITH '<backup>/' NOPROMPT`（有归档再 catalog 归档目录）
6. `RESTORE DATABASE` + `RECOVER DATABASE`（PITR 则 `SET UNTIL SEQUENCE n THREAD t`）
7. 默认 `ALTER DATABASE OPEN RESETLOGS`
8. `lsnrctl start`；只有给出 `--listener-host` 时，才把 `local_listener` 改成该主机，未给出时不改监听

PITR：`--until-sequence` 用**下一**个序号（要应用到 seq 24010，则 UNTIL SEQUENCE 24011）。

PITR 的 redo thread：给出 `--thread` 时用该 thread。未给出时，在 `ALTER DATABASE MOUNT` 之后、`RECOVER` 之前，在同一次 RMAN 会话里用 `HOST` 查出 `V$LOG` 中不同的 `THREAD#`：只有一个 thread 就用它；多于一个 thread 时停止，提示用 `--thread` 指定，不假定 thread 1；查询失败或查不到 thread 时也停止。停止时数据库保持 MOUNT，不执行 restore/recover。`--dry-run` 不连库，只打印模板；thread 在真正执行时才确定。

`--no-resetlogs` 只恢复到 MOUNT，留给用户自己 OPEN。

目录或其子目录里要能唯一确定 `controlfile_*.bkp` 和 `spfile_*.bkp`。不能唯一确定时，用 `--controlfile` 和 `--spfile` 指定列出的文件，不要瞎猜文件名。

## Data Pump 导入

```bash
python scripts/ora_ssh.py restore --profile <name> --type datapump \
  --dump <实际导出文件> \
  --schemas SCOTT --table-exists REPLACE --dry-run
```

`--table-exists SKIP|REPLACE|TRUNCATE|APPEND`。`--remap-schema OLD:NEW` 换用户。导入前默认不清表；用户同意清表时才清。导入时要还原的库必须 OPEN。

## 失败时

`poll --log` 看最后 40 行。常见原因：DBID 不对、备份集不在要还原的机器上、路径磁盘不够、controlfile 找不到、PITR 序号超出归档。
不要在半还原状态再开一次 `OPEN RESETLOGS` 碰运气；先看 `v$database.open_mode` 和 RMAN 日志。
