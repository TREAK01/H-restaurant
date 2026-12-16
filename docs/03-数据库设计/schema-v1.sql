-- 合家里 schema v1。仅用于初始化空数据库；已有数据库按迁移协议处理。
PRAGMA foreign_keys = ON;
PRAGMA recursive_triggers = ON;
BEGIN;

CREATE TABLE "account" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "status" TEXT NOT NULL DEFAULT 'active',
  "disabled_at" INTEGER,
  CHECK ("status" IN ('active','disabled'))
) STRICT;

CREATE TABLE "code" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "account_id" TEXT REFERENCES "account"("id") ON DELETE RESTRICT,
  "purpose" TEXT NOT NULL,
  "digest" TEXT NOT NULL,
  "expires_at" INTEGER NOT NULL,
  "used_at" INTEGER,
  "revoked_at" INTEGER,
  CHECK ("purpose" IN ('register','replace')),
  CHECK (purpose<>'replace' OR account_id IS NOT NULL),
  CHECK (used_at IS NULL OR revoked_at IS NULL)
) STRICT;

CREATE TABLE "binding" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "account_id" TEXT NOT NULL REFERENCES "account"("id") ON DELETE RESTRICT,
  "code_id" TEXT NOT NULL UNIQUE REFERENCES "code"("id") ON DELETE RESTRICT,
  "device_label" TEXT NOT NULL,
  "activated_at" INTEGER NOT NULL,
  "revoked_at" INTEGER
) STRICT;

CREATE TABLE "session" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "binding_id" TEXT NOT NULL REFERENCES "binding"("id") ON DELETE RESTRICT,
  "token_digest" TEXT NOT NULL,
  "expires_at" INTEGER NOT NULL,
  "revoked_at" INTEGER
) STRICT;

CREATE TABLE "member" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "account_id" TEXT NOT NULL UNIQUE REFERENCES "account"("id") ON DELETE RESTRICT,
  "file_id" TEXT REFERENCES "file"("id") ON DELETE RESTRICT,
  "nickname" TEXT NOT NULL,
  CHECK (length(trim("nickname"))>0)
) STRICT;

CREATE TABLE "role" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "member_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "role_key" TEXT NOT NULL,
  CHECK ("role_key" IN ('chef','buyer'))
) STRICT;

CREATE TABLE "duty" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "member_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "local_date" TEXT NOT NULL,
  "role_key" TEXT NOT NULL,
  "temporary" INTEGER NOT NULL DEFAULT 0,
  "busy" INTEGER NOT NULL DEFAULT 0,
  CHECK ("role_key" IN ('chef','buyer')),
  CHECK ("temporary" IN (0,1)),
  CHECK ("busy" IN (0,1))
) STRICT;

CREATE TABLE "diet" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "member_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "keyword" TEXT NOT NULL,
  CHECK (length(trim("keyword"))>0)
) STRICT;

CREATE TABLE "category" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "label" TEXT NOT NULL,
  "sort_order" INTEGER NOT NULL DEFAULT 0,
  "retired_at" INTEGER,
  CHECK (length(trim("label"))>0)
) STRICT;

CREATE TABLE "unit" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "symbol" TEXT NOT NULL,
  "dimension" TEXT NOT NULL,
  "scale" INTEGER NOT NULL,
  "retired_at" INTEGER,
  CHECK (length(trim("symbol"))>0),
  CHECK ("dimension" IN ('mass','volume','custom')),
  CHECK ((symbol IN ('kg','l') AND scale=1000) OR (symbol NOT IN ('kg','l') AND scale=1)),
  CHECK ((symbol IN ('kg','g') AND dimension='mass') OR (symbol IN ('l','ml') AND dimension='volume') OR (symbol NOT IN ('g','kg','l','ml') AND dimension='custom'))
) STRICT;

CREATE TABLE "recipe" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "member_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "retired_at" INTEGER
) STRICT;

CREATE TABLE "revision" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "recipe_id" TEXT NOT NULL REFERENCES "recipe"("id") ON DELETE RESTRICT,
  "category_id" TEXT NOT NULL REFERENCES "category"("id") ON DELETE RESTRICT,
  "member_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "file_id" TEXT REFERENCES "file"("id") ON DELETE RESTRICT,
  "revision_no" INTEGER NOT NULL,
  "name" TEXT NOT NULL,
  "category_label" TEXT NOT NULL,
  "portion_mode" TEXT NOT NULL,
  "instructions" TEXT,
  "notes" TEXT,
  CHECK ("revision_no">0),
  CHECK (length(trim("name"))>0),
  CHECK ("portion_mode" IN ('shared','individual'))
) STRICT;

CREATE TABLE "part" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "revision_id" TEXT NOT NULL REFERENCES "revision"("id") ON DELETE RESTRICT,
  "unit_id" TEXT REFERENCES "unit"("id") ON DELETE RESTRICT,
  "position" INTEGER NOT NULL,
  "ingredient_text" TEXT NOT NULL,
  "purpose" TEXT NOT NULL,
  "amount_scaled" INTEGER,
  "unit_label" TEXT,
  CHECK ("position">=0),
  CHECK (length(trim("ingredient_text"))>0),
  CHECK (ingredient_text=trim(ingredient_text, char(9,10,11,12,13,32,160,12288))),
  CHECK ("purpose" IN ('ingredient','seasoning')),
  CHECK ("amount_scaled">=0),
  CHECK (amount_scaled IS NULL OR (amount_scaled>0 AND unit_id IS NOT NULL)),
  CHECK ((unit_id IS NULL)=(unit_label IS NULL))
) STRICT;

CREATE TABLE "favorite" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "member_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "recipe_id" TEXT NOT NULL REFERENCES "recipe"("id") ON DELETE RESTRICT
) STRICT;

CREATE TABLE "schedule" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "timezone" TEXT NOT NULL DEFAULT 'Asia/Shanghai',
  "lunch_to_dinner_min" INTEGER NOT NULL DEFAULT 720,
  "dinner_to_breakfast_min" INTEGER NOT NULL DEFAULT 1080,
  "auto_end" INTEGER NOT NULL DEFAULT 1,
  "end_on_next" INTEGER NOT NULL DEFAULT 1,
  CHECK ("lunch_to_dinner_min" BETWEEN 0 AND 1439),
  CHECK ("dinner_to_breakfast_min" BETWEEN 0 AND 1439),
  CHECK ("auto_end" IN (0,1)),
  CHECK ("end_on_next" IN (0,1)),
  CHECK (id='family'),
  CHECK (lunch_to_dinner_min<dinner_to_breakfast_min)
) STRICT;

CREATE TABLE "slot" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "schedule_id" TEXT NOT NULL REFERENCES "schedule"("id") ON DELETE RESTRICT,
  "label" TEXT NOT NULL,
  "kind" TEXT NOT NULL,
  "window_start_min" INTEGER,
  "window_end_min" INTEGER,
  "duration_min" INTEGER,
  "retired_at" INTEGER,
  CHECK (length(trim("label"))>0),
  CHECK ("kind" IN ('breakfast','lunch','dinner','custom')),
  CHECK ("window_start_min" BETWEEN 0 AND 1439),
  CHECK ("window_end_min" BETWEEN 0 AND 1439),
  CHECK ("duration_min">0),
  CHECK ((window_start_min IS NULL AND window_end_min IS NULL) OR (window_start_min IS NOT NULL AND window_end_min IS NOT NULL AND window_start_min<window_end_min))
) STRICT;

CREATE TABLE "meal" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "slot_id" TEXT NOT NULL REFERENCES "slot"("id") ON DELETE RESTRICT,
  "member_id" TEXT REFERENCES "member"("id") ON DELETE RESTRICT,
  "local_date" TEXT NOT NULL,
  "slot_label" TEXT NOT NULL,
  "booking_mode" TEXT NOT NULL DEFAULT 'daily',
  "activity_name" TEXT,
  "cutoff_at" INTEGER,
  "state" TEXT NOT NULL DEFAULT 'open',
  "closed_at" INTEGER,
  "close_reason" TEXT,
  CHECK ("booking_mode" IN ('daily','special')),
  CHECK ("state" IN ('open','confirmed','serving','ended','expired')),
  CHECK ((booking_mode='daily' AND activity_name IS NULL) OR (booking_mode='special' AND activity_name IS NOT NULL AND length(trim(activity_name))>0 AND cutoff_at IS NULL AND state<>'expired')),
  CHECK ((state IN ('expired','ended'))=(closed_at IS NOT NULL)),
  CHECK ((closed_at IS NULL)=(close_reason IS NULL))
) STRICT;

CREATE TABLE "attendance" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "meal_id" TEXT NOT NULL REFERENCES "meal"("id") ON DELETE RESTRICT,
  "member_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "planned" TEXT NOT NULL DEFAULT 'home',
  "actual" TEXT,
  CHECK ("planned" IN ('home','away','pending')),
  CHECK ("actual" IN ('home','away','pending'))
) STRICT;

CREATE TABLE "recommend" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "meal_id" TEXT NOT NULL REFERENCES "meal"("id") ON DELETE RESTRICT,
  "recipe_id" TEXT NOT NULL REFERENCES "recipe"("id") ON DELETE RESTRICT,
  "member_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "withdrawn_at" INTEGER
) STRICT;

CREATE TABLE "vote" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "meal_id" TEXT NOT NULL REFERENCES "meal"("id") ON DELETE RESTRICT,
  "member_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "recipe_id" TEXT NOT NULL REFERENCES "recipe"("id") ON DELETE RESTRICT,
  "revision_id" TEXT NOT NULL REFERENCES "revision"("id") ON DELETE RESTRICT,
  "half_units" INTEGER,
  "note" TEXT,
  "decision" TEXT NOT NULL DEFAULT 'pending',
  "withdrawn_at" INTEGER,
  CHECK ("half_units">0),
  CHECK ("decision" IN ('pending','accepted','skipped'))
) STRICT;

CREATE TABLE "idea" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "meal_id" TEXT NOT NULL UNIQUE REFERENCES "meal"("id") ON DELETE RESTRICT,
  "author_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "editor_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "body" TEXT NOT NULL,
  CHECK (length(trim(body)) BETWEEN 1 AND 160)
) STRICT;

CREATE TABLE "menu" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "meal_id" TEXT NOT NULL REFERENCES "meal"("id") ON DELETE RESTRICT,
  "member_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "version_no" INTEGER NOT NULL,
  "confirmed_at" INTEGER NOT NULL,
  "chef_name" TEXT NOT NULL,
  "idea_text" TEXT,
  "deactivated_at" INTEGER,
  CHECK ("version_no">0)
) STRICT;

CREATE TABLE "dish" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "menu_id" TEXT NOT NULL REFERENCES "menu"("id") ON DELETE RESTRICT,
  "revision_id" TEXT NOT NULL REFERENCES "revision"("id") ON DELETE RESTRICT,
  "position" INTEGER NOT NULL,
  CHECK ("position">=0)
) STRICT;

CREATE TABLE "service" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "meal_id" TEXT NOT NULL REFERENCES "meal"("id") ON DELETE RESTRICT,
  "menu_id" TEXT NOT NULL REFERENCES "menu"("id") ON DELETE RESTRICT,
  "member_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "started_at" INTEGER NOT NULL,
  "planned_count" INTEGER NOT NULL,
  "ended_at" INTEGER,
  "cancelled_at" INTEGER,
  CHECK ("planned_count">=0),
  CHECK (ended_at IS NULL OR cancelled_at IS NULL)
) STRICT;

CREATE TABLE "plan" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "service_id" TEXT NOT NULL REFERENCES "service"("id") ON DELETE RESTRICT,
  "dish_id" TEXT NOT NULL REFERENCES "dish"("id") ON DELETE RESTRICT,
  "batch_no" INTEGER NOT NULL,
  "planned_count" INTEGER NOT NULL,
  "total_half_units" INTEGER,
  CHECK ("batch_no">=0),
  CHECK ("planned_count">=0),
  CHECK ("total_half_units">0)
) STRICT;

CREATE TABLE "portion" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "plan_id" TEXT NOT NULL REFERENCES "plan"("id") ON DELETE RESTRICT,
  "member_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "display_name" TEXT NOT NULL,
  "half_units" INTEGER,
  "note" TEXT,
  CHECK ("half_units">0)
) STRICT;

CREATE TABLE "transition" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "meal_id" TEXT NOT NULL REFERENCES "meal"("id") ON DELETE RESTRICT,
  "member_id" TEXT REFERENCES "member"("id") ON DELETE RESTRICT,
  "service_id" TEXT REFERENCES "service"("id") ON DELETE RESTRICT,
  "from_state" TEXT NOT NULL,
  "to_state" TEXT NOT NULL,
  "reason" TEXT NOT NULL,
  "occurred_at" INTEGER NOT NULL,
  "actor_name" TEXT,
  CHECK ("from_state" IN ('open','confirmed','serving','ended','expired')),
  CHECK ("to_state" IN ('open','confirmed','serving','ended','expired'))
) STRICT;

CREATE TABLE "item" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "meal_id" TEXT REFERENCES "meal"("id") ON DELETE RESTRICT,
  "unit_id" TEXT REFERENCES "unit"("id") ON DELETE RESTRICT,
  "kind" TEXT NOT NULL,
  "ingredient_text" TEXT,
  "unit_group" TEXT,
  "stage" TEXT,
  "status" TEXT NOT NULL DEFAULT 'needed',
  "review_needed" INTEGER NOT NULL DEFAULT 0,
  "archived_at" INTEGER,
  CHECK ("kind" IN ('auto','custom')),
  CHECK (length(trim("ingredient_text"))>0),
  CHECK (ingredient_text=trim(ingredient_text, char(9,10,11,12,13,32,160,12288))),
  CHECK ("stage" IN ('pending','confirmed')),
  CHECK ("status" IN ('needed','bought','missing','available')),
  CHECK ("review_needed" IN (0,1)),
  CHECK ((kind='auto' AND meal_id IS NOT NULL AND ingredient_text IS NOT NULL AND unit_group IS NOT NULL AND stage IS NOT NULL) OR (kind='custom' AND meal_id IS NULL AND ingredient_text IS NULL AND unit_group IS NULL AND stage IS NULL))
) STRICT;

CREATE TABLE "custom" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "item_id" TEXT NOT NULL UNIQUE REFERENCES "item"("id") ON DELETE RESTRICT,
  "member_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "unit_id" TEXT NOT NULL REFERENCES "unit"("id") ON DELETE RESTRICT,
  "name" TEXT NOT NULL,
  "amount_scaled" INTEGER NOT NULL,
  "note" TEXT,
  "due_date" TEXT,
  "archive_reason" TEXT,
  CHECK (length(trim("name"))>0),
  CHECK ("amount_scaled">=0),
  CHECK (amount_scaled>0)
) STRICT;

CREATE TABLE "demand" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "item_id" TEXT NOT NULL REFERENCES "item"("id") ON DELETE RESTRICT,
  "version_no" INTEGER NOT NULL,
  "amount_scaled" INTEGER,
  "unit_label" TEXT,
  "has_unknown" INTEGER NOT NULL DEFAULT 0,
  "change_reason" TEXT NOT NULL,
  CHECK ("version_no">0),
  CHECK ("amount_scaled">=0),
  CHECK ("has_unknown" IN (0,1)),
  CHECK (has_unknown=1 OR amount_scaled IS NOT NULL)
) STRICT;

CREATE TABLE "source" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "demand_id" TEXT NOT NULL REFERENCES "demand"("id") ON DELETE RESTRICT,
  "part_id" TEXT NOT NULL REFERENCES "part"("id") ON DELETE RESTRICT,
  "dish_id" TEXT REFERENCES "dish"("id") ON DELETE RESTRICT,
  "vote_id" TEXT REFERENCES "vote"("id") ON DELETE RESTRICT,
  "plan_id" TEXT REFERENCES "plan"("id") ON DELETE RESTRICT,
  "multiplier_half" INTEGER NOT NULL,
  "amount_scaled" INTEGER,
  CHECK ("multiplier_half">0),
  CHECK ("amount_scaled">=0),
  CHECK ((dish_id IS NULL)<>(vote_id IS NULL)),
  CHECK (plan_id IS NULL OR dish_id IS NOT NULL)
) STRICT;

CREATE TABLE "batch" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "member_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "operation_key" TEXT NOT NULL
) STRICT;

CREATE TABLE "purchase" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "item_id" TEXT NOT NULL REFERENCES "item"("id") ON DELETE RESTRICT,
  "member_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "demand_id" TEXT REFERENCES "demand"("id") ON DELETE RESTRICT,
  "batch_id" TEXT REFERENCES "batch"("id") ON DELETE RESTRICT,
  "corrects_id" TEXT REFERENCES "purchase"("id") ON DELETE RESTRICT,
  "action" TEXT NOT NULL,
  "previous_status" TEXT NOT NULL,
  "next_status" TEXT NOT NULL,
  "actor_name" TEXT NOT NULL,
  "detail" TEXT,
  CHECK ("action" IN ('buy','supplement','missing','available','undo','correct','review')),
  CHECK ("previous_status" IN ('needed','bought','missing','available')),
  CHECK ("next_status" IN ('needed','bought','missing','available')),
  CHECK (corrects_id IS NULL OR corrects_id<>id),
  CHECK (action NOT IN ('correct','undo') OR corrects_id IS NOT NULL)
) STRICT;

CREATE TABLE "photo" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "meal_id" TEXT REFERENCES "meal"("id") ON DELETE RESTRICT,
  "item_id" TEXT REFERENCES "item"("id") ON DELETE RESTRICT,
  "file_id" TEXT NOT NULL REFERENCES "file"("id") ON DELETE RESTRICT,
  "expires_at" INTEGER NOT NULL,
  "expired_at" INTEGER,
  CHECK (meal_id IS NOT NULL OR item_id IS NOT NULL),
  CHECK (expires_at>created_at AND (expired_at IS NULL OR expired_at>=expires_at))
) STRICT;

CREATE TABLE "task" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "member_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "title" TEXT NOT NULL,
  "state" TEXT NOT NULL DEFAULT 'open',
  "author_name" TEXT NOT NULL,
  CHECK (length(trim("title"))>0),
  CHECK ("state" IN ('open','done'))
) STRICT;

CREATE TABLE "tasklog" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "task_id" TEXT NOT NULL REFERENCES "task"("id") ON DELETE RESTRICT,
  "member_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "before_state" TEXT NOT NULL,
  "after_state" TEXT NOT NULL,
  "actor_name" TEXT NOT NULL,
  CHECK ("before_state" IN ('open','done')),
  CHECK ("after_state" IN ('open','done')),
  CHECK (before_state<>after_state)
) STRICT;

CREATE TABLE "file" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "account_id" TEXT NOT NULL REFERENCES "account"("id") ON DELETE RESTRICT,
  "relative_path" TEXT,
  "checksum" TEXT NOT NULL,
  "size_bytes" INTEGER NOT NULL,
  "mime_type" TEXT NOT NULL,
  "storage_state" TEXT NOT NULL DEFAULT 'staged',
  "removed_at" INTEGER,
  CHECK ("size_bytes">=0),
  CHECK ("storage_state" IN ('staged','ready','removed')),
  CHECK (storage_state<>'ready' OR relative_path IS NOT NULL)
) STRICT;

CREATE TABLE "event" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "request_id" TEXT REFERENCES "request"("id") ON DELETE RESTRICT,
  "event_type" TEXT NOT NULL,
  "object_type" TEXT NOT NULL,
  "object_id" TEXT NOT NULL,
  "object_version" INTEGER NOT NULL,
  "occurred_at" INTEGER NOT NULL,
  "payload" TEXT NOT NULL,
  "state" TEXT NOT NULL DEFAULT 'pending',
  "attempts" INTEGER NOT NULL DEFAULT 0,
  "next_try_at" INTEGER,
  CHECK ("state" IN ('pending','processing','done','failed')),
  CHECK ("attempts">=0)
) STRICT;

CREATE TABLE "preference" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "member_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "binding_id" TEXT REFERENCES "binding"("id") ON DELETE RESTRICT,
  "topic" TEXT NOT NULL,
  "mode" TEXT NOT NULL DEFAULT 'normal',
  "quiet_from_min" INTEGER,
  "quiet_to_min" INTEGER,
  CHECK ("mode" IN ('normal','quiet','inbox')),
  CHECK ("quiet_from_min" BETWEEN 0 AND 1439),
  CHECK ("quiet_to_min" BETWEEN 0 AND 1439),
  CHECK ((quiet_from_min IS NULL)=(quiet_to_min IS NULL))
) STRICT;

CREATE TABLE "channel" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "binding_id" TEXT NOT NULL REFERENCES "binding"("id") ON DELETE RESTRICT,
  "provider" TEXT NOT NULL,
  "endpoint_secret" TEXT NOT NULL,
  "disabled_at" INTEGER
) STRICT;

CREATE TABLE "message" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "member_id" TEXT NOT NULL REFERENCES "member"("id") ON DELETE RESTRICT,
  "group_key" TEXT NOT NULL,
  "title" TEXT NOT NULL,
  "body" TEXT NOT NULL,
  "read_at" INTEGER,
  CHECK (length(trim("title"))>0)
) STRICT;

CREATE TABLE "origin" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "event_id" TEXT NOT NULL REFERENCES "event"("id") ON DELETE RESTRICT,
  "message_id" TEXT NOT NULL REFERENCES "message"("id") ON DELETE RESTRICT
) STRICT;

CREATE TABLE "delivery" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "message_id" TEXT NOT NULL REFERENCES "message"("id") ON DELETE RESTRICT,
  "channel_id" TEXT NOT NULL REFERENCES "channel"("id") ON DELETE RESTRICT,
  "state" TEXT NOT NULL DEFAULT 'pending',
  "attempts" INTEGER NOT NULL DEFAULT 0,
  "next_try_at" INTEGER,
  "delivered_at" INTEGER,
  "last_error" TEXT,
  CHECK ("state" IN ('pending','sent','delivered','failed','suppressed')),
  CHECK ("attempts">=0)
) STRICT;

CREATE TABLE "admin" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "login_name" TEXT NOT NULL,
  "auth_ref" TEXT NOT NULL,
  "status" TEXT NOT NULL DEFAULT 'active',
  CHECK ("status" IN ('active','disabled'))
) STRICT;

CREATE TABLE "settings" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "admin_id" TEXT REFERENCES "admin"("id") ON DELETE RESTRICT,
  "purchase_photo_months" INTEGER NOT NULL DEFAULT 12,
  CHECK (id='system'),
  CHECK (purchase_photo_months>0)
) STRICT;

CREATE TABLE "backup" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "admin_id" TEXT REFERENCES "admin"("id") ON DELETE RESTRICT,
  "kind" TEXT NOT NULL,
  "snapshot_key" TEXT NOT NULL,
  "manifest_path" TEXT,
  "schema_version" TEXT NOT NULL,
  "state" TEXT NOT NULL DEFAULT 'pending',
  "finished_at" INTEGER,
  CHECK ("kind" IN ('backup','restore')),
  CHECK ("state" IN ('pending','running','done','failed'))
) STRICT;

CREATE TABLE "request" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "row_version" INTEGER NOT NULL DEFAULT 1 CHECK(row_version>0),
  "binding_id" TEXT REFERENCES "binding"("id") ON DELETE RESTRICT,
  "admin_id" TEXT REFERENCES "admin"("id") ON DELETE RESTRICT,
  "scope" TEXT NOT NULL,
  "operation" TEXT NOT NULL,
  "request_key" TEXT NOT NULL,
  "input_digest" TEXT NOT NULL,
  "result_ref" TEXT,
  "state" TEXT NOT NULL DEFAULT 'processing',
  "expires_at" INTEGER,
  CHECK ("state" IN ('processing','done','failed')),
  CHECK (binding_id IS NULL OR admin_id IS NULL)
) STRICT;
CREATE UNIQUE INDEX uq_code_digest ON "code" ("digest");
CREATE UNIQUE INDEX uq_binding_account_id ON "binding" ("account_id") WHERE revoked_at IS NULL;
CREATE UNIQUE INDEX uq_session_token_digest ON "session" ("token_digest");
CREATE UNIQUE INDEX uq_role_member_id_role_key ON "role" ("member_id", "role_key");
CREATE UNIQUE INDEX uq_duty_member_id_local_date_role_key ON "duty" ("member_id", "local_date", "role_key");
CREATE UNIQUE INDEX uq_diet_member_id_keyword ON "diet" ("member_id", "keyword");
CREATE UNIQUE INDEX uq_category_label ON "category" ("label") WHERE retired_at IS NULL;
CREATE UNIQUE INDEX uq_unit_symbol ON "unit" ("symbol");
CREATE UNIQUE INDEX uq_revision_recipe_id_revision_no ON "revision" ("recipe_id", "revision_no");
CREATE UNIQUE INDEX uq_part_revision_id_position ON "part" ("revision_id", "position");
CREATE UNIQUE INDEX uq_favorite_member_id_recipe_id ON "favorite" ("member_id", "recipe_id");
CREATE UNIQUE INDEX uq_slot_kind ON "slot" ("kind") WHERE kind <> 'custom';
CREATE UNIQUE INDEX uq_meal_local_date_slot_id ON "meal" ("local_date", "slot_id") WHERE booking_mode = 'daily';
CREATE UNIQUE INDEX uq_attendance_meal_id_member_id ON "attendance" ("meal_id", "member_id");
CREATE UNIQUE INDEX uq_recommend_meal_id_recipe_id ON "recommend" ("meal_id", "recipe_id") WHERE withdrawn_at IS NULL;
CREATE UNIQUE INDEX uq_vote_meal_id_member_id_recipe_id ON "vote" ("meal_id", "member_id", "recipe_id") WHERE withdrawn_at IS NULL;
CREATE UNIQUE INDEX uq_menu_meal_id_version_no ON "menu" ("meal_id", "version_no");
CREATE UNIQUE INDEX uq_menu_meal_id ON "menu" ("meal_id") WHERE deactivated_at IS NULL;
CREATE UNIQUE INDEX uq_dish_menu_id_revision_id ON "dish" ("menu_id", "revision_id");
CREATE UNIQUE INDEX uq_dish_menu_id_position ON "dish" ("menu_id", "position");
CREATE UNIQUE INDEX uq_service_meal_id ON "service" ("meal_id") WHERE ended_at IS NULL AND cancelled_at IS NULL;
CREATE UNIQUE INDEX uq_plan_service_id_dish_id ON "plan" ("service_id", "dish_id");
CREATE UNIQUE INDEX uq_portion_plan_id_member_id ON "portion" ("plan_id", "member_id");
CREATE UNIQUE INDEX uq_item_meal_id_ingredient_text_unit_group_stage ON "item" ("meal_id", "ingredient_text", "unit_group", "stage") WHERE kind = 'auto' AND archived_at IS NULL;
CREATE UNIQUE INDEX uq_demand_item_id_version_no ON "demand" ("item_id", "version_no");
CREATE UNIQUE INDEX uq_source_demand_id_part_id_dish_id ON "source" ("demand_id", "part_id", "dish_id") WHERE dish_id IS NOT NULL;
CREATE UNIQUE INDEX uq_source_demand_id_part_id_vote_id ON "source" ("demand_id", "part_id", "vote_id") WHERE vote_id IS NOT NULL;
CREATE UNIQUE INDEX uq_batch_operation_key ON "batch" ("operation_key");
CREATE UNIQUE INDEX uq_purchase_batch_id_item_id ON "purchase" ("batch_id", "item_id") WHERE batch_id IS NOT NULL AND action = 'buy';
CREATE UNIQUE INDEX uq_file_relative_path ON "file" ("relative_path") WHERE relative_path IS NOT NULL;
CREATE UNIQUE INDEX uq_preference_member_id_topic ON "preference" ("member_id", "topic") WHERE binding_id IS NULL;
CREATE UNIQUE INDEX uq_preference_member_id_topic_binding_id ON "preference" ("member_id", "topic", "binding_id") WHERE binding_id IS NOT NULL;
CREATE UNIQUE INDEX uq_channel_binding_id_provider ON "channel" ("binding_id", "provider") WHERE disabled_at IS NULL;
CREATE UNIQUE INDEX uq_message_member_id_group_key ON "message" ("member_id", "group_key");
CREATE UNIQUE INDEX uq_origin_event_id_message_id ON "origin" ("event_id", "message_id");
CREATE UNIQUE INDEX uq_delivery_message_id_channel_id ON "delivery" ("message_id", "channel_id");
CREATE UNIQUE INDEX uq_admin_login_name ON "admin" ("login_name");
CREATE UNIQUE INDEX uq_request_scope_operation_request_key ON "request" ("scope", "operation", "request_key");
CREATE INDEX ix_meal_state_cutoff_at ON "meal" ("state", "cutoff_at") WHERE booking_mode = 'daily';
CREATE INDEX ix_photo_expires_at ON "photo" ("expires_at") WHERE expired_at IS NULL;
CREATE INDEX ix_photo_file_id ON "photo" ("file_id");
CREATE INDEX ix_message_member_id_created_at ON "message" ("member_id", "created_at") WHERE read_at IS NULL;
CREATE INDEX ix_event_state_next_try_at ON "event" ("state", "next_try_at");
CREATE INDEX ix_delivery_state_next_try_at ON "delivery" ("state", "next_try_at");
CREATE INDEX ix_purchase_item_id_created_at ON "purchase" ("item_id", "created_at");
CREATE INDEX ix_transition_meal_id_occurred_at ON "transition" ("meal_id", "occurred_at");

-- 期限在成功挂接时确定，服务器配置变更不追溯已有照片。
CREATE TRIGGER photo_keep_expiry BEFORE UPDATE OF expires_at,created_at ON photo
WHEN NEW.expires_at<>OLD.expires_at OR NEW.created_at<>OLD.created_at
BEGIN SELECT RAISE(ABORT,'purchase photo expiry is immutable'); END;

CREATE TRIGGER meal_deadline_insert BEFORE INSERT ON meal
WHEN NEW.booking_mode='daily' AND
  ((SELECT kind FROM slot WHERE id=NEW.slot_id)='custom')<>(NEW.cutoff_at IS NOT NULL)
BEGIN SELECT RAISE(ABORT,'invalid daily deadline'); END;

CREATE TRIGGER meal_deadline_update BEFORE UPDATE OF slot_id,booking_mode,cutoff_at ON meal
WHEN NEW.booking_mode='daily' AND
  ((SELECT kind FROM slot WHERE id=NEW.slot_id)='custom')<>(NEW.cutoff_at IS NOT NULL)
BEGIN SELECT RAISE(ABORT,'invalid daily deadline'); END;

CREATE TRIGGER slot_fixed_kind BEFORE UPDATE OF kind ON slot
WHEN NEW.kind<>OLD.kind AND EXISTS(SELECT 1 FROM meal WHERE slot_id=OLD.id)
BEGIN SELECT RAISE(ABORT,'slot kind in use'); END;
-- 2.4.4 历史保护
-- 一次事务内先建立草稿和明细，再写 sealed_at 完成发布。对外只读已发布版本。
ALTER TABLE revision ADD COLUMN sealed_at INTEGER;
ALTER TABLE menu ADD COLUMN sealed_at INTEGER;

CREATE TRIGGER revision_create_open BEFORE INSERT ON revision
WHEN NEW.sealed_at IS NOT NULL OR NEW.revision_no <= COALESCE(
    (SELECT MAX(revision_no) FROM revision WHERE recipe_id=NEW.recipe_id),0)
BEGIN SELECT RAISE(ABORT,'invalid initial revision'); END;

CREATE TRIGGER revision_lock BEFORE UPDATE ON revision
WHEN OLD.sealed_at IS NOT NULL OR NEW.id<>OLD.id OR NEW.recipe_id<>OLD.recipe_id
  OR NEW.revision_no<>OLD.revision_no
BEGIN SELECT RAISE(ABORT,'revision locked'); END;

CREATE TRIGGER revision_keep BEFORE DELETE ON revision WHEN OLD.sealed_at IS NOT NULL
BEGIN SELECT RAISE(ABORT,'keep published revision'); END;

CREATE TRIGGER menu_create_open BEFORE INSERT ON menu
WHEN NEW.sealed_at IS NOT NULL OR NEW.deactivated_at IS NOT NULL OR NEW.version_no <= COALESCE(
    (SELECT MAX(version_no) FROM menu WHERE meal_id=NEW.meal_id),0)
BEGIN SELECT RAISE(ABORT,'invalid initial menu'); END;

CREATE TRIGGER menu_identity BEFORE UPDATE ON menu
WHEN NEW.id<>OLD.id OR NEW.meal_id<>OLD.meal_id OR NEW.version_no<>OLD.version_no
BEGIN SELECT RAISE(ABORT,'menu identity locked'); END;

CREATE TRIGGER menu_publish BEFORE UPDATE OF sealed_at ON menu
WHEN OLD.sealed_at IS NULL AND NEW.sealed_at IS NOT NULL
BEGIN
    SELECT CASE WHEN NEW.deactivated_at IS NOT NULL OR
        (length(trim(coalesce(NEW.idea_text,'')))=0 AND NOT EXISTS
            (SELECT 1 FROM dish WHERE menu_id=NEW.id))
        THEN RAISE(ABORT,'empty or inactive menu') END;
    SELECT CASE WHEN EXISTS (
        SELECT 1 FROM dish d JOIN revision r ON r.id=d.revision_id
        WHERE d.menu_id=NEW.id AND r.sealed_at IS NULL)
        THEN RAISE(ABORT,'unpublished recipe') END;
    SELECT CASE WHEN EXISTS (
        SELECT r.recipe_id FROM dish d JOIN revision r ON r.id=d.revision_id
        WHERE d.menu_id=NEW.id GROUP BY r.recipe_id HAVING count(*)>1)
        THEN RAISE(ABORT,'duplicate recipe') END;
END;

-- 已发布菜单只允许一次失效，不能借失效改写正文。
CREATE TRIGGER menu_lock BEFORE UPDATE ON menu
WHEN OLD.sealed_at IS NOT NULL AND (
    OLD.deactivated_at IS NOT NULL OR NEW.deactivated_at IS NULL
    OR NEW.deactivated_at<OLD.sealed_at OR NEW.sealed_at IS NOT OLD.sealed_at
    OR NEW.member_id<>OLD.member_id OR NEW.chef_name<>OLD.chef_name
    OR NEW.idea_text IS NOT OLD.idea_text OR NEW.confirmed_at<>OLD.confirmed_at
    OR NEW.created_at<>OLD.created_at)
BEGIN SELECT RAISE(ABORT,'menu locked'); END;

CREATE TRIGGER menu_keep BEFORE DELETE ON menu WHEN OLD.sealed_at IS NOT NULL
BEGIN SELECT RAISE(ABORT,'keep published menu'); END;

CREATE TRIGGER part_guard_insert BEFORE INSERT ON part
WHEN EXISTS (SELECT 1 FROM revision WHERE sealed_at IS NOT NULL
    AND id IN (NEW.revision_id))
BEGIN SELECT RAISE(ABORT,'published part locked'); END;

CREATE TRIGGER part_guard_update BEFORE UPDATE ON part
WHEN EXISTS (SELECT 1 FROM revision WHERE sealed_at IS NOT NULL
    AND id IN (OLD.revision_id, NEW.revision_id))
BEGIN SELECT RAISE(ABORT,'published part locked'); END;

CREATE TRIGGER part_guard_delete BEFORE DELETE ON part
WHEN EXISTS (SELECT 1 FROM revision WHERE sealed_at IS NOT NULL
    AND id IN (OLD.revision_id))
BEGIN SELECT RAISE(ABORT,'published part locked'); END;

CREATE TRIGGER dish_guard_insert BEFORE INSERT ON dish
WHEN EXISTS (SELECT 1 FROM menu WHERE sealed_at IS NOT NULL
    AND id IN (NEW.menu_id))
BEGIN SELECT RAISE(ABORT,'published dish locked'); END;

CREATE TRIGGER dish_guard_update BEFORE UPDATE ON dish
WHEN EXISTS (SELECT 1 FROM menu WHERE sealed_at IS NOT NULL
    AND id IN (OLD.menu_id, NEW.menu_id))
BEGIN SELECT RAISE(ABORT,'published dish locked'); END;

CREATE TRIGGER dish_guard_delete BEFORE DELETE ON dish
WHEN EXISTS (SELECT 1 FROM menu WHERE sealed_at IS NOT NULL
    AND id IN (OLD.menu_id))
BEGIN SELECT RAISE(ABORT,'published dish locked'); END;

CREATE TRIGGER purchase_validate BEFORE INSERT ON purchase
WHEN (NEW.corrects_id IS NOT NULL AND NOT EXISTS
    (SELECT 1 FROM purchase WHERE id=NEW.corrects_id AND item_id=NEW.item_id))
  OR (NEW.demand_id IS NOT NULL AND NOT EXISTS
    (SELECT 1 FROM demand WHERE id=NEW.demand_id AND item_id=NEW.item_id))
BEGIN SELECT RAISE(ABORT,'unrelated purchase record'); END;

CREATE TRIGGER purchase_no_edit BEFORE UPDATE ON purchase
BEGIN SELECT RAISE(ABORT,'append only purchase'); END;
CREATE TRIGGER purchase_no_delete BEFORE DELETE ON purchase
BEGIN SELECT RAISE(ABORT,'append only purchase'); END;
CREATE TRIGGER demand_no_edit BEFORE UPDATE ON demand
BEGIN SELECT RAISE(ABORT,'append only demand'); END;
CREATE TRIGGER demand_no_delete BEFORE DELETE ON demand
BEGIN SELECT RAISE(ABORT,'append only demand'); END;
CREATE TRIGGER source_no_edit BEFORE UPDATE ON source
BEGIN SELECT RAISE(ABORT,'append only source'); END;
CREATE TRIGGER source_no_delete BEFORE DELETE ON source
BEGIN SELECT RAISE(ABORT,'append only source'); END;
CREATE TRIGGER portion_no_edit BEFORE UPDATE ON portion
BEGIN SELECT RAISE(ABORT,'append only portion'); END;
CREATE TRIGGER portion_no_delete BEFORE DELETE ON portion
BEGIN SELECT RAISE(ABORT,'append only portion'); END;
CREATE TRIGGER plan_no_edit BEFORE UPDATE ON plan
BEGIN SELECT RAISE(ABORT,'append only plan'); END;
CREATE TRIGGER plan_no_delete BEFORE DELETE ON plan
BEGIN SELECT RAISE(ABORT,'append only plan'); END;
CREATE TRIGGER transition_no_edit BEFORE UPDATE ON transition
BEGIN SELECT RAISE(ABORT,'append only transition'); END;
CREATE TRIGGER transition_no_delete BEFORE DELETE ON transition
BEGIN SELECT RAISE(ABORT,'append only transition'); END;
CREATE TRIGGER tasklog_no_edit BEFORE UPDATE ON tasklog
BEGIN SELECT RAISE(ABORT,'append only tasklog'); END;
CREATE TRIGGER tasklog_no_delete BEFORE DELETE ON tasklog
BEGIN SELECT RAISE(ABORT,'append only tasklog'); END;

CREATE TABLE member_name (
    id TEXT NOT NULL PRIMARY KEY,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    row_version INTEGER NOT NULL DEFAULT 1 CHECK(row_version=1),
    member_id TEXT NOT NULL REFERENCES member(id) ON DELETE RESTRICT,
    nickname TEXT NOT NULL CHECK(length(trim(nickname))>0),
    UNIQUE(member_id, created_at)
) STRICT;

-- created_at 表示署名生效时刻，使用服务器时间。改名事务必须给出新的生效时间。
CREATE TRIGGER member_initial_name AFTER INSERT ON member
BEGIN
    INSERT INTO member_name(id,created_at,updated_at,member_id,nickname)
    VALUES(lower(hex(randomblob(16))),NEW.created_at,NEW.created_at,NEW.id,NEW.nickname);
END;
CREATE TRIGGER member_rename AFTER UPDATE OF nickname ON member
WHEN NEW.nickname<>OLD.nickname
BEGIN
    SELECT CASE WHEN NEW.updated_at<=OLD.updated_at
        OR EXISTS(SELECT 1 FROM member_name WHERE member_id=NEW.id AND created_at>=NEW.updated_at)
        THEN RAISE(ABORT,'rename needs a later timestamp') END;
    INSERT INTO member_name(id,created_at,updated_at,member_id,nickname)
    VALUES(lower(hex(randomblob(16))),NEW.updated_at,NEW.updated_at,NEW.id,NEW.nickname);
END;
CREATE TRIGGER name_no_update BEFORE UPDATE ON member_name
BEGIN SELECT RAISE(ABORT,'append only member name'); END;
CREATE TRIGGER name_no_delete BEFORE DELETE ON member_name
BEGIN SELECT RAISE(ABORT,'keep member names'); END;

-- 历史署名优先读取动作记录中的快照。以下视图为仅持有成员标识的记录提供时间区间。
CREATE VIEW name_period AS
SELECT n.member_id,n.nickname,n.created_at AS valid_from,
       lead(n.created_at) OVER(PARTITION BY n.member_id ORDER BY n.created_at) AS valid_until,
       a.status='disabled' AS disabled
FROM member_name n JOIN member m ON n.member_id=m.id JOIN account a ON a.id=m.account_id;

CREATE TRIGGER keep_meal BEFORE DELETE ON "meal"
BEGIN SELECT RAISE(ABORT,'retain meal history'); END;
CREATE TRIGGER keep_vote BEFORE DELETE ON "vote"
BEGIN SELECT RAISE(ABORT,'retain vote history'); END;
CREATE TRIGGER keep_attendance BEFORE DELETE ON "attendance"
BEGIN SELECT RAISE(ABORT,'retain attendance history'); END;
CREATE TRIGGER keep_service BEFORE DELETE ON "service"
BEGIN SELECT RAISE(ABORT,'retain service history'); END;
CREATE TRIGGER keep_item BEFORE DELETE ON "item"
BEGIN SELECT RAISE(ABORT,'retain item history'); END;
CREATE TRIGGER keep_custom BEFORE DELETE ON "custom"
BEGIN SELECT RAISE(ABORT,'retain custom history'); END;
CREATE TRIGGER keep_photo BEFORE DELETE ON "photo"
BEGIN SELECT RAISE(ABORT,'retain photo history'); END;
CREATE TRIGGER keep_batch BEFORE DELETE ON "batch"
BEGIN SELECT RAISE(ABORT,'retain batch history'); END;
-- V001: 2.4.7
ALTER TABLE photo ADD COLUMN uploader_id TEXT REFERENCES member(id) ON DELETE RESTRICT;
CREATE INDEX ix_photo_uploader ON photo(uploader_id);
CREATE TRIGGER photo_require_uploader BEFORE INSERT ON photo
WHEN NEW.uploader_id IS NULL
BEGIN SELECT RAISE(ABORT,'new photo requires uploader'); END;
CREATE TRIGGER photo_keep_uploader BEFORE UPDATE OF uploader_id ON photo
WHEN OLD.uploader_id IS NOT NEW.uploader_id
BEGIN SELECT RAISE(ABORT,'preserve uploader'); END;

ALTER TABLE settings ADD COLUMN backup_minute INTEGER NOT NULL DEFAULT 180
    CHECK(backup_minute BETWEEN 0 AND 1439);
ALTER TABLE settings ADD COLUMN backup_days INTEGER NOT NULL DEFAULT 7 CHECK(backup_days>0);
ALTER TABLE backup ADD COLUMN trigger_source TEXT NOT NULL DEFAULT 'unknown'
    CHECK(trigger_source IN ('unknown','scheduled','manual','upgrade'));
ALTER TABLE backup ADD COLUMN failure_reason TEXT;
ALTER TABLE backup ADD COLUMN verified_at INTEGER;
CREATE TRIGGER backup_require_source BEFORE INSERT ON backup
WHEN NEW.trigger_source='unknown'
BEGIN SELECT RAISE(ABORT,'new backup requires trigger source'); END;

PRAGMA user_version=1;
COMMIT;
