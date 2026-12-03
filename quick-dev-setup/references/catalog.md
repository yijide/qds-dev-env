# 开发方向与组件目录

维护核查：2026-11-10。目录用于先推荐、再由用户勾选；不是整套默认安装列表。推荐之后才能检测已选组件。`install` / `cancel` / `replace` 均遵循 [主流程](../SKILL.md)。

## 调研依据与措辞边界

本次读取 [Stack Overflow 2025 技术调查](https://survey.stackoverflow.co/2025/technology/)。它统计受访者过去一年使用的技术，不是全球市场份额，也不能证明 2026 年此刻的企业采购排名。可读取的语言数据包括：JavaScript 66%、Python 57.9%、TypeScript 43.6%、Java 29.4%、C# 27.8%、C++ 23.5%、C 22%、PHP 18.9%、Go 16.4%、Rust 14.8%（All Respondents 口径；语言题 31,771 份回复）。因此本目录覆盖这些常用方向，而不声称其中一个“最稳定”或“企业最多”。

本次检索工具不可用，但通过官方 URL 直接获取了调查页及部分产品文档。调查页面抓取有截断，不为未读到的框架/数据库编造百分比；Vue 等为用户点名与生态覆盖项，以下“常见候选”不构成排名。版本必须执行时核实，不把历史 Java 测试的具体版本当作新安装默认值。

## 推荐矩阵

| 方向 | 最小候选组合（供勾选） | 需求明确后可选 | 参考 |
| --- | --- | --- | --- |
| Java 后端 | JDK、Maven或项目Wrapper | IDEA、Gradle、Spring Boot、数据库驱动、Git | [Java](./java.md) |
| Vue 前端 | Node.js LTS、npm、项目级 Vue + Vite/create-vue | TypeScript、Vue Router、Pinia、VS Code、Git、Nuxt（SSR） | [Web/Node](./web-node.md) |
| React 前端 | Node.js LTS、npm、React + Vite（学习/SPA）或 Next.js 等适合项目的框架 | TypeScript、VS Code、Git、路由/测试工具 | [Web/Node](./web-node.md) |
| Angular 前端 | 兼容的 Node.js、一个包管理器、项目级 Angular/CLI | TypeScript（配套）、VS Code、Git | [Web/Node](./web-node.md) |
| Node 后端/全栈 | Node.js LTS、npm、Express 或 NestJS（选一个） | TypeScript、pnpm、数据库、Docker、API 客户端 | [Web/Node](./web-node.md) |
| Python | CPython、项目 venv、pip | PyCharm/VS Code、Jupyter、pandas/NumPy、FastAPI/Django、PyTorch按需求 | [Python](./python.md) |
| C/C++ | 一套 GCC/Clang/MSVC 工具链、匹配调试器 | VS Code/Visual Studio、CMake、Ninja、测试框架 | [C/C++](./c.md) |
| .NET / C# | .NET SDK（开发不是仅Runtime） | Visual Studio/VS Code、ASP.NET Core、数据库 | [语言](./languages.md) |
| Go | Go SDK | VS Code + Go 扩展、Git | [语言](./languages.md) |
| Rust | rustup 管理的 Rust/cargo、所选目标链接工具链 | VS Code + rust-analyzer、Build Tools（Windows MSVC目标需要） | [语言](./languages.md) |
| PHP | PHP、项目 Composer（如需要） | VS Code/PhpStorm、Laravel/Symfony、数据库 | [语言](./languages.md) |
| SQL/文档数据库 | MySQL / PostgreSQL / SQLite / MongoDB（按用途选） | DBeaver、官方GUI、应用驱动 | [数据库](./database.md) |
| 缓存 | Redis（官方支持的Windows路线，常依赖容器） | Docker Desktop；需额外虚拟化确认 | [数据库](./database.md) |
| Android | Android Studio、Android SDK、兼容JDK/Gradle | 模拟器、设备调试、Git | [语言](./languages.md) |
| Flutter | Flutter/Dart、对应目标SDK | Android Studio/VS Code、Android SDK、Windows桌面Build Tools | [语言](./languages.md) |
| 通用协作与部署 | Git、用户选择的编辑器 | Docker Desktop/Compose、Postman、DBeaver | [通用工具](./devtools.md) |
| 微服务 / 中间件 | JDK、Nacos（或 Consul）、一个消息队列 | Sentinel、Seata、SkyWalking、MinIO、Nginx、Docker Desktop | [微服务](./microservice.md) |

不要同时默认安装 npm、pnpm、Yarn；npm随Node可用时先复用，项目指定另一个管理器再确认。Vue/React/Angular/Nuxt/Next/Express 等安装在项目中，必须先确认项目目录，报告版本与实际解析路径。

## 官方依据（本次已读取的重点入口）

- [Node 发布与维护状态](https://nodejs.org/en/about/previous-releases)：优先受支持 Active/Maintenance LTS，需符合框架最低要求。
- [Vue 快速开始](https://vuejs.org/guide/quick-start.html)：官方脚手架与 Node 前提，项目级构建路线。
- [React 从零搭建](https://react.dev/learn/build-a-react-app-from-scratch)：Vite 等构建工具与框架取舍，不能把纯 React 当完整全栈方案。
- [.NET Windows 安装](https://learn.microsoft.com/en-us/dotnet/core/install/windows)：SDK/Runtime差别、系统级安装权限及不同路径模式。
- [Go 安装](https://go.dev/doc/install)：按系统选择安装方法。

其他产品的官方入口与核实边界见分支和 [软件来源](./software-sources.md)。未成功读取正文的页面仅作发现入口，不代表其当前版本、许可或 Windows 支持已验证。

## 首轮展示示例

用户：“我要做 Vue 网站。”

> 推荐 Node.js LTS + npm + 项目级 Vue/Vite。可选 TypeScript、VS Code、Git；需要路由或状态管理时再选 Vue Router/Pinia。请选择本次要检测和安装的组件；已有项目请提供目录，否则稍后确认新项目位置。选择后我再检测对应组件的版本与路径。

用户选 Node/npm/Vue 后，不检测 Python、数据库、Docker 或未选的 IDE。Node 属于已解释的必要依赖，若用户不选 Node 且无可用运行时，应说明限制，而不是擅自安装。
