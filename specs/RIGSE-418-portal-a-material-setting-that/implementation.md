# Implementation Plan: A material setting that turns on the Activity Player's AI tutor chat

**Jira**: https://concord-consortium.atlassian.net/browse/RIGSE-418
**Requirements Spec**: [requirements.md](requirements.md)
**Status**: **In Development**

Base: `master`. Every command runs in the container (`docker compose run --rm app ...`), per the repo's `CLAUDE.md`.

## Implementation Plan

### The `enable_chat` column and `ExternalActivity#with_chat_flag`

**Summary**: Adds the setting (R1) and the one function every launch site calls to add the flag (R4 to R7), with its unit specs. Nothing calls it yet, so launches are unchanged after this commit.

**Files affected**:
- `rails/db/migrate/<timestamp>_add_enable_chat_to_external_activities.rb` (new; timestamped when generated, after the newest existing migration `20261117120000`)
- `rails/db/schema.rb`: the new column and the schema version
- `rails/app/models/external_activity.rb`: `with_chat_flag`
- `rails/spec/models/external_activity_spec.rb`: specs for the default and for `with_chat_flag`

**Estimated diff size**: ~90 lines

The migration:

```ruby
class AddEnableChatToExternalActivities < ActiveRecord::Migration[8.0]
  def change
    # When true, Activity Player launches of this material carry chat=true, which turns on its AI tutor chat.
    add_column :external_activities, :enable_chat, :boolean, default: false, null: false
  end
end
```

`default: false, null: false` gives every existing row `false` without a backfill (R1); MySQL fills the default in the `ALTER TABLE`. `db/schema.rb` gains `t.boolean "enable_chat", default: false, null: false` as the last column of `external_activities` and that migration's version. Generate both by running the migration in the container (`bundle exec rake db:migrate`), not by hand, then `bundle exec rake db:test:prepare`: that migrates only the development database, and `spec_helper_common.rb` runs `ActiveRecord::Migration.check_all_pending!` and exits before any spec while the test database lacks the migration.

In `ExternalActivity`, a public method beside `#url`:

```ruby
  # A launch URL for this material, with chat=true added when enable_chat is set, the material
  # does not run in LARA's runtime, and the URL does not already name chat. The Activity Player
  # shows its AI tutor chat only with that flag.
  def with_chat_flag(launch_url)
    return launch_url unless enable_chat && !lara_activity_or_sequence?
    uri = URI.parse(launch_url)
    return launch_url if Rack::Utils.parse_query(uri.query).key?("chat")
    uri.query = [uri.query.presence, "chat=true"].compact.join("&")
    uri.to_s
  rescue URI::InvalidURIError
    launch_url
  end
```

The existing query string is kept byte for byte and `chat=true` goes last (R7). It does not reuse the private `append_query`, which would turn a URL ending in a bare `?` into `?&chat=true`; `.presence` makes that `?chat=true`. `Rack::Utils.parse_query` treats a bare `chat` and `chat=` as present (R6). A malformed escape such as `%ZZ` makes `URI.parse` raise `URI::InvalidURIError`, so such a URL comes back unchanged, as `#url` already returns the raw stored URL when it cannot parse it.

Checking `lara_activity_or_sequence?` here keeps R8 true at all three sites: the preview and the collaboration do not branch on the tool themselves.

The `external_activity` factory gives every material a `lara_tool` (`rails/factories/external_activity.rb`), so every "on" example in this plan creates its material with `tool: FactoryBot.create(:ap_tool)` (`rails/factories/tool.rb`), or it tests R8 instead of R4.

Specs, in a new `describe "#with_chat_flag"`:
- the column defaults to `false` on a new record (R1);
- off: the launch URL comes back identical (`eql`) for a URL with a query, without one, and with a fragment (R5);
- on: `chat=true` is appended after the existing query, `?chat=true` when there is no query or a bare trailing `?`, and before a fragment (`http://www.concord.org/?chat=true#3`), each asserted as the whole string; a parameter that only contains `chat` in its name (`xchat=1`) does not count as present;
- on, with the URL already holding `chat`, `chat=false` and `chat=` in turn: returned identical, which also means one `chat` (R6, R12);
- on, with an unparsable URL (`http://www.concord.org/?b=%ZZ`): returned identical;
- on, with the factory's `lara_tool`: returned identical (R8).

---

### Add the flag at each launch site

**Summary**: The offering launch, the preview and the collaboration pass their finished launch URL through `with_chat_flag` (R4), leaving `#url`, the LARA-runtime branch and every identity use alone (R8, R9). Specs for each launch on and off (R11, R13).

**Files affected**:
- `rails/app/controllers/portal/offerings_controller.rb`: the non-LARA branch of `run_resource_html`
- `rails/app/controllers/external_activities_controller.rb`: `show`, format `run_resource_html`, both branches
- `rails/app/services/api/v1/create_collaboration.rb`: `json_result`
- `rails/spec/controllers/portal/offerings_controller_spec.rb`
- `rails/spec/controllers/external_activities_controller_spec.rb`
- `rails/spec/services/api/v1/create_collaboration_spec.rb`
- `rails/spec/models/api/v1/offering_spec.rb`: `activity_url` unchanged
- `rails/spec/models/external_activity_spec.rb`: `#url` with no learner unchanged

**Estimated diff size**: ~170 lines

Offering launch, where `redirect_url` is first built:

```ruby
          redirect_url = @offering.runnable.with_chat_flag(@offering.runnable.url(learner, root_url))
```

The `showFeedback` block after it decodes and re-encodes the query as it does today, so both flags survive. The LARA-runtime branch above is not touched (R8).

Preview, both branches:

```ruby
        if !current_visitor.anonymous?
           uri = URI.parse(@external_activity.url)
           query = Rack::Utils.parse_query(uri.query)
           query["domain"] = root_url
           query["domain_uid"] = current_visitor.id
           uri.query = Rack::Utils.build_query(query)
           redirect_to @external_activity.with_chat_flag(uri.to_s), allow_other_host: true
        else
          redirect_to @external_activity.with_chat_flag(@external_activity.url), allow_other_host: true
        end
```

Collaboration, after the token is added and before `result[:external_activity_url]` is set:

```ruby
      external_activity_url = @offering.runnable.with_chat_flag(external_activity_url)
```

Specs (each "on" spec counts `chat` in `URI.decode_www_form(uri.query)` and expects exactly `["chat", "true"]` once; each "off" spec expects no `chat` key, so an always-on or never-on flag fails either way):

- `offerings_controller_spec.rb`, "External Activities Offering": with the existing Activity Player tool example, `enable_chat: true` redirects to `http://example.com?chat=true`; with it off, the existing example's `http://example.com` stands. One more with `show_feedback: "true"` and the setting on: both `showFeedback=true` and `chat=true` present. One more with the setting on and `setup_portal_student` returning `nil`, a teacher running it directly: `http://example.com?chat=true`. The existing first example already runs a `lara_tool` material through the LARA branch; one more like it with `enable_chat: true` expects the same redirect, with no `chat` (R8).
- `external_activities_controller_spec.rb`, `#show` with `format: 'run_resource_html'`, for an `ap_tool` material: signed in (the spec's existing `before` signs in) and, after `logout_user`, anonymous; each with the setting on and off. One more for a `lara_tool` material with the setting on: no `chat` (R8).
- `create_collaboration_spec.rb`, "when offering is an external activity": a context whose runnable is `FactoryBot.create(:external_activity, tool: FactoryBot.create(:ap_tool), enable_chat: true)` and whose `match_array` adds `["chat", "true"]` to the existing four params, and one whose runnable is the same `ap_tool` material with `enable_chat: false`, whose `match_array` is the existing four params. The existing "without append_auth_token" example runs the factory's LARA material, now with `enable_chat: true`, so its exact four-param `match_array` covers R8 at this site.
- R9/R13: with `enable_chat: true`, `ExternalActivity#url` (no learner) equals the stored `url`, and `API::V1::Offering.new(offering, "http://", "test.host", user, nil).activity_url` (the spec file's existing subject shape) equals it too; both specs go in `spec/models/api/v1/offering_spec.rb` and `spec/models/external_activity_spec.rb`.

---

### The checkbox in Extra Options

**Summary**: The edit form shows the setting and saves it (R2, R3), and republishing leaves it alone (R10). Specs for the update both ways and for `update_by_url` (R14).

**Files affected**:
- `rails/app/views/external_activities/_form.html.haml`: the checkbox, after `append_auth_token`
- `rails/app/controllers/external_activities_controller.rb`: `:enable_chat` in `external_activity_strong_params`
- `rails/app/assets/stylesheets/web/app.scss`: a `.config label` rule
- `rails/spec/controllers/external_activities_controller_spec.rb`: `#update` on and off
- `rails/spec/controllers/api/v1/external_activities_controller_spec.rb`: `#update_by_url` keeps it
- `rails/spec/views/external_activities/edit.html.haml_spec.rb`: the checkbox and its label render

**Estimated diff size**: ~60 lines

Before committing, open the edit form in a local dev portal and check the new row lines up with its neighbors (the Open Questions' label decision).

In the form, after the `append_auth_token` block:

```haml
      .config
        = f.check_box :enable_chat
        = f.label :enable_chat, "Turn on the Activity Player's AI tutor chat (adds chat=true to its launch URLs)"
```

`f.label` renders `<label for="external_activity_enable_chat">`, tying the text to the box (R2). The global `label` rule in `app.scss` makes every label uppercase, bold and block; `.config` is used only by this form, so a `.config label` rule keeps the label in line with its neighbors' loose text:

```scss
.config label {
  display: inline;
  text-transform: none;
  font-weight: normal; }
```

`ExternalActivityPolicy#permitted_attributes` already includes every column, so the policy needs no change (R3).

Specs:
- `#update` with `external_activity: { enable_chat: "1" }` turns it on; with `"0"` on a material that had it on turns it off.
- `#update_by_url` as an admin on a material with `enable_chat: true`, posting `url`, `name` and `enable_chat: "false"`: `enable_chat` is still `true` after `reload` and `name` changed (R10). Without `enable_chat` in the request the spec would pass even if `update_by_url` permitted the attribute.
- `spec/views/external_activities/edit.html.haml_spec.rb`, beside its `is_official` examples: the hidden `external_activity[enable_chat]` input with value `0` that makes unchecking submit `0` (admin example), `assert_select "input[type=checkbox][id=?]", "external_activity_enable_chat"` and `assert_select "label[for=?]", "external_activity_enable_chat"`, for the admin and for a project admin of the material, and no checkbox for an author without `edit_settings?` (R3).

---

## Verification

- `docker compose run --rm app bundle exec rspec spec/models/external_activity_spec.rb spec/controllers/portal/offerings_controller_spec.rb spec/controllers/external_activities_controller_spec.rb spec/services/api/v1/create_collaboration_spec.rb spec/controllers/api/v1/external_activities_controller_spec.rb spec/models/api/v1/offering_spec.rb spec/views/external_activities/edit.html.haml_spec.rb` after each step.
- On staging, once deployed there: tick the box on a staging copy of a Wildfire sequence, launch it as a test student and preview it, and see `chat=true` in the Activity Player URL and the chat launcher; untick it and see the URL without it. The PR merges when approved and ships with the next portal release, with the setting off until someone ticks it.

## Open Questions

### RESOLVED: Judgment call: one model method, called at the launch sites
**Context**: The flag has to reach three launch sites that each build their URL differently (raw append, `Rack::Utils`, `URI.encode_www_form`).
**Options considered**:
- A) `ExternalActivity#with_chat_flag(launch_url)`, called once per site on the finished URL.
- B) Each site adds the parameter in its own style.
- C) Inside `#url`, as the Jira's AI instructions suggest.

**Decision**: A. One place decides "on, and not already present" (R6), and the three sites stay one line each. C is ruled out by R9; B repeats the presence check three times in three encodings.

### RESOLVED: Judgment call: the column name
**Context**: The existing launch-URL options are `append_*`; the material also has `enable_sharing`.
**Options considered**:
- A) `enable_chat`
- B) `append_chat_param`

**Decision**: A. The setting is about what the material offers students (the chat), not the URL mechanics, and the label says how it works. It also reads well in specs (`enable_chat: true`).

### RESOLVED: Judgment call: a real `<label>` beside unlabeled neighbors
**Context**: R2 asks for an associated label, while the other Extra Options use loose text. `admin.scss` styles `label` in a few admin containers (bold, padding), and none of them was confirmed to wrap this form without running the app.
**Options considered**:
- A) `f.label`, and look at the form in a local dev portal before committing the step; if a container style makes it bold, add a class that keeps it in line with its neighbors.
- B) Loose text like the neighbors, and an `aria-label` on the checkbox.

**Decision**: A. A visible label that toggles the box helps every editor, not only screen-reader users; the visual check is part of the step.

## Self-Review

### Senior Engineer

#### RESOLVED: A LARA material's preview and collaboration would have taken the flag
Only the offering launch branches on `lara_activity_or_sequence?`; the preview (`ExternalActivitiesController#show`) and `CreateCollaboration#json_result` do not. As first planned, ticking the box on a LARA-runtime material would have added `chat=true` to its LARA preview and collaboration URLs. `with_chat_flag` now returns the URL unchanged for such a material, and requirements R8 says so for every launch site.

#### RESOLVED: `append_query` mishandles an empty query
A throwaway spec showed `append_query` joins `[uri.query, str]` with `&`, so a stored URL ending in `?` would launch as `?&chat=true`. `with_chat_flag` builds the query with `.presence` instead, and the model spec covers the bare `?`.

---

### Test writer

#### RESOLVED: The factory's default tool is LARA
`rails/factories/external_activity.rb` sets `tool` to `lara_tool`, so a spec that creates a material with `enable_chat: true` and nothing else tests R8, not R4. The plan now says every "on" example uses `:ap_tool`, and names the R8 examples that keep the LARA tool on purpose.

#### RESOLVED: Checkbox rendering belongs in the existing view spec
The plan had an `#edit` controller spec with `render_views`; `spec/views/external_activities/edit.html.haml_spec.rb` already renders the form with an admin and with a project admin of the material, and asserts on `is_official`. The new assertions go there.

---

### Commit reviewer

No finding. The column and `with_chat_flag` stand alone with their specs; the launch-site step needs only the first; the form step needs only the column. Each step's specs pass on its own commit.

---

### Operator

#### RESOLVED: The migration's filename
The plan named a fixed timestamp. It now says to generate the migration on the day, after `20261117120000`, so its version and `db/schema.rb`'s match whatever lands first.

---

### Self-review round 1

#### QA Engineer

##### RESOLVED: The collaboration's "off" example could not catch a flag that ignores the setting
The plan used the existing "without append_auth_token" example as the collaboration's off case. That example's runnable is `FactoryBot.create(:external_activity)`, whose tool is the factory's `lara_tool` (a throwaway spec confirmed `portal_offering`'s runnable is a LARA-tool material too), and `with_chat_flag` returns early for LARA-runtime materials. A `with_chat_flag` that skipped the `enable_chat` check would still pass it. The plan now adds an off example with an `ap_tool` material and `enable_chat: false`, and records the existing example as R8 coverage.

##### RESOLVED: The `update_by_url` spec could not fail
Posting only `url` and `name` leaves `enable_chat` alone whether or not `update_by_url` permits it, so the spec passes if someone adds the attribute to the permitted list. A throwaway spec showed `update_by_url` answers 200 and silently drops a posted attribute outside its list (`logging`), so the request can carry `enable_chat: "false"` and assert the stored `true` survives.

---

#### Commit reviewer

##### RESOLVED: The verification command missed two spec files the plan changes
The plan edits `spec/models/api/v1/offering_spec.rb` (R13) and `spec/views/external_activities/edit.html.haml_spec.rb` (R3), but the Verification command did not run them. Both are added.

---

#### Senior Engineer

No new finding. Throwaway specs ran the plan's `with_chat_flag` body on a material with a stubbed `enable_chat` and confirmed each string the model specs assert (no query, existing query, bare trailing `?`, fragment, `xchat=1`, stored `chat`, `chat=` and `chat=false`, `%ZZ`), that a real `#url` with a learner, token and domain gets `&chat=true` appended unchanged, that LARA-tool and off materials come back identical, that the `showFeedback` re-encode yields `?chat=true&showFeedback=true`, and that the anonymous and signed-in previews redirect through `run_resource_html` as the plan's preview specs expect.

---

### Self-review round 2

#### Operator

##### RESOLVED: The spec run fails until the test database has the column
The step said to run `bundle exec rake db:migrate` in the container. The container's `RAILS_ENV` is unset, so that migrates `portal_development` only (`config/database.yml`), and `spec/spec_helper_common.rb` calls `ActiveRecord::Migration.check_all_pending!` and `exit 1` when the test database is behind, so the Verification command would stop before running a spec. The step now adds `bundle exec rake db:test:prepare`.

---

#### Senior Engineer

##### RESOLVED: A sentence in the plan recorded how the work was done
The `with_chat_flag` notes ended with "All of this was checked against a real launch URL from `#url` with a token, before the spec was written", which tells the next engineer nothing about the code. Removed; the round 1 Senior Engineer entry already records what the throwaway specs showed.

No other finding. A throwaway spec with the plan's `with_chat_flag` (on a virtual `enable_chat` attribute) wrapped around `CreateCollaboration#json_result` confirmed that `FactoryBot.create(:external_activity, tool: FactoryBot.create(:ap_tool))` overrides the factory's `lara_tool`, that the planned "on" and "off" collaboration contexts produce exactly the existing four params plus `["chat", "true"]` and exactly the four, and that a LARA material with the setting on keeps the four. A throwaway view spec confirmed the existing project-admin setup in `edit.html.haml_spec.rb` renders the Extra Options block (its `append_auth_token` box), so the planned project-admin assertion can pass, and that `f.check_box`/`f.label :enable_chat` render `input#external_activity_enable_chat` and `label[for=external_activity_enable_chat]`.
