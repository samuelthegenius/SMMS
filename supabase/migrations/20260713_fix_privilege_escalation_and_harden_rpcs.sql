-- ============================================================================
-- SECURITY FIX: Privilege escalation via client-tamperable JWT claim,
-- plus removal/hardening of legacy RPC endpoints that bypass the current
-- server-side registration flow (api/auth/register.js).
--
-- Prompted by review of a penetration-test walkthrough against production
-- (mtusmms.me). The report's headline finding (exposed Supabase publishable
-- key in the client bundle) is expected Supabase behavior, not a bug on its
-- own -- but following that same access path further surfaced real,
-- currently-exploitable issues in this schema that the report did not
-- identify. They are fixed below.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- ISSUE 1 (CRITICAL): is_admin() / is_it_admin() trust `user_metadata` from
-- the JWT. `user_metadata` (raw_user_meta_data) is directly writable by the
-- authenticated user themselves via the standard Supabase Auth API
-- (PUT /auth/v1/user with body {"data": {"role": "it_admin"}}), with no
-- server involvement. Any signed-up account -- including one an attacker
-- creates for themselves -- can set this claim and, after a token refresh,
-- pass every RLS policy and RPC gate that calls is_admin()/is_it_admin().
-- That includes full read/write on `profiles` (all users' PII), and FOR ALL
-- policies on several other tables.
--
-- Fix: read the role from `app_metadata` (raw_app_meta_data) instead.
-- app_metadata can only be written with the service-role key (i.e.
-- server-side, via supabase.auth.admin.*), never by the user's own session.
-- We keep the "read from JWT, don't query `profiles`" shape of these
-- functions deliberately -- three earlier migrations (20250425_fix_rls_
-- recursion.sql, 20250425_fix_rls_nuclear.sql, 20250514_fix_rls_recursion_
-- final.sql) show the team already hit real infinite-recursion failures
-- when these functions queried `profiles` from inside a `profiles` RLS
-- policy. This fix does not reintroduce that.
--
-- To keep `app_metadata.role` in sync with `profiles.role` (the actual
-- source of truth, protected by the enforce_profile_update_rules trigger),
-- a trigger mirrors it on every insert/role change, and a one-time backfill
-- syncs existing users.
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION is_it_admin()
RETURNS boolean AS $$
DECLARE
    jwt_role text;
BEGIN
    BEGIN
        jwt_role := current_setting('request.jwt.claims', true)::jsonb->'app_metadata'->>'role';
    EXCEPTION WHEN OTHERS THEN
        RETURN false;
    END;
    RETURN COALESCE(jwt_role = 'it_admin', false);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp;

CREATE OR REPLACE FUNCTION is_admin()
RETURNS boolean AS $$
DECLARE
    jwt_role text;
BEGIN
    BEGIN
        jwt_role := current_setting('request.jwt.claims', true)::jsonb->'app_metadata'->>'role';
    EXCEPTION WHEN OTHERS THEN
        RETURN false;
    END;
    RETURN COALESCE(jwt_role = 'it_admin', false);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp;

COMMENT ON FUNCTION is_it_admin() IS 'Checks current user role via app_metadata (server-writable only -- safe for authorization). Do not switch back to user_metadata.';
COMMENT ON FUNCTION is_admin() IS 'Backward-compatible alias for is_it_admin(). Uses app_metadata (server-writable only -- safe for authorization).';

GRANT EXECUTE ON FUNCTION is_it_admin() TO authenticated;
GRANT EXECUTE ON FUNCTION is_admin() TO authenticated;

-- Keep auth.users.raw_app_meta_data.role mirrored from profiles.role, which
-- remains the single source of truth and is itself protected from
-- self-escalation by the enforce_profile_update_rules trigger.
CREATE OR REPLACE FUNCTION sync_role_to_app_metadata()
RETURNS trigger AS $$
BEGIN
    UPDATE auth.users
    SET raw_app_meta_data = COALESCE(raw_app_meta_data, '{}'::jsonb) || jsonb_build_object('role', NEW.role)
    WHERE id = NEW.id;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, auth, pg_temp;

DROP TRIGGER IF EXISTS sync_profile_role_to_app_metadata ON profiles;
CREATE TRIGGER sync_profile_role_to_app_metadata
    AFTER INSERT OR UPDATE OF role ON profiles
    FOR EACH ROW
    EXECUTE FUNCTION sync_role_to_app_metadata();

-- One-time backfill for accounts that already existed before this fix.
UPDATE auth.users u
SET raw_app_meta_data = COALESCE(u.raw_app_meta_data, '{}'::jsonb) || jsonb_build_object('role', p.role)
FROM profiles p
WHERE u.id = p.id
  AND COALESCE(u.raw_app_meta_data->>'role', '') IS DISTINCT FROM p.role;

NOTIFY pgrst, 'reload schema';

-- ----------------------------------------------------------------------------
-- ISSUE 2 (CRITICAL): register_secure_user() is a leftover RPC from before
-- registration moved to the server-side /api/auth/register endpoint (see
-- api/auth/register.js). It is SECURITY DEFINER, granted to `authenticated`,
-- and does `INSERT ... ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role`
-- with a caller-supplied p_id and no check that p_id = auth.uid(). Any
-- authenticated user (trivial to become one -- just call
-- POST /auth/v1/signup with the public anon key) can call this directly via
-- PostgREST to create a profile row with an elevated role (manager,
-- supervisor, dean, src, team_lead) for themselves, bypassing the
-- access-code + validation logic that api/auth/register.js now enforces.
-- It is unused by the current frontend/API -- confirmed via repo-wide
-- search. Revoking it removes the bypass without touching any live code
-- path.
-- ----------------------------------------------------------------------------
REVOKE EXECUTE ON FUNCTION register_secure_user(uuid, text, text, text, text, text, text[], text) FROM PUBLIC, anon, authenticated;

-- ----------------------------------------------------------------------------
-- ISSUE 3 (HIGH): validate_access_code() is an unrestricted oracle -- it
-- returns true/false for any (role, code) pair with no rate limiting,
-- unlike register_secure_user's 3-attempts/15-min limit. Combined with the
-- publishable key (public by design) this allows unlimited brute-forcing of
-- the access codes gating privileged-role signup. Also unused by the
-- current frontend/API. Revoke rather than rely on it never having been
-- granted.
-- ----------------------------------------------------------------------------
REVOKE EXECUTE ON FUNCTION validate_access_code(text, text) FROM PUBLIC, anon, authenticated;

-- ----------------------------------------------------------------------------
-- ISSUE 4 (MEDIUM): cleanup_orphaned_auth_user() deletes rows from
-- auth.users. It has no caller-identity check of its own. Restrict to
-- service_role (used only for internal cleanup after a failed signup).
-- ----------------------------------------------------------------------------
REVOKE EXECUTE ON FUNCTION cleanup_orphaned_auth_user(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION cleanup_orphaned_auth_user(text) TO service_role;

-- ----------------------------------------------------------------------------
-- ISSUE 5 (LOW): check_rate_limit() is an internal helper used by
-- get_email_by_id() and (formerly) register_secure_user(). It doesn't need
-- to be directly callable -- SECURITY DEFINER functions that call it
-- internally are unaffected by this revoke (they run with the definer's
-- privileges). Direct access would let a caller read/manipulate rate-limit
-- counters for identifiers they don't own.
-- ----------------------------------------------------------------------------
REVOKE EXECUTE ON FUNCTION check_rate_limit(text, text, integer, integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION check_rate_limit(text, text, integer, integer) TO service_role;

-- ----------------------------------------------------------------------------
-- ISSUE 6 (MEDIUM): get_security_metrics() and get_security_events_dashboard()
-- return audit-log data (failed logins, IP addresses, user agents, severity)
-- with no internal authorization check of their own -- they were relying on
-- the frontend only rendering the security dashboard for admins. Any
-- authenticated user (student, staff, ...) could call them directly via
-- PostgREST and read the full security event log. Add an explicit
-- server-side check so this holds regardless of what the UI does.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION get_security_metrics()
RETURNS TABLE (
    total_events bigint,
    failed_logins bigint,
    suspicious_activities bigint,
    unique_ips bigint,
    active_alerts bigint
) AS $$
BEGIN
    IF NOT is_it_admin() THEN
        RAISE EXCEPTION 'Access denied' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        (SELECT COUNT(*)::bigint
         FROM security_events
         WHERE event_timestamp > NOW() - INTERVAL '24 hours') as total_events,
        (SELECT COUNT(*)::bigint
         FROM security_events
         WHERE event_type = 'login_failure'
           AND event_timestamp > NOW() - INTERVAL '24 hours') as failed_logins,
        (SELECT COUNT(*)::bigint
         FROM security_events
         WHERE severity IN ('high', 'critical')
           AND event_timestamp > NOW() - INTERVAL '24 hours') as suspicious_activities,
        (SELECT COUNT(DISTINCT ip_address)::bigint
         FROM security_events
         WHERE event_timestamp > NOW() - INTERVAL '24 hours') as unique_ips,
        (SELECT COUNT(*)::bigint
         FROM security_events
         WHERE severity IN ('high', 'critical')
           AND (resolved_at IS NULL OR resolved_at > NOW() - INTERVAL '24 hours')) as active_alerts;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp;

CREATE OR REPLACE FUNCTION get_security_events_dashboard(limit_count integer DEFAULT 20)
RETURNS TABLE (
    id uuid,
    event_type text,
    severity text,
    ip_address text,
    details jsonb,
    event_timestamp timestamptz,
    user_agent text
) AS $$
BEGIN
    IF NOT is_it_admin() THEN
        RAISE EXCEPTION 'Access denied' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        se.id,
        se.event_type,
        se.severity,
        se.ip_address,
        se.details,
        se.event_timestamp,
        se.user_agent
    FROM security_events se
    WHERE se.event_timestamp > NOW() - INTERVAL '24 hours'
    ORDER BY se.event_timestamp DESC
    LIMIT limit_count;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp;

GRANT EXECUTE ON FUNCTION get_security_metrics() TO authenticated;
GRANT EXECUTE ON FUNCTION get_security_events_dashboard(integer) TO authenticated;

-- ----------------------------------------------------------------------------
-- ISSUE 7 (LOW-MEDIUM): get_escalated_tickets() returns cross-department
-- ticket details (titles, customer feedback, reporter/technician names)
-- with no internal check either. Restrict to admin/oversight roles.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION get_escalated_tickets()
RETURNS TABLE (
    id UUID,
    title TEXT,
    rejection_count INTEGER,
    customer_feedback TEXT,
    technician_name TEXT,
    reporter_name TEXT,
    department TEXT,
    created_at TIMESTAMPTZ,
    last_updated TIMESTAMPTZ
) AS $$
DECLARE
    v_actor_role text;
BEGIN
    SELECT role INTO v_actor_role FROM profiles WHERE id = auth.uid();
    IF v_actor_role IS NULL OR v_actor_role NOT IN ('it_admin', 'manager', 'supervisor', 'dean') THEN
        RAISE EXCEPTION 'Access denied' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        t.id, t.title, t.rejection_count, t.customer_feedback,
        COALESCE(tech.full_name, 'Unassigned') as technician_name,
        COALESCE(rep.full_name, 'Unknown') as reporter_name,
        t.department, t.created_at, t.updated_at as last_updated
    FROM tickets t
    LEFT JOIN profiles tech ON t.assigned_to = tech.id
    LEFT JOIN profiles rep ON t.created_by = rep.id
    WHERE t.status = 'Escalated' OR (t.rejection_count >= 2 AND t.status != 'Resolved')
    ORDER BY t.rejection_count DESC, t.updated_at DESC;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp;

GRANT EXECUTE ON FUNCTION get_escalated_tickets() TO authenticated;

SELECT 'Privilege escalation fix + legacy RPC hardening applied' as status;
