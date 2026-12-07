# Brand Studio

Brand Studio is an AI agent extension that holds a project's brand profile and queues brand content for approval: it proposes the brand profile, takes a creative brief for draft generation, proposes publish batches over approved assets and erases an asset's records. Every write it makes is a proposal that an admin approves in the platform approval queue. It calls no external system.

For evaluators and integrators. The [usage guide](usage-guide.md) walks through the tasks and the [API reference](api-reference.md) lists every route, collection, setting and error.

## Contents

1. [Quick start](#1-quick-start)
2. [What it does and does not do](#2-what-it-does-and-does-not-do)
3. [Requirements](#3-requirements)
4. [Install and configure](#4-install-and-configure)
5. [Troubleshooting](#5-troubleshooting)
6. [What it stores and where it sends data](#6-what-it-stores-and-where-it-sends-data)
7. [Limits](#7-limits)
8. [Placeholders](#8-placeholders)
9. [Where to go next](#9-where-to-go-next)

## 1. Quick start

Have these in place before you call a route:

- Brand Studio is installed and enabled in the project ([section 4](#4-install-and-configure)).
- You hold an operator token with the PROJECT_EDITOR role. `DELETE /assets/:asset_id/records` needs PROJECT_ADMIN.
- An admin can open Approvals. Every write is a proposal that an admin approves in the platform approval queue.
- The collections the extension proposes into exist in the project: `brand_profiles`, `content_assets` and `publish_batches` ([section 6](#6-what-it-stores-and-where-it-sends-data)).
- You have set `K9O_GATEWAY_URL`, `K9O_PROJECT_SLUG` and `K9O_OPERATOR_TOKEN` ([section 8](#8-placeholders)), and you know the name of the Context index that holds your brand corpus.

The first route to call is [`POST /brand-profile/ratify`](api-reference.md#post-brand-profileratify). It queues the brand profile that every brief is checked against. Its required fields are `voice`, `forbidden_terms`, `rights_policy` (with `watchlist_terms` and `flag_trademark_symbols`), `length_per_channel`, `corpus_index` and `locale_by_market`. The answer is a `queued` proposal; an admin approves it in the platform approval queue, and the approved record in `brand_profiles` is the profile. The [usage guide](usage-guide.md#1-propose-and-approve-the-brand-profile) walks through the steps.

Make the first call:

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Propose the brand profile for the project. An admin approves it in the platform approval queue.
# Needs an operator token with the PROJECT_EDITOR role in K9O_OPERATOR_TOKEN.
set -eu

curl -sS -X POST "<gateway-url>/@<project-slug>/extensions/brand-studio/api/brand-profile/ratify" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -w '\nHTTP %{http_code}\n' \
  -d '{
    "voice": "Plain, warm, short sentences.",
    "forbidden_terms": ["synergy", "world-class"],
    "rights_policy": { "watchlist_terms": ["Acme Corp"], "flag_trademark_symbols": true },
    "length_per_channel": { "social": 280, "email": 1200 },
    "corpus_index": "brand-corpus",
    "locale_by_market": { "en-US": "en-US", "de-DE": "de-DE" }
  }'
```

The [usage guide](usage-guide.md) walks through each task, and [snippets/illustrative/ratify-brand-profile.sh](snippets/illustrative/ratify-brand-profile.sh) is the complete script for this call.

## 2. What it does and does not do

**It does**

- Proposes a brand profile (voice, forbidden terms, rights policy, length per channel, corpus index, locale per market). `POST /brand-profile/ratify` queues one proposal; an admin approves it in the platform approval queue, and the approved record in `brand_profiles` is the profile. A second proposal can mark the old record `superseded`.
- Checks a creative brief on `POST /content/generate`: field limits, the approved brand profile, and a locale for every market in the brief.
- Proposes a publish batch on `POST /content/publish/batch`: it reads up to 25 approved assets, refuses any asset a reviewer has not cleared when it carries rights flags, and queues one `publish_batches` proposal. The answer always says `sent_to_channels: false`.
- Deletes the approved `content_assets` records of one asset on `DELETE /assets/:asset_id/records` (PROJECT_ADMIN).
- Answers every proposing route with `queued`. Nothing reaches `content_assets`, `publish_batches` or `brand_profiles` until an admin approves the proposal.
- Provides a Console page bundle (draft review and rights review) at `/extensions/brand-studio/*`. The page writes nothing; a click posts a decision request to the Console.

**It does not**

- Reach Context. The function has no call for Context's search, so `POST /content/generate` ends at that step with `502 BRAND_STUDIO_CONTEXT_UNAVAILABLE`, after the brief, the profile and the locales pass. It makes no model call and proposes no draft. A generate call therefore produces no asset.
- Take the model from the request body. A `model` field is ignored. The model is the install setting `default_inference_model` (`phi-3-mini` until an admin sets `mistral-7b`).
- Take the brand profile or its approval from the request body. A `brandProfile` or `ratified` field in a brief is ignored; `POST /brand-profile/ratify` refuses `status` and `ratified`.
- Send content to a channel. No outbound access to any channel is declared; a publish batch is a record of what was approved to publish.
- Approve anything. There is no auto-approval: each proposal waits for an admin's approval.
- Store audit events. With `audit_inference_execution_enabled` on it tries to emit one per model call; the platform stores none yet.
- Ingest or index the brand corpus. Indexing is done in Context; Brand Studio only names the index in the profile.
- Hold keys, encrypt the corpus or train a model.
- Schedule work or receive webhooks. It declares no schedule, hook or webhook route.
- Create tables. It declares no schema; its three collections are documents.

## 3. Requirements

| Need | Detail |
|---|---|
| Caller | An operator token. `/content/generate`, `/content/publish/batch` and `/brand-profile/ratify` need the PROJECT_EDITOR role; `DELETE /assets/:asset_id/records` needs PROJECT_ADMIN. |
| Approver | An admin in the project, who approves each proposal in the platform approval queue. In permissive governance one admin can approve alone. |
| Grants | `documents` propose, read and delete on `content_assets` and `publish_batches`; `documents` read and propose (nothing else) on `brand_profiles`; `ai` generate. |
| Model | The install setting `default_inference_model`: `phi-3-mini` (default) or `mistral-7b`. `llm.compatibility` lists both; the `ai generate` grant names those two models. |
| Install settings | Four protected settings, set by an admin and read fresh on each request that needs them; see [Install settings](#install-settings). |
| Context | An index named in the profile's `corpus_index`. |
| To run the snippets | `curl`. |

## 4. Install and configure

Install Brand Studio in the project from the catalogue. It declares four protected install settings (see [Install settings](#install-settings)) and no feature flag.

What the extension reads besides the settings:

- The brand profile: the approved record in `brand_profiles`. Change it with a new `POST /brand-profile/ratify` proposal.
- The model: the install setting `default_inference_model`.

## 5. Troubleshooting

| You see | Cause | Fix |
|---|---|---|
| `412 BRAND_STUDIO_BRAND_PROFILE_NOT_RATIFIED`, `reason: no_approved_record` | `brand_profiles` has no record with `status` `approved`. | Propose a profile and have an admin approve it in the platform approval queue. |
| `412 BRAND_STUDIO_BRAND_PROFILE_NOT_RATIFIED`, `reason: multiple_approved_profiles` | Two records are `approved`, for example while a replacement and its supersede proposal are both pending. | Approve the supersede proposal so one record is `approved`. |
| `422 BRAND_STUDIO_BRAND_PROFILE_INVALID` | The approved record is missing a field or holds a value outside the limits. `context.reason` names it. | Propose a corrected profile with `supersedes` set to the bad record. |
| `412 BRAND_STUDIO_LOCALE_NOT_CONFIGURED` | A market in the brief has no entry in the profile's `locale_by_market`. `context.market` names it. | Add the market in a new profile, or remove it from the brief. |
| `502 BRAND_STUDIO_CONTEXT_UNAVAILABLE` | The function cannot call Context. The answer does not change on retry. | None on the caller's side; nothing was proposed. |
| `404 BRAND_STUDIO_ASSET_NOT_FOUND` | An asset id has no approved record; its proposal may still wait for an admin's approval. | Approve the draft proposal, or correct the id. `context.results` marks each asset. |
| `409 BRAND_STUDIO_RIGHTS_REVIEW_REQUIRED` | An asset has rights flags and `rights_cleared` is not `true`. | A reviewer clears it. The extension never sets `rights_cleared`. |
| `409 BRAND_STUDIO_ERASE_QUEUED` | A project approval policy covers `content_assets`; the deletion is queued and not applied. | Approve the queued deletion in Approvals, then call again. |
| `503 BRAND_STUDIO_SETTINGS_UNAVAILABLE` | An install setting the route needs could not be read, or holds a value outside its declared type or range. | Correct the setting in the install's settings. Nothing was read, generated or proposed. |
| `504 BRAND_STUDIO_BATCH_TIME_BUDGET` | The 25 s budget ended before every asset was read; nothing was proposed. | Send fewer assets. |
| `502 BRAND_STUDIO_WRITE_FAILED` | The gateway did not queue the proposal. | Call again. On a `supersedes` call with `context.proposal_id`, the new profile is already queued; propose only the supersede again. |

Every code, status and reason is in the [API reference](api-reference.md#4-errors).

## 6. What it stores and where it sends data

The extension creates no table. It keeps three document collections in the project.

| Collection | Holds | Written by | Extension's grant |
|---|---|---|---|
| `content_assets` | One record per approved draft: channel, market, locale, `content`, `brand_fit`, `provenance`, `generated_by`, `rights_flags`, `rights_cleared`. | An admin's approval of a draft proposal. | propose, read, delete |
| `publish_batches` | One record per approved batch: `asset_ids`, `channels`, `markets`, `asset_count`, `bulk`, `status`. | An admin's approval of a batch proposal. | propose, read, delete |
| `brand_profiles` | The brand profile record and its `status` (`approved` or `superseded`). | An admin's approval of a profile proposal. | read, propose |

Field lists are in the [API reference](api-reference.md#2-tables). The extension sets no retention; a record stays until it is deleted. `DELETE /assets/:asset_id/records` deletes the `content_assets` records of one asset and leaves publish batch records, which name the asset id only. The extension never updates or deletes a `brand_profiles` record.

Where data goes:

- To the gateway: document reads, proposals and deletes for the three collections.
- To the platform's model endpoint: the generation prompt, which holds the brief, the profile's voice and forbidden terms, and corpus passages. A generate call reaches this step only after a Context search answers, and the function cannot make one.
- To no external host. The extension declares no outbound access.

## 7. Limits

| Limit | Value |
|---|---|
| `brief_id`, `batch_id`, `asset_ids[]`, `asset_id`, `supersedes` | 1 to 128 characters of letters, digits and `. _ : -` |
| `title` | at most 200 characters |
| `key_message`, `constraints` | at most 2000 characters |
| `channels` | at most 5, from `social`, `email`, `web`, `display`, `custom` |
| `markets` | at most 12, each at most 32 characters |
| Channels times markets, per generate call | at most 12 |
| Model calls per variant | 1 to 3 (first attempt plus 2 retries) |
| Assets per publish batch | 1 to 25, no repeats |
| Batch reads | 5 at a time; no new read starts when less than 8 s of the 25 s budget is left |
| Batch with more assets than `bulk_publish_mc_threshold` (10 by default) | recorded with `bulk: true` |
| Profile `voice` | at most 2000 characters |
| Profile `forbidden_terms`, `rights_policy.watchlist_terms` | at most 500 entries, each at most 100 characters |
| Profile `length_per_channel` values | integers from 1 to 100000 |
| Profile `corpus_index` | 1 to 128 characters |
| Profile `locale_by_market` | keys and values at most 32 characters |
| Records removed per erase call | at most 5000 (50 passes of 100) |

The extension sets no rate limit. The gateway applies its own.

### Install settings

All four are protected: changing one needs a fresh step-up. A request body never sets one. They are read on every request that needs them; a setting that cannot be read, or whose value is outside its type or range, refuses the route with `503 BRAND_STUDIO_SETTINGS_UNAVAILABLE` and never falls back to a default. Only a setting nobody has set reads its default.

| Setting | Type | Default | Range | Effect |
|---|---|---|---|---|
| `default_inference_model` | choice | `phi-3-mini` | `phi-3-mini`, `mistral-7b` | The model every draft uses. |
| `off_brand_threshold_percent` | whole number | 60 | 60 to 95 | The lowest brand fit, in percent, a draft may have; a draft below it is retried (twice at most) and then the variant fails. Higher is stricter. |
| `audit_inference_execution_enabled` | on/off | off | | Each model call tries to emit one audit event (model, outcome, tokens used). The platform stores none yet; a refused emit sets `audit: "failed"` on the answer and changes nothing else. |
| `bulk_publish_mc_threshold` | whole number | 10 | 1 to 10 | A batch with more assets than this is recorded with `bulk: true`. Every batch waits for approval whatever this is. |

The first three act on a draft, and a generate call reaches a draft only after a Context search answers, which the function cannot make yet. The bulk limit acts on a publish batch now.

## 8. Placeholders

| Placeholder | Meaning |
|---|---|
| `<gateway-url>` | The base URL of the project's gateway. |
| `<project-slug>` | The project's slug. |
| `<operator-token>` | An operator's token (a JWT). Read from `K9O_OPERATOR_TOKEN` in the snippets. It is the access token from a Console sign-in or from CLI device login. A personal access token is refused. |
| `<asset-id>` | The `asset_id` of an approved record in `content_assets`. |
| `<record-id>` | The id of a record in `brand_profiles`. |

The snippets read these environment variables:

| Variable | Value |
|---|---|
| `K9O_GATEWAY_URL` | `<gateway-url>` |
| `K9O_PROJECT_SLUG` | `<project-slug>` |
| `K9O_OPERATOR_TOKEN` | The operator token. |

## 9. Where to go next

- [Usage guide](usage-guide.md): propose a profile, send a brief, propose a publish batch, replace a profile, erase an asset's records.
- [API reference](api-reference.md): every route, collection, setting and error.
