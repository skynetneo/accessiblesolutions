-- Existing rows require a separate provenance review before constraint validation.
ALTER TABLE public.generated_items
    ALTER COLUMN status SET DEFAULT 'draft',
    ALTER COLUMN cacheable SET DEFAULT false;

ALTER TABLE public.generated_items
    ADD CONSTRAINT generated_items_validated_provenance_check
    CHECK (
        status IS DISTINCT FROM 'validated'
        OR (
            validation_score IS NOT NULL
            AND validation_score BETWEEN 0 AND 1
            AND btrim(coalesce(generator_model, '')) <> ''
            AND btrim(coalesce(validator_model, '')) <> ''
        )
    ) NOT VALID,
    ADD CONSTRAINT generated_items_cacheable_status_check
    CHECK (cacheable IS DISTINCT FROM true OR status IS NOT DISTINCT FROM 'validated')
    NOT VALID;
