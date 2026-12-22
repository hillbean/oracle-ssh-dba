---
name: oracle-ssh-dba
description: >-
  通过 SSH 登录 Linux 上的 Oracle 服务器，查询数据库型号/版本/版本号/Edition，并查看或执行 RMAN、Data Pump 备份与还原。
  当用户要连 SSH、连 Oracle、查数据库型号、查版本、sqlplus、RMAN、expdp/impdp、备份、还原、恢复、PITR、
  打开/关闭实例、看监听、看磁盘、看定时任务，或提到 11g/12c/19c/21c、ORACLE_SID、ORACLE_HOME 时使用本 skill。
---

# Oracle SSH DBA

本机通常没有 sqlplus。默认路径是：**Windows 工作机 → SSH 到 Linux → `su - oracle` → sqlplus/RMAN**。
不要在本机装 Oracle 客户端，也不要把密码打进聊天或命令行。安装与命令说明见 [README.md](README.md)。

本技能保持通用。连哪台主机，只按用户这次点名的主机，或本机 `connections.json` 里对应的 profile。不要把某一套环境的主机、库名或备份目录写进本技能。

执行前先读本文件。查型号读 [references/inspect.md](references/inspect.md)；备份读 [references/backup.md](references/backup.md)；还原读 [references/restore.md](references/restore.md)；连接配置读 [references/connections.md](references/connections.md)。

## 工具

入口脚本（执行它，不要现场重写 SSH/RMAN）：

```bash
python "%USERPROFILE%\.cursor\skills\oracle-ssh-dba\scripts\ora_ssh.py" --help
```

依赖：Python 3、`pip install paramiko`。密码只从 `ssh_pass_file` 或环境变量读取，脚本永不打印密码。

首次使用：

```bash
python "%USERPROFILE%\.cursor\skills\oracle-ssh-dba\scripts\ora_ssh.py" init-config
```

然后编辑 `%USERPROFILE%\.oracle-ssh-dba\connections.json`，填主机、SID、密码文件路径。

## 安全

- 只连用户点名的主机。未授权的地址不要扫、不要试密码。
- 密码、口令文件内容、连接串里的口令：**不写进对话、日志、commit、截图**。
- **还原会覆盖要还原的库。** 必须用户明确说「确认还原」或 `CONFIRM_RESTORE` 之后，才加 `--confirm CONFIRM_RESTORE`。
- **不要按角色默认清业务表。** 清表只在用户单独同意后执行，并加 `--wipe-tables` 或 `wipe-tables --confirm CONFIRM_WIPE`。`role=source` 的库禁止清表。
- 还原前先陈述：用户点名的主机、SID、备份集路径、是否 `OPEN RESETLOGS`、会丢掉还原点之后的数据。
- 不要主动跑 `DELETE OBSOLETE`：它可能连归档一起删。用户没要求就只 `REPORT OBSOLETE`。
- 不要删除归档。切换归档、拷贝归档，也只在用户同意后做。自带备份默认不切换、不拷贝归档。
- 补丁和访问限制只做检查和说明。用户没有要求，就不打补丁，也不改监听、防火墙或 XML DB。
- 长时间备份/还原用远程 `nohup`，用 `poll` 看日志，不要把 SSH timeout 拉到几小时还傻等。

## 工作流

按用户意图选一条，不要一次做完所有事。

### 1. 只读检查

连通、版本、实例状态、监听、磁盘、定时任务、已有备份结果，都属于只读。先做这些，再决定要不要改动。

```bash
python "%USERPROFILE%\.cursor\skills\oracle-ssh-dba\scripts\ora_ssh.py" inspect --profile <name>
python "%USERPROFILE%\.cursor\skills\oracle-ssh-dba\scripts\ora_ssh.py" exec --profile <name> "df -m /; crontab -l"
python "%USERPROFILE%\.cursor\skills\oracle-ssh-dba\scripts\ora_ssh.py" oracle --profile <name> "crontab -l"
```

没有 profile 时把连接参数放在子命令后面：`inspect --host db-source.example.com --user root --pass-file <file> --sid orcl`。

向用户汇报：主机名、SID、版本/Edition（型号）、补丁级别（能查到时）、DBID、OPEN 模式、归档模式、平台、监听、磁盘剩余。完整 SQL 见 [references/inspect.md](references/inspect.md)。

定时任务要同时看 root 和 oracle 的 crontab。已有备份是否成功，看该机器上实际的备份脚本和日志，不要先跑一遍新备份。

### 2. 备份

用户点名要备份时才做。先看这台机器上已有的备份脚本、定时任务和实际目录，再决定是查看现有备份，还是补一份。

不要假定备份写到某个固定目录。自带的 `backup` 必须显式给出 `--backup-root`，这个目录要来自刚才看到的实际布局，或用户指定的位置。不要另起一套默认目录。

```bash
python ...\ora_ssh.py backup --profile <name> --type rman-l0 --backup-root <实际目录>
python ...\ora_ssh.py backup --profile <name> --type datapump --schemas SCOTT --backup-root <实际目录>
python ...\ora_ssh.py poll --profile <name> --log /home/oracle/scripts/logs/<log>
```

逻辑导出才用 Data Pump。备份前看磁盘，备份目录要写得下。默认不切换、不拷贝归档。用户同意带上归档时，才加 `--copy-arch`。细节见 [references/backup.md](references/backup.md)。

### 3. 还原

还原到哪台库，只按用户这次指定的 profile 或主机。先看实际备份目录和已有的恢复说明，先 `--dry-run` 出计划，得到确认后再执行。

```bash
python ...\ora_ssh.py restore --profile <name> --type rman --backup-dir <dir> --dbid <dbid> --dry-run
python ...\ora_ssh.py restore --profile <name> --type rman --backup-dir <dir> --dbid <dbid> --confirm CONFIRM_RESTORE
```

还原默认不清业务表。用户单独同意清表时，才加 `--wipe-tables`。

RMAN 还原默认 `OPEN RESETLOGS`，会开新 incarnation。控制文件和参数文件备份若不在 `--backup-dir` 这一层，先列出实际位置，不要猜。PITR、Data Pump、清表细节见 [references/restore.md](references/restore.md)。

### 4. 临时 SQL / RMAN / Shell

```bash
python ...\ora_ssh.py sqlplus --profile <name> --sql "SELECT name, open_mode FROM v\$database;"
python ...\ora_ssh.py rman --profile <name> --cmd "REPORT SCHEMA;"
python ...\ora_ssh.py exec --profile <name> "hostname; df -h /"
python ...\ora_ssh.py oracle --profile <name> "echo SID=\$ORACLE_SID"
```

多行 SQL 写成本地 `.sql` 再 `--file`。远程脚本必须是 LF 换行；`ora_ssh.py` 上传时会自动去掉 CR。

## 输出

给用户看短结果，不要贴密码或超长 RMAN 日志。

**查型号示例：**

- 主机：`db-source.example.com`（192.0.2.10）
- 实例：`orcl` OPEN / READ WRITE
- 型号：Oracle Database 19c Enterprise Edition 19.3.0.0.0
- DBID：`1234567890`，归档：ARCHIVELOG
- 监听：READY，根盘：72%

**备份/还原：** 返回 TAG、远程目录、日志路径、当前状态（RUNNING / OK / FAILED）。失败时摘最后 30 行日志。

## 示例连接（请改成实际环境）

| 角色 | profile | 主机名 | 示例 IP | SID |
|------|---------|--------|---------|-----|
| 源库 | `source-database` | `db-source.example.com` | 192.0.2.10 | orcl |
| 备份库 / 对照库 | `backup-database` | `db-backup.example.com` | 192.0.2.20 | orcl |

`ORACLE_HOME` 登录后从 oratab/pmon 探测。备份目录不要按角色自动选定，先看该机器上已有的备份位置。

SSH 账号一般是 `root`，再 `su - oracle`。本机无 sqlplus、有 OpenSSH；用 paramiko 走密码文件。
