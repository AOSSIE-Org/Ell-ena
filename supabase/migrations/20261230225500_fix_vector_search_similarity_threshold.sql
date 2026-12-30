-- Fix search_meeting_summaries_by_resp_id() ignoring similarity_threshold
-- Drop the previous 2-argument overload so calls cannot become ambiguous.
DROP FUNCTION IF EXISTS get_similar_meetings(vector(768), INT);

CREATE OR REPLACE FUNCTION get_similar_meetings(
    query_embedding vector(768),
    match_count INT DEFAULT 3,
    similarity_threshold FLOAT DEFAULT 0.0
)
RETURNS TABLE (
    meeting_id UUID,
    title TEXT,
    meeting_date TIMESTAMP WITH TIME ZONE,
    similarity FLOAT,
    summary JSONB
) AS $$
BEGIN
    RAISE LOG 'Querying meetings with a given embedding (threshold: %)', similarity_threshold;

    RETURN QUERY
    SELECT
        m.id AS meeting_id,
        m.title,
        m.meeting_date,
        1 - (m.summary_embedding <=> query_embedding) AS similarity,
        m.meeting_summary_json AS summary
    FROM meetings m
    WHERE m.summary_embedding IS NOT NULL
      AND (1 - (m.summary_embedding <=> query_embedding)) >= similarity_threshold
    ORDER BY m.summary_embedding <=> query_embedding
    LIMIT match_count;

    RAISE LOG 'get_similar_meetings completed';
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION search_meeting_summaries_by_resp_id(
    resp_id BIGINT,
    match_count INT DEFAULT 3,
    similarity_threshold FLOAT DEFAULT 0.0
)
RETURNS TABLE (
    meeting_id UUID,
    title TEXT,
    meeting_date TIMESTAMP WITH TIME ZONE,
    similarity FLOAT,
    summary JSONB
) AS $$
DECLARE
    api_response JSONB;
    query_embedding vector(768);
BEGIN
    RAISE LOG 'Starting search_meeting_summaries_by_resp_id for resp_id: %', resp_id;

    -- Step 1: Wait for response
    api_response := get_embedding_response(resp_id);
    RAISE LOG 'Embedding response received: %', api_response;

    -- Step 2: Extract vector
    query_embedding := extract_embedding(api_response);

    -- Step 3: Return similar meetings filtered by similarity_threshold
    RETURN QUERY
    SELECT * FROM get_similar_meetings(query_embedding, match_count, similarity_threshold);

    RAISE LOG 'search_meeting_summaries_by_resp_id completed';
END;
$$ LANGUAGE plpgsql;
