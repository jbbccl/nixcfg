set -euo pipefail

sys_net=${MIHOMO_SYS_NET:-/sys/class/net}
out_file=${MIHOMO_IFACES_FILE:-/run/mihomo-ifaces/ifaces.yaml}
api_url=${MIHOMO_API_URL:-http://127.0.0.1:9090/providers/proxies/Net_Ifaces}

list_ifaces() {
  local d iface dev kind
  for d in "$sys_net"/*; do
    # 仅物理设备含 device 符号链接，自动排除 k8s/docker/easytier/Meta/lo 等虚拟网卡
    [ -e "$d/device" ] && [ ! -e "$d/master" ] || continue
    case "$(cat "$d/operstate" 2>/dev/null || echo down)" in
      up|unknown) ;;
      *) continue ;;
    esac

    iface=${d##*/}
    # 仅保留主路由表有默认路由的活跃出口（排除热点 AP 与无网关内网口）
    [ -n "$(ip -4 route show default dev "$iface" 2>/dev/null)" ] \
      || [ -n "$(ip -6 route show default dev "$iface" 2>/dev/null)" ] || continue

    dev=$(readlink -f "$d/device" 2>/dev/null || true)
    if [ -d "$d/wireless" ] || [ -e "$d/phy80211" ]; then
      kind="无线"
    elif [[ "$dev" == */usb* ]]; then
      kind="USB"
    else
      kind="有线"
    fi

    printf '  - {name: "%s %s", type: direct, interface-name: "%s", udp: true}\n' "$kind" "$iface" "$iface"
  done
}

out_dir=$(dirname "$out_file")
mkdir -p "$out_dir"
chmod 0755 "$out_dir"
tmp=$(mktemp "$out_dir/.ifaces.XXXXXX")
trap 'rm -f "$tmp"' EXIT

{
  printf 'proxies:\n'
  list_ifaces
  # 放末尾兜底：保证 provider 永不为空（避免热重载 503），且优先选择活跃物理网卡
  printf '  - {name: "系统默认", type: direct, udp: true}\n'
} > "$tmp"

if [ -f "$out_file" ] && cmp -s "$tmp" "$out_file"; then
  exit 0
fi

chmod 0644 "$tmp"
mv -f "$tmp" "$out_file"
trap - EXIT

if [ -n "$api_url" ] && curl -sf -m 2 -X PUT "$api_url" >/dev/null 2>&1; then
  curl -sf -m 6 "$api_url/healthcheck" >/dev/null 2>&1 || true
fi
