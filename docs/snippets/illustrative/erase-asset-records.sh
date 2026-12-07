#!/bin/sh
# Delete the approved records of one asset. Needs an operator token with the PROJECT_ADMIN role in K9O_OPERATOR_TOKEN.
set -eu

curl -sS -X DELETE "<gateway-url>/@<project-slug>/extensions/brand-studio/api/assets/<asset-id>/records" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -w '\nHTTP %{http_code}\n'
