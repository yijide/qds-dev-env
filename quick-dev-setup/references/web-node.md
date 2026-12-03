# Web / Node.js 安装分支

## 先推荐，再勾选

按目标给最小清单：Node.js 受支持 LTS + npm；pnpm/Yarn、编辑器及框架均可选。前端可选 Vue + create-vue/Vite、React + Vite 或 Next.js、Angular、Nuxt；API 可选 Express 或 NestJS；TypeScript 按项目需求。不要全选，不把框架默认全局安装。

遵守[主流程](../SKILL.md)的 `install` / `cancel` / `replace`；只检测勾选组件与用户同意的必要依赖。已有环境只建议确认复用或取消安装。覆盖先读[覆盖策略](./replacement-policy.md)，Node 版本管理器只操作目标版本；替换 Vue 等依赖不等于删除项目源码或整个工作区。

## 下载/运行脚手架之前

- 确认 Node 安装与下载暂存目录、项目精确目录、包缓存/store 路径、依赖作用域（指定 workspace/项目，或另获授权的全局 CLI）。既有项目先读取依赖声明、锁文件、workspace 配置、`engines`、`packageManager`、版本管理器约束；不扫描无关项目，不输出 npm 认证配置。
- Node LTS 必须同时满足所选框架/构建工具的当前 Node 支持范围，不机械选择最高版本。npm 与 Node 版本分别记录；pnpm/Yarn 根据锁文件和项目约定择一，不默认并装多套。
- 不假设 Node 自带或已启用 Corepack。仅当用户选择相应管理方式时检测 Corepack；安装/启用、下载包管理器及 shim/PATH 变更另列计划。版本探测若会自动下载或写缓存，应停止，转为安装阶段授权，不能冒充只读检测。
- 脚手架、`npm create`/`npx`/`npm exec`、包安装 lifecycle、项目 scripts 会执行本地或下载代码。先核实发布者/准确版本、说明网络和文件影响并获授权；不以“查版本”运行可能下载执行的 npx。项目自身脚本也须审阅，不能自动信任。
- 框架依赖默认项目局部；既有项目遵守原锁文件/包管理器/workspace 版本，不混用锁文件、不默认 `update`/`audit fix --force`。`npm ci` 会删除重建 node_modules，也可能运行脚本，须明确授权；禁用脚本只表示依赖未完整构建，不能宣称验收通过。

## 只检测所选组件的版本与实际路径

| 所选对象 | 方法与证据 |
| --- | --- |
| Node / npm | `Get-Command node,npm -All` 或 `where.exe`，按选择缩减；`node --version`、`node -p "process.execPath"`、`npm --version`；区分真实二进制与 shim |
| pnpm / Yarn | 已安装且不会触发下载的 `--version`；记录命令路径、项目固定版本及实际启动入口，不能把全局版本当 workspace 版本 |
| Vue / React / Next / Nuxt / Angular / Express / NestJS | 在明确项目/workspace 用既有管理器的只读 list 命令（如 `npm ls vue --depth=0`），结合实际已安装包元数据与解析路径；没有依赖树时记“声明/锁定但未安装” |
| TypeScript / Vite / CLI | 读取实际安装包版本和局部可执行入口；必要时经脚本执行授权调用已有局部 CLI `--version`，不自动下载全局 CLI |

Vue 必须报告实际 installed 版本和对应包路径；`package.json` 的 `^`/`~` 范围不是安装版本，锁文件版本也不能单独证明磁盘上已安装。pnpm 链接/store 和 Yarn PnP 需说明实际解析方式，不能假设总有 node_modules。多个 workspace 版本分别标明。

## 分支 install / replace 与验收

| 方向 | 安装/替换注意 | 最小验收 |
| --- | --- | --- |
| Node / 包管理器 | 官方发行与签名/校验；原安装器可能原位升级，须转 `replace` 确认；保留其他版本/全局包清单，不自动卸载 | 新终端核对实际路径、版本，运行最小 JS；npm/已选管理器可正常读取项目 |
| Vue | 官方 create-vue 生成 Vite 项目；准确脚手架版本及 Router/Pinia/TS/测试选项逐项选；不默认旧 Vue CLI | 实际 Vue/Vite installed 版本、局部路径，授权 build 与页面渲染；仅 package.json 声明不算通过 |
| React | 基础 SPA/学习可选 Vite；需要路由/服务端能力可选 Next.js，说明两种方案差异，不默认旧 Create React App | 实际 react/react-dom 及构建工具版本，build，浏览器渲染；Next 服务端能力另验 |
| Angular | 核对 Angular/CLI/Node/TypeScript/RxJS 官方兼容矩阵；CLI 优先项目/一次性受控执行，不默认全局 | 实际框架与 CLI 版本、构建和页面；不因全局 ng 存在就判项目可用 |
| Nuxt | 遵守当前官方脚手架和 Node 要求；与普通 Vue/Vite 是不同项目方案，不混写已有配置 | 实际 nuxt/vue 版本、build，以及选定运行模式页面 |
| TypeScript | 按框架约束装项目开发依赖；不为“最新版”破坏 Angular 等限制 | 使用已安装局部编译器做类型检查；区分 Vite 转译成功与类型检查通过 |
| Express / NestJS | Express 最小局部依赖；Nest 按官方脚手架/CLI且不默认全局；端口仅本机 | 实际 express 或 @nestjs/core 版本；build（适用时）、启动、HTTP 请求响应 |

所有测试使用用户确认目录；构建、开发服务和端口需授权，默认仅本机，不自动开放网络。记录本次服务进程与实际 URL，结束后仅停止本次获准启动的服务。网络下载失败、代码构建失败、浏览器待验分别报告；替换须备份依赖声明/锁文件并仅移除指定依赖后重新安装，不删除 src 或整个 node_modules 冒充单依赖覆盖。

## 官方依据与读取边界（2026-11-10）

已读 [Node 下载](https://nodejs.org/en/download)、[Vue 快速开始](https://vuejs.org/guide/quick-start.html)、[React 创建应用](https://react.dev/learn/creating-a-react-app)、[Angular 兼容矩阵](https://angular.dev/reference/versions)。Node/Corepack 页面本次跨站跳转未读取，不据此宣称自带。

执行所选方案时再读 [Vite](https://vite.dev/guide/)、[Next.js](https://nextjs.org/docs/app/getting-started/installation)、[Nuxt](https://nuxt.com/docs/getting-started/installation)、[TypeScript](https://www.typescriptlang.org/download/)、[Express](https://expressjs.com/en/starter/installing.html)、[NestJS](https://docs.nestjs.com/first-steps)、[pnpm](https://pnpm.io/installation)、[Yarn](https://yarnpkg.com/getting-started/install)；这些是官方待核验入口，不代表本次已读取或固定最新版本/包 ID。
