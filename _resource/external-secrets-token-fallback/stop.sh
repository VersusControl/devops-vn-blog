#!/bin/sh
# Deletes the lab cluster and its kubeconfig.
kind delete cluster --name eso-check --kubeconfig "${TMPDIR:-/tmp}/kind-eso-check.kubeconfig"
rm -f "${TMPDIR:-/tmp}/kind-eso-check.kubeconfig"
