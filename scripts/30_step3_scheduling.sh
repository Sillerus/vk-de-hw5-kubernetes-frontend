#!/usr/bin/env bash
source "$(dirname "$0")/env.sh"
cd $REPO/k8s
kubectl delete job -n hw5 cpu-first cpu-second batch-low urgent-high --ignore-not-found >/dev/null 2>&1
kubectl delete ns hw5-quota --ignore-not-found --wait=true >/dev/null 2>&1
watchpods() { setsid bash -c "kubectl get pods -n $1 -l step=3 -w --no-headers -o custom-columns=POD:.metadata.name,PHASE:.status.phase,NODE:.spec.nodeName,REASON:.status.containerStatuses[0].state.terminated.reason 2>/dev/null \
               | while read l; do echo \"\$(date +%H:%M:%S) \$l\"; done" > $REPO/logs/$2 2>/dev/null & echo $!; }
stopwatch() { kill -- -$1 2>/dev/null; sleep 1; }
podevents() { kubectl get events -n $1 --sort-by=.lastTimestamp -o custom-columns=TIME:.lastTimestamp,TYPE:.type,REASON:.reason,OBJECT:.involvedObject.name,MESSAGE:.message | grep -E "$2"; }

echo "=== 3.0 Сколько CPU уже занято заявками на узле"
run 'kubectl describe node $NODE | sed -n "/Allocated resources/,/Events/p" | head -9'
read ALLOC REQ JOB < <(kubectl get node $NODE -o json | python3 -c "
import json, subprocess, sys
def m(v): return int(float(v[:-1])) if v.endswith('m') else int(float(v) * 1000)
alloc = m(json.load(sys.stdin)['status']['allocatable']['cpu'])
pods = json.loads(subprocess.check_output(['kubectl', 'get', 'pods', '-A', '--field-selector', 'spec.nodeName=$NODE', '-o', 'json']))['items']
req = sum(m(c.get('resources', {}).get('requests', {}).get('cpu', '0')) for p in pods
          if p['status'].get('phase') not in ('Succeeded', 'Failed') for c in p['spec']['containers'])
print(alloc, req, (alloc - req) * 3 // 4 // 50 * 50)")
echo; echo "allocatable ${ALLOC}m, уже заявлено ${REQ}m, свободно $((ALLOC-REQ))m -> заявка заданий шага 3 = ${JOB}m (одно помещается, два: $((2*JOB))m > $((ALLOC-REQ))m)"
sed -i -E "s/cpu: [0-9]+m/cpu: ${JOB}m/g" 30-cpu-wait.yaml 32-preemption.yaml

echo; echo "=== 3.1 Ожидание при нехватке CPU: два задания по ${JOB}m"
W=$(watchpods hw5 30_cpu_watch.txt)
run 'grep -B1 -A1 "cpu: ${JOB}m" 30-cpu-wait.yaml | head -3'
run 'kubectl apply -f 30-cpu-wait.yaml'
sleep 6
run 'kubectl get pods -n hw5 -l step=3 -o wide'
run 'kubectl describe pod -n hw5 -l job=cpu-second | sed -n "/^Events/,\$p"'
waitjob hw5 cpu-first 300; waitjob hw5 cpu-second 300
stopwatch $W hw5
run 'cat $REPO/logs/30_cpu_watch.txt'
run 'podevents hw5 "cpu-(first|second)"'
run 'kubectl get pods -n hw5 -l step=3 -o custom-columns=POD:.metadata.name,CREATED:.metadata.creationTimestamp,STARTED:.status.startTime,FINISHED:.status.containerStatuses[0].state.terminated.finishedAt'
run 'kubectl logs -n hw5 job/cpu-second'

echo; echo "=== 3.2 Вытеснение: низкий приоритет работает, приходит высокий"
run 'kubectl apply -f 31-priorityclasses.yaml'
run 'kubectl get priorityclass hw5-low hw5-high'
W=$(watchpods hw5 32_preemption_watch.txt)
run 'kubectl apply -f <(sed -n "1,/^---/p" 32-preemption.yaml | sed "\$d")'
sleep 12
run 'kubectl get pods -n hw5 -l job=batch-low -o wide'
run 'kubectl apply -f 32-preemption.yaml'
sleep 8
run 'kubectl get pods -n hw5 -l "job in (batch-low,urgent-high)" -o custom-columns=POD:.metadata.name,PRIORITY:.spec.priority,CLASS:.spec.priorityClassName,PHASE:.status.phase,NOMINATED:.status.nominatedNodeName'
waitjob hw5 urgent-high 300; waitjob hw5 batch-low 600
stopwatch $W hw5
run 'cat $REPO/logs/32_preemption_watch.txt'
run 'podevents hw5 "batch-low|urgent-high" | grep -E "Preempt|FailedScheduling|Scheduled|Killing|SuccessfulCreate|Completed"'
run 'kubectl get pods -n hw5 -l "job in (batch-low,urgent-high)" -o custom-columns=POD:.metadata.name,CLASS:.spec.priorityClassName,PHASE:.status.phase,DISRUPTION:.status.conditions[?\(@.type==\"DisruptionTarget\"\)].reason,STARTED:.status.startTime'
run 'kubectl describe job -n hw5 batch-low | grep -E "Pods Statuses|Pod Failure Policy" -A1 | head -4'
run 'kubectl logs -n hw5 job/urgent-high'

echo; echo "=== 3.3 Квота пространства имён"
LIMIT=$(grep -o "memory: [0-9]*Mi" 12-job-tuned.yaml | head -1 | grep -o "[0-9]*")
sed -i -E "s/memory: [0-9]+Mi/memory: ${LIMIT}Mi/g" 34-quota-jobs.yaml
run 'kubectl apply -f 33-quota.yaml'
run 'kubectl describe resourcequota -n hw5-quota'
W=$(watchpods hw5-quota 33_quota_watch.txt)
run 'kubectl apply -f 34-quota-jobs.yaml'
sleep 4
run 'kubectl get pods -n hw5-quota'
run 'kubectl describe resourcequota -n hw5-quota'
run 'podevents hw5-quota "quota-b" | head -3'
run 'kubectl apply -f 35-quota-noresources.yaml'
sleep 3
run 'podevents hw5-quota "quota-noresources" | head -2'
waitjob hw5-quota quota-a 300; waitjob hw5-quota quota-b 400
sleep 2; stopwatch $W hw5-quota
run 'cat $REPO/logs/33_quota_watch.txt'
run 'kubectl get jobs -n hw5-quota'
run 'kubectl get pods -n hw5-quota -o custom-columns=POD:.metadata.name,CREATED:.metadata.creationTimestamp,STARTED:.status.startTime,FINISHED:.status.containerStatuses[0].state.terminated.finishedAt,REASON:.status.containerStatuses[0].state.terminated.reason'
run 'kubectl logs -n hw5-quota job/quota-b | tail -3'
