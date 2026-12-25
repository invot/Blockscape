# RB8 interfaces

- ScenarioDef: `content_version: int`, `challenge: Dictionary`.
- ScenarioService: `is_workshop_id(id)`, `is_workshop()`, `get_content_version(id)`, `get_challenge(id)`, `resolve_challenge_pairs(id, network)`, `save_challenge_draft(id, plan, summary={})`, `get_challenge_draft(id)`, `publish_challenge_result(id, result)`, `get_challenge_record(id)`, `retry_active()`, `continue_in_free_build()`, `get_last_workshop_source()`. Save provider version 2 (`migrate_state` accepts v1).
- Result keys for publish: `plan_accepted`, `measured`, `demand_id`, `content_version`, `measured_value`, `passed`.
- ScenarioHud: `get_workshop_button()`, `get_retry_button()`, `get_hint_button()`, `get_hint_label()`, `get_hint_text()`, `is_hint_open()`, `toggle_hint()`, `get_completion_retry_button()`, `get_completion_edit_button()`, `get_completion_keep_button()`, `retry_scenario()`, `edit_again()`, `keep_in_free_build()`.
