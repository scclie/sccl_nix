# nft comments -> labels
[.nftables[].rule? | select(.comment != null)] as $rules |
[$rules[] | select(.comment | startswith("bytes ") | not) |
  (.comment | split(" ")) as [$device, $protocol, $port, $service] |
  .expr[].counter? | select(. != null) |
  "sccl_ingress_packets_total{device=\"\($device)\",protocol=\"\($protocol)\",port=\"\($port)\",service=\"\($service)\"} \(.packets)"
] as $metrics |
[$rules[] | select(.comment | startswith("bytes ")) |
  (.comment | split(" ")) as [$_, $device, $direction, $scope] |
  .expr[].counter? | select(.bytes != null) |
  "sccl_network_bytes_total{device=\"\($device)\",direction=\"\($direction)\",scope=\"\($scope)\"} \(.bytes)"
] as $traffic |
if ($metrics | length) == 0 or ($traffic | length) == 0 then error("missing network counters") else
  ([$peers | split("\n")[] | select(length > 0) | split("\t")[1] | tonumber |
    select(. > 0 and . <= $timestamp and . >= ($timestamp - 300))] | length) as $recent |
  "# HELP sccl_ingress_packets_total Incoming TCP SYN packets or UDP datagrams before DNAT.",
  "# TYPE sccl_ingress_packets_total counter",
  $metrics[],
  "# HELP sccl_network_bytes_total Uplink IP bytes by direction and peer address scope.",
  "# TYPE sccl_network_bytes_total counter",
  $traffic[],
  "# HELP sccl_wireguard_recent_peers Peers with a handshake in the last five minutes.",
  "# TYPE sccl_wireguard_recent_peers gauge",
  "sccl_wireguard_recent_peers \($recent)",
  "# HELP sccl_security_last_success_seconds Unix time of the last successful collection.",
  "# TYPE sccl_security_last_success_seconds gauge",
  "sccl_security_last_success_seconds \($timestamp)"
end
