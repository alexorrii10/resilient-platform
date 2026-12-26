# Network failures between the API and the database (port 5432), for experiments 4 and 5.
# full profile: Chaos Mesh. lite profile: the same kernel mechanisms (netem, iptables) applied by hand
# in the network of each API Pod, because the Chaos Mesh operator does not fit in a small computer.
FAULT_SECONDS=30

in_api_pods() {  # runs a command inside the network namespace of every API Pod
  local node pod
  kubectl -n "$NS" get pods -l app.kubernetes.io/name=api --field-selector=status.phase=Running \
    -o jsonpath='{range .items[*]}{.spec.nodeName} {.metadata.name}{"\n"}{end}' | while read -r node pod; do
    docker exec "$node" sh -c 'id=$(crictl pods -q --state ready --name "$1"); pid=$(crictl inspectp -o go-template --template "{{.info.pid}}" "$id"); nsenter -t "$pid" -n sh -c "$2"' _ "$pod" "$1" </dev/null
  done
}

DELAY_ON='tc qdisc add dev eth0 root handle 1: prio priomap 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 && tc qdisc add dev eth0 parent 1:3 handle 30: netem delay 300ms && tc filter add dev eth0 parent 1: protocol ip u32 match ip protocol 6 0xff match ip dport 5432 0xffff flowid 1:3'
DELAY_OFF='tc qdisc del dev eth0 root 2>/dev/null || true'
CUT_ON='iptables -I OUTPUT -p tcp --dport 5432 -j DROP && iptables -I INPUT -p tcp --sport 5432 -j DROP'
CUT_OFF='iptables -D OUTPUT -p tcp --dport 5432 -j DROP 2>/dev/null; iptables -D INPUT -p tcp --sport 5432 -j DROP 2>/dev/null; true'

network_fault() {  # network_fault delay|partition
  if [ "$PROFILE" = lite ]; then
    if [ "$1" = delay ]; then in_api_pods "$DELAY_ON"; sleep $FAULT_SECONDS; in_api_pods "$DELAY_OFF"
    else in_api_pods "$CUT_ON"; sleep $FAULT_SECONDS; in_api_pods "$CUT_OFF"; fi
    log "network restored"; return
  fi
  local direction=to extra='delay: { latency: 300ms }'
  [ "$1" = delay ] || { direction=both; extra=''; }
  kubectl apply -f - >/dev/null <<Y
apiVersion: chaos-mesh.org/v1alpha1
kind: NetworkChaos
metadata: { name: db-fault, namespace: $NS }
spec:
  action: $1
  mode: all
  selector: { namespaces: [$NS], labelSelectors: { app.kubernetes.io/name: api } }
  direction: $direction
  target: { mode: all, selector: { namespaces: [$NS], labelSelectors: { cnpg.io/cluster: db } } }
  $extra
  duration: ${FAULT_SECONDS}s
Y
}
network_repair() {
  if [ "$PROFILE" = lite ]; then in_api_pods "$DELAY_OFF; $CUT_OFF"
  else kubectl -n "$NS" delete networkchaos db-fault --ignore-not-found --timeout=60s >/dev/null; fi
}
