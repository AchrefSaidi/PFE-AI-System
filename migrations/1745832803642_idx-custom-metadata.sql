CREATE INDEX IF NOT EXISTS idx_knowledge_base_metadata_gin
ON public.knowledge_base_embeddings
USING gin (metadata);
