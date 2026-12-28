{
  lib,
  pkgs,
}: let
  # 每个元素指向包含 <skill>/SKILL.md 的目录（可混用本地路径与 fetchFromGitHub）
  sources = [
    "${pkgs.fetchFromGitHub {
      owner = "dietrichgebert";
      repo = "ponytail";
      rev = "c01848810e995f356b91dfcf5d1d24fa8c5dda67";
      hash = "sha256-HEOaEVuNmyjMYNSpZwHJxjfgYRbBqvaqqzYOs4zl7g8=";
    }}/skills"
    "${pkgs.fetchFromGitHub {
      owner = "obra";
      repo = "superpowers";
      rev = "522986dabe61efd8bee711a6ffe30df679cf6195";
      hash = "sha256-uAzQlxQtuWLyT1XQqm/NOSzkT5TXpQgWLH+tUWMiXSM=";
    }}/skills"
  ];
in
  pkgs.runCommand "ai-agent-skills" {} ''
    mkdir -p "$out"
    for dir in ${lib.concatMapStringsSep " " lib.escapeShellArg sources}; do
      for skill in "$dir"/*; do
        [ -f "$skill/SKILL.md" ] || continue
        ln -s "$skill" "$out/$(basename "$skill")"
      done
    done
  ''
