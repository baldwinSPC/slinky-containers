#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Runs add_kubectl_auth_check from ClusterMAX's Kubernetes collector against a
# stub kubectl that denies every probe the way kubectl does: it prints "no" and
# exits 1. The entries it collects then go through jq -s, as the collector
# sends them. test-clustermax.sh runs this inside clustermax_audit; on a host
# it takes the collector of a ClusterMAX checkout:
#
#   clustermax-denied-auth.sh [path/to/cluster-audit-k8s.sh]
#
# Prints "auth-json: ok" and exits 0 only when the stub answered both probes and
# jq parses both entries, each recording the denial as allowed false with the
# answer "no".

set -uo pipefail

collector="${1:-/opt/clustermax/cmax/scripts/1-audit/cluster-audit-k8s.sh}"
fn="$(sed -n '/^add_kubectl_auth_check() {$/,/^}$/p' "$collector" 2>/dev/null)"
if [[ -z $fn ]]; then
	echo "auth-json: no add_kubectl_auth_check in $collector"
	exit 1
fi

stub="$(mktemp -d)"
trap 'rm -rf "$stub"' EXIT
cat >"$stub/kubectl" <<EOF
#!/bin/sh
echo "\$*" >>"$stub/calls"
echo no
exit 1
EOF
chmod +x "$stub/kubectl"

# The collector's own state and output helpers, which the function uses.
print_info() { :; }
print_warn() { :; }
KUBECTL_AUTH_JSON_ENTRIES=()
KUBECTL_RBAC_SUMMARY=pass
eval "$fn"

PATH="$stub:$PATH"
add_kubectl_auth_check listNodes list nodes
add_kubectl_auth_check createServices create services --all-namespaces

calls=0
[[ -f $stub/calls ]] && calls="$(wc -l <"$stub/calls" | tr -d ' ')"
echo "auth-json: stub kubectl answered ${calls} probe(s), RBAC summary ${KUBECTL_RBAC_SUMMARY}"

parsed="$(printf '%s\n' "${KUBECTL_AUTH_JSON_ENTRIES[@]}" | jq -s . 2>&1)"
rc=$?
if ((rc != 0)); then
	echo "auth-json: jq -s exited ${rc}: $(head -n 1 <<<"$parsed")"
	exit 1
fi
if [[ $calls == 2 ]] && jq -e 'length == 2 and all(.[]; .allowed == false and .result == "no")' >/dev/null <<<"$parsed"; then
	echo "auth-json: ok"
	exit 0
fi
echo "auth-json: the entries parse but do not record two denials: $(jq -c . <<<"$parsed")"
exit 1
