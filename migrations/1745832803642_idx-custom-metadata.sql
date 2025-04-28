CREATE INDEX IF NOT EXISTS idx_knowledge_base_custom_metadata_gin
ON public.knowledge_base_embeddings
USING gin (custom_metadata);
