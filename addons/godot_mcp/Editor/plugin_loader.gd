@tool
extends EditorPlugin


func _enter_tree() -> void:
	# 标准版编辑器没有 C# 加载器，必须在读取 .cs 文件之前判断。
	if not ClassDB.class_exists(&"CSharpScript"):
		print("[Godot-MCP] 当前编辑器不支持 C#。请用 RelaxDash-MCP.cmd 打开项目以使用 MCP。")
		return

	var plugin_script := load("res://addons/godot_mcp/Editor/GodotMcpPlugin.cs") as Script
	if plugin_script == null or not plugin_script.can_instantiate():
		push_error("[Godot-MCP] 无法实例化 C# 插件。请先编译 RelaxDashGaming.csproj，再重新打开项目。")
		return

	add_child(plugin_script.new())
