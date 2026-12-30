-- Create team_members table for many-to-many relationship between users and teams
CREATE TABLE IF NOT EXISTS team_members (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  team_id UUID NOT NULL REFERENCES teams(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role TEXT NOT NULL CHECK (role IN ('admin', 'member')),
  created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
  UNIQUE(team_id, user_id)
);

-- Indexes for fast lookups
CREATE INDEX IF NOT EXISTS idx_team_members_team_id ON team_members(team_id);
CREATE INDEX IF NOT EXISTS idx_team_members_user_id ON team_members(user_id);

-- Backfill existing team memberships from users table
INSERT INTO team_members (team_id, user_id, role)
SELECT team_id, id, role
FROM users
WHERE team_id IS NOT NULL
ON CONFLICT (team_id, user_id) DO NOTHING;

-- Enable Row Level Security
ALTER TABLE team_members ENABLE ROW LEVEL SECURITY;

-- Update user_teams view so existing queries and RLS policies resolve all memberships
CREATE OR REPLACE VIEW user_teams AS
SELECT user_id AS id, team_id FROM team_members;

-- Non-recursive SECURITY DEFINER helpers for RLS policies
CREATE OR REPLACE FUNCTION public.is_team_member(check_team_id UUID, check_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.team_members
    WHERE team_id = check_team_id AND user_id = check_user_id
  );
$$;

CREATE OR REPLACE FUNCTION public.is_team_admin(check_team_id UUID, check_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.team_members
    WHERE team_id = check_team_id AND user_id = check_user_id AND role = 'admin'
  );
$$;

REVOKE ALL ON FUNCTION public.is_team_member(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_team_member(UUID, UUID) TO authenticated;
REVOKE ALL ON FUNCTION public.is_team_admin(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_team_admin(UUID, UUID) TO authenticated;

-- Atomic RPC for joining a team by validated team_code
CREATE OR REPLACE FUNCTION public.join_team_by_code(
  p_team_code TEXT,
  p_full_name TEXT DEFAULT NULL,
  p_email TEXT DEFAULT NULL,
  p_google_refresh_token TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_user_id UUID := auth.uid();
  v_team_id UUID;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  SELECT id INTO v_team_id
  FROM public.teams
  WHERE team_code = p_team_code
  LIMIT 1;

  IF v_team_id IS NULL THEN
    RAISE EXCEPTION 'Invalid team code';
  END IF;

  INSERT INTO public.users (id, full_name, email, team_id, role, google_refresh_token)
  VALUES (
    v_user_id,
    COALESCE(p_full_name, ''),
    COALESCE(p_email, ''),
    v_team_id,
    'member',
    p_google_refresh_token
  )
  ON CONFLICT (id) DO UPDATE SET
    team_id = EXCLUDED.team_id,
    role = 'member',
    full_name = COALESCE(NULLIF(p_full_name, ''), public.users.full_name),
    email = COALESCE(NULLIF(p_email, ''), public.users.email),
    google_refresh_token = COALESCE(p_google_refresh_token, public.users.google_refresh_token),
    updated_at = NOW();

  INSERT INTO public.team_members (team_id, user_id, role)
  VALUES (v_team_id, v_user_id, 'member')
  ON CONFLICT (team_id, user_id) DO NOTHING;

  RETURN v_team_id;
END;
$$;

REVOKE ALL ON FUNCTION public.join_team_by_code(TEXT, TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.join_team_by_code(TEXT, TEXT, TEXT, TEXT) TO authenticated;

-- Policies for team_members
DROP POLICY IF EXISTS "Users can view members of their teams" ON team_members;
CREATE POLICY "Users can view members of their teams"
  ON team_members FOR SELECT
  USING (
    user_id = auth.uid() OR
    public.is_team_member(team_id, auth.uid())
  );

DROP POLICY IF EXISTS "Allow authenticated users to insert team members" ON team_members;
DROP POLICY IF EXISTS "Admins or team creators can insert team members" ON team_members;
CREATE POLICY "Admins or team creators can insert team members"
  ON team_members FOR INSERT
  WITH CHECK (
    public.is_team_admin(team_id, auth.uid())
    OR (
      user_id = auth.uid()
      AND role = 'admin'
      AND EXISTS (
        SELECT 1 FROM public.teams t
        WHERE t.id = team_id AND t.created_by = auth.uid()
      )
    )
  );

DROP POLICY IF EXISTS "Admins or users can update team membership" ON team_members;
DROP POLICY IF EXISTS "Only team admins can update team membership" ON team_members;
CREATE POLICY "Only team admins can update team membership"
  ON team_members FOR UPDATE
  USING (public.is_team_admin(team_id, auth.uid()))
  WITH CHECK (public.is_team_admin(team_id, auth.uid()));

DROP POLICY IF EXISTS "Admins or users can delete team membership" ON team_members;
CREATE POLICY "Admins or users can delete team membership"
  ON team_members FOR DELETE
  USING (
    user_id = auth.uid() OR
    public.is_team_admin(team_id, auth.uid())
  );

-- Allow viewing profiles of any member sharing a team, even when their active team differs
DROP POLICY IF EXISTS "Users can view team members" ON users;
CREATE POLICY "Users can view team members"
  ON users FOR SELECT
  USING (
    id = auth.uid() OR
    EXISTS (
      SELECT 1 FROM public.team_members tm
      WHERE tm.user_id = users.id
        AND public.is_team_member(tm.team_id, auth.uid())
    )
  );

-- Grant appropriate permissions
GRANT USAGE ON SCHEMA public TO anon, authenticated;
GRANT SELECT ON user_teams TO anon, authenticated;
GRANT ALL ON team_members TO anon, authenticated;
