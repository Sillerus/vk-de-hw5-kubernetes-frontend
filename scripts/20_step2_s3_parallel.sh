#!/usr/bin/env bash
source "$(dirname "$0")/env.sh"
cd $REPO/k8s
kubectl delete job -n hw5 s3-migrate pairs-map pairs-reduce --ignore-not-found >/dev/null 2>&1

echo "=== 2.1 RustFS в кластере"
run 'kubectl apply -f 20-rustfs.yaml'
kubectl rollout status -n hw5 statefulset/rustfs --timeout=180s
run 'kubectl get statefulset,pod,svc -n hw5 -l app=rustfs -o wide; kubectl get svc -n hw5 rustfs'
run 'kubectl get pvc -n hw5'
run 'kubectl exec -n hw5 rustfs-0 -- rustfs --version | head -1'
run 'kubectl exec -n hw5 rustfs-0 -- sh -c "ls /data; df -h /data/rustfs0 | tail -1"'

echo; echo "=== 2.2 Перенос объекта из хранилища ДЗ 2 (контейнер вне кластера) в RustFS кластера"
run 'kubectl apply -f 21-migrate-job.yaml'
waitjob hw5 s3-migrate 600
run 'kubectl logs -n hw5 job/s3-migrate'
run 'docker exec $NODE sh -c "du -sb /var/local-path-provisioner/*hw5_data*-rustfs-0"'

echo; echo "=== 2.3 Indexed Job: 8 частей, parallelism 3"
setsid bash -c "kubectl get pods -n hw5 -l job-name=pairs-map -w --no-headers 2>/dev/null | while read l; do echo \"\$(date +%H:%M:%S.%3N) \$l\"; done" > $REPO/logs/20_map_watch.txt 2>/dev/null &
W=$!
run 'kubectl apply -f 22-pairs-map.yaml'
sleep 4
run 'kubectl get pods -n hw5 -l job-name=pairs-map -o wide'
waitjob hw5 pairs-map 900
kill -- -$W 2>/dev/null; sleep 1
run "kubectl get pods -n hw5 -l job-name=pairs-map --sort-by=.status.startTime -o custom-columns=POD:.metadata.name,INDEX:.metadata.annotations.batch\\\\.kubernetes\\\\.io/job-completion-index,START:.status.startTime,FINISH:.status.containerStatuses[0].state.terminated.finishedAt,REASON:.status.containerStatuses[0].state.terminated.reason"
run 'kubectl describe job -n hw5 pairs-map | grep -E "Completions|Parallelism|Completion Mode|Pods Statuses|Completed Indexes"'
run 'for p in $(kubectl get pods -n hw5 -l job-name=pairs-map --sort-by=.metadata.annotations.batch\\.kubernetes\\.io/job-completion-index -o name); do kubectl logs -n hw5 $p | grep -E "готова|пик памяти"; done'
run 'cat $REPO/logs/20_map_watch.txt'

echo; echo "=== 2.4 Сведение частей и сверка с ДЗ 3"
run 'kubectl apply -f 23-pairs-reduce.yaml'
waitjob hw5 pairs-reduce 600
run 'kubectl get pods -n hw5 -l job-name=pairs-reduce'
run 'kubectl logs -n hw5 job/pairs-reduce'
