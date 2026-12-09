# speak: read text aloud through the Kokoro server (hosts/common/optional/kokoro.nix).
#
# Text source, in order: arguments, piped stdin, then whichever of the primary
# selection (highlighted text) and the clipboard changed most recently.
# Running speak while it is already talking stops playback instead, so one
# hotkey both starts and stops.
#
# `speak --watch` runs the change tracker (the speak-watch user service). It
# touches a marker file per source on each change; without it, speak reads the
# primary selection.
#
# Overrides: KOKORO_URL, SPEAK_VOICE (a Kokoro mix, e.g. "bf_emma(2)+af_bella(1)"),
# SPEAK_SPEED (0.25-4), SPEAK_LANG (b = British, a = American pronunciation),
# SPEAK_SOX (sox effects applied after synthesis; empty disables them).

url="${KOKORO_URL:-http://127.0.0.1:8880}"
# Both Hindi voices for the accent and British pronunciation, with Emma and
# Heart for polish. Kokoro has no pitch or tone control, so sox lowers the
# pitch two semitones and darkens the EQ for a deep, rich voice.
voice="${SPEAK_VOICE:-hf_beta(2)+hf_alpha(1)+bf_emma(0.7)+af_heart(0.8)}"
speed="${SPEAK_SPEED:-1.2}"
lang="${SPEAK_LANG:-b}"
effects="${SPEAK_SOX-pitch -200 bass +4 treble -3}"
pidfile="${XDG_RUNTIME_DIR:-/tmp}/speak.pid"
state="${XDG_RUNTIME_DIR:-/tmp}/speak"

# $0 in the single-quoted commands below expands in the child bash, not here.
# shellcheck disable=SC2016
if [[ ${1:-} == --watch ]]; then
    mkdir -p "$state"
    # wl-paste pipes each new selection to the command; drain it, then mark the time.
    wl-paste --primary --watch bash -c 'cat >/dev/null; touch "$0"' "$state/primary" &
    wl-paste --watch bash -c 'cat >/dev/null; touch "$0"' "$state/clipboard" &
    # If either watcher dies, exit so systemd restarts both.
    wait -n
    exit 1
fi

fail() {
    echo "speak: $1" >&2
    notify-send -a speak "speak" "$1" 2>/dev/null || true
    exit 1
}

# A second press stops the running instance and its curl/pw-play children.
if [[ -r $pidfile ]]; then
    old=$(<"$pidfile")
    if [[ -n $old ]] && kill -0 "$old" 2>/dev/null; then
        pkill -P "$old" || true
        kill "$old" 2>/dev/null || true
        rm -f "$pidfile"
        exit 0
    fi
fi

text=""
if (($#)); then
    text="$*"
elif [[ ! -t 0 ]]; then
    text=$(cat)
fi
# Hotkeys run with a non-terminal, empty stdin, so fall back to the selection.
# In Ghostty, herdr or Ghostty may own a drag: one updates the clipboard, the
# other the primary selection. Read whichever changed last.
if [[ -z ${text//[[:space:]]/} ]]; then
    if [[ $state/clipboard -nt $state/primary ]]; then
        text=$(wl-paste --no-newline 2>/dev/null || true)
    else
        text=$(wl-paste --primary --no-newline 2>/dev/null || true)
    fi
fi
[[ -n ${text//[[:space:]]/} ]] || fail "nothing to say: pass text, pipe it in, or select some"

# Text copied from PDFs carries ligature characters and spaced ellipses that
# Kokoro mispronounces or reads as separate pauses.
text=$(sed -e 's/ﬃ/ffi/g; s/ﬄ/ffl/g; s/ﬁ/fi/g; s/ﬂ/fl/g; s/ﬀ/ff/g' \
    -e 's/ *\. \. \./.../g' <<<"$text")

echo $$ >"$pidfile"
trap 'rm -f "$pidfile"' EXIT

body=$(jq -nc --arg voice "$voice" --arg lang "$lang" --argjson speed "$speed" --arg input "$text" \
    '{model: "kokoro", voice: $voice, speed: $speed, lang_code: $lang,
      response_format: "pcm", stream: true, input: $input}')

# Kokoro streams raw 24 kHz mono s16 PCM, so playback starts before the whole
# text is synthesized.
reshape() {
    if [[ -z $effects ]]; then
        cat
    else
        local -a fx
        read -ra fx <<<"$effects"
        sox -q -t raw -r 24000 -e signed -b 16 -c 1 - -t raw - "${fx[@]}"
    fi
}

curl -sfN "$url/v1/audio/speech" -H 'Content-Type: application/json' -d "$body" \
    | reshape \
    | pw-play --raw --rate 24000 --channels 1 --format s16 - \
    || { [[ -e $pidfile ]] && fail "Kokoro request failed; is the server up at $url? (sudo systemctl start docker-kokoro)"; }
