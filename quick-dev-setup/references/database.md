# 数据库安装分支

## 推荐、勾选与动作

按用途推荐 MySQL、PostgreSQL、SQLite、MongoDB 或 Redis，未知用途可先推荐 MySQL，但不默认勾选/安装。只检测用户选中的引擎、客户端及获准的必要依赖，不扫描所有数据库。遵守[主流程](../SKILL.md)的 `install` / `cancel` / `replace`；已有实例只建议确认复用或取消安装，不自动卸载、停服务或杀进程。覆盖先读[覆盖策略](./replacement-policy.md)：程序替换与数据迁移分开，数据库数据不在通用删除范围。

## 下载前集中确认

1. 本地开发或共享/生产；生产用途另立安全、备份与运维方案，不套用个人默认值。
2. 受支持稳定/LTS 或项目指定版本；核对 OS/CPU、支持周期、驱动与客户端兼容性，不伪造“企业最流行”排行榜。
3. 软件、下载暂存、数据、备份及测试目录；已有实例/服务/数据的精确归属。先确认存储路径再下载，不对非空数据目录初始化。
4. 管理账号、最小权限应用账号、端口、开机服务及监听地址；默认仅本机。MySQL 建议 `root`/`3306`，PostgreSQL 常用 `postgres`/`5432`，MongoDB 常用 `27017`，Redis 常用 `6379`；均须核对实际实例，不互相套用。SQLite 无服务账号、密码、端口，记“不适用”。
5. 密码由用户在可信界面/隐藏输入设置，不发聊天、不放参数/日志/报告；`admin` 不作为默认密码。临时密码日志不读取展示，无法安全初始化时交用户手动完成。

## 只读检测：版本与路径成对记录

对所选可执行文件使用 `Get-Command -All` 或 `where.exe`，结合对应安装记录、精确服务的可执行路径/配置定位；PATH 未找到不等于没安装。不列举无关服务或输出含凭据配置。

| 已选引擎 | 本地版本与路径 | 目标实例只读验证 |
| --- | --- | --- |
| MySQL | `mysql --version` 为客户端；`mysqld --version` 为本地服务程序，另查服务可执行路径 | 安全登录后 `SELECT VERSION();`、`SELECT 1;`；核对 `@@datadir`、`@@port` |
| PostgreSQL | `psql --version`、`postgres --version`，对应 bin 及服务路径 | `SELECT version();`、`SELECT 1;`；有权限时 `SHOW data_directory;`、`SHOW port;` |
| SQLite | `sqlite3 --version` 与 CLI 路径；应用驱动可能嵌入另一版本 | 内存库 `SELECT sqlite_version();`；已有库只读打开，不为检测创建/改写业务文件 |
| MongoDB | `mongod --version`、所选 `mongosh --version`，两者路径分别记录 | 对明确实例用 `db.version()`、`db.runCommand({ping:1})`；核对服务配置的 dbPath/端口 |
| Redis | 所选客户端版本与路径；容器路线记录镜像标签/摘要、容器标识、卷及宿主路径 | 授权连接后 `PING`、`INFO server` 的版本；客户端版本不代表服务器版本 |

检测现有端口冲突时只查所选端口，建议复用或换端口，不停止原服务。连接查询需用户授权且不回显密码；无凭据时明确“服务器版本/登录待验证”。

## 各引擎 install / replace 注意

- **MySQL**：采用当前官方 Windows 安装/初始化流程，先核对原版本升级路径；不得给已有 datadir 重新初始化。保留认证安全默认值，不为旧客户端降级认证。
- **PostgreSQL**：官方 Windows 下载页指向 EDB 托管安装器，并非社区服务器直接托管；pgAdmin、StackBuilder/驱动是可选项。主版本数据格式迁移须独立备份恢复/升级计划，不能仅换二进制后声称升级完成。
- **SQLite**：通常只需项目驱动，可选官方 CLI，不需要安装数据库服务。CLI 重装不得删除 `.db` 文件；驱动与 CLI 分别验收。
- **MongoDB**：先查当前 Windows 版本/架构支持矩阵；不要假设安装包自带 mongosh 或 Compass。服务账号、dbPath、认证与仅本地绑定需明确；不默认无认证对外监听。版本升级/降级须核对官方兼容和数据要求。
- **Redis**：当前官方安装总览将 Windows 路线列为 Docker，不使用过时非官方 `redis.exe` 移植版冒充官方版本。Docker 仅在用户选择、运行时已具备或另获安装许可时使用，先读[开发工具分支](./devtools.md)，确认仅本机端口映射与持久卷。WSL 本版未启用，只交付方案；旧归档页的 Memurai 是需另行核实许可/兼容性的独立产品，不能静默替代 Redis。没有获准运行方式时暂停，不强装 Docker/WSL。
- 容器并非默认方案；镜像版本/来源、数据卷、备份与恢复须确认，删除容器/程序不等于允许删除卷。`replace` 的停机、旧版移除和重新下载安装逐项授权，迁移未解决时停止普通覆盖。

## 验收与交付

1. 记录真实服务端版本、程序/数据路径、服务状态、监听地址与端口；只有 TCP/服务启动成功时记“登录与查询待验证”。
2. 完成上表对应只读查询；仅在用户确认的测试库/文件/键命名空间做写入测试，清理也需确认精确目标归属，不碰业务数据。
3. 应用账号独立验证授权对象与最小权限。创建数据库/用户、远程绑定、TLS、来源限制及防火墙须单独授权；不默认远程 root 或所有地址监听。
4. 可选推荐一个图形客户端及必要驱动，核对许可再选择，不强装。报告记录账号名、主机、端口、服务名、路径与验证状态；密码字段固定“已由用户安全设置／待用户设置”。

## 官方依据与读取边界（2026-11-10）

- 已读 [PostgreSQL Windows 下载](https://www.postgresql.org/download/windows/) 与 [Redis 当前安装总览](https://redis.io/docs/latest/operate/oss_and_stack/install/install-stack/)；[Redis Windows 归档页](https://redis.io/docs/latest/operate/oss_and_stack/install/archive/install-redis/install-redis-on-windows/)仅作历史边界，不替代当前说明。
- [MongoDB Windows 安装](https://www.mongodb.com/docs/manual/tutorial/install-mongodb-on-windows/)本次仅抓取到标题；[SQLite 下载](https://www.sqlite.org/download.html)本次抓取失败，具体支持和包信息仍须执行时核实。MySQL 来源沿用[官方来源目录](./software-sources.md)。不猜最新版本或精确包 ID。
