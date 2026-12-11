-- FairProcess D1 schema-only baseline.

-- Generated from the reviewed production schema plus migration 030.

-- Contains DDL only; no users, cases, evidence, records, credentials, or secrets.

PRAGMA foreign_keys=OFF;

CREATE TABLE agent_definitions (
  id TEXT PRIMARY KEY,                    -- e.g. "agent.timeline_anomaly.v1"
  name TEXT NOT NULL,                     -- human-readable name
  agent_type TEXT NOT NULL,               -- timeline_anomaly | statute_matcher | evidence_extractor | authority_mapper
  version TEXT NOT NULL,                  -- semantic version
  capabilities TEXT NOT NULL DEFAULT '[]', -- JSON array of capability strings
  model_version TEXT,                     -- LLM model used (e.g. "claude-sonnet-4-20250514")
  description TEXT,
  created_at TEXT DEFAULT (datetime('now')),
  updated_at TEXT DEFAULT (datetime('now')),
  UNIQUE (agent_type, version)
);

CREATE TABLE agent_feedback (
  id TEXT PRIMARY KEY,
  proposal_id TEXT NOT NULL REFERENCES agent_proposals(id),
  agent_id TEXT NOT NULL,                  -- which agent produced the proposal
  proposal_type TEXT NOT NULL,             -- what kind of proposal
  confidence REAL,                         -- agent's confidence at time of review

  reviewer_action TEXT NOT NULL,           -- accepted | rejected
  reviewer_id TEXT NOT NULL,               -- user_id
  reviewer_role TEXT,                      -- admin | attorney | reviewer
  review_reason TEXT,                      -- why

  created_at TEXT DEFAULT (datetime('now')),

  FOREIGN KEY (proposal_id) REFERENCES agent_proposals(id)
);

CREATE TABLE agent_proposals (
  id TEXT PRIMARY KEY,
  agent_run_id TEXT NOT NULL REFERENCES agent_runs(id),
  case_id TEXT NOT NULL REFERENCES projects(id),
  organization_id TEXT NOT NULL,

  -- Agent identification (denormalized)
  agent_id TEXT NOT NULL,
  agent_version TEXT NOT NULL,
  model_version TEXT,

  -- Proposal classification
  proposal_type TEXT NOT NULL,
    -- relationship_proposal | observation | procedural_check | missing_info

  -- ── For relationship_proposal ──
  source_type TEXT,                        -- finding | evidence | property | case
  source_id TEXT,
  target_type TEXT,                        -- statute | official | department | authority
  target_id TEXT,
  relationship_type TEXT,                  -- mandated_by | references | jurisdiction_of

  -- ── For observation ──
  observation_type TEXT,                    -- timeline_gap | sequence_anomaly | missing_notice | deadline_passed | authority_gap | evidence_gap
  description TEXT,
  severity TEXT,                           -- info | warning | critical
  related_entity_type TEXT,
  related_entity_id TEXT,

  -- ── For procedural_check ──
  requirement TEXT,
  check_status TEXT,                       -- met | unclear | missing | not_applicable
  check_detail TEXT,

  -- ── For missing_info ──
  info_type TEXT,                           -- document | date | party | authority | other
  importance TEXT,                           -- critical | recommended | optional

  -- ── Provenance ──
  confidence REAL,                          -- 0.0 to 1.0
  evidence_ids TEXT,                        -- JSON array of evidence IDs
  reasoning_trace TEXT,                     -- human-readable reasoning

  -- ── Lifecycle ──
  status TEXT DEFAULT 'pending',            -- pending | accepted | rejected | superseded

  -- ── Review ──
  reviewed_by TEXT,                         -- user_id
  reviewed_by_type TEXT,                    -- human
  reviewed_at TEXT,
  review_reason TEXT,                       -- why accepted/rejected

  -- ── Supersession ──
  superseded_by TEXT REFERENCES agent_proposals(id),

  created_at TEXT DEFAULT (datetime('now')),

  FOREIGN KEY (case_id) REFERENCES projects(id),
  FOREIGN KEY (organization_id) REFERENCES organizations(id),
  FOREIGN KEY (agent_run_id) REFERENCES agent_runs(id)
);

CREATE TABLE agent_runs (
  id TEXT PRIMARY KEY,
  agent_definition_id TEXT NOT NULL REFERENCES agent_definitions(id),
  case_id TEXT NOT NULL REFERENCES projects(id),
  organization_id TEXT NOT NULL,

  -- Agent identification (denormalized for audit queries)
  agent_id TEXT NOT NULL,                 -- same as agent_definition_id
  agent_version TEXT NOT NULL,
  model_version TEXT,

  -- Execution metadata
  input_snapshot_hash TEXT,               -- SHA256 of input snapshot JSON
  input_snapshot TEXT,                   -- JSON: graph snapshot the agent received
  started_at TEXT DEFAULT (datetime('now')),
  completed_at TEXT,
  status TEXT DEFAULT 'running',          -- running | completed | failed
  proposal_count INTEGER DEFAULT 0,
  error_message TEXT,

  FOREIGN KEY (case_id) REFERENCES projects(id),
  FOREIGN KEY (organization_id) REFERENCES organizations(id)
);

CREATE TABLE ai_agent_permissions (
  id TEXT PRIMARY KEY,
  agent_id TEXT NOT NULL REFERENCES ai_agents(id) ON DELETE CASCADE,
  permission_id TEXT NOT NULL REFERENCES permissions(id) ON DELETE CASCADE,
  created_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE ai_agents (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  agent_type TEXT NOT NULL,
  description TEXT,
  organization_id TEXT REFERENCES organizations(id),
  status TEXT NOT NULL DEFAULT 'registered',
  allowed_data_sources TEXT,
  allowed_actions TEXT,
  rate_limit_per_min INTEGER DEFAULT 60,
  rate_limit_per_hour INTEGER DEFAULT 1000,
  max_concurrent INTEGER DEFAULT 1,
  api_key_hash TEXT,
  last_active_at TEXT,
  created_at TEXT DEFAULT (datetime('now')),
  updated_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE ai_usage_provenance (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  provider TEXT NOT NULL,
  model TEXT,
  credential_scope TEXT NOT NULL CHECK (credential_scope IN ('user', 'organization', 'platform')),
  operation TEXT NOT NULL,
  resource_type TEXT,
  resource_id TEXT,
  populated_paths_json TEXT NOT NULL DEFAULT '[]',
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE api_keys (
  id TEXT PRIMARY KEY,
  organization_id TEXT REFERENCES organizations(id),
  user_id TEXT,
  name TEXT NOT NULL,
  key_prefix TEXT NOT NULL,
  key_hash TEXT NOT NULL,
  scopes TEXT,
  expires_at TEXT,
  last_used_at TEXT,
  is_revoked INTEGER DEFAULT 0,
  revoked_at TEXT,
  created_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE audit_logs (
  id TEXT PRIMARY KEY,
  organization_id TEXT REFERENCES organizations(id),
  case_id TEXT REFERENCES cases(id),
  actor_type TEXT NOT NULL,
  actor_id TEXT,
  actor_name TEXT,
  action TEXT NOT NULL,
  resource_type TEXT,
  resource_id TEXT,
  resource_name TEXT,
  details TEXT,
  ip_address TEXT,
  user_agent TEXT,
  created_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE authorities (
  id TEXT PRIMARY KEY,
  entity_type TEXT NOT NULL,
  name TEXT NOT NULL,
  role_title TEXT,
  jurisdiction_level TEXT NOT NULL,
  jurisdiction_scope TEXT NOT NULL,
  case_types TEXT NOT NULL DEFAULT '[]',
  parent_authority_id TEXT REFERENCES authorities(id),
  description TEXT,
  created_at TEXT DEFAULT (datetime('now')),
  updated_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE bootstrap_config (
  id TEXT PRIMARY KEY DEFAULT 'singleton',
  token_hash TEXT,
  used_at TEXT,
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE building_permits (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id),
  permit_number TEXT,
  permit_type TEXT,
  permit_status TEXT NOT NULL DEFAULT 'pending',
  description TEXT,
  valuation REAL,
  sqft REAL,
  issued_date TEXT,
  expired_date TEXT,
  finalized_date TEXT,
  assigned_inspector TEXT,
  inspections_count INTEGER DEFAULT 0,
  last_inspection_date TEXT,
  last_inspection_result TEXT,
  notes TEXT,
  created_at TEXT DEFAULT (datetime('now')),
  updated_at TEXT DEFAULT (datetime('now'))
, organization_id TEXT);

CREATE TABLE case_assistant_messages (
  id              TEXT PRIMARY KEY,
  project_id      TEXT NOT NULL REFERENCES projects(id),
  organization_id TEXT NOT NULL,
  role            TEXT NOT NULL,
  content         TEXT NOT NULL,
  created_at      TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE case_assistant_pending_actions (
  id              TEXT PRIMARY KEY,
  project_id      TEXT NOT NULL REFERENCES projects(id),
  organization_id TEXT NOT NULL,
  tool_use_id     TEXT NOT NULL,
  tool_name       TEXT NOT NULL,
  tool_input      TEXT NOT NULL,
  preview         TEXT NOT NULL,
  status          TEXT NOT NULL DEFAULT 'pending',
  resolved_by     TEXT,
  created_at      TEXT NOT NULL DEFAULT (datetime('now')),
  resolved_at     TEXT
);

CREATE TABLE case_communications (
  id TEXT PRIMARY KEY,
  case_id TEXT NOT NULL REFERENCES cases(id) ON DELETE CASCADE,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,

  purpose TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'draft',
  mail_class TEXT NOT NULL DEFAULT 'certified',

  source_document_id TEXT,
  provider TEXT,
  provider_job_id TEXT,
  idempotency_key TEXT NOT NULL,

  recipient_name TEXT NOT NULL,
  recipient_company TEXT,
  recipient_address1 TEXT NOT NULL,
  recipient_address2 TEXT,
  recipient_city TEXT NOT NULL,
  recipient_state TEXT NOT NULL,
  recipient_postal_code TEXT NOT NULL,
  recipient_country TEXT NOT NULL DEFAULT 'US',

  matter_reference TEXT,
  tracking_number TEXT,
  proof_url TEXT,
  error_code TEXT,
  error_message TEXT,
  metadata TEXT,

  created_at TEXT NOT NULL DEFAULT (datetime('now')),
  submitted_at TEXT,
  accepted_at TEXT,
  delivered_at TEXT,
  updated_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE case_projects (
  id TEXT PRIMARY KEY,
  case_id TEXT NOT NULL REFERENCES cases(id) ON DELETE CASCADE,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  role TEXT DEFAULT 'primary',
  linked_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE cases (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  case_number TEXT,
  case_type TEXT NOT NULL DEFAULT 'code_enforcement',
  status TEXT NOT NULL DEFAULT 'open',
  priority TEXT DEFAULT 'normal',
  description TEXT,
  assigned_to TEXT,
  due_date TEXT,
  opened_at TEXT DEFAULT (datetime('now')),
  closed_at TEXT,
  updated_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE code_enforcement_cases (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id),
  case_number TEXT,
  violation_type TEXT,
  violation_description TEXT,
  severity TEXT NOT NULL DEFAULT 'moderate',
  status TEXT NOT NULL DEFAULT 'open',
  notice_served_date TEXT,
  notice_method TEXT,
  notice_period_days INTEGER,
  compliance_deadline TEXT,
  abatement_date TEXT,
  abatement_cost REAL,
  lien_filed INTEGER DEFAULT 0,
  hearing_date TEXT,
  hearing_type TEXT,
  appeal_filed INTEGER DEFAULT 0,
  appeal_date TEXT,
  outcome TEXT,
  notes TEXT,
  created_at TEXT DEFAULT (datetime('now')),
  updated_at TEXT DEFAULT (datetime('now'))
, organization_id TEXT);

CREATE TABLE "d1_migrations"(
		id         INTEGER PRIMARY KEY AUTOINCREMENT,
		name       TEXT UNIQUE,
		applied_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP NOT NULL
);

CREATE TABLE due_process_findings (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id),
  rule TEXT NOT NULL,
  rule_name TEXT,
  severity TEXT NOT NULL DEFAULT 'warning',
  status TEXT NOT NULL DEFAULT 'open',
  detail TEXT,
  evidence_id TEXT REFERENCES evidence(id),
  missing_info INTEGER DEFAULT 0,
  created_at TEXT DEFAULT (datetime('now'))
, jurisdiction_id TEXT, finding_fingerprint TEXT, organization_id TEXT, reviewed_by TEXT, reviewed_at TEXT, generated_by_agent TEXT, agent_version TEXT, rule_status TEXT, citation TEXT, source_url TEXT, authority TEXT, policy_pack TEXT, policy_version TEXT, provisional INTEGER DEFAULT 1, recommended_action TEXT);

CREATE TABLE event_types (
  id TEXT PRIMARY KEY,
  code TEXT NOT NULL UNIQUE,
  category TEXT NOT NULL,
  label TEXT NOT NULL,
  description TEXT,
  is_timeline_visible INTEGER DEFAULT 1,
  is_notification_worthy INTEGER DEFAULT 0,
  is_audit_worthy INTEGER DEFAULT 1,
  default_severity TEXT DEFAULT 'info',
  icon TEXT
);

CREATE TABLE events (
  id TEXT PRIMARY KEY,
  case_id TEXT NOT NULL,
  event_type TEXT NOT NULL,
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  actor_type TEXT NOT NULL DEFAULT 'system',
  actor_id TEXT,
  actor_name TEXT,
  severity TEXT DEFAULT 'info',
  title TEXT,
  description TEXT,
  payload TEXT,
  created_at TEXT DEFAULT (datetime('now'))
, event_date TEXT, source_system TEXT, source_record_id TEXT, effective_date TEXT, jurisdiction_id TEXT, resource_organization_id TEXT, agent_version TEXT);

CREATE TABLE evidence (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id),
  source TEXT NOT NULL DEFAULT 'manual',
  doc_type TEXT,
  title TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'raw',
  extracted_text TEXT,
  ai_summary TEXT,
  r2_key TEXT,
  created_at TEXT DEFAULT (datetime('now'))
, organization_id TEXT, uploaded_by TEXT, sha256_hash TEXT, content_type TEXT, original_filename TEXT, uploaded_at TEXT, withdrawn INTEGER NOT NULL DEFAULT 0, withdrawn_at TEXT, withdrawn_by TEXT, case_id TEXT, response_draft_id TEXT, mime_type TEXT, file_size INTEGER, generated_at TEXT, expanded INTEGER NOT NULL DEFAULT 0, expanded_at TEXT, source_zip_evidence_id TEXT REFERENCES evidence(id), zip_entry_path TEXT);

CREATE TABLE features (
  id TEXT PRIMARY KEY,
  code TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  description TEXT,
  category TEXT NOT NULL DEFAULT 'platform',
  is_default INTEGER DEFAULT 0,
  is_pilot INTEGER DEFAULT 0,
  created_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE generated_briefs (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  organization_id TEXT NOT NULL,
  brief_type TEXT NOT NULL,
  title TEXT NOT NULL,
  content TEXT NOT NULL,
  word_count INTEGER NOT NULL DEFAULT 0,
  finding_count INTEGER NOT NULL DEFAULT 0,
  citation_count INTEGER NOT NULL DEFAULT 0,
  generated_at TEXT NOT NULL DEFAULT (datetime('now')),
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE "mailmypdf_webhook_events" (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  provider_event_id TEXT NOT NULL,
  event_type TEXT NOT NULL,
  communication_id TEXT,
  received_at TEXT NOT NULL DEFAULT (datetime('now')),
  payload TEXT NOT NULL
);

CREATE TABLE notice_responses (
  id TEXT PRIMARY KEY,
  case_id TEXT NOT NULL REFERENCES cases(id) ON DELETE CASCADE,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  notice_type TEXT NOT NULL DEFAULT 'other',
  agency_name TEXT,
  notice_title TEXT,
  reference_number TEXT,
  received_date TEXT,
  response_deadline TEXT,
  recipient_name TEXT,
  recipient_address1 TEXT,
  recipient_address2 TEXT,
  recipient_city TEXT,
  recipient_state TEXT,
  recipient_postal_code TEXT,
  notice_text TEXT,
  r2_key TEXT,
  original_filename TEXT,
  content_type TEXT,
  sha256_hash TEXT,
  analysis_json TEXT,
  analysis_status TEXT NOT NULL DEFAULT 'pending',
  response_status TEXT NOT NULL DEFAULT 'not_started',
  created_by TEXT,
  created_at TEXT NOT NULL DEFAULT (datetime('now')),
  updated_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE notifications (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  organization_id TEXT REFERENCES organizations(id),
  case_id TEXT REFERENCES cases(id),
  category TEXT NOT NULL,
  title TEXT NOT NULL,
  message TEXT,
  is_read INTEGER DEFAULT 0,
  action_url TEXT,
  metadata TEXT,
  created_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE organization_ai_settings (
  organization_id TEXT PRIMARY KEY REFERENCES organizations(id) ON DELETE CASCADE,




  provider TEXT NOT NULL DEFAULT 'anthropic',



  model TEXT,

  encrypted_key TEXT,
  key_last4 TEXT,

  updated_by TEXT NOT NULL,
  updated_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE organization_features (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  feature_id TEXT NOT NULL REFERENCES features(id) ON DELETE CASCADE,
  enabled_at TEXT DEFAULT (datetime('now')),
  enabled_by TEXT,
  metadata TEXT
);

CREATE TABLE organization_members (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL,
  role TEXT NOT NULL DEFAULT 'viewer',
  status TEXT NOT NULL DEFAULT 'active',
  invited_by TEXT,
  invited_at TEXT,
  joined_at TEXT DEFAULT (datetime('now')),
  updated_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE organizations (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  slug TEXT NOT NULL UNIQUE,
  org_type TEXT NOT NULL DEFAULT 'individual',
  status TEXT NOT NULL DEFAULT 'active',
  parent_org_id TEXT REFERENCES organizations(id),
  metadata TEXT,
  created_at TEXT DEFAULT (datetime('now')),
  updated_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE permissions (
  id TEXT PRIMARY KEY,
  code TEXT NOT NULL UNIQUE,
  category TEXT NOT NULL,
  description TEXT,
  created_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE project_connectors (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id),
  organization_id TEXT,
  name TEXT NOT NULL,
  type TEXT NOT NULL DEFAULT 'data_source',
  status TEXT NOT NULL DEFAULT 'pending',
  description TEXT,
  last_sync TEXT,
  endpoint TEXT,
  config TEXT,
  created_at TEXT DEFAULT (datetime('now')),
  updated_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE project_members (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id),
  organization_id TEXT,
  name TEXT,
  email TEXT NOT NULL,
  role TEXT NOT NULL DEFAULT 'viewer',
  added_at TEXT DEFAULT (datetime('now')),
  updated_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE project_settings (
  project_id TEXT PRIMARY KEY REFERENCES projects(id),
  organization_id TEXT,
  settings_json TEXT NOT NULL DEFAULT '{}',
  updated_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE projects (
  id TEXT PRIMARY KEY,
  property_id TEXT NOT NULL REFERENCES properties(id),
  name TEXT NOT NULL,
  case_type TEXT NOT NULL DEFAULT 'code_enforcement',
  department TEXT,
  status TEXT NOT NULL DEFAULT 'open',
  due_process_score INTEGER,
  opened_at TEXT DEFAULT (datetime('now')),
  closed_at TEXT,
  updated_at TEXT DEFAULT (datetime('now'))
, organization_id TEXT);

CREATE TABLE properties (
  id TEXT PRIMARY KEY,
  apn TEXT NOT NULL,
  address TEXT,
  city TEXT,
  zoning TEXT,
  acres REAL,
  legal_desc TEXT,
  centroid_lng REAL,
  centroid_lat REAL,
  geom_geojson TEXT,
  created_at TEXT DEFAULT (datetime('now')),
  updated_at TEXT DEFAULT (datetime('now'))
, county TEXT);

CREATE TABLE property_enrichment_candidates (
  id TEXT PRIMARY KEY,
  property_id TEXT NOT NULL REFERENCES properties(id) ON DELETE CASCADE,
  field_name TEXT NOT NULL,
  value TEXT NOT NULL,
  source TEXT NOT NULL,
  source_url TEXT,
  confidence REAL NOT NULL DEFAULT 0.5,
  source_date TEXT,
  metadata_json TEXT,
  created_at TEXT NOT NULL DEFAULT (datetime('now')),
  updated_at TEXT NOT NULL DEFAULT (datetime('now')),
  UNIQUE(property_id, field_name, value, source)
);

CREATE TABLE property_intelligence (
  id TEXT PRIMARY KEY,
  property_id TEXT NOT NULL REFERENCES properties(id),
  apn TEXT,
  zoning TEXT,
  general_plan TEXT,
  acres REAL,
  coastal_zone TEXT,
  flood_zone TEXT,
  fire_responsibility TEXT,
  legal_description TEXT,
  raw_data TEXT,
  fetched_at TEXT DEFAULT (datetime('now'))
, year_built TEXT, coastal_zone_details TEXT, flood_zone_code TEXT, flood_firm_panel TEXT, fire_hazard_severity TEXT, tsunami_hazard TEXT, earthquake_fault_zone TEXT, liquefaction_zone TEXT, landslide_risk TEXT, sea_level_rise TEXT, airport_compatibility TEXT, jurisdiction TEXT, supervisor_district TEXT, school_district TEXT, fire_district TEXT, adu_eligibility TEXT, williamson_act TEXT, wetlands TEXT, streamside_management TEXT, recon_status TEXT, recon_completed_at TEXT);

CREATE TABLE rate_limit_log (
  id TEXT PRIMARY KEY,
  key TEXT NOT NULL,
  endpoint TEXT NOT NULL,
  ip_hash TEXT NOT NULL,
  created_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE recorder_records (
  id            TEXT PRIMARY KEY,
  project_id    TEXT NOT NULL REFERENCES projects(id),
  document_number TEXT,
  document_type TEXT NOT NULL,
  recording_date TEXT,
  parties       TEXT,
  legal_description TEXT,
  document_summary TEXT,
  source_url    TEXT,
  raw_data      TEXT,
  created_at    TEXT NOT NULL DEFAULT (datetime('now')),
  updated_at    TEXT NOT NULL DEFAULT (datetime('now'))
, organization_id TEXT);

CREATE TABLE relationship_types (
  id TEXT PRIMARY KEY,
  code TEXT NOT NULL UNIQUE,
  label TEXT NOT NULL,
  description TEXT,
  source_type TEXT,
  target_type TEXT,
  is_directed INTEGER DEFAULT 1
);

CREATE TABLE relationships (
  id TEXT PRIMARY KEY,
  case_id TEXT NOT NULL,
  source_type TEXT NOT NULL,
  source_id TEXT NOT NULL,
  target_type TEXT NOT NULL,
  target_id TEXT NOT NULL,
  relationship_type TEXT NOT NULL,
  metadata TEXT,
  created_at TEXT DEFAULT (datetime('now'))
, valid_from TEXT, valid_to TEXT, jurisdiction_id TEXT, status TEXT DEFAULT 'pending_review', reviewed_by TEXT, reviewed_by_type TEXT, reviewed_at TEXT, review_reason TEXT, superseded_by TEXT REFERENCES relationships(id), created_from_proposal_id TEXT, organization_id TEXT REFERENCES organizations(id), created_by TEXT, created_by_type TEXT DEFAULT 'system', confidence REAL DEFAULT 1.0, evidence_ids TEXT, notes TEXT);

CREATE TABLE response_drafts (
  id TEXT PRIMARY KEY,
  case_id TEXT NOT NULL REFERENCES cases(id) ON DELETE CASCADE,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  recipient_name TEXT,
  recipient_company TEXT,
  recipient_address1 TEXT,
  recipient_address2 TEXT,
  recipient_city TEXT,
  recipient_state TEXT,
  recipient_postal_code TEXT,
  recipient_country TEXT NOT NULL DEFAULT 'US',
  subject TEXT,
  body TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'draft',
  created_by TEXT,
  created_at TEXT NOT NULL DEFAULT (datetime('now')),
  updated_at TEXT NOT NULL DEFAULT (datetime('now')),
  finalized_at TEXT
);

CREATE TABLE role_permissions (
  id TEXT PRIMARY KEY,
  role_id TEXT NOT NULL REFERENCES roles(id) ON DELETE CASCADE,
  permission_id TEXT NOT NULL REFERENCES permissions(id) ON DELETE CASCADE,
  created_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE roles (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  display_name TEXT,
  scope TEXT NOT NULL DEFAULT 'organization',
  description TEXT,
  is_system_role INTEGER DEFAULT 0,
  created_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE sessions (
  id            TEXT PRIMARY KEY,
  user_id       TEXT NOT NULL REFERENCES users(id),
  token_hash    TEXT NOT NULL UNIQUE,
  expires_at    TEXT NOT NULL,
  created_at    TEXT NOT NULL DEFAULT (datetime('now')),
  last_used_at  TEXT NOT NULL DEFAULT (datetime('now'))
, rotated_from TEXT);

CREATE TABLE statutes (
  id TEXT PRIMARY KEY,
  citation TEXT NOT NULL,                    -- e.g. "HCC § 12.04.030"
  title TEXT NOT NULL,                        -- short title
  jurisdiction TEXT NOT NULL,                 -- "Humboldt County", "California", "Eureka"
  jurisdiction_level TEXT NOT NULL,           -- county | state | city
  category TEXT NOT NULL,                     -- notice | hearing | enforcement | permit | nuisance | substandard
  summary TEXT,                               -- plain-language summary
  keywords TEXT,                              -- JSON array of matching keywords
  notice_period_days INTEGER,                 -- if this statute defines a notice period
  created_at TEXT DEFAULT (datetime('now')),
  updated_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE system_events (
  id TEXT PRIMARY KEY,
  event_category TEXT NOT NULL,
  event_type TEXT NOT NULL,
  severity TEXT NOT NULL DEFAULT 'info',
  source TEXT,
  message TEXT NOT NULL,
  details TEXT,
  organization_id TEXT REFERENCES organizations(id),
  metadata TEXT,
  created_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE timeline_events (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id),
  evidence_id TEXT REFERENCES evidence(id),
  event_date TEXT NOT NULL,
  event_type TEXT NOT NULL,
  description TEXT,
  created_at TEXT DEFAULT (datetime('now'))
, organization_id TEXT, actor_type TEXT, actor_id TEXT, actor_organization_id TEXT, resource_organization_id TEXT, agent_version TEXT, severity TEXT);

CREATE TABLE user_ai_settings (
  user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  provider TEXT NOT NULL DEFAULT 'anthropic',
  model TEXT,
  encrypted_key TEXT,
  key_last4 TEXT,
  enabled INTEGER NOT NULL DEFAULT 1,
  updated_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE user_profiles (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL UNIQUE,
  display_name TEXT,
  bio TEXT,
  phone TEXT,
  avatar_url TEXT,
  timezone TEXT DEFAULT 'America/Los_Angeles',
  notification_prefs TEXT,
  saved_searches TEXT,
  saved_map_views TEXT,
  recent_activity TEXT,
  last_login_at TEXT,
  created_at TEXT DEFAULT (datetime('now')),
  updated_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE users (
  id            TEXT PRIMARY KEY,
  email         TEXT NOT NULL UNIQUE,
  name          TEXT NOT NULL,
  password_hash TEXT NOT NULL,
  status        TEXT NOT NULL DEFAULT 'active',
  created_at    TEXT NOT NULL DEFAULT (datetime('now')),
  updated_at    TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE workflow_authorizations (
  id TEXT PRIMARY KEY,
  run_id TEXT NOT NULL REFERENCES workflow_runs(id) ON DELETE CASCADE,
  organization_id TEXT NOT NULL,

  stage_id TEXT NOT NULL,
  authorized_by TEXT NOT NULL,
  authorized_at TEXT NOT NULL DEFAULT (datetime('now')),



  content_hash TEXT NOT NULL,


  attestation TEXT NOT NULL,


  superseded_at TEXT
);

CREATE TABLE workflow_mailings (
  id TEXT PRIMARY KEY,
  run_id TEXT NOT NULL REFERENCES workflow_runs(id) ON DELETE CASCADE,
  organization_id TEXT NOT NULL,

  authorization_id TEXT NOT NULL REFERENCES workflow_authorizations(id),

  provider TEXT NOT NULL,
  provider_job_id TEXT,
  mail_class TEXT NOT NULL DEFAULT 'certified_return_receipt',
  idempotency_key TEXT NOT NULL,

  tracking_number TEXT,
  expected_delivery_date TEXT,
  proof_url TEXT,
  delivered_at TEXT,
  last_status TEXT,


  proof_evidence_id TEXT,

  error_code TEXT,
  error_message TEXT,

  created_at TEXT NOT NULL DEFAULT (datetime('now')),
  updated_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE workflow_runs (
  id TEXT PRIMARY KEY,
  workflow_id TEXT NOT NULL,
  case_id TEXT NOT NULL,
  organization_id TEXT NOT NULL,


  status TEXT NOT NULL DEFAULT 'running',
  current_stage TEXT,


  source_evidence_id TEXT,
  notice_type TEXT,
  service_date TEXT,


  response_due_date TEXT,
  deadline_confidence TEXT,

  created_by TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT (datetime('now')),
  updated_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE workflow_stage_results (
  id TEXT PRIMARY KEY,
  run_id TEXT NOT NULL REFERENCES workflow_runs(id) ON DELETE CASCADE,
  organization_id TEXT NOT NULL,

  stage_id TEXT NOT NULL,
  status TEXT NOT NULL,
  summary TEXT,
  output TEXT,
  blocked_reason TEXT,
  next_action TEXT,

  started_at TEXT NOT NULL DEFAULT (datetime('now')),
  completed_at TEXT
);

CREATE INDEX idx_agent_def_type ON agent_definitions(agent_type);

CREATE INDEX idx_agent_run_agent ON agent_runs(agent_id, started_at);

CREATE INDEX idx_agent_run_case ON agent_runs(case_id, status);

CREATE INDEX idx_agent_run_org ON agent_runs(organization_id, status);

CREATE INDEX idx_agentperm_agent ON ai_agent_permissions(agent_id);

CREATE INDEX idx_agentperm_perm ON ai_agent_permissions(permission_id);

CREATE UNIQUE INDEX idx_agentperm_unique ON ai_agent_permissions(agent_id, permission_id);

CREATE INDEX idx_agents_org_id ON ai_agents(organization_id);

CREATE INDEX idx_agents_status ON ai_agents(status);

CREATE INDEX idx_agents_type ON ai_agents(agent_type);

CREATE INDEX idx_ai_usage_resource
  ON ai_usage_provenance(resource_type, resource_id);

CREATE INDEX idx_ai_usage_user_created
  ON ai_usage_provenance(user_id, created_at DESC);

CREATE INDEX idx_apikeys_key_hash ON api_keys(key_hash);

CREATE INDEX idx_apikeys_org_id ON api_keys(organization_id);

CREATE INDEX idx_apikeys_revoked ON api_keys(is_revoked);

CREATE INDEX idx_apikeys_user_id ON api_keys(user_id);

CREATE INDEX idx_audit_action ON audit_logs(action);

CREATE INDEX idx_audit_actor ON audit_logs(actor_type, actor_id);

CREATE INDEX idx_audit_case_id ON audit_logs(case_id);

CREATE INDEX idx_audit_created_at ON audit_logs(created_at);

CREATE INDEX idx_audit_org_id ON audit_logs(organization_id);

CREATE INDEX idx_audit_resource ON audit_logs(resource_type, resource_id);

CREATE INDEX idx_authorities_entity_type ON authorities(entity_type);

CREATE INDEX idx_authorities_jurisdiction_scope ON authorities(jurisdiction_scope);

CREATE INDEX idx_authorities_parent ON authorities(parent_authority_id);

CREATE INDEX idx_authorizations_run_stage
  ON workflow_authorizations(run_id, stage_id);

CREATE INDEX idx_briefs_generated_at ON generated_briefs(generated_at);

CREATE INDEX idx_briefs_org_id ON generated_briefs(organization_id);

CREATE INDEX idx_briefs_project_id ON generated_briefs(project_id);

CREATE INDEX idx_briefs_type ON generated_briefs(brief_type);

CREATE INDEX idx_case_assistant_messages_project
  ON case_assistant_messages(project_id, organization_id, created_at);

CREATE INDEX idx_case_assistant_pending_project
  ON case_assistant_pending_actions(project_id, organization_id, status);

CREATE INDEX idx_case_comm_case
  ON case_communications(case_id, created_at DESC);

CREATE UNIQUE INDEX idx_case_comm_idempotency
  ON case_communications(organization_id, idempotency_key);

CREATE INDEX idx_case_comm_org
  ON case_communications(organization_id, created_at DESC);

CREATE INDEX idx_case_comm_provider
  ON case_communications(provider, provider_job_id);

CREATE INDEX idx_case_comm_status
  ON case_communications(organization_id, status);

CREATE INDEX idx_caseproj_case_id ON case_projects(case_id);

CREATE INDEX idx_caseproj_project_id ON case_projects(project_id);

CREATE UNIQUE INDEX idx_caseproj_unique ON case_projects(case_id, project_id);

CREATE INDEX idx_cases_assigned_to ON cases(assigned_to);

CREATE INDEX idx_cases_org_id ON cases(organization_id);

CREATE INDEX idx_cases_status ON cases(status);

CREATE INDEX idx_cases_type ON cases(case_type);

CREATE INDEX idx_connectors_org ON project_connectors(organization_id);

CREATE INDEX idx_connectors_project_id ON project_connectors(project_id);

CREATE INDEX idx_enforcement_case_number ON code_enforcement_cases(case_number);

CREATE INDEX idx_enforcement_org ON code_enforcement_cases(organization_id);

CREATE INDEX idx_enforcement_project_id ON code_enforcement_cases(project_id);

CREATE INDEX idx_enforcement_status ON code_enforcement_cases(status);

CREATE INDEX idx_events_actor ON events(actor_type, actor_id);

CREATE INDEX idx_events_case_id ON events(case_id);

CREATE INDEX idx_events_category ON system_events(event_category);

CREATE INDEX idx_events_created_at ON system_events(created_at);

CREATE INDEX idx_events_entity ON events(entity_type, entity_id);

CREATE INDEX idx_events_event_date ON events(event_date);

CREATE INDEX idx_events_org_id ON system_events(organization_id);

CREATE INDEX idx_events_severity ON system_events(severity);

CREATE UNIQUE INDEX idx_events_source_identity
  ON events(source_system, source_record_id, event_type)
  WHERE source_system IS NOT NULL;

CREATE INDEX idx_events_type ON system_events(event_type);

CREATE INDEX idx_eventtypes_category ON event_types(category);

CREATE INDEX idx_eventtypes_code ON event_types(code);

CREATE INDEX idx_evidence_case ON evidence(case_id, created_at DESC);

CREATE INDEX idx_evidence_created_at ON evidence(created_at);

CREATE INDEX idx_evidence_org ON evidence(organization_id);

CREATE INDEX idx_evidence_project_id ON evidence(project_id);

CREATE INDEX idx_evidence_response_draft ON evidence(response_draft_id);

CREATE INDEX idx_evidence_sha256_scope
  ON evidence(project_id, organization_id, sha256_hash);

CREATE INDEX idx_evidence_source ON evidence(source);

CREATE INDEX idx_evidence_source_zip ON evidence(source_zip_evidence_id);

CREATE INDEX idx_evidence_status ON evidence(status);

CREATE INDEX idx_features_category ON features(category);

CREATE INDEX idx_features_code ON features(code);

CREATE INDEX idx_feedback_agent ON agent_feedback(agent_id, reviewer_action);

CREATE INDEX idx_feedback_proposal ON agent_feedback(proposal_id);

CREATE INDEX idx_findings_fingerprint
  ON due_process_findings(project_id, finding_fingerprint)
  WHERE finding_fingerprint IS NOT NULL;

CREATE INDEX idx_findings_missing_info
  ON due_process_findings(missing_info)
  WHERE missing_info = 1;

CREATE INDEX idx_findings_org ON due_process_findings(organization_id);

CREATE INDEX idx_findings_policy_pack ON due_process_findings(policy_pack);

CREATE INDEX idx_findings_project_id ON due_process_findings(project_id);

CREATE INDEX idx_findings_rule_status ON due_process_findings(rule_status);

CREATE INDEX idx_findings_severity ON due_process_findings(severity);

CREATE INDEX idx_findings_status ON due_process_findings(status);

CREATE INDEX idx_intelligence_apn ON property_intelligence(apn);

CREATE INDEX idx_intelligence_property_id ON property_intelligence(property_id);

CREATE UNIQUE INDEX idx_mailings_idempotency
  ON workflow_mailings(idempotency_key);

CREATE INDEX idx_mailings_run ON workflow_mailings(run_id);

CREATE INDEX idx_mailings_tracking ON workflow_mailings(tracking_number);

CREATE INDEX idx_mailmypdf_webhook_comm
  ON mailmypdf_webhook_events(communication_id, received_at DESC);

CREATE UNIQUE INDEX idx_mailmypdf_webhook_event_unique
  ON mailmypdf_webhook_events(organization_id, provider_event_id);

CREATE INDEX idx_members_org ON project_members(organization_id);

CREATE INDEX idx_members_project_id ON project_members(project_id);

CREATE INDEX idx_notice_response_case ON notice_responses(case_id, updated_at DESC);

CREATE INDEX idx_notice_response_deadline ON notice_responses(organization_id, response_deadline);

CREATE INDEX idx_notice_response_org ON notice_responses(organization_id, updated_at DESC);

CREATE INDEX idx_notice_response_status ON notice_responses(organization_id, response_status, updated_at DESC);

CREATE INDEX idx_notif_category ON notifications(category);

CREATE INDEX idx_notif_created_at ON notifications(created_at);

CREATE INDEX idx_notif_is_read ON notifications(is_read);

CREATE INDEX idx_notif_user_id ON notifications(user_id);

CREATE INDEX idx_org_slug ON organizations(slug);

CREATE INDEX idx_org_status ON organizations(status);

CREATE INDEX idx_org_type ON organizations(org_type);

CREATE INDEX idx_orgfeat_feature_id ON organization_features(feature_id);

CREATE INDEX idx_orgfeat_org_id ON organization_features(organization_id);

CREATE UNIQUE INDEX idx_orgfeat_unique ON organization_features(organization_id, feature_id);

CREATE INDEX idx_orgmember_org_id ON organization_members(organization_id);

CREATE INDEX idx_orgmember_role ON organization_members(role);

CREATE UNIQUE INDEX idx_orgmember_unique ON organization_members(organization_id, user_id);

CREATE INDEX idx_orgmember_user_id ON organization_members(user_id);

CREATE INDEX idx_permits_org ON building_permits(organization_id);

CREATE INDEX idx_permits_permit_status ON building_permits(permit_status);

CREATE INDEX idx_permits_project_id ON building_permits(project_id);

CREATE INDEX idx_perms_category ON permissions(category);

CREATE INDEX idx_perms_code ON permissions(code);

CREATE INDEX idx_profile_user_id ON user_profiles(user_id);

CREATE INDEX idx_projects_case_type ON projects(case_type);

CREATE INDEX idx_projects_org ON projects(organization_id);

CREATE INDEX idx_projects_property_id ON projects(property_id);

CREATE INDEX idx_projects_status ON projects(status);

CREATE INDEX idx_properties_address ON properties(address);

CREATE INDEX idx_properties_apn ON properties(apn);

CREATE INDEX idx_properties_city ON properties(city);

CREATE INDEX idx_properties_county ON properties(county);

CREATE INDEX idx_property_enrichment_property
  ON property_enrichment_candidates(property_id, field_name, confidence DESC);

CREATE INDEX idx_proposal_agent ON agent_proposals(agent_id, status);

CREATE INDEX idx_proposal_case_status ON agent_proposals(case_id, status);

CREATE INDEX idx_proposal_org ON agent_proposals(organization_id, status);

CREATE INDEX idx_proposal_run ON agent_proposals(agent_run_id);

CREATE INDEX idx_rate_limit_created ON rate_limit_log(created_at);

CREATE INDEX idx_rate_limit_key ON rate_limit_log(key);

CREATE INDEX idx_rate_limit_log_created ON rate_limit_log(created_at);

CREATE INDEX idx_rate_limit_log_endpoint ON rate_limit_log(endpoint);

CREATE INDEX idx_rate_limit_log_key ON rate_limit_log(key);

CREATE INDEX idx_recorder_org ON recorder_records(organization_id);

CREATE INDEX idx_rel_case_id ON relationships(case_id);

CREATE INDEX idx_rel_case_status ON relationships(case_id, status);

CREATE INDEX idx_rel_from_proposal ON relationships(created_from_proposal_id);

CREATE INDEX idx_rel_source ON relationships(source_type, source_id);

CREATE INDEX idx_rel_status ON relationships(status);

CREATE INDEX idx_rel_target ON relationships(target_type, target_id);

CREATE INDEX idx_rel_type ON relationships(relationship_type);

CREATE UNIQUE INDEX idx_rel_unique ON relationships(source_type, source_id, target_type, target_id, relationship_type);

CREATE INDEX idx_relationships_active
  ON relationships(case_id, source_type, source_id, relationship_type)
  WHERE valid_to IS NULL;

CREATE INDEX idx_relationships_org_id ON relationships(organization_id);

CREATE INDEX idx_reltypes_code ON relationship_types(code);

CREATE INDEX idx_response_drafts_case
  ON response_drafts(case_id, updated_at DESC);

CREATE INDEX idx_response_drafts_org
  ON response_drafts(organization_id, updated_at DESC);

CREATE INDEX idx_roleperm_perm_id ON role_permissions(permission_id);

CREATE INDEX idx_roleperm_role_id ON role_permissions(role_id);

CREATE UNIQUE INDEX idx_roleperm_unique ON role_permissions(role_id, permission_id);

CREATE INDEX idx_roles_name ON roles(name);

CREATE INDEX idx_roles_scope ON roles(scope);

CREATE INDEX idx_sessions_expires_at ON sessions(expires_at);

CREATE INDEX idx_sessions_token_hash ON sessions(token_hash);

CREATE INDEX idx_sessions_user_id ON sessions(user_id);

CREATE INDEX idx_settings_org ON project_settings(organization_id);

CREATE INDEX idx_stage_results_run ON workflow_stage_results(run_id);

CREATE INDEX idx_stage_results_stage ON workflow_stage_results(run_id, stage_id);

CREATE INDEX idx_statutes_category ON statutes(category);

CREATE INDEX idx_statutes_citation ON statutes(citation);

CREATE INDEX idx_statutes_jurisdiction ON statutes(jurisdiction);

CREATE INDEX idx_timeline_event_date ON timeline_events(event_date);

CREATE INDEX idx_timeline_event_type ON timeline_events(event_type);

CREATE INDEX idx_timeline_org ON timeline_events(organization_id);

CREATE INDEX idx_timeline_project_id ON timeline_events(project_id);

CREATE INDEX idx_users_email ON users(email);

CREATE INDEX idx_workflow_runs_case ON workflow_runs(case_id);

CREATE INDEX idx_workflow_runs_due ON workflow_runs(response_due_date);

CREATE INDEX idx_workflow_runs_org ON workflow_runs(organization_id);

CREATE INDEX idx_workflow_runs_status ON workflow_runs(status);
