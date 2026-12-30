-- Enable required extensions if not already enabled
CREATE EXTENSION IF NOT EXISTS pg_net;
CREATE EXTENSION IF NOT EXISTS pg_cron;

-- Function to start bots
CREATE OR REPLACE FUNCTION start_meeting_bot()
RETURNS void AS $$
DECLARE
  meeting_record RECORD;
  v_project_url TEXT;
  v_anon_key TEXT;
BEGIN
  SELECT decrypted_secret INTO v_project_url
  FROM vault.decrypted_secrets
  WHERE name = 'supabase_project_url'
  LIMIT 1;

  SELECT decrypted_secret INTO v_anon_key
  FROM vault.decrypted_secrets
  WHERE name = 'supabase_anon_key'
  LIMIT 1;

  IF v_project_url IS NULL OR v_anon_key IS NULL THEN
    RAISE EXCEPTION 'Missing Vault secrets: supabase_project_url and/or supabase_anon_key';
  END IF;

  FOR meeting_record IN
    SELECT id, meeting_url
    FROM meetings
    WHERE 
      meeting_url LIKE '%meet.google.com%' AND
      meeting_date <= NOW() + INTERVAL '5 minutes' AND
      meeting_date > NOW() - INTERVAL '5 minutes' AND
      bot_started_at IS NULL
  LOOP
    PERFORM net.http_post(
      url := rtrim(v_project_url, '/') || '/functions/v1/start-bot',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'Authorization', 'Bearer ' || v_anon_key
      ),
      body := jsonb_build_object(
        'meeting_url', meeting_record.meeting_url,
        'meeting_id', meeting_record.id
      )
    );
  END LOOP;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Function to fetch transcripts
CREATE OR REPLACE FUNCTION fetch_meeting_transcript()
RETURNS void AS $$
DECLARE
  meeting_record RECORD;
  v_project_url TEXT;
  v_anon_key TEXT;
BEGIN
  SELECT decrypted_secret INTO v_project_url
  FROM vault.decrypted_secrets
  WHERE name = 'supabase_project_url'
  LIMIT 1;

  SELECT decrypted_secret INTO v_anon_key
  FROM vault.decrypted_secrets
  WHERE name = 'supabase_anon_key'
  LIMIT 1;

  IF v_project_url IS NULL OR v_anon_key IS NULL THEN
    RAISE EXCEPTION 'Missing Vault secrets: supabase_project_url and/or supabase_anon_key';
  END IF;

  FOR meeting_record IN
    SELECT id, meeting_url
    FROM meetings
    WHERE 
      meeting_url LIKE '%meet.google.com%' AND
      meeting_date + ((COALESCE(duration_minutes, 60)) * INTERVAL '1 minute') <= NOW() AND
      bot_started_at IS NOT NULL AND
      transcription_attempted_at IS NULL
  LOOP
    PERFORM net.http_post(
      url := rtrim(v_project_url, '/') || '/functions/v1/fetch-transcript',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'Authorization', 'Bearer ' || v_anon_key
      ),
      body := jsonb_build_object(
        'meeting_url', meeting_record.meeting_url,
        'meeting_id', meeting_record.id
      )
    );
  END LOOP;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DO $$
BEGIN
  PERFORM cron.unschedule('start-bot');
  PERFORM cron.schedule('start-bot', '* * * * *', 'SELECT start_meeting_bot()');

  PERFORM cron.unschedule('fetch-transcript');
  PERFORM cron.schedule('fetch-transcript', '* * * * *', 'SELECT fetch_meeting_transcript()');
END $$;
