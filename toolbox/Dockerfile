FROM ubuntu:24.04
RUN apt-get update \
 && apt-get install -y --no-install-recommends docker.io docker-buildx python3 python3-boto3 \
      curl ca-certificates unzip procps util-linux \
 && rm -rf /var/lib/apt/lists/*
COPY --chmod=755 kind /usr/local/bin/kind
ENV TZ=MSK-3
WORKDIR /work/repo
