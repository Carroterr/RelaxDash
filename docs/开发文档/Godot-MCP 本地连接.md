# Godot-MCP 本地连接

RelaxDash 使用 Godot 4.8 .NET 编辑器和 .NET 10 SDK 编译 Godot-MCP 0.45.1。游戏脚本沿用 GDScript。插件位于 `addons/godot_mcp/`，所需的 NuGet 包版本记录在 `RelaxDashGaming.csproj`。[插件发布页](https://github.com/IvanMurzak/Godot-MCP/releases/tag/v0.45.1)

## 在本机使用

1. 双击桌面的 **RelaxDash - Godot MCP** 快捷方式。它指向 `D:\GameDevelop\GameEngine\Godot\RelaxDash-MCP.cmd`。启动器先编译工程，再用 Godot 4.8 .NET 打开项目并启动本机服务。
2. 检查编辑器右下角的版本号是否带有 `mono`。在右侧 **AI Game Developer** 面板查看连接状态。也可以在输出中查找 `[Godot-MCP] connected.`。
3. 保持编辑器打开，在 RelaxDash 项目中新建 Codex 会话。可以输入“用 Godot MCP 列出当前场景的根节点和播放按钮”。

## 连接配置

本机服务使用 GameDev-MCP-Server 9.7.1，仅监听回环地址。Codex 的服务名为 `ai-game-developer`。本机工程对应的地址为 `http://localhost:28494/mcp/p/8e581f26`。端口和项目标识根据工程路径生成。[上游连接说明](https://github.com/IvanMurzak/Godot-MCP/blob/v0.45.1/docs/connection.md)

Godot 把本机令牌保存在 `user://godot-mcp-config.json`。Codex 从工程内的 `.codex/config.toml` 读取地址和认证信息，Git 已忽略该文件。更换机器或移动工程后，可在插件面板中为 Codex 重新配置连接，并更新本机启动器中的工程路径。

## 启动与排查

- Steam 标准版缺少 C# 脚本加载器。项目通过 `addons/godot_mcp/Editor/plugin_loader.gd` 检查 `CSharpScript`。标准版会跳过 MCP 并在输出中提示启动方法，.NET 版会加载原有的 `GodotMcpPlugin.cs`。更新上游插件时需保留 `plugin.cfg` 的入口和本项目的启动改动。
- 直接打开 .NET 图形编辑器时，插件在 Custom 模式、项目默认的 localhost 地址和有效的令牌配置下自动启动本机服务。`GODOT_MCP_START_SERVER` 的显式设置优先。手动停止后，可在面板中点击 **Start Server**。
- 如果插件已经连接而 Codex 认证失败，检查配置里的 `bearer_token_env_var` 是否指定了尚未设置的环境变量。本机使用项目配置中的 `http_headers` 传递令牌。分享诊断信息时应隐藏令牌。
- 在这台机器上，Godot 4.8 .NET 的无窗口编辑器曾在初始化 C# 工程时报告 `Parameter "_p" is null.`。无窗口测试可给编辑器进程增加 `--language en`，同时设置 `GODOT_MCP_START_SERVER=1`。日常使用的图形编辑器可以继续用中文。
