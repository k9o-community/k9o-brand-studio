#!/bin/sh
# Send a creative brief and read the per-variant answer.
# Needs an operator token with the PROJECT_EDITOR role in K9O_OPERATOR_TOKEN.
set -eu

curl -sS -X POST "<gateway-url>/@<project-slug>/extensions/brand-studio/api/content/generate" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -w '\nHTTP %{http_code}\n' \
  -d '{
    "brief_id": "spring-launch",
    "title": "Spring launch",
    "key_message": "Built to last, plainly.",
    "channels": ["social", "email"],
    "markets": ["en-US", "de-DE"]
  }'
