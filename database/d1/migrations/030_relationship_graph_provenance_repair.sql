-- 030_relationship_graph_provenance_repair.sql
--
-- Production-only repair for a migration-history/schema mismatch discovered
-- during the 2026-12-10 release verification. The production D1 database has
-- already applied this migration and its journal records it as complete.
--
-- The canonical fresh-install migration 025_relationship_provenance_squareup.sql
-- adds the relationship provenance columns. Keep this follow-up migration safe
-- for fresh databases too: do not repeat ALTER TABLE ADD COLUMN statements.
-- These indexes are idempotent and also cover databases where the earlier
-- migration's partial-index statement was rolled back atomically.

CREATE INDEX IF NOT EXISTS idx_rel_from_proposal
  ON relationships(created_from_proposal_id);

CREATE INDEX IF NOT EXISTS idx_findings_missing_info
  ON due_process_findings(missing_info)
  WHERE missing_info = 1;
