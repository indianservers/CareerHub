# Database reference

Generated from SQLAlchemy metadata. Migrations 0001–0030_pool_boundaries define the local PostgreSQL schema.

## academic_batches

- `name`: VARCHAR(100); required
- `admission_year`: INTEGER; required
- `graduation_year`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## application_status_events

- `application_id`: CHAR(32); required; references student_applications.id
- `status`: VARCHAR(30); required
- `actor_id`: CHAR(32); references users.id
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## audit_logs

- `actor_id`: CHAR(32); required; references users.id
- `action`: VARCHAR(80); required
- `entity`: VARCHAR(80); required
- `entity_id`: VARCHAR(36); required
- `correlation_id`: VARCHAR(36); required
- `summary`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## auth_request_budgets

- `key`: VARCHAR(64); primary key; required
- `window`: DATETIME; required
- `hits`: INTEGER; required

## calendar_blocks

- `title`: VARCHAR(200); required
- `data`: JSON; required
- `record_version`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## calendar_bookings

- `actor_id`: CHAR(32); required; references users.id
- `token_hash`: VARCHAR(64); required
- `data`: JSON; required
- `status`: VARCHAR(30); required
- `record_version`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## calendar_details

- `event_id`: CHAR(32); required; references calendar_events.id
- `data`: JSON; required
- `record_version`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## calendar_events

- `drive_id`: CHAR(32); references recruitment_drives.id
- `title`: VARCHAR(200); required
- `event_type`: VARCHAR(50); required
- `starts_at`: DATETIME; required
- `ends_at`: DATETIME; required
- `coordinator_id`: CHAR(32); references users.id
- `hr_contact_id`: CHAR(32); references company_hr_contacts.id
- `department_ids`: JSON; required
- `resource_ids`: JSON; required
- `status`: VARCHAR(30); required
- `record_version`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `opportunity_id`: CHAR(32); references placement_opportunities.id
- `company_id`: CHAR(32); references companies.id
- `timezone`: VARCHAR(80)
- `participants`: JSON
- `location`: VARCHAR(500)
- `notes`: TEXT
- `outcome`: TEXT
- `invitation_state`: VARCHAR(40)
- `request_key`: VARCHAR(100)

## calendar_preferences

- `user_id`: CHAR(32); required; references users.id
- `data`: JSON; required
- `record_version`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## calendar_reschedule_proposals

- `event_id`: CHAR(32); required; references calendar_events.id
- `actor_id`: CHAR(32); required; references users.id
- `expected_version`: INTEGER; required
- `starts_at`: DATETIME; required
- `ends_at`: DATETIME; required
- `expires_at`: DATETIME; required
- `used`: BOOLEAN; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## calendar_resources

- `name`: VARCHAR(160); required
- `kind`: VARCHAR(40); required
- `capacity`: INTEGER
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## calendar_sync_records

- `event_id`: CHAR(32); required; references calendar_events.id
- `provider`: VARCHAR(20); required
- `data`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## campuses

- `name`: VARCHAR(160); required
- `code`: VARCHAR(40); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## communication_batches

- `actor_id`: CHAR(32); required; references users.id
- `idempotency_key`: VARCHAR(100); required
- `fingerprint`: VARCHAR(64); required
- `channel`: VARCHAR(20); required
- `status`: VARCHAR(30); required
- `audience`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## communication_channels

- `channel`: VARCHAR(20); required
- `mode`: VARCHAR(20); required
- `sender`: VARCHAR(254); required
- `enabled`: BOOLEAN; required
- `record_version`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## communication_consents

- `student_id`: CHAR(32); required; references students.id
- `channel`: VARCHAR(20); required
- `allowed`: BOOLEAN; required
- `source`: VARCHAR(200); required
- `changed_by`: CHAR(32); required; references users.id
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## communication_deliveries

- `batch_id`: CHAR(32); references communication_batches.id
- `event_id`: CHAR(32); references placement_notification_events.id
- `student_id`: CHAR(32); references students.id
- `user_id`: CHAR(32); references users.id
- `channel`: VARCHAR(20); required
- `subject`: VARCHAR(200); required
- `body`: TEXT; required
- `provider_payload`: JSON
- `category`: VARCHAR(80); required
- `priority`: VARCHAR(20); required
- `status`: VARCHAR(30); required
- `read_at`: DATETIME
- `attempts`: INTEGER; required
- `next_attempt_at`: DATETIME
- `provider_id`: VARCHAR(200)
- `error_code`: VARCHAR(80)
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `outreach_draft_id`: CHAR(32); references placement_outreach_drafts.id
- `contact_id`: CHAR(32); references company_hr_contacts.id
- `alert_id`: CHAR(32); references placement_discovery_alerts.id

## communication_templates

- `key`: VARCHAR(80); required
- `name`: VARCHAR(160); required
- `channel`: VARCHAR(20); required
- `subject`: VARCHAR(200); required
- `body`: TEXT; required
- `provider_template`: VARCHAR(160)
- `language`: VARCHAR(15); required
- `approved`: BOOLEAN; required
- `record_version`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `purpose`: VARCHAR(40)

## companies

- `name`: VARCHAR(200); required
- `normalized_name`: VARCHAR(200); required
- `website`: VARCHAR(300); required
- `industry`: VARCHAR(100); required
- `status`: VARCHAR(30); required
- `details`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `legal_name`: VARCHAR(200)
- `trading_name`: VARCHAR(200)
- `sector`: VARCHAR(120)
- `headquarters`: VARCHAR(200)
- `company_size`: VARCHAR(80)
- `logo_reference`: VARCHAR(80)
- `hiring_preferences`: TEXT
- `record_version`: INTEGER
- `archived_at`: DATETIME
- `relationship_owner_id`: CHAR(32); references users.id
- `description`: TEXT
- `address`: TEXT
- `notes`: TEXT
- `tags`: VARCHAR(1000)
- `hiring_status`: VARCHAR(30)
- `do_not_contact`: BOOLEAN

## company_discovery_searches

- `user_id`: CHAR(32); required; references users.id
- `name`: VARCHAR(120); required
- `query`: JSON; required
- `deleted`: BOOLEAN; required
- `record_version`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## company_discovery_usage

- `user_id`: CHAR(32); required; references users.id
- `provider`: VARCHAR(30); required
- `operation`: VARCHAR(30); required
- `status`: VARCHAR(30); required
- `units`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## company_export_templates

- `company_id`: CHAR(32); required; references companies.id
- `name`: VARCHAR(160); required
- `fields`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## company_hr_contacts

- `company_id`: CHAR(32); required; references companies.id
- `data`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `full_name`: VARCHAR(160)
- `designation`: VARCHAR(120)
- `department`: VARCHAR(120)
- `official_email`: VARCHAR(254)
- `business_phone`: VARCHAR(30)
- `whatsapp_number`: VARCHAR(30)
- `preferred_channel`: VARCHAR(30)
- `office_location`: VARCHAR(180)
- `contact_status`: VARCHAR(30)
- `record_version`: INTEGER
- `is_primary`: BOOLEAN
- `archived_at`: DATETIME
- `alternate_email`: VARCHAR(254)
- `office_phone`: VARCHAR(30)
- `extension`: VARCHAR(15)
- `linkedin_url`: VARCHAR(300)
- `tags`: VARCHAR(1000)
- `notes`: TEXT
- `assigned_owner_id`: CHAR(32); references users.id
- `do_not_contact`: BOOLEAN

## company_job_openings

- `company_id`: CHAR(32); required; references companies.id
- `job_title`: VARCHAR(200); required
- `job_code`: VARCHAR(60); required
- `description`: TEXT; required
- `employment_type`: VARCHAR(30); required
- `work_arrangement`: VARCHAR(30); required
- `fixed_compensation`: NUMERIC(14, 2); required
- `variable_compensation`: NUMERIC(14, 2); required
- `currency`: VARCHAR(3); required
- `service_agreement`: TEXT
- `vacancies`: INTEGER; required
- `application_deadline`: DATETIME; required
- `recruitment_process`: TEXT; required
- `required_documents`: JSON; required
- `requirements`: JSON; required
- `status`: VARCHAR(30); required
- `record_version`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## company_locations

- `company_id`: CHAR(32); required; references companies.id
- `data`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## company_notes

- `company_id`: CHAR(32); required; references companies.id
- `data`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## company_prospect_activities

- `prospect_id`: CHAR(32); required; references company_prospects.id
- `actor_id`: CHAR(32); required; references users.id
- `kind`: VARCHAR(40); required
- `detail`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## company_prospect_imports

- `user_id`: CHAR(32); required; references users.id
- `digest`: VARCHAR(64); required
- `rows`: JSON; required
- `committed`: BOOLEAN; required
- `result`: JSON
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## company_prospect_sources

- `prospect_id`: CHAR(32); required; references company_prospects.id
- `provider`: VARCHAR(30); required
- `external_id`: VARCHAR(200); required
- `source_url`: VARCHAR(1000)
- `fetched_at`: DATETIME; required
- `facts`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## company_prospects

- `identity`: VARCHAR(350); required
- `domain`: VARCHAR(253)
- `name`: VARCHAR(200); required
- `profile`: JSON; required
- `overrides`: JSON; required
- `owner_id`: CHAR(32); required; references users.id
- `saved_by`: CHAR(32); required; references users.id
- `status`: VARCHAR(30); required
- `tags`: JSON; required
- `notes`: TEXT; required
- `company_id`: CHAR(32); references companies.id
- `converted_by`: CHAR(32); references users.id
- `converted_at`: DATETIME
- `record_version`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## company_relationship_events

- `company_id`: CHAR(32); required; references companies.id
- `contact_id`: CHAR(32); references company_hr_contacts.id
- `actor_id`: CHAR(32); required; references users.id
- `event_type`: VARCHAR(40); required
- `notes`: TEXT; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `details`: JSON
- `occurred_at`: DATETIME
- `request_key`: VARCHAR(80)
- `opportunity_id`: CHAR(32); references placement_opportunities.id

## company_relationship_history

- `company_id`: CHAR(32); required; references companies.id
- `data`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## company_research_briefs

- `identity`: VARCHAR(100); required
- `fingerprint`: VARCHAR(64); required
- `facts`: JSON; required
- `suggestions`: JSON; required
- `actor_id`: CHAR(32); required; references users.id
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## company_saved_filters

- `user_id`: CHAR(32); required; references users.id
- `name`: VARCHAR(160); required
- `filters`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## contact_verifications

- `prospect_id`: CHAR(32); required; references recruiter_prospects.id
- `method`: VARCHAR(40); required
- `subject_hash`: VARCHAR(64); required
- `result`: VARCHAR(40); required
- `provider_result`: VARCHAR(80); required
- `checked_at`: DATETIME
- `source`: VARCHAR(1000)
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## courses

- `name`: VARCHAR(150); required
- `semesters`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## crm_follow_ups

- `company_id`: CHAR(32); required; references companies.id
- `contact_id`: CHAR(32); references company_hr_contacts.id
- `drive_id`: CHAR(32); references recruitment_drives.id
- `title`: VARCHAR(200); required
- `due_at`: DATETIME; required
- `assigned_to`: CHAR(32); references users.id
- `created_by`: CHAR(32); required; references users.id
- `priority`: VARCHAR(20); required
- `channel`: VARCHAR(20); required
- `notes`: TEXT; required
- `reminder_minutes`: INTEGER
- `reminder_state`: VARCHAR(20); required
- `reminder_delivered_at`: DATETIME
- `status`: VARCHAR(20); required
- `completed_at`: DATETIME
- `completed_by`: CHAR(32); references users.id
- `record_version`: INTEGER; required
- `source_event_id`: CHAR(32); references company_relationship_events.id
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `opportunity_id`: CHAR(32); references placement_opportunities.id

## departments

- `name`: VARCHAR(150); required
- `code`: VARCHAR(30); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## document_access_logs

- `document_id`: CHAR(32); required; references student_documents.id
- `actor_id`: CHAR(32); required; references users.id
- `action`: VARCHAR(30); required
- `allowed`: BOOLEAN; required
- `correlation_id`: VARCHAR(36); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## document_types

- `code`: VARCHAR(60); required
- `name`: VARCHAR(180); required
- `restricted`: BOOLEAN; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## document_verifications

- `document_id`: CHAR(32); required; references student_documents.id
- `version_number`: INTEGER; required
- `status`: VARCHAR(20); required
- `actor_id`: CHAR(32); required; references users.id
- `remarks`: TEXT
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## document_versions

- `document_id`: CHAR(32); required; references student_documents.id
- `version_number`: INTEGER; required
- `storage_key`: VARCHAR(80); required
- `checksum`: VARCHAR(64); required
- `size_bytes`: INTEGER; required
- `uploaded_by`: CHAR(32); required; references users.id
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## drive_attachments

- `drive_id`: CHAR(32); required; references recruitment_drives.id
- `filename`: VARCHAR(200); required
- `storage_key`: VARCHAR(100); required
- `checksum`: VARCHAR(64); required
- `shared_with_students`: BOOLEAN; required
- `uploaded_by`: CHAR(32); required; references users.id
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## drive_eligibility_rules

- `job_role_id`: CHAR(32); references drive_job_roles.id
- `version`: INTEGER; required
- `expression`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `rule_set_id`: CHAR(32); references eligibility_rule_sets.id
- `created_by`: CHAR(32); references users.id
- `restored_from_id`: CHAR(32); references drive_eligibility_rules.id
- `draft`: BOOLEAN

## drive_job_roles

- `drive_id`: CHAR(32); required; references recruitment_drives.id
- `title`: VARCHAR(200); required
- `annual_ctc`: NUMERIC(14, 2)
- `location`: VARCHAR(200)
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `job_opening_id`: CHAR(32); references company_job_openings.id

## drive_participating_colleges

- `drive_id`: CHAR(32); required; references pool_drive_settings.id
- `college_id`: CHAR(32); required; references pool_colleges.id
- `status`: VARCHAR(30); required
- `coordinator`: VARCHAR(254); required
- `capacity`: INTEGER
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## eligibility_conditions

- `rule_version_id`: CHAR(32); required; references drive_eligibility_rules.id
- `path`: VARCHAR(200); required
- `field`: VARCHAR(80); required
- `operator`: VARCHAR(30); required
- `value`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## eligibility_evaluation_details

- `evaluation_id`: CHAR(32); required; references student_eligibility_evaluations.id
- `condition_path`: VARCHAR(200); required
- `outcome`: VARCHAR(30); required
- `explanation`: VARCHAR(1000); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## eligibility_rule_sets

- `name`: VARCHAR(160); required
- `company_id`: CHAR(32); references companies.id
- `job_role_id`: CHAR(32); references drive_job_roles.id
- `is_template`: BOOLEAN; required
- `created_by`: CHAR(32); required; references users.id
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `archived_at`: DATETIME

## export_audit_logs

- `export_job_id`: CHAR(32); required; references export_jobs.id
- `actor_id`: CHAR(32); required; references users.id
- `company_id`: CHAR(32); required; references companies.id
- `rule_version_id`: CHAR(32); required; references drive_eligibility_rules.id
- `fields`: JSON; required
- `row_count`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## export_jobs

- `actor_id`: CHAR(32); required; references users.id
- `shortlist_id`: CHAR(32); references recruitment_shortlists.id
- `request_data`: JSON; required
- `status`: VARCHAR(30); required
- `storage_key`: VARCHAR(100)
- `filename`: VARCHAR(200); required
- `row_count`: INTEGER; required
- `error`: VARCHAR(500)
- `expires_at`: DATETIME; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `progress_count`: INTEGER

## external_candidate_sessions

- `candidate_id`: CHAR(32); required; references external_candidates.id
- `digest`: VARCHAR(64); required
- `expires`: DATETIME; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## external_candidates

- `full_name`: VARCHAR(200); required
- `email`: VARCHAR(254); required
- `mobile`: VARCHAR(30); required
- `college_id`: CHAR(32); required; references pool_colleges.id
- `profile`: JSON; required
- `verified_at`: DATETIME
- `review_status`: VARCHAR(30); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## filter_presets

- `user_id`: CHAR(32); required; references users.id
- `name`: VARCHAR(100); required
- `filters`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## form_campaigns

- `form_id`: CHAR(32); required; references form_definitions.id
- `name`: VARCHAR(200); required
- `token`: VARCHAR(80); required
- `active`: BOOLEAN; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## form_definitions

- `title`: VARCHAR(200); required
- `description`: TEXT; required
- `draft`: JSON; required
- `settings`: JSON; required
- `record_version`: INTEGER; required
- `public_token`: VARCHAR(80); required
- `published_version`: INTEGER
- `created_by`: CHAR(32); required; references users.id
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## form_responses

- `version_id`: CHAR(32); required; references form_versions.id
- `form_id`: CHAR(32); required; references form_definitions.id
- `fingerprint`: VARCHAR(64)
- `campaign_id`: CHAR(32); references form_campaigns.id
- `candidate_id`: CHAR(32); references external_candidates.id
- `application_id`: CHAR(32); references pool_drive_applications.id
- `values`: JSON; required
- `status`: VARCHAR(30); required
- `elapsed_seconds`: INTEGER
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## form_versions

- `form_id`: CHAR(32); required; references form_definitions.id
- `version`: INTEGER; required
- `fields`: JSON; required
- `settings`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## grading_schemes

- `name`: VARCHAR(160); required
- `scale`: NUMERIC(6, 3); required
- `attempt_policy`: VARCHAR(20); required
- `percentage_multiplier`: NUMERIC(8, 4)
- `percentage_offset`: NUMERIC(8, 4)
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## hiring_requirement_sources

- `actor_id`: CHAR(32); required; references users.id
- `name`: VARCHAR(200); required
- `text`: TEXT; required
- `locations`: JSON; required
- `digest`: VARCHAR(64); required
- `proposal`: JSON
- `extraction_version`: VARCHAR(60)
- `demo`: BOOLEAN; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## hiring_requirement_versions

- `requirement_id`: CHAR(32); required; references hiring_requirements.id
- `number`: INTEGER; required
- `rule_id`: CHAR(32); required; references drive_eligibility_rules.id
- `data`: JSON; required
- `corrections`: JSON; required
- `source_id`: CHAR(32); references hiring_requirement_sources.id
- `created_by`: CHAR(32); required; references users.id
- `approved_by`: CHAR(32); references users.id
- `approved_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## hiring_requirements

- `company_id`: CHAR(32); references companies.id
- `company_prospect_id`: CHAR(32); references company_prospects.id
- `job_opening_id`: CHAR(32); references company_job_openings.id
- `rule_set_id`: CHAR(32); required; references eligibility_rule_sets.id
- `title`: VARCHAR(200); required
- `owner_id`: CHAR(32); required; references users.id
- `status`: VARCHAR(20); required
- `record_version`: INTEGER; required
- `demo`: BOOLEAN; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## institutions

- `name`: VARCHAR(200); required
- `code`: VARCHAR(40); required
- `config`: JSON; required
- `editable_fields`: JSON; required
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## interview_attendance

- `interview_id`: CHAR(32); required; references student_interviews.id
- `status`: VARCHAR(30); required
- `recorded_at`: DATETIME; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `record_version`: INTEGER
- `recorded_by`: CHAR(32); references users.id

## interview_attendance_events

- `interview_id`: CHAR(32); required; references student_interviews.id
- `actor_id`: CHAR(32); required; references users.id
- `previous_status`: VARCHAR(30)
- `status`: VARCHAR(30); required
- `reason`: TEXT
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## interview_checkin_tokens

- `interview_id`: CHAR(32); required; references student_interviews.id
- `student_id`: CHAR(32); required; references students.id
- `nonce_hash`: VARCHAR(64); required
- `expires_at`: DATETIME; required
- `used_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## interview_evaluations

- `interview_id`: CHAR(32); required; references student_interviews.id
- `actor_id`: CHAR(32); required; references users.id
- `scores`: JSON; required
- `total_score`: NUMERIC(8, 3); required
- `factual_notes`: TEXT
- `confidential_comments`: TEXT
- `recommendation`: VARCHAR(30); required
- `comments_released`: BOOLEAN; required
- `supersedes_id`: CHAR(32); references interview_evaluations.id
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## interview_rounds

- `job_role_id`: CHAR(32); required; references drive_job_roles.id
- `name`: VARCHAR(120); required
- `sequence`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `assessment_type`: VARCHAR(40)
- `duration_minutes`: INTEGER
- `maximum_score`: NUMERIC(8, 3)
- `passing_score`: NUMERIC(8, 3)
- `rubric`: JSON
- `record_version`: INTEGER
- `status`: VARCHAR(30)

## interview_schedule_events

- `interview_id`: CHAR(32); required; references student_interviews.id
- `actor_id`: CHAR(32); required; references users.id
- `before_values`: JSON; required
- `after_values`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## job_opening_locations

- `job_opening_id`: CHAR(32); required; references company_job_openings.id
- `city`: VARCHAR(120); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## job_opening_skills

- `job_opening_id`: CHAR(32); required; references company_job_openings.id
- `name`: VARCHAR(120); required
- `required`: BOOLEAN; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## offer_letters

- `offer_id`: CHAR(32); required; references student_offers.id
- `version`: INTEGER; required
- `filename`: VARCHAR(200); required
- `storage_key`: VARCHAR(100); required
- `checksum`: VARCHAR(64); required
- `size_bytes`: INTEGER; required
- `uploaded_by`: CHAR(32); required; references users.id
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## offer_status_events

- `offer_id`: CHAR(32); required; references student_offers.id
- `actor_id`: CHAR(32); required; references users.id
- `previous_status`: VARCHAR(30)
- `status`: VARCHAR(30); required
- `detail`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## password_resets

- `encrypted_token`: VARCHAR(500)
- `delivery_status`: VARCHAR(32); required
- `delivery_attempts`: INTEGER; required
- `provider_id`: VARCHAR(200)
- `user_id`: CHAR(32); required; references users.id
- `digest`: VARCHAR(64); required
- `expires`: DATETIME; required
- `used`: BOOLEAN; required
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## permissions

- `name`: VARCHAR(80); required
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## placement_ai_usage

- `actor_id`: CHAR(32); required; references users.id
- `task`: VARCHAR(60); required
- `status`: VARCHAR(30); required
- `template`: VARCHAR(40); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## placement_bulk_operations

- `actor_id`: CHAR(32); required; references users.id
- `kind`: VARCHAR(40); required
- `drive_id`: CHAR(32); required; references recruitment_drives.id
- `payload`: JSON; required
- `preview`: JSON; required
- `status`: VARCHAR(30); required
- `result`: JSON
- `expires_at`: DATETIME; required
- `idempotency_key`: VARCHAR(80); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## placement_candidate_submissions

- `opportunity_id`: CHAR(32); required; references placement_opportunities.id
- `shortlist_id`: CHAR(32); required; references recruitment_shortlists.id
- `created_by`: CHAR(32); required; references users.id
- `snapshot`: JSON; required
- `export_job_id`: CHAR(32); references export_jobs.id
- `status`: VARCHAR(30); required
- `revoked_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## placement_communication_drafts

- `drive_id`: CHAR(32); required; references recruitment_drives.id
- `subject`: VARCHAR(200); required
- `body`: TEXT; required
- `channel`: VARCHAR(20); required
- `student_ids`: JSON; required
- `status`: VARCHAR(20); required
- `created_by`: CHAR(32); required; references users.id
- `approved_by`: CHAR(32); references users.id
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## placement_discovery_alerts

- `user_id`: CHAR(32); required; references users.id
- `watchlist_id`: CHAR(32); references placement_watchlists.id
- `identity`: VARCHAR(64); required
- `title`: VARCHAR(200); required
- `evidence`: JSON; required
- `read_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## placement_events

- `student_id`: CHAR(32); required; references students.id
- `company_id`: CHAR(32); required; references companies.id
- `kind`: VARCHAR(40); required
- `status`: VARCHAR(40); required
- `details`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## placement_grid_tokens

- `user_id`: CHAR(32); required; references users.id
- `module`: VARCHAR(80); required
- `kind`: VARCHAR(20); required
- `payload`: JSON; required
- `fingerprint`: VARCHAR(64); required
- `expires_at`: DATETIME; required
- `used`: BOOLEAN; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## placement_grid_views

- `user_id`: CHAR(32); required; references users.id
- `module`: VARCHAR(80); required
- `name`: VARCHAR(100); required
- `shared`: BOOLEAN; required
- `layout`: JSON; required
- `record_version`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## placement_match_runs

- `requirement_version_id`: CHAR(32); required; references hiring_requirement_versions.id
- `actor_id`: CHAR(32); required; references users.id
- `job_id`: CHAR(32); references export_jobs.id
- `fingerprint`: VARCHAR(64); required
- `input_revision`: VARCHAR(64); required
- `cohort`: JSON; required
- `configuration`: JSON; required
- `status`: VARCHAR(20); required
- `counts`: JSON; required
- `error`: VARCHAR(300)
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## placement_matching_activities

- `actor_id`: CHAR(32); required; references users.id
- `requirement_id`: CHAR(32); references hiring_requirements.id
- `kind`: VARCHAR(60); required
- `detail`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## placement_matching_configurations

- `version`: INTEGER; required
- `data`: JSON; required
- `approved_by`: CHAR(32); required; references users.id
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## placement_message_events

- `delivery_id`: CHAR(32); required; references communication_deliveries.id
- `identity`: VARCHAR(200); required
- `kind`: VARCHAR(40); required
- `evidence`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## placement_notification_events

- `event_type`: VARCHAR(60); required
- `entity_id`: VARCHAR(36); required
- `payload`: JSON; required
- `status`: VARCHAR(30); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## placement_opportunities

- `company_id`: CHAR(32); required; references companies.id
- `title`: VARCHAR(200); required
- `contact_ids`: JSON; required
- `requirement_id`: CHAR(32); references hiring_requirements.id
- `shortlist_id`: CHAR(32); references recruitment_shortlists.id
- `owner_id`: CHAR(32); required; references users.id
- `stage`: VARCHAR(30); required
- `next_action`: VARCHAR(500); required
- `due_at`: DATETIME
- `closure_reason`: TEXT
- `notes`: TEXT; required
- `attribution`: JSON; required
- `drive_id`: CHAR(32); references recruitment_drives.id
- `created_by`: CHAR(32); required; references users.id
- `record_version`: INTEGER; required
- `demo`: BOOLEAN; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## placement_outreach_approvals

- `draft_id`: CHAR(32); required; references placement_outreach_drafts.id
- `draft_version`: INTEGER; required
- `actor_id`: CHAR(32); required; references users.id
- `fingerprint`: VARCHAR(64); required
- `snapshot`: JSON; required
- `reason`: VARCHAR(2000); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## placement_outreach_drafts

- `opportunity_id`: CHAR(32); required; references placement_opportunities.id
- `actor_id`: CHAR(32); required; references users.id
- `purpose`: VARCHAR(40); required
- `contact_ids`: JSON; required
- `subject`: VARCHAR(200); required
- `body`: TEXT; required
- `template_id`: CHAR(32); references communication_templates.id
- `submission_id`: CHAR(32); references placement_candidate_submissions.id
- `meeting_id`: CHAR(32); references calendar_events.id
- `status`: VARCHAR(30); required
- `review_notes`: TEXT; required
- `record_version`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## placement_policy_exceptions

- `policy_id`: CHAR(32); required; references placement_policy_versions.id
- `student_id`: CHAR(32); required; references students.id
- `job_role_id`: CHAR(32); references drive_job_roles.id
- `rule_keys`: JSON; required
- `reason`: TEXT; required
- `approved_by`: CHAR(32); required; references users.id
- `expires_at`: DATETIME; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## placement_policy_versions

- `version`: INTEGER; required
- `name`: VARCHAR(160); required
- `rules`: JSON; required
- `created_by`: CHAR(32); required; references users.id
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## placement_student_matches

- `run_id`: CHAR(32); required; references placement_match_runs.id
- `student_id`: CHAR(32); required; references students.id
- `evaluation_id`: CHAR(32); required; references student_eligibility_evaluations.id
- `outcome`: VARCHAR(20); required
- `snapshot`: JSON; required
- `input_hash`: VARCHAR(64); required
- `explanation`: JSON; required
- `alignment`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## placement_watchlists

- `user_id`: CHAR(32); required; references users.id
- `kind`: VARCHAR(30); required
- `target_id`: VARCHAR(36); required
- `label`: VARCHAR(200); required
- `frequency_hours`: INTEGER; required
- `paused`: BOOLEAN; required
- `in_app`: BOOLEAN; required
- `digest`: BOOLEAN; required
- `baseline`: JSON; required
- `checked_at`: DATETIME
- `next_check_at`: DATETIME; required
- `failures`: INTEGER; required
- `error`: VARCHAR(500)
- `record_version`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## pool_colleges

- `name`: VARCHAR(200); required
- `code`: VARCHAR(60); required
- `university`: VARCHAR(200); required
- `state`: VARCHAR(100); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## pool_drive_applications

- `drive_id`: CHAR(32); required; references pool_drive_settings.id
- `external_id`: CHAR(32); references external_candidates.id
- `student_id`: CHAR(32); references students.id
- `stage`: VARCHAR(30); required
- `eligibility`: JSON; required
- `record_version`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## pool_drive_settings

- `drive_id`: CHAR(32); required; references recruitment_drives.id
- `code`: VARCHAR(60); required
- `description`: TEXT; required
- `job_title`: VARCHAR(200); required
- `eligibility`: JSON; required
- `stages`: JSON; required
- `open_colleges`: BOOLEAN; required
- `registration_token`: VARCHAR(80); required
- `form_version_id`: CHAR(32); references form_versions.id
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## pool_saved_views

- `user_id`: CHAR(32); required; references users.id
- `module`: VARCHAR(30); required
- `name`: VARCHAR(100); required
- `filters`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## recruiter_activities

- `prospect_id`: CHAR(32); required; references recruiter_prospects.id
- `actor_id`: CHAR(32); required; references users.id
- `kind`: VARCHAR(40); required
- `detail`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## recruiter_imports

- `user_id`: CHAR(32); required; references users.id
- `digest`: VARCHAR(64); required
- `rows`: JSON; required
- `result`: JSON
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## recruiter_prospects

- `identity`: VARCHAR(350); required
- `profile`: JSON; required
- `overrides`: JSON; required
- `origin`: VARCHAR(30); required
- `owner_id`: CHAR(32); required; references users.id
- `status`: VARCHAR(30); required
- `tags`: JSON; required
- `notes`: TEXT; required
- `company_id`: CHAR(32); references companies.id
- `company_prospect_id`: CHAR(32); references company_prospects.id
- `contact_id`: CHAR(32); references company_hr_contacts.id
- `employment`: VARCHAR(30); required
- `relationship`: VARCHAR(30); required
- `do_not_contact`: BOOLEAN; required
- `record_version`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## recruiter_searches

- `user_id`: CHAR(32); required; references users.id
- `name`: VARCHAR(120); required
- `query`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## recruiter_sources

- `prospect_id`: CHAR(32); required; references recruiter_prospects.id
- `provider`: VARCHAR(30); required
- `external_id`: VARCHAR(200); required
- `facts`: JSON; required
- `fetched_at`: DATETIME; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## recruiter_usage

- `user_id`: CHAR(32); required; references users.id
- `prospect_id`: CHAR(32); references recruiter_prospects.id
- `operation`: VARCHAR(30); required
- `fingerprint`: VARCHAR(64); required
- `status`: VARCHAR(30); required
- `units`: INTEGER; required
- `retry_after`: INTEGER
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## recruitment_audit_events

- `application_id`: CHAR(32); references pool_drive_applications.id
- `actor_id`: CHAR(32); references users.id
- `event`: VARCHAR(60); required
- `detail`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## recruitment_drive_events

- `drive_id`: CHAR(32); required; references recruitment_drives.id
- `actor_id`: CHAR(32); required; references users.id
- `event_type`: VARCHAR(40); required
- `detail`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## recruitment_drive_status_events

- `drive_id`: CHAR(32); required; references recruitment_drives.id
- `previous_status`: VARCHAR(30); required
- `status`: VARCHAR(30); required
- `actor_id`: CHAR(32); required; references users.id
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## recruitment_drives

- `company_id`: CHAR(32); required; references companies.id
- `title`: VARCHAR(200); required
- `scheduled_at`: DATETIME
- `status`: VARCHAR(30); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `mode`: VARCHAR(30)
- `venue`: VARCHAR(200)
- `application_start`: DATETIME
- `application_end`: DATETIME
- `record_version`: INTEGER
- `published_at`: DATETIME
- `cancel_reason`: TEXT
- `approved_at`: DATETIME
- `approved_by`: CHAR(32); references users.id
- `hr_contact_id`: CHAR(32); references company_hr_contacts.id
- `relationship_owner_id`: CHAR(32); references users.id
- `coordinator_id`: CHAR(32); references users.id
- `created_by`: CHAR(32); references users.id
- `updated_by`: CHAR(32); references users.id
- `published_by`: CHAR(32); references users.id
- `cancelled_by`: CHAR(32); references users.id
- `campus_id`: CHAR(32); references campuses.id
- `description`: TEXT
- `academic_year`: VARCHAR(20)
- `eligible_batch_ids`: JSON
- `meeting_url`: VARCHAR(500)
- `internal_notes`: TEXT
- `assistant_id`: CHAR(32); references users.id

## recruitment_shortlist_events

- `shortlist_id`: CHAR(32); required; references recruitment_shortlists.id
- `actor_id`: CHAR(32); required; references users.id
- `action`: VARCHAR(40); required
- `detail`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## recruitment_shortlist_members

- `shortlist_id`: CHAR(32); required; references recruitment_shortlists.id
- `student_id`: CHAR(32); required; references students.id
- `evaluation_id`: CHAR(32); required; references student_eligibility_evaluations.id
- `removed`: BOOLEAN; required
- `removal_reason`: VARCHAR(500)
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `override_reason`: VARCHAR(1000)
- `override_by`: CHAR(32); references users.id
- `review_data`: JSON

## recruitment_shortlists

- `name`: VARCHAR(160); required
- `job_role_id`: CHAR(32); references drive_job_roles.id
- `rule_version_id`: CHAR(32); required; references drive_eligibility_rules.id
- `finalized`: BOOLEAN; required
- `created_by`: CHAR(32); required; references users.id
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `record_version`: INTEGER
- `approved_at`: DATETIME
- `approved_by`: CHAR(32); references users.id
- `requirement_version_id`: CHAR(32); references hiring_requirement_versions.id
- `match_run_id`: CHAR(32); references placement_match_runs.id

## refresh_sessions

- `mfa_verified`: BOOLEAN; required
- `user_id`: CHAR(32); required; references users.id
- `digest`: VARCHAR(64); required
- `family`: VARCHAR(36); required
- `expires`: DATETIME; required
- `revoked`: BOOLEAN; required
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## registration_verifications

- `candidate_id`: CHAR(32); required; references external_candidates.id
- `digest`: VARCHAR(64); required
- `expires`: DATETIME; required
- `used`: BOOLEAN; required
- `encrypted_token`: TEXT
- `delivery_status`: VARCHAR(30); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## report_runs

- `schedule_id`: CHAR(32); required; references report_schedules.id
- `user_id`: CHAR(32); required; references users.id
- `status`: VARCHAR(40); required
- `error`: VARCHAR(100)
- `file_key`: VARCHAR(200)
- `format`: VARCHAR(10); required
- `report`: JSON; required
- `expires`: DATETIME; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## report_schedules

- `user_id`: CHAR(32); required; references users.id
- `name`: VARCHAR(100); required
- `report`: JSON; required
- `interval_minutes`: INTEGER; required
- `next_run`: DATETIME; required
- `enabled`: BOOLEAN; required
- `email_owner`: BOOLEAN; required
- `record_version`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## role_permissions

- `role_id`: CHAR(32); primary key; required; references roles.id
- `permission_id`: CHAR(32); primary key; required; references permissions.id

## roles

- `name`: VARCHAR(50); required
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## ruhi_resume_analyses

- `document_id`: CHAR(32); required; references student_documents.id
- `student_id`: CHAR(32); required; references students.id
- `actor_id`: CHAR(32); required; references users.id
- `checksum`: VARCHAR(64); required
- `document_version`: INTEGER; required
- `model`: VARCHAR(200); required
- `prompt_version`: VARCHAR(40); required
- `job_description_hash`: VARCHAR(64); required
- `report`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## skill_catalog

- `name`: VARCHAR(120); required
- `category`: VARCHAR(80); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## specializations

- `course_id`: CHAR(32); required; references courses.id
- `name`: VARCHAR(160); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_academic_gaps

- `start_date`: DATE
- `end_date`: DATE
- `reason`: TEXT
- `impact`: TEXT
- `verification`: VARCHAR(20); required
- `verified_by`: CHAR(32); references users.id
- `verified_at`: DATETIME
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_academic_summaries

- `degree_enrollment_id`: CHAR(32); required; references student_degree_enrollments.id
- `cgpa`: NUMERIC(6, 3)
- `attempted_credits`: NUMERIC(8, 2); required
- `earned_credits`: NUMERIC(8, 2); required
- `active_backlogs`: INTEGER; required
- `historical_backlogs`: INTEGER; required
- `computed_at`: DATETIME; required
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_achievements

- `title`: VARCHAR(200)
- `awarded_by`: VARCHAR(180)
- `awarded_at`: DATE
- `description`: TEXT
- `verification`: VARCHAR(20); required
- `verified_by`: CHAR(32); references users.id
- `verified_at`: DATETIME
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `competition`: VARCHAR(180)
- `rank`: VARCHAR(40)

## student_addresses

- `student_id`: CHAR(32); required; references students.id
- `data`: JSON; required
- `verification`: VARCHAR(20); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `address_type`: VARCHAR(30)
- `line1`: VARCHAR(250)
- `line2`: VARCHAR(250)
- `city`: VARCHAR(100)
- `state`: VARCHAR(100)
- `country`: VARCHAR(100)
- `postal_code`: VARCHAR(20)
- `latitude`: NUMERIC(10, 7)
- `longitude`: NUMERIC(10, 7)
- `verified_by`: CHAR(32); references users.id
- `verified_at`: DATETIME
- `record_version`: INTEGER
- `archived_at`: DATETIME
- `district`: VARCHAR(100)
- `village_town`: VARCHAR(100)

## student_applications

- `job_role_id`: CHAR(32); required; references drive_job_roles.id
- `status`: VARCHAR(30); required
- `applied_at`: DATETIME; required
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `eligibility_evaluation_id`: CHAR(32); references student_eligibility_evaluations.id
- `submission_key`: VARCHAR(128)

## student_assessments

- `application_id`: CHAR(32); required; references student_applications.id
- `title`: VARCHAR(160); required
- `score`: NUMERIC(8, 3)
- `maximum_score`: NUMERIC(8, 3); required
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `interview_id`: CHAR(32); references student_interviews.id
- `round_id`: CHAR(32); references interview_rounds.id
- `result`: VARCHAR(30)

## student_backlog_events

- `subject_id`: CHAR(32); required; references student_subjects.id
- `attempt_id`: CHAR(32); required; references student_subject_attempts.id
- `event_type`: VARCHAR(30); required
- `event_date`: DATE; required
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_backlogs

- `student_id`: CHAR(32); required; references students.id
- `subject`: VARCHAR(160); required
- `semester`: INTEGER; required
- `cleared_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_certifications

- `student_id`: CHAR(32); required; references students.id
- `data`: JSON; required
- `verification`: VARCHAR(20); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `title`: VARCHAR(200)
- `issuer`: VARCHAR(180)
- `issue_date`: DATE
- `expiry_date`: DATE
- `credential_id`: VARCHAR(150)
- `verification_url`: VARCHAR(500)
- `verified_by`: CHAR(32); references users.id
- `verified_at`: DATETIME
- `record_version`: INTEGER
- `archived_at`: DATETIME
- `evidence_document_id`: CHAR(32); references student_documents.id

## student_change_history

- `actor_id`: CHAR(32); required; references users.id
- `section`: VARCHAR(60); required
- `entity_id`: CHAR(32); required
- `action`: VARCHAR(40); required
- `before_values`: JSON; required
- `after_values`: JSON; required
- `correlation_id`: VARCHAR(36); required
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_contacts

- `student_id`: CHAR(32); required; references students.id
- `data`: JSON; required
- `verification`: VARCHAR(20); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `contact_type`: VARCHAR(20)
- `label`: VARCHAR(60)
- `value`: VARCHAR(254)
- `is_primary`: BOOLEAN
- `privacy`: VARCHAR(20)
- `verified_by`: CHAR(32); references users.id
- `verified_at`: DATETIME
- `record_version`: INTEGER
- `archived_at`: DATETIME

## student_degree_enrollments

- `university`: VARCHAR(180); required
- `course_id`: CHAR(32); references courses.id
- `specialization_id`: CHAR(32); references specializations.id
- `grading_scheme_id`: CHAR(32); required; references grading_schemes.id
- `start_year`: INTEGER; required
- `expected_end_year`: INTEGER; required
- `semester_count`: INTEGER; required
- `entry_semester`: INTEGER; required
- `status`: VARCHAR(30); required
- `verification`: VARCHAR(20); required
- `verified_by`: CHAR(32); references users.id
- `verified_at`: DATETIME
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_documents

- `student_id`: CHAR(32); required; references students.id
- `filename`: VARCHAR(200); required
- `storage_key`: VARCHAR(80); required
- `verification`: VARCHAR(20); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `mime_type`: VARCHAR(100)
- `size_bytes`: INTEGER
- `checksum`: VARCHAR(64)
- `restricted`: BOOLEAN
- `record_version`: INTEGER
- `archived_at`: DATETIME
- `scan_status`: VARCHAR(30)
- `document_type_code`: VARCHAR(60)
- `document_type_id`: CHAR(32); references document_types.id
- `uploaded_by`: CHAR(32); references users.id

## student_edit_requests

- `section`: VARCHAR(60); required
- `field`: VARCHAR(80); required
- `record_id`: CHAR(32)
- `proposed_value`: JSON; required
- `reason`: TEXT; required
- `status`: VARCHAR(20); required
- `requested_by`: CHAR(32); required; references users.id
- `reviewed_by`: CHAR(32); references users.id
- `reviewed_at`: DATETIME
- `review_notes`: TEXT
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_eligibility_evaluations

- `rule_id`: CHAR(32); required; references drive_eligibility_rules.id
- `outcome`: VARCHAR(30); required
- `reasons`: JSON; required
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `facts`: JSON
- `student_record_version`: INTEGER
- `evaluated_at`: DATETIME

## student_emergency_contacts

- `name`: VARCHAR(160); required
- `relationship`: VARCHAR(50); required
- `phone`: VARCHAR(30); required
- `alternate_phone`: VARCHAR(30)
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_extracurricular_activities

- `title`: VARCHAR(200)
- `organization`: VARCHAR(180)
- `start_date`: DATE
- `end_date`: DATE
- `description`: TEXT
- `verification`: VARCHAR(20); required
- `verified_by`: CHAR(32); references users.id
- `verified_at`: DATETIME
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_field_permissions

- `role`: VARCHAR(50); required
- `section`: VARCHAR(60); required
- `field`: VARCHAR(80); required
- `can_edit`: BOOLEAN; required
- `privacy`: VARCHAR(20); required
- `mask_for_student`: BOOLEAN; required
- `can_read_file`: BOOLEAN; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_guardians

- `student_id`: CHAR(32); required; references students.id
- `data`: JSON; required
- `verification`: VARCHAR(20); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `relationship`: VARCHAR(40)
- `name`: VARCHAR(160)
- `occupation`: VARCHAR(120)
- `employer`: VARCHAR(160)
- `phone`: VARCHAR(30)
- `alternate_phone`: VARCHAR(30)
- `email`: VARCHAR(254)
- `is_primary`: BOOLEAN
- `is_emergency`: BOOLEAN
- `verified_by`: CHAR(32); references users.id
- `verified_at`: DATETIME
- `record_version`: INTEGER
- `archived_at`: DATETIME
- `address`: TEXT

## student_identity_details

- `aadhaar_number`: VARCHAR(12)
- `apaar_id`: VARCHAR(40)
- `abc_id`: VARCHAR(40)
- `passport_number`: VARCHAR(30)
- `verification`: VARCHAR(20); required
- `verified_by`: CHAR(32); references users.id
- `verified_at`: DATETIME
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_import_jobs

- `actor_id`: CHAR(32); required; references users.id
- `digest`: VARCHAR(64); required
- `status`: VARCHAR(30); required
- `partial_success`: BOOLEAN; required
- `rows`: JSON; required
- `errors`: JSON; required
- `summary`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_intake_attachments

- `draft_id`: CHAR(32); required; references student_intake_drafts.id
- `kind`: VARCHAR(12); required
- `filename`: VARCHAR(200); required
- `document_type`: VARCHAR(60)
- `target_key`: VARCHAR(100)
- `storage_key`: VARCHAR(200); required
- `checksum`: VARCHAR(64); required
- `size_bytes`: INTEGER; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_intake_drafts

- `owner_id`: CHAR(32); required; references users.id
- `payload`: JSON; required
- `record_version`: INTEGER; required
- `student_id`: CHAR(32); references students.id
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_internships

- `student_id`: CHAR(32); required; references students.id
- `data`: JSON; required
- `verification`: VARCHAR(20); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `employer`: VARCHAR(180)
- `position`: VARCHAR(150)
- `start_date`: DATE
- `end_date`: DATE
- `work_mode`: VARCHAR(30)
- `responsibilities`: TEXT
- `supervisor_name`: VARCHAR(150)
- `supervisor_contact`: VARCHAR(254)
- `outcome`: TEXT
- `verified_by`: CHAR(32); references users.id
- `verified_at`: DATETIME
- `record_version`: INTEGER
- `archived_at`: DATETIME
- `completion_document_id`: CHAR(32); references student_documents.id

## student_interviews

- `application_id`: CHAR(32); required; references student_applications.id
- `round_id`: CHAR(32); required; references interview_rounds.id
- `scheduled_at`: DATETIME; required
- `rescheduled_from_id`: CHAR(32); references student_interviews.id
- `result`: VARCHAR(30)
- `feedback`: VARCHAR(2000)
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `ends_at`: DATETIME
- `venue`: VARCHAR(200)
- `meeting_url`: VARCHAR(500)
- `interviewer_name`: VARCHAR(160)
- `resource_ids`: JSON
- `status`: VARCHAR(30)
- `interviewer_id`: CHAR(32); references users.id
- `calendar_event_id`: CHAR(32); references calendar_events.id

## student_joining_status

- `offer_id`: CHAR(32); required; references student_offers.id
- `status`: VARCHAR(30); required
- `joining_date`: DATE
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_languages

- `language`: VARCHAR(80)
- `proficiency`: VARCHAR(40)
- `can_read`: BOOLEAN
- `can_write`: BOOLEAN
- `can_speak`: BOOLEAN
- `verification`: VARCHAR(20); required
- `verified_by`: CHAR(32); references users.id
- `verified_at`: DATETIME
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_offer_decisions

- `offer_id`: CHAR(32); required; references student_offers.id
- `decision`: VARCHAR(30); required
- `decided_at`: DATETIME; required
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_offers

- `application_id`: CHAR(32); required; references student_applications.id
- `annual_ctc`: NUMERIC(14, 2); required
- `offered_at`: DATE; required
- `currency`: VARCHAR(3); required
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `status`: VARCHAR(30)
- `offered_location`: VARCHAR(200)
- `fixed_compensation`: NUMERIC(14, 2)
- `variable_compensation`: NUMERIC(14, 2)
- `joining_bonus`: NUMERIC(14, 2)
- `benefits`: TEXT
- `service_agreement`: TEXT
- `joining_date`: DATE
- `acceptance_deadline`: DATETIME
- `authorized_notes`: TEXT
- `created_by`: CHAR(32); references users.id
- `approved_by`: CHAR(32); references users.id
- `released_by`: CHAR(32); references users.id

## student_placement_preferences

- `placement_opt_in`: BOOLEAN
- `higher_study_plans`: TEXT
- `entrepreneurship_plans`: TEXT
- `preferred_roles`: VARCHAR(500)
- `preferred_industries`: VARCHAR(500)
- `preferred_locations`: VARCHAR(500)
- `relocation_willing`: BOOLEAN
- `work_arrangement`: VARCHAR(30)
- `shift_preference`: VARCHAR(80)
- `expected_salary`: NUMERIC(14, 2)
- `salary_currency`: VARCHAR(8)
- `joining_availability`: DATE
- `portfolio_url`: VARCHAR(500)
- `linkedin_url`: VARCHAR(500)
- `github_url`: VARCHAR(500)
- `verification`: VARCHAR(20); required
- `verified_by`: CHAR(32); references users.id
- `verified_at`: DATETIME
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_profile_consent

- `profile_declaration`: BOOLEAN
- `recruiter_sharing_consent`: BOOLEAN
- `consent_date`: DATE
- `record_owner`: VARCHAR(160)
- `source_of_entry`: VARCHAR(100)
- `verification`: VARCHAR(20); required
- `verified_by`: CHAR(32); references users.id
- `verified_at`: DATETIME
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_project_members

- `project_id`: CHAR(32); required; references student_projects.id
- `member_student_id`: CHAR(32); references students.id
- `member_name`: VARCHAR(160); required
- `contribution`: TEXT; required
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_projects

- `student_id`: CHAR(32); required; references students.id
- `data`: JSON; required
- `verification`: VARCHAR(20); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `title`: VARCHAR(200)
- `description`: TEXT
- `technologies`: VARCHAR(500)
- `project_type`: VARCHAR(50)
- `start_date`: DATE
- `end_date`: DATE
- `team_size`: INTEGER
- `contribution`: TEXT
- `repository_url`: VARCHAR(500)
- `demo_url`: VARCHAR(500)
- `outcomes`: TEXT
- `verified_by`: CHAR(32); references users.id
- `verified_at`: DATETIME
- `record_version`: INTEGER
- `archived_at`: DATETIME
- `domain`: VARCHAR(120)
- `role`: VARCHAR(120)

## student_qualifications

- `student_id`: CHAR(32); required; references students.id
- `data`: JSON; required
- `verification`: VARCHAR(20); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `qualification_type`: VARCHAR(30)
- `education_level`: VARCHAR(40)
- `board_or_university`: VARCHAR(180)
- `institution_name`: VARCHAR(200)
- `stream`: VARCHAR(100)
- `specialization`: VARCHAR(120)
- `roll_number`: VARCHAR(60)
- `start_year`: INTEGER
- `passing_year`: INTEGER
- `result_status`: VARCHAR(30)
- `marks_obtained`: NUMERIC(10, 2)
- `maximum_marks`: NUMERIC(10, 2)
- `percentage`: NUMERIC(6, 3)
- `grade`: VARCHAR(20)
- `cgpa`: NUMERIC(6, 3)
- `cgpa_scale`: NUMERIC(6, 3)
- `number_of_attempts`: INTEGER
- `education_gap_months`: INTEGER
- `remarks`: TEXT
- `verified_by`: CHAR(32); references users.id
- `verified_at`: DATETIME
- `record_version`: INTEGER
- `archived_at`: DATETIME
- `grading_scheme_id`: CHAR(32); references grading_schemes.id
- `medium`: VARCHAR(80)

## student_semesters

- `student_id`: CHAR(32); required; references students.id
- `number`: INTEGER; required
- `sgpa`: NUMERIC(6, 3)
- `cgpa`: NUMERIC(6, 3)
- `total_credits`: NUMERIC(8, 2); required
- `earned_credits`: NUMERIC(8, 2); required
- `academic_year`: VARCHAR(20); required
- `verification`: VARCHAR(20); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `verified_by`: CHAR(32)
- `verified_at`: DATETIME
- `record_version`: INTEGER
- `archived_at`: DATETIME
- `result_status`: VARCHAR(30)
- `result_date`: DATE
- `attempted_credits`: NUMERIC(7, 2)
- `remarks`: TEXT
- `degree_enrollment_id`: CHAR(32); references student_degree_enrollments.id
- `grading_scheme_id`: CHAR(32); references grading_schemes.id
- `percentage`: NUMERIC(6, 3)
- `marksheet_document_id`: CHAR(32); references student_documents.id

## student_skills

- `student_id`: CHAR(32); required; references students.id
- `data`: JSON; required
- `verification`: VARCHAR(20); required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `name`: VARCHAR(120)
- `category`: VARCHAR(80)
- `proficiency`: VARCHAR(30)
- `experience_months`: INTEGER
- `evidence_url`: VARCHAR(500)
- `last_practiced_at`: DATE
- `verified_by`: CHAR(32); references users.id
- `verified_at`: DATETIME
- `record_version`: INTEGER
- `archived_at`: DATETIME
- `skill_catalog_id`: CHAR(32); references skill_catalog.id
- `assessment_score`: NUMERIC(6, 2)

## student_subject_attempts

- `subject_id`: CHAR(32); required; references student_subjects.id
- `attempt_number`: INTEGER; required
- `exam_type`: VARCHAR(30); required
- `exam_date`: DATE; required
- `internal_marks`: NUMERIC(8, 2); required
- `external_marks`: NUMERIC(8, 2); required
- `grade`: VARCHAR(20); required
- `grade_points`: NUMERIC(6, 3); required
- `result_status`: VARCHAR(20); required
- `verification`: VARCHAR(20); required
- `verified_by`: CHAR(32); references users.id
- `verified_at`: DATETIME
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_subjects

- `semester_id`: CHAR(32); required; references student_semesters.id
- `subject_code`: VARCHAR(50); required
- `subject_name`: VARCHAR(180); required
- `category`: VARCHAR(60); required
- `credits`: NUMERIC(6, 2); required
- `maximum_internal_marks`: NUMERIC(8, 2); required
- `maximum_external_marks`: NUMERIC(8, 2); required
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_training

- `title`: VARCHAR(200)
- `provider`: VARCHAR(180)
- `start_date`: DATE
- `end_date`: DATE
- `hours`: NUMERIC(7, 2)
- `assessment_score`: NUMERIC(6, 2)
- `outcome`: TEXT
- `verification`: VARCHAR(20); required
- `verified_by`: CHAR(32); references users.id
- `verified_at`: DATETIME
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## student_work_experience

- `employer`: VARCHAR(180)
- `position`: VARCHAR(150)
- `start_date`: DATE
- `end_date`: DATE
- `responsibilities`: TEXT
- `verification`: VARCHAR(20); required
- `verified_by`: CHAR(32); references users.id
- `verified_at`: DATETIME
- `student_id`: CHAR(32); required; references students.id
- `record_version`: INTEGER; required
- `archived_at`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## students

- `user_id`: CHAR(32); references users.id
- `full_name`: VARCHAR(150); required
- `roll_number`: VARCHAR(60); required
- `registration_number`: VARCHAR(60); required
- `department_id`: CHAR(32); references departments.id
- `course_id`: CHAR(32); references courses.id
- `batch_id`: CHAR(32); references academic_batches.id
- `status`: VARCHAR(30); required
- `identity`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
- `student_code`: VARCHAR(40)
- `admission_number`: VARCHAR(60)
- `first_name`: VARCHAR(100)
- `middle_name`: VARCHAR(100)
- `last_name`: VARCHAR(100)
- `preferred_name`: VARCHAR(100)
- `gender`: VARCHAR(40)
- `profile_photo_reference`: VARCHAR(80)
- `nationality`: VARCHAR(80)
- `admission_category`: VARCHAR(80)
- `admission_mode`: VARCHAR(40)
- `transfer_status`: VARCHAR(40)
- `enrollment_status`: VARCHAR(40)
- `profile_verification_status`: VARCHAR(20)
- `date_of_birth`: DATE
- `admission_year`: INTEGER
- `expected_graduation_year`: INTEGER
- `actual_graduation_date`: DATE
- `lateral_entry_flag`: BOOLEAN
- `verified_at`: DATETIME
- `archived_at`: DATETIME
- `record_version`: INTEGER
- `campus_id`: CHAR(32); references campuses.id
- `specialization_id`: CHAR(32); references specializations.id
- `created_by`: CHAR(32); references users.id
- `updated_by`: CHAR(32); references users.id
- `verified_by`: CHAR(32); references users.id
- `blood_group`: VARCHAR(8)
- `mother_tongue`: VARCHAR(80)
- `college_name`: VARCHAR(200)
- `programme`: VARCHAR(120)
- `degree_name`: VARCHAR(120)
- `branch`: VARCHAR(120)
- `academic_regulation`: VARCHAR(80)
- `current_year`: INTEGER
- `current_semester`: INTEGER
- `accommodation_type`: VARCHAR(30)
- `hostel_name`: VARCHAR(160)
- `hostel_block`: VARCHAR(60)
- `hostel_room`: VARCHAR(40)
- `transport_required`: BOOLEAN
- `transport_route`: VARCHAR(160)
- `boarding_point`: VARCHAR(160)

## user_mfa_factors

- `user_id`: CHAR(32); required; references users.id
- `secret`: VARCHAR(500); required
- `challenge_id`: VARCHAR(32)
- `enabled`: BOOLEAN; required
- `last_step`: INTEGER; required
- `recovery_hashes`: JSON; required
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required

## user_role_assignments

- `user_id`: CHAR(32); primary key; required; references users.id
- `role_id`: CHAR(32); primary key; required; references roles.id

## users

- `email`: VARCHAR(254); required
- `name`: VARCHAR(150); required
- `password_hash`: VARCHAR(300); required
- `active`: BOOLEAN; required
- `failures`: INTEGER; required
- `locked_until`: DATETIME
- `institution_id`: CHAR(32); required; references institutions.id
- `id`: CHAR(32); primary key; required
- `created_at`: DATETIME; required
- `updated_at`: DATETIME; required
