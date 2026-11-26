export REPO=${REPO:-/work/repo}
export DATA=${DATA:-/work/data}
export CLUSTER=hw5
export NODE=$CLUSTER-control-plane
export HOST_S3=hw5-host-s3
export RUSTFS_ACCESS_KEY=hhadmin RUSTFS_SECRET_KEY=hhadmin-secret-2026
export KUBECONFIG=/root/.kube/config
export TZ=${TZ:-MSK-3}
run() { echo; echo "[$(date +%H:%M:%S)] \$ $*"; eval "$@"; }
waitjob() { for i in $(seq 1 $3); do
  c=$(kubectl get job -n $1 $2 -o jsonpath='{range .status.conditions[*]}{.type}={.status} {end}' 2>/dev/null)
  case "$c" in *Complete=True*|*Failed=True*) return 0;; esac; sleep 1; done; }
