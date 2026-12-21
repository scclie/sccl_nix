{ runCommand, fetchFromGitHub, go-jsonnet, jq, lib, security ? false, hardware ? false }:

let
  grafonnet = fetchFromGitHub {
    owner = "grafana";
    repo = "grafonnet";
    rev = "41e6bfcbe4ef1054298ffff8664f1354c897dd2d";
    hash = "sha256-TZ0+tcWEPuOTM4vt3V+gz7KJRLbHqnHserMoaEivlyM=";
  };
  docsonnet = fetchFromGitHub {
    owner = "jsonnet-libs";
    repo = "docsonnet";
    rev = "bf6f08ae02a51c48bdcec4629b1c1a5a62c6f803";
    hash = "sha256-F9QF0WOZYfMeOIO+Z9KzPziajvf7vsVz4MGAJkyoQuQ=";
  };
  xtd = fetchFromGitHub {
    owner = "jsonnet-libs";
    repo = "xtd";
    rev = "4d7f8cb24d613430799f9d56809cc6964f35cea9";
    hash = "sha256-MWinI7gX39UIDVh9kzkHFH6jsKZoI294paQUWd/4+ag=";
  };
in runCommand "infrastructure-dashboards" {
  nativeBuildInputs = [ go-jsonnet jq ];
} ''
  mkdir -p vendor/github.com/grafana vendor/github.com/jsonnet-libs "$out"
  ln -s ${grafonnet} vendor/github.com/grafana/grafonnet
  ln -s ${docsonnet} vendor/github.com/jsonnet-libs/docsonnet
  ln -s ${xtd} vendor/github.com/jsonnet-libs/xtd
  jsonnet -J vendor ${./host.jsonnet} > "$out/host.json"
  jsonnet -J vendor ${./logs.jsonnet} > "$out/logs.json"
  jq -e '.uid == "sccl-host" and (.panels | length > 20)' "$out/host.json" > /dev/null
  jq -e '.uid == "sccl-logs" and (.panels | length == 2)' "$out/logs.json" > /dev/null
  ${lib.optionalString security ''
    ln -s ${./network.jsonnet} vendor/network.jsonnet
    jsonnet -J vendor -e '(import "network.jsonnet").dashboard' > "$out/network.json"
    jq -e '.uid == "network" and (.panels | length == 11)
      and all(.panels[] | (.title, (.description // "")); . == ascii_downcase)
      and any(.templating.list[]; .name == "site")
      and .panels[0].type == "stat" and .panels[0].gridPos.y == 0
      and all(.panels[0].targets[]; (.expr | contains("$__range") and contains("nginx_vts_server_bytes_total")))
      and all(.panels[].targets[] | select(.expr | contains("nginx_vts_")); .expr | contains("host=~`''${site:regex}`"))
      and all(.panels[9:][]; .type == "table" and .gridPos.w == 24 and .gridPos.h >= 16
        and .targets[0].format == "table" and (.targets[0].expr | contains("topk") | not))
      and all(.panels[].targets[]; (.expr | length > 0))' "$out/network.json" > /dev/null
    jsonnet -J vendor ${./security.jsonnet} > "$out/security.json"
    jq -e '.uid == "security" and .title == "security" and (.panels | length >= 9)
      and all(.panels[]; .title == (.title | ascii_downcase))' "$out/security.json" > /dev/null
  ''}
  ${lib.optionalString hardware ''
    jsonnet -J vendor -m "$out" ${./hardware.jsonnet}
    for name in power storage; do
      jq -e --arg name "$name" '.uid == $name and .title == $name and (.panels | length > 4)
        and all(.panels[]; .title == (.title | ascii_downcase))' "$out/$name.json" > /dev/null
    done
  ''}
''
