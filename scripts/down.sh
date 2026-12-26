#!/usr/bin/env bash
. "$(dirname "$0")/env.sh"
kind delete cluster --name "$CLUSTER"
rm -f kubeconfig
