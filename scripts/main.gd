extends Control

const HIT_RATIO := 0.80
const TRAVEL_TIME := 1.65
const SONGS := [
    {"title":"Moonlit Keys", "bpm":112, "length":42, "difficulty":"EASY"},
    {"title":"Neon Pulse", "bpm":138, "length":42, "difficulty":"HARD"},
    {"title":"Quiet Rain", "bpm":92, "length":42, "difficulty":"NORMAL"}
]
const BG := Color("#090e1d")
const PANEL := Color("#151e35")
const CYAN := Color("#46e4d2")
const PURPLE := Color("#8878ff")
const WHITE := Color("#f4f7ff")
const MUTED := Color("#9ba8c7")

var screen := "menu"
var mode := "CLASSIC"
var selected_song := 0
var player: AudioStreamPlayer
var events: Array[Dictionary] = []
var tiles: Array[Dictionary] = []
var next_event := 0
var score := 0
var combo := 0
var best := 0
var hits := 0
var misses := 0
var perfects := 0
var paused := false
var game_over := false
var paused_at := 0.0
var started_at := 0.0
var music_volume := 0.75
var sfx_volume := 0.8
var vibration := true
var effects := true
var left_handed := false
var feedback := ""
var feedback_end := 0.0
var save_data := ConfigFile.new()

func _ready() -> void:
    player = AudioStreamPlayer.new()
    add_child(player)
    save_data.load("user://piano_tiles.cfg")
    best = int(save_data.get_value("stats", "best", 0))
    music_volume = float(save_data.get_value("settings", "music", 0.75))
    sfx_volume = float(save_data.get_value("settings", "sfx", 0.8))
    vibration = bool(save_data.get_value("settings", "vibration", true))
    effects = bool(save_data.get_value("settings", "effects", true))
    left_handed = bool(save_data.get_value("settings", "left_handed", false))
    queue_redraw()

func save_progress() -> void:
    save_data.set_value("stats", "best", best)
    save_data.set_value("settings", "music", music_volume)
    save_data.set_value("settings", "sfx", sfx_volume)
    save_data.set_value("settings", "vibration", vibration)
    save_data.set_value("settings", "effects", effects)
    save_data.set_value("settings", "left_handed", left_handed)
    save_data.save("user://piano_tiles.cfg")

func song_time() -> float:
    if paused:
        return paused_at
    if player.playing:
        return player.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()
    return maxf(0.0, Time.get_ticks_msec() / 1000.0 - started_at)

func make_music(song_id: int) -> AudioStreamWAV:
    # Procedurally synthesize an original offline melody.
    var rate := 11025
    var duration := float(SONGS[song_id].length) + 1.5
    var count := int(rate * duration)
    var beat := 60.0 / float(SONGS[song_id].bpm)
    var notes := [0, 2, 4, 7, 9, 12, 9, 7]
    if song_id == 1:
        notes = [0, 3, 7, 10, 12, 10, 7, 3]
    elif song_id == 2:
        notes = [0, 2, 5, 7, 9, 7, 5, 2]
    var root := 220.0 if song_id != 1 else 196.0
    var pcm := PackedByteArray()
    pcm.resize(count * 2)
    for i in range(count):
        var t := float(i) / float(rate)
        var beat_index := int(maxf(0.0, t - 1.0) / beat)
        var age := t - (1.0 + float(beat_index) * beat)
        var semitone: int = int(notes[beat_index % notes.size()]) + (12 if int(beat_index / 8) % 2 == 1 else 0)
        var frequency := root * pow(2.0, float(semitone) / 12.0)
        var env := 0.0
        if age >= 0.0 and age < 0.52:
            env = minf(1.0, age * 35.0) * exp(-age * (3.4 if song_id == 2 else 4.8))
        var sample := (sin(TAU * frequency * maxf(0.0, age)) + 0.24 * sin(TAU * frequency * 2.0 * maxf(0.0, age))) * env * 0.22
        if beat_index % 2 == 0 and age >= 0.0 and age < 0.22:
            sample += sin(TAU * root * 0.5 * age) * exp(-age * 12.0) * 0.10
        sample *= clampf(t / 0.35, 0.0, 1.0) * clampf((duration - t) / 0.8, 0.0, 1.0)
        pcm.encode_s16(i * 2, int(clampf(sample, -1.0, 1.0) * 32767.0))
    var stream := AudioStreamWAV.new()
    stream.format = AudioStreamWAV.FORMAT_16_BITS
    stream.mix_rate = rate
    stream.stereo = false
    stream.data = pcm
    return stream

func make_pattern(song_id: int) -> Array[Dictionary]:
    var result: Array[Dictionary] = []
    var beat := 60.0 / float(SONGS[song_id].bpm)
    var rng := RandomNumberGenerator.new()
    rng.seed = 9127 + song_id * 71
    var previous := -1
    for i in range(int(float(SONGS[song_id].length) / beat)):
        var lane := rng.randi_range(0, 3)
        if lane == previous:
            lane = (lane + rng.randi_range(1, 3)) % 4
        previous = lane
        var kind := "normal"
        if song_id == 1 and i % 11 == 7:
            kind = "long"
        if song_id == 2 and i % 13 == 5:
            kind = "bonus"
        var event_time := 1.0 + float(i) * beat
        result.append({"time":event_time, "lane":lane, "kind":kind, "judged":false})
        if song_id == 1 and i % 8 == 3:
            result.append({"time":event_time + beat * 0.5, "lane":(lane + 2) % 4, "kind":"normal", "judged":false})
    result.sort_custom(func(a, b): return a.time < b.time)
    return result

func start_game(new_mode: String, song_id: int) -> void:
    mode = new_mode
    selected_song = song_id
    score = 0
    combo = 0
    hits = 0
    misses = 0
    perfects = 0
    game_over = false
    paused = false
    tiles.clear()
    next_event = 0
    events = make_pattern(song_id)
    player.stop()
    player.stream = make_music(song_id)
    player.volume_db = linear_to_db(maxf(0.001, music_volume))
    player.play()
    started_at = Time.get_ticks_msec() / 1000.0
    screen = "game"
    queue_redraw()

func finish_game() -> void:
    if game_over:
        return
    game_over = true
    player.stop()
    best = maxi(best, score)
    save_progress()

func hit_lane(lane: int) -> void:
    if game_over or paused:
        return
    var t := song_time()
    var target := -1
    var nearest := 999.0
    for i in range(tiles.size()):
        var tile: Dictionary = tiles[i]
        if tile.judged or int(tile.lane) != lane:
            continue
        var distance := absf(t - float(tile.time))
        if distance < nearest:
            nearest = distance
            target = i
    if target >= 0 and nearest <= 0.24:
        tiles[target].judged = true
        var points := 100
        feedback = "PERFECT"
        if nearest > 0.15:
            points = 50
            feedback = "GOOD"
        elif nearest > 0.085:
            points = 75
            feedback = "GREAT"
        score += points + mini(combo, 50)
        combo += 1
        hits += 1
        if feedback == "PERFECT":
            perfects += 1
    else:
        misses += 1
        combo = 0
        feedback = "MISS"
        if mode == "CLASSIC" or mode == "CHALLENGE":
            finish_game()
    feedback_end = t + 0.45

func _process(_delta: float) -> void:
    if screen == "game" and not paused and not game_over:
        var t := song_time()
        while next_event < events.size() and float(events[next_event].time) - TRAVEL_TIME <= t:
            tiles.append(events[next_event].duplicate())
            next_event += 1
        for tile in tiles:
            if not tile.judged and t > float(tile.time) + 0.22:
                tile.judged = true
                misses += 1
                combo = 0
                feedback = "MISS"
                feedback_end = t + 0.45
                if mode == "CLASSIC" or mode == "CHALLENGE":
                    finish_game()
        tiles = tiles.filter(func(tile): return not tile.judged or t < float(tile.time) + 0.4)
        if not player.playing and t > 1.0:
            finish_game()
    queue_redraw()

func _input(event: InputEvent) -> void:
    if event is InputEventScreenTouch and event.pressed:
        handle_tap(event.position)
    elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
        handle_tap(event.position)

func handle_tap(pos: Vector2) -> void:
    var w := size.x
    var h := size.y
    if screen == "menu":
        if pos.y > h*0.30 and pos.y < h*0.40:
            screen = "songs"
        elif pos.y > h*0.40 and pos.y < h*0.49:
            screen = "modes"
        elif pos.y > h*0.49 and pos.y < h*0.58:
            screen = "settings"
        elif pos.y > h*0.58 and pos.y < h*0.68:
            screen = "profile"
    elif screen == "songs":
        if pos.y < h*0.13:
            screen = "menu"
        else:
            var index := int((pos.y - h*0.17) / (h*0.22))
            if index >= 0 and index < SONGS.size():
                selected_song = index
                start_game("CLASSIC", index)
    elif screen == "modes":
        if pos.y < h*0.13:
            screen = "menu"
        else:
            var index := int((pos.y - h*0.18) / (h*0.17))
            var modes := ["CLASSIC", "ARCADE", "ZEN", "CHALLENGE"]
            if index >= 0 and index < modes.size():
                start_game(modes[index], selected_song)
    elif screen == "settings":
        if pos.y < h*0.13:
            save_progress()
            screen = "menu"
        elif pos.y > h*0.25 and pos.y < h*0.39:
            music_volume = clampf((pos.x - w*0.12) / (w*0.76), 0.0, 1.0)
            player.volume_db = linear_to_db(maxf(0.001, music_volume))
        elif pos.y > h*0.42 and pos.y < h*0.56:
            sfx_volume = clampf((pos.x - w*0.12) / (w*0.76), 0.0, 1.0)
        elif pos.y > h*0.62 and pos.y < h*0.74:
            vibration = not vibration
        elif pos.y > h*0.76 and pos.y < h*0.88:
            effects = not effects
        save_progress()
    elif screen == "profile":
        if pos.y < h*0.15:
            screen = "menu"
    elif screen == "game":
        if game_over:
            if pos.y > h*0.56 and pos.y < h*0.69:
                start_game(mode, selected_song)
            elif pos.y > h*0.70:
                screen = "menu"
            return
        if pos.y < h*0.11 and pos.x > w*0.78:
            if paused:
                paused = false
                player.stream_paused = false
            else:
                paused_at = song_time()
                paused = true
                player.stream_paused = true
            return
        if paused:
            paused = false
            player.stream_paused = false
            return
        if pos.y >= h*0.12:
            var lane := clampi(int(pos.x / (w / 4.0)), 0, 3)
            if left_handed:
                lane = 3 - lane
            hit_lane(lane)

func _draw() -> void:
    draw_rect(Rect2(Vector2.ZERO, size), BG)
    for i in range(14):
        var x := fmod(float(i) * 79.0 + 21.0, size.x)
        var y := fmod(float(i) * 113.0 + Time.get_ticks_msec() * 0.008, size.y)
        draw_circle(Vector2(x, y), 1.5, Color(0.3, 0.55, 0.8, 0.25))
    match screen:
        "menu": draw_menu()
        "songs": draw_songs()
        "modes": draw_modes()
        "settings": draw_settings()
        "profile": draw_profile()
        "game": draw_game()

func center_text(text_value: String, y: float, font_size: int, color: Color = WHITE) -> void:
    var font := ThemeDB.fallback_font
    var width := font.get_string_size(text_value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
    draw_string(font, Vector2((size.x - width) / 2.0, y), text_value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)

func button(rect: Rect2, label: String, accent: Color = CYAN, font_size: int = 20) -> void:
    draw_rect(rect, PANEL, true)
    draw_rect(rect, Color(accent, 0.8), false, 2.0)
    var text_width := ThemeDB.fallback_font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
    draw_string(ThemeDB.fallback_font, Vector2(rect.position.x + (rect.size.x - text_width) / 2.0, rect.position.y + rect.size.y / 2.0 + font_size * 0.35), label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, WHITE)

func header(title: String) -> void:
    draw_string(ThemeDB.fallback_font, Vector2(24, size.y * 0.085), "‹  BACK", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, CYAN)
    center_text(title, size.y * 0.16, 29)

func draw_menu() -> void:
    center_text("PIANO", size.y*0.15, 48, CYAN)
    center_text("T I L E S", size.y*0.21, 22)
    center_text("FEEL THE RHYTHM", size.y*0.26, 13, MUTED)
    button(Rect2(size.x*.12,size.y*.32,size.x*.76,66), "▶  PLAY", CYAN, 25)
    button(Rect2(size.x*.12,size.y*.42,size.x*.76,52), "GAME MODES", PURPLE)
    button(Rect2(size.x*.12,size.y*.50,size.x*.76,52), "SETTINGS", PURPLE)
    button(Rect2(size.x*.12,size.y*.58,size.x*.76,52), "PLAYER PROFILE", PURPLE)
    center_text("BEST SCORE  %06d" % best, size.y*.78, 16, MUTED)
    center_text("OFFLINE RHYTHM • ORIGINAL MUSIC", size.y*.91, 11, MUTED)

func draw_songs() -> void:
    header("SONG LIBRARY")
    for i in range(SONGS.size()):
        var y := size.y * (0.20 + i * 0.22)
        button(Rect2(size.x*.08,y,size.x*.84,size.y*.17), str(SONGS[i].title) + "\n" + str(SONGS[i].difficulty) + "  •  " + str(SONGS[i].bpm) + " BPM", CYAN if i == selected_song else PURPLE, 19)
    center_text("TAP A SONG TO PLAY", size.y*.91, 12, MUTED)

func draw_modes() -> void:
    header("GAME MODES")
    var names := ["CLASSIC", "ARCADE", "ZEN", "CHALLENGE"]
    var descriptions := ["One miss ends the run", "Endless rhythm • build combos", "Relax and play at your pace", "Beat the song for a top score"]
    for i in range(4):
        var y := size.y * (0.20 + i * 0.17)
        button(Rect2(size.x*.08,y,size.x*.84,size.y*.13), names[i] + "\n" + descriptions[i], CYAN if i == 0 else PURPLE, 18)

func draw_settings() -> void:
    header("SETTINGS")
    draw_string(ThemeDB.fallback_font, Vector2(size.x*.12,size.y*.25), "MUSIC VOLUME", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, WHITE)
    draw_rect(Rect2(size.x*.12,size.y*.29,size.x*.76,8), Color("#29334e"), true)
    draw_rect(Rect2(size.x*.12,size.y*.29,size.x*.76*music_volume,8), CYAN, true)
    draw_string(ThemeDB.fallback_font, Vector2(size.x*.12,size.y*.43), "SOUND EFFECTS", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, WHITE)
    draw_rect(Rect2(size.x*.12,size.y*.47,size.x*.76,8), Color("#29334e"), true)
    draw_rect(Rect2(size.x*.12,size.y*.47,size.x*.76*sfx_volume,8), PURPLE, true)
    button(Rect2(size.x*.10,size.y*.59,size.x*.80,52), "VIBRATION: " + ("ON" if vibration else "OFF"))
    button(Rect2(size.x*.10,size.y*.69,size.x*.80,52), "VISUAL EFFECTS: " + ("ON" if effects else "OFF"))
    center_text("TAP A BAR TO ADJUST • SAVED AUTOMATICALLY", size.y*.87, 11, MUTED)

func draw_profile() -> void:
    header("PLAYER PROFILE")
    center_text("RHYTHM PLAYER", size.y*.30, 22, CYAN)
    center_text("BEST SCORE", size.y*.43, 14, MUTED)
    center_text("%06d" % best, size.y*.51, 38)
    center_text("Keep practicing to beat your record!", size.y*.64, 13, MUTED)

func draw_game() -> void:
    var w := size.x
    var h := size.y
    center_text(str(SONGS[selected_song].title), h*.055, 17)
    draw_string(ThemeDB.fallback_font, Vector2(20,h*.055), "SCORE %d" % score, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, CYAN)
    draw_string(ThemeDB.fallback_font, Vector2(w*.80,h*.055), "Ⅱ", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, WHITE)
    var lane_width := w / 4.0
    for lane in range(4):
        var x := lane * lane_width
        draw_rect(Rect2(x,h*.12,lane_width,h*.76), Color("#111a2e") if lane % 2 == 0 else Color("#151f35"), true)
        draw_line(Vector2(x,h*.12), Vector2(x,h*.88), Color(0.4,0.5,0.7,0.22), 1)
    var hit_y := h * HIT_RATIO
    draw_line(Vector2(0,hit_y), Vector2(w,hit_y), CYAN, 3)
    var t := song_time()
    for tile in tiles:
        if tile.judged:
            continue
        var y := hit_y - ((float(tile.time) - t) / TRAVEL_TIME) * (h*.68)
        var x := float(tile.lane) * lane_width + 5
        var tile_height := 112.0 if tile.kind == "long" else 70.0
        var fill := Color("#5942a5") if tile.kind == "bonus" else Color("#17223a")
        draw_rect(Rect2(x,y-tile_height,lane_width-10,tile_height), fill, true)
        draw_rect(Rect2(x,y-tile_height,lane_width-10,tile_height), PURPLE if tile.kind == "bonus" else CYAN, false, 2)
    draw_string(ThemeDB.fallback_font, Vector2(20,h*.14), "COMBO  %d" % combo, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, WHITE)
    if t < feedback_end and feedback != "":
        center_text(feedback, hit_y-28, 22, CYAN if feedback != "MISS" else Color("#ff6688"))
    if paused:
        draw_rect(Rect2(0,0,w,h), Color(0,0,0,0.72), true)
        center_text("PAUSED", h*.43, 36)
        button(Rect2(w*.16,h*.49,w*.68,62), "TAP TO RESUME", CYAN, 21)
    if game_over:
        draw_rect(Rect2(0,0,w,h), Color(0,0,0,0.78), true)
        center_text("RUN FINISHED", h*.32, 30, CYAN)
        center_text("SCORE  %d" % score, h*.42, 25)
        var accuracy := 100.0 * float(hits) / maxf(1.0, float(hits + misses))
        center_text("ACCURACY  %.1f%%" % accuracy, h*.48, 16, MUTED)
        button(Rect2(w*.14,h*.57,w*.72,55), "RETRY", CYAN)
        button(Rect2(w*.14,h*.68,w*.72,55), "MAIN MENU", PURPLE)
