-- TEST ONLY (tests/nested/teardown.sh): the whole configuration of the nested Hyprland. It runs
-- nothing: the user's hyprland.lua starts session units, which a nested instance must never do.
hl.monitor({ output = "", mode = "1280x720", position = "auto", scale = 1 })
hl.config({ misc = { disable_hyprland_logo = true } })
hl.monitor({ output = "alk-test", mode = "1280x720@60", position = "auto-right", scale = 1 })
hl.config({ debug = { disable_logs = false } })
