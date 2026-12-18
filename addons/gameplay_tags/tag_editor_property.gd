@tool
## Custom [EditorProperty] providing a lazy-loaded hierarchical dropdown tree and tag pills.
##
## Supports single-tag selection ([code]single_mode = true[/code]) and multi-tag selection
## ([code]single_mode = false[/code]) with in-place filtering and O(1) checkbox synchronization.[br][br]
## [b]Highlights:[/b][br]
## - The tree is built on the first click only and collapsed to the current selection.[br]
## - Tags that are not registered in [ProjectSettings] are shown in orange (typos, renamed tags).[br]
## - New tags can be registered directly from the popup (saved to [ProjectSettings] immediately).[br]
## - The popup flips upwards when there is no room below the button.[br]
## - Pill buttons are pooled and reused instead of being freed and recreated.
extends EditorProperty

const _Settings := preload("res://addons/gameplay_tags/gameplay_tag_settings.gd")

const POPUP_MIN_WIDTH: int = 300
const POPUP_HEIGHT: int = 380
const UNREGISTERED_COLOR := Color(1.0, 0.62, 0.42)
const ERROR_COLOR := Color(1.0, 0.45, 0.4)
const SUCCESS_COLOR := Color(0.55, 0.9, 0.6)
const CONTEXT_ADD := 0
const CONTEXT_RENAME := 1
const CONTEXT_DELETE := 2

var _single_mode: bool = false

var _open_button: Button
var _inline_clear_button: Button
var _pills_container: HFlowContainer
var _pills: Array[Button] = []

var _popup: PopupPanel
var _search_edit: LineEdit
var _new_tag_edit: LineEdit
var _status_label: Label
var _tree: Tree
var _context_menu: PopupMenu
var _rename_dialog: ConfirmationDialog
var _rename_edit: LineEdit
var _delete_dialog: ConfirmationDialog
var _context_tag: StringName = &""
var _pending_delete_tag: StringName = &""
var _new_tag_parent: StringName = &""

var _selected_set: Dictionary = {} # { StringName: true }
var _item_by_tag: Dictionary = {}  # { StringName: TreeItem }
var _is_updating: bool = false
var _tree_built: bool = false


func _init(single_mode: bool = false) -> void:
	_single_mode = single_mode

	if _single_mode:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		add_child(row)

		_open_button = Button.new()
		_open_button.text = "None (Select Tag...)"
		_open_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_open_button.clip_text = true
		_open_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_open_button.pressed.connect(_on_open_button_pressed)
		row.add_child(_open_button)
		add_focusable(_open_button)

		_inline_clear_button = Button.new()
		_inline_clear_button.text = "×"
		_inline_clear_button.tooltip_text = "Clear Tag"
		_inline_clear_button.visible = false
		_inline_clear_button.pressed.connect(_on_clear_all_pressed)
		row.add_child(_inline_clear_button)
	else:
		_open_button = Button.new()
		_open_button.text = "Select Tags..."
		_open_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_open_button.clip_text = true
		_open_button.pressed.connect(_on_open_button_pressed)
		add_child(_open_button)
		add_focusable(_open_button)

		_pills_container = HFlowContainer.new()
		_pills_container.add_theme_constant_override("h_separation", 4)
		_pills_container.add_theme_constant_override("v_separation", 4)
		add_child(_pills_container)
		set_bottom_editor(_pills_container)


func _exit_tree() -> void:
	if ProjectSettings.settings_changed.is_connected(_on_project_settings_changed):
		ProjectSettings.settings_changed.disconnect(_on_project_settings_changed)
	if is_instance_valid(_popup):
		_popup.queue_free()


func _update_property() -> void:
	if _is_updating:
		return

	var edited_obj: Object = get_edited_object()
	if not edited_obj:
		return

	_is_updating = true
	_selected_set.clear()

	var raw_val: Variant = edited_obj.get(get_edited_property())

	if _single_mode:
		if raw_val is StringName or raw_val is String:
			var single_tag := StringName(raw_val)
			if single_tag != &"":
				_selected_set[single_tag] = true
		_update_single_display()
	else:
		if raw_val is Array:
			for entry: Variant in raw_val:
				if entry is StringName or entry is String:
					var tag_sn := StringName(entry)
					if tag_sn != &"":
						_selected_set[tag_sn] = true
		_rebuild_pills()

	if _tree_built:
		_sync_tree_checks()

	_is_updating = false


# --- Popup ---

func _on_open_button_pressed() -> void:
	if not _popup:
		_build_popup_ui()

	if not _tree_built:
		_build_tag_tree()
	else:
		_sync_tree_checks()

	_search_edit.clear()
	_new_tag_edit.clear()
	_new_tag_parent = &""
	_new_tag_edit.placeholder_text = "New tag (e.g. State.Debuff.Burning)"
	_status_label.visible = false
	_apply_filter("")

	_show_popup()
	_search_edit.grab_focus()


func _show_popup() -> void:
	# get_screen_position() بترجع إحداثيات الشاشة، أو إحداثيات الـ viewport لو المحرر بيدمج
	# النوافذ الفرعية. وده بالظبط الإحداثيات اللي popup() متوقعاها في الحالتين.
	var btn_rect := Rect2(_open_button.get_screen_position(), _open_button.size)
	var popup_width: int = maxi(int(btn_rect.size.x), POPUP_MIN_WIDTH)
	var bounds: Rect2i = _get_popup_bounds()

	var pos := Vector2i(int(btn_rect.position.x), int(btn_rect.end.y) + 2)
	# لو مفيش مكان تحت الزر، القائمة تتفتح لفوق.
	if pos.y + POPUP_HEIGHT > bounds.end.y:
		pos.y = maxi(bounds.position.y, int(btn_rect.position.y) - POPUP_HEIGHT - 2)
	pos.x = clampi(pos.x, bounds.position.x, maxi(bounds.position.x, bounds.end.x - popup_width))

	_popup.popup(Rect2i(pos, Vector2i(popup_width, POPUP_HEIGHT)))


# المساحة المتاحة للقائمة: حجم نافذة المحرر لو النوافذ الفرعية مدمجة، وإلا مساحة الشاشة المتاحة.
func _get_popup_bounds() -> Rect2i:
	var window: Window = get_window()
	if window == null:
		return DisplayServer.screen_get_usable_rect()
	if window.is_embedding_subwindows():
		return Rect2i(Vector2i.ZERO, window.size)
	return DisplayServer.screen_get_usable_rect(window.current_screen)


func _build_popup_ui() -> void:
	_popup = PopupPanel.new()
	add_child(_popup)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vbox.add_theme_constant_override("separation", 6)
	_popup.add_child(vbox)

	var top_bar := HBoxContainer.new()
	vbox.add_child(top_bar)

	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "Filter tags..."
	_search_edit.clear_button_enabled = true
	_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_edit.text_changed.connect(_apply_filter)
	top_bar.add_child(_search_edit)

	var clear_btn := Button.new()
	clear_btn.text = "Clear"
	clear_btn.tooltip_text = "Clear selection"
	clear_btn.pressed.connect(_on_clear_all_pressed)
	top_bar.add_child(clear_btn)

	var tree_viewport := Control.new()
	tree_viewport.custom_minimum_size = Vector2(0, 220)
	tree_viewport.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(tree_viewport)

	_tree = Tree.new()
	_tree.hide_root = true
	_tree.columns = 1
	_tree.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tree.item_edited.connect(_on_tree_item_edited)
	_tree.gui_input.connect(_on_tree_gui_input)
	tree_viewport.add_child(_tree)

	_context_menu = PopupMenu.new()
	_context_menu.add_item("Add", CONTEXT_ADD)
	_context_menu.add_item("Delete", CONTEXT_DELETE)
	_context_menu.add_item("Rename", CONTEXT_RENAME)
	_context_menu.id_pressed.connect(_on_context_menu_id_pressed)
	_popup.add_child(_context_menu)

	_rename_dialog = ConfirmationDialog.new()
	_rename_dialog.title = "Rename Gameplay Tag"
	_rename_dialog.ok_button_text = "Rename"
	_rename_edit = LineEdit.new()
	_rename_edit.custom_minimum_size = Vector2(300, 0)
	_rename_edit.placeholder_text = "New tag name"
	_rename_edit.text_submitted.connect(_on_rename_submitted)
	_rename_dialog.add_child(_rename_edit)
	_rename_dialog.confirmed.connect(_on_rename_confirmed)
	add_child(_rename_dialog)

	_delete_dialog = ConfirmationDialog.new()
	_delete_dialog.title = "Delete Gameplay Tag"
	_delete_dialog.ok_button_text = "Delete"
	_delete_dialog.confirmed.connect(_on_delete_confirmed)
	add_child(_delete_dialog)

	var add_bar := HBoxContainer.new()
	vbox.add_child(add_bar)

	_new_tag_edit = LineEdit.new()
	_new_tag_edit.placeholder_text = "New tag (e.g. State.Debuff.Burning)"
	_new_tag_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_new_tag_edit.text_submitted.connect(_on_add_tag_requested)
	add_bar.add_child(_new_tag_edit)

	var add_btn := Button.new()
	add_btn.text = "Add"
	add_btn.tooltip_text = "Register this tag in Project Settings"
	add_btn.pressed.connect(_on_add_tag_requested)
	add_bar.add_child(add_btn)

	_status_label = Label.new()
	_status_label.visible = false
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_status_label)

	if not ProjectSettings.settings_changed.is_connected(_on_project_settings_changed):
		ProjectSettings.settings_changed.connect(_on_project_settings_changed)


func _build_tag_tree() -> void:
	_tree.clear()
	_item_by_tag.clear()

	var root: TreeItem = _tree.create_item()
	var sorted_tags: Array = Array(_Settings.get_registered_tags())
	sorted_tags.sort()

	var branch_cache: Dictionary = {} # { String: TreeItem }

	for tag_variant: Variant in sorted_tags:
		var parts: PackedStringArray = String(tag_variant).split(".", false)
		var parent_item: TreeItem = root
		var accumulated_path: String = ""

		for i: int in parts.size():
			var part: String = parts[i]
			accumulated_path = part if i == 0 else (accumulated_path + "." + part)
			var tag_sn: StringName = StringName(accumulated_path)

			var item: TreeItem = branch_cache.get(accumulated_path)
			if not item:
				item = _tree.create_item(parent_item)
				item.set_cell_mode(0, TreeItem.CELL_MODE_CHECK)
				item.set_editable(0, true)
				item.set_text(0, part)
				item.set_tooltip_text(0, accumulated_path)
				item.set_metadata(0, tag_sn)
				branch_cache[accumulated_path] = item
				_item_by_tag[tag_sn] = item

			item.set_checked(0, _selected_set.has(tag_sn))
			parent_item = item

	_tree_built = true
	_collapse_to_selection()


func _sync_tree_checks() -> void:
	for tag_sn: StringName in _item_by_tag:
		var item: TreeItem = _item_by_tag[tag_sn]
		item.set_checked(0, _selected_set.has(tag_sn))


# يطوي كل الفروع ويفتح بس الفروع اللي فيها تاجات متحددة.
func _collapse_to_selection() -> void:
	if not _tree_built:
		return
	var root: TreeItem = _tree.get_root()
	if not root:
		return

	_set_branches_collapsed(root, true)

	for tag_sn: StringName in _selected_set:
		var item: TreeItem = _item_by_tag.get(tag_sn)
		var ancestor: TreeItem = null
		if item:
			ancestor = item.get_parent()
		while ancestor and ancestor != root:
			ancestor.collapsed = false
			ancestor = ancestor.get_parent()


func _set_branches_collapsed(item: TreeItem, value: bool) -> void:
	var child: TreeItem = item.get_first_child()
	while child:
		if child.get_child_count() > 0:
			child.collapsed = value
			_set_branches_collapsed(child, value)
		child = child.get_next()


# --- Selection ---

func _on_tree_item_edited() -> void:
	if _is_updating:
		return

	var edited: TreeItem = _tree.get_edited()
	if not edited:
		return

	var tag_sn: StringName = edited.get_metadata(0)
	var is_checked: bool = edited.is_checked(0)

	if _single_mode:
		if is_checked:
			for prev_tag: StringName in _selected_set:
				if prev_tag != tag_sn and _item_by_tag.has(prev_tag):
					var prev_item: TreeItem = _item_by_tag[prev_tag]
					prev_item.set_checked(0, false)

			_selected_set.clear()
			_selected_set[tag_sn] = true
			_commit_changes()
			_popup.hide()
		else:
			_selected_set.erase(tag_sn)
			_commit_changes()
	else:
		if is_checked:
			_selected_set[tag_sn] = true
		else:
			_selected_set.erase(tag_sn)
		_commit_changes()


func _on_clear_all_pressed() -> void:
	if _selected_set.is_empty():
		return
	_selected_set.clear()
	if _tree_built:
		_sync_tree_checks()
	_commit_changes()


func _on_add_tag_requested(_submitted_text: String = "") -> void:
	var tag_input: String = _Settings.normalize_tag(_new_tag_edit.text)
	var tag: String = tag_input
	if not _new_tag_parent.is_empty():
		if tag_input.contains("."):
			_show_status("Enter one child name without dots.", true)
			return
		tag = "%s.%s" % [String(_new_tag_parent), tag_input]
	if tag.is_empty():
		return

	if not _Settings.is_valid_tag(tag):
		_show_status("Invalid tag. Use letters, digits and underscores separated by dots.", true)
		return

	if not _Settings.register_tag(tag):
		_show_status("Could not save the tag to Project Settings.", true)
		return

	_new_tag_edit.clear()
	_new_tag_parent = &""
	_new_tag_edit.placeholder_text = "New tag (e.g. State.Debuff.Burning)"
	_build_tag_tree()
	_select_tag(StringName(tag))
	_show_status("Registered '%s'." % tag, false)


func _on_tree_gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mouse_event := event as InputEventMouseButton
	# Open on release so the same right-click's release cannot dismiss the popup as an outside click.
	if mouse_event.button_index != MOUSE_BUTTON_RIGHT or mouse_event.pressed:
		return

	var item: TreeItem = _tree.get_item_at_position(mouse_event.position)
	if not item or item == _tree.get_root():
		return
	_context_tag = StringName(item.get_metadata(0))
	_tree.set_selected(item, 0)
	_context_menu.position = DisplayServer.mouse_get_position()
	_context_menu.reset_size()
	_tree.accept_event()
	_context_menu.call_deferred("popup", Rect2i(_context_menu.position, Vector2i.ZERO))


func _on_context_menu_id_pressed(id: int) -> void:
	if _context_tag.is_empty():
		return
	match id:
		CONTEXT_ADD:
			_new_tag_parent = _context_tag
			_new_tag_edit.clear()
			_new_tag_edit.placeholder_text = "Child name under %s" % String(_context_tag)
			_show_status("Enter a child name, then click Add.", false)
			_new_tag_edit.grab_focus.call_deferred()
		CONTEXT_RENAME:
			var path_parts := String(_context_tag).split(".", false)
			_rename_edit.text = path_parts[path_parts.size() - 1]
			_rename_dialog.dialog_text = "Rename '%s' and its descendants. Enter a single segment name:" % String(_context_tag)
			_rename_dialog.popup_centered()
			_rename_edit.grab_focus()
			_rename_edit.select_all()
		CONTEXT_DELETE:
			_pending_delete_tag = _context_tag
			_delete_dialog.dialog_text = "Delete '%s' and all of its descendant tags?" % String(_context_tag)
			_delete_dialog.popup_centered()


func _on_rename_submitted(_text: String) -> void:
	_on_rename_confirmed()
	_rename_dialog.hide()


func _on_rename_confirmed() -> void:
	var new_segment: String = _Settings.normalize_tag(_rename_edit.text)
	if new_segment.is_empty() or new_segment.contains(".") or not _Settings.is_valid_tag(new_segment):
		_show_status("Enter a valid single tag name (letters, digits, underscores).", true)
		return
	var old_path: String = String(_context_tag)
	var last_dot: int = old_path.rfind(".")
	var parent_path: String = old_path.substr(0, last_dot) if last_dot >= 0 else ""
	var new_path: String = new_segment if parent_path.is_empty() else "%s.%s" % [parent_path, new_segment]
	if new_path == old_path:
		return
	if not _rename_tag_family(old_path, new_path):
		_show_status("Could not rename: the new tag path already exists or could not be saved.", true)
		return

	var selected_tags: Array[StringName] = []
	for tag_variant: Variant in _selected_set.keys():
		var selected: String = String(tag_variant)
		if selected == old_path or selected.begins_with(old_path + "."):
			selected = new_path + selected.substr(old_path.length())
			selected_tags.append(StringName(selected))
			_selected_set.erase(tag_variant)
	for renamed_tag: StringName in selected_tags:
		_selected_set[renamed_tag] = true
	_refresh_tag_tree()
	_show_status("Renamed '%s' to '%s'." % [old_path, new_path], false)


func _on_delete_confirmed() -> void:
	var deleted_path: String = String(_pending_delete_tag)
	if not _delete_tag_family(deleted_path):
		_show_status("Could not delete the tag family from Project Settings.", true)
		return
	for selected_variant: Variant in _selected_set.keys():
		var selected: String = String(selected_variant)
		if selected == deleted_path or selected.begins_with(deleted_path + "."):
			_selected_set.erase(selected_variant)
	_refresh_tag_tree()
	_show_status("Deleted '%s' and its descendants." % deleted_path, false)


func _rename_tag_family(old_path: String, new_path: String) -> bool:
	var tags: PackedStringArray = _Settings.get_registered_tags()
	var replacements: Dictionary[String, String] = {}
	for tag: String in tags:
		if tag == old_path or tag.begins_with(old_path + "."):
			replacements[tag] = new_path + tag.substr(old_path.length())
	if replacements.is_empty():
		return false
	replacements[old_path] = new_path
	for tag: String in tags:
		if replacements.values().has(tag) and not replacements.has(tag):
			return false

	var renamed_tags := PackedStringArray()
	for tag: String in tags:
		renamed_tags.append(replacements.get(tag, tag))
	var original_tags: PackedStringArray = tags.duplicate()
	var original_redirects: Dictionary = ProjectSettings.get_setting(_Settings.SETTING_REDIRECTS, {}).duplicate()
	ProjectSettings.set_setting(_Settings.SETTING_TAGS, renamed_tags)
	var redirects: Dictionary = original_redirects.duplicate()
	for old_tag: String in replacements:
		redirects[old_tag] = replacements[old_tag]
	ProjectSettings.set_setting(_Settings.SETTING_REDIRECTS, redirects)
	_Settings.invalidate_cache()
	var save_error: Error = ProjectSettings.save()
	if save_error != OK:
		ProjectSettings.set_setting(_Settings.SETTING_TAGS, original_tags)
		ProjectSettings.set_setting(_Settings.SETTING_REDIRECTS, original_redirects)
		_Settings.invalidate_cache()
		return false
	return true


func _delete_tag_family(tag_path: String) -> bool:
	var remaining := PackedStringArray()
	var removed: bool = false
	for tag: String in _Settings.get_registered_tags():
		if tag == tag_path or tag.begins_with(tag_path + "."):
			removed = true
		else:
			remaining.append(tag)
	if not removed:
		return false
	var original_tags: PackedStringArray = _Settings.get_registered_tags()
	ProjectSettings.set_setting(_Settings.SETTING_TAGS, remaining)
	_Settings.invalidate_cache()
	var save_error: Error = ProjectSettings.save()
	if save_error != OK:
		ProjectSettings.set_setting(_Settings.SETTING_TAGS, original_tags)
		_Settings.invalidate_cache()
		return false
	return true


func _refresh_tag_tree() -> void:
	_tree_built = false
	_build_tag_tree()
	_sync_tree_checks()
	_commit_changes()
	_apply_filter(_search_edit.text)


func _select_tag(tag_sn: StringName) -> void:
	if _single_mode:
		_selected_set.clear()
	_selected_set[tag_sn] = true

	_sync_tree_checks()
	_collapse_to_selection()
	_commit_changes()

	if _single_mode:
		_popup.hide()


func _show_status(text: String, is_error: bool) -> void:
	_status_label.text = text
	_status_label.add_theme_color_override("font_color", ERROR_COLOR if is_error else SUCCESS_COLOR)
	_status_label.visible = true


func _commit_changes() -> void:
	_is_updating = true

	if _single_mode:
		var chosen: StringName = &""
		if not _selected_set.is_empty():
			chosen = StringName(_selected_set.keys()[0])
		_update_single_display()
		emit_changed(get_edited_property(), chosen)
	else:
		var result: Array[StringName] = []
		for tag_variant: Variant in _selected_set.keys():
			result.append(StringName(tag_variant))
		result.sort()
		_rebuild_pills()
		emit_changed(get_edited_property(), result)

	_is_updating = false


# --- Display ---

func _update_single_display() -> void:
	if _selected_set.is_empty():
		_open_button.text = "None (Select Tag...)"
		_open_button.tooltip_text = ""
		_inline_clear_button.visible = false
		_apply_registered_style(_open_button, true)
		return

	var chosen: StringName = StringName(_selected_set.keys()[0])
	var registered: bool = _Settings.get_registered_lookup().has(chosen)
	_open_button.text = String(chosen)
	_open_button.tooltip_text = String(chosen) if registered else "%s\n(not registered in Project Settings)" % String(chosen)
	_inline_clear_button.visible = true
	_apply_registered_style(_open_button, registered)


func _rebuild_pills() -> void:
	var count: int = _selected_set.size()
	_open_button.text = "Select Tags... (%d)" % count if count > 0 else "Select Tags..."
	_pills_container.visible = count > 0

	var sorted_keys: Array = _selected_set.keys()
	sorted_keys.sort()
	var lookup: Dictionary = _Settings.get_registered_lookup()

	for i: int in sorted_keys.size():
		var tag_sn: StringName = sorted_keys[i]
		var registered: bool = lookup.has(tag_sn)
		var pill: Button = _get_or_create_pill(i)
		pill.visible = true
		pill.set_meta(&"tag", tag_sn)
		pill.text = "%s  ×" % String(tag_sn)
		pill.tooltip_text = ("Click to remove %s" % String(tag_sn)) if registered else ("Click to remove %s\n(not registered in Project Settings)" % String(tag_sn))
		_apply_registered_style(pill, registered)

	# البلولات الزيادة بتتخفي بدل ما تتمسح، وتتستخدم تاني لو العدد زاد.
	for i: int in range(sorted_keys.size(), _pills.size()):
		_pills[i].visible = false


func _get_or_create_pill(index: int) -> Button:
	while _pills.size() <= index:
		var pill := Button.new()
		pill.add_theme_font_size_override("font_size", 11)
		pill.pressed.connect(_on_pill_pressed.bind(pill))
		_pills_container.add_child(pill)
		_pills.append(pill)
	return _pills[index]


func _on_pill_pressed(pill: Button) -> void:
	var tag_sn: StringName = pill.get_meta(&"tag", &"")
	if tag_sn == &"":
		return
	_selected_set.erase(tag_sn)
	if _tree_built and _item_by_tag.has(tag_sn):
		var item: TreeItem = _item_by_tag[tag_sn]
		item.set_checked(0, false)
	_commit_changes()


func _apply_registered_style(button: Button, registered: bool) -> void:
	if registered:
		button.remove_theme_color_override("font_color")
		button.remove_theme_color_override("font_hover_color")
	else:
		button.add_theme_color_override("font_color", UNREGISTERED_COLOR)
		button.add_theme_color_override("font_hover_color", UNREGISTERED_COLOR)


# --- Filtering ---

func _apply_filter(query: String) -> void:
	if not _tree_built or not _tree.get_root():
		return
	var q: String = query.strip_edges().to_lower()
	_filter_recursive(_tree.get_root(), q)
	if q.is_empty():
		_collapse_to_selection()


func _filter_recursive(item: TreeItem, query: String) -> bool:
	var any_child_visible: bool = false
	var child: TreeItem = item.get_first_child()
	while child:
		if _filter_recursive(child, query):
			any_child_visible = true
		child = child.get_next()

	if item == _tree.get_root():
		return true

	if query.is_empty():
		item.visible = true
		return true

	var full_tag: String = String(item.get_metadata(0)).to_lower()
	var matches: bool = full_tag.contains(query) or any_child_visible
	item.visible = matches
	if any_child_visible:
		item.collapsed = false
	return matches


func _on_project_settings_changed() -> void:
	_tree_built = false
	# لو الـ popup مفتوح (مثلاً بعد إضافة Tag جديد) نعيد بناء الشجرة فورًا ونحافظ على نص البحث.
	if is_instance_valid(_popup) and _popup.visible:
		_build_tag_tree()
		_apply_filter(_search_edit.text)
