# POSIX proxy env helpers — source from bash/zsh; fish has proxy.fish
pxy_host=127.0.0.1
pxy_port=7897
ypy_port=8083

opy() {
  export http_proxy="http://${pxy_host}:${pxy_port}"
  export HTTP_PROXY="$http_proxy"
  export https_proxy="$http_proxy"
  export HTTPS_PROXY="$http_proxy"
  export ftp_proxy="$http_proxy"
  export FTP_PROXY="$http_proxy"
  export ALL_PROXY="socks5://${pxy_host}:${pxy_port}"
  export all_proxy="$ALL_PROXY"
  export no_proxy=localhost,127.0.0.0/8,::1,*.local,10.0.0.0/8
  export NO_PROXY="$no_proxy"
}

ypy() {
  export http_proxy="http://${pxy_host}:${ypy_port}"
  export HTTP_PROXY="$http_proxy"
  export https_proxy="$http_proxy"
  export HTTPS_PROXY="$http_proxy"
  export ftp_proxy="$http_proxy"
  export FTP_PROXY="$http_proxy"
  export ALL_PROXY="$http_proxy"
  export all_proxy="$ALL_PROXY"
  unset no_proxy NO_PROXY
}

upy() {
  unset http_proxy HTTP_PROXY https_proxy HTTPS_PROXY ftp_proxy FTP_PROXY ALL_PROXY all_proxy no_proxy NO_PROXY
}

__setGit() {
  git config --global http.proxy "http://${pxy_host}:${pxy_port}"
  git config --global https.proxy "http://${pxy_host}:${pxy_port}"
}

__unsetGit() {
  git config --global --unset http.proxy
  git config --global --unset https.proxy
}

pys() {
  echo "HTTP(S)/FTP PROXY: ${http_proxy-}"
  echo "SOCKS PROXY: ${all_proxy-}"
  echo "GIT PROXY: $(git config --global --get http.proxy 2>/dev/null || true)"
}

poy() {
  case "${1-}" in
    o) opy ;;
    y) ypy ;;
    u) upy ;;
    g) __setGit ;;
    f) __unsetGit ;;
    s) pys ;;
    *) echo "poy o|y|u|g|f|s" ;;
  esac
}
