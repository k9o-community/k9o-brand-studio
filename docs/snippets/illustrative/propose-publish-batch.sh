#!/bin/sh
# Propose a publish batch over approved assets. Nothing is sent to a channel.
# Needs an operator token with the PROJECT_EDITOR role in K9O_OPERATOR_TOKEN.
set -eu

curl -sS -X POST "<gateway-url>/@<project-slug>/extensions/brand-studio/api/content/publish/batch" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -w '\nHTTP %{http_code}\n' \
  -d '{ "batch_id": "spring-launch-1", "asset_ids": ["<asset-id-1>", "<asset-id-2>"] }'
