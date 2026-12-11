/// 在交给 Redis 镜像入口前拦截卷上的运行模式变更。
const redisContainerStart = r'''#!/bin/sh
set -eu
case "$1" in
  standalone) test ! -e /data/nodes.conf || {
    echo 'REDIS_TOPOLOGY_MISMATCH: cluster volume cannot start in standalone mode. Restore the prior deployment or migrate to new volumes.' >&2
    exit 1
  } ;;
  cluster) if [ ! -e /data/nodes.conf ] &&
      { [ -e /data/appendonlydir ] || [ -e /data/appendonly.aof ] || [ -e /data/dump.rdb ]; }; then
    echo 'REDIS_TOPOLOGY_MISMATCH: existing data without cluster metadata. Restore the prior deployment or migrate to new volumes.' >&2
    exit 1
  fi
  # Redis 仍用 IP 交换集群总线消息，Compose 重启可能重新分配 IP。
  address=$(hostname -i)
  exec docker-entrypoint.sh redis-server /deployment/redis.conf --cluster-announce-ip "$address"
  ;;
  *) exit 1 ;;
esac
exec docker-entrypoint.sh redis-server /deployment/redis.conf
''';

/// 空集群才允许创建。已有部署必须从每个节点验证同一成员集、槽位和副本分配。
String redisClusterInit(List<String> hosts, int replicas) => '''
#!/bin/sh
set -eu
hosts='${hosts.join(' ')}'
expected_shards=${hosts.length ~/ (replicas + 1)}
expected_replicas=$replicas
expected_count=${hosts.length}
'''.trimLeft() + _clusterInit;

const _clusterInit = r'''
export REDISCLI_AUTH="$(cat /run/zero/cluster-admin-password)"
redis() { timeout 3 redis-cli -e --user clusteradmin --raw "$@"; }

reject() {
  echo "REDIS_TOPOLOGY_MISMATCH: $1. Expected $expected_shards shards, $expected_replicas replicas per shard and 16384 assigned slots. Keep the existing volumes; restore the prior topology or migrate explicitly before starting applications." >&2
  exit 1
}

fresh=0
members=''
for host in $hosts; do
  node_id=$(redis -h "$host" cluster myid) || reject "cannot read node ID on $host"
  case " $members " in *" $node_id "*) reject "duplicate node ID on $host";; esac
  members="$members $node_id"
  info=$(redis -h "$host" cluster info | tr -d '\r')
  if printf '%s\n' "$info" | grep -qx 'cluster_known_nodes:1' &&
      printf '%s\n' "$info" | grep -qx 'cluster_slots_assigned:0' &&
      printf '%s\n' "$info" | grep -qx 'cluster_my_epoch:0' &&
      [ "$(redis -h "$host" dbsize)" = 0 ]; then
    fresh=$((fresh + 1))
  fi
done
check_members() {
    topology=$(redis -h "$1" cluster nodes | awk -v members="$members" -v replicas="$expected_replicas" \
        -v shards="$expected_shards" -v healthy="$2" '
      BEGIN { for (i = 1; i <= split(members, ids, " "); i++) expected[ids[i]] = 1 }
      {
        if (!expected[$1] || seen[$1]++ || $3 ~ /(^|,)handshake(,|$)/) bad = 1
        if (healthy && ($8 != "connected" ||
            $3 ~ /(^|,)(fail[?]?|noaddr)(,|$)/)) bad = 1
        if ($3 ~ /(^|,)master(,|$)/) {
          if (NF < 9) bad = 1
          masters[$1] = 1
          master_count++
          slots = ""
          for (i = 9; i <= NF; i++) {
            if ($i ~ /^\[/) bad = 1
            slots = slots " " $i
          }
          print $1, "master", slots
        } else if ($3 ~ /(^|,)slave(,|$)/) {
          followers[$4]++
          print $1, "replica", $4
        } else bad = 1
      }
      END {
        if (master_count != shards) bad = 1
        for (node in expected) if (!seen[node]) bad = 1
        for (node in masters) if (followers[node] != replicas) bad = 1
        for (node in followers) if (followers[node] && !masters[node]) bad = 1
        exit bad ? 1 : 0
      }') || return 1
    printf '%s\n' "$topology" | LC_ALL=C sort
}

check_node() {
  info=$(redis -h "$1" cluster info | tr -d '\r')
  printf '%s\n' "$info" | grep -qx 'cluster_state:ok' &&
    printf '%s\n' "$info" | grep -qx "cluster_known_nodes:$expected_count" &&
    printf '%s\n' "$info" | grep -qx "cluster_size:$expected_shards" &&
    printf '%s\n' "$info" | grep -qx 'cluster_slots_ok:16384' &&
    check_members "$1" 1
}

if [ "$fresh" = "$expected_count" ]; then
  set --
  for host in $hosts; do set -- "$@" "$host:6379"; done
  timeout 45 redis-cli -e --user clusteradmin --cluster create "$@" \
    --cluster-replicas "$expected_replicas" --cluster-yes ||
    reject 'initial cluster creation failed'
elif [ "$fresh" -ne 0 ]; then
  reject 'fresh and existing nodes are mixed'
else
  # 变更地址前验证每个存量节点的成员 ID、槽位及副本关系。
  repair=0
  for host in $hosts; do
    info=$(redis -h "$host" cluster info | tr -d '\r')
    printf '%s\n' "$info" | grep -qx 'cluster_slots_assigned:16384' &&
      check_members "$host" 0 >/dev/null || reject "existing topology differs on $host"
    check_node "$host" >/dev/null || repair=1
  done
  if [ "$repair" -eq 1 ]; then
    for host in $hosts; do
      address=$(getent hosts "$host" | awk 'NR == 1 { print $1 }')
      [ -n "$address" ] || reject "cannot resolve existing member $host"
      for peer in $hosts; do
        if [ "$peer" != "$host" ]; then
          redis -h "$peer" cluster meet "$address" 6379 >/dev/null ||
            reject "cannot reconnect $peer to existing member $host"
        fi
      done
    done
  fi
fi

deadline=$(($(date +%s) + 45))
while [ "$(date +%s)" -lt "$deadline" ]; do
  pending=''
  reference=''
  for host in $hosts; do
    if [ "$(date +%s)" -ge "$deadline" ]; then reject "topology check timed out at $host"; fi
    if topology=$(check_node "$host"); then
      if [ -z "$reference" ]; then reference="$topology"; fi
      if [ "$topology" != "$reference" ]; then pending="$pending $host"; fi
    else
      pending="$pending $host"
    fi
  done
  if [ -z "$pending" ]; then
    echo "REDIS_TOPOLOGY_READY: $expected_shards shards, $expected_replicas replicas per shard"
    exit 0
  fi
  sleep 1
done
reject "member, slot or replica mismatch on:$pending"
''';
