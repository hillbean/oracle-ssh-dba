# 连接配置

密码只放本机文件或环境变量，不进 git、不进对话。

## 配置文件

默认：`%USERPROFILE%\.oracle-ssh-dba\connections.json`

```bash
python ora_ssh.py init-config
```

已存在则不覆盖。`--force` 才重写。把示例主机名改成你的实际环境。

**不要按角色填写或推断备份目录。** 登录后先看这台机器上已有的备份脚本、定时任务和实际目录。`ORACLE_HOME` 从 oratab / pmon / sqlplus 确认。

```json
{
  "hosts": {
    "source-database": {
      "host": "db-source.example.com",
      "role": "source",
      "ssh_user": "root",
      "ssh_port": 22,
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

`host` 可以是主机名或 IP（文档示例网段 `192.0.2.0/24`）。

| 字段 | 说明 |
|------|------|
| `role` | `source` 禁止清表。角色不决定备份目录，也不决定还原前是否清表 |
| `ssh_pass_file` | 一行密码，UTF-8。与 `ssh_key` 二选一 |
| `ssh_key` | 私钥路径 |
| `oracle_user` | 默认 `oracle`。SSH 若已是 oracle，不再 `su` |
| `oracle_sid` | 多实例时填写；单实例可省略，登录后从 pmon 探测 |
| `backup_root` | 可选记录。自带备份仍要求命令行给出 `--backup-root`，避免误用旧的默认目录 |

命令行 `--host/--user/--pass-file/--sid` 会覆盖 profile。

密码环境变量：`ORACLE_SSH_PASS_FILE` 或 `ORACLE_SSH_PASS`。不要用 `--password`。

## 依赖

```bash
pip install -r %USERPROFILE%\.cursor\skills\oracle-ssh-dba\scripts\requirements.txt
```

需要能访问要连接的网段。本机可以没有 Oracle 客户端。

## 鉴权顺序

1. `ssh_pass_file` / `ORACLE_SSH_PASS_FILE` / `ORACLE_SSH_PASS`
2. `ssh_key`
3. SSH agent + 默认密钥

密码登录会关掉 agent/默认密钥，避免混用。未知主机密钥当前是自动接受；只连用户指定的主机。
