title="Add 300 ms of latency to the database"; AFTER=${AFTER:-50}
. tests/chaos/network.sh
inject() { network_fault delay; }
repair() { network_repair; }
