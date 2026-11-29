#!/bin/sh
export KUBECTL_PORT_FORWARD_WEBSOCKETS=false
kubectl -n data port-forward svc/postgres 5432:5432
