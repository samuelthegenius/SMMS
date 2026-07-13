-- ============================================================================
-- SECURITY FIX: Rotate role_access_codes.
--
-- Every code below has been committed to this repository in plaintext, in
-- tracked migration files pushed to the public remote
-- (github.com/samuelthegenius/SMMS), and the student/staff/technician codes
-- were additionally committed in a since-removed .env file
-- (commit da7f5a4) that is still recoverable from git history:
--
--   student=STU2026!/STUDENT2025  staff=STAFF2026!        manager=MGR2026!
--   supervisor=SUP2026!           team_lead=LEAD2026!      technician=TECH2026!
--   it_admin=ITADMIN2026!         src=SRC2026!             porter=PORT2026!
--   dean=DEAN2026!                facility_manager=FAC2026!
--   maintenance_supervisor=SUPER2026!
--
-- Anyone who has ever viewed this repository can self-register as any role
-- except it_admin (which api/auth/register.js separately blocks at the
-- application layer) via the legitimate public signup flow, with no
-- brute-forcing required. Rate-limiting the code check (already done
-- elsewhere in this fix) does not help if the code is simply known.
--
-- These new codes are generated server-side at migration run time and are
-- deliberately NOT written into this file, so this migration itself is safe
-- to commit and push. After running it, retrieve the new codes from inside
-- Supabase (SQL editor or table editor -- NOT a file that will be
-- committed):
--
--   SELECT role, code FROM role_access_codes ORDER BY role;
--
-- Distribute them to real staff/technicians/etc. out of band (e.g. email,
-- printed handout) -- never via a source-controlled file again.
-- ============================================================================

UPDATE role_access_codes
SET code = upper(left(replace(gen_random_uuid()::text, '-', ''), 10))
WHERE role IN (
    'student', 'staff', 'manager', 'supervisor', 'team_lead', 'technician',
    'it_admin', 'src', 'porter', 'dean', 'facility_manager', 'maintenance_supervisor'
);

SELECT 'Access codes rotated. Run: SELECT role, code FROM role_access_codes ORDER BY role; in the Supabase SQL editor to retrieve them.' as status;
