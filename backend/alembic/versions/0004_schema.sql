ALTER TABLE "companies" ADD COLUMN legal_name VARCHAR(200);

ALTER TABLE "companies" ADD COLUMN trading_name VARCHAR(200);

ALTER TABLE "companies" ADD COLUMN sector VARCHAR(120);

ALTER TABLE "companies" ADD COLUMN headquarters VARCHAR(200);

ALTER TABLE "companies" ADD COLUMN company_size VARCHAR(80);

ALTER TABLE "companies" ADD COLUMN logo_reference VARCHAR(80);

ALTER TABLE "companies" ADD COLUMN hiring_preferences TEXT;

ALTER TABLE "companies" ADD COLUMN record_version INTEGER;

ALTER TABLE "companies" ADD COLUMN archived_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "companies" ADD COLUMN relationship_owner_id UUID;

ALTER TABLE "company_hr_contacts" ADD COLUMN full_name VARCHAR(160);

ALTER TABLE "company_hr_contacts" ADD COLUMN designation VARCHAR(120);

ALTER TABLE "company_hr_contacts" ADD COLUMN department VARCHAR(120);

ALTER TABLE "company_hr_contacts" ADD COLUMN official_email VARCHAR(254);

ALTER TABLE "company_hr_contacts" ADD COLUMN business_phone VARCHAR(30);

ALTER TABLE "company_hr_contacts" ADD COLUMN whatsapp_number VARCHAR(30);

ALTER TABLE "company_hr_contacts" ADD COLUMN preferred_channel VARCHAR(30);

ALTER TABLE "company_hr_contacts" ADD COLUMN office_location VARCHAR(180);

ALTER TABLE "company_hr_contacts" ADD COLUMN contact_status VARCHAR(30);

ALTER TABLE "company_hr_contacts" ADD COLUMN record_version INTEGER;

ALTER TABLE "company_hr_contacts" ADD COLUMN is_primary BOOLEAN;

ALTER TABLE "company_hr_contacts" ADD COLUMN archived_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "recruitment_drives" ADD COLUMN mode VARCHAR(30);

ALTER TABLE "recruitment_drives" ADD COLUMN venue VARCHAR(200);

ALTER TABLE "recruitment_drives" ADD COLUMN application_start TIMESTAMP WITH TIME ZONE;

ALTER TABLE "recruitment_drives" ADD COLUMN application_end TIMESTAMP WITH TIME ZONE;

ALTER TABLE "recruitment_drives" ADD COLUMN record_version INTEGER;

ALTER TABLE "recruitment_drives" ADD COLUMN published_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "recruitment_drives" ADD COLUMN cancel_reason TEXT;

ALTER TABLE "recruitment_drives" ADD COLUMN hr_contact_id UUID;

ALTER TABLE "recruitment_drives" ADD COLUMN relationship_owner_id UUID;

ALTER TABLE "recruitment_drives" ADD COLUMN coordinator_id UUID;

ALTER TABLE "recruitment_drives" ADD COLUMN created_by UUID;

ALTER TABLE "recruitment_drives" ADD COLUMN updated_by UUID;

ALTER TABLE "recruitment_drives" ADD COLUMN published_by UUID;

ALTER TABLE "recruitment_drives" ADD COLUMN cancelled_by UUID;

ALTER TABLE "recruitment_drives" ADD COLUMN campus_id UUID;

ALTER TABLE "drive_job_roles" ADD COLUMN job_opening_id UUID;

ALTER TABLE "drive_eligibility_rules" ADD COLUMN rule_set_id UUID;

ALTER TABLE "drive_eligibility_rules" ADD COLUMN created_by UUID;

ALTER TABLE "drive_eligibility_rules" ADD COLUMN restored_from_id UUID;

ALTER TABLE "drive_eligibility_rules" ADD COLUMN draft BOOLEAN;

ALTER TABLE "student_eligibility_evaluations" ADD COLUMN facts JSON;

ALTER TABLE "student_eligibility_evaluations" ADD COLUMN student_record_version INTEGER;

ALTER TABLE "student_eligibility_evaluations" ADD COLUMN evaluated_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE "student_applications" ADD COLUMN eligibility_evaluation_id UUID;

CREATE TABLE calendar_resources (
	name VARCHAR(160) NOT NULL, 
	kind VARCHAR(40) NOT NULL, 
	capacity INTEGER, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (institution_id, name), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_calendar_resources_institution_id ON calendar_resources (institution_id);

CREATE TABLE company_saved_filters (
	user_id UUID NOT NULL, 
	name VARCHAR(160) NOT NULL, 
	filters JSON NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(user_id) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_company_saved_filters_institution_id ON company_saved_filters (institution_id);

CREATE TABLE company_export_templates (
	company_id UUID NOT NULL, 
	name VARCHAR(160) NOT NULL, 
	fields JSON NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(company_id) REFERENCES companies (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_company_export_templates_institution_id ON company_export_templates (institution_id);

CREATE TABLE company_job_openings (
	company_id UUID NOT NULL, 
	job_title VARCHAR(200) NOT NULL, 
	job_code VARCHAR(60) NOT NULL, 
	description TEXT NOT NULL, 
	employment_type VARCHAR(30) NOT NULL, 
	work_arrangement VARCHAR(30) NOT NULL, 
	fixed_compensation NUMERIC(14, 2) NOT NULL, 
	variable_compensation NUMERIC(14, 2) NOT NULL, 
	currency VARCHAR(3) NOT NULL, 
	service_agreement TEXT, 
	vacancies INTEGER NOT NULL, 
	application_deadline TIMESTAMP WITH TIME ZONE NOT NULL, 
	recruitment_process TEXT NOT NULL, 
	required_documents JSON NOT NULL, 
	requirements JSON NOT NULL, 
	status VARCHAR(30) NOT NULL, 
	record_version INTEGER NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (institution_id, company_id, job_code), 
	CHECK (fixed_compensation >= 0 AND variable_compensation >= 0 AND vacancies > 0), 
	FOREIGN KEY(company_id) REFERENCES companies (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_company_job_openings_company_id ON company_job_openings (company_id);

CREATE INDEX ix_company_job_openings_institution_id ON company_job_openings (institution_id);

CREATE TABLE company_relationship_events (
	company_id UUID NOT NULL, 
	contact_id UUID, 
	actor_id UUID NOT NULL, 
	event_type VARCHAR(40) NOT NULL, 
	notes TEXT NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(company_id) REFERENCES companies (id), 
	FOREIGN KEY(contact_id) REFERENCES company_hr_contacts (id), 
	FOREIGN KEY(actor_id) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_company_relationship_events_company_id ON company_relationship_events (company_id);

CREATE INDEX ix_company_relationship_events_institution_id ON company_relationship_events (institution_id);

CREATE TABLE job_opening_locations (
	job_opening_id UUID NOT NULL, 
	city VARCHAR(120) NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (job_opening_id, city), 
	FOREIGN KEY(job_opening_id) REFERENCES company_job_openings (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_job_opening_locations_institution_id ON job_opening_locations (institution_id);

CREATE TABLE job_opening_skills (
	job_opening_id UUID NOT NULL, 
	name VARCHAR(120) NOT NULL, 
	required BOOLEAN NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(job_opening_id) REFERENCES company_job_openings (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_job_opening_skills_institution_id ON job_opening_skills (institution_id);

CREATE TABLE calendar_events (
	drive_id UUID NOT NULL, 
	title VARCHAR(200) NOT NULL, 
	event_type VARCHAR(50) NOT NULL, 
	starts_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	ends_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	coordinator_id UUID, 
	hr_contact_id UUID, 
	department_ids JSON NOT NULL, 
	resource_ids JSON NOT NULL, 
	status VARCHAR(30) NOT NULL, 
	record_version INTEGER NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	CHECK (ends_at > starts_at), 
	FOREIGN KEY(drive_id) REFERENCES recruitment_drives (id), 
	FOREIGN KEY(coordinator_id) REFERENCES users (id), 
	FOREIGN KEY(hr_contact_id) REFERENCES company_hr_contacts (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_calendar_events_starts_at ON calendar_events (starts_at);

CREATE INDEX ix_calendar_events_drive_id ON calendar_events (drive_id);

CREATE INDEX ix_calendar_events_institution_id ON calendar_events (institution_id);

CREATE TABLE recruitment_drive_events (
	drive_id UUID NOT NULL, 
	actor_id UUID NOT NULL, 
	event_type VARCHAR(40) NOT NULL, 
	detail JSON NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(drive_id) REFERENCES recruitment_drives (id), 
	FOREIGN KEY(actor_id) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_recruitment_drive_events_institution_id ON recruitment_drive_events (institution_id);

CREATE INDEX ix_recruitment_drive_events_drive_id ON recruitment_drive_events (drive_id);

CREATE TABLE recruitment_drive_status_events (
	drive_id UUID NOT NULL, 
	previous_status VARCHAR(30) NOT NULL, 
	status VARCHAR(30) NOT NULL, 
	actor_id UUID NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(drive_id) REFERENCES recruitment_drives (id), 
	FOREIGN KEY(actor_id) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_recruitment_drive_status_events_institution_id ON recruitment_drive_status_events (institution_id);

CREATE TABLE calendar_reschedule_proposals (
	event_id UUID NOT NULL, 
	actor_id UUID NOT NULL, 
	expected_version INTEGER NOT NULL, 
	starts_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	ends_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	expires_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	used BOOLEAN NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(event_id) REFERENCES calendar_events (id), 
	FOREIGN KEY(actor_id) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_calendar_reschedule_proposals_institution_id ON calendar_reschedule_proposals (institution_id);

CREATE TABLE eligibility_rule_sets (
	name VARCHAR(160) NOT NULL, 
	company_id UUID, 
	job_role_id UUID, 
	is_template BOOLEAN NOT NULL, 
	created_by UUID NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(company_id) REFERENCES companies (id), 
	FOREIGN KEY(job_role_id) REFERENCES drive_job_roles (id), 
	FOREIGN KEY(created_by) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_eligibility_rule_sets_institution_id ON eligibility_rule_sets (institution_id);

CREATE TABLE eligibility_conditions (
	rule_version_id UUID NOT NULL, 
	path VARCHAR(200) NOT NULL, 
	field VARCHAR(80) NOT NULL, 
	operator VARCHAR(30) NOT NULL, 
	value JSON NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(rule_version_id) REFERENCES drive_eligibility_rules (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_eligibility_conditions_rule_version_id ON eligibility_conditions (rule_version_id);

CREATE INDEX ix_eligibility_conditions_institution_id ON eligibility_conditions (institution_id);

CREATE TABLE recruitment_shortlists (
	name VARCHAR(160) NOT NULL, 
	job_role_id UUID NOT NULL, 
	rule_version_id UUID NOT NULL, 
	finalized BOOLEAN NOT NULL, 
	created_by UUID NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(job_role_id) REFERENCES drive_job_roles (id), 
	FOREIGN KEY(rule_version_id) REFERENCES drive_eligibility_rules (id), 
	FOREIGN KEY(created_by) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_recruitment_shortlists_institution_id ON recruitment_shortlists (institution_id);

CREATE TABLE eligibility_evaluation_details (
	evaluation_id UUID NOT NULL, 
	condition_path VARCHAR(200) NOT NULL, 
	outcome VARCHAR(30) NOT NULL, 
	explanation VARCHAR(1000) NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(evaluation_id) REFERENCES student_eligibility_evaluations (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_eligibility_evaluation_details_evaluation_id ON eligibility_evaluation_details (evaluation_id);

CREATE INDEX ix_eligibility_evaluation_details_institution_id ON eligibility_evaluation_details (institution_id);

CREATE TABLE export_jobs (
	actor_id UUID NOT NULL, 
	shortlist_id UUID, 
	request_data JSON NOT NULL, 
	status VARCHAR(30) NOT NULL, 
	storage_key VARCHAR(100), 
	filename VARCHAR(200) NOT NULL, 
	row_count INTEGER NOT NULL, 
	error VARCHAR(500), 
	expires_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(actor_id) REFERENCES users (id), 
	FOREIGN KEY(shortlist_id) REFERENCES recruitment_shortlists (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_export_jobs_institution_id ON export_jobs (institution_id);

CREATE TABLE recruitment_shortlist_members (
	shortlist_id UUID NOT NULL, 
	student_id UUID NOT NULL, 
	evaluation_id UUID NOT NULL, 
	removed BOOLEAN NOT NULL, 
	removal_reason VARCHAR(500), 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (shortlist_id, student_id), 
	FOREIGN KEY(shortlist_id) REFERENCES recruitment_shortlists (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(evaluation_id) REFERENCES student_eligibility_evaluations (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_recruitment_shortlist_members_student_id ON recruitment_shortlist_members (student_id);

CREATE INDEX ix_recruitment_shortlist_members_institution_id ON recruitment_shortlist_members (institution_id);

CREATE TABLE export_audit_logs (
	export_job_id UUID NOT NULL, 
	actor_id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	rule_version_id UUID NOT NULL, 
	fields JSON NOT NULL, 
	row_count INTEGER NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(export_job_id) REFERENCES export_jobs (id), 
	FOREIGN KEY(actor_id) REFERENCES users (id), 
	FOREIGN KEY(company_id) REFERENCES companies (id), 
	FOREIGN KEY(rule_version_id) REFERENCES drive_eligibility_rules (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_export_audit_logs_institution_id ON export_audit_logs (institution_id);

ALTER TABLE companies ADD FOREIGN KEY(relationship_owner_id) REFERENCES users (id);

ALTER TABLE recruitment_drives ADD FOREIGN KEY(campus_id) REFERENCES campuses (id);

ALTER TABLE recruitment_drives ADD FOREIGN KEY(cancelled_by) REFERENCES users (id);

ALTER TABLE recruitment_drives ADD FOREIGN KEY(published_by) REFERENCES users (id);

ALTER TABLE recruitment_drives ADD FOREIGN KEY(updated_by) REFERENCES users (id);

ALTER TABLE recruitment_drives ADD FOREIGN KEY(created_by) REFERENCES users (id);

ALTER TABLE recruitment_drives ADD FOREIGN KEY(coordinator_id) REFERENCES users (id);

ALTER TABLE recruitment_drives ADD FOREIGN KEY(relationship_owner_id) REFERENCES users (id);

ALTER TABLE recruitment_drives ADD FOREIGN KEY(hr_contact_id) REFERENCES company_hr_contacts (id);

ALTER TABLE drive_job_roles ADD FOREIGN KEY(job_opening_id) REFERENCES company_job_openings (id);

ALTER TABLE drive_eligibility_rules ADD FOREIGN KEY(restored_from_id) REFERENCES drive_eligibility_rules (id);

ALTER TABLE drive_eligibility_rules ADD FOREIGN KEY(rule_set_id) REFERENCES eligibility_rule_sets (id);

ALTER TABLE drive_eligibility_rules ADD FOREIGN KEY(created_by) REFERENCES users (id);

ALTER TABLE student_applications ADD FOREIGN KEY(eligibility_evaluation_id) REFERENCES student_eligibility_evaluations (id);

ALTER TABLE drive_eligibility_rules ALTER COLUMN job_role_id DROP NOT NULL;

ALTER TABLE drive_eligibility_rules ADD CONSTRAINT uq_ruleset_version UNIQUE (rule_set_id,version);

CREATE INDEX ix_evaluations_version_outcome ON student_eligibility_evaluations (institution_id,rule_id,outcome);

CREATE INDEX ix_student_institution_status ON students (institution_id,status,full_name);