


SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;


COMMENT ON SCHEMA "public" IS 'standard public schema';



CREATE EXTENSION IF NOT EXISTS "pg_graphql" WITH SCHEMA "graphql";






CREATE EXTENSION IF NOT EXISTS "pg_stat_statements" WITH SCHEMA "extensions";






CREATE EXTENSION IF NOT EXISTS "pgcrypto" WITH SCHEMA "extensions";






CREATE EXTENSION IF NOT EXISTS "supabase_vault" WITH SCHEMA "vault";






CREATE EXTENSION IF NOT EXISTS "uuid-ossp" WITH SCHEMA "extensions";






CREATE EXTENSION IF NOT EXISTS "vector" WITH SCHEMA "public";





SET default_tablespace = '';

SET default_table_access_method = "heap";


CREATE TABLE IF NOT EXISTS "public"."narration_generation_queue" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "payload" "jsonb" NOT NULL,
    "status" "text" DEFAULT 'pending'::"text" NOT NULL,
    "attempts" integer DEFAULT 0 NOT NULL,
    "error" "text",
    "available_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "claimed_at" timestamp with time zone,
    "claim_token" "uuid"
);


ALTER TABLE "public"."narration_generation_queue" OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."claim_narration_generation_job"() RETURNS SETOF "public"."narration_generation_queue"
    LANGUAGE "sql"
    SET "search_path" TO ''
    AS $$
  with next_job as (
    select id
    from public.narration_generation_queue
    where coalesce(attempts, 0) < 3
      and (
        (
          status = 'pending'
          and (available_at is null or available_at <= now())
        )
        or (
          status = 'processing'
          and (
            claimed_at is null
            or claimed_at < now() - interval '15 minutes'
          )
        )
      )
    order by created_at
    for update skip locked
    limit 1
  )
  update public.narration_generation_queue as queue
  set status = 'processing',
      attempts = coalesce(queue.attempts, 0) + 1,
      claimed_at = now(),
      claim_token = gen_random_uuid(),
      updated_at = now()
  from next_job
  where queue.id = next_job.id
  returning queue.*;
$$;


ALTER FUNCTION "public"."claim_narration_generation_job"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."set_updated_at"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SET "search_path" TO ''
    AS $$
begin
new.updated_at = now();
return new;
end;
$$;


ALTER FUNCTION "public"."set_updated_at"() OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."animation_instances" (
    "instance_id" "text" NOT NULL,
    "template_id" "text" NOT NULL,
    "props" "jsonb" NOT NULL,
    "cue_timings" "jsonb",
    "skill_id" "text",
    "seed_id" "text",
    "use_count" integer DEFAULT 0 NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "last_used_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."animation_instances" OWNER TO "postgres";


COMMENT ON TABLE "public"."animation_instances" IS 'Computed animation configurations. Shared across learners/sessions for the same problem.';



CREATE TABLE IF NOT EXISTS "public"."animation_templates" (
    "template_id" "text" NOT NULL,
    "display_name" "text" NOT NULL,
    "description" "text",
    "component_path" "text" NOT NULL,
    "param_schema" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL,
    "supported_skills" "text"[] DEFAULT '{}'::"text"[] NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."animation_templates" OWNER TO "postgres";


COMMENT ON TABLE "public"."animation_templates" IS 'Registry of parameterized SVG animation components. Templates are code; instances are data.';



CREATE TABLE IF NOT EXISTS "public"."generated_items" (
    "item_id" "text" NOT NULL,
    "seed_id" "text",
    "subject" "text" NOT NULL,
    "skill_id" "text" NOT NULL,
    "chain_id" "text",
    "chain_step" integer,
    "item_role" "text" NOT NULL,
    "difficulty_b" double precision NOT NULL,
    "delivery_prompt_level" integer DEFAULT 2,
    "theme_applied" "text",
    "freeform_interest" "text",
    "question_text" "text" NOT NULL,
    "passage_text" "text",
    "choices" "jsonb" DEFAULT '[]'::"jsonb",
    "correct_answer" "text" NOT NULL,
    "correct_rationale" "text" NOT NULL,
    "distractor_rationales" "jsonb" DEFAULT '{}'::"jsonb",
    "hints" "jsonb" DEFAULT '{}'::"jsonb",
    "error_feedback" "jsonb" DEFAULT '{}'::"jsonb",
    "employment_bridge" "text",
    "visual_asset_description" "text",
    "audio_script" "text",
    "validation_score" double precision,
    "generator_model" "text",
    "validator_model" "text",
    "status" "text" DEFAULT 'validated'::"text",
    "cacheable" boolean DEFAULT true,
    "created_at" timestamp with time zone DEFAULT "now"(),
    "curriculum_id" "text" NOT NULL,
    CONSTRAINT "generated_items_curriculum_nonblank" CHECK (("btrim"("curriculum_id") <> ''::"text")),
    CONSTRAINT "generated_items_item_role_check" CHECK (("item_role" = ANY (ARRAY['target'::"text", 'mastered_probe'::"text", 'mastery_demo'::"text", 'maintenance_probe'::"text", 'generalization'::"text", 'chain_step_intro'::"text"])))
);


ALTER TABLE "public"."generated_items" OWNER TO "postgres";


CREATE OR REPLACE VIEW "public"."cache_coverage" WITH ("security_invoker"='true') AS
 SELECT "subject",
    "skill_id",
    "chain_step",
    "theme_applied",
    "item_role",
    "count"(*) AS "item_count",
    "avg"("validation_score") AS "avg_score"
   FROM "public"."generated_items"
  WHERE (("status" = 'validated'::"text") AND ("cacheable" = true))
  GROUP BY "subject", "skill_id", "chain_step", "theme_applied", "item_role"
  ORDER BY "subject", "skill_id", "item_role";


ALTER VIEW "public"."cache_coverage" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."competencies" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "domain_id" "uuid" NOT NULL,
    "key" "text" NOT NULL,
    "name" "text" NOT NULL,
    "description" "text",
    "source_meta" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "competencies_source_meta_object" CHECK (("jsonb_typeof"("source_meta") = 'object'::"text"))
);


ALTER TABLE "public"."competencies" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."competency_framework_links" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "competency_id" "uuid" NOT NULL,
    "framework_id" "uuid" NOT NULL,
    "external_code" "text",
    "external_label" "text",
    "relationship_type" "text" DEFAULT 'source'::"text" NOT NULL,
    "metadata" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL,
    CONSTRAINT "competency_framework_metadata_object" CHECK (("jsonb_typeof"("metadata") = 'object'::"text")),
    CONSTRAINT "competency_framework_relationship_check" CHECK (("relationship_type" = ANY (ARRAY['source'::"text", 'crosswalk'::"text", 'equivalent'::"text", 'partial'::"text"])))
);


ALTER TABLE "public"."competency_framework_links" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."content_cache" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "key" "text" NOT NULL,
    "content" "jsonb",
    "metadata" "jsonb",
    "expires_at" timestamp with time zone,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone,
    "scaffold_level" integer DEFAULT 3,
    "narration_plan" "jsonb",
    "animation_instance_id" "text",
    "highlight_terms" "jsonb" DEFAULT '[]'::"jsonb"
);


ALTER TABLE "public"."content_cache" OWNER TO "postgres";


COMMENT ON TABLE "public"."content_cache" IS 'Cache of generated content (TTS, visuals, etc).';



COMMENT ON COLUMN "public"."content_cache"."narration_plan" IS 'Array of narration chunks: [{text, role, voice, highlight}, ...]';



COMMENT ON COLUMN "public"."content_cache"."animation_instance_id" IS 'FK to animation_instances for the visual component';



COMMENT ON COLUMN "public"."content_cache"."highlight_terms" IS 'Key terms to emphasize during text highlighting';



CREATE TABLE IF NOT EXISTS "public"."curriculum_reference_cards" (
    "ref_id" "text" NOT NULL,
    "jurisdiction" "text" NOT NULL,
    "role_scope" "text"[] DEFAULT '{}'::"text"[] NOT NULL,
    "title" "text" NOT NULL,
    "content" "jsonb" NOT NULL,
    "source_citations" "jsonb" DEFAULT '[]'::"jsonb" NOT NULL,
    "effective_date" "date",
    "reviewed_at" timestamp with time zone,
    "version" integer DEFAULT 1 NOT NULL,
    "status" "text" DEFAULT 'active'::"text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."curriculum_reference_cards" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."domains" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "key" "text" NOT NULL,
    "name" "text" NOT NULL,
    "description" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."domains" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."frameworks" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "code" "text" NOT NULL,
    "name" "text" NOT NULL,
    "description" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."frameworks" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."learner_attempts" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "learner_id" "uuid" NOT NULL,
    "session_id" "text" NOT NULL,
    "curriculum_id" "text" NOT NULL,
    "item_id" "text" NOT NULL,
    "skill_id" "text" NOT NULL,
    "chain_step" integer NOT NULL,
    "item_type" "text" DEFAULT 'target'::"text" NOT NULL,
    "prompt_level" integer NOT NULL,
    "raw_response" "text" NOT NULL,
    "correct" boolean NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "learner_attempts_chain_step_check" CHECK (("chain_step" > 0)),
    CONSTRAINT "learner_attempts_curriculum_id_check" CHECK (("btrim"("curriculum_id") <> ''::"text")),
    CONSTRAINT "learner_attempts_item_id_check" CHECK (("btrim"("item_id") <> ''::"text")),
    CONSTRAINT "learner_attempts_item_type_check" CHECK (("item_type" = ANY (ARRAY['target'::"text", 'mastered'::"text", 'review'::"text"]))),
    CONSTRAINT "learner_attempts_prompt_level_check" CHECK ((("prompt_level" >= 1) AND ("prompt_level" <= 5))),
    CONSTRAINT "learner_attempts_session_id_check" CHECK (("btrim"("session_id") <> ''::"text")),
    CONSTRAINT "learner_attempts_skill_id_check" CHECK (("btrim"("skill_id") <> ''::"text"))
);


ALTER TABLE "public"."learner_attempts" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."learner_badges" (
    "learner_id" "uuid" NOT NULL,
    "curriculum_id" "text" NOT NULL,
    "badge_id" "text" NOT NULL,
    "earned_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "metadata" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL,
    CONSTRAINT "learner_badges_badge_id_check" CHECK (("btrim"("badge_id") <> ''::"text")),
    CONSTRAINT "learner_badges_curriculum_id_check" CHECK (("btrim"("curriculum_id") <> ''::"text")),
    CONSTRAINT "learner_badges_metadata_check" CHECK (("jsonb_typeof"("metadata") = 'object'::"text"))
);


ALTER TABLE "public"."learner_badges" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."learner_competencies" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "learner_id" "text" NOT NULL,
    "competency" "text" NOT NULL,
    "strength" double precision DEFAULT 0.0,
    "demonstrated_count" integer DEFAULT 0,
    "prompted_count" integer DEFAULT 0,
    "last_demonstrated" timestamp with time zone,
    "notes" "jsonb" DEFAULT '[]'::"jsonb",
    "created_at" timestamp with time zone DEFAULT "now"(),
    "updated_at" timestamp with time zone DEFAULT "now"(),
    "curriculum_id" "text" NOT NULL,
    CONSTRAINT "learner_competencies_competency_check" CHECK (("competency" = ANY (ARRAY['communication'::"text", 'collaboration'::"text", 'problem_solving'::"text", 'learning_agility'::"text", 'self_time_management'::"text", 'work_ethic'::"text", 'results_orientation'::"text", 'tech_fluency'::"text", 'interpersonal'::"text", 'initiative'::"text", 'integrity_accountability'::"text", 'adaptability'::"text"]))),
    CONSTRAINT "learner_competencies_curriculum_nonblank" CHECK (("btrim"("curriculum_id") <> ''::"text")),
    CONSTRAINT "learner_competencies_strength_check" CHECK ((("strength" >= (0.0)::double precision) AND ("strength" <= (1.0)::double precision)))
);


ALTER TABLE "public"."learner_competencies" OWNER TO "postgres";


COMMENT ON TABLE "public"."learner_competencies" IS 'Tracks the 12 workplace competencies embedded as an invisible structural layer. Scores are updated by the EmploymentSkillsStructuralMiddleware via stealth observation.';



CREATE TABLE IF NOT EXISTS "public"."learner_mastery" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "learner_id" "text" NOT NULL,
    "skill_id" "text" NOT NULL,
    "chain_step" integer NOT NULL,
    "prompt_level" integer DEFAULT 3,
    "consecutive_correct" integer DEFAULT 0,
    "consecutive_errors" integer DEFAULT 0,
    "mastered" boolean DEFAULT false,
    "mastered_at" timestamp with time zone,
    "next_review_at" timestamp with time zone,
    "review_interval_days" integer DEFAULT 1,
    "total_attempts" integer DEFAULT 0,
    "total_correct" integer DEFAULT 0,
    "last_attempt_at" timestamp with time zone,
    "created_at" timestamp with time zone DEFAULT "now"(),
    "updated_at" timestamp with time zone DEFAULT "now"(),
    "curriculum_id" "text" NOT NULL,
    "consecutive_independent_correct" integer DEFAULT 0 NOT NULL,
    CONSTRAINT "learner_mastery_consecutive_independent_correct_check" CHECK (("consecutive_independent_correct" >= 0)),
    CONSTRAINT "learner_mastery_curriculum_nonblank" CHECK (("btrim"("curriculum_id") <> ''::"text")),
    CONSTRAINT "learner_mastery_prompt_level_check" CHECK ((("prompt_level" >= 1) AND ("prompt_level" <= 5)))
);


ALTER TABLE "public"."learner_mastery" OWNER TO "postgres";


COMMENT ON TABLE "public"."learner_mastery" IS 'Per-skill mastery state. Tracks scaffold prompt level, consecutive correct/error streaks, mastery status, and spaced retrieval schedule. Response latency is captured in stealth_observations but NEVER stored here or used for mastery.';



CREATE TABLE IF NOT EXISTS "public"."learner_profiles" (
    "learner_id" "text" NOT NULL,
    "display_name" "text" DEFAULT ''::"text",
    "interests" "jsonb" DEFAULT '[]'::"jsonb",
    "interest_depth" "jsonb" DEFAULT '{}'::"jsonb",
    "modality_preference" "text" DEFAULT 'balanced'::"text",
    "modality_weights" "jsonb" DEFAULT '{"visual": 0.33, "auditory": 0.33, "kinesthetic": 0.34}'::"jsonb",
    "coaching_tone" "text" DEFAULT 'encouraging'::"text",
    "session_length_preference" integer DEFAULT 20,
    "skill_levels" "jsonb" DEFAULT '{}'::"jsonb",
    "zpd_ranges" "jsonb" DEFAULT '{}'::"jsonb",
    "target_career_cluster" "text" DEFAULT ''::"text",
    "ged_status" "text" DEFAULT 'in_progress'::"text",
    "reinforcement_schedule" "text" DEFAULT 'VR-3'::"text",
    "scaffold_level" integer DEFAULT 3,
    "streak_current" integer DEFAULT 0,
    "streak_best" integer DEFAULT 0,
    "xp_total" integer DEFAULT 0,
    "sessions_completed" integer DEFAULT 0,
    "last_session_at" timestamp with time zone,
    "created_at" timestamp with time zone DEFAULT "now"(),
    "updated_at" timestamp with time zone DEFAULT "now"(),
    "curriculum_id" "text" NOT NULL,
    CONSTRAINT "learner_profiles_curriculum_nonblank" CHECK (("btrim"("curriculum_id") <> ''::"text"))
);


ALTER TABLE "public"."learner_profiles" OWNER TO "postgres";


COMMENT ON TABLE "public"."learner_profiles" IS 'Unified learner profile. Single source of truth for preferences, skill levels, and engagement data. Detailed work history is in work_profiles table.';



CREATE TABLE IF NOT EXISTS "public"."work_profiles" (
    "learner_id" "text" NOT NULL,
    "intake_method" "text" DEFAULT ''::"text",
    "resume_raw_text" "text" DEFAULT ''::"text",
    "intake_complete" boolean DEFAULT false,
    "jobs" "jsonb" DEFAULT '[]'::"jsonb",
    "education" "jsonb" DEFAULT '[]'::"jsonb",
    "certifications" "jsonb" DEFAULT '[]'::"jsonb",
    "hard_skills" "jsonb" DEFAULT '[]'::"jsonb",
    "soft_skills_claimed" "jsonb" DEFAULT '[]'::"jsonb",
    "languages" "jsonb" DEFAULT '[]'::"jsonb",
    "total_years_experience" double precision DEFAULT 0.0,
    "industries" "jsonb" DEFAULT '[]'::"jsonb",
    "desired_field" "text" DEFAULT ''::"text",
    "open_to_suggestions" boolean DEFAULT false,
    "fields_of_interest" "jsonb" DEFAULT '[]'::"jsonb",
    "salary_current" integer DEFAULT 0,
    "salary_target" integer DEFAULT 0,
    "timeline_months" integer DEFAULT 0,
    "geographic_constraints" "text" DEFAULT ''::"text",
    "schedule_constraints" "text" DEFAULT ''::"text",
    "dealbreakers" "jsonb" DEFAULT '[]'::"jsonb",
    "transferable_skills" "jsonb" DEFAULT '[]'::"jsonb",
    "competency_gaps" "jsonb" DEFAULT '{}'::"jsonb",
    "bridge_opportunities" "jsonb" DEFAULT '[]'::"jsonb",
    "created_at" timestamp with time zone DEFAULT "now"(),
    "updated_at" timestamp with time zone DEFAULT "now"(),
    CONSTRAINT "work_profiles_intake_method_check" CHECK (("intake_method" = ANY (ARRAY[''::"text", 'resume_upload'::"text", 'resume_paste'::"text", 'conversation'::"text", 'hybrid'::"text"])))
);


ALTER TABLE "public"."work_profiles" OWNER TO "postgres";


COMMENT ON TABLE "public"."work_profiles" IS 'Employment history and career goals from real learner data. Built from resume upload/paste, conversational probing, or hybrid. NEVER contains fabricated information.';



CREATE OR REPLACE VIEW "public"."learner_progress_summary" WITH ("security_invoker"='true') AS
 SELECT "lp"."learner_id",
    "lp"."display_name",
    "lp"."ged_status",
    "lp"."sessions_completed",
    "lp"."xp_total",
    "lp"."last_session_at",
    COALESCE("m"."total_skills_attempted", (0)::bigint) AS "total_skills_attempted",
    COALESCE("m"."total_skills_mastered", (0)::bigint) AS "total_skills_mastered",
    COALESCE("m"."total_attempts", (0)::bigint) AS "total_attempts",
    COALESCE("m"."total_correct", (0)::bigint) AS "total_correct",
        CASE
            WHEN (COALESCE("m"."total_attempts", (0)::bigint) > 0) THEN "round"(((("m"."total_correct")::numeric / ("m"."total_attempts")::numeric) * (100)::numeric), 1)
            ELSE 0.0
        END AS "accuracy_percent",
    COALESCE("c"."avg_competency_strength", 0.0) AS "avg_competency_strength",
    COALESCE("c"."competencies_tracked", (0)::bigint) AS "competencies_tracked",
    COALESCE("wp"."intake_complete", false) AS "work_profile_complete"
   FROM ((("public"."learner_profiles" "lp"
     LEFT JOIN LATERAL ( SELECT "count"(DISTINCT ROW("learner_mastery"."skill_id", "learner_mastery"."chain_step")) AS "total_skills_attempted",
            "count"(DISTINCT ROW("learner_mastery"."skill_id", "learner_mastery"."chain_step")) FILTER (WHERE "learner_mastery"."mastered") AS "total_skills_mastered",
            "sum"("learner_mastery"."total_attempts") AS "total_attempts",
            "sum"("learner_mastery"."total_correct") AS "total_correct"
           FROM "public"."learner_mastery"
          WHERE ("learner_mastery"."learner_id" = "lp"."learner_id")) "m" ON (true))
     LEFT JOIN LATERAL ( SELECT "round"(("avg"("learner_competencies"."strength"))::numeric, 4) AS "avg_competency_strength",
            "count"(*) AS "competencies_tracked"
           FROM "public"."learner_competencies"
          WHERE ("learner_competencies"."learner_id" = "lp"."learner_id")) "c" ON (true))
     LEFT JOIN "public"."work_profiles" "wp" ON (("wp"."learner_id" = "lp"."learner_id")));


ALTER VIEW "public"."learner_progress_summary" OWNER TO "postgres";


COMMENT ON VIEW "public"."learner_progress_summary" IS 'Aggregate progress view for analytics dashboards. Combines mastery, competency, and work profile status per learner.';



CREATE TABLE IF NOT EXISTS "public"."learning_style_tips" (
    "style_id" "text" NOT NULL,
    "display_name" "text" NOT NULL,
    "description" "text" NOT NULL,
    "study_tips" "jsonb" DEFAULT '[]'::"jsonb" NOT NULL,
    "content_adaptations" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"()
);


ALTER TABLE "public"."learning_style_tips" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."narration_cache" (
    "content_hash" "text" NOT NULL,
    "audio_url" "text" NOT NULL,
    "text" "text" NOT NULL,
    "voice" "text" DEFAULT 'female_teaching'::"text" NOT NULL,
    "speed" real DEFAULT 1.0 NOT NULL,
    "scaffold_level" integer DEFAULT 3 NOT NULL,
    "duration_ms" integer DEFAULT 0 NOT NULL,
    "word_timings" "jsonb",
    "tier" integer DEFAULT 1 NOT NULL,
    "skill_id" "text",
    "chain_step" integer,
    "theme" "text",
    "use_count" integer DEFAULT 0 NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "last_used_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "chk_narration_scaffold" CHECK ((("scaffold_level" >= 1) AND ("scaffold_level" <= 5))),
    CONSTRAINT "chk_narration_tier" CHECK ((("tier" >= 1) AND ("tier" <= 3)))
);


ALTER TABLE "public"."narration_cache" OWNER TO "postgres";


COMMENT ON TABLE "public"."narration_cache" IS 'TTS audio cache. Tier 1 = seed narrations (permanent). Tier 2 = themed variants (LRU). Tier 3 = dynamic (short TTL).';



CREATE TABLE IF NOT EXISTS "public"."praxis_learning_sessions" (
    "session_id" "text" NOT NULL,
    "learner_id" "uuid" NOT NULL,
    "curriculum_id" "text" NOT NULL,
    "phase" "text" NOT NULL,
    "status" "text" DEFAULT 'active'::"text" NOT NULL,
    "state" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL,
    "started_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "last_active_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "completed_at" timestamp with time zone,
    CONSTRAINT "praxis_learning_sessions_completion_consistent" CHECK (((("status" = 'active'::"text") AND ("completed_at" IS NULL)) OR (("status" = 'completed'::"text") AND ("completed_at" IS NOT NULL)))),
    CONSTRAINT "praxis_learning_sessions_curriculum_id_check" CHECK (("btrim"("curriculum_id") <> ''::"text")),
    CONSTRAINT "praxis_learning_sessions_phase_check" CHECK (("phase" = ANY (ARRAY['onboarding'::"text", 'placement'::"text", 'learning'::"text", 'review'::"text", 'employment'::"text", 'wrap_up'::"text", 'resuming'::"text"]))),
    CONSTRAINT "praxis_learning_sessions_session_id_check" CHECK (("btrim"("session_id") <> ''::"text")),
    CONSTRAINT "praxis_learning_sessions_state_check" CHECK (("jsonb_typeof"("state") = 'object'::"text")),
    CONSTRAINT "praxis_learning_sessions_status_check" CHECK (("status" = ANY (ARRAY['active'::"text", 'completed'::"text"])))
);


ALTER TABLE "public"."praxis_learning_sessions" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."roles" (
    "code" "text" NOT NULL,
    "name" "text" NOT NULL,
    "description" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."roles" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."seed_items" (
    "seed_id" "text" NOT NULL,
    "subject" "text" NOT NULL,
    "skill_id" "text" NOT NULL,
    "chain_id" "text",
    "chain_step" integer,
    "step_description" "text",
    "question_type" "text" NOT NULL,
    "difficulty_b" double precision NOT NULL,
    "discrimination_a" double precision NOT NULL,
    "question_text" "text" NOT NULL,
    "choices" "jsonb" DEFAULT '[]'::"jsonb",
    "correct_answer" "text" NOT NULL,
    "correct_rationale" "text" NOT NULL,
    "distractor_rationales" "jsonb" DEFAULT '{}'::"jsonb",
    "ged_standard" "text",
    "employment_contexts" "jsonb" DEFAULT '[]'::"jsonb",
    "is_fluency_probe" boolean DEFAULT false,
    "created_at" timestamp with time zone DEFAULT "now"(),
    "guessing_c" double precision DEFAULT 0.25,
    "passage_text" "text",
    "calculator_allowed" boolean DEFAULT true,
    "dok_level" integer DEFAULT 2,
    "updated_at" timestamp with time zone DEFAULT "now"(),
    "embedding" "public"."vector"(1536),
    "scaffold_level" integer DEFAULT 3 NOT NULL,
    "default_animation_template" "text",
    "curriculum_id" "text" NOT NULL,
    CONSTRAINT "chk_scaffold_level_range" CHECK ((("scaffold_level" >= 1) AND ("scaffold_level" <= 5))),
    CONSTRAINT "seed_items_curriculum_nonblank" CHECK (("btrim"("curriculum_id") <> ''::"text"))
);


ALTER TABLE "public"."seed_items" OWNER TO "postgres";


COMMENT ON COLUMN "public"."seed_items"."scaffold_level" IS 'ABA prompt hierarchy level (1-5). 1=full_model, 2=partial_model, 3=verbal, 4=gestural, 5=independent';



COMMENT ON COLUMN "public"."seed_items"."default_animation_template" IS 'ID of the default SVG animation template for this seed (FK to animation_templates)';



CREATE OR REPLACE VIEW "public"."seed_coverage" WITH ("security_invoker"='true') AS
 SELECT "subject",
    "skill_id",
    "chain_step",
    "count"(*) AS "seed_count",
    "avg"("difficulty_b") AS "avg_difficulty",
    "min"("difficulty_b") AS "min_difficulty",
    "max"("difficulty_b") AS "max_difficulty",
    "bool_or"("is_fluency_probe") AS "has_fluency_probe"
   FROM "public"."seed_items"
  GROUP BY "subject", "skill_id", "chain_step"
  ORDER BY "subject", "skill_id", "chain_step";


ALTER VIEW "public"."seed_coverage" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."skill_chains" (
    "chain_id" "text" NOT NULL,
    "subject" "text" NOT NULL,
    "skill_id" "text" NOT NULL,
    "name" "text" NOT NULL,
    "description" "text" NOT NULL,
    "default_method" "text" NOT NULL,
    "ged_standard" "text",
    "steps" "jsonb" NOT NULL,
    "total_minutes" integer,
    "created_at" timestamp with time zone DEFAULT "now"(),
    "curriculum_id" "text" NOT NULL,
    CONSTRAINT "skill_chains_curriculum_nonblank" CHECK (("btrim"("curriculum_id") <> ''::"text")),
    CONSTRAINT "skill_chains_default_method_check" CHECK (("default_method" = ANY (ARRAY['forward'::"text", 'backward'::"text", 'total_task'::"text", 'whole_skill'::"text"]))),
    CONSTRAINT "skill_chains_subject_check" CHECK (("subject" = ANY (ARRAY['math'::"text", 'science'::"text", 'social_studies'::"text", 'rla'::"text", 'employment_rights'::"text", 'employment_safety'::"text", 'employment_communication'::"text", 'employment_documentation'::"text", 'employment_ethics'::"text", 'employment_behavior_support'::"text", 'employment_career'::"text"])))
);


ALTER TABLE "public"."skill_chains" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."skill_domains" (
    "skill_id" "uuid" NOT NULL,
    "domain_id" "uuid" NOT NULL,
    "is_primary" boolean DEFAULT false NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."skill_domains" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."skill_framework_links" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "skill_id" "uuid" NOT NULL,
    "framework_id" "uuid" NOT NULL,
    "external_code" "text",
    "external_label" "text",
    "relationship_type" "text" DEFAULT 'crosswalk'::"text" NOT NULL,
    "metadata" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL,
    CONSTRAINT "skill_framework_metadata_object" CHECK (("jsonb_typeof"("metadata") = 'object'::"text")),
    CONSTRAINT "skill_framework_relationship_check" CHECK (("relationship_type" = ANY (ARRAY['source'::"text", 'crosswalk'::"text", 'equivalent'::"text", 'partial'::"text"])))
);


ALTER TABLE "public"."skill_framework_links" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."skill_prerequisites" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "skill_id" "text" NOT NULL,
    "chain_step" integer,
    "requires_skill_id" "text" NOT NULL,
    "requires_step" integer,
    "created_at" timestamp with time zone DEFAULT "now"(),
    "curriculum_id" "text" NOT NULL,
    CONSTRAINT "skill_prerequisite_not_self" CHECK ((("skill_id" <> "requires_skill_id") OR ("chain_step" IS DISTINCT FROM "requires_step"))),
    CONSTRAINT "skill_prerequisites_curriculum_nonblank" CHECK (("btrim"("curriculum_id") <> ''::"text"))
);


ALTER TABLE "public"."skill_prerequisites" OWNER TO "postgres";


COMMENT ON TABLE "public"."skill_prerequisites" IS 'Cross-chain prerequisite dependencies for the skill graph. Implicit intra-chain dependencies (step N depends on step N-1) are NOT stored here because they are computed automatically by skill_graph.py.';



CREATE TABLE IF NOT EXISTS "public"."skill_roles" (
    "skill_id" "uuid" NOT NULL,
    "role_code" "text" NOT NULL,
    "is_required" boolean DEFAULT false NOT NULL,
    "metadata" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "skill_roles_metadata_object" CHECK (("jsonb_typeof"("metadata") = 'object'::"text"))
);


ALTER TABLE "public"."skill_roles" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."skills" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "competency_id" "uuid" NOT NULL,
    "key" "text" NOT NULL,
    "version" integer DEFAULT 1 NOT NULL,
    "status" "text" DEFAULT 'active'::"text" NOT NULL,
    "name" "text" NOT NULL,
    "short_name" "text",
    "description" "text",
    "tags" "text"[] DEFAULT '{}'::"text"[] NOT NULL,
    "difficulty" integer,
    "outcomes" "jsonb" DEFAULT '[]'::"jsonb" NOT NULL,
    "measurement" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL,
    "teaching" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL,
    "maintenance" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL,
    "adaptation_rules" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL,
    "source_meta" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL,
    "metadata" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "skills_adaptation_rules_object" CHECK (("jsonb_typeof"("adaptation_rules") = 'object'::"text")),
    CONSTRAINT "skills_difficulty_check" CHECK ((("difficulty" IS NULL) OR (("difficulty" >= 1) AND ("difficulty" <= 5)))),
    CONSTRAINT "skills_maintenance_object" CHECK (("jsonb_typeof"("maintenance") = 'object'::"text")),
    CONSTRAINT "skills_measurement_object" CHECK (("jsonb_typeof"("measurement") = 'object'::"text")),
    CONSTRAINT "skills_metadata_object" CHECK (("jsonb_typeof"("metadata") = 'object'::"text")),
    CONSTRAINT "skills_outcomes_array" CHECK (("jsonb_typeof"("outcomes") = 'array'::"text")),
    CONSTRAINT "skills_source_meta_object" CHECK (("jsonb_typeof"("source_meta") = 'object'::"text")),
    CONSTRAINT "skills_status_check" CHECK (("status" = ANY (ARRAY['active'::"text", 'deprecated'::"text", 'draft'::"text"]))),
    CONSTRAINT "skills_teaching_object" CHECK (("jsonb_typeof"("teaching") = 'object'::"text")),
    CONSTRAINT "skills_version_positive" CHECK (("version" > 0))
);


ALTER TABLE "public"."skills" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."stealth_observations" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "learner_id" "text" NOT NULL,
    "session_id" "text" DEFAULT ''::"text",
    "observation_type" "text" NOT NULL,
    "data" "jsonb" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"(),
    "curriculum_id" "text" NOT NULL,
    CONSTRAINT "stealth_observations_curriculum_nonblank" CHECK (("btrim"("curriculum_id") <> ''::"text")),
    CONSTRAINT "stealth_observations_observation_type_check" CHECK (("observation_type" = ANY (ARRAY['response_latency'::"text", 'error_pattern'::"text", 'help_seeking'::"text", 'engagement'::"text", 'competency_signal'::"text", 'misconception'::"text", 'modality_preference'::"text", 'session_fatigue'::"text"])))
);


ALTER TABLE "public"."stealth_observations" OWNER TO "postgres";


COMMENT ON TABLE "public"."stealth_observations" IS 'Raw behavioral signals captured without learner awareness. Used for profile adaptation and competency tracking. Response latency is stored here but EXPLICITLY excluded from mastery determination (universal design).';



ALTER TABLE ONLY "public"."animation_instances"
    ADD CONSTRAINT "animation_instances_pkey" PRIMARY KEY ("instance_id");



ALTER TABLE ONLY "public"."animation_templates"
    ADD CONSTRAINT "animation_templates_pkey" PRIMARY KEY ("template_id");



ALTER TABLE ONLY "public"."competencies"
    ADD CONSTRAINT "competencies_key_key" UNIQUE ("key");



ALTER TABLE ONLY "public"."competencies"
    ADD CONSTRAINT "competencies_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."competency_framework_links"
    ADD CONSTRAINT "competency_framework_links_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."content_cache"
    ADD CONSTRAINT "content_cache_key_key" UNIQUE ("key");



ALTER TABLE ONLY "public"."content_cache"
    ADD CONSTRAINT "content_cache_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."curriculum_reference_cards"
    ADD CONSTRAINT "curriculum_reference_cards_pkey" PRIMARY KEY ("ref_id");



ALTER TABLE ONLY "public"."domains"
    ADD CONSTRAINT "domains_key_key" UNIQUE ("key");



ALTER TABLE ONLY "public"."domains"
    ADD CONSTRAINT "domains_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."frameworks"
    ADD CONSTRAINT "frameworks_code_key" UNIQUE ("code");



ALTER TABLE ONLY "public"."frameworks"
    ADD CONSTRAINT "frameworks_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."generated_items"
    ADD CONSTRAINT "generated_items_pkey" PRIMARY KEY ("item_id");



ALTER TABLE ONLY "public"."learner_attempts"
    ADD CONSTRAINT "learner_attempts_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."learner_badges"
    ADD CONSTRAINT "learner_badges_pkey" PRIMARY KEY ("learner_id", "curriculum_id", "badge_id");



ALTER TABLE ONLY "public"."learner_competencies"
    ADD CONSTRAINT "learner_competencies_owner_curriculum_key" UNIQUE ("learner_id", "curriculum_id", "competency");



ALTER TABLE ONLY "public"."learner_competencies"
    ADD CONSTRAINT "learner_competencies_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."learner_mastery"
    ADD CONSTRAINT "learner_mastery_owner_curriculum_skill_key" UNIQUE ("learner_id", "curriculum_id", "skill_id", "chain_step");



ALTER TABLE ONLY "public"."learner_mastery"
    ADD CONSTRAINT "learner_mastery_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."learner_profiles"
    ADD CONSTRAINT "learner_profiles_pkey" PRIMARY KEY ("learner_id");



ALTER TABLE ONLY "public"."learning_style_tips"
    ADD CONSTRAINT "learning_style_tips_pkey" PRIMARY KEY ("style_id");



ALTER TABLE ONLY "public"."narration_cache"
    ADD CONSTRAINT "narration_cache_pkey" PRIMARY KEY ("content_hash");



ALTER TABLE ONLY "public"."narration_generation_queue"
    ADD CONSTRAINT "narration_generation_queue_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."praxis_learning_sessions"
    ADD CONSTRAINT "praxis_learning_sessions_owner_scope_key" UNIQUE ("session_id", "learner_id", "curriculum_id");



ALTER TABLE ONLY "public"."praxis_learning_sessions"
    ADD CONSTRAINT "praxis_learning_sessions_pkey" PRIMARY KEY ("session_id");



ALTER TABLE ONLY "public"."roles"
    ADD CONSTRAINT "roles_pkey" PRIMARY KEY ("code");



ALTER TABLE ONLY "public"."seed_items"
    ADD CONSTRAINT "seed_items_pkey" PRIMARY KEY ("seed_id");



ALTER TABLE ONLY "public"."skill_chains"
    ADD CONSTRAINT "skill_chains_pkey" PRIMARY KEY ("chain_id");



ALTER TABLE ONLY "public"."skill_chains"
    ADD CONSTRAINT "skill_chains_skill_id_key" UNIQUE ("skill_id");



ALTER TABLE ONLY "public"."skill_domains"
    ADD CONSTRAINT "skill_domains_pkey" PRIMARY KEY ("skill_id", "domain_id");



ALTER TABLE ONLY "public"."skill_framework_links"
    ADD CONSTRAINT "skill_framework_links_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."skill_prerequisites"
    ADD CONSTRAINT "skill_prerequisites_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."skill_prerequisites"
    ADD CONSTRAINT "skill_prerequisites_skill_id_chain_step_requires_skill_id_r_key" UNIQUE ("skill_id", "chain_step", "requires_skill_id", "requires_step");



ALTER TABLE ONLY "public"."skill_roles"
    ADD CONSTRAINT "skill_roles_pkey" PRIMARY KEY ("skill_id", "role_code");



ALTER TABLE ONLY "public"."skills"
    ADD CONSTRAINT "skills_key_key" UNIQUE ("key");



ALTER TABLE ONLY "public"."skills"
    ADD CONSTRAINT "skills_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."stealth_observations"
    ADD CONSTRAINT "stealth_observations_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."work_profiles"
    ADD CONSTRAINT "work_profiles_pkey" PRIMARY KEY ("learner_id");



CREATE INDEX "competencies_domain_idx" ON "public"."competencies" USING "btree" ("domain_id");



CREATE INDEX "competency_framework_framework_idx" ON "public"."competency_framework_links" USING "btree" ("framework_id");



CREATE UNIQUE INDEX "competency_framework_links_unique_idx" ON "public"."competency_framework_links" USING "btree" ("competency_id", "framework_id", COALESCE("external_code", ''::"text"), "relationship_type");



CREATE INDEX "generated_items_chain_id_idx" ON "public"."generated_items" USING "btree" ("chain_id");



CREATE INDEX "generated_items_curriculum_lookup_idx" ON "public"."generated_items" USING "btree" ("curriculum_id", "skill_id", "chain_step", "status", "cacheable");



CREATE INDEX "generated_items_seed_id_idx" ON "public"."generated_items" USING "btree" ("seed_id");



CREATE INDEX "idx_anim_instances_skill" ON "public"."animation_instances" USING "btree" ("skill_id");



CREATE INDEX "idx_anim_instances_template" ON "public"."animation_instances" USING "btree" ("template_id");



CREATE INDEX "idx_chains_skill" ON "public"."skill_chains" USING "btree" ("skill_id");



CREATE INDEX "idx_chains_subject" ON "public"."skill_chains" USING "btree" ("subject");



CREATE INDEX "idx_competency_learner" ON "public"."learner_competencies" USING "btree" ("learner_id");



CREATE INDEX "idx_generated_role" ON "public"."generated_items" USING "btree" ("item_role", "skill_id");



CREATE INDEX "idx_generated_score" ON "public"."generated_items" USING "btree" ("validation_score" DESC);



CREATE INDEX "idx_generated_skill" ON "public"."generated_items" USING "btree" ("skill_id", "chain_step");



CREATE INDEX "idx_generated_status" ON "public"."generated_items" USING "btree" ("status", "cacheable");



CREATE INDEX "idx_generated_theme" ON "public"."generated_items" USING "btree" ("theme_applied", "skill_id");



CREATE INDEX "idx_mastery_learner" ON "public"."learner_mastery" USING "btree" ("learner_id");



CREATE INDEX "idx_mastery_review" ON "public"."learner_mastery" USING "btree" ("learner_id", "mastered", "next_review_at") WHERE ("mastered" = true);



CREATE INDEX "idx_mastery_skill" ON "public"."learner_mastery" USING "btree" ("skill_id", "chain_step");



CREATE INDEX "idx_narration_skill" ON "public"."narration_cache" USING "btree" ("skill_id", "chain_step");



CREATE INDEX "idx_narration_tier_lru" ON "public"."narration_cache" USING "btree" ("tier", "last_used_at");



CREATE INDEX "idx_narration_voice" ON "public"."narration_cache" USING "btree" ("voice");



CREATE INDEX "idx_seeds_chain" ON "public"."seed_items" USING "btree" ("chain_id", "chain_step");



CREATE INDEX "idx_seeds_difficulty" ON "public"."seed_items" USING "btree" ("difficulty_b");



CREATE INDEX "idx_seeds_probe" ON "public"."seed_items" USING "btree" ("is_fluency_probe", "skill_id");



CREATE INDEX "idx_seeds_scaffold" ON "public"."seed_items" USING "btree" ("scaffold_level");



CREATE INDEX "idx_seeds_skill" ON "public"."seed_items" USING "btree" ("skill_id");



CREATE INDEX "idx_seeds_subject" ON "public"."seed_items" USING "btree" ("subject");



CREATE INDEX "idx_stealth_learner" ON "public"."stealth_observations" USING "btree" ("learner_id", "created_at" DESC);



CREATE INDEX "idx_stealth_session" ON "public"."stealth_observations" USING "btree" ("session_id") WHERE ("session_id" <> ''::"text");



CREATE INDEX "idx_stealth_type" ON "public"."stealth_observations" USING "btree" ("learner_id", "observation_type");



CREATE INDEX "learner_attempts_session_idx" ON "public"."learner_attempts" USING "btree" ("learner_id", "curriculum_id", "session_id", "created_at");



CREATE INDEX "learner_attempts_session_owner_idx" ON "public"."learner_attempts" USING "btree" ("session_id", "learner_id", "curriculum_id");



CREATE INDEX "learner_badges_owner_idx" ON "public"."learner_badges" USING "btree" ("learner_id", "curriculum_id", "earned_at" DESC);



CREATE INDEX "learner_competencies_curriculum_lookup_idx" ON "public"."learner_competencies" USING "btree" ("learner_id", "curriculum_id", "competency");



CREATE INDEX "learner_mastery_curriculum_lookup_idx" ON "public"."learner_mastery" USING "btree" ("learner_id", "curriculum_id", "skill_id", "chain_step");



CREATE INDEX "narration_generation_queue_status_available_at_idx" ON "public"."narration_generation_queue" USING "btree" ("status", "available_at");



CREATE INDEX "narration_queue_pending_claim_idx" ON "public"."narration_generation_queue" USING "btree" ("available_at", "created_at") WHERE (("status" = 'pending'::"text") AND ("attempts" < 3));



CREATE INDEX "narration_queue_processing_lease_idx" ON "public"."narration_generation_queue" USING "btree" ("claimed_at", "created_at") WHERE (("status" = 'processing'::"text") AND ("attempts" < 3));



CREATE INDEX "praxis_learning_sessions_owner_active_idx" ON "public"."praxis_learning_sessions" USING "btree" ("learner_id", "curriculum_id", "status", "last_active_at" DESC);



CREATE INDEX "seed_items_curriculum_lookup_idx" ON "public"."seed_items" USING "btree" ("curriculum_id", "subject", "skill_id", "chain_step");



CREATE INDEX "skill_chains_curriculum_lookup_idx" ON "public"."skill_chains" USING "btree" ("curriculum_id", "subject", "skill_id");



CREATE INDEX "skill_domains_domain_idx" ON "public"."skill_domains" USING "btree" ("domain_id");



CREATE UNIQUE INDEX "skill_domains_one_primary_idx" ON "public"."skill_domains" USING "btree" ("skill_id") WHERE ("is_primary" = true);



CREATE INDEX "skill_framework_framework_idx" ON "public"."skill_framework_links" USING "btree" ("framework_id");



CREATE UNIQUE INDEX "skill_framework_links_unique_idx" ON "public"."skill_framework_links" USING "btree" ("skill_id", "framework_id", COALESCE("external_code", ''::"text"), "relationship_type");



CREATE INDEX "skill_prerequisites_curriculum_lookup_idx" ON "public"."skill_prerequisites" USING "btree" ("curriculum_id", "skill_id", "chain_step");



CREATE INDEX "skill_prerequisites_reverse_idx" ON "public"."skill_prerequisites" USING "btree" ("requires_skill_id");



CREATE INDEX "skill_roles_role_idx" ON "public"."skill_roles" USING "btree" ("role_code");



CREATE INDEX "skills_competency_idx" ON "public"."skills" USING "btree" ("competency_id");



CREATE INDEX "skills_outcomes_gin_idx" ON "public"."skills" USING "gin" ("outcomes" "jsonb_path_ops");



CREATE INDEX "skills_source_meta_gin_idx" ON "public"."skills" USING "gin" ("source_meta" "jsonb_path_ops");



CREATE INDEX "skills_tags_gin_idx" ON "public"."skills" USING "gin" ("tags");



CREATE INDEX "stealth_observations_curriculum_lookup_idx" ON "public"."stealth_observations" USING "btree" ("learner_id", "curriculum_id", "created_at" DESC);



CREATE OR REPLACE TRIGGER "competencies_set_updated_at" BEFORE UPDATE ON "public"."competencies" FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();



CREATE OR REPLACE TRIGGER "domains_set_updated_at" BEFORE UPDATE ON "public"."domains" FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();



CREATE OR REPLACE TRIGGER "frameworks_set_updated_at" BEFORE UPDATE ON "public"."frameworks" FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();



CREATE OR REPLACE TRIGGER "roles_set_updated_at" BEFORE UPDATE ON "public"."roles" FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();



CREATE OR REPLACE TRIGGER "set_updated_at" BEFORE UPDATE ON "public"."narration_generation_queue" FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();



CREATE OR REPLACE TRIGGER "skills_set_updated_at" BEFORE UPDATE ON "public"."skills" FOR EACH ROW EXECUTE FUNCTION "public"."set_updated_at"();



ALTER TABLE ONLY "public"."animation_instances"
    ADD CONSTRAINT "animation_instances_template_id_fkey" FOREIGN KEY ("template_id") REFERENCES "public"."animation_templates"("template_id");



ALTER TABLE ONLY "public"."competencies"
    ADD CONSTRAINT "competencies_domain_id_fkey" FOREIGN KEY ("domain_id") REFERENCES "public"."domains"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."competency_framework_links"
    ADD CONSTRAINT "competency_framework_links_competency_id_fkey" FOREIGN KEY ("competency_id") REFERENCES "public"."competencies"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."competency_framework_links"
    ADD CONSTRAINT "competency_framework_links_framework_id_fkey" FOREIGN KEY ("framework_id") REFERENCES "public"."frameworks"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."generated_items"
    ADD CONSTRAINT "generated_items_chain_id_fkey" FOREIGN KEY ("chain_id") REFERENCES "public"."skill_chains"("chain_id");



ALTER TABLE ONLY "public"."generated_items"
    ADD CONSTRAINT "generated_items_seed_id_fkey" FOREIGN KEY ("seed_id") REFERENCES "public"."seed_items"("seed_id");



ALTER TABLE ONLY "public"."generated_items"
    ADD CONSTRAINT "generated_items_skill_fk" FOREIGN KEY ("skill_id") REFERENCES "public"."skills"("key") ON UPDATE CASCADE ON DELETE RESTRICT;



ALTER TABLE ONLY "public"."learner_attempts"
    ADD CONSTRAINT "learner_attempts_learner_id_fkey" FOREIGN KEY ("learner_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."learner_attempts"
    ADD CONSTRAINT "learner_attempts_session_owner_fkey" FOREIGN KEY ("session_id", "learner_id", "curriculum_id") REFERENCES "public"."praxis_learning_sessions"("session_id", "learner_id", "curriculum_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."learner_badges"
    ADD CONSTRAINT "learner_badges_learner_id_fkey" FOREIGN KEY ("learner_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."learner_competencies"
    ADD CONSTRAINT "learner_competencies_learner_id_fkey" FOREIGN KEY ("learner_id") REFERENCES "public"."learner_profiles"("learner_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."learner_mastery"
    ADD CONSTRAINT "learner_mastery_learner_id_fkey" FOREIGN KEY ("learner_id") REFERENCES "public"."learner_profiles"("learner_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."learner_mastery"
    ADD CONSTRAINT "learner_mastery_skill_fk" FOREIGN KEY ("skill_id") REFERENCES "public"."skills"("key") ON UPDATE CASCADE ON DELETE RESTRICT;



ALTER TABLE ONLY "public"."praxis_learning_sessions"
    ADD CONSTRAINT "praxis_learning_sessions_learner_id_fkey" FOREIGN KEY ("learner_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."seed_items"
    ADD CONSTRAINT "seed_items_skill_fk" FOREIGN KEY ("skill_id") REFERENCES "public"."skills"("key") ON UPDATE CASCADE ON DELETE RESTRICT;



ALTER TABLE ONLY "public"."skill_chains"
    ADD CONSTRAINT "skill_chains_skill_fk" FOREIGN KEY ("skill_id") REFERENCES "public"."skills"("key") ON UPDATE CASCADE ON DELETE RESTRICT;



ALTER TABLE ONLY "public"."skill_domains"
    ADD CONSTRAINT "skill_domains_domain_id_fkey" FOREIGN KEY ("domain_id") REFERENCES "public"."domains"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."skill_domains"
    ADD CONSTRAINT "skill_domains_skill_id_fkey" FOREIGN KEY ("skill_id") REFERENCES "public"."skills"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."skill_framework_links"
    ADD CONSTRAINT "skill_framework_links_framework_id_fkey" FOREIGN KEY ("framework_id") REFERENCES "public"."frameworks"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."skill_framework_links"
    ADD CONSTRAINT "skill_framework_links_skill_id_fkey" FOREIGN KEY ("skill_id") REFERENCES "public"."skills"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."skill_prerequisites"
    ADD CONSTRAINT "skill_prerequisites_required_skill_fk" FOREIGN KEY ("requires_skill_id") REFERENCES "public"."skills"("key") ON UPDATE CASCADE ON DELETE CASCADE;



ALTER TABLE ONLY "public"."skill_prerequisites"
    ADD CONSTRAINT "skill_prerequisites_skill_fk" FOREIGN KEY ("skill_id") REFERENCES "public"."skills"("key") ON UPDATE CASCADE ON DELETE CASCADE;



ALTER TABLE ONLY "public"."skill_roles"
    ADD CONSTRAINT "skill_roles_role_code_fkey" FOREIGN KEY ("role_code") REFERENCES "public"."roles"("code") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."skill_roles"
    ADD CONSTRAINT "skill_roles_skill_id_fkey" FOREIGN KEY ("skill_id") REFERENCES "public"."skills"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."skills"
    ADD CONSTRAINT "skills_competency_id_fkey" FOREIGN KEY ("competency_id") REFERENCES "public"."competencies"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."work_profiles"
    ADD CONSTRAINT "work_profiles_learner_id_fkey" FOREIGN KEY ("learner_id") REFERENCES "public"."learner_profiles"("learner_id") ON DELETE CASCADE;



ALTER TABLE "public"."animation_instances" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."animation_templates" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."competencies" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."competency_framework_links" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."content_cache" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."curriculum_reference_cards" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."domains" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."frameworks" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."generated_items" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."learner_attempts" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."learner_badges" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."learner_competencies" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."learner_mastery" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."learner_profiles" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."learning_style_tips" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."narration_cache" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."narration_generation_queue" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."praxis_learning_sessions" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."roles" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."seed_items" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."skill_chains" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."skill_domains" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."skill_framework_links" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."skill_prerequisites" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."skill_roles" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."skills" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."stealth_observations" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."work_profiles" ENABLE ROW LEVEL SECURITY;




ALTER PUBLICATION "supabase_realtime" OWNER TO "postgres";


GRANT USAGE ON SCHEMA "public" TO "postgres";
GRANT USAGE ON SCHEMA "public" TO "anon";
GRANT USAGE ON SCHEMA "public" TO "authenticated";
GRANT USAGE ON SCHEMA "public" TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_in"("cstring", "oid", integer) TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_in"("cstring", "oid", integer) TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_in"("cstring", "oid", integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_in"("cstring", "oid", integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_out"("public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_out"("public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_out"("public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_out"("public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_recv"("internal", "oid", integer) TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_recv"("internal", "oid", integer) TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_recv"("internal", "oid", integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_recv"("internal", "oid", integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_send"("public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_send"("public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_send"("public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_send"("public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_typmod_in"("cstring"[]) TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_typmod_in"("cstring"[]) TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_typmod_in"("cstring"[]) TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_typmod_in"("cstring"[]) TO "service_role";



GRANT ALL ON FUNCTION "public"."sparsevec_in"("cstring", "oid", integer) TO "postgres";
GRANT ALL ON FUNCTION "public"."sparsevec_in"("cstring", "oid", integer) TO "anon";
GRANT ALL ON FUNCTION "public"."sparsevec_in"("cstring", "oid", integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."sparsevec_in"("cstring", "oid", integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."sparsevec_out"("public"."sparsevec") TO "postgres";
GRANT ALL ON FUNCTION "public"."sparsevec_out"("public"."sparsevec") TO "anon";
GRANT ALL ON FUNCTION "public"."sparsevec_out"("public"."sparsevec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."sparsevec_out"("public"."sparsevec") TO "service_role";



GRANT ALL ON FUNCTION "public"."sparsevec_recv"("internal", "oid", integer) TO "postgres";
GRANT ALL ON FUNCTION "public"."sparsevec_recv"("internal", "oid", integer) TO "anon";
GRANT ALL ON FUNCTION "public"."sparsevec_recv"("internal", "oid", integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."sparsevec_recv"("internal", "oid", integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."sparsevec_send"("public"."sparsevec") TO "postgres";
GRANT ALL ON FUNCTION "public"."sparsevec_send"("public"."sparsevec") TO "anon";
GRANT ALL ON FUNCTION "public"."sparsevec_send"("public"."sparsevec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."sparsevec_send"("public"."sparsevec") TO "service_role";



GRANT ALL ON FUNCTION "public"."sparsevec_typmod_in"("cstring"[]) TO "postgres";
GRANT ALL ON FUNCTION "public"."sparsevec_typmod_in"("cstring"[]) TO "anon";
GRANT ALL ON FUNCTION "public"."sparsevec_typmod_in"("cstring"[]) TO "authenticated";
GRANT ALL ON FUNCTION "public"."sparsevec_typmod_in"("cstring"[]) TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_in"("cstring", "oid", integer) TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_in"("cstring", "oid", integer) TO "anon";
GRANT ALL ON FUNCTION "public"."vector_in"("cstring", "oid", integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_in"("cstring", "oid", integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_out"("public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_out"("public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."vector_out"("public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_out"("public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_recv"("internal", "oid", integer) TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_recv"("internal", "oid", integer) TO "anon";
GRANT ALL ON FUNCTION "public"."vector_recv"("internal", "oid", integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_recv"("internal", "oid", integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_send"("public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_send"("public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."vector_send"("public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_send"("public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_typmod_in"("cstring"[]) TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_typmod_in"("cstring"[]) TO "anon";
GRANT ALL ON FUNCTION "public"."vector_typmod_in"("cstring"[]) TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_typmod_in"("cstring"[]) TO "service_role";



GRANT ALL ON FUNCTION "public"."array_to_halfvec"(real[], integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."array_to_halfvec"(real[], integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."array_to_halfvec"(real[], integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."array_to_halfvec"(real[], integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."array_to_sparsevec"(real[], integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."array_to_sparsevec"(real[], integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."array_to_sparsevec"(real[], integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."array_to_sparsevec"(real[], integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."array_to_vector"(real[], integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."array_to_vector"(real[], integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."array_to_vector"(real[], integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."array_to_vector"(real[], integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."array_to_halfvec"(double precision[], integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."array_to_halfvec"(double precision[], integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."array_to_halfvec"(double precision[], integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."array_to_halfvec"(double precision[], integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."array_to_sparsevec"(double precision[], integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."array_to_sparsevec"(double precision[], integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."array_to_sparsevec"(double precision[], integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."array_to_sparsevec"(double precision[], integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."array_to_vector"(double precision[], integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."array_to_vector"(double precision[], integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."array_to_vector"(double precision[], integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."array_to_vector"(double precision[], integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."array_to_halfvec"(integer[], integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."array_to_halfvec"(integer[], integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."array_to_halfvec"(integer[], integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."array_to_halfvec"(integer[], integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."array_to_sparsevec"(integer[], integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."array_to_sparsevec"(integer[], integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."array_to_sparsevec"(integer[], integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."array_to_sparsevec"(integer[], integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."array_to_vector"(integer[], integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."array_to_vector"(integer[], integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."array_to_vector"(integer[], integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."array_to_vector"(integer[], integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."array_to_halfvec"(numeric[], integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."array_to_halfvec"(numeric[], integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."array_to_halfvec"(numeric[], integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."array_to_halfvec"(numeric[], integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."array_to_sparsevec"(numeric[], integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."array_to_sparsevec"(numeric[], integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."array_to_sparsevec"(numeric[], integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."array_to_sparsevec"(numeric[], integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."array_to_vector"(numeric[], integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."array_to_vector"(numeric[], integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."array_to_vector"(numeric[], integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."array_to_vector"(numeric[], integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_to_float4"("public"."halfvec", integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_to_float4"("public"."halfvec", integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_to_float4"("public"."halfvec", integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_to_float4"("public"."halfvec", integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec"("public"."halfvec", integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec"("public"."halfvec", integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec"("public"."halfvec", integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec"("public"."halfvec", integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_to_sparsevec"("public"."halfvec", integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_to_sparsevec"("public"."halfvec", integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_to_sparsevec"("public"."halfvec", integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_to_sparsevec"("public"."halfvec", integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_to_vector"("public"."halfvec", integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_to_vector"("public"."halfvec", integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_to_vector"("public"."halfvec", integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_to_vector"("public"."halfvec", integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."sparsevec_to_halfvec"("public"."sparsevec", integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."sparsevec_to_halfvec"("public"."sparsevec", integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."sparsevec_to_halfvec"("public"."sparsevec", integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."sparsevec_to_halfvec"("public"."sparsevec", integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."sparsevec"("public"."sparsevec", integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."sparsevec"("public"."sparsevec", integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."sparsevec"("public"."sparsevec", integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."sparsevec"("public"."sparsevec", integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."sparsevec_to_vector"("public"."sparsevec", integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."sparsevec_to_vector"("public"."sparsevec", integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."sparsevec_to_vector"("public"."sparsevec", integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."sparsevec_to_vector"("public"."sparsevec", integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_to_float4"("public"."vector", integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_to_float4"("public"."vector", integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."vector_to_float4"("public"."vector", integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_to_float4"("public"."vector", integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_to_halfvec"("public"."vector", integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_to_halfvec"("public"."vector", integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."vector_to_halfvec"("public"."vector", integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_to_halfvec"("public"."vector", integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_to_sparsevec"("public"."vector", integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_to_sparsevec"("public"."vector", integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."vector_to_sparsevec"("public"."vector", integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_to_sparsevec"("public"."vector", integer, boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."vector"("public"."vector", integer, boolean) TO "postgres";
GRANT ALL ON FUNCTION "public"."vector"("public"."vector", integer, boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."vector"("public"."vector", integer, boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector"("public"."vector", integer, boolean) TO "service_role";

























































































































































GRANT ALL ON FUNCTION "public"."binary_quantize"("public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."binary_quantize"("public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."binary_quantize"("public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."binary_quantize"("public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."binary_quantize"("public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."binary_quantize"("public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."binary_quantize"("public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."binary_quantize"("public"."vector") TO "service_role";



GRANT ALL ON TABLE "public"."narration_generation_queue" TO "service_role";



REVOKE ALL ON FUNCTION "public"."claim_narration_generation_job"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."claim_narration_generation_job"() TO "service_role";



GRANT ALL ON FUNCTION "public"."cosine_distance"("public"."halfvec", "public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."cosine_distance"("public"."halfvec", "public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."cosine_distance"("public"."halfvec", "public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."cosine_distance"("public"."halfvec", "public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."cosine_distance"("public"."sparsevec", "public"."sparsevec") TO "postgres";
GRANT ALL ON FUNCTION "public"."cosine_distance"("public"."sparsevec", "public"."sparsevec") TO "anon";
GRANT ALL ON FUNCTION "public"."cosine_distance"("public"."sparsevec", "public"."sparsevec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."cosine_distance"("public"."sparsevec", "public"."sparsevec") TO "service_role";



GRANT ALL ON FUNCTION "public"."cosine_distance"("public"."vector", "public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."cosine_distance"("public"."vector", "public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."cosine_distance"("public"."vector", "public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."cosine_distance"("public"."vector", "public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_accum"(double precision[], "public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_accum"(double precision[], "public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_accum"(double precision[], "public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_accum"(double precision[], "public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_add"("public"."halfvec", "public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_add"("public"."halfvec", "public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_add"("public"."halfvec", "public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_add"("public"."halfvec", "public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_avg"(double precision[]) TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_avg"(double precision[]) TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_avg"(double precision[]) TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_avg"(double precision[]) TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_cmp"("public"."halfvec", "public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_cmp"("public"."halfvec", "public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_cmp"("public"."halfvec", "public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_cmp"("public"."halfvec", "public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_combine"(double precision[], double precision[]) TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_combine"(double precision[], double precision[]) TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_combine"(double precision[], double precision[]) TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_combine"(double precision[], double precision[]) TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_concat"("public"."halfvec", "public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_concat"("public"."halfvec", "public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_concat"("public"."halfvec", "public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_concat"("public"."halfvec", "public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_eq"("public"."halfvec", "public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_eq"("public"."halfvec", "public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_eq"("public"."halfvec", "public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_eq"("public"."halfvec", "public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_ge"("public"."halfvec", "public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_ge"("public"."halfvec", "public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_ge"("public"."halfvec", "public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_ge"("public"."halfvec", "public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_gt"("public"."halfvec", "public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_gt"("public"."halfvec", "public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_gt"("public"."halfvec", "public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_gt"("public"."halfvec", "public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_l2_squared_distance"("public"."halfvec", "public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_l2_squared_distance"("public"."halfvec", "public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_l2_squared_distance"("public"."halfvec", "public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_l2_squared_distance"("public"."halfvec", "public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_le"("public"."halfvec", "public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_le"("public"."halfvec", "public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_le"("public"."halfvec", "public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_le"("public"."halfvec", "public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_lt"("public"."halfvec", "public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_lt"("public"."halfvec", "public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_lt"("public"."halfvec", "public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_lt"("public"."halfvec", "public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_mul"("public"."halfvec", "public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_mul"("public"."halfvec", "public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_mul"("public"."halfvec", "public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_mul"("public"."halfvec", "public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_ne"("public"."halfvec", "public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_ne"("public"."halfvec", "public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_ne"("public"."halfvec", "public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_ne"("public"."halfvec", "public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_negative_inner_product"("public"."halfvec", "public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_negative_inner_product"("public"."halfvec", "public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_negative_inner_product"("public"."halfvec", "public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_negative_inner_product"("public"."halfvec", "public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_spherical_distance"("public"."halfvec", "public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_spherical_distance"("public"."halfvec", "public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_spherical_distance"("public"."halfvec", "public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_spherical_distance"("public"."halfvec", "public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."halfvec_sub"("public"."halfvec", "public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."halfvec_sub"("public"."halfvec", "public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."halfvec_sub"("public"."halfvec", "public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."halfvec_sub"("public"."halfvec", "public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."hamming_distance"(bit, bit) TO "postgres";
GRANT ALL ON FUNCTION "public"."hamming_distance"(bit, bit) TO "anon";
GRANT ALL ON FUNCTION "public"."hamming_distance"(bit, bit) TO "authenticated";
GRANT ALL ON FUNCTION "public"."hamming_distance"(bit, bit) TO "service_role";



GRANT ALL ON FUNCTION "public"."hnsw_bit_support"("internal") TO "postgres";
GRANT ALL ON FUNCTION "public"."hnsw_bit_support"("internal") TO "anon";
GRANT ALL ON FUNCTION "public"."hnsw_bit_support"("internal") TO "authenticated";
GRANT ALL ON FUNCTION "public"."hnsw_bit_support"("internal") TO "service_role";



GRANT ALL ON FUNCTION "public"."hnsw_halfvec_support"("internal") TO "postgres";
GRANT ALL ON FUNCTION "public"."hnsw_halfvec_support"("internal") TO "anon";
GRANT ALL ON FUNCTION "public"."hnsw_halfvec_support"("internal") TO "authenticated";
GRANT ALL ON FUNCTION "public"."hnsw_halfvec_support"("internal") TO "service_role";



GRANT ALL ON FUNCTION "public"."hnsw_sparsevec_support"("internal") TO "postgres";
GRANT ALL ON FUNCTION "public"."hnsw_sparsevec_support"("internal") TO "anon";
GRANT ALL ON FUNCTION "public"."hnsw_sparsevec_support"("internal") TO "authenticated";
GRANT ALL ON FUNCTION "public"."hnsw_sparsevec_support"("internal") TO "service_role";



GRANT ALL ON FUNCTION "public"."hnswhandler"("internal") TO "postgres";
GRANT ALL ON FUNCTION "public"."hnswhandler"("internal") TO "anon";
GRANT ALL ON FUNCTION "public"."hnswhandler"("internal") TO "authenticated";
GRANT ALL ON FUNCTION "public"."hnswhandler"("internal") TO "service_role";



GRANT ALL ON FUNCTION "public"."inner_product"("public"."halfvec", "public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."inner_product"("public"."halfvec", "public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."inner_product"("public"."halfvec", "public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."inner_product"("public"."halfvec", "public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."inner_product"("public"."sparsevec", "public"."sparsevec") TO "postgres";
GRANT ALL ON FUNCTION "public"."inner_product"("public"."sparsevec", "public"."sparsevec") TO "anon";
GRANT ALL ON FUNCTION "public"."inner_product"("public"."sparsevec", "public"."sparsevec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."inner_product"("public"."sparsevec", "public"."sparsevec") TO "service_role";



GRANT ALL ON FUNCTION "public"."inner_product"("public"."vector", "public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."inner_product"("public"."vector", "public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."inner_product"("public"."vector", "public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."inner_product"("public"."vector", "public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."ivfflat_bit_support"("internal") TO "postgres";
GRANT ALL ON FUNCTION "public"."ivfflat_bit_support"("internal") TO "anon";
GRANT ALL ON FUNCTION "public"."ivfflat_bit_support"("internal") TO "authenticated";
GRANT ALL ON FUNCTION "public"."ivfflat_bit_support"("internal") TO "service_role";



GRANT ALL ON FUNCTION "public"."ivfflat_halfvec_support"("internal") TO "postgres";
GRANT ALL ON FUNCTION "public"."ivfflat_halfvec_support"("internal") TO "anon";
GRANT ALL ON FUNCTION "public"."ivfflat_halfvec_support"("internal") TO "authenticated";
GRANT ALL ON FUNCTION "public"."ivfflat_halfvec_support"("internal") TO "service_role";



GRANT ALL ON FUNCTION "public"."ivfflathandler"("internal") TO "postgres";
GRANT ALL ON FUNCTION "public"."ivfflathandler"("internal") TO "anon";
GRANT ALL ON FUNCTION "public"."ivfflathandler"("internal") TO "authenticated";
GRANT ALL ON FUNCTION "public"."ivfflathandler"("internal") TO "service_role";



GRANT ALL ON FUNCTION "public"."jaccard_distance"(bit, bit) TO "postgres";
GRANT ALL ON FUNCTION "public"."jaccard_distance"(bit, bit) TO "anon";
GRANT ALL ON FUNCTION "public"."jaccard_distance"(bit, bit) TO "authenticated";
GRANT ALL ON FUNCTION "public"."jaccard_distance"(bit, bit) TO "service_role";



GRANT ALL ON FUNCTION "public"."l1_distance"("public"."halfvec", "public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."l1_distance"("public"."halfvec", "public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."l1_distance"("public"."halfvec", "public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."l1_distance"("public"."halfvec", "public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."l1_distance"("public"."sparsevec", "public"."sparsevec") TO "postgres";
GRANT ALL ON FUNCTION "public"."l1_distance"("public"."sparsevec", "public"."sparsevec") TO "anon";
GRANT ALL ON FUNCTION "public"."l1_distance"("public"."sparsevec", "public"."sparsevec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."l1_distance"("public"."sparsevec", "public"."sparsevec") TO "service_role";



GRANT ALL ON FUNCTION "public"."l1_distance"("public"."vector", "public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."l1_distance"("public"."vector", "public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."l1_distance"("public"."vector", "public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."l1_distance"("public"."vector", "public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."l2_distance"("public"."halfvec", "public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."l2_distance"("public"."halfvec", "public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."l2_distance"("public"."halfvec", "public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."l2_distance"("public"."halfvec", "public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."l2_distance"("public"."sparsevec", "public"."sparsevec") TO "postgres";
GRANT ALL ON FUNCTION "public"."l2_distance"("public"."sparsevec", "public"."sparsevec") TO "anon";
GRANT ALL ON FUNCTION "public"."l2_distance"("public"."sparsevec", "public"."sparsevec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."l2_distance"("public"."sparsevec", "public"."sparsevec") TO "service_role";



GRANT ALL ON FUNCTION "public"."l2_distance"("public"."vector", "public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."l2_distance"("public"."vector", "public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."l2_distance"("public"."vector", "public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."l2_distance"("public"."vector", "public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."l2_norm"("public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."l2_norm"("public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."l2_norm"("public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."l2_norm"("public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."l2_norm"("public"."sparsevec") TO "postgres";
GRANT ALL ON FUNCTION "public"."l2_norm"("public"."sparsevec") TO "anon";
GRANT ALL ON FUNCTION "public"."l2_norm"("public"."sparsevec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."l2_norm"("public"."sparsevec") TO "service_role";



GRANT ALL ON FUNCTION "public"."l2_normalize"("public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."l2_normalize"("public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."l2_normalize"("public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."l2_normalize"("public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."l2_normalize"("public"."sparsevec") TO "postgres";
GRANT ALL ON FUNCTION "public"."l2_normalize"("public"."sparsevec") TO "anon";
GRANT ALL ON FUNCTION "public"."l2_normalize"("public"."sparsevec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."l2_normalize"("public"."sparsevec") TO "service_role";



GRANT ALL ON FUNCTION "public"."l2_normalize"("public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."l2_normalize"("public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."l2_normalize"("public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."l2_normalize"("public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."set_updated_at"() TO "anon";
GRANT ALL ON FUNCTION "public"."set_updated_at"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."set_updated_at"() TO "service_role";



GRANT ALL ON FUNCTION "public"."sparsevec_cmp"("public"."sparsevec", "public"."sparsevec") TO "postgres";
GRANT ALL ON FUNCTION "public"."sparsevec_cmp"("public"."sparsevec", "public"."sparsevec") TO "anon";
GRANT ALL ON FUNCTION "public"."sparsevec_cmp"("public"."sparsevec", "public"."sparsevec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."sparsevec_cmp"("public"."sparsevec", "public"."sparsevec") TO "service_role";



GRANT ALL ON FUNCTION "public"."sparsevec_eq"("public"."sparsevec", "public"."sparsevec") TO "postgres";
GRANT ALL ON FUNCTION "public"."sparsevec_eq"("public"."sparsevec", "public"."sparsevec") TO "anon";
GRANT ALL ON FUNCTION "public"."sparsevec_eq"("public"."sparsevec", "public"."sparsevec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."sparsevec_eq"("public"."sparsevec", "public"."sparsevec") TO "service_role";



GRANT ALL ON FUNCTION "public"."sparsevec_ge"("public"."sparsevec", "public"."sparsevec") TO "postgres";
GRANT ALL ON FUNCTION "public"."sparsevec_ge"("public"."sparsevec", "public"."sparsevec") TO "anon";
GRANT ALL ON FUNCTION "public"."sparsevec_ge"("public"."sparsevec", "public"."sparsevec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."sparsevec_ge"("public"."sparsevec", "public"."sparsevec") TO "service_role";



GRANT ALL ON FUNCTION "public"."sparsevec_gt"("public"."sparsevec", "public"."sparsevec") TO "postgres";
GRANT ALL ON FUNCTION "public"."sparsevec_gt"("public"."sparsevec", "public"."sparsevec") TO "anon";
GRANT ALL ON FUNCTION "public"."sparsevec_gt"("public"."sparsevec", "public"."sparsevec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."sparsevec_gt"("public"."sparsevec", "public"."sparsevec") TO "service_role";



GRANT ALL ON FUNCTION "public"."sparsevec_l2_squared_distance"("public"."sparsevec", "public"."sparsevec") TO "postgres";
GRANT ALL ON FUNCTION "public"."sparsevec_l2_squared_distance"("public"."sparsevec", "public"."sparsevec") TO "anon";
GRANT ALL ON FUNCTION "public"."sparsevec_l2_squared_distance"("public"."sparsevec", "public"."sparsevec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."sparsevec_l2_squared_distance"("public"."sparsevec", "public"."sparsevec") TO "service_role";



GRANT ALL ON FUNCTION "public"."sparsevec_le"("public"."sparsevec", "public"."sparsevec") TO "postgres";
GRANT ALL ON FUNCTION "public"."sparsevec_le"("public"."sparsevec", "public"."sparsevec") TO "anon";
GRANT ALL ON FUNCTION "public"."sparsevec_le"("public"."sparsevec", "public"."sparsevec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."sparsevec_le"("public"."sparsevec", "public"."sparsevec") TO "service_role";



GRANT ALL ON FUNCTION "public"."sparsevec_lt"("public"."sparsevec", "public"."sparsevec") TO "postgres";
GRANT ALL ON FUNCTION "public"."sparsevec_lt"("public"."sparsevec", "public"."sparsevec") TO "anon";
GRANT ALL ON FUNCTION "public"."sparsevec_lt"("public"."sparsevec", "public"."sparsevec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."sparsevec_lt"("public"."sparsevec", "public"."sparsevec") TO "service_role";



GRANT ALL ON FUNCTION "public"."sparsevec_ne"("public"."sparsevec", "public"."sparsevec") TO "postgres";
GRANT ALL ON FUNCTION "public"."sparsevec_ne"("public"."sparsevec", "public"."sparsevec") TO "anon";
GRANT ALL ON FUNCTION "public"."sparsevec_ne"("public"."sparsevec", "public"."sparsevec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."sparsevec_ne"("public"."sparsevec", "public"."sparsevec") TO "service_role";



GRANT ALL ON FUNCTION "public"."sparsevec_negative_inner_product"("public"."sparsevec", "public"."sparsevec") TO "postgres";
GRANT ALL ON FUNCTION "public"."sparsevec_negative_inner_product"("public"."sparsevec", "public"."sparsevec") TO "anon";
GRANT ALL ON FUNCTION "public"."sparsevec_negative_inner_product"("public"."sparsevec", "public"."sparsevec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."sparsevec_negative_inner_product"("public"."sparsevec", "public"."sparsevec") TO "service_role";



GRANT ALL ON FUNCTION "public"."subvector"("public"."halfvec", integer, integer) TO "postgres";
GRANT ALL ON FUNCTION "public"."subvector"("public"."halfvec", integer, integer) TO "anon";
GRANT ALL ON FUNCTION "public"."subvector"("public"."halfvec", integer, integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."subvector"("public"."halfvec", integer, integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."subvector"("public"."vector", integer, integer) TO "postgres";
GRANT ALL ON FUNCTION "public"."subvector"("public"."vector", integer, integer) TO "anon";
GRANT ALL ON FUNCTION "public"."subvector"("public"."vector", integer, integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."subvector"("public"."vector", integer, integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_accum"(double precision[], "public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_accum"(double precision[], "public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."vector_accum"(double precision[], "public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_accum"(double precision[], "public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_add"("public"."vector", "public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_add"("public"."vector", "public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."vector_add"("public"."vector", "public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_add"("public"."vector", "public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_avg"(double precision[]) TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_avg"(double precision[]) TO "anon";
GRANT ALL ON FUNCTION "public"."vector_avg"(double precision[]) TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_avg"(double precision[]) TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_cmp"("public"."vector", "public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_cmp"("public"."vector", "public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."vector_cmp"("public"."vector", "public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_cmp"("public"."vector", "public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_combine"(double precision[], double precision[]) TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_combine"(double precision[], double precision[]) TO "anon";
GRANT ALL ON FUNCTION "public"."vector_combine"(double precision[], double precision[]) TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_combine"(double precision[], double precision[]) TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_concat"("public"."vector", "public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_concat"("public"."vector", "public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."vector_concat"("public"."vector", "public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_concat"("public"."vector", "public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_dims"("public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_dims"("public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."vector_dims"("public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_dims"("public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_dims"("public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_dims"("public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."vector_dims"("public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_dims"("public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_eq"("public"."vector", "public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_eq"("public"."vector", "public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."vector_eq"("public"."vector", "public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_eq"("public"."vector", "public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_ge"("public"."vector", "public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_ge"("public"."vector", "public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."vector_ge"("public"."vector", "public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_ge"("public"."vector", "public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_gt"("public"."vector", "public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_gt"("public"."vector", "public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."vector_gt"("public"."vector", "public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_gt"("public"."vector", "public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_l2_squared_distance"("public"."vector", "public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_l2_squared_distance"("public"."vector", "public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."vector_l2_squared_distance"("public"."vector", "public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_l2_squared_distance"("public"."vector", "public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_le"("public"."vector", "public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_le"("public"."vector", "public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."vector_le"("public"."vector", "public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_le"("public"."vector", "public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_lt"("public"."vector", "public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_lt"("public"."vector", "public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."vector_lt"("public"."vector", "public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_lt"("public"."vector", "public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_mul"("public"."vector", "public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_mul"("public"."vector", "public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."vector_mul"("public"."vector", "public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_mul"("public"."vector", "public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_ne"("public"."vector", "public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_ne"("public"."vector", "public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."vector_ne"("public"."vector", "public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_ne"("public"."vector", "public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_negative_inner_product"("public"."vector", "public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_negative_inner_product"("public"."vector", "public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."vector_negative_inner_product"("public"."vector", "public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_negative_inner_product"("public"."vector", "public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_norm"("public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_norm"("public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."vector_norm"("public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_norm"("public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_spherical_distance"("public"."vector", "public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_spherical_distance"("public"."vector", "public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."vector_spherical_distance"("public"."vector", "public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_spherical_distance"("public"."vector", "public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."vector_sub"("public"."vector", "public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."vector_sub"("public"."vector", "public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."vector_sub"("public"."vector", "public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."vector_sub"("public"."vector", "public"."vector") TO "service_role";












GRANT ALL ON FUNCTION "public"."avg"("public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."avg"("public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."avg"("public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."avg"("public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."avg"("public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."avg"("public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."avg"("public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."avg"("public"."vector") TO "service_role";



GRANT ALL ON FUNCTION "public"."sum"("public"."halfvec") TO "postgres";
GRANT ALL ON FUNCTION "public"."sum"("public"."halfvec") TO "anon";
GRANT ALL ON FUNCTION "public"."sum"("public"."halfvec") TO "authenticated";
GRANT ALL ON FUNCTION "public"."sum"("public"."halfvec") TO "service_role";



GRANT ALL ON FUNCTION "public"."sum"("public"."vector") TO "postgres";
GRANT ALL ON FUNCTION "public"."sum"("public"."vector") TO "anon";
GRANT ALL ON FUNCTION "public"."sum"("public"."vector") TO "authenticated";
GRANT ALL ON FUNCTION "public"."sum"("public"."vector") TO "service_role";









GRANT ALL ON TABLE "public"."animation_instances" TO "service_role";



GRANT ALL ON TABLE "public"."animation_templates" TO "service_role";



GRANT ALL ON TABLE "public"."generated_items" TO "service_role";



GRANT ALL ON TABLE "public"."cache_coverage" TO "service_role";



GRANT ALL ON TABLE "public"."competencies" TO "service_role";



GRANT ALL ON TABLE "public"."competency_framework_links" TO "service_role";



GRANT ALL ON TABLE "public"."content_cache" TO "service_role";



GRANT ALL ON TABLE "public"."curriculum_reference_cards" TO "service_role";



GRANT ALL ON TABLE "public"."domains" TO "service_role";



GRANT ALL ON TABLE "public"."frameworks" TO "service_role";



GRANT ALL ON TABLE "public"."learner_attempts" TO "service_role";



GRANT ALL ON TABLE "public"."learner_badges" TO "service_role";



GRANT ALL ON TABLE "public"."learner_competencies" TO "service_role";



GRANT ALL ON TABLE "public"."learner_mastery" TO "service_role";



GRANT ALL ON TABLE "public"."learner_profiles" TO "service_role";



GRANT ALL ON TABLE "public"."work_profiles" TO "service_role";



GRANT ALL ON TABLE "public"."learner_progress_summary" TO "service_role";



GRANT ALL ON TABLE "public"."learning_style_tips" TO "service_role";



GRANT ALL ON TABLE "public"."narration_cache" TO "service_role";



GRANT ALL ON TABLE "public"."praxis_learning_sessions" TO "service_role";



GRANT ALL ON TABLE "public"."roles" TO "service_role";



GRANT ALL ON TABLE "public"."seed_items" TO "service_role";



GRANT ALL ON TABLE "public"."seed_coverage" TO "service_role";



GRANT ALL ON TABLE "public"."skill_chains" TO "service_role";



GRANT ALL ON TABLE "public"."skill_domains" TO "service_role";



GRANT ALL ON TABLE "public"."skill_framework_links" TO "service_role";



GRANT ALL ON TABLE "public"."skill_prerequisites" TO "service_role";



GRANT ALL ON TABLE "public"."skill_roles" TO "service_role";



GRANT ALL ON TABLE "public"."skills" TO "service_role";



GRANT ALL ON TABLE "public"."stealth_observations" TO "service_role";









ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "service_role";































