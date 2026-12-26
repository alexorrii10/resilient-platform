title="Cut the network between the API and the database for 30 s"; AFTER=${AFTER:-50}
inject() { kubectl apply -f - >/dev/null <<Y
apiVersion: chaos-mesh.org/v1alpha1
kind: NetworkChaos
metadata: { name: db-partition, namespace: $NS }
spec:
  action: partition
  mode: all
  selector: { namespaces: [$NS], labelSelectors: { app.kubernetes.io/name: api } }
  direction: both
  target: { mode: all, selector: { namespaces: [$NS], labelSelectors: { cnpg.io/cluster: db } } }
  duration: 30s
Y
}
repair() { kubectl -n "$NS" delete networkchaos db-partition --ignore-not-found --timeout=60s >/dev/null; }
