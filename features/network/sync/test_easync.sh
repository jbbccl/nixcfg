#!/usr/bin/env bash
set -euo pipefail

dir_here=$(realpath "$(dirname "$0")")
script="$dir_here/easync.sh"
repo=$(git -C "$dir_here" rev-parse --show-toplevel)
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"

for cmd in syncthing curl jq; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    extra=$(nix eval --offline --no-write-lock-file --raw "$repo#nixosConfigurations.lap.pkgs" \
      --apply 'p: p.lib.makeBinPath [p.syncthing p.curl p.jq p.gnused p.coreutils]')
    export PATH="$extra:$PATH"
    break
  fi
done

tmp=$(mktemp -d)
pid=""
trap '[[ -n $pid ]] && kill "$pid" 2>/dev/null || true; rm -rf -- "$tmp"' EXIT

mkdir -p "$tmp/bin"
export PATH="$tmp/bin:$PATH"

# 1. Both daemons offline / unconfigured: reports both sections cleanly and exits non-zero
cat > "$tmp/bin/easytier-cli" <<'EOF'
#!/usr/bin/env bash
echo "Error: Connection refused" >&2
exit 1
EOF
chmod +x "$tmp/bin/easytier-cli"

set +e
out=$(STCONFDIR="$tmp/missing" bash -euo pipefail "$script" 2>&1)
rc=$?
set -e
[[ $rc -ne 0 ]]
[[ $out == *"[EasyTier]"* && $out == *"[Syncthing]"* ]]

# 2. Live Syncthing daemon on unix socket + stubbed easytier-cli peer table
cat > "$tmp/bin/easytier-cli" <<'EOF'
#!/usr/bin/env bash
[[ ${1:-} == "peer" ]] || exit 2
echo "| ipv4         | hostname | cost  |"
echo "| 10.144.144.1 | pc       | Local |"
EOF
chmod +x "$tmp/bin/easytier-cli"

syncthing generate --home="$tmp/peer" >/dev/null 2>&1
peer_id=$(syncthing --home="$tmp/peer" device-id)

syncthing generate --home="$tmp/st" >/dev/null 2>&1
my_id=$(syncthing --home="$tmp/st" device-id)
mkdir -p "$tmp/world" "$tmp/solo"

syncthing serve --home="$tmp/st" --no-browser --gui-address="unix://$tmp/st.sock" >/dev/null 2>&1 &
pid=$!
for _ in {1..40}; do [[ -S $tmp/st.sock ]] && break; sleep 0.1; done
[[ -S $tmp/st.sock ]]

api_key=$(sed -n 's|.*<apikey>\([^<]*\)</apikey>.*|\1|p' "$tmp/st/config.xml")
st_post() {
  curl -sS --unix-socket "$tmp/st.sock" -H "X-API-Key: $api_key" -X POST --json "$2" "http://syncthing.local$1" >/dev/null
}

st_post "/rest/config/devices" "{\"deviceID\":\"$peer_id\",\"name\":\"pc\",\"addresses\":[\"tcp://10.144.144.1:22000\"]}"
st_post "/rest/config/folders" "{\"id\":\"minecraft save\",\"label\":\"minecraft save\",\"path\":\"$tmp/world\",\"fsWatcherEnabled\":false,\"devices\":[{\"deviceID\":\"$my_id\"},{\"deviceID\":\"$peer_id\"}]}"
st_post "/rest/config/folders" "{\"id\":\"paused-dir\",\"label\":\"paused-dir\",\"path\":\"$tmp/paused\",\"paused\":true,\"fsWatcherEnabled\":false,\"devices\":[{\"deviceID\":\"$my_id\"},{\"deviceID\":\"$peer_id\"}]}"
st_post "/rest/config/folders" "{\"id\":\"solo\",\"label\":\"solo\",\"path\":\"$tmp/solo\",\"fsWatcherEnabled\":false,\"devices\":[{\"deviceID\":\"$my_id\"}]}"

# Write file after folder setup with fsWatcherEnabled=false so only easync's POST /rest/db/scan detects it
printf 'save-bytes' > "$tmp/world/level.dat"

out=$(STCONFDIR="$tmp/st" STGUIADDRESS="unix://$tmp/st.sock" bash -euo pipefail "$script")
[[ $out == *"10.144.144.1"* ]]
[[ $out == *"minecraft save"* && $out == *"Up to Date (1 files)"* ]]
[[ $out == *"pc"* && $out == *"offline"* && $out == *"pending"* ]]
[[ $out == *"paused-dir  local: Paused"* ]]
[[ $out == *"solo"* && $out == *"Up to Date (0 files)"* && $out == *"尚无已配对对端"* ]]
