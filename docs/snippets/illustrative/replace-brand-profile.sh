#!/bin/sh
# Replace the approved brand profile: propose the new record and propose the old one as superseded.
# Needs an operator token with the PROJECT_EDITOR role in K9O_OPERATOR_TOKEN.
set -eu

curl -sS -X POST "<gateway-url>/@<project-slug>/extensions/brand-studio/api/brand-profile/ratify" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -w '\nHTTP %{http_code}\n' \
  -d '{
    "voice": "Plain, warm, short sentences. Never salesy.",
    "forbidden_terms": ["synergy", "world-class", "revolutionary"],
    "rights_policy": { "watchlist_terms": ["Acme Corp"], "flag_trademark_symbols": true },
    "length_per_channel": { "social": 280, "email": 1200 },
    "corpus_index": "brand-corpus",
    "locale_by_market": { "en-US": "en-US", "de-DE": "de-DE" },
    "supersedes": "<record-id>"
  }'
