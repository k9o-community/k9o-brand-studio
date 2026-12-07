# Brand Studio usage guide

For integrators and operators. Each task starts from a project with Brand Studio installed and ends in a result you can check. Placeholders (`<gateway-url>`, `<project-slug>`, `<asset-id>`, `<record-id>`) are listed in the [README](README.md#8-placeholders). The snippets read an operator token from `K9O_OPERATOR_TOKEN`.

Two terms used throughout:

- A **proposal** is a request to write a record. Brand Studio never writes a record itself. It queues a proposal, and an admin approves or declines it in the platform approval queue. Until then the record does not exist.
- The **brand profile** is the approved record in the project's `brand_profiles` collection. Brand Studio reads it on every generate call.

Operators reach this extension only through the extension forwarder, signed in with a Console or CLI session. A personal access token is refused.

## Contents

0. [Create the collections](#0-create-the-collections)
1. [Propose and approve the brand profile](#1-propose-and-approve-the-brand-profile)
2. [Send a brief and read the answer](#2-send-a-brief-and-read-the-answer)
3. [Propose a publish batch](#3-propose-a-publish-batch)
4. [Replace the brand profile](#4-replace-the-brand-profile)
5. [Erase an asset's records](#5-erase-an-assets-records)

## 0. Create the collections

**Goal:** Have every collection Brand Studio reads or proposes into in the project before first use.

An operator creates the collections; Brand Studio does not. Create these three in the Console (Data > Collections) before you call any route:

| Collection | Used by |
|---|---|
| `brand_profiles` | Generate reads the approved profile; ratify proposes a new one. |
| `content_assets` | Generate proposes each draft; publish and erase read it; erase deletes from it. |
| `publish_batches` | Publish proposes the batch record. |

A route that reaches a collection that does not exist answers `409 COLLECTION_MISSING`, and `collection` names it. Create that collection and send the request again.

## 1. Propose and approve the brand profile

**Goal:** Put an approved brand profile into the project so a brief can be checked against it.

**Before you start**

- The collections from task 0 exist.
- An operator token with the PROJECT_EDITOR role, in `K9O_OPERATOR_TOKEN`.
- An admin who can open Approvals. In the default governance mode the install proposes and an admin approves; in permissive governance one admin can approve alone.
- The name of the Context index that holds your brand corpus. It goes in `corpus_index`.

**Steps**

1. Call [`POST /brand-profile/ratify`](api-reference.md#post-brand-profileratify) with `Authorization: Bearer <operator-token>` and a JSON body with these required fields: `voice`, `forbidden_terms`, `rights_policy` (`watchlist_terms` and `flag_trademark_symbols`), `length_per_channel`, `corpus_index` and `locale_by_market`. `locale_by_market` maps each market you will use in a brief to a locale. `length_per_channel` caps characters per channel. Do not send `status` or `ratified`: the route refuses them.

   Expected result: status 202 with a `proposal_id` and `status` `queued`. `proposal_id` differs on every call.

2. Ask an admin to approve the proposal in the platform approval queue.

**Check**

- The proposal is in the Approvals queue until it is decided.
- After approval, `brand_profiles` holds one record with `status` `approved`. A generate call (task 2) no longer answers `412 BRAND_STUDIO_BRAND_PROFILE_NOT_RATIFIED`.

**When it goes wrong**

- `400 K9O_VALIDATION_ERROR`: the message names the field and the limit, for example `brandProfile.length_per_channel names a channel that is not allowed`. Fix the field and send again. The message prefix `brandProfile.` refers to the profile fields in the request body. `status` and `ratified` are refused in the body: the profile becomes approved only through the proposal.
- `502 BRAND_STUDIO_WRITE_FAILED`: the proposal was not queued. Send the request again.
- The proposal stays in Approvals: it needs an admin's approval. Nothing else moves it.

**Next:** [Send a brief and read the answer](#2-send-a-brief-and-read-the-answer).

## 2. Send a brief and read the answer

**Goal:** Send a creative brief for two channels and two markets and read what the function answers.

**Before you start**

- Task 1 is done: one approved record exists in `brand_profiles`.
- Every market in the brief has an entry in the profile's `locale_by_market`.

**Steps**

1. Send the brief. The brief has no `model` and no profile fields: the model is `phi-3-mini`, and the profile is read from `brand_profiles`.

   `snippets/illustrative/send-a-brief.sh`

   Illustrative: shows the shape of the call. Replace the placeholders for your project.

   ```sh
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
   ```

   Expected result: the function checks the brief, reads the approved profile, checks a locale for each market, and then asks Context for corpus passages. The function has no call for Context's search, so the answer is `502 BRAND_STUDIO_CONTEXT_UNAVAILABLE` with `context.reason` `no_sdk_call_for_extension_to_extension`. The fields of the route are in the [API reference](api-reference.md#post-contentgenerate).

**Check**

- Nothing was proposed: Approvals shows no new draft proposal.
- The answer proves the earlier checks passed. A brief or profile problem would have answered 400, 412 or 422 before this step.

**When it goes wrong**

- `412 BRAND_STUDIO_BRAND_PROFILE_NOT_RATIFIED`: `context.reason` is `no_approved_record` (do task 1) or `multiple_approved_profiles` (approve the supersede proposal from task 4).
- `412 BRAND_STUDIO_LOCALE_NOT_CONFIGURED`: `context.market` is a market with no locale. Add it in a new profile (task 4) or drop it from the brief.
- `400 BRAND_STUDIO_INVALID_BRIEF`: the title or `key_message` is blank, `channels` or `markets` is empty, or a channel is not one of `social`, `email`, `web`, `display`, `custom`. `context.allowed` lists the channels.
- `400 K9O_VALIDATION_ERROR` with `channels times markets must be at most 12`: split the brief.

**Next:** [Propose a publish batch](#3-propose-a-publish-batch).

## 3. Propose a publish batch

**Goal:** Queue a publish batch over assets that already have approved records, and read the proposal.

**Before you start**

- An operator token with the PROJECT_EDITOR role.
- The `asset_id` of each approved record in `content_assets`. A record exists only after an admin approved its proposal.
- Any asset with rights flags has `rights_cleared` set to `true` on its record by a reviewer.

**Steps**

1. Send the batch: 1 to 25 asset ids, no repeats, and a `batch_id` of your choice.

   `snippets/illustrative/propose-publish-batch.sh`

   Illustrative: shows the shape of the call. Replace the placeholders for your project.

   ```sh
   #!/bin/sh
   # Propose a publish batch over approved assets. Nothing is sent to a channel.
   # Needs an operator token with the PROJECT_EDITOR role in K9O_OPERATOR_TOKEN.
   set -eu

   curl -sS -X POST "<gateway-url>/@<project-slug>/extensions/brand-studio/api/content/publish/batch" \
     -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
     -H "Content-Type: application/json" \
     -w '\nHTTP %{http_code}\n' \
     -d '{ "batch_id": "spring-launch-1", "asset_ids": ["<asset-id-1>", "<asset-id-2>"] }'
   ```

   Expected result: status 202 with `batch_id`, `asset_count`, `proposal_status` (`queued`), `proposal_id` and `sent_to_channels`. `sent_to_channels` is always `false`. `proposal_id` differs on every call. The fields are in the [API reference](api-reference.md#post-contentpublishbatch).

2. Ask an admin to approve the batch proposal in the platform approval queue.

**Check**

- After approval, `publish_batches` holds a record with your `batch_id`, the `asset_ids`, and `bulk` set to `true` when the batch has more assets than the install setting `bulk_publish_mc_threshold` (10 unless an admin lowers it).
- Nothing was published anywhere. The record states what was approved to publish.

**When it goes wrong**

- `404 BRAND_STUDIO_ASSET_NOT_FOUND`: `context.results` marks each id `ok` or `not_found`. A `not_found` id has no approved record: approve its draft proposal or correct the id. Nothing was proposed.
- `409 BRAND_STUDIO_RIGHTS_REVIEW_REQUIRED`: `context.asset_ids` lists assets with rights flags that no reviewer cleared. Remove them from the batch or have them cleared.
- `504 BRAND_STUDIO_BATCH_TIME_BUDGET`: reading the assets took more than the 25 s budget. Nothing was proposed. Send fewer assets.

**Next:** [Replace the brand profile](#4-replace-the-brand-profile).

## 4. Replace the brand profile

**Goal:** Change the voice, the forbidden terms or any other profile field, and retire the old record.

**Before you start**

- Task 1 is done. You have the id of the current approved record in `brand_profiles` (`<record-id>`).
- An admin for approvals.

**Steps**

1. Send the full new profile with `supersedes` set to the current record's id. The route queues two proposals: a new `approved` record, and a change of the old record to `superseded`.

   `snippets/illustrative/replace-brand-profile.sh`

   Illustrative: shows the shape of the call. Replace the placeholders for your project.

   ```sh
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
   ```

   Expected result: status 202 with `proposal_id`, `status` (`queued`) and `supersede_proposal_id`. The fields are in the [API reference](api-reference.md#post-brand-profileratify).

2. An admin approves both proposals in the platform approval queue.

**Check**

- `brand_profiles` holds one record with `status` `approved` (the new one) and the old record with `status` `superseded`.
- Between the first approval and the second, two records read as `approved` and a generate call answers `412` with `reason: multiple_approved_profiles`.

**When it goes wrong**

- `502 BRAND_STUDIO_WRITE_FAILED` with `context.proposal_id`: the new profile proposal is queued and only the supersede failed. Do not send the profile again. Decline the new proposal in Approvals and repeat, or propose the supersede again.
- `400 K9O_VALIDATION_ERROR` with `supersedes must be 1 to 128 characters of letters, digits and . _ : -`: the id is malformed.

**Next:** [Erase an asset's records](#5-erase-an-assets-records).

## 5. Erase an asset's records

**Goal:** Delete the approved records of one asset.

**Before you start**

- An operator token with the PROJECT_ADMIN role.
- The `asset_id`.

**Steps**

1. Send the delete.

   `snippets/illustrative/erase-asset-records.sh`

   Illustrative: shows the shape of the call. Replace the placeholders for your project.

   ```sh
   #!/bin/sh
   # Delete the approved records of one asset. Needs an operator token with the PROJECT_ADMIN role in K9O_OPERATOR_TOKEN.
   set -eu

   curl -sS -X DELETE "<gateway-url>/@<project-slug>/extensions/brand-studio/api/assets/<asset-id>/records" \
     -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
     -w '\nHTTP %{http_code}\n'
   ```

   Expected result: status 200 with `asset_id`, which echoes the id you sent, and `deleted`, the number of records removed. An id with no approved record answers 200 with `deleted: 0`. The fields are in the [API reference](api-reference.md#delete-assetsasset_idrecords).

**Check**

- `deleted` is the number of records removed. A second call answers `deleted: 0`.
- A draft proposal that is still waiting in Approvals is not a record and is not touched. Publish batch records name the asset id only and are not edited.

**When it goes wrong**

- `409 BRAND_STUDIO_ERASE_QUEUED`: a project approval policy covers `content_assets`, so the gateway queued the deletion and applied none. The erasure is not complete. `context.deletedBeforeQueued` counts records removed before the first queued one. Approve the queued deletion in Approvals, then send the request again; repeating it is safe.
- `502 BRAND_STUDIO_ERASE_FAILED`: send the request again; each call continues where the last stopped. With `reason: more_records_than_one_call_removes` a call has removed 5000 records; send it again for the rest.
