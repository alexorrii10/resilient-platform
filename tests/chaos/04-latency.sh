title="Add 300 ms of latency to the database"; AFTER=${AFTER:-60}
inject() { kubectl apply -f - >/dev/null <<Y
apiVersion: chaos-mesh.org/v1alpha1
kind: NetworkChaos
metadata: { name: db-latency, namespace: $NS }
spec:
  action: delay
  mode: all
  selector: { namespaces: [$NS], labelSelectors: { app.kubernetes.io/name: api } }
  direction: to
  target: { mode: all, selector: { namespaces: [$NS], labelSelectors: { cnpg.io/cluster: db } } }
  delay: { latency: 300ms }
  duration: 30s
Y
}
repair() { kubectl -n "$NS" delete networkchaos db-latency --ignore-not-found --timeout=60s >/dev/null; }
