#!/usr/bin/env bash
source "$(dirname "$0")/env.sh"
docker rm -f $HOST_S3 >/dev/null 2>&1
docker volume rm hw5-hostdisk1 hw5-hostdisk2 hw5-hostdisk3 hw5-hostdisk4 >/dev/null 2>&1
run "docker run -d --name $HOST_S3 --network kind \
  -v hw5-hostdisk1:/data/disk1 -v hw5-hostdisk2:/data/disk2 -v hw5-hostdisk3:/data/disk3 -v hw5-hostdisk4:/data/disk4 \
  -e RUSTFS_ACCESS_KEY -e RUSTFS_SECRET_KEY -e RUSTFS_ERASURE_SET_DRIVE_COUNT=4 -e RUSTFS_STORAGE_CLASS_STANDARD=EC:2 \
  -e RUSTFS_UNSAFE_BYPASS_DISK_CHECK=true hw5/rustfs:1.0.1 /data/disk1 /data/disk2 /data/disk3 /data/disk4"
for i in $(seq 60); do curl -sf -o /dev/null http://$HOST_S3:9000/health && break; sleep 1; done
HOST_IP=$(docker inspect -f '{{(index .NetworkSettings.Networks "kind").IPAddress}}' $HOST_S3)
run "curl -s -o /dev/null -w 'хранилище ДЗ 2: контейнер $HOST_S3, IP в сети kind $HOST_IP, health %{http_code}\n' http://$HOST_S3:9000/health"
run 'ls -l $DATA/it_vacancies_2024.csv; sha256sum $DATA/it_vacancies_2024.csv'
run "S3_ENDPOINT=http://$HOST_S3:9000 python3 $REPO/app/s3tool.py upload $DATA/it_vacancies_2024.csv"
kubectl apply -f $REPO/k8s/00-namespace.yaml >/dev/null
kubectl create configmap s3-endpoints -n hw5 --from-literal=HOST_S3=http://$HOST_IP:9000 \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null
run 'kubectl get configmap -n hw5 s3-endpoints -o jsonpath="{.data}"; echo'
