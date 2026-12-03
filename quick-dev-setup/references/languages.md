# 其他语言与移动开发分支

## 共用边界

按目标推荐最小组合，用户勾选后只检测所选软件及同意的必要依赖；不因选择语言就强装 IDE/整套 SDK。执行范围遵守[系统入口](../platforms/README.md)，当前仅已启用的 Windows，本机 Windows 不能本地编译 iOS，必须有合适 macOS/Xcode 或另行授权的远程构建方案，不把生成源码当作 iOS 构建通过。

按[主流程](../SKILL.md)选择 `install` / `cancel` / `replace`；已有工具建议确认复用/取消安装，不自动卸载。所有覆盖先读[覆盖策略](./replacement-policy.md)，确认旧版本与精确路径、共享依赖影响、备份和重新下载安装；不借重装删除项目、SDK 集合或用户缓存。

下载前确认软件、下载暂存、项目、包缓存/SDK/模拟器及测试目录，说明不能迁移的共享系统组件。依赖安装、构建脚本、工具首次初始化可能下载/执行代码或写缓存，须纳入授权；只读检测不运行自动更新/安装。版本不从 IDE SDK 名称推断。

## 只检测勾选项

对所选命令分别使用 `Get-Command -All` 或 `where.exe` 记录解析路径/别名/shim，再用已核实的实际工具查版本。表内命令是按需方法，不是整表批量执行指令。

| 方向 | 版本与路径检测 | 项目/存储约束 |
| --- | --- | --- |
| .NET / C# | `dotnet --info`、`--list-sdks`、`--list-runtimes`；记录主程序路径与各 SDK base path | 项目 global.json、目标框架、架构；NuGet 缓存与所需 SDK，不把 runtime 当 SDK |
| Go | `go version`；在不会自动下载工具链的受控上下文读取 `go env GOROOT GOPATH GOMODCACHE GOCACHE GOTOOLCHAIN` | go.mod/go.work 的 go/toolchain 约束；Go 的自动工具链获取不算只读许可 |
| Rust | `rustc -Vv`、`cargo --version`、`rustup show`、`rustup which rustc`（只对已安装工具链） | rust-toolchain.toml、Cargo.lock；区分 rustup shim 与真实编译器、CARGO_HOME/RUSTUP_HOME |
| PHP / Composer | `php -v`、`php --ini`、`composer --version`；记录 php.exe、Composer 启动器/PHAR 路径 | composer.json/lock、PHP 扩展、线程安全/架构与 Web 服务器 ABI；不输出含秘密的完整 phpinfo/config |
| Flutter / Dart | 已安装 SDK 的版本元数据、flutter/dart 实际路径；`flutter --version` / `dart --version` 需先确认不会触发未授权初始化下载 | pubspec.yaml/lock，SDK/cache/pub 缓存；通常使用 Flutter 配套 Dart，不默认另装另一份 |
| Android | Android Studio About 与安装路径；SDK Manager 已安装清单及 SDK 路径；`adb version`、已安装工具元数据 | Gradle Wrapper、AGP、真实 JDK、SDK platform/build-tools；模拟器镜像/AVD 与 SDK 分别记录 |

找不到命令只能说明当前解析失败，必要时查所选产品安装记录/用户给定路径；不得全盘扫描。检测命令若要求安装/更新/下载就停，记录待授权，不静默继续。

## install / replace 注意与验收

### .NET / C#
- 开发推荐受支持的 .NET SDK，核对 Windows 具体版本和 Visual Studio 兼容性；老 .NET Framework 项目单独处理。编辑器可选 VS Code 或 Visual Studio，并核对 Community/扩展的实际使用许可。
- 官方安装器可能更新/移除同系列旧补丁；先说明实际替换行为，不能以 `install` 保留旧版承诺掩盖。不得移除其他应用共享 runtime；不为安装修改安全防护或注册表更新策略。
- 验收：在确认目录创建最小控制台项目，授权 restore/build/run 后验证输出；SDK 检出不等于能编译。网络 restore 失败与本地 SDK 状态分别记录。

### Go
- 选择项目兼容的受支持版本；不要把新文件解压覆盖旧 Go 树。install 使用独立可行位置，replace 按精确安装方式卸载旧版再安装，不执行文档中的泛化删除命令。
- 项目构建可能自动获取 Go toolchain/模块，先确认策略与网络；不默认改全局代理或关闭校验。
- 验收：确认实际工具链及路径，独立最小标准库程序 build/run；项目依赖测试另获授权，记录目标 GOOS/GOARCH，交叉编译不等于目标可运行。

### Rust
- Windows 按目标 triple 选择 rustup/toolchain；MSVC 目标可能需要 C++ Build Tools/SDK，先列依赖并让用户选择，不自动安装整套 Visual Studio。GNU/MSVC ABI 不混用。
- 不用 `rustup update` 更新全部已有工具链；replace 只移除指定工具链版本，保留管理器、其他目标及项目。Cargo 构建可能运行 build.rs/过程宏，先授权。
- 验收：真实 rustc 路径、host triple；最小 cargo build/run（网络按计划），验证链接器而非只显示版本。

### PHP / Composer
- 使用官方 Windows 二进制，核对 TS/NTS、架构、C runtime 与 Web 服务器集成；Composer 是项目依赖管理器，默认不全局装框架，也不附带强装 Apache/MySQL 套件。
- Composer 安装器先核对官方校验；plugins/scripts 会执行代码，先授权。已有项目遵守 lock，不默认 update；备份 php.ini 后合并，replace 仅移除确认的目标组件/依赖后重新安装，不泛删 vendor，不删源码或业务数据。
- 验收：最小 PHP 脚本、必要扩展；在授权范围 `composer validate` / `check-platform-reqs`，区分依赖未安装、兼容失败和运行成功。

### Flutter / Android
- 先选 Android/Web/Windows 目标；Flutter Windows 桌面需要相应 Visual Studio C++ 工具链，不是 VS Code 本身。Android Studio、SDK、模拟器、JDK/Gradle 版本兼容按官方要求核实；不自动接受许可、启用虚拟化或安装驱动。
- SDK Manager/Flutter doctor 可能初始化缓存、下载或访问设备，先说明并授权；只安装选定 SDK/镜像。replace 保留其他 SDK、AVD、签名密钥与项目，不以重装删除整个 Android 用户目录。
- 验收：授权后 `flutter doctor -v`，区分未选平台警告；对所选目标做最小 build/run。Android 验证明确设备/模拟器与调试许可；只 build 不等于设备运行。iOS 在 Windows 记“平台不支持本地验收”。

## 官方依据（2026-11-10）

已读 [.NET Windows 安装](https://learn.microsoft.com/en-us/dotnet/core/install/windows)、[Go 安装](https://go.dev/doc/install)、[Rust 安装](https://rust-lang.org/tools/install/)、[PHP Windows](https://www.php.net/manual/en/install.windows.php)、[Composer](https://getcomposer.org/doc/00-intro.md)。Go 页面抽取主要展示 Linux 标签，不套用其 shell 删除示例到 Windows。[Flutter 手动安装](https://docs.flutter.dev/install/manual)正文抽取被导航截断，[Android Studio 安装](https://developer.android.com/studio/install)仅获得标题；具体支持矩阵/安装参数执行时仍须核实，不猜精确版本或包 ID。
