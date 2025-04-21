CREATE SCHEMA IF NOT EXISTS extension;
CREATE EXTENSION IF NOT EXISTS vector SCHEMA extension;

SET search_path TO public, extension;

CREATE TABLE IF NOT EXISTS public.knowledge_base_embeddings (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    embedding vector(1024),
    chunk TEXT,
    metadata JSON
);

-- Step 5: Create a GIN index on "chunk" column for fast text search
CREATE INDEX IF NOT EXISTS idx_knowledge_base_chunk_gin
ON public.knowledge_base_embeddings
USING gin (to_tsvector('simple', chunk));

-- Step 6: Create a HNSW index on "embedding" column for vector search
CREATE INDEX IF NOT EXISTS idx_knowledge_base_embedding_hnsw
ON public.knowledge_base_embeddings
USING hnsw (embedding vector_cosine_ops);
