#!/usr/bin/env bash
source "$(dirname "$0")/env.sh"
cd $REPO
mkdir -p logs && rm -f logs/*.txt
[ -f $DATA/it_vacancies_2024.csv ] || { echo "нет $DATA/it_vacancies_2024.csv"; exit 1; }
kind delete cluster --name $CLUSTER 2>/dev/null
step() { echo "[$(date +%H:%M:%S)] $1 -> logs/$2"; bash scripts/$1 > logs/$2 2>&1; tail -3 logs/$2; }
step 00_cluster.sh           00_cluster.txt
step 01_images.sh            01_images.txt
step 02_host_s3.sh           02_host_s3.txt
step 10_step1_memory.sh      10_step1_memory.txt
step 20_step2_s3_parallel.sh 20_step2_s3_parallel.txt
step 30_step3_scheduling.sh  30_step3_scheduling.txt
echo "[$(date +%H:%M:%S)] готово, журналы в logs/"
