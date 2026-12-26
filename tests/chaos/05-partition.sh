title="Cut the network between the API and the database for 30 s"; AFTER=${AFTER:-50}
. tests/chaos/network.sh
inject() { network_fault partition; }
repair() { network_repair; }
