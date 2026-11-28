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

-- Policies for team_members
CREATE POLICY "Users can view members of their teams"
  ON team_members FOR SELECT
  USING (
    user_id = auth.uid() OR
    team_id IN (
      SELECT tm.team_id FROM team_members tm WHERE tm.user_id = auth.uid()
    )
  );

CREATE POLICY "Allow authenticated users to insert team members"
  ON team_members FOR INSERT
  WITH CHECK (auth.role() = 'authenticated');

CREATE POLICY "Admins or users can update team membership"
  ON team_members FOR UPDATE
  USING (
    user_id = auth.uid() OR
    EXISTS (
      SELECT 1 FROM team_members tm
      WHERE tm.team_id = team_members.team_id
        AND tm.user_id = auth.uid()
        AND tm.role = 'admin'
    )
  );

CREATE POLICY "Admins or users can delete team membership"
  ON team_members FOR DELETE
  USING (
    user_id = auth.uid() OR
    EXISTS (
      SELECT 1 FROM team_members tm
      WHERE tm.team_id = team_members.team_id
        AND tm.user_id = auth.uid()
        AND tm.role = 'admin'
    )
  );

-- Grant appropriate permissions
GRANT USAGE ON SCHEMA public TO anon, authenticated;
GRANT SELECT ON user_teams TO anon, authenticated;
GRANT ALL ON team_members TO anon, authenticated;
