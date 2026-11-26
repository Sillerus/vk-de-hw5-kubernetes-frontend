import hashlib
import os
import sys
import time

import boto3
from botocore.config import Config
from boto3.s3.transfer import TransferConfig

BUCKET = os.environ.get("S3_BUCKET", "hh-lake")
KEY = "raw/it_vacancies_2024.csv"

def client(endpoint):
    return boto3.client("s3", endpoint_url=endpoint, region_name="us-east-1",
                        aws_access_key_id=os.environ["RUSTFS_ACCESS_KEY"],
                        aws_secret_access_key=os.environ["RUSTFS_SECRET_KEY"],
                        config=Config(s3={"addressing_style": "path"}, retries={"max_attempts": 10}))

def sha_object(s3, key):
    h, n = hashlib.sha256(), 0
    body = s3.get_object(Bucket=BUCKET, Key=key)["Body"]
    for b in iter(lambda: body.read(8 << 20), b""):
        h.update(b)
        n += len(b)
    return n, h.hexdigest()

def ensure_bucket(s3):
    if BUCKET not in [b["Name"] for b in s3.list_buckets().get("Buckets", [])]:
        s3.create_bucket(Bucket=BUCKET)
        print(f"bucket created: {BUCKET}", flush=True)

def wait_ready(s3, what):
    for i in range(60):
        try:
            s3.list_buckets()
            return
        except Exception as e:
            print(f"{what}: ещё не готово ({type(e).__name__}), жду", flush=True)
            time.sleep(2)
    raise SystemExit(f"{what} недоступно")

def main():
    mode = sys.argv[1]
    dst = client(os.environ["S3_ENDPOINT"])
    wait_ready(dst, os.environ["S3_ENDPOINT"])
    if mode == "upload":
        src = sys.argv[2]
        ensure_bucket(dst)
        t = time.time()
        dst.upload_file(src, BUCKET, KEY, Config=TransferConfig(multipart_chunksize=64 << 20))
        print(f"upload {src} -> s3://{BUCKET}/{KEY}: {time.time() - t:.1f} s", flush=True)
    elif mode == "migrate":
        src = client(os.environ["SRC_ENDPOINT"])
        wait_ready(src, os.environ["SRC_ENDPOINT"])
        ensure_bucket(dst)
        n0, sha0 = sha_object(src, KEY)
        print(f"источник  {os.environ['SRC_ENDPOINT']}/{BUCKET}/{KEY}: {n0} байт, sha256 {sha0}", flush=True)
        t = time.time()
        body = src.get_object(Bucket=BUCKET, Key=KEY)["Body"]
        dst.upload_fileobj(body, BUCKET, KEY,
                           Config=TransferConfig(multipart_chunksize=16 << 20, max_concurrency=4))
        print(f"копирование: {time.time() - t:.1f} s", flush=True)
    for o in dst.list_objects_v2(Bucket=BUCKET, Prefix="raw/").get("Contents", []):
        print(f"{o['Size']:>12} s3://{BUCKET}/{o['Key']}", flush=True)
    if mode in ("upload", "migrate"):
        n, sha = sha_object(dst, KEY)
        print(f"назначение {os.environ['S3_ENDPOINT']}/{BUCKET}/{KEY}: {n} байт, sha256 {sha}", flush=True)
        if mode == "migrate":
            print("SHA-256 совпадает" if sha == sha0 else "SHA-256 НЕ совпадает", flush=True)

if __name__ == "__main__":
    main()
