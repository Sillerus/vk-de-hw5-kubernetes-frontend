#!/usr/bin/env bash
source "$(dirname "$0")/env.sh"
run 'docker version --format "Docker: клиент {{.Client.Version}}, сервер {{.Server.Version}} ({{.Server.Os}}/{{.Server.Arch}})"'
run 'docker info --format "ресурсы Docker Desktop: {{.NCPU}} CPU, {{.MemTotal}} байт памяти, ядро {{.KernelVersion}}, cgroup v{{.CgroupVersion}}"'
run 'kind version'
if ! kind get clusters 2>/dev/null | grep -qx $CLUSTER; then
  run "kind create cluster --name $CLUSTER --wait 180s 2>&1"
fi
docker network connect kind "$(hostname)" 2>/dev/null
mkdir -p /root/.kube
kind get kubeconfig --name $CLUSTER --internal > $KUBECONFIG
docker cp $NODE:/usr/bin/kubectl /usr/local/bin/kubectl >/dev/null
run 'kubectl version'
run 'kubectl get nodes -o wide'
run 'kubectl describe node | grep -A6 -E "^(Capacity|Allocatable):"'
run 'kubectl get pods -n kube-system'
run 'kubectl get storageclass'
