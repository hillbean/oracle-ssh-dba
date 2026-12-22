# oracle-ssh-dba

Agent Skill：通过 SSH 登录 Linux 上的 Oracle，查询数据库型号/版本，并查看或执行 RMAN、Data Pump 备份与还原。

本机不必安装 Oracle 客户端。默认路径是 **Windows 工作机 → SSH → `su - oracle` → sqlplus / RMAN**。

文档中的主机名和 IP 都是示例（`db-source.example.com` / `192.0.2.10`），请改成你自己的环境。技能本身不绑定某一台主机。

## 能做什么

| 能力 | 说明 |
|------|------|
| 只读检查 | 版本、Edition、DBID、OPEN/归档模式、监听、磁盘、定时任务、已有备份结果 |
| 备份 | 先看已有备份脚本和目录；自带备份要显式给出目录 |
| 还原 | 先看实际备份目录和恢复说明，先出计划，确认后再执行 |
| 清表 | 不按角色默认执行。用户单独同意后才清业务表 |

Agent 使用说明见 [SKILL.md](SKILL.md)。细节：

- [references/inspect.md](references/inspect.md) — 查型号
- [references/backup.md](references/backup.md) — 备份
- [references/restore.md](references/restore.md) — 还原与清表
- [references/connections.md](references/connections.md) — 连接配置

## 安装到技能库

以 `%USERPROFILE%\.cursor\skills\oracle-ssh-dba` 为准。放到该目录后**新开一个对话**才会加载。

Windows:

```powershell
git clone https://github.com/hillbean/oracle-ssh-dba.git $env:USERPROFILE\.cursor\skills\oracle-ssh-dba
pip install -r $env:USERPROFILE\.cursor\skills\oracle-ssh-dba\scripts\requirements.txt
```

macOS / Linux:

```bash
git clone https://github.com/hillbean/oracle-ssh-dba.git ~/.cursor/skills/oracle-ssh-dba
pip install -r ~/.cursor/skills/oracle-ssh-dba/scripts/requirements.txt
```

依赖：Python 3、`paramiko`。本机可以没有 sqlplus。

## 配置连接

密码只放本机文件或环境变量。

```powershell
python $env:USERPROFILE\.cursor\skills\oracle-ssh-dba\scripts\ora_ssh.py init-config
```

然后编辑 `%USERPROFILE%\.oracle-ssh-dba\connections.json`，把示例改成真实主机。模板见 [connections.example.json](connections.example.json)。

```json
{
  "hosts": {
    "source-database": {
      "host": "db-source.example.com",
      "role": "source",
      "ssh_user": "root",
      "ssh_pass_file": "C:/Users/you/ssh.pass",
      "oracle_sid": "orcl"
    },
    "backup-database": {
      "host": "db-backup.example.com",
      "role": "backup",
      "ssh_user": "root",
      "ssh_pass_file": "C:/Users/you/ssh.pass",
      "oracle_sid": "orcl"
    }
  }
}
```

| 字段 | 说明 |
|------|------|
| `host` | 主机名或 IP |
| `role` | `source` 禁止清表。角色不决定备份目录，也不决定还原前是否清表 |
| `ssh_pass_file` | 一行密码的文本文件（UTF-8）。也可改用 `ssh_key` |

不要按角色自动拼备份目录。登录后先看这台机器上已有的备份脚本、定时任务和实际目录。`ORACLE_HOME` 从 oratab 确认。

密码文件示例（只有一行，不要提交）：

```text
your-ssh-password
```

## 常用命令

参数写在子命令后面。入口脚本：`scripts/ora_ssh.py`。

```powershell
$py = "$env:USERPROFILE\.cursor\skills\oracle-ssh-dba\scripts\ora_ssh.py"

python $py inspect --profile source-database
python $py backup --profile source-database --type rman-l0 --backup-root <实际目录>
python $py poll --profile source-database --log /home/oracle/scripts/logs/ora_ssh_l0_<TAG>.log

python $py restore --profile backup-database --type rman --backup-dir <dir> --dbid <dbid> --dry-run
python $py restore --profile backup-database --type rman --backup-dir <dir> --dbid <dbid> --confirm CONFIRM_RESTORE
```

没有 profile 时：

```powershell
python $py inspect --host db-source.example.com --user root --pass-file C:\Users\you\ssh.pass --sid orcl
```

| 子命令 | 用途 |
|--------|------|
| `inspect` | 查型号、状态、监听 |
| `backup` | RMAN L0/L1 或 Data Pump，必须带 `--backup-root` |
| `restore` | 还原，默认不清业务表 |
| `wipe-tables` | 用户单独同意后，才清业务表 |
| `sqlplus` / `rman` / `exec` / `oracle` | 临时 SQL、RMAN、远程命令 |
| `poll` | 看远程备份/还原日志 |

Agent 对话里也可以直接说：「查这台库的型号」「看看已有备份」「把备份还原到用户点名的库（先出计划）」。

## 安全

- 只连你明确指定的主机。
- 密码不进聊天、日志、commit、截图。
- **还原会覆盖要还原的库。** 先 `--dry-run`，用户说「确认还原」后再加 `--confirm CONFIRM_RESTORE`。
- 不按角色默认清业务表。清表要用户单独同意。`source-database` 禁止清表。
- 不要主动执行 `DELETE OBSOLETE`（可能连归档一起删）。只 `REPORT OBSOLETE`，除非用户明确要求删除。
- 不要删除归档。自带备份默认不切换、不拷贝归档。
- 长时间任务用远程 `nohup`，用 `poll` 看日志。

## 目录

```text
oracle-ssh-dba/
├── SKILL.md                 # Agent 指令
├── README.md                # 本说明
├── connections.example.json # 连接模板
├── references/              # 查型号 / 备份 / 还原 / 连接
└── scripts/
    ├── ora_ssh.py           # 入口
    ├── requirements.txt
    └── remote/              # 上传到 Linux 执行的脚本
```
