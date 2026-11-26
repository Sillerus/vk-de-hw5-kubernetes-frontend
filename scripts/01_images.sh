#!/usr/bin/env bash
source "$(dirname "$0")/env.sh"
cd $REPO
[ -f bin/rustfs ] || bash scripts/get_rustfs.sh
run 'docker pull ubuntu:24.04 2>&1 | tail -2'
run 'docker image inspect ubuntu:24.04 --format "{{.Id}} {{index .RepoDigests 0}}"'
run 'docker build -t hw5/pairs-job:1.0 . 2>&1 | tail -3'
run 'docker build -t hw5/rustfs:1.0.1 -f Dockerfile.rustfs bin 2>&1 | tail -3'
run 'docker images "hw5/*"'
run 'docker run --rm --entrypoint python3 hw5/pairs-job:1.0 -c "import sys, boto3; print(\"python\", sys.version.split()[0], \"boto3\", boto3.__version__)"'
run "kind load docker-image --name $CLUSTER hw5/pairs-job:1.0 hw5/rustfs:1.0.1 2>&1"
run "docker exec $NODE crictl images | grep -E 'IMAGE|hw5'"
