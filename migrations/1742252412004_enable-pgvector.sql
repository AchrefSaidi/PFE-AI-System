CREATE SCHEMA IF NOT EXISTS extension;
CREATE EXTENSION IF NOT EXISTS vector SCHEMA extension;

SET search_path TO public, extension;

CREATE TABLE IF NOT EXISTS public.knowledge_base_embeddings (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    embedding vector(1024),
    chunk TEXT,
    metadata JSON
)
