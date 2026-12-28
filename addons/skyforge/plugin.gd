@tool
extends EditorPlugin
## Enabling the plugin declares Skyforge's global shader parameters in the
## project settings (Shader Globals), so materials that read them compile in
## the editor too. The Skyforge node itself needs no plugin: it registers by
## class_name and adds the globals at run time if they are missing.

const GLOBALS := {
	"skyforge_wind": {"type": "vec4", "value": Vector4(1, 0, 0, 0)},
	"skyforge_wetness": {"type": "float", "value": 0.0},
	"skyforge_snow": {"type": "float", "value": 0.0},
}


func _enable_plugin() -> void:
	var changed := false
	for global_name: String in GLOBALS:
		var setting := "shader_globals/" + global_name
		if not ProjectSettings.has_setting(setting):
			ProjectSettings.set_setting(setting, GLOBALS[global_name])
			changed = true
	if changed:
		ProjectSettings.save()
