FROM ubuntu:24.04
RUN apt-get update \
 && apt-get install -y --no-install-recommends python3 python3-boto3 \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY app/ /app/
ENV PYTHONUNBUFFERED=1 S3_BUCKET=hh-lake
ENTRYPOINT ["python3", "/app/pairs_job.py"]
CMD ["single"]
