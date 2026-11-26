#!/usr/bin/env bash
source "$(dirname "$0")/env.sh"
cd $REPO/k8s
kubectl delete job -n hw5 pairs-oom pairs-measure pairs-below pairs-tuned --ignore-not-found >/dev/null 2>&1
run 'kubectl apply -f 00-namespace.yaml'

echo; echo "=== 1.1 Предел памяти 256 МиБ при частях по 256 МиБ"
run 'kubectl apply -f 10-job-oom.yaml'
waitjob hw5 pairs-oom 300
run 'kubectl get pods -n hw5 -l job-name=pairs-oom -o wide'
run "kubectl get pods -n hw5 -l job-name=pairs-oom -o jsonpath='{range .items[*]}{.metadata.name}{\": reason=\"}{.status.containerStatuses[0].state.terminated.reason}{\", exitCode=\"}{.status.containerStatuses[0].state.terminated.exitCode}{\"\\n\"}{end}'"
run 'kubectl describe pod -n hw5 -l job-name=pairs-oom | grep -E "Limits|Requests|memory|cpu|State|Reason|Exit Code|QoS" '
run 'kubectl logs -n hw5 job/pairs-oom'
run 'kubectl describe job -n hw5 pairs-oom | grep -A5 -E "^Events|Pods Statuses"'

echo; echo "=== 1.2 Замер пика: предел 2 ГиБ, заявка 1 ГиБ"
run 'kubectl apply -f 11-job-measure.yaml'
waitjob hw5 pairs-measure 600
run 'kubectl get pods -n hw5 -l job-name=pairs-measure'
run 'kubectl logs -n hw5 job/pairs-measure'
PEAK=$(kubectl logs -n hw5 job/pairs-measure | grep -o "пик памяти: cgroup [a-z_.]* = [0-9.]*" | grep -o "[0-9.]*$")
[ -n "$PEAK" ] || PEAK=$(kubectl logs -n hw5 job/pairs-measure | grep -o "ru_maxrss = [0-9.]*" | grep -o "[0-9.]*$")
LIMIT=$(python3 -c "import math; print(math.ceil($PEAK*1.2/16)*16)")
echo; echo "пик по cgroup: $PEAK МиБ -> предел = пик x 1.2, округлённый вверх до 16 МиБ = ${LIMIT}Mi"

BELOW=$(python3 -c "print(int(($PEAK - 48) // 16 * 16))")
echo; echo "=== 1.3 Проверка: предел ${BELOW} МиБ, чуть ниже измеренного пика (пик - 48 МиБ, вниз до 16 МиБ)"
sed -e "s/pairs-measure/pairs-below/g" -e "s/requests: {cpu: 500m, memory: 1Gi}/requests: {cpu: 500m, memory: ${BELOW}Mi}/" \
    -e "s/limits:   {cpu: \"1\", memory: 2Gi}/limits:   {cpu: \"1\", memory: ${BELOW}Mi}/" 11-job-measure.yaml > 11b-job-below-peak.yaml
run 'kubectl apply -f 11b-job-below-peak.yaml'
waitjob hw5 pairs-below 300
run 'kubectl get pods -n hw5 -l job-name=pairs-below'
run 'kubectl logs -n hw5 job/pairs-below'

echo; echo "=== 1.4 Подобранный предел ${LIMIT} МиБ (заявка памяти = предел, класс Guaranteed)"
sed -e "s/pairs-measure/pairs-tuned/g" -e "s/requests: {cpu: 500m, memory: 1Gi}/requests: {cpu: \"1\", memory: ${LIMIT}Mi}/" \
    -e "s/limits:   {cpu: \"1\", memory: 2Gi}/limits:   {cpu: \"1\", memory: ${LIMIT}Mi}/" 11-job-measure.yaml > 12-job-tuned.yaml
run 'grep -A3 resources: 12-job-tuned.yaml'
run 'kubectl apply -f 12-job-tuned.yaml'
waitjob hw5 pairs-tuned 600
run 'kubectl get pods -n hw5 -l step=1 -o custom-columns=POD:.metadata.name,STATUS:.status.phase,REASON:.status.containerStatuses[0].state.terminated.reason,EXIT:.status.containerStatuses[0].state.terminated.exitCode,QOS:.status.qosClass,MEM_LIMIT:.spec.containers[0].resources.limits.memory'
run 'kubectl logs -n hw5 job/pairs-tuned'
