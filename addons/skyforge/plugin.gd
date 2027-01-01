@tool
extends EditorPlugin
## Enabling the plugin declares Skyforge's global shader parameters in the
## project settings (Shader Globals), so materials that read them compile in
## the editor too. The editor declares any that are missing each time it opens
## with the plugin on, as a newer Skyforge may bring one (0.4.3 brought
## skyforge_rain). The Skyforge node itself needs no plugin: it registers by
## class_name and adds the globals at run time if they are missing.

const GLOBALS := {
	"skyforge_wind": {"type": "vec4", "value": Vector4(1, 0, 0, 0)},
	"skyforge_wetness": {"type": "float", "value": 0.0},
	"skyforge_snow": {"type": "float", "value": 0.0},
	"skyforge_rain": {"type": "float", "value": 0.0},
}


func _enter_tree() -> void:
	_declare_globals()


func _enable_plugin() -> void:
	_declare_globals()


func _declare_globals() -> void:
	var changed := false
	for global_name: String in GLOBALS:
		var setting := "shader_globals/" + global_name
		if not ProjectSettings.has_setting(setting):
			ProjectSettings.set_setting(setting, GLOBALS[global_name])
			changed = true
	if changed:
		ProjectSettings.save()
