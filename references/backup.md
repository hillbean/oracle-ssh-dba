# 备份

用户点名要备份时才做。先看这台机器上已有的备份脚本、定时任务和实际目录，再决定是查看现有备份，还是补一份。

不要假定固定目录。自带的 `backup` 必须显式给出 `--backup-root`。

不要主动 `DELETE OBSOLETE`。`DELETE OBSOLETE` 可能把过期归档一起删掉；用户没点名就只 `REPORT OBSOLETE`。不要删除归档。

## 先看已有备份

```bash
python scripts/ora_ssh.py exec --profile <name> "crontab -l"
python scripts/ora_ssh.py oracle --profile <name> "crontab -l"
```

再列出实际备份目录和最近日志。已有定时备份时，优先报告它的脚本、目录和最近一次结果，不要另打一套。

## RMAN L0（物理全备）

```bash
python scripts/ora_ssh.py backup --profile <name> --type rman-l0 --backup-root <实际目录>
python scripts/ora_ssh.py poll --profile <name> --log /home/oracle/scripts/logs/ora_ssh_l0_<TAG>.log
```

没有 `--backup-root` 时，命令会拒绝执行。

模板 `scripts/remote/backup_rman.sh` 会：

1. 记录当前日志序号
2. `BACKUP INCREMENTAL LEVEL 0 DATABASE`
3. 备份 controlfile + spfile 到同一目录（还原要用）

默认不执行 `ALTER SYSTEM ARCHIVE LOG CURRENT`，也不拷贝归档。用户同意带上归档时，加 `--copy-arch`，这时才会切换当前日志，并把本次窗口内的归档拷到 `<TAG>_archivelog/`。`--no-arch` 仍然表示不带归档。

增量用 `--type rman-l1`。L1 不能单独还原，必须有更早的 L0。

备份前看磁盘。目录写不下就停，先腾空间或换用户同意的目录。

长时间任务默认 `nohup`。日志出现 `BACKUP_OK` 才算成功；`RMAN_BACKUP_FAILED` 或没有 `controlfile_*.bkp` 就是失败。

## Data Pump（逻辑导出）

```bash
python scripts/ora_ssh.py backup --profile <name> --type datapump --schemas SCOTT --backup-root <实际目录>
python scripts/ora_ssh.py backup --profile <name> --type datapump --full --backup-root <实际目录>
```

脚本会 `CREATE OR REPLACE DIRECTORY` 指向 `<实际目录>/datapump/<TAG>/`，再 `expdp "/ as sysdba"`。

适合搬迁用户数据、往另一套库导入数据。不能替代 RMAN 做介质恢复。

## 手工 RMAN（少用）

```bash
python scripts/ora_ssh.py rman --profile <name> --cmd "LIST BACKUP SUMMARY;"
python scripts/ora_ssh.py rman --profile <name> --cmd "REPORT SCHEMA;"
python scripts/ora_ssh.py rman --profile <name> --cmd "REPORT OBSOLETE;"
```

`LIST OBSOLETE` 不是合法语法，要用 `REPORT OBSOLETE`。
