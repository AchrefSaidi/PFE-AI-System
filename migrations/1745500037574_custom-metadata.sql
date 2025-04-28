ALTER TABLE public.knowledge_base_embeddings
ADD COLUMN custom_metadata JSONB,
ADD COLUMN agent_type TEXT GENERATED ALWAYS AS (custom_metadata->>'agent_type') STORED,
ADD COLUMN region TEXT GENERATED ALWAYS AS (custom_metadata->>'region') STORED,
ADD COLUMN crop_type TEXT GENERATED ALWAYS AS (custom_metadata->>'crop_type') STORED,
ADD COLUMN document_type TEXT GENERATED ALWAYS AS (custom_metadata->>'document_type') STORED,
ADD COLUMN topic TEXT GENERATED ALWAYS AS (custom_metadata->>'topic') STORED,
ADD COLUMN certification TEXT GENERATED ALWAYS AS (custom_metadata->>'certification') STORED,
ADD COLUMN lang TEXT GENERATED ALWAYS AS (custom_metadata->>'language') STORED;

CREATE INDEX IF NOT EXISTS idx_knowledge_base_custom_metadata_gin
ON public.knowledge_base_embeddings
USING gin (custom_metadata);


