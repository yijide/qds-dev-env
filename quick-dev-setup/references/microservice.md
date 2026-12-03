# 微服务与中间件

维护核查：2026-11-16。本页只覆盖「用户明确要做微服务/中间件」时的候选与顺序，不是默认安装清单。

## 边界

- **不推"全家桶"**：注册中心、消息队列、链路追踪、分布式事务，每一项都要用户单独确认。选中一个方向不等于同意装一整套。
- **版本以官方发布页为准**：本页不写具体版本号。服务端与客户端、服务端与 SDK 之间存在版本匹配要求，必须在执行时按官方文档核对。
- **Windows 原生支持不一**：Nacos / RocketMQ / ZooKeeper / Seata / SkyWalking 在本机能跑，但都是 `.cmd` 启动脚本 + JDK 依赖；Kafka 官方脚本对 Windows 支持有限，本地跑更常见的是 WSL 或 Docker。**不要把"能在本机跑"说成"生产可用"**。
- **控制台 ≠ 生产**：这些产品的默认口令、无鉴权控制台、默认端口，只适合本地开发。

## 常见组合

| 场景 | 最小候选组合（供勾选） | 需求明确后可选 | 前置 |
| --- | --- | --- | --- |
| 注册与配置中心 | Nacos（单机 standalone） | Consul、Nacos 集群模式 | JDK |
| 消息队列（Java 生态） | RocketMQ（NameServer + Broker） | 事务消息、延迟消息配置 | JDK、`ROCKETMQ_HOME` |
| 消息队列（大数据生态） | Kafka（KRaft 模式可省 ZooKeeper） | Schema Registry、Connect | JDK；Windows 建议 WSL/Docker |
| 消息队列（通用） | RabbitMQ | 管理插件、镜像队列 | **Erlang 必须先装**，版本须匹配 |
| 协调服务 | ZooKeeper（单机） | 集群、ACL | JDK |
| 流量治理 | Sentinel Dashboard | 规则持久化（Nacos） | JDK |
| 分布式事务 | Seata Server | 存储模式（file/db/redis） | JDK、数据库（若用 db 模式） |
| 链路追踪 | SkyWalking（OAP + agent） | ES 存储、UI | JDK、存储 |
| 对象存储 | MinIO（单机单盘） | 纠删码、版本化 | 无 |
| 网关 / 反向代理 | Nginx | 上游负载均衡、TLS | 无 |
| 流控与降级 | Sentinel Dashboard | 规则持久化到 Nacos、集群流控 | JDK |
| 配置中心（多环境） | Apollo（configservice / adminservice / portal） | 多环境命名空间、灰度发布 | MySQL、JDK |
| 任务调度 | XXL-Job（调度中心 + 执行器） | 执行器接入、告警、分片 | JDK、MySQL |
| 服务治理控制台 | Dubbo Admin | 与 Nacos / ZooKeeper 关联查看 | JDK、注册中心 |
| 搜索 | Elasticsearch | Kibana、分词插件 | JDK、较大内存 |

## 安装顺序

1. **JDK 先就位**（除 MinIO / Nginx / RabbitMQ 外，其余都依赖它）。JDK 版本要与各中间件官方要求对齐，不是"越新越好"。
2. **下载与解压**：这些产品多数是"解压即用"，不写系统注册表。安装目录、数据目录、日志目录要分别确认，不要默认塞进安装目录。
3. **先单机、后集群**：本地开发一律先跑单机模式，确认端口与内存够用，再谈集群。
4. **配置读写权限**：配置文件里的数据库口令、JWT 密钥不要进聊天记录与报告；用占位符或环境变量。
5. **验证方式**：不要用"进程起来了"当验证结论。每个组件要有可复现的验证命令或控制台可访问性证据（端口连通 + 页面/接口返回）。
6. **主题 / 队列这类资源的「创建成功」要看路由，不看退出码**：`mqadmin updatetopic` 返回 0 时主题可能并未生效，
   必须用 `topicRoute` 复核；必要时加 `-b 127.0.0.1:10911` 直接指定 Broker，而不是只给 `-c <集群名>`。
   实测（2026-11-17，RocketMQ 5.5.1 / JDK 21 / Windows 11）：`updatetopic -t DevToolsTestTopic -c DefaultCluster`
   退出码 0、无异常输出，但等待 8 秒与再等 8 秒两次 `topicRoute` 均报 `CODE: 17 No topic route info`。
   同一集群下 `TopicTest` 的路由与 Producer 发送正常，说明是创建路径的问题，不是集群故障。
   结论写法应是「创建未生效（原因未定位）」，不要写成「集群不可用」，也不要把退出码 0 当成功。

## 常见默认端口（仅作排障参考，不是承诺）

| 组件 | 默认端口 |
| --- | --- |
| Nacos | 8848（控制台同端口）、9848/9849（2.x 客户端） |
| RocketMQ | 9876（NameServer）、10911（Broker） |
| Kafka | 9092 |
| RabbitMQ | 5672（AMQP）、15672（管理界面） |
| ZooKeeper | 2181 |
| Seata | 8091 |
| SkyWalking | 11800（OAP gRPC）、12800（HTTP）、8080（UI） |
| MinIO | 9000（API）、9001（控制台） |
| Nginx | 80 / 443 |
| Consul | 8500 |
| Sentinel Dashboard | 8080（可用 `-Dserver.port` 改） |
| Apollo | 8080 / 8090 / 8070（portal / configservice / adminservice） |
| XXL-Job 调度中心 | 8080 |
| Dubbo Admin | 8080 |
| Elasticsearch | 9200（HTTP）、9300（节点间） |

端口被占用时**先报告、再问用户换不换**，不要自己改端口了事。

上面有五个产品默认都抢 8080（Sentinel / Apollo portal / XXL-Job / Dubbo Admin / SkyWalking UI）。
同一台机器装两个以上必然冲突，安装顺序里要提前分配端口，而不是装完才发现起不来。

## 安全与合规

- 默认口令（如 Nacos 的 `nacos/nacos`、MinIO 的默认密钥）只能用于本地开发，且必须在报告里点明"未改默认口令"。
- 控制台不要绑到 `0.0.0.0` 后对外暴露；本机开发绑 `127.0.0.1` 即可。
- 删除数据目录前必须单独确认：中间件的数据目录往往不在安装目录下。

## 官方依据

- [Nacos 发布](https://github.com/alibaba/nacos/releases)｜[Nacos 文档](https://nacos.io/docs/latest/)
- [RocketMQ 下载](https://rocketmq.apache.org/download/)｜[RocketMQ 部署](https://rocketmq.apache.org/docs/deploymentOperations/01deploy)
- [Kafka 下载](https://kafka.apache.org/downloads)｜[Kafka 快速开始](https://kafka.apache.org/quickstart)
- [RabbitMQ 下载](https://www.rabbitmq.com/download.html)｜[Erlang 兼容表](https://www.rabbitmq.com/docs/which-erlang)
- [ZooKeeper 发布](https://zookeeper.apache.org/releases.html)
- [Seata 下载](https://seata.apache.org/download/)
- [SkyWalking 下载](https://skywalking.apache.org/downloads/)
- [MinIO 下载](https://min.io/download)
- [Nginx 下载](https://nginx.org/en/download.html)
- [Consul 下载](https://developer.hashicorp.com/consul/downloads)

以上页面在 2026-11-16 可访问；安装前仍需重新核对当前稳定版与系统要求，本页不代替官方文档。
