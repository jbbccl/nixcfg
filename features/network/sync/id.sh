if (( EUID == 0 )); then
  echo "请用实际同步用户运行，不要用 sudo" >&2
  exit 1
fi

umask 077
host=$(< /proc/sys/kernel/hostname)
dest="secrets/$(id -un)/syncthing-$host"
dir="$HOME/.local/state/syncctl/syncthing"
if [[ ! -f .sops.yaml || ! -d ${dest%/*} || ! $host =~ ^[a-zA-Z0-9][a-zA-Z0-9-]*$ ]]; then
  echo "请在配置仓库根目录运行，检查主机名和用户密钥目录" >&2
  exit 1
fi

tmp=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/sync-id.XXXXXXXX")
stage=""
trap 'rm -rf -- "$tmp" ${stage:+"$stage"}' EXIT
if [[ -e $dest.crt || -e $dest.key || -L $dest.crt || -L $dest.key ]]; then
  if [[ ! -f $dest.key || ! -s $dest.key || ! -f $dest.crt || -L $dest.key || -L $dest.crt ]]; then
    echo "$dest 已有身份文件，拒绝覆盖。请核对仓库证书和本机身份" >&2
    exit 1
  fi
  openssl x509 -inform DER -in "$dest.crt" -noout
fi
if [[ ! -e $dir/cert.pem && ! -e $dir/key.pem && ! -L $dir/cert.pem && ! -L $dir/key.pem ]]; then
  if [[ -f $dest.crt ]]; then exit 0; fi
  dir="$tmp"
  syncthing generate --home="$dir" >&2
fi
for path in "$dir/cert.pem" "$dir/key.pem"; do
  if [[ ! -f $path || ! -s $path || -L $path ]]; then
    echo "设备身份不完整，请先检查 $dir" >&2
    exit 1
  fi
done
syncthing --home="$dir" device-id >/dev/null
if [[ -e $dest.crt ]]; then
  openssl x509 -in "$dir/cert.pem" -outform DER | cmp - "$dest.crt"
  exit 0
fi

stage=$(mktemp -d "${dest%/*}/.sync-id.XXXXXXXX")
openssl x509 -in "$dir/cert.pem" -outform DER -out "$stage/cert"
sops --config .sops.yaml encrypt --input-type binary --output-type binary \
  --filename-override "$dest.key" "$dir/key.pem" > "$stage/key"
ln -T "$stage/key" "$dest.key"
if ! ln -T "$stage/cert" "$dest.crt"; then
  [[ $stage/key -ef $dest.key ]] && unlink "$dest.key"
  exit 1
fi
git add -- "$dest.crt" "$dest.key"
