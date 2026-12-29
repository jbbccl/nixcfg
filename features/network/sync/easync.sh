if [[ ${1:-} == "-h" || ${1:-} == "--help" ]]; then
  echo "用法: easync — 立即触发 Syncthing 扫描并显示 EasyTier 对端与各目录同步进度"
  exit 0
fi

rc=0
echo "[EasyTier]"
if et_out=$(easytier-cli peer 2>&1); then
  printf '%s\n' "$et_out"
else
  echo "未连接 (${et_out%%$'\n'*})"
  rc=1
fi

echo ""
echo "[Syncthing]"
conf_dir="${STCONFDIR:-$HOME/.local/state/syncthing}"
gui_addr="${STGUIADDRESS:-http://127.0.0.1:8384}"
if [[ ! -r $conf_dir/config.xml ]]; then
  echo "服务未启用 ($conf_dir/config.xml 不存在，需先 nix run .#sync-id 并重建系统)"
  exit 1
fi
api_key=$(sed -n 's|.*<apikey>\([^<]*\)</apikey>.*|\1|p' "$conf_dir/config.xml")
if [[ -z $api_key ]]; then
  echo "无法读取 API Key ($conf_dir/config.xml)"
  exit 1
fi

curl_args=(-sSf --max-time 5)
if [[ $gui_addr == unix://* ]]; then
  curl_args+=(--unix-socket "${gui_addr#unix://}")
  base_url="http://syncthing.local"
else
  base_url="${gui_addr%/}"
fi
st_api() {
  printf 'header = "X-API-Key: %s"\n' "$api_key" |
    curl "${curl_args[@]}" -K - -X "$1" "${base_url}$2"
}

if ! sys=$(st_api GET /rest/system/status 2>/dev/null); then
  echo "服务未运行 ($gui_addr)"
  exit 1
fi
my_id=$(jq -r '.myID' <<< "$sys")
st_api POST /rest/db/scan >/dev/null 2>&1 || true
conns=$(st_api GET /rest/system/connections)
devs=$(st_api GET /rest/config/devices)
folders=$(st_api GET /rest/config/folders)

if [[ $(jq 'length' <<< "$folders") -eq 0 ]]; then
  echo "(无同步目录)"
  exit "$rc"
fi

while IFS= read -r folder; do
  fid=$(jq -r '.id' <<< "$folder")
  if [[ $(jq -r '.paused' <<< "$folder") == "true" ]]; then
    echo "$fid  local: Paused"
    continue
  fi
  fid_uri=$(jq -rn --arg v "$fid" '$v | @uri')
  fstat=$(st_api GET "/rest/db/status?folder=$fid_uri")
  jq -r --arg id "$fid" '
    def bytes:
      if . >= 1048576 then "\(. / 1048576 * 10 | round / 10) MiB"
      elif . >= 1024 then "\(. / 1024 * 10 | round / 10) KiB"
      else "\(.) B" end;
    if (.invalid // "") != "" or (.error // "") != "" or (.pullErrors // 0) > 0 then
      "\($id)  local: ERROR (\((.invalid | select(. != "")) // (.error | select(. != "")) // "pullErrors=\(.pullErrors)"))"
    elif .state == "idle" and (.needTotalItems // 0) == 0 then
      "\($id)  local: Up to Date (\(.localFiles // 0) files)"
    else
      "\($id)  local: \(.state) (need \(.needTotalItems // 0) items, \((.needBytes // 0) | bytes))"
    end
  ' <<< "$fstat"

  has_peer=false
  while IFS= read -r did; do
    [[ -n $did ]] || continue
    has_peer=true
    did_uri=$(jq -rn --arg v "$did" '$v | @uri')
    comp=$(st_api GET "/rest/db/completion?folder=$fid_uri&device=$did_uri")
    jq -rn --arg did "$did" --argjson devs "$devs" --argjson conns "$conns" --argjson comp "$comp" '
      def bytes:
        if . >= 1048576 then "\(. / 1048576 * 10 | round / 10) MiB"
        elif . >= 1024 then "\(. / 1024 * 10 | round / 10) KiB"
        else "\(.) B" end;
      (($devs[] | select(.deviceID == $did) | .name) // ($did[:7])) as $name |
      (if $conns.connections[$did].connected == true then "online " else "offline" end) as $online |
      (($comp.needItems // 0) + ($comp.needDeletes // 0)) as $need |
      if $need == 0 and ($comp.needBytes // 0) == 0 then
        "  \($name)  \($online)  Up to Date (100%)"
      else
        "  \($name)  \($online)  \($comp.completion // 0 | . * 10 | round / 10)% (\(($comp.needBytes // 0) | bytes), \($need) items pending)"
      end
    '
  done < <(jq -r --arg me "$my_id" '.devices[].deviceID | select(. != $me)' <<< "$folder")
  [[ $has_peer == true ]] || echo "  (尚无已配对对端，其他主机提交 nix run .#sync-id 后自动配对)"
done < <(jq -c '.[]' <<< "$folders")

exit "$rc"
