#!/bin/bash
set -euo pipefail
if [[ $# != 4 || $1 == "$2" ]]; then
    echo "Usage: $0 IPHONE_UDID IPAD_UDID ASSET_DIR BUILD_DIR" >&2
    exit 1
fi
root=$(cd "$(dirname "$0")/../.." && pwd)
assets=$(cd "$3" && pwd)
app="$4/derived/Build/Products/Debug-iphonesimulator/ImagoBook.app"
bundle=it.brancatelli.imagobook.mobile.storeproofs
[[ $(plutil -extract CFBundleIdentifier raw "$app/Info.plist") == "$bundle" ]]
for d in "$1" "$2"; do
    [[ "$d" =~ ^[0-9A-Fa-f-]{36}$ ]]
    xcrun simctl list devices booted | grep -F "($d) (Booted)" >/dev/null
    if xcrun simctl get_app_container "$d" "$bundle" >/dev/null 2>&1; then
        echo "Demo already installed on $d" >&2
        exit 1
    fi
done
run=$(mktemp -d "$root/.build/appstore/capture.XXXXXXXX")
echo "$run"
cp -R "$app" "$run/ImagoBook.app"
cp "$assets/IMG_0001.JPG" "$run/ImagoBook.app/sample.jpg"
installed=()
cleanup() {
    kill "$server" 2>/dev/null || true
    wait "$server" 2>/dev/null || true
    for device in "${installed[@]:-}"; do
        [[ -n "$device" ]] || continue
        xcrun simctl status_bar "$device" clear || true
        xcrun simctl uninstall "$device" "$bundle" || true
    done
}
echo it > "$run/language"
python3 "$root/AppStore/Demo/server.py" "$assets" "$run" &
server=$!
trap cleanup EXIT
for n in {1..100}; do
    [[ -s "$run/port" ]] && break
    kill -0 "$server"
    sleep 0.1
done
SIMCTL_CHILD_DEMO_PORT=$(cat "$run/port")
[[ "$SIMCTL_CHILD_DEMO_PORT" =~ ^[0-9]+$ ]]
export SIMCTL_CHILD_DEMO_PORT

capture() {
    local device=$1 model=$2 suffix=$3 size=$4 scene i file dir
    xcrun simctl install "$device" "$run/ImagoBook.app"
    installed+=("$device")
    xcrun simctl status_bar "$device" override --time 09:41 --batteryLevel 100
    for lang in it en fi; do
        case "$lang" in
            it) locale=it_IT ;;
            en) locale=en_US ;;
            fi) locale=fi_FI ;;
        esac
        echo "$lang" > "$run/next-language"
        mv "$run/next-language" "$run/language"
        dir="$run/Screenshots/$model/$lang"
        mkdir -p "$dir"
        i=0
        for scene in feed detail compose; do
            i=$((i+1))
            file="0$i-$scene-$lang-$suffix"
            kill -0 "$server"
            xcrun simctl launch --terminate-running-process "$device" "$bundle" "$scene" \
                -AppleLanguages "($lang)" -AppleLocale "$locale"
            sleep 7
            xcrun simctl io "$device" screenshot "$run/$file.png"
            if [[ $(sips -g pixelWidth -g pixelHeight "$run/$file.png" | awk '/pixel/{print $2}' | paste -sd x -) != "$size" ]]; then
                echo "Unexpected dimensions for $model, expected $size" >&2
                exit 1
            fi
            sips -s format jpeg -s formatOptions 98 "$run/$file.png" --out "$dir/$file.jpg" >/dev/null
        done
    done
}
capture "$1" iPhone Medium 1206x2622
capture "$2" iPad iPad 2064x2752
