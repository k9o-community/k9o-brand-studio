# Brand Studio API reference

For operators and integrators. Every route, collection, setting and error the extension exposes.

## Contents

1. [Routes and webhooks](#1-routes-and-webhooks)
   - [`POST /content/generate`](#post-contentgenerate)
   - [`POST /content/publish/batch`](#post-contentpublishbatch)
   - [`POST /brand-profile/ratify`](#post-brand-profileratify)
   - [`DELETE /assets/:asset_id/records`](#delete-assetsasset_idrecords)
2. [Tables](#2-tables)
3. [Settings](#3-settings)
4. [Errors](#4-errors)

Common to every route:

- URL: `<gateway-url>/@<project-slug>/extensions/brand-studio/api<path>`.
- Authentication: `Authorization: Bearer <operator-token>`. The extension declares the `operator-jwt` scheme and a minimum role per route.
- Body: JSON. A body that is not an object is refused with `400 K9O_VALIDATION_ERROR`.
- Errors: `{ "code": string, "message": string, "context"?: object }`. Messages are constant text; values from the request travel in `context`.
- The minimum role of each route is declared in the extension's manifest.
- The function is one sandbox function named `bff`. It registers no hook and no webhook route.

## 1. Routes and webhooks

### `POST /content/generate`

Checks a creative brief against the approved brand profile and, once Context answers a search, proposes one draft per channel and market.

| | |
|---|---|
| Called by | operator |
| Needs | PROJECT_EDITOR, in the project named in the URL |
| Idempotent | no |
| Limits | 12 variants (channels times markets) per call; field limits below |

The function has no call for Context's search. Every call that passes the checks below ends with `502 BRAND_STUDIO_CONTEXT_UNAVAILABLE` and proposes nothing. The output table describes the body of a `200` answer, which is returned only after a search answers.

Checks, in order: the body shape and limits (400); the approved brand profile (412, 502, 422); the brief (400); a locale for every market (412); the install settings `default_inference_model`, `off_brand_threshold_percent` and `audit_inference_execution_enabled` (503 `BRAND_STUDIO_SETTINGS_UNAVAILABLE`); the Context search (502).

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `brief_id` | string | yes | none | 1 to 128 characters of letters, digits and `. _ : -`. |
| `title` | string | yes | none | At most 200 characters. A title of only spaces is refused (`BRAND_STUDIO_INVALID_BRIEF`). |
| `key_message` | string | yes | none | At most 2000 characters. Only spaces is refused. |
| `channels` | array of string | yes | none | At most 5 entries. Each is `social`, `email`, `web`, `display` or `custom`. An empty array is refused. |
| `markets` | array of string | yes | none | At most 12 entries, each at most 32 characters. An empty array is refused. Each needs an entry in the profile's `locale_by_market`. |
| `constraints` | string | no | none | At most 2000 characters. |

Other fields are ignored: `model`, `brandProfile`, `ratified`. The model, the brand-fit floor and the audit switch are install settings (see section 3).

**Output (200)**

| Field | Type | Notes |
|---|---|---|
| `brief_id` | string | Echoes the request. |
| `audit` | string | Present, and `failed`, only when `audit_inference_execution_enabled` is on and an audit event was refused. |
| `variants` | array of object | One per channel and market, in the order channels then markets. |
| `variants[].status` | string | `ok`, `held_for_rights_review` (the draft has rights flags and waits for a reviewer) or `failed`. |
| `variants[].channel` | string | The channel. |
| `variants[].market` | string | The market. |
| `variants[].asset_id` | string | The id the record gets once an admin approves the draft proposal. Absent when `failed`. |
| `variants[].brand_fit` | number | 0 to 1. Absent when `failed`. |
| `variants[].proposal_status` | string | `queued`. Absent when `failed`. |
| `variants[].proposal_id` | string | The proposal to approve in Approvals. Absent when `failed`. |
| `variants[].code` | string | Present only when `failed`: `BRAND_STUDIO_OFF_BRAND_MAX_RETRIES`, `BRAND_STUDIO_FORBIDDEN_TERM_MAX_RETRIES`, `BRAND_STUDIO_MODEL_OUTPUT_INVALID`, `BRAND_STUDIO_INFERENCE_FAILED` or `BRAND_STUDIO_WRITE_FAILED`. |

The answer carries no draft text.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field is missing or outside its limit, or channels times markets exceeds 12. | Fix the field named in `message`. |
| `BRAND_STUDIO_BRAND_PROFILE_NOT_RATIFIED` | 412 | No approved profile record, or more than one. | Propose and approve a profile. |
| `BRAND_STUDIO_BRAND_PROFILE_READ_FAILED` | 502 | The profile record could not be read. | Call again. |
| `BRAND_STUDIO_BRAND_PROFILE_INVALID` | 422 | The approved record has the wrong shape. | Propose a corrected profile. |
| `BRAND_STUDIO_INVALID_BRIEF` | 400 | Blank title or `key_message`, no channel or market, or a channel outside the allowed five. | Fix the brief. |
| `BRAND_STUDIO_LOCALE_NOT_CONFIGURED` | 412 | A market has no locale in the profile. | Add the market to the profile or drop it from the brief. |
| `BRAND_STUDIO_CONTEXT_UNAVAILABLE` | 502 | The Context search step. | None; the answer does not change. |

**Example**: `snippets/illustrative/send-a-brief.sh`, `snippets/illustrative/send-a-brief.sh`

### `POST /content/publish/batch`

Reads up to 25 approved assets and queues one publish batch proposal. Nothing is sent to a channel.

| | |
|---|---|
| Called by | operator |
| Needs | PROJECT_EDITOR, in the project named in the URL |
| Idempotent | no |
| Limits | 25 assets; 5 reads at a time; 25 s total read budget, no new read when less than 8 s is left |

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `batch_id` | string | yes | none | 1 to 128 characters of letters, digits and `. _ : -`. Becomes the id and the `batch_id` of the record. |
| `asset_ids` | array of string | yes | none | 1 to 25 entries, no repeats, each 1 to 128 characters of letters, digits and `. _ : -`. Each needs an approved record in `content_assets`. |

**Output (202)**

| Field | Type | Notes |
|---|---|---|
| `batch_id` | string | Echoes the request. |
| `asset_count` | integer | Number of assets in the batch. |
| `proposal_status` | string | `queued`. |
| `proposal_id` | string | The proposal to approve in Approvals. |
| `sent_to_channels` | boolean | Always `false`. |

An asset whose record has rights flags joins a batch only when `rights_cleared` is `true`. A batch with more assets than the install setting `bulk_publish_mc_threshold` (10 unless an admin lowers it) is recorded with `bulk: true`. If that setting cannot be read, or is outside 1 to 10, the call answers `503 BRAND_STUDIO_SETTINGS_UNAVAILABLE` before any asset is read.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `batch_id` or an asset id is malformed, `asset_ids` is empty, has more than 25 entries or repeats an id. | Fix the field named in `message`. |
| `BRAND_STUDIO_ASSET_NOT_FOUND` | 404 | An id has no approved record. `context.results` is an array of `{ asset_id, status }` with `status` `ok` or `not_found`. | Approve the draft proposal or correct the id. |
| `BRAND_STUDIO_SETTINGS_UNAVAILABLE` | 503 | The install setting `bulk_publish_mc_threshold` could not be read or is out of range. | Correct the setting. |
| `BRAND_STUDIO_BATCH_TIME_BUDGET` | 504 | The read budget ended first. `context.results` also marks `not_started`. Nothing was proposed. | Send fewer assets. |
| `BRAND_STUDIO_RIGHTS_REVIEW_REQUIRED` | 409 | An asset has rights flags and is not cleared. `context.asset_ids` and `context.batch_id` name them. | Have a reviewer clear the asset or remove it. |
| `BRAND_STUDIO_READ_FAILED` | 502 | The approved assets could not be read. | Call again. |
| `BRAND_STUDIO_WRITE_FAILED` | 502 | The proposal was not queued. | Call again. |

**Example**: `snippets/illustrative/propose-publish-batch.sh`, `snippets/illustrative/propose-publish-batch.sh`

### `POST /brand-profile/ratify`

Queues a proposal for a new `approved` record in `brand_profiles`. With `supersedes`, queues a second proposal that changes the named record to `superseded`.

| | |
|---|---|
| Called by | operator |
| Needs | PROJECT_EDITOR, in the project named in the URL |
| Idempotent | no |
| Limits | field limits below |

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `voice` | string | yes | none | At most 2000 characters. |
| `forbidden_terms` | array of string | yes | none | At most 500 entries, each at most 100 characters. |
| `rights_policy` | object | yes | none | Holds `watchlist_terms` and `flag_trademark_symbols`. |
| `rights_policy.watchlist_terms` | array of string | yes | none | At most 500 entries, each at most 100 characters. |
| `rights_policy.flag_trademark_symbols` | boolean | yes | none | When `true`, a draft with a trademark symbol is flagged. |
| `length_per_channel` | object | yes | none | Keys are channels (`social`, `email`, `web`, `display`, `custom`); values are integers from 1 to 100000 (maximum characters). May be empty. |
| `corpus_index` | string | yes | none | 1 to 128 characters. The Context index holding the brand corpus. |
| `locale_by_market` | object | yes | none | Market (at most 32 characters) to locale (string of at most 32 characters). |
| `supersedes` | string | no | none | 1 to 128 characters of letters, digits and `. _ : -`. The id of the record to retire. |

Any other key is refused, including `status`, `ratified` and `id`.

**Output (202)**

| Field | Type | Notes |
|---|---|---|
| `proposal_id` | string | The proposal that creates the approved record. |
| `status` | string | `queued`. |
| `supersede_proposal_id` | string | Present only when `supersedes` was sent. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field is missing or outside its limit, or the body has a key that is not a profile field. Messages for profile fields start with `brandProfile.`. | Fix the field named in `message`. |
| `BRAND_STUDIO_WRITE_FAILED` | 502 | A proposal was not queued. `context.upstream_code` carries the gateway's code when it gave one. When the supersede failed, `context.proposal_id` is the new profile proposal, already queued. | Call again; see the usage guide for the supersede case. |

**Example**: `snippets/illustrative/ratify-brand-profile.sh`, `snippets/illustrative/ratify-brand-profile.sh`, `snippets/illustrative/replace-brand-profile.sh`, `snippets/illustrative/replace-brand-profile.sh`

### `DELETE /assets/:asset_id/records`

Deletes the approved `content_assets` records whose `asset_id` is `asset_id`.

| | |
|---|---|
| Called by | operator |
| Needs | PROJECT_ADMIN, in the project named in the URL |
| Idempotent | yes (a repeat finds no record and answers `deleted: 0`) |
| Limits | 5000 records per call (50 passes of 100) |

A proposal waiting in Approvals is not a record and is not touched. `publish_batches` records are not edited.

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `asset_id` (path) | string | yes | none | 1 to 128 characters of letters, digits and `. _ : -`. |

**Output (200)**

| Field | Type | Notes |
|---|---|---|
| `asset_id` | string | Echoes the path value. |
| `deleted` | integer | Records removed. 0 when none matched. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `asset_id` is malformed. | Correct the id. |
| `BRAND_STUDIO_ERASE_QUEUED` | 409 | A project approval policy queued the deletion and applied none. `context.deletedBeforeQueued` counts records removed earlier in the call. The erasure is not complete. | Approve the queued deletion, then call again. |
| `BRAND_STUDIO_ERASE_FAILED` | 502 | A read or delete failed, or more than 5000 records matched. `context.deleted` counts records removed; `context.upstream_code` or `context.reason` (`more_records_than_one_call_removes`) says why. | Call again. |

**Example**: `snippets/illustrative/erase-asset-records.sh`, `snippets/illustrative/erase-asset-records.sh`

## 2. Tables

The extension declares no schema and creates no table. These are the three document collections it uses. A record in each exists only after an admin approves a proposal. Fields are the document fields the extension writes in a proposal; there is no index declared by the extension and no retention set by it. The extension's reads use a page of 2 rows (`brand_profiles`), 1 row (one asset in a batch check) and 100 rows (erase).

### `content_assets`

Grants: propose, read, delete. Read by the publish check (`asset_id`, `channel`, `market`, `rights_cleared`, `rights_flags`); deleted by the erase route.

| Field | Type | Nullable | Default | Notes |
|---|---|---|---|---|
| `id` | string | no | the asset id | The record id; equals `asset_id`. |
| `asset_id` | string | no | none | The `asset_id` a batch and the erase route use. |
| `brief_id` | string | no | none | The brief the draft came from. |
| `channel` | string | no | none | One of the five channels. |
| `market` | string | no | none | A market from the brief. |
| `locale` | string | no | none | The profile's locale for the market. |
| `status` | string | no | `draft` | Always `draft` in the proposal. |
| `content` | string | no | none | The draft text. |
| `brand_fit` | number | no | none | 0 to 1. |
| `provenance` | object | no | none | `corpus_refs` (array of string, never empty), `model` (string), `prompt_hash` (SHA-256 hex of the prompt), `generated_by` (the operator's subject). |
| `generated_by` | string | no | none | The operator's subject, the same value as `provenance.generated_by`. It is the field that names the person; the manifest declares it as the subject column of the collection's personal data. |
| `rights_flags` | array of object | no | `[]` | Each `{ kind: "watchlist_term" or "trademark_symbol", match: string }`. `match` is the watchlist term or a code point such as `U+2122`. |
| `rights_cleared` | boolean | no | `false` | The extension writes `false` and never sets `true`. A reviewer sets it. |

### `publish_batches`

Grants: propose, read, delete. The extension proposes records and never reads or deletes one.

| Field | Type | Nullable | Default | Notes |
|---|---|---|---|---|
| `id` | string | no | the batch id | Equals `batch_id`. |
| `batch_id` | string | no | none | The request's `batch_id`. |
| `asset_ids` | array of string | no | none | 1 to 25 asset ids. |
| `channels` | array of string | no | none | Distinct channels of the assets. |
| `markets` | array of string | no | none | Distinct markets of the assets. |
| `asset_count` | integer | no | none | Number of assets. |
| `bulk` | boolean | no | none | `true` when `asset_count` is above `bulk_publish_mc_threshold` (10 by default). |
| `status` | string | no | `proposed` | Always `proposed` in the proposal. |

### `brand_profiles`

Grants: read, propose. The extension never writes, updates or deletes a record here. Generation reads the records with `status` `approved` and requires exactly one.

| Field | Type | Nullable | Default | Notes |
|---|---|---|---|---|
| `id` | string | no | assigned by the gateway | The value for `supersedes`. |
| `status` | string | no | `approved` | `approved`, or `superseded` after a supersede proposal is approved. |
| `voice` | string | no | none | At most 2000 characters. |
| `forbidden_terms` | array of string | no | none | At most 500 entries. |
| `rights_policy` | object | no | none | `watchlist_terms` (array of string), `flag_trademark_symbols` (boolean). |
| `length_per_channel` | object | no | none | Channel to maximum characters. |
| `corpus_index` | string | no | none | The Context index name. |
| `locale_by_market` | object | no | none | Market to locale. |

`status` is a field of the record. The extension creates an `approved` record only through a proposal an admin approves. A record written to the collection by any other means is read the same way.

### Personal data

`content_assets` holds the operator's subject in `generated_by` and `provenance.generated_by` (a project member). `publish_batches` and `brand_profiles` hold no data about a person. The manifest declares this in `personal_data`.

## 3. Settings

The extension declares four protected install settings and no feature flag: `default_inference_model` (`phi-3-mini` or `mistral-7b`, default `phi-3-mini`), `off_brand_threshold_percent` (whole number 60 to 95, default 60), `audit_inference_execution_enabled` (on/off, default off) and `bulk_publish_mc_threshold` (whole number 1 to 10, default 10). An admin sets them; a request body never does. A value that cannot be read or is out of range refuses the route with `503 BRAND_STUDIO_SETTINGS_UNAVAILABLE`. The brand profile is a record, changed with `POST /brand-profile/ratify`.

## 4. Errors

A failure also carries `message` (the same text as `error`) and `context` (the other fields of the failure).

Every code the routes return. A retry can succeed for the 502 codes except `BRAND_STUDIO_CONTEXT_UNAVAILABLE`, and for `BRAND_STUDIO_BATCH_TIME_BUDGET` with fewer assets. The others need a change to the request or to the project's records first.

| Code | Status | Reasons (`context.reason`) and meaning |
|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | No `reason`; `message` names the failing field. The messages are listed below the table. |
| `BRAND_STUDIO_INVALID_BRIEF` | 400 | `message` is `title and key_message are required`, `at least one channel and one market are required` or `channel is not in the allowed set` (`context.received`, `context.allowed`). |
| `BRAND_STUDIO_BRAND_PROFILE_NOT_RATIFIED` | 412 | `no_approved_record`: no record has `status` `approved`. `multiple_approved_profiles`: more than one does. |
| `BRAND_STUDIO_LOCALE_NOT_CONFIGURED` | 412 | `context.market` names the market with no locale. |
| `BRAND_STUDIO_CORPUS_NOT_INDEXED` | 412 | Returned when a Context search answers with `index_degraded`, `no_grounding_passages`, or fails with `search_failed`. The function's search call is refused first (`BRAND_STUDIO_CONTEXT_UNAVAILABLE`). |
| `BRAND_STUDIO_BRAND_PROFILE_INVALID` | 422 | `context.reason` is the validation message for the failing field, for example `brandProfile.voice must be a string of at most 2000 characters`. |
| `BRAND_STUDIO_BRAND_PROFILE_READ_FAILED` | 502 | `context.upstream_code`: the gateway's code, when it gave one. |
| `BRAND_STUDIO_CONTEXT_UNAVAILABLE` | 502 | `no_sdk_call_for_extension_to_extension`: the function has no call to reach Context. |
| `BRAND_STUDIO_WRITE_FAILED` | 502 | `upstream_code`: the gateway's code. `proposal_not_pending`: the gateway answered a proposal with anything but pending. `proposal_not_queued`: a proposal result was not `queued`. `context.proposal_id` on a supersede failure names the queued profile proposal. |
| `BRAND_STUDIO_READ_FAILED` | 502 | `context.upstream_code`: the gateway's code. |
| `BRAND_STUDIO_ASSET_NOT_FOUND` | 404 | `context.results`: `{ asset_id, status }` per asset, `ok` or `not_found`. |
| `BRAND_STUDIO_SETTINGS_UNAVAILABLE` | 503 | No `reason`. An install setting the route needs could not be read or is outside its type or range. Nothing was read, generated or proposed. |
| `BRAND_STUDIO_BATCH_TIME_BUDGET` | 504 | `context.results`: per asset `ok`, `not_found` or `not_started`. |
| `BRAND_STUDIO_RIGHTS_REVIEW_REQUIRED` | 409 | `context.batch_id`, `context.asset_ids`: flagged assets with `rights_cleared` not `true`. |
| `BRAND_STUDIO_ERASE_QUEUED` | 409 | `context.deletedBeforeQueued`: records removed before the first queued deletion. |
| `COLLECTION_MISSING` | 409 | The body carries `collection`, the name of the collection that does not exist in the project (`brand_profiles`, `content_assets` or `publish_batches`). An operator creates it in the Console (Data > Collections), then the request is sent again. |
| `BRAND_STUDIO_ERASE_FAILED` | 502 | `context.deleted`; `context.upstream_code` or `more_records_than_one_call_removes`. |

Validation messages (`K9O_VALIDATION_ERROR`), exactly as returned:

- `body must be an object`
- `brief_id must be 1 to 128 characters of letters, digits and . _ : -`
- `title must be a string of at most 200 characters`
- `key_message must be a string of at most 2000 characters`
- `channels must be an array of at most 5 strings`, `channels must hold strings of at most 32 characters`
- `markets must be an array of at most 12 strings`, `markets must hold strings of at most 32 characters`
- `constraints must be a string of at most 2000 characters`
- `channels times markets must be at most 12`
- `batch_id must be 1 to 128 characters of letters, digits and . _ : -`
- `asset_ids must hold 1 to 25 entries`, `asset_ids must be strings of 1 to 128 characters of letters, digits and . _ : -`, `asset_ids must not repeat`
- `asset_id must be 1 to 128 characters of letters, digits and . _ : -`
- `supersedes must be 1 to 128 characters of letters, digits and . _ : -`
- `status is not accepted: a profile is ratified only through a proposal an admin approves in the platform approval queue`, and the same text for `ratified`
- `body names a field that is not part of the brand profile`
- `brandProfile.voice must be a string of at most 2000 characters`
- `brandProfile.forbidden_terms must be an array of at most 500 strings`, `brandProfile.forbidden_terms must hold strings of at most 100 characters`
- `brandProfile.rights_policy must be an object`
- `brandProfile.rights_policy.watchlist_terms must be an array of at most 500 strings`, `brandProfile.rights_policy.watchlist_terms must hold strings of at most 100 characters`
- `brandProfile.rights_policy.flag_trademark_symbols must be a boolean`
- `brandProfile.length_per_channel must be an object`, `brandProfile.length_per_channel names a channel that is not allowed`, `brandProfile.length_per_channel values must be integers from 1 to 100000`
- `brandProfile.corpus_index must be a string of 1 to 128 characters`
- `brandProfile.locale_by_market must be an object`, `brandProfile.locale_by_market must map markets to locales of at most 32 characters`

Codes that appear in `variants[].code` of a `200` generate answer. The route's status stays 200; the status column is the one the code carries as an error. They are returned only after a Context search answers.

| Code | Status | Meaning |
|---|---|---|
| `BRAND_STUDIO_OFF_BRAND_MAX_RETRIES` | 422 | After 2 retries the draft is still below a brand fit of 0.6 or over the channel's length cap. |
| `BRAND_STUDIO_FORBIDDEN_TERM_MAX_RETRIES` | 422 | A forbidden term from the profile persisted after 2 retries. |
| `BRAND_STUDIO_MODEL_OUTPUT_INVALID` | 422 | The model's answer was not the expected JSON. |
| `BRAND_STUDIO_INFERENCE_FAILED` | 502 | The model call failed. |
| `BRAND_STUDIO_WRITE_FAILED` | 502 | The draft proposal was not queued. |
