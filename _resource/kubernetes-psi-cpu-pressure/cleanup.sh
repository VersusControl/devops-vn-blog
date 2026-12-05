#!/usr/bin/env bash
# Delete the lab cluster. Your other clusters and contexts are not touched.
kind delete cluster --name psi-lab
