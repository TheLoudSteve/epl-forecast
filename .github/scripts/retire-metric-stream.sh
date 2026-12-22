#!/usr/bin/env bash
set -euo pipefail

environment="$1"
expected_account="$2"
region="$3"
account="$(aws sts get-caller-identity --query Account --output text)"

if [[ "$account" != "$expected_account" ]]; then
  echo "Expected AWS account $expected_account, got $account" >&2
  exit 1
fi

stream="NewRelic-Metric-Stream-${environment}"
bucket="epl-metric-stream-backup-${environment}-${account}"

if aws cloudwatch get-metric-stream --name "$stream" --region "$region" >/dev/null 2>&1; then
  aws cloudwatch stop-metric-streams --names "$stream" --region "$region"
  for attempt in {1..30}; do
    state="$(aws cloudwatch get-metric-stream --name "$stream" --region "$region" --query State --output text)"
    if [[ "$state" == "stopped" ]]; then
      break
    fi
    sleep 2
  done
  if [[ "$state" != "stopped" ]]; then
    echo "Metric stream did not stop: $stream ($state)" >&2
    exit 1
  fi
  # Allow Firehose's retry and S3 buffer windows to flush before emptying
  # the bucket that CloudFormation will delete in this deployment.
  sleep 420
fi

# CloudFormation cannot delete a bucket containing failed delivery backups.
if aws s3api head-bucket --bucket "$bucket" --region "$region" >/dev/null 2>&1; then
  aws s3 rm "s3://$bucket/" --recursive --only-show-errors --region "$region"
fi
