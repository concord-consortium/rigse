# A material setting that turns on the Activity Player's AI tutor chat

**Jira**: https://concord-consortium.atlassian.net/browse/RIGSE-418
**Repo**: https://github.com/concord-consortium/rigse
**Implementation Spec**: [implementation.md](implementation.md)
**Status**: **In Development**

## Overview

A new checkbox in a material's Extra Options makes every Activity Player launch of that material carry `chat=true`, which is what turns on the Activity Player's AI tutor chat. Today the chat appears only if someone edits the launch URL by hand.

## Project Owner Overview

The Activity Player shows its AI tutor chat (AP-156, and ForeverLearning where an activity has an assistant) only when its launch URL has `?chat=true`. The portal never adds it, so on staging the chat only appears after the student edits the address bar. Editing the material's stored URL in the portal is not a way around this, because authoring finds the material by its exact URL when it republishes, and an edited URL breaks that link.

This story gives the people who edit a material (admins and the material's project admins) a checkbox, off by default, that adds `chat=true` to the material's launches: a student running an offering, a teacher or visitor previewing, and a collaborative run. The first materials to use it are the Wildfire Hazbot sequences. The PR merges when approved and goes out with the next portal release, without waiting for the ForeverLearning work; the setting does nothing until someone ticks it.

## Background

The Activity Player decides whether to show the chat from its own URL alone: `resolveChatEnabled` in activity-player `src/utilities/chat-flag.ts` is `queryValueBoolean("chat")`, which is on for a bare `chat` or any value except `false`, and off when the parameter is absent or `false`. It keeps nothing between loads. Which assistant answers (ForeverLearning or OpenAI) is chosen server-side from the activity, never from the URL, so `chat=true` is the whole switch the portal has to provide.

The portal launches an Activity Player material by redirecting to its stored `url` with parameters appended. Every launch site starts from `ExternalActivity#url` (`rails/app/models/external_activity.rb:142`):

- **Offering launch** (a student, a teacher in learner mode, who runs as their preview student, or a teacher running it directly, who has no learner): `Portal::OfferingsController#show`, format `run_resource_html`, the non-LARA branch: `@offering.runnable.url(learner, root_url)`, plus `showFeedback=true` when asked (`rails/app/controllers/portal/offerings_controller.rb:72-81`).
- **Material preview** (the browse page's preview, and the `preview_url` the offering API and search results hand out, both from `run_url_for(material, ...)`): `ExternalActivitiesController#show`, format `run_resource_html` (`rails/app/controllers/external_activities_controller.rb:38-50`). A signed-in visitor's URL is rebuilt with `domain` and `domain_uid`; an anonymous visitor is sent to the bare `url`.
- **Collaborative run:** `API::V1::CreateCollaboration#json_result` (`rails/app/services/api/v1/create_collaboration.rb:66-85`) builds `external_activity_url` from `@offering.runnable.url` with `add_param`, and the client redirects to it.

The LARA-runtime branch of the offering launch (`lara_activity_or_sequence?`, a tool whose `source_type` is `LARA`) replaces the whole query and launches LARA's own runtime, not the Activity Player. Activity Player materials take the non-LARA branch: their tool's `source_type` is not `LARA`. The convention is `ActivityPlayer` (`app:setup:create_default_tools`, `rails/lib/tasks/app.rake:105-125`); the real values live in each portal's `admin_tools` rows.

`ExternalActivity#url` with no learner is not only a launch URL: it is also the material's identity in several places that compare or report it. `Api::V1::Offering#activity_url` (`rails/app/models/api/v1/offering.rb:106`), the offering index's URL filter (`o.runnable.url == params[:url]`, `rails/app/controllers/api/v1/offerings_controller.rb:152`), the class API's `url` and `external_url` (`rails/app/controllers/api/v1/classes_controller.rb:89`, `:163`), `LearnerDetail#activity_url` and the search data's `external_url` (`rails/lib/materials/data_helpers.rb:273`) all read it. A flag added there would change what reports and other apps see as the material's URL, so the setting must change only launch URLs.

Republishing from authoring goes through `API::V1::ExternalActivitiesController#update_by_url`, which finds the material by exact `url` and updates only an explicit list of attributes (`rails/app/controllers/api/v1/external_activities_controller.rb:74-85`). A new attribute outside that list is untouched by a republish. First publishing (`#create`) builds a new record, which takes the column's default.

## Requirements

### The setting

- R1. A material (`ExternalActivity`) has a boolean setting that turns on the Activity Player chat. It is off for every existing material and starts off for every new one: materials first published from authoring (`POST /api/v1/external_activities`), those created by `POST /api/v1/offerings/create_for_external_activity`, and those made in the portal's new-material form unless the creator ticks the box there.
- R2. The material edit form's **Extra Options** has a checkbox for the setting, off by default, beside the other launch-URL options (after "Append a short-lived authentication token"), labeled so an editor knows it turns on the AI tutor chat by adding `chat=true` to Activity Player launches. Its text is the checkbox's associated label, so clicking the text toggles it and a screen reader announces it. Saving the form stores the setting; unchecking it and saving turns it off.
- R3. The checkbox is shown to whoever can edit the material's other Extra Options: on the edit form, admins and the material's project admins (the form's `edit_settings?` gate, `MaterialSharedPolicy`); on the new-material form, whoever may create one. No new permission.

### Launch URLs

- R4. When the setting is on, each of these launch URLs carries `chat=true`:
  - anyone launching an offering of the material (a student, or a teacher in learner mode or running it directly), including when `showFeedback=true` is also added;
  - a preview of the material from `ExternalActivitiesController#show` `run_resource_html`, for a signed-in visitor and for an anonymous one;
  - a collaborative run's `external_activity_url`.
- R5. When the setting is off, each of those launch URLs is byte-for-byte what it is today.
- R6. `chat=true` is added once. When the stored URL already has a `chat` parameter, with any value or none, the launch URL keeps the stored parameter as it is and gets no second one.
- R7. Every parameter the launch already carries (the stored URL's own query, `token`, `domain`, `domain_uid`, `learner`, `c`, `showFeedback`, `collaborators_data_url`, `logging`) is unchanged by the setting.
- R8. A material whose tool is LARA's runtime (`lara_activity_or_sequence?`, a tool with `source_type` `LARA`) never gets the flag, at any launch site, whatever the setting: its offering launch replaces the whole query, and its preview and collaboration go to LARA, not the Activity Player.

### What does not change

- R9. The material's stored `url`, and `ExternalActivity#url` called with no learner, are unchanged by the setting, so every API, report and lookup that reads or compares the material's URL (Background) sees the same value with the setting on or off.
- R10. Republishing from authoring (`POST /api/v1/external_activities/update_by_url`) keeps the setting as it was, on or off.

### Tests

- R11. Specs show the launch URL with the setting on and with it off for each R4 launch: the student offering launch, the preview (signed in and anonymous), and the collaboration. Each "on" spec asserts `chat=true` appears exactly once, and each "off" spec asserts the URL has no `chat` parameter, so a flag that is always added or never added fails.
- R12. A spec shows a stored URL that already has `chat` getting no second `chat` with the setting on.
- R13. A spec shows `ExternalActivity#url` with no learner, and the offering API's `activity_url`, unchanged with the setting on.
- R14. A spec shows `update_by_url` leaving the setting on when the material had it on, and specs show the edit form's update turning it on and turning it off.

## Technical Notes

- **Existing launch-URL options** live as boolean columns on `external_activities` (`append_learner_id_to_url`, `append_survey_monkey_uid`, `append_auth_token`, all nullable without a default) and as checkboxes in `rails/app/views/external_activities/_form.html.haml:97-127`. The new column follows them, but with `default: false, null: false` so R1 holds for existing rows without a backfill.
- **Permitted params:** `ExternalActivitiesController#external_activity_strong_params` (`rails/app/controllers/external_activities_controller.rb:320`) is an explicit list and needs the new attribute. `ExternalActivityPolicy#permitted_attributes` is built from `ExternalActivity.attribute_names`, so it picks the column up by itself; the form already gates one option on it (`is_official`).
- **Query building differs per site:** `#url` appends raw strings (`append_query`), the preview rebuilds the query with `Rack::Utils.parse_query`/`build_query`, and the collaboration uses `URI.decode_www_form`/`encode_www_form`. Adding the flag at the launch sites, after each builds its URL, keeps R9 and leaves each site's existing encoding alone.
- **The `oauth2` tool launch** returns early from `#url` (`external_activity.rb:146-151`); Activity Player materials do not use it. A flag added at the launch site after `#url` would reach it too, which is harmless: such a material only gets the flag if an editor ticks it.
- **The Activity Player's parsing** (`query-string` with `parseBooleans`) treats repeated `chat` parameters as on, so a duplicate would not break the chat; R6 is about a clean URL, not correctness.
- **Copies:** `ExternalActivitiesController#copy` calls `@external_activity.duplicate`, which no longer exists anywhere in the app (its spec only checks a 404). Materials are copied through the tool's `remote_duplicate_url` in authoring, which publishes the copy as a new material, so a copy starts with the setting off (R1).
- **Existing specs to extend:** `spec/controllers/portal/offerings_controller_spec.rb` ("External Activities Offering", including an Activity Player tool example), `spec/services/api/v1/create_collaboration_spec.rb` (asserts on `external_activity_url`), `spec/controllers/api/v1/external_activities_controller_spec.rb` (`#update_by_url`), `spec/models/external_activity_spec.rb`, and `spec/controllers/external_activities_controller_spec.rb`, which has no `run_resource_html` example yet.

## Out of Scope

- Any change in the Activity Player, report-service or LARA. The Activity Player already reads `chat`; the assistant is chosen server-side.
- Choosing the assistant (ForeverLearning or OpenAI) from the portal, or passing any chat option other than `chat=true` (such as `chatDebug`).
- A per-offering or per-class chat setting; the setting is per material.
- Setting the flag from authoring at publish time (`create` or `update_by_url` accepting it).
- LARA-runtime materials (R8), and the `oauth2` launch as a target of this story (the Technical Notes).
- Ticking the setting on any material. The PR merges when approved and ships with the next portal release, with the setting off everywhere (Self-Review, Operator).
- The Teacher Edition link on the search and browse pages. The browser builds it from the material's `external_url` (`MakeTeacherEditionLink`, `react-components/src/library/helpers/make-teacher-edition-links.ts`), which R9 keeps unchanged, and the Jira's launch list (offering launch, preview, collaboration) does not name it.
- Carrying the setting over to a copy: a copy is published from authoring as a new material and starts off.

## Open Questions

### RESOLVED: Judgment call: add the flag in `ExternalActivity#url`, or at the launch sites?
**Context**: The Jira's AI instructions suggest appending `chat=true` "in `#url` for both the learner and no-learner cases". The no-learner `#url` is also the material's identity for the offering API's `activity_url`, the offering index's URL filter, the class API and learner details (Background).
**Options considered**:
- A) In `#url` for both cases, as the AI instructions suggest.
- B) Only at the launch sites (offering launch, preview, collaboration), leaving `#url` and every identity use unchanged.

**Decision**: B. A changes the URL that reports and other apps match on whenever the box is ticked, and makes the offering index's `url` filter miss the material. B gives every launch the Jira names the flag and nothing else. Recorded as R9.

### RESOLVED: Judgment call: a stored URL that already has `chat`
**Context**: The AI instructions say not to add `chat` twice. A stored `chat=false` with the box ticked is the case where "keep" and "override" differ.
**Options considered**:
- A) Keep whatever `chat` the stored URL has; add nothing.
- B) Replace it with `chat=true`.

**Decision**: A. It is what "do not add it twice" says, and a material whose stored URL names `chat` explicitly was set that way by hand. Recorded as R6.

### RESOLVED: Judgment call: who sees the checkbox
**Context**: The Jira's user story names an admin; the form's other Extra Options are shown to anyone who can edit the material (admins and its project admins).
**Options considered**:
- A) Show it like the other Extra Options.
- B) Admins only, as `is_official` is.

**Decision**: A. The Jira asks for no new permission, and project admins already control the material's other launch options, `append_auth_token` among them. Recorded as R3.

### RESOLVED: Low confidence: does the anonymous preview count as a launch?
**Context**: `ExternalActivitiesController#show` sends an anonymous visitor to the bare `url`. The Jira lists "teachers previewing it" without saying whether a signed-out preview counts.
**Options considered**:
- A) Add the flag there too.
- B) Signed-in previews only.

**Decision**: A. The Jira says "every launch of that material", and an anonymous run of the Activity Player chats through OpenAI today when `chat=true` is present, so the preview shows what students would see. Recorded in R4.

## Self-Review

### Accessibility

#### RESOLVED: The new checkbox needs a real label
The Extra Options checkboxes are bare `f.check_box` followed by loose text (`_form.html.haml:99-127`): the text is not a `<label>`, so it is not announced with the box and clicking it does nothing. R2 now asks for the new checkbox's text to be its associated label. The neighbors are left as they are.

---

### Senior Engineer

#### RESOLVED: Who runs an offering launch
R4 and Background said a teacher runs an offering "as their preview student". `setup_portal_student` (`portal/offerings_controller.rb:12-20`) gives a learner only to a visitor with a `portal_student`: a teacher in learner mode (LearnerModePolicy, the preview student user) gets one, and a teacher running the offering directly gets none and launches the bare `#url(nil, root_url)`. Both go through the same non-LARA branch; the wording now names both.

#### RESOLVED: The tool's `source_type` for Activity Player materials is data, not code
Background stated that Activity Player materials use `source_type` `Activity Player`. That is the offering spec's example; the setup task's convention is `ActivityPlayer` (`lib/tasks/app.rake:105-125`), and each portal's `admin_tools` rows hold the real value. The sentence now says what the code decides (anything but `LARA` takes the non-LARA branch) and cites the convention.

#### RESOLVED: R8 covered only the offering launch
Found while reviewing the implementation plan: the preview and the collaboration do not branch on the tool, so a ticked LARA-runtime material would have sent `chat=true` to LARA from those two sites. R8 now keeps the flag off LARA-runtime materials at every launch site.

---

### QA Engineer

#### RESOLVED: Unchecking has to be tested too
R2 says unchecking and saving turns the setting off; R14 only tested saving. A form spec that only checks "on" passes if the hidden `0` field were dropped. R14 now covers both directions.

---

### Operator

#### RESOLVED: Merging puts the column into the next production release
The setting is inert until someone ticks it (R1, R5), but merging RIGSE-418 to master means the next portal production release, for any story, runs its migration and ships the checkbox. The plan for the work said the production release of RIGSE-418 waits for Doug's go for ForeverLearning in production, and did not say whether the PR may merge before then. Options: A) merge when approved; production gets the unticked checkbox with whatever release comes next, and only ticking it on production materials waits; B) hold the PR unmerged (or merged only after Doug's go) so nothing of RIGSE-418 reaches production early.

**Decision** (Doug, 2026-12-14): A. The PR merges when approved and goes out with the next portal release; it does not wait for the ForeverLearning work, and the setting is off until someone ticks it. This replaces an earlier B (hold the PR) from the same day. The Jira's AI instructions record this under Release.

---

### Self-review round 1

#### Senior Engineer

##### RESOLVED: R3 named the wrong policy gate
R3 put the checkbox "under `ExternalActivityPolicy#edit?`". `edit?` (`MaterialSharedPolicy`) lets the admin of any project open the edit form, but `_form.html.haml` shows the block holding Extra Options only when `@external_activity.new_record? || policy(@external_activity).edit_settings?`, and `edit_settings?` is `admin_or_material_admin?`: admins and project admins of the material's own projects. R3 now names that gate, and the new-material form where the block also shows. The set of people is unchanged.

##### RESOLVED: R1 said every new material is off
The new-material form renders Extra Options (the same `new_record?` branch) and `#create` saves through `external_activity_strong_params`, which this story extends with the new attribute, so a creator can tick the box on a new material. R1 now says new materials start off, and that a creator can tick the box on the portal's form.

---

#### Product Manager

##### RESOLVED: The Teacher Edition link was neither in scope nor out of it
The search and browse pages' Teacher Edition link (`stem-finder-result.tsx`, `resource-lightbox.tsx`, `browse-page.tsx`) opens the material in the Activity Player from a URL the browser builds out of the search data's `external_url`, not through any portal launch site. Adding the flag there would change `external_url` (against R9) or the React code, and the Jira's launch list does not include it. Out of Scope now says so; no requirement is added.

---

#### Operator

##### RESOLVED: Release wording drifted from the Jira and named an internal plan
The Project Owner Overview, Out of Scope and the Operator entry described the release differently from the Jira's Release note, and the Operator entry cited "the stream plan". The three places now follow the Jira's Release note (the PR merges when approved and ships with the next portal release, with the setting off until someone ticks it), and the Operator entry refers to the plan for the work.

---

### Self-review round 2

#### Operator

##### RESOLVED: Round 1's release entry still described a hold
Round 1's Operator entry said the Jira's Release note "says the hold lasts until Doug's go for ForeverLearning in production". The Jira's Release note now says the PR merges when approved and does not wait for the ForeverLearning work, which the Project Owner Overview, Out of Scope and the first Operator entry's decision already follow. The round 1 entry now states the Release note's current wording, so no text in the spec describes a hold as the plan.

---

#### Product Manager

No finding. Every requirement traces to the Jira's description or AI instructions, an existing code path, or a recorded decision; the Wildfire Hazbot sequences and AP-156 in the Project Owner Overview come from the Jira's description and its Related line, and the Activity Player's `chat` parsing claims match `src/utilities/chat-flag.ts` and `queryValueBoolean` (`query-string` with `parseBooleans`).
