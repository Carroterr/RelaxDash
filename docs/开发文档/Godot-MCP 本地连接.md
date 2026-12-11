# Godot-MCP 本地连接

RelaxDash 使用 Godot 4.8 .NET 编辑器和 .NET 10 SDK 编译 Godot-MCP 0.45.1。游戏脚本沿用 GDScript。插件位于 `addons/godot_mcp/`，所需的 NuGet 包版本记录在 `RelaxDashGaming.csproj`。[插件发布页](https://github.com/IvanMurzak/Godot-MCP/releases/tag/v0.45.1)

## 在本机使用

1. 双击 `D:\GameDevelop\GameEngine\Godot\RelaxDash-MCP.cmd`。启动器先编译工程，再打开 .NET 编辑器，同时启动本地 MCP 服务。
2. 在 Godot 的 **AI Game Developer** 面板查看连接状态。直接从 VS Code 或 .NET 编辑器打开工程时，可在该面板的 **Custom** 模式下点击 **Start Server**。
3. 保持编辑器打开，在 RelaxDash 项目中新建 Codex 会话。可以输入“用 Godot MCP 列出当前场景的根节点和播放按钮”。

## 连接配置

本机服务使用 GameDev-MCP-Server 9.7.1，仅监听回环地址。Codex 的服务名为 `ai-game-developer`。本机工程对应的地址为 `http://localhost:28494/mcp/p/8e581f26`。端口和项目标识根据工程路径生成。[上游连接说明](https://github.com/IvanMurzak/Godot-MCP/blob/v0.45.1/docs/connection.md)

Godot 把本机令牌保存在 `user://godot-mcp-config.json`。Codex 从工程内的 `.codex/config.toml` 读取地址和认证信息，Git 已忽略该文件。更换机器或移动工程后，可在插件面板中为 Codex 重新配置连接，并更新本机启动器中的工程路径。
