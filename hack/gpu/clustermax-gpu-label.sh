#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Runs primary_gpu_label from ClusterMAX's Kubernetes collector, which its GPU
# inventory calls on any cluster with a GPU node, against a node list of one CPU
# node and one NVIDIA GPU node. The function binds jq --arg label, which jq
# accepts from 1.7. test-clustermax.sh runs this inside clustermax_audit; on a
# host it takes the collector of a ClusterMAX checkout:
#
#   clustermax-gpu-label.sh [path/to/cluster-audit-k8s.sh]
#
# Prints "gpu-label: ok" and exits 0 only when the function returns the GPU
# node's label and nothing for a label the GPU node does not carry.

set -uo pipefail

collector="${1:-/opt/clustermax/cmax/scripts/1-audit/cluster-audit-k8s.sh}"
fn="$(sed -n '/^primary_gpu_label() {$/,/^}$/p' "$collector" 2>/dev/null)"
if [[ -z $fn ]]; then
	echo "gpu-label: no primary_gpu_label in $collector"
	exit 1
fi
eval "$fn"

# The collector's own inputs to the function. The CPU node comes first and
# carries the label too, so a lookup that ignores the GPU node list fails.
NODES_JSON='{"items": [
  {"metadata": {"name": "cpu-0", "labels": {"nvidia.com/gpu.product": "not-a-gpu-node"}}},
  {"metadata": {"name": "gpu-0", "labels": {"nvidia.com/gpu.product": "NVIDIA-TEST-GPU"}}}
]}'
PRIMARY_GPU_NODE_NAMES_JSON='["gpu-0"]'

product="$(primary_gpu_label nvidia.com/gpu.product 2>&1)"
rc=$?
if ((rc != 0)); then
	echo "gpu-label: primary_gpu_label exited ${rc}: $(head -n 2 <<<"$product" | tr '\n' ' ')"
	exit 1
fi
absent="$(primary_gpu_label nvidia.com/cuda.runtime.major 2>&1)"
rc=$?
if ((rc != 0)); then
	echo "gpu-label: primary_gpu_label exited ${rc} for an absent label: $(head -n 2 <<<"$absent" | tr '\n' ' ')"
	exit 1
fi
if [[ $product == NVIDIA-TEST-GPU && -z $absent ]]; then
	echo "gpu-label: ok"
	exit 0
fi
echo "gpu-label: got product '${product}' and absent label '${absent}', want 'NVIDIA-TEST-GPU' and ''"
exit 1
