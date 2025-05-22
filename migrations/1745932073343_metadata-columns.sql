ALTER TABLE public.knowledge_base_embeddings
ADD COLUMN agent_type TEXT,
ADD COLUMN region TEXT,
ADD COLUMN crop_type TEXT,
ADD COLUMN document_type TEXT,
ADD COLUMN topic TEXT,
ADD COLUMN certification TEXT,
ADD COLUMN language TEXT,
ADD COLUMN originalFileName TEXT,
ADD COLUMN uploadedAt TEXT;
